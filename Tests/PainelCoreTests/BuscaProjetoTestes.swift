import Foundation
import Testing
@testable import PainelCore

@Suite struct BuscaProjetoTestes {
    let p: ProjetoDeTeste
    init() throws { p = try ProjetoDeTeste() }
    func buscar(_ t: String) -> [ResultadoBusca] { BuscaProjeto(projeto: p.pasta).procurar(t).achados }

    @Test func achaSemDiferenciarMaiusculasNemAcentos() throws {
        try p.criar("src/a.swift", "let x = 1\n\n\tfunc PaginaÇÃO() {}\nlet paginacao = paginacao\n"); try p.criar("b.js", "PAGINACAO\r\nnada\r\npaginac\u{327}a\u{303}o"); try p.criar("c.txt", "nada")
        for t in ["paginação", "PAGINACAO", "Paginac\u{327}a\u{303}o\n"] {
            let r = buscar(t)
            #expect(r.map(\.id) == ["src/a.swift:3", "src/a.swift:4", "b.js:1", "b.js:3"])
            #expect(r.map(\.trecho) == ["func PaginaÇÃO() {}", "let paginacao = paginacao", "PAGINACAO", "paginação"])
            #expect(r.first?.arquivo.path == p.pasta.path + "/src/a.swift")
        }
        #expect(buscar("").isEmpty && buscar(" \n").isEmpty && buscar("não tem isso").isEmpty)
        #expect(BuscaProjeto(projeto: p.pasta.appending(path: "nada")).procurar("x").achados.isEmpty)
    }
    @Test func sinaisDeCodigoValemComoSao() throws {
        try p.criar("a.txt", "a^b `x` ~/y .* [z]\n"); try p.criar("b.txt", "é a^b `x` ~/y .* [z]\n")
        for t in ["a^b", "`x`", "~/y", ".*", "[z]"] { #expect(buscar(t).map(\.lugar) == ["a.txt", "b.txt"], "\(t)") }
        #expect(buscar("a.b").isEmpty)
    }
    @Test func leAsOutrasCodificacoes() throws {
        try p.criar("a.txt", Data([10, 0x41, 0xE7, 0xE3, 0x6F])); try p.criar("b.txt", Data([0xFF, 0xFE]) + "x\r\nAção".data(using: .utf16LittleEndian)!); try p.criar("c.txt", Data([0xEF, 0xBB, 0xBF]) + Data("ação".utf8))
        #expect(buscar("acao").map(\.id) == ["a.txt:2", "b.txt:2", "c.txt:1"] && buscar("acao").map(\.trecho) == ["Ação", "Ação", "ação"])
    }
    /// O conteúdo de um arquivo de segredo não pode aparecer nem por um atalho de outro nome.
    @Test func semSegredosPacotesBinariosNemAtalhos() throws {
        let t = "CHAVE=inventada-123"
        for n in [".env", ".env.local", "certs/loja.pem", "credentials.json", "id_rsa", "node_modules/x/a.js", "api/node_modules/a.js", ".git/config", ".build/a.txt", "dist/a.js"] { try p.criar(n, t) }
        try p.criar("foto.dat", Data(t.utf8) + [0]); try p.criar("foto2.dat", Data(t.utf8) + [0, 0xE7]); try p.criar("grande.log", Data(t.utf8) + Data(repeating: 10, count: 1024 * 1024))
        try Data(t.utf8).write(to: p.fora.appending(path: "a.txt"))
        _ = try p.atalho("leia.txt", para: p.pasta.appending(path: ".env")); _ = try p.atalho("fora.txt", para: p.fora.appending(path: "a.txt")); _ = try p.atalho("pasta", para: p.fora); _ = try p.atalho("volta", para: p.pasta)
        #expect(buscar("inventada").isEmpty)
        try p.criar(".env.example", t); try p.criar("src/a.js", t); try p.criar("justo.log", Data(t.utf8) + Data(repeating: 10, count: 1024 * 1024 - t.utf8.count))
        #expect(buscar("inventada").map(\.id) == ["src/a.js:1", ".env.example:1", "justo.log:1"])
    }
    @Test func paraNoLimiteEAvisa() throws {
        try p.criar("a.txt", String(repeating: "alvo alvo\n", count: BuscaProjeto.limite - 1)); try p.criar("b.txt", "alvo")
        var r = BuscaProjeto(projeto: p.pasta).procurar("alvo")
        #expect(r.achados.count == BuscaProjeto.limite && !r.mais && r.achados.last?.id == "b.txt:1")
        try p.criar("c.txt", "alvo"); r = BuscaProjeto(projeto: p.pasta).procurar("alvo")
        #expect(r.achados.count == BuscaProjeto.limite && r.mais && Set(r.achados.map(\.id)).count == BuscaProjeto.limite)
    }
    @Test func linhaCompridaECortadaEmVoltaDoAchado() throws {
        try p.criar("a.min.js", String(repeating: "x", count: 5000) + "Âlvo" + String(repeating: "y", count: 5000)); try p.criar("b.js", "alvo" + String(repeating: "z", count: 500))
        let r = buscar("alvo").map(\.trecho)
        #expect(r.first == "…" + String(repeating: "x", count: 60) + "Âlvo" + String(repeating: "y", count: 136) + "…" && r.last == "alvo" + String(repeating: "z", count: 196) + "…")
    }

    @Test func canceladaAntesNaoLeNada() async throws {
        try p.criar("a.txt", "alvo")
        let b = BuscaProjeto(projeto: p.pasta), t = Task { while !Task.isCancelled { await Task.yield() }; return b.procurar("alvo").achados.count }
        t.cancel(); #expect(await t.value == 0)
    }
    @Test func canceladaNoMeioPara() async throws {
        for n in ["a/1.txt", "a/2.txt", "b/3.txt", "4.txt"] { try p.criar(n) }
        let b = BuscaProjeto(projeto: p.pasta)
        let vistos = await Task { var v: [String] = []; b.percorrer { _, lugar in v.append(lugar); withUnsafeCurrentTask { $0?.cancel() }; return true }; return v }.value
        #expect(vistos == ["a/1.txt"])
        var todos: [String] = []; b.percorrer { _, lugar in todos.append(lugar); return true }
        #expect(todos == ["a/1.txt", "a/2.txt", "b/3.txt", "4.txt"])
    }
}
