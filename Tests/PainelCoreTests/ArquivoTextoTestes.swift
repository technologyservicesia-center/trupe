import Foundation
import Testing
@testable import PainelCore

/// Um projeto de mentira em pasta temporária, com um lugar "fora" ao lado. Some no fim do teste.
final class ProjetoDeTeste: Sendable {
    let base: URL
    var pasta: URL { base.appending(path: "projeto") }
    var fora: URL { base.appending(path: "fora") }
    init() throws {
        base = PastaDeTeste.nova("codigo", real: true)
        for p in [pasta, fora] { try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true) }
    }
    deinit { try? FileManager.default.removeItem(at: base) }
    @discardableResult func criar(_ nome: String, _ d: Data) throws -> URL {
        let u = pasta.appending(path: nome)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try d.write(to: u); return u
    }
    @discardableResult func criar(_ nome: String, _ t: String = "x") throws -> URL { try criar(nome, Data(t.utf8)) }
    func atalho(_ nome: String, para destino: URL) throws -> URL {
        let u = pasta.appending(path: nome); try FileManager.default.createSymbolicLink(at: u, withDestinationURL: destino); return u
    }
    func modo(_ u: URL, _ m: mode_t? = nil) -> mode_t {
        if let m { chmod(u.path, m) }
        var s = stat(); lstat(u.path, &s); return s.st_mode & 0o7777
    }
    func nomes(_ u: URL? = nil) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: (u ?? pasta).path).sorted() }
    /// Lista de acesso, como a que o Finder grava em Compartilhamento e Permissões.
    func acesso(_ u: URL, _ mudanca: String...) throws -> String {
        func rodar(_ programa: String, _ a: [String]) throws -> String {
            let p = Process(), saida = Pipe(); p.executableURL = URL(filePath: programa); p.arguments = a; p.standardOutput = saida
            try p.run(); let d = saida.fileHandleForReading.readDataToEndOfFile(); p.esperarFim(); return String(decoding: d, as: UTF8.self)
        }
        if !mudanca.isEmpty { _ = try rodar("/bin/chmod", mudanca + [u.path]) }
        return try rodar("/bin/ls", ["-le", u.path])
    }
}

@Suite struct ArquivoTextoTestes {
    let p: ProjetoDeTeste
    init() throws { p = try ProjetoDeTeste() }
    func abrir(_ u: URL) throws -> TextoLido { try ArquivoTexto.abrir(u, dentroDe: p.pasta) }
    @discardableResult func salvar(_ t: String, _ l: TextoLido, _ u: URL, antesDeTrocar: () throws -> Void = {}) throws -> TextoLido {
        try ArquivoTexto.salvar(t, lido: l, em: u, dentroDe: p.pasta, antesDeTrocar: antesDeTrocar)
    }

