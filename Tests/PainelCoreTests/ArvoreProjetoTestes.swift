import Foundation
import Testing
@testable import PainelCore

@Suite struct ArvoreProjetoTestes {
    let p: ProjetoDeTeste
    init() throws { p = try ProjetoDeTeste() }
    func listar(_ nome: String? = nil) throws -> [ItemArvore] { try ArvoreProjeto.listar(nome.map { p.pasta.appending(path: $0) } ?? p.pasta, dentroDe: p.pasta) }

    @Test func pastasPrimeiroNaOrdemDoFinder() throws {
        for n in ["item10.txt", "item2.txt", "Água.txt", "zebra.txt", ".gitignore", ".git/config", ".DS_Store", "src/a/b.txt", "Docs/x"] { try p.criar(n) }
        let l = try listar()
        #expect(l.map(\.nome) == ["Docs", "src", ".gitignore", "Água.txt", "item2.txt", "item10.txt", "zebra.txt"])
        #expect(l.map(\.pasta) == [true, true, false, false, false, false, false] && l.filter(\.expande).count == 2)
        #expect(l[1].url.path == p.pasta.path + "/src")
        #expect(try listar("src").map(\.nome) == ["a"])
        // Numa cópia de trabalho do git, ".git" é um arquivo.
        try p.criar("copia/.git"); #expect(try listar("copia").isEmpty)
    }
    @Test func marcaAsPesadas() throws {
        for n in ["node_modules/x", ".build/x", "Build/x", "obj/x", "src/x"] { try p.criar(n) }
        try p.criar("dist")
        let l = try listar()
        #expect(Set(l.filter(\.pesada).map(\.nome)) == ["node_modules", ".build", "Build", "obj"] && l.allSatisfy { $0.expande == $0.pasta })
        #expect(try listar("node_modules").map(\.nome) == ["x"])
    }
    @Test func atalhoDePastaNaoExpande() throws {
        try p.criar("src/x"); try Data("x".utf8).write(to: p.fora.appending(path: "y"))
        _ = try p.atalho("dentro", para: p.pasta.appending(path: "src")); _ = try p.atalho("volta", para: p.pasta); _ = try p.atalho("sai", para: p.fora); _ = try p.atalho("quebrado", para: p.fora.appending(path: "nada"))
        let l = try listar()
        #expect(l.map(\.nome) == ["dentro", "sai", "src", "volta", "quebrado"] && l.filter(\.expande).map(\.nome) == ["src"] && l.filter(\.atalho).count == 4)
        #expect(try listar("dentro").isEmpty && listar("volta").isEmpty)
        #expect(throws: ErroArquivo.fora) { try listar("sai") }
        #expect(throws: ErroArquivo.fora) { try ArvoreProjeto.listar(p.fora, dentroDe: p.pasta) }
        let porAtalho = p.fora.appending(path: "projeto"); try FileManager.default.createSymbolicLink(at: porAtalho, withDestinationURL: p.pasta)
        #expect(try ArvoreProjeto.listar(porAtalho, dentroDe: porAtalho).count == 5)
    }
    @Test func pastaQueNaoAbreDizOMotivo() throws {
        let u = try p.criar("a/x").deletingLastPathComponent(); _ = p.modo(u, 0o000)
        #expect(throws: ErroArquivo.semPermissao) { try listar("a") }
        _ = p.modo(u, 0o700); try FileManager.default.removeItem(at: u)
        #expect(throws: ErroArquivo.sumiu) { try listar("a") }
    }
    @Test func marcaOsSensiveis() throws {
        for n in [".env", ".env.example", "a.txt", "certs.pem/x"] { try p.criar(n) }
        _ = try p.atalho("config", para: p.pasta.appending(path: ".env"))
        #expect(try listar().filter { $0.sensivel != nil }.map(\.nome) == [".env", "config"])
    }

    @Test(arguments: [".env", ".ENV", ".env.local", ".env.production", ".env-prod", ".env_old", ".env.bak", ".env~", ".env.example.local", "prod.env", ".envrc", "server.pem", "server.PEM.bak", "www.example.key", "loja.p12", "loja.pfx", "AuthKey.p8",
                      "id_rsa", "id_ed25519", "id_rsa_trabalho", "credentials.json", "credentials", ".credentials.json", "credentials (1).json", "client_secret_123.json", "serviceAccountKey.json", "loja-firebase-adminsdk-x1.json",
                      "secrets.yml", "senhas.txt", ".npmrc", ".netrc", ".git-credentials", ".pgpass", "local.settings.json", "terraform.tfstate"])
    func pedeClique(_ n: String) { #expect(ArquivoSensivel.motivo(n)?.hasSuffix(".") == true) }
    @Test(arguments: [".env.example", ".env.sample", ".env.template", ".env.local.example", ".env.example.bak", "example.env", "credentials.example.json", "secrets.sample.yml", "id_rsa.pub", "env.ts", "environment.json", "credentials.ts", "SecretsView.swift",
                      "package.json", "appsettings.schema.json", "main.swift", "keyboard.js", "README.md", ".gitignore", "", "~", "."])
    func abreDireto(_ n: String) { #expect(ArquivoSensivel.motivo(n) == nil) }
}
