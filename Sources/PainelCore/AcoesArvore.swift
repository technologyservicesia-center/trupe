import Foundation

/// Cria, renomeia, duplica e manda para a Lixeira o que está na árvore de um projeto. Nunca escreve por cima de nada nem sai da pasta do projeto.
public enum AcoesArvore {
    public enum Erro: LocalizedError, Equatable {
        case vazio, invalido, reservado(String), comprido, existe(String), raiz, comSenha(String)
        public var errorDescription: String? {
            switch self {
            case .vazio: "Escreva um nome."
            case .invalido: "O nome não pode ter barra, dois-pontos nem caractere invisível."
            case .reservado(let n): "O nome \(n) é usado pelo próprio sistema."
            case .comprido: "Este nome é comprido demais."
            case .existe(let n): "Já existe \(n) nesta pasta."
            case .comSenha(let n): "Ela tem um arquivo que costuma guardar senha, \(n), e a cópia poderia ir para o Git sem querer. Duplique pelo Finder, se for isso mesmo."
            case .raiz: "Esta é a pasta do projeto inteiro. Mude por fora da Trupe."
            }
        }
    }

    /// O nome sem espaço nas pontas, ou por que não serve.
    public static func conferir(_ nome: String) throws -> String {
        let n = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { throw Erro.vazio }
        guard !n.unicodeScalars.contains(where: { "/:".unicodeScalars.contains($0) || [.control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned].contains($0.properties.generalCategory) }) else { throw Erro.invalido }
        guard n != ".", n != "..", !ArvoreProjeto.escondidos.contains(n.lowercased()) else { throw Erro.reservado(n) }
        guard n.utf8.count <= 255 else { throw Erro.comprido }
        return n
    }

    @discardableResult public static func criarArquivo(_ nome: String, em pasta: URL, dentroDe projeto: URL) throws -> URL {
        let n = try conferir(nome)
        try naPasta(pasta, projeto) { p, _ in
            let d = openat(p, n, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644); guard d >= 0 else { throw erro(errno, n) }; close(d)
        }
        return pasta.appending(path: n)
    }
    @discardableResult public static func criarPasta(_ nome: String, em pasta: URL, dentroDe projeto: URL) throws -> URL {
        let n = try conferir(nome)
        try naPasta(pasta, projeto) { p, _ in guard mkdirat(p, n, 0o755) == 0 else { throw erro(errno, n) } }
        return pasta.appending(path: n)
    }
    @discardableResult public static func renomear(_ u: URL, para nome: String, dentroDe projeto: URL) throws -> URL {
        let n = try conferir(nome), velho = try nomeDe(u, projeto), pasta = u.deletingLastPathComponent()
        guard n != velho else { return u }
        try naPasta(pasta, projeto) { p, _ in
            if renameatx_np(p, velho, p, n, UInt32(RENAME_EXCL)) == 0 { return }
            let e = errno
            // De "Total.ts" para "total.ts": o disco diz que já existe, mas é o próprio arquivo.
            guard e == EEXIST, velho.compare(n, options: .caseInsensitive) == .orderedSame, mesmo(p, velho, n), renameat(p, velho, p, n) == 0 else { throw erro(e, n) }
        }
        return pasta.appending(path: n)
    }
    /// A cópia fica ao lado: "total-copia.ts", depois "total-copia-2.ts".
    @discardableResult public static func duplicar(_ u: URL, dentroDe projeto: URL) throws -> URL {
        // O Git pode ignorar "api/.env" e não ignorar "api-copia/.env".
        if let d = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil) {
            for case let x as URL in d where ArquivoSensivel.motivo(x.lastPathComponent) != nil { throw Erro.comSenha(LeitorCompose.limpar(x.lastPathComponent)) }
        }
        let velho = try nomeDe(u, projeto), pasta = u.deletingLastPathComponent(), fim = (velho as NSString).pathExtension, corpo = (velho as NSString).deletingPathExtension
        return try naPasta(pasta, projeto) { p, caminho in
            for i in 1...999 {
                let n = try conferir("\(corpo)-copia\(i == 1 ? "" : "-\(i)")\(fim.isEmpty ? "" : "." + fim)")
                if clonefileat(p, velho, p, n, UInt32(CLONE_NOFOLLOW)) == 0 { return pasta.appending(path: n) }
                let e = errno; if e == EEXIST { continue }
                // Um disco de fora pode não saber clonar: copia do jeito comum, que também não escreve por cima.
                guard e == ENOTSUP || e == EXDEV || e == EINVAL else { throw erro(e, n) }
                do { try FileManager.default.copyItem(atPath: caminho + "/" + velho, toPath: caminho + "/" + n); return pasta.appending(path: n) }
                catch CocoaError.fileWriteFileExists { continue } catch { throw doSistema(error, n) }
            }
            throw Erro.existe(velho)
        }
    }
    /// Um atalho vai ele mesmo, e não aquilo para onde aponta.
    public static func lixeira(_ u: URL, dentroDe projeto: URL, mandar: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        let n = try nomeDe(u, projeto)
        try naPasta(u.deletingLastPathComponent(), projeto) { p, caminho in
            var s = stat(); guard fstatat(p, n, &s, AT_SYMLINK_NOFOLLOW) == 0 else { throw erro(errno, n) }
            do { try mandar(URL(filePath: caminho).appending(path: n)) } catch let e as ErroArquivo { throw e } catch { throw doSistema(error, n) }
        }
    }

    // MARK: apoio

    private static func nomeDe(_ u: URL, _ projeto: URL) throws -> String {
        let n = u.lastPathComponent
        guard u.standardizedFileURL.path != projeto.standardizedFileURL.path, n != "/", n != "..", n != "." else { throw Erro.raiz }
        guard !ArvoreProjeto.escondidos.contains(n.lowercased()) else { throw Erro.reservado(n) }
        return n
    }
    /// Tudo é feito a partir da pasta já aberta e conferida: trocá-la por um atalho no meio não leva a outro lugar.
    private static func naPasta<T>(_ pasta: URL, _ projeto: URL, _ fazer: (Int32, String) throws -> T) throws -> T {
        let caminho = try ArquivoTexto.real(pasta, dentroDe: projeto)
        guard !caminho.split(separator: "/").dropFirst(try ArquivoTexto.real(projeto, dentroDe: projeto).split(separator: "/").count).contains(where: { $0.lowercased() == ".git" }) else { throw Erro.reservado(".git") }
        let p = open(caminho, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC); guard p >= 0 else { throw ErroArquivo.sistema(errno) }
        defer { close(p) }
        return try fazer(p, caminho)
    }
    private static func mesmo(_ p: Int32, _ a: String, _ b: String) -> Bool {
        var x = stat(), y = stat()
        return fstatat(p, a, &x, AT_SYMLINK_NOFOLLOW) == 0 && fstatat(p, b, &y, AT_SYMLINK_NOFOLLOW) == 0 && x.st_ino == y.st_ino && x.st_dev == y.st_dev
    }
    private static func erro(_ n: Int32, _ nome: String) -> any Error {
        switch n {
        case EEXIST, ENOTEMPTY: Erro.existe(nome)
        case ENAMETOOLONG: Erro.comprido
        default: ErroArquivo.sistema(n)
        }
    }
    private static func doSistema(_ e: any Error, _ nome: String) -> any Error { ((e as NSError).userInfo[NSUnderlyingErrorKey] as? NSError).map { erro(Int32($0.code), nome) } ?? e }
}