    static let gravacoes: [(Data, Codificacao, FimDeLinha)] = [
        (Data("ação\nfim".utf8), .utf8, .lf), (Data("ação 🎭\r\nfim\r\n".utf8), .utf8, .crlf), (Data(), .utf8, .lf), (Data("e\u{301} e é\n".utf8), .utf8, .lf),
        (Data("um\r\ndois\ntrês\r".utf8), .utf8, .misturado), (Data("mac\rantigo\r".utf8), .utf8, .misturado), (Data("a\r\r\nb\r\n".utf8), .utf8, .misturado), (Data([0xEF, 0xBB, 0xBF]) + Data("ç\r\n".utf8), .utf8ComMarca, .crlf),
        (Data([0xFF, 0xFE]) + "ção 🎭\r\nx".data(using: .utf16LittleEndian)!, .utf16LE, .crlf), (Data([0xFE, 0xFF]) + "ção\nx".data(using: .utf16BigEndian)!, .utf16BE, .lf),
        (Data([0x63, 0xE7, 0x80, 13, 10, 0x93, 0x94]), .windows1252, .crlf),
    ]
    @Test(arguments: gravacoes) func idaEVoltaNaoMudaNenhumByte(_ d: Data, _ c: Codificacao, _ f: FimDeLinha) throws {
        let u = try p.criar("a.txt", d), l = try abrir(u)
        #expect(l.codificacao == c && l.fimDeLinha == f && !l.soLeitura)
        #expect(f == .misturado || !l.texto.utf8.contains(13))
        #expect(try salvar(l.texto, l, u) == l)
        #expect(try Data(contentsOf: u) == d)
        // Com uma edição, só ela muda.
        let n = try salvar(l.texto + "\nz", l, u), esperado = d + Data((f == .crlf ? "\r\nz" : "\nz").data(using: c.sistema)!)
        #expect(try Data(contentsOf: u) == esperado && n == abrir(u) && n.codificacao == c)
        #expect(try p.nomes() == ["a.txt"])
    }
    @Test func todosOsBytesDoWindows1252() throws {
        let semLetra: Set<UInt8> = [0x81, 0x8D, 0x8F, 0x90, 0x9D], u = try p.criar("a.txt", Data((UInt8(32)...255).filter { !semLetra.contains($0) })), l = try abrir(u)
        #expect(l.codificacao == .windows1252 && !l.soLeitura && l.texto.contains("€") && l.texto.contains("ÿ"))
        #expect(throws: ErroArquivo.binario) { try abrir(p.criar("b.txt", Data([0xE7, 0x81]))) }
    }
    @Test func quebrasNovasSeguemAsDoArquivo() throws {
        let u = try p.criar("a.cs", "um\r\ndois\r\n"), l = try abrir(u)
        #expect(Array(l.texto.utf8) == Array("um\ndois\n".utf8))
        try salvar("um\nnova\ncolada\r\ndois\n", l, u); #expect(try Data(contentsOf: u) == Data("um\r\nnova\r\ncolada\r\ndois\r\n".utf8))
        let v = try p.criar("b.ts", "um\n"); try salvar("um\ncolada\r\n", abrir(v), v); #expect(try Data(contentsOf: v) == Data("um\ncolada\n".utf8))
    }
    /// Um arquivo esvaziado e preenchido depois continua como era.
    @Test func semQuebraNemAcentoMantemOFormato() throws {
        let u = try p.criar("a.cs", "um\r\n"), v = try p.criar("b.txt", Data([0xE7])), w = try p.criar("c.txt", "um\r\ndois\n")
        try salvar("a\nb", salvar("", abrir(u), u), u); #expect(try Data(contentsOf: u) == Data("a\r\nb".utf8))
        try salvar("ç", salvar("c", abrir(v), v), v); #expect(try Data(contentsOf: v) == Data([0xE7]))
        // Sem a quebra diferente, o misturado passa a CRLF.
        let l = try salvar("um\r\ndois\r\n", abrir(w), w); #expect(l.fimDeLinha == .crlf && l.texto == "um\ndois\n")
        try salvar(l.texto, l, w); #expect(try Data(contentsOf: w) == Data("um\r\ndois\r\n".utf8))
    }
    @Test func textoQueNaoAbririaDeNovoNaoEGravado() throws {
        let u = try p.criar("a.txt", "um"), l = try abrir(u)
        #expect(throws: ErroArquivo.binario) { try salvar("a\0b", l, u) }
        #expect(try String(contentsOf: u, encoding: .utf8) == "um" && p.nomes() == ["a.txt"])
    }
    /// Um byte sobrando ou uma segunda marca no começo se perderiam ao regravar.
    @Test(arguments: [Data([0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF, 0x61]), Data([0xFF, 0xFE, 0x61, 0, 0x62])]) func oQueNaoVoltaIgualESoLeitura(_ d: Data) throws {
        let u = try p.criar("a.txt", d), l = try abrir(u)
        #expect(l.soLeitura); #expect(throws: ErroArquivo.soLeitura) { try salvar(l.texto, l, u) }
        #expect(try Data(contentsOf: u) == d)
    }
    @Test func caractereQueNaoCabeNaCodificacao() throws {
        let d = Data([0xE7, 10]), u = try p.criar("a.txt", d), l = try abrir(u)
        #expect(throws: ErroArquivo.naoCabe("→")) { try salvar("ç é → 🎭", l, u) }
        #expect(try Data(contentsOf: u) == d && p.nomes() == ["a.txt"])
        try salvar("e\u{301}", l, u); #expect(try Data(contentsOf: u) == Data([0xE9]))
    }
    @Test func grandeOuBinarioNaoAbre() throws {
        let cheio = Data(repeating: 97, count: ArquivoTexto.limite), u = try p.criar("a.txt", cheio), l = try abrir(u)
        #expect(l.texto.utf8.count == cheio.count); #expect(throws: ErroArquivo.grande) { try salvar(l.texto + "b", l, u) }
        #expect(throws: ErroArquivo.grande) { try abrir(p.criar("b.txt", cheio + [97])) }
        for d in [Data([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0, 0]), Data("a\0b".utf8), Data([0xFF, 0xFE, 0, 0, 0x61, 0, 0, 0]), Data([0x1F, 0x8B, 8, 0xE7])] {
            #expect(throws: ErroArquivo.binario) { try abrir(p.criar("c.txt", d)) }
        }
        #expect(throws: ErroArquivo.binario) { try abrir(p.pasta) }
        // Um cano sem ninguém escrevendo travaria a leitura para sempre.
        let cano = p.pasta.appending(path: "cano"); mkfifo(cano.path, 0o600); #expect(throws: ErroArquivo.binario) { try abrir(cano) }
        #expect(throws: ErroArquivo.sumiu) { try abrir(p.pasta.appending(path: "nada.txt")) }
    }
    @Test(arguments: [mode_t(0o755), 0o600, 0o664]) func mantemPermissoesEEtiquetas(_ m: mode_t) throws {
        let u = try p.criar("a.sh", "#!/bin/sh\n"); _ = p.modo(u, m); setxattr(u.path, "local.teste", "oi", 2, 0, 0)
        #expect(try p.acesso(u, "+a", "everyone deny writeextattr").contains("deny writeextattr"))
        try salvar("#!/bin/sh\necho oi\n", abrir(u), u)
        #expect(p.modo(u) == m && getxattr(u.path, "local.teste", nil, 0, 0, 0) == 2)
        #expect(try p.acesso(u).contains("deny writeextattr") && String(contentsOf: u, encoding: .utf8).hasSuffix("echo oi\n"))
    }

