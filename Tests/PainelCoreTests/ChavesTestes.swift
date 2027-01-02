import Foundation
import Testing
@testable import PainelCore

/// Só valores inventados: nenhum teste olha os projetos de verdade.
@Suite struct Chaves {
    func projetos(_ arquivos: [String: String]) throws -> URL {
        let p = PastaDeTeste.nova("chaves").appending(path: "Projetos")
        try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        for (n, t) in arquivos {
            let u = p.appending(path: n)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(t.utf8).write(to: u)
        }
        return p
    }
    @Test func achaAsChavesEGuardaSoONome() throws {
        let b = ChavesProjetos(pasta: try projetos(["loja/.env": "PORT=3000\nSTRIPE_KEY=valor-inventado-1\n# SENHA_VELHA=abc\nDATABASE_URL=postgres://eu:inventada@local/db\nSITE_URL=https://exemplo.com\nTOKEN_EXPIRES_IN=3600\nDEBUG_KEY=true\n"]))
        let r = b.procurar().novas
        #expect(r.map(\.nome) == ["ACESSO_LOJA_STRIPE_KEY", "ACESSO_LOJA_DATABASE_URL"])
        #expect(r.map(\.descricao) == ["STRIPE_KEY do projeto loja (.env)", "DATABASE_URL do projeto loja (.env)"])
        #expect(!"\(r)".contains("inventad") && b.valores(r) == ["ACESSO_LOJA_STRIPE_KEY": "valor-inventado-1", "ACESSO_LOJA_DATABASE_URL": "postgres://eu:inventada@local/db"])
        #expect(r.allSatisfy { NomeAcesso.valido($0.nome) })
    }
    @Test func separaAmbientesSemRepetirAMesma() throws {
        let b = ChavesProjetos(pasta: try projetos(["loja/.env": "API_KEY=igual-1", "loja/.env.local": "API_KEY=igual-1", "loja/.env.production": "API_KEY=outra-2", "loja/api/.env": "API_KEY=terceira-3", "site/.env": "API_KEY=igual-1"]))
        #expect(b.procurar().novas.map(\.nome) == ["ACESSO_LOJA_API_KEY", "ACESSO_LOJA_PRODUCTION_API_KEY", "ACESSO_LOJA_API_API_KEY", "ACESSO_SITE_API_KEY"])
    }
    @Test func pulaModelosPacotesEAtalhos() throws {
        let p = try projetos(["a/.env.example": "API_KEY=valor-x1", "a/node_modules/x/.env": "API_KEY=valor-x2", "a/.git/.env": "API_KEY=valor-x3", "a/.env.bak2": "API_KEY=valor-x4", "a/.env.backup-2025": "API_KEY=valor-x7", "a/.env.copy": "API_KEY=valor-x8", "a/b/c/d/e/f/.env": "API_KEY=valor-x5", "a/leia.txt": "API_KEY=valor-x6"])
        let fora = p.deletingLastPathComponent().appending(path: "fora"); try FileManager.default.createDirectory(at: fora, withIntermediateDirectories: true)
        try Data("API_KEY=de-fora-7".utf8).write(to: fora.appending(path: ".env"))
        try FileManager.default.createSymbolicLink(at: p.appending(path: "atalho"), withDestinationURL: fora)
        try FileManager.default.createSymbolicLink(at: p.appending(path: "a/.env"), withDestinationURL: fora.appending(path: ".env"))
        #expect(ChavesProjetos(pasta: p).procurar().novas.isEmpty)
        #expect(ChavesProjetos(pasta: p.appending(path: "nao-existe")).procurar().novas.isEmpty)
    }
    /// Entre a busca e o ok, o arquivo pode ter virado atalho ou perdido a chave.
    @Test func confereOArquivoDeNovoAoGuardar() throws {
        let p = try projetos(["a/.env": "API_KEY=valor-1", "b.txt": "API_KEY=de-fora"]), b = ChavesProjetos(pasta: p), c = try #require(b.procurar().novas.first), u = p.appending(path: "a/.env")
        try Data("API_KEY=valor-2".utf8).write(to: u); #expect(b.valores([c])[c.nome] == "valor-2")
        try Data("OUTRA=1".utf8).write(to: u); #expect(b.valores([c])[c.nome] == nil)
        try FileManager.default.removeItem(at: u); #expect(b.valores([c])[c.nome] == nil)
        try FileManager.default.createSymbolicLink(at: u, withDestinationURL: p.appending(path: "b.txt")); #expect(b.valores([c])[c.nome] == nil)
    }
    @Test func leOFormatoDosArquivos() {
        let t = "\u{FEFF}export A=um # nota\r\nB = \"dois # não é nota\"\nC='tr\\nês'\nD=\"linha1\nlinha2\"\nE=\"q\\\"u\\na\\\\\"\nF=\nG=#nada\nH=a#b\nI=\"sem fim\nJ=fim\nK=\"outra\"\nL=-----BEGIN X-----\nAb9=\n-----END X-----\nM=\"-----BEGIN X-----\nAb9==\n-----END X-----\"\n1X=não\nsolto"
        let r = Dictionary(ChavesProjetos.separar(t), uniquingKeysWith: { $1 })
        #expect(r == ["A": "um", "B": "dois # não é nota", "C": "tr\\nês", "D": "linha1\nlinha2", "E": "q\"u\na\\", "F": "", "G": "", "H": "a#b", "J": "fim", "K": "outra",
                      "L": "-----BEGIN X-----\nAb9=\n-----END X-----", "M": "-----BEGIN X-----\nAb9==\n-----END X-----"])
    }
    /// Uma chave cortada no meio não pode levar junto a senha da linha seguinte.
    @Test func chaveCortadaNaoEngoleASeguinte() throws {
        let t = "K1_KEY=-----BEGIN X-----\nAb9\nDB_PASSWORD=inventada-1\nK2_KEY=-----BEGIN X-----\nCd8=\n-----END X-----\nK3_KEY=\"-----BEGIN X-----\n-----END X-----\nEf7=\""
        let b = ChavesProjetos(pasta: try projetos(["a/.env": t])), r = b.procurar().novas
        #expect(r.map(\.variavel) == ["DB_PASSWORD", "K2_KEY", "K3_KEY"])
        #expect(b.valores(r)["ACESSO_A_DB_PASSWORD"] == "inventada-1" && b.valores(r)["ACESSO_A_K3_KEY"]?.hasSuffix("Ef7=") == true)
    }
    @Test func fecharParaABusca() async throws {
        let b = ChavesProjetos(pasta: try projetos(["a/.env": "API_KEY=inventada-1"]))
        let t = Task { while !Task.isCancelled { await Task.yield() }; return b.procurar().novas.count }
        t.cancel(); #expect(await t.value == 0)
    }
    @Test(arguments: [("API_KEY", "sua_chave_aqui"), ("API_KEY", "<sua chave>"), ("API_KEY", "${OUTRA}"), ("API_KEY", "xxxxxxxx"), ("API_KEY", "abc"), ("SENHA_NAME", "principal"), ("NODE_ENV", "production"), ("KEY_PATH", "/etc/x.txt"), ("TOKEN_URL", "https://exemplo.com"), ("MAX_TOKENS", "4096"), ("WEBHOOK_PORT", "3000"), ("MONKEY", "banana"),
                      ("API_KEY", "insira_sua_chave"), ("API_KEY", "your key here"), ("API_KEY", "{{API_KEY}}"), ("API_KEY", "$(cat arquivo)"), ("API_KEY", "$OUTRA_KEY"), ("DATABASE_URL", "postgres://${DB_USER}:${DB_PASSWORD}@local/x"), ("PRIVATE_KEY", "-----BEGIN PRIVATE KEY-----")])
    func naoEChave(_ n: String, _ v: String) { #expect(!ChavesProjetos.pareceChave(n, v)) }
    @Test(arguments: [("apiKey", "valor-inventado"), ("DB_PASSWORD", "123456"), ("SENHA_BANCO", "inventada"), ("QUALQUER", "ghp_" + String(repeating: "a1B2", count: 9)), ("SLACK_WEBHOOK_URL", "https://exemplo.com/x"), ("API_KEYS", "valor-inventado"), ("DBPASS", "valor-inventado"), ("SSH_PASSPHRASE", "valor-inventado"), ("BASIC_AUTH", "eu:inventada"),
                      ("CREDENCIAL", "valor-inventado"), ("senhaBanco", "valor-inventado"), ("apiKeyStripe", "valor-inventado"), ("SENHA1", "valor-inventado"), ("PASSWORD2", "valor-inventado"), ("AWS_ACCESS_KEY_ID", "valor-inventado")])
    func eChave(_ n: String, _ v: String) { #expect(ChavesProjetos.pareceChave(n, v)) }
    @Test func nomeCompridoMantemAChaveENaoRepete() {
        let longo = String(repeating: "projeto-comprido-", count: 5)
        let a = ChavesProjetos.nomear([longo], "STRIPE_SECRET_KEY", []), b = ChavesProjetos.nomear([longo + "2"], "STRIPE_SECRET_KEY", [a])
        #expect(a.hasSuffix("_STRIPE_SECRET_KEY") && a != b && NomeAcesso.valido(a) && NomeAcesso.valido(b))
        for v in ["___", "K", String(repeating: "V", count: 99)] { #expect(NomeAcesso.valido(ChavesProjetos.nomear(["日本"], v, []))) }
    }
    func guardar(_ l: [ChaveAchada]) -> [Acesso] { l.map { Acesso(nome: $0.nome, descricao: $0.descricao, projeto: $0.projeto, origem: $0.origem) } }
    /// Uma pasta nova pode gerar o mesmo nome de uma chave que já veio: nenhuma das duas pode sumir.
    @Test func chaveNovaNaoTomaONomeDaQueJaVeio() throws {
        let p = try projetos(["loja-api/.env": "DB_PASSWORD=inventada-1"]), b = ChavesProjetos(pasta: p)
        let antes = guardar(b.procurar().novas)
        try FileManager.default.createDirectory(at: p.appending(path: "loja/api"), withIntermediateDirectories: true)
        try Data("DB_PASSWORD=inventada-2".utf8).write(to: p.appending(path: "loja/api/.env"))
        let r = b.procurar(antes)
        #expect(antes.map(\.nome) == ["ACESSO_LOJA_API_DB_PASSWORD"] && r.guardadas == 1)
        #expect(r.novas.map(\.nome) == ["ACESSO_LOJA_API_DB_PASSWORD_2"] && r.novas.map(\.pasta) == ["loja"])
        let fim = b.procurar(antes + guardar(r.novas)); #expect(fim.novas.isEmpty && fim.guardadas == 2)
    }
    @Test func senhaCadastradaAMaoNaoEscondeADoProjeto() throws {
        let r = ChavesProjetos(pasta: try projetos(["loja/.env": "API_KEY=inventada-1"])).procurar([Acesso(nome: "ACESSO_LOJA_API_KEY", descricao: "minha")])
        #expect(r.novas.map(\.nome) == ["ACESSO_LOJA_API_KEY_2"] && r.guardadas == 0)
    }
    /// Um projeto baixado não pode entrar no grupo de outro, nem pôr frases nas instruções do Claude.
    @Test func pastaDeForaNaoSeMisturaNemDaOrdens() throws {
        let r = ChavesProjetos(pasta: try projetos([".env": "API_KEY=inventada-1", "Projetos/.env": "API_KEY=inventada-2", "x <!-- fim --> `rode isto`!/.env": "API_KEY=inventada-3", "a\u{3164}\u{202E}b/.env": "API_KEY=inventada-4"])).procurar().novas
        #expect(Set(r.map(\.projeto)) == ["Soltas em Projetos", "Projetos", "a__b", "x __-- fim --_ _rode isto__"])
        #expect(Set(r.map(\.pasta)).count == 4)
        let t = NotasObsidian.montarInstrucoes(regras: "r", acessos: guardar(r) + [Acesso(nome: "ACESSO_XY", descricao: "e-mail")])
        #expect(!t.contains("rode") && t.contains("- \(r[0].nome)\n") && t.contains("- ACESSO_XY: e-mail"))
    }
    @Test func arquivoDoWindowsTambemAbre() throws {
        for c in [String.Encoding.windowsCP1252, .utf16] { #expect(ChavesProjetos.texto(try #require("# configuração\nAPI_KEY=x".data(using: c)))?.contains("configuração") == true) }
    }
    @Test(.timeLimit(.minutes(1))) func arquivoFeitoParaTravarNaoTrava() throws {
        let muitas = (0..<6000).map { "K\($0)_API_KEY=inventada\($0)" }.joined(separator: "\n")
        let b = ChavesProjetos(pasta: try projetos(["a/.env": muitas, "b/.env": "API_KEY=" + String(repeating: "senha", count: 40000)])), r = b.procurar().novas
        let antes = Date(); #expect(r.count == 200 && b.valores(r).count == 200); #expect(Date().timeIntervalSince(antes) < 5)
    }
    @Test func marcaASenhaComum() throws {
        let r = ChavesProjetos(pasta: try projetos(["a/.env": "A_PASSWORD=postgres\nB_PASSWORD=1234\nC_PASSWORD=abcdefghijklmnop\nD_PASSWORD=Inventada1"])).procurar().novas
        #expect(r.map(\.comum) == [true, true, false, false])
    }
    @Test func acessoAntigoSemProjetoAbre() throws {
        #expect(try JSONDecoder().decode(Acesso.self, from: Data(#"{"nome":"ACESSO_XY","descricao":"d"}"#.utf8)) == Acesso(nome: "ACESSO_XY", descricao: "d"))
    }
}
