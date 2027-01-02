import Foundation
import Testing
@testable import PainelCore

/// Monta uma casa de mentira com os arquivos do Claude.
struct CasaFalsa {
    let raiz = PastaDeTeste.nova("casa")
    func gravar(_ caminho: String, _ t: String) throws {
        let u = raiz.appending(path: caminho)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(t.utf8).write(to: u)
    }
    func registro(_ id: String, atual: String, antes: [String] = [], titulo: String, pasta: String = "/tmp", quando: Double = 1000) throws {
        let a = antes.map { "\"\($0)\"" }.joined(separator: ",")
        try gravar("Library/Application Support/Claude/claude-code-sessions/conta/org/local_\(id).json",
                   #"{"sessionId":"local_\#(id)","cliSessionId":"\#(atual)","priorCliSessionIds":[\#(a)],"cwd":"\#(pasta)","title":"\#(titulo)","lastActivityAt":\#(quando),"connectorKeyHolders":{"x":1}}"#)
    }
    func transcricao(_ sessao: String, _ linhas: [String], pasta: String = "p") throws { try gravar(".claude/projects/\(pasta)/\(sessao).jsonl", linhas.joined(separator: "\n")) }
    static func pessoa(_ id: String, _ hora: Int, _ t: String, extra: String = "", entrada: String = "claude-desktop") -> String {
        #"{"type":"user","uuid":"\#(id)","timestamp":"2026-01-01T00:00:\#(String(format: "%02d", hora)).000Z","cwd":"/tmp","entrypoint":"\#(entrada)"\#(extra),"message":{"role":"user","content":\#(ValorJSON.texto(t).escrito())}}"#
    }
    static func claude(_ id: String, _ hora: Int, _ t: String, extra: String = "") -> String {
        #"{"type":"assistant","uuid":"\#(id)","timestamp":"2026-01-01T00:00:\#(String(format: "%02d", hora)).000Z"\#(extra),"message":{"content":[{"type":"text","text":\#(ValorJSON.texto(t).escrito())}]}}"#
    }
    var leitor: LeitorConversas { LeitorConversas(casa: raiz) }
}

@Suite struct ConversasDeFora {
    typealias C = CasaFalsa
    @Test func juntaAsVersoesSemRepetir() throws {
        let c = CasaFalsa()
        try c.registro("a", atual: "s3", antes: ["s1", "s2", "sumida"], titulo: "  Landing \\n pages ")
        try c.transcricao("s1", [C.pessoa("u1", 1, "primeira"), C.claude("a1", 2, "resposta 1"), C.pessoa("u2", 3, "segunda")])
        try c.transcricao("s2", [C.pessoa("u2", 3, "segunda"), C.claude("a2", 4, "resposta 2")], pasta: "outra")
        // A atual foi resumida e perdeu o começo.
        try c.transcricao("s3", [C.claude("a2", 4, "resposta 2"), C.pessoa("u3", 5, "terceira")])
        let l = c.leitor.listar()
        #expect(l.map(\.id) == ["local_a"] && l[0].titulo == "Landing pages" && l[0].sessao == "s3" && l[0].versoes == ["s1", "s2", "s3"])
        let i = c.leitor.itens(l[0])
        #expect(i.map(\.texto) == ["primeira", "resposta 1", "segunda", "resposta 2", "terceira"])
        #expect(i.map(\.tipo) == [.pessoa, .claude, .pessoa, .claude, .pessoa])
        #expect(c.leitor.comeco(l[0]) == "primeira")
    }
    @Test func soVemOQueFoiEscritoPorAlguem() throws {
        let c = CasaFalsa()
        try c.registro("a", atual: "s", titulo: "T")
        try c.transcricao("s", [
            #"{"type":"queue-operation"}"#, "isto não é json",
            C.pessoa("1", 1, "<system-reminder>\nrecado\n</system-reminder>\noi"),
            C.pessoa("2", 2, "interna", extra: #","isMeta":true"#), C.pessoa("3", 3, "resumo", extra: #","isCompactSummary":true"#),
            C.pessoa("4", 4, "ajudante", extra: #","isSidechain":true"#), C.pessoa("5", 5, "de outra sessão", extra: #","origin":{"kind":"peer"}"#),
            C.pessoa("6", 6, "<task-notification>x</task-notification>"), C.pessoa("7", 7, "[Request interrupted by user]"), C.pessoa("8", 8, "Tool loaded."),
            #"{"type":"user","uuid":"9","timestamp":"2026-01-01T00:00:09.000Z","toolUseResult":{"a":1},"message":{"content":[{"type":"tool_result","tool_use_id":"t","content":"saída"}]}}"#,
            #"{"type":"assistant","uuid":"10","timestamp":"2026-01-01T00:00:10.000Z","message":{"content":[{"type":"thinking","thinking":"hum"},{"type":"tool_use","id":"t","name":"Bash","input":{}}]}}"#,
            #"{"type":"user","uuid":"11","timestamp":"2026-01-01T00:00:11.000Z","origin":{"kind":"human"},"message":{"content":[{"type":"image","source":{}},{"type":"text","text":"veja"}]}}"#,
            C.pessoa("12", 12, #"<pasted_content id="9">colado</pasted_content id="9"> e "toolUseResult": citado"#),
            C.claude("13", 13, "pronto", extra: #","origin":7,"cwd":3"#),
        ])
        let l = c.leitor.listar()
        #expect(c.leitor.itens(l[0]).map(\.texto) == ["oi", "veja\n(imagem)", #"colado e "toolUseResult": citado"#, "pronto"])
    }
    @Test func terminalEntraETesteAutomaticoNao() throws {
        let c = CasaFalsa()
        try c.transcricao("term", [C.pessoa("1", 1, "do terminal", entrada: "cli"), #"{"type":"ai-title","aiTitle":"Sugerido"}"#])
        try c.transcricao("vs", [C.pessoa("1", 1, "do vscode", entrada: "claude-vscode"), #"{"type":"custom-title","customTitle":"Escolhido"}"#, #"{"type":"ai-title","aiTitle":"Sugerido"}"#])
        try c.transcricao("vazia", [C.pessoa("1", 1, "x", extra: #","isMeta":true"#, entrada: "cli")])
        try c.transcricao("robo", [C.pessoa("1", 1, "x", entrada: "sdk-cli")])
        try c.transcricao("solta", [C.pessoa("1", 1, "x")])
        try c.transcricao("minha", [C.pessoa("1", 1, "x", entrada: "cli")])
        #expect(Dictionary(uniqueKeysWithValues: c.leitor.listar(proprias: ["minha"]).map { ($0.id, $0.titulo) }) == ["term": "Sugerido", "vs": "Escolhido"])
        #expect(LeitorConversas(casa: URL(filePath: "/nao/existe")).listar().isEmpty)
    }
    @Test(arguments: [
        ("a senha é Abc12345!", "a senha é [escondido]"), ("DB_PASSWORD=x9y8z7w6 ok", "DB_PASSWORD=[escondido] ok"), (#""api_key": "k1234567""#, #""api_key": "[escondido]""#),
        ("use sk-\(String(repeating: "a1", count: 12)) agora", "use [escondido] agora"), ("ghp_abcdefghijklmnop1234", "[escondido]"),
        ("postgres://ana:s3gr3d0@srv/db", "postgres://ana:[escondido]@srv/db"), ("-----BEGIN RSA PRIVATE KEY-----\nabc\n-----END RSA PRIVATE KEY-----\nfim", "[escondido]\nfim"),
        ("Authorization: Bearer abcdefghij1234567890xyz", "Authorization: Bearer [escondido]"), ("Authorization: Basic YWJjOmRlZjEyMw==", "Authorization: Basic [escondido]"),
        ("a senha do servidor é Abc12345", "a senha do servidor é [escondido]"), ("a senha é: Abc12345", "a senha é: [escondido]"), ("senha nova: Abc12345", "senha nova: [escondido]"),
        ("senha Abc12345", "senha [escondido]"), ("**Senha:** `Abc12345`", "**Senha:** `[escondido]`"), ("| Senha | Abc12345 |", "| Senha | [escondido] |"),
        ("senha 123456 do cofre", "senha [escondido] do cofre"), ("x --password Abc123 y", "x --password [escondido] y"),
        ("senha: MinhaSenhaForte!", "senha: [escondido]"), ("credencial: xk29dk20", "credencial: [escondido]"), ("mysql -u root -pAbc12345 banco", "mysql -u root -p[escondido] banco"),
        ("sshpass -p 'Abc12345' ssh x", "sshpass -p '[escondido]' ssh x"), ("curl -s -u ana:Abc12345 x", "curl -s -u ana:[escondido] x"), ("redis://:Abc12345@srv", "redis://:[escondido]@srv"),
    ]) func escondeSegredos(_ t: String, _ esperado: String) { #expect(Segredos.esconder(t) == esperado) }
    @Test(arguments: ["password: string, token: String", "troque a senha do Wi-Fi", "a chave: abrir a porta", "https://exemplo.com:8080/a@b", "senha: ok", "esqueci a senha do banco", "o token expira em breve", "mysql -h servidor banco", "mysql -P 3306 -h srv", "rode com --passive-mode agora", "a chave da casa ficou aqui"])
    func naoEstragaTextoComum(_ t: String) { #expect(Segredos.esconder(t) == t) }
}

@Suite struct LimitesDaImportacao {
    @Test func nomeDeArquivoNaoViraOpcao() throws {
        let c = CasaFalsa()
        for n in ["--opcao-perigosa", "-x", "a b"] { try c.transcricao(n, [CasaFalsa.pessoa("1", 1, "x", entrada: "cli")]) }
        try c.registro("a", atual: "--opcao-perigosa", titulo: "T")
        #expect(c.leitor.listar().isEmpty)
    }
    @Test(.timeLimit(.minutes(1))) func textoRepetitivoNaoTrava() {
        let inicio = ContinuousClock.now
        for p in ["token_", "ab-", "a.", "senha ", "mysql ", "curl "] { _ = Segredos.esconder(String(repeating: p, count: 100_000 / p.count)) }
        #expect(ContinuousClock.now - inicio < .seconds(15))
    }
    @Test func instrucoesPermanentesFicamLimpas() {
        let t = "Você cuida do site.\nVeja https://x.com/a\nRode `rm x`\nA senha é Abc12345\nFale com ana@x.com\nCPF 123.456.789-09\nLeia o CLAUDE.md antes de mudar algo."
        #expect(Organizador.seguro(t, 2000) == "Você cuida do site.\nLeia o CLAUDE.md antes de mudar algo.")
        #expect(Organizador.seguro(String(repeating: "a", count: 9000), 300)?.count == 300 && Organizador.seguro("Veja www.x.com", 300) == nil)
        // Um endereço no texto não pode custar o agente do projeto inteiro.
        let o = Organizador(agentes: [], conversas: [.init(titulo: "T", pasta: "p", itens: [])], maximo: 1)
        let p = o.interpretar(Data(#"{"structured_output":{"grupos":[{"agente":"loja","descricao":"Use para https://x.com","instrucoes":"Cuide de www.x.com","conversas":[1]}],"titulos":[]}}"#.utf8))
        #expect(p?.dono == [0: "loja"] && p?.novos.first?.descricao == "Use para assuntos de loja." && p?.novos.first?.instrucoes.contains("x.com") == false)
    }
}

@Suite struct OrganizarConversas {
    let agentes = [Agente(nome: "landing-page", descricao: "Páginas", soLeitura: false)]
    func organizador(_ n: Int = 5, maximo: Int = 2) -> Organizador {
        Organizador(agentes: agentes, conversas: (1...n).map { .init(titulo: $0 == 2 ? String(repeating: "longo ", count: 20) : "T\($0)", pasta: "p", itens: [ItemConversa(.pessoa, "c")]) }, maximo: maximo)
    }
    func grupo(_ a: String, _ c: [Int], _ i: String = "faça") -> String { #"{"agente":"\#(a)","descricao":"d","instrucoes":"\#(i)","conversas":\#(c)}"# }
    func resposta(_ g: [String], titulos: String = "[]") -> Data { Data(#"{"is_error":false,"structured_output":{"grupos":[\#(g.joined(separator: ","))],"titulos":\#(titulos)}}"#.utf8) }

    @Test func conversaAntigaNaoVaiParaODiretor() throws {
        #expect(organizador().interpretar(resposta([grupo(Videos.agente, [1])]))?.dono.isEmpty == true)
    }
    @Test func aceitaSoOQueEValido() throws {
        let p = try #require(organizador().interpretar(resposta([grupo("landing-page", [1, 99, 0], ""), grupo("financeiro", [2, 1]), grupo("Nome Ruim", [3]), grupo("claude", [4]), grupo("financeiro", [5])],
                                                               titulos: #"[{"n":2,"titulo":" 🪟 Nome  novo "},{"n":1,"titulo":"🧹"},{"n":99,"titulo":"fora"}]"#)))
        #expect(p.dono == [0: "landing-page", 1: "financeiro", 4: "financeiro"])
        #expect(p.novos.map(\.nome) == ["financeiro"] && p.titulos == [1: "Nome novo"])
        // Continua as conversas com as mesmas ferramentas que elas tinham.
        #expect(try p.novos[0].arquivo().contains("tools:") == false)
    }
    @Test func respeitaOLimiteDeAgentes() throws {
        let p = try #require(organizador(maximo: 1).interpretar(resposta([grupo("um", [1]), grupo("dois", [2]), grupo("um", [3])])))
        #expect(p.novos.map(\.nome) == ["um"] && p.dono == [0: "um", 2: "um"])
    }
    @Test func respostaRuimNaoServe() {
        for t in ["", "{}", #"{"is_error":true,"structured_output":{"grupos":[],"titulos":[]}}"#, #"{"structured_output":{"grupos":"x"}}"#] { #expect(organizador().interpretar(Data(t.utf8)) == nil, "\(t)") }
    }
    @Test func pedidoListaTudoEPedeNomeParaCadaUma() {
        let t = organizador().pedido()
        #expect(t.contains("dê um nome a cada conversa") && t.contains("- landing-page: Páginas") && t.components(separatedBy: "\"amostra\":[\"c\"]").count == 6)
    }
    @Test func amostraVaiDoComecoAoFim() {
        func a(_ t: [String]) -> [String] { Organizador.Entrada(titulo: "", pasta: "", itens: t.flatMap { [ItemConversa(.pessoa, $0), ItemConversa(.claude, "resposta do Claude")] }).amostra }
        let longas = (0..<9).map { "mensagem comprida número \($0)" }
        #expect(a(["ok"] + longas + ["sim"]) == [0, 2, 4, 6, 8].map { longas[$0] })
        #expect(a([]) == [] && a(["oi"]) == ["oi"] && a(["sim", "não"]) == ["sim", "não"] && a([String(repeating: "x", count: 900)])[0].count == 180)
    }
}
