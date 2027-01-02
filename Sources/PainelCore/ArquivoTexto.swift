import Foundation

public enum Codificacao: Sendable, CaseIterable {
    // Na ordem em que são tentadas: Windows-1252 aceita quase tudo e fica por último.
    case utf8ComMarca, utf16LE, utf16BE, utf8, windows1252
    public var nome: String {
        switch self {
        case .utf8: "UTF-8"
        case .utf8ComMarca: "UTF-8 com BOM"
        case .utf16LE: "UTF-16 LE"
        case .utf16BE: "UTF-16 BE"
        case .windows1252: "Windows-1252"
        }
    }
    /// Os bytes que abrem o arquivo e dizem como ele foi gravado.
    var marca: [UInt8] {
        switch self {
        case .utf8ComMarca: [0xEF, 0xBB, 0xBF]
        case .utf16LE: [0xFF, 0xFE]
        case .utf16BE: [0xFE, 0xFF]
        case .utf8, .windows1252: []
        }
    }
    var sistema: String.Encoding {
        switch self {
        case .utf8, .utf8ComMarca: .utf8
        case .utf16LE: .utf16LittleEndian
        case .utf16BE: .utf16BigEndian
        case .windows1252: .windowsCP1252
        }
    }
}

public enum FimDeLinha: Sendable { case lf, crlf, misturado }

public struct TextoLido: Sendable, Equatable {
    /// Num arquivo CRLF, as quebras vêm como "\n" e voltam a CRLF ao salvar. Só o misturado chega como está no disco, com os "\r" soltos.
    public let texto: String
    /// SHA-256 dos bytes do arquivo.
    public let marca: String
    public let codificacao: Codificacao
    public let fimDeLinha: FimDeLinha
    /// Regravar sem mudar nada não devolveria os mesmos bytes.
    public let soLeitura: Bool
}

public enum ErroArquivo: Error, LocalizedError, Equatable {
    case grande, binario, soLeitura, fora, semPermissao, sumiu, naoCabe(String), mudou(atual: TextoLido), falhou(Int32)
    public var errorDescription: String? {
        switch self {
        case .grande: "Este arquivo passa de 2 MB, o limite para editar aqui."
        case .binario: "Este arquivo não é de texto."
        case .soLeitura: "Este arquivo abre só para leitura: salvar daqui mudaria partes que você não tocou."
        case .fora: "Este arquivo fica fora da pasta do projeto."
        case .semPermissao: "O macOS não deixou mexer neste arquivo ou na pasta dele."
        case .sumiu: "Este arquivo não está mais na pasta."
        case .naoCabe(let c): "O arquivo está em Windows-1252, que não tem o caractere “\(c)”. Tire esse caractere para salvar."
        case .mudou: "Este arquivo mudou no disco enquanto você editava aqui."
        case .falhou(ENOSPC), .falhou(EDQUOT): "Não há espaço no disco para salvar."
        case .falhou(ENOTSUP): "O disco deste projeto não permite salvar com segurança."
        case .falhou(let n): "O macOS não conseguiu concluir (erro \(n))."
        }
    }
    static func sistema(_ n: Int32) -> ErroArquivo {
        switch n {
        case ENOENT, ENOTDIR: .sumiu
        case EACCES, EPERM, EROFS: .semPermissao
        // Apareceu um atalho num caminho que já não tinha nenhum.
        case ELOOP: .fora
        default: .falhou(n)
        }
    }
}

/// Abre e salva os arquivos de texto de um projeto sem mudar a codificação, as quebras de linha nem as permissões.
public enum ArquivoTexto {
    public static let limite = 2 * 1024 * 1024