    @Test func mudancaDeForaViraConflito() throws {
        let u = try p.criar("a.txt", "um"), l = try abrir(u)
        try Data("de fora".utf8).write(to: u)
        let atual = try abrir(u)
        #expect(throws: ErroArquivo.mudou(atual: atual)) { try salvar("meu", l, u) }
        #expect(try String(contentsOf: u, encoding: .utf8) == "de fora" && p.nomes() == ["a.txt"])
        // "Ficar com a minha": salva de novo a partir do que está no disco.
        try salvar("meu", atual, u); #expect(try String(contentsOf: u, encoding: .utf8) == "meu")
    }
    /// Entre a conferência e a troca ainda cabe uma gravação, no mesmo arquivo ou com outro no lugar.
    @Test(arguments: [false, true]) func mudancaNoUltimoInstanteViraConflito(_ outroArquivo: Bool) throws {
        let u = try p.criar("a.txt", "um"), l = try abrir(u); _ = p.modo(u, 0o640)
        var numero = 0
        let e = #expect(throws: ErroArquivo.self) {
            try salvar("meu", l, u) {
                try Data("de fora".utf8).write(to: u, options: outroArquivo ? .atomic : [])
                numero = try FileManager.default.attributesOfItem(atPath: u.path)[.systemFileNumber] as? Int ?? 0
            }
        }
        guard case .mudou(let atual) = e else { Issue.record("\(String(describing: e))"); return }
        #expect(atual.texto == "de fora" && (try? abrir(u)) == atual)
        #expect(try FileManager.default.attributesOfItem(atPath: u.path)[.systemFileNumber] as? Int == numero && p.nomes() == ["a.txt"])
    }
    @Test func arquivoTrocadoNoUltimoInstante() throws {
        let u = try p.criar("a.txt", "um"), l = try abrir(u), segredo = p.fora.appending(path: "b.txt"); try Data("de fora".utf8).write(to: segredo)
        #expect(throws: ErroArquivo.fora) { try salvar("meu", l, u) { try FileManager.default.removeItem(at: u); _ = try p.atalho("a.txt", para: segredo) } }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: u.path) == segredo.path && String(contentsOf: segredo, encoding: .utf8) == "de fora")
        try FileManager.default.removeItem(at: u); try p.criar("a.txt", "um")
        #expect(throws: ErroArquivo.binario) { try salvar("meu", l, u) { try Data([0, 1]).write(to: u) } }
        #expect(try Data(contentsOf: u) == Data([0, 1])); try p.criar("a.txt", "um")
        #expect(throws: ErroArquivo.sumiu) { try salvar("meu", l, u) { try FileManager.default.removeItem(at: u) } }
        #expect(throws: ErroArquivo.sumiu) { try salvar("meu", l, u) }
        #expect(try p.nomes().isEmpty)
    }
    @Test func pastaQueMudaDeLugarNaoDeixaTemporario() throws {
        let u = try p.criar("a/b.txt", "um"), l = try abrir(u), nova = p.pasta.appending(path: "c")
        try salvar("dois", l, u) { try FileManager.default.moveItem(at: u.deletingLastPathComponent(), to: nova) }
        #expect(try p.nomes() == ["c"] && p.nomes(nova) == ["b.txt"] && String(contentsOf: nova.appending(path: "b.txt"), encoding: .utf8) == "dois")
    }

    @Test func semPermissaoNaoMudaNadaNemDeixaSobra() throws {
        let u = try p.criar("a/b.txt", "um"), pasta = u.deletingLastPathComponent(), l = try abrir(u)
        func recusa() throws {
            #expect(throws: ErroArquivo.semPermissao) { try salvar("dois", l, u) }
            #expect(try String(contentsOf: u, encoding: .utf8) == "um" && p.nomes(pasta) == ["b.txt"])
        }
        _ = p.modo(pasta, 0o500); try recusa(); _ = p.modo(pasta, 0o700)
        _ = p.modo(u, 0o444); try recusa(); _ = p.modo(u, 0o644)
        chflags(u.path, UInt32(UF_IMMUTABLE)); try recusa(); chflags(u.path, 0)
        // Se o temporário recebesse esta regra antes da troca, ninguém conseguiria apagá-lo.
        #expect(try p.acesso(u, "+a", "everyone deny delete").contains("deny delete")); try recusa(); _ = try p.acesso(u, "-N")
        _ = p.modo(u, 0o000); #expect(throws: ErroArquivo.semPermissao) { try abrir(u) }
    }
    @Test func falhaNoMeioNaoDeixaTemporario() throws {
        let u = try p.criar("a.txt", "um"), l = try abrir(u)
        var durante: [String] = []
        #expect(throws: CancellationError.self) { try salvar("dois", l, u) { durante = try p.nomes(); throw CancellationError() } }
        #expect(durante.count == 2 && durante.first?.hasPrefix(".trupe-") == true)
        #expect(try p.nomes() == ["a.txt"] && String(contentsOf: u, encoding: .utf8) == "um")
    }

    @Test func atalhoParaDentroGravaNoDestino() throws {
        let u = try p.criar("b/real.txt", "um"), a = try p.atalho("a.txt", para: u)
        try salvar("dois", abrir(a), a)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: a.path) == u.path && String(contentsOf: u, encoding: .utf8) == "dois")
        #expect(try p.nomes() == ["a.txt", "b"] && p.nomes(p.pasta.appending(path: "b")) == ["real.txt"])
    }
    @Test func nadaForaDoProjeto() throws {
        let u = p.fora.appending(path: "b.txt"); try Data("de fora".utf8).write(to: u)
        let vizinho = p.base.appending(path: "projeto-2"); try FileManager.default.createDirectory(at: vizinho, withIntermediateDirectories: true); try Data("x".utf8).write(to: vizinho.appending(path: "b.txt"))
        let l = try ArquivoTexto.abrir(u, dentroDe: p.fora)
        for a in [u, try p.atalho("a.txt", para: u), try p.atalho("pasta", para: p.fora).appending(path: "b.txt"), URL(filePath: p.pasta.path + "/../fora/b.txt"), vizinho.appending(path: "b.txt")] {
            #expect(throws: ErroArquivo.fora) { try abrir(a) }
            #expect(throws: ErroArquivo.fora) { try salvar("meu", l, a) }
        }
        #expect(throws: ErroArquivo.sumiu) { try abrir(p.atalho("quebrado", para: p.fora.appending(path: "nada"))) }
        #expect(try String(contentsOf: u, encoding: .utf8) == "de fora" && p.nomes(p.fora) == ["b.txt"])
        // O projeto em si pode ser aberto por um atalho.
        try p.criar("c.txt", "ok"); let porAtalho = p.fora.appending(path: "projeto"); try FileManager.default.createSymbolicLink(at: porAtalho, withDestinationURL: p.pasta)
        #expect(try ArquivoTexto.abrir(porAtalho.appending(path: "c.txt"), dentroDe: porAtalho).texto == "ok")
    }
    @Test func recriaSoOQueFoiApagado() throws {
        let u = try p.criar("b/a.sh", "um\r\ndois\r\n"); _ = p.modo(u, 0o700); let l = try abrir(u)
        func recriar(_ t: String) throws -> TextoLido { try ArquivoTexto.recriar(t, lido: l, modo: 0o700, em: u, dentroDe: p.pasta) }
        // Ainda está lá, ou outro tomou o nome: nada muda.
        try Data("de outro".utf8).write(to: u); let outro = try abrir(u)
        #expect(throws: ErroArquivo.mudou(atual: outro)) { try recriar("meu") }
        #expect(try String(contentsOf: u, encoding: .utf8) == "de outro" && p.nomes(p.pasta.appending(path: "b")) == ["a.sh"])
        try FileManager.default.removeItem(at: u); let novo = try recriar("um\nmeu\n")
        #expect(try Data(contentsOf: u) == Data("um\r\nmeu\r\n".utf8) && novo == abrir(u) && p.modo(u) == 0o700 && p.nomes(p.pasta.appending(path: "b")) == ["a.sh"])
        // Sem a pasta não há onde gravar; e nunca fora do projeto.
        try FileManager.default.removeItem(at: u.deletingLastPathComponent()); #expect(throws: ErroArquivo.sumiu) { try recriar("meu") }
        #expect(throws: ErroArquivo.fora) { try ArquivoTexto.recriar("meu", lido: l, modo: 0o600, em: p.fora.appending(path: "a.sh"), dentroDe: p.pasta) }; #expect(try p.nomes(p.fora).isEmpty)
    }
    @Test func errosTemTextoSimples() {
        for e in [ErroArquivo.grande, .binario, .soLeitura, .fora, .semPermissao, .sumiu, .naoCabe("→"), .falhou(ENOSPC), .falhou(ENOTSUP), .falhou(5)] { #expect(e.localizedDescription == e.errorDescription && e.errorDescription?.hasSuffix(".") == true) }
    }
}
