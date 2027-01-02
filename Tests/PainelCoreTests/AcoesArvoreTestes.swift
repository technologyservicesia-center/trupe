import Foundation
import Testing
@testable import PainelCore

/// Mexer nos arquivos pela árvore: nada é escrito por cima, nada sai do projeto e nada some sem passar pela Lixeira.
@Suite struct AcoesArvoreTestes {
    private let raiz = PastaDeTeste.nova("arvore-mexer")
    private var p: URL { raiz.appending(path: "loja") }
    init() throws {
        for (n, t) in ["loja/src/Total.ts": "um", "loja/src/telas/a.html": "a", "loja/.env.exemplo": "X=", "loja/.git/config": "g", "fora/segredo.txt": "fora"] {
            let u = raiz.appending(path: n); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(t.utf8).write(to: u)
        }
    }
    private func texto(_ n: String) -> String? { try? String(contentsOf: raiz.appending(path: n), encoding: .utf8) }
    private func nomes(_ n: String) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: raiz.appending(path: n).path).sorted() }

    @Test func criaSemEscreverPorCima() throws {
        let src = p.appending(path: "src")
        #expect(try AcoesArvore.criarArquivo(" novo.ts ", em: src, dentroDe: p).lastPathComponent == "novo.ts" && texto("loja/src/novo.ts") == "")
        #expect(try AcoesArvore.criarPasta("ação", em: p, dentroDe: p).lastPathComponent == "ação")
        #expect(throws: AcoesArvore.Erro.existe("Total.ts")) { try AcoesArvore.criarArquivo("Total.ts", em: src, dentroDe: p) }
        // O disco não diferencia maiúsculas: "total.ts" é o mesmo arquivo.
        #expect(throws: AcoesArvore.Erro.existe("total.ts")) { try AcoesArvore.criarArquivo("total.ts", em: src, dentroDe: p) }
        #expect(throws: AcoesArvore.Erro.existe("telas")) { try AcoesArvore.criarPasta("telas", em: src, dentroDe: p) }
        #expect(texto("loja/src/Total.ts") == "um")
    }
    @Test(arguments: ["", "  ", "a/b", "../x", ".", "..", ".git", ".GIT", ".DS_Store", "a\nb", "a\u{202E}b", "a\u{200B}b", "a:b", String(repeating: "é", count: 128)])
    func recusaNomeRuim(_ n: String) throws {
        #expect(throws: AcoesArvore.Erro.self) { try AcoesArvore.criarArquivo(n, em: p, dentroDe: p) }
        #expect(throws: AcoesArvore.Erro.self) { try AcoesArvore.criarPasta(n, em: p, dentroDe: p) }
        #expect(throws: AcoesArvore.Erro.self) { try AcoesArvore.renomear(p.appending(path: "src"), para: n, dentroDe: p) }
        #expect(try nomes("loja") == [".env.exemplo", ".git", "src"])
    }
    @Test func renomeia() throws {
        let u = p.appending(path: "src/Total.ts")
        // Só as maiúsculas mudam.
        #expect(try AcoesArvore.renomear(u, para: "total.ts", dentroDe: p).lastPathComponent == "total.ts" && nomes("loja/src") == ["telas", "total.ts"])
        try Data("dois".utf8).write(to: p.appending(path: "src/outro.ts"))
        #expect(throws: AcoesArvore.Erro.existe("outro.ts")) { try AcoesArvore.renomear(p.appending(path: "src/total.ts"), para: "outro.ts", dentroDe: p) }
        #expect(texto("loja/src/outro.ts") == "dois" && texto("loja/src/total.ts") == "um")
        try AcoesArvore.renomear(p.appending(path: "src"), para: "fonte", dentroDe: p); #expect(texto("loja/fonte/telas/a.html") == "a")
        #expect(throws: ErroArquivo.sumiu) { try AcoesArvore.renomear(p.appending(path: "nada.ts"), para: "x.ts", dentroDe: p) }
        #expect(throws: AcoesArvore.Erro.raiz) { try AcoesArvore.renomear(p, para: "outra", dentroDe: p) }
        #expect(throws: AcoesArvore.Erro.reservado(".git")) { try AcoesArvore.renomear(p.appending(path: ".git"), para: "x", dentroDe: p) }
        #expect(throws: AcoesArvore.Erro.reservado(".git")) { try AcoesArvore.renomear(p.appending(path: ".git/config"), para: "x", dentroDe: p) }
    }
    @Test func duplicaAoLado() throws {
        let u = p.appending(path: "src/Total.ts")
        #expect(try [1, 2, 3].map { _ in try AcoesArvore.duplicar(u, dentroDe: p).lastPathComponent } == ["Total-copia.ts", "Total-copia-2.ts", "Total-copia-3.ts"] && texto("loja/src/Total-copia-3.ts") == "um")
        #expect(try AcoesArvore.duplicar(p.appending(path: ".env.exemplo"), dentroDe: p).lastPathComponent == ".env-copia.exemplo")
        #expect(try AcoesArvore.duplicar(p.appending(path: "src"), dentroDe: p).lastPathComponent == "src-copia" && texto("loja/src-copia/telas/a.html") == "a")
        // O Git ignora "src/.env", e não a cópia dele.
        try Data("SENHA=inventada".utf8).write(to: p.appending(path: "src/telas/.env")); #expect(throws: AcoesArvore.Erro.comSenha(".env")) { try AcoesArvore.duplicar(p.appending(path: "src"), dentroDe: p) }
    }
    /// Um atalho é mexido como atalho, e uma pasta que leva para fora do projeto não recebe nada.
    @Test func naoSaiDoProjeto() throws {
        let f = FileManager.default, atalho = p.appending(path: "atalho"), fora = raiz.appending(path: "fora")
        try f.createSymbolicLink(at: atalho, withDestinationURL: fora)
        #expect(throws: ErroArquivo.fora) { try AcoesArvore.criarArquivo("x.txt", em: atalho, dentroDe: p) }
        #expect(throws: ErroArquivo.fora) { try AcoesArvore.criarPasta("x", em: atalho, dentroDe: p) }
        #expect(throws: ErroArquivo.fora) { try AcoesArvore.renomear(atalho.appending(path: "segredo.txt"), para: "x", dentroDe: p) }
        #expect(throws: ErroArquivo.fora) { try AcoesArvore.duplicar(atalho.appending(path: "segredo.txt"), dentroDe: p) }
        #expect(throws: ErroArquivo.fora) { try AcoesArvore.lixeira(atalho.appending(path: "segredo.txt"), dentroDe: p, mandar: { _ in Issue.record("não podia") }) }
        #expect(throws: ErroArquivo.fora) { try AcoesArvore.criarArquivo("x.txt", em: p.appending(path: "../fora"), dentroDe: p) }
        let novo = try AcoesArvore.renomear(atalho, para: "link", dentroDe: p), copia = try AcoesArvore.duplicar(novo, dentroDe: p)
        #expect(try f.destinationOfSymbolicLink(atPath: novo.path) == fora.path && f.destinationOfSymbolicLink(atPath: copia.path) == fora.path && nomes("fora") == ["segredo.txt"])
        var foi: URL?; try AcoesArvore.lixeira(novo, dentroDe: p) { foi = $0 }
        #expect(foi?.lastPathComponent == "link" && texto("fora/segredo.txt") == "fora")
    }
    @Test func lixeiraSoComOQueExiste() throws {
        var foram: [String] = []
        try AcoesArvore.lixeira(p.appending(path: "src/telas"), dentroDe: p) { foram.append($0.lastPathComponent) }
        #expect(throws: ErroArquivo.sumiu) { try AcoesArvore.lixeira(p.appending(path: "nada"), dentroDe: p) { foram.append($0.lastPathComponent) } }
        #expect(throws: AcoesArvore.Erro.raiz) { try AcoesArvore.lixeira(p, dentroDe: p) { foram.append($0.lastPathComponent) } }
        #expect(throws: AcoesArvore.Erro.raiz) { try AcoesArvore.lixeira(p.appending(path: "src/.."), dentroDe: p) { foram.append($0.lastPathComponent) } }
        #expect(foram == ["telas"])
    }
    /// A Lixeira de verdade do macOS, com um atalho inventado: vai o atalho, e não a pasta dele. O teste traz de volta o que mandou.
    @Test func lixeiraDeVerdade() throws {
        let f = FileManager.default, u = p.appending(path: "trupe-teste-\(UUID().uuidString)"), fora = raiz.appending(path: "fora")
        try f.createSymbolicLink(at: u, withDestinationURL: fora); var destino: NSURL?
        try AcoesArvore.lixeira(u, dentroDe: p) { try f.trashItem(at: $0, resultingItemURL: &destino) }
        let d = try #require(destino as URL?); defer { try? f.removeItem(at: d) }
        #expect(d.lastPathComponent == u.lastPathComponent); #expect(try nomes("fora") == ["segredo.txt"]); #expect((try? f.destinationOfSymbolicLink(atPath: u.path)) == nil)
    }
}