    public static func abrir(_ arquivo: URL, dentroDe projeto: URL) throws -> TextoLido {
        try interpretar(ler(real(arquivo, dentroDe: projeto), ate: limite))
    }
    /// `lido` é o que a pessoa abriu. Se o disco já tem outra coisa, nada é gravado e o erro traz o conteúdo atual.
    public static func salvar(_ texto: String, lido: TextoLido, em arquivo: URL, dentroDe projeto: URL) throws -> TextoLido {
        try salvar(texto, lido: lido, em: arquivo, dentroDe: projeto, antesDeTrocar: {})
    }
    static func salvar(_ texto: String, lido: TextoLido, em arquivo: URL, dentroDe projeto: URL, antesDeTrocar: () throws -> Void) throws -> TextoLido {
        guard !lido.soLeitura else { throw ErroArquivo.soLeitura }
        let novo = try codificar(texto, lido.codificacao, lido.fimDeLinha)
        guard novo.count <= limite else { throw ErroArquivo.grande }
        // Antes de gravar: um texto que não abriria de novo não chega ao disco.
        let salvo = try interpretar(novo, antes: lido)
        let destino = URL(filePath: try real(arquivo, dentroDe: projeto)), nome = destino.lastPathComponent
        // Tudo é feito a partir da pasta já aberta: ela pode mudar de lugar no meio, e o temporário iria para outra.
        let pasta = open(destino.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard pasta >= 0 else { throw ErroArquivo.sistema(errno) }
        defer { close(pasta) }
        let antigo = try descritor(nome, em: pasta); defer { close(antigo) }
        let atual = try ler(antigo, ate: limite)
        guard Videos.soma(atual) == lido.marca else { throw ErroArquivo.mudou(atual: try interpretar(atual)) }
        // A troca só depende da pasta: sem esta conferência, um arquivo protegido seria trocado mesmo assim.
        var estado = stat()
        guard fstat(antigo, &estado) == 0, faccessat(pasta, nome, W_OK, AT_EACCESS) == 0 else { throw ErroArquivo.sistema(errno) }

        let temporario = ".trupe-\(UUID().uuidString)"
        let d = openat(pasta, temporario, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard d >= 0 else { throw ErroArquivo.sistema(errno) }
        var apagar = true
        defer { close(d); if apagar { unlinkat(pasta, temporario, 0) } }
        try gravar(novo, em: d)
        // Etiquetas do Finder e grupo: se não derem para copiar, o texto vale mais.
        _ = fcopyfile(antigo, d, nil, copyfile_flags_t(COPYFILE_XATTR)); _ = fchown(d, uid_t.max, estado.st_gid)
        guard fchmod(d, estado.st_mode & 0o7777) == 0, fsync(d) == 0 else { throw ErroArquivo.sistema(errno) }

        try antesDeTrocar()
        guard renameatx_np(pasta, temporario, pasta, nome, UInt32(RENAME_SWAP)) == 0 else { throw ErroArquivo.sistema(errno) }
        // O que saiu está agora no temporário. Se não é o que a pessoa leu, alguém gravou no meio.
        let saiu = Result { try ler(temporario, em: pasta, ate: limite) }
        if let s = try? saiu.get(), Videos.soma(s) == lido.marca {
            // Só agora: uma lista que proíbe apagar deixaria o temporário preso na pasta se a troca falhasse.
            _ = fcopyfile(antigo, d, nil, copyfile_flags_t(COPYFILE_ACL))
            return salvo
        }
        if renameatx_np(pasta, temporario, pasta, nome, UInt32(RENAME_SWAP)) != 0, renameatx_np(pasta, temporario, pasta, nome, UInt32(RENAME_EXCL)) != 0 {
            // O temporário é a única cópia do que gravaram de fora: melhor sobrar um arquivo do que perdê-lo.
            let n = errno; apagar = false; throw ErroArquivo.sistema(n)
        }
        throw ErroArquivo.mudou(atual: try interpretar(saiu.get()))
    }

    /// Grava de novo um arquivo que foi apagado de fora. Só cria: se já há outro com esse nome, nada muda e o erro traz o conteúdo dele.
    public static func recriar(_ texto: String, lido: TextoLido, modo: mode_t, em arquivo: URL, dentroDe projeto: URL) throws -> TextoLido {
        guard !lido.soLeitura else { throw ErroArquivo.soLeitura }
        let novo = try codificar(texto, lido.codificacao, lido.fimDeLinha)
        guard novo.count <= limite else { throw ErroArquivo.grande }
        let salvo = try interpretar(novo, antes: lido), nome = arquivo.lastPathComponent
        let pasta = open(try real(arquivo.deletingLastPathComponent(), dentroDe: projeto), O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard pasta >= 0 else { throw ErroArquivo.sistema(errno) }
        defer { close(pasta) }
        let temporario = ".trupe-\(UUID().uuidString)"
        let d = openat(pasta, temporario, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard d >= 0 else { throw ErroArquivo.sistema(errno) }
        defer { close(d); unlinkat(pasta, temporario, 0) }
        try gravar(novo, em: d)
        guard fchmod(d, modo & 0o777) == 0, fsync(d) == 0 else { throw ErroArquivo.sistema(errno) }
        // Inteiro ou nada: quem olhar a pasta nunca vê o arquivo pela metade.
        guard renameatx_np(pasta, temporario, pasta, nome, UInt32(RENAME_EXCL)) == 0 else {
            let n = errno; if n == EEXIST { throw ErroArquivo.mudou(atual: try interpretar(ler(nome, em: pasta, ate: limite))) }
            throw ErroArquivo.sistema(n)
        }
        return salvo
    }

    // MARK: disco

    /// O caminho sem atalhos, recusado se sair do projeto.
    static func real(_ arquivo: URL, dentroDe projeto: URL) throws -> String {
        func resolver(_ u: URL) throws -> String {
            guard let r = realpath(u.path, nil) else { throw ErroArquivo.sistema(errno) }
            defer { free(r) }
            return String(cString: r)
        }
        let raiz = try resolver(projeto), caminho = try resolver(arquivo)
        guard caminho == raiz || caminho.utf8.starts(with: (raiz == "/" ? raiz : raiz + "/").utf8) else { throw ErroArquivo.fora }
        return caminho
    }
    static func ler(_ caminho: String, em pasta: Int32 = AT_FDCWD, ate limite: Int) throws -> Data {
        let d = try descritor(caminho, em: pasta); defer { close(d) }
        return try ler(d, ate: limite)
    }
    /// Espera um caminho de `real`: um atalho que aparecer depois da conferência não é seguido.
    private static func descritor(_ caminho: String, em pasta: Int32) throws -> Int32 {
        let d = openat(pasta, caminho, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard d >= 0 else { throw ErroArquivo.sistema(errno) }
        return d
    }
    private static func ler(_ d: Int32, ate limite: Int) throws -> Data {
        var s = stat()
        guard fstat(d, &s) == 0 else { throw ErroArquivo.sistema(errno) }
        guard s.st_mode & S_IFMT == S_IFREG else { throw ErroArquivo.binario }
        guard s.st_size <= limite else { throw ErroArquivo.grande }
        guard let dados = try? FileHandle(fileDescriptor: d, closeOnDealloc: false).read(upToCount: limite + 1) ?? Data() else { throw ErroArquivo.falhou(EIO) }
        // Pode ter crescido durante a leitura.
        guard dados.count <= limite else { throw ErroArquivo.grande }
        return dados
    }
    private static func gravar(_ dados: Data, em d: Int32) throws {
        try dados.withUnsafeBytes { b in
            var feito = 0
            while feito < b.count {
                let n = write(d, b.baseAddress! + feito, b.count - feito)
                if n >= 0 { feito += n } else if errno != EINTR { throw ErroArquivo.sistema(errno) }
            }
        }
    }

    // MARK: texto

    /// `lido` vale quando o texto novo não diz mais como o arquivo era: sem nenhuma quebra ou sem nenhum acento.
    static func interpretar(_ d: Data, antes lido: TextoLido? = nil) throws -> TextoLido {
        let (cru, codificacao) = try decodificar(d, antes: lido?.codificacao)
        var quebra = 0, retorno = 0, juntos = 0, anterior: UInt8 = 0
        for b in cru.utf8 {
            if b == 13 { retorno += 1 } else if b == 10 { quebra += 1; if anterior == 13 { juntos += 1 } }
            anterior = b
        }
        let fim: FimDeLinha = quebra + retorno == 0 ? lido?.fimDeLinha ?? .lf : retorno == 0 ? .lf : juntos == quebra && juntos == retorno ? .crlf : .misturado
        let texto = fim == .crlf ? quebras(cru, crlf: false) : cru
        return TextoLido(texto: texto, marca: Videos.soma(d), codificacao: codificacao, fimDeLinha: fim, soLeitura: (try? codificar(texto, codificacao, fim)) != d)
    }
    static func decodificar(_ d: Data, antes: Codificacao? = nil) throws -> (String, Codificacao) {
        for c in (antes.map { [$0] } ?? []) + Codificacao.allCases where d.starts(with: c.marca) {
            guard let t = String(data: d.dropFirst(c.marca.count), encoding: c.sistema) else { continue }
            // Windows-1252 lê quase qualquer coisa: um caractere de controle mostra que não era texto.
            let estranho = t.utf8.contains { $0 == 0 || c == .windows1252 && $0 < 32 && ![9, 10, 12, 13, 26, 27].contains($0) }
            if estranho { break }
            return (t, c)
        }
        throw ErroArquivo.binario
    }
    private static func codificar(_ texto: String, _ c: Codificacao, _ fim: FimDeLinha) throws -> Data {
        // Texto colado de outro lugar entra com a quebra de linha do arquivo.
        var t = fim == .misturado ? texto : quebras(texto, crlf: fim == .crlf)
        // "é" pode vir como "e" mais acento, que essa codificação não tem.
        if c == .windows1252 { t = t.precomposedStringWithCanonicalMapping }
        guard let d = t.data(using: c.sistema) else {
            throw ErroArquivo.naoCabe(t.first { !$0.isASCII && String($0).data(using: c.sistema) == nil }.map(String.init) ?? "?")
        }
        return Data(c.marca) + d
    }
    /// Byte a byte: para `String`, "\r\n" é uma letra só, e procurar "\n" não acharia essa quebra.
    private static func quebras(_ t: String, crlf: Bool) -> String {
        var r: [UInt8] = [], antes: UInt8 = 0
        r.reserveCapacity(t.utf8.count)
        for b in t.utf8 {
            if b == 10 {
                if antes == 13 { r.removeLast() }
                if crlf { r.append(13) }
            }
            r.append(b); antes = b
        }
        return String(decoding: r, as: UTF8.self)
    }
}
