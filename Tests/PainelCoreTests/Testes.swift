import Foundation
import Testing
@testable import PainelCore

let falso = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "claude-falso.py")

func pastaNova() throws -> URL {
    let u = PastaDeTeste.nova("painel")
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}
func sessao(_ args: [String] = ["--session-id", "s1"], acessos: [String: String] = [:]) throws -> SessaoClaude {
    try SessaoClaude(executavel: falso, argumentos: args,
                     ambiente: AmbienteClaude.variaveis(casa: URL(filePath: "/tmp/casa"), usuario: "eu", acessos: acessos), pasta: URL(filePath: "/tmp"))
}
/// Envia um texto e junta os eventos até o fim do turno ou do processo.
func rodar(_ s: SessaoClaude, _ texto: String, aoPedir: (@Sendable (PedidoPermissao) async -> Void)? = nil) async -> [EventoClaude] {
    await s.enviar(texto)
    var r: [EventoClaude] = []
    for await e in s.eventos {
        r.append(e)
        if case .permissao(let p) = e { await aoPedir?(p) }
        if case .terminouTurno = e { break }
    }
    return r
}
func textos(_ e: [EventoClaude]) -> [String] { e.compactMap { if case .texto(let t) = $0 { t } else { nil } } }

@Suite(.timeLimit(.minutes(1))) struct Protocolo {
    @Test func linhaPartidaNoMeioDoAcento() {
        var s = SeparadorDeLinhas(), l: [Data] = []
        for b in Data("ação\n\né\nresto".utf8) { l += s.receber(Data([b])) }
        #expect(l.map { String(decoding: $0, as: UTF8.self) } == ["ação", "é"])
        #expect(s.finalizar() == Data("resto".utf8))
    }
    @Test func lixoNaoDerruba() {
        #expect(EventoClaude.interpretar(Data("não é json".utf8)).isEmpty)
        #expect(EventoClaude.interpretar(Data(#"{"type":"futuro"}"#.utf8)).isEmpty)
    }
    @Test func detectaFaltaDeLogin() {
        #expect(EventoClaude.interpretar(Data(#"{"type":"assistant","error":"authentication_failed","message":{"content":[]}}"#.utf8)) == [.semLogin])
    }
    /// Avisos gravados de uma conversa real com o Claude Code 2.1.311.
    /// Um servidor fica ligado até alguém parar: esperar por ele deixaria a conversa "trabalhando" para sempre.
    /// Um comando que chama outro, que chama outro… milhares deles não derrubam o app.
    @Test func comandoDentroDeComandoSemFim() {
        for c in ["npm x ", "uv run ", "npx ", "env "] { let t = String(repeating: c, count: 5000) + "vite"; _ = ResumoFerramenta.ficaLigado(t) }
        #expect(ResumoFerramenta.ficaLigado("npx uv run vite"))
    }
    @Test func separaOQueFicaLigado() {
        for c in ["npm run dev", "cd app && pnpm dev --port 3000", "npx hyperframes preview", "python3 -m http.server 8080", "npx vite", "yarn start &", "tail -n 5 -f x.log", "tsc --watch", "php artisan serve",
                  "node server.js", "PORT=3000 node src/server/index.js", "docker compose up", "docker compose -f x.yml logs -f app", "dotnet run --project Api", "dotnet watch", "make dev", "npx -y serve dist", "pnpm --filter web dev", "npm --prefix web run dev",
                  "yarn workspace web dev", "npx remotion studio", "bash -c 'npm run dev'", "cd web && npm run dev:web > log.txt 2>&1", "npm test -- --watch", "uv run uvicorn app:app", "python manage.py runserver", "sleep 2; npm run dev & npm run api & wait", "npm run dev | tee x.log", "pnpm vite"] { #expect(ResumoFerramenta.ficaLigado(c), "\(c)") }
        for c in ["sleep 90", "npm run build", "npm test", "npx vite build", "npx hyperframes render --out a.mp4", "until test -f pronto; do sleep 2; done", "tail -5 x.log", "ffmpeg -i a.mp4 b.mp4", "git push",
                  "npm test -- --watch=false", "npx ng test --watch=false", "npm install vite", "npm i -D nodemon", "pip install gunicorn", "tail -f x.log | grep -m1 pronto", "docker compose up -d", "docker compose -f x.yml logs", "gh run watch", "gh pr checks 3 --watch",
                  "npm run dev & sleep 5; curl localhost:3000", "ls node_modules/vite", "echo npm run dev", "timeout 30 npm run dev", "node gerar.js", "vite --version", "", "&&", "grep -f lista x"] { #expect(!ResumoFerramenta.ficaLigado(c), "\(c)") }
    }
    @Test func ajudantesEmPrimeiroESegundoPlano() {
        func eventos(_ s: String) -> [EventoClaude] { EventoClaude.interpretar(Data(s.utf8)) }
        let a = Ajudante(agente: "revisor", chamada: "toolu_1")
        #expect(eventos(#"{"type":"system","subtype":"task_started","task_id":"a1","tool_use_id":"toolu_1","description":"d","subagent_type":"revisor","task_type":"local_agent","is_backgrounded":false}"#) == [.ajudanteComecou(id: "a1", a)])
        #expect(eventos(#"{"type":"system","subtype":"task_started","task_id":"a1","tool_use_id":"toolu_1","description":"d","subagent_type":"revisor","task_type":"local_agent","is_backgrounded":true}"#).isEmpty)
        #expect(eventos(#"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"a1","task_type":"local_agent","subagent_type":"revisor","description":"d"},{"task_id":"b1","task_type":"local_bash","description":"d"},{"task_id":"a2","task_type":"local_agent","subagent_type":"x","ambient":true,"description":"d"}]}"#)
                == [.segundoPlano(["a1": Ajudante(agente: "revisor")]), .comandos(["b1"])])
        #expect(eventos(#"{"type":"system","subtype":"background_tasks_changed","tasks":[]}"#) == [.segundoPlano([:]), .comandos([])])
        #expect(eventos(#"{"type":"system","subtype":"task_updated","task_id":"a1","patch":{"is_backgrounded":true}}"#) == [.ajudanteTerminou(id: "a1")])
        #expect(eventos(#"{"type":"system","subtype":"task_updated","task_id":"a1","patch":{"status":"running"}}"#).isEmpty)
        #expect(eventos(#"{"type":"system","subtype":"task_notification","task_id":"a1","tool_use_id":"toolu_1","status":"completed","output_file":"","summary":""}"#) == [.ajudanteTerminou(id: "a1")])
        // Comando demorado em segundo plano não é agente, mas a conversa espera por ele. Os vigias do próprio Claude Code não contam.
        #expect(eventos(#"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"b1","task_type":"local_bash","ambient":true,"description":"d"},{"task_id":"b2","task_type":"dream","description":"d"}]}"#) == [.segundoPlano([:]), .comandos([])])
        #expect(eventos(#"{"type":"system","subtype":"task_started","task_id":"b1","tool_use_id":"c3","description":"d","is_backgrounded":true,"task_type":"local_bash"}"#) == [.comandoComecou(id: "b1", chamada: "c3")])
        #expect(eventos(#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"c3","name":"Bash","input":{"command":"npm run dev"}}]}}"#) == [.ficaLigado(chamada: "c3"), .ferramenta(id: "c3", nome: "Bash", resumo: "npm run dev")])
        #expect(eventos(#"{"type":"system","subtype":"task_started","task_id":"b1","description":"d","task_type":"local_bash"}"#).isEmpty)
        #expect(eventos(#"{"type":"user","parent_tool_use_id":null,"message":{"content":[{"type":"tool_result","tool_use_id":"toolu_1","content":"ok"}]}}"#) == [.ajudanteTerminou(id: "toolu_1")])
        // A mensagem do meio do trabalho volta quando é lida; o texto dela não vira resultado de ferramenta.
        let u = UUID(); #expect(eventos(#"{"type":"user","isReplay":true,"uuid":"\#(u.uuidString.lowercased())","message":{"role":"user","content":"oi"}}"#) == [.leu(u)])
        #expect(MensagemSaida.usuario("oi", id: u)["uuid"]?.comoTexto == u.uuidString.lowercased() && MensagemSaida.usuario("oi")["uuid"] == nil)
        #expect(MensagemSaida.retirar(id: "r", u)["request"]?["message_uuid"]?.comoTexto == u.uuidString.lowercased())
        #expect(eventos(#"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t","is_error":true,"content":"não"}]}}"#) == [.ajudanteTerminou(id: "t"), .ferramentaFalhou(id: "t", motivo: "não")])
        #expect(eventos(#"{"type":"control_request","request_id":"p","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{},"agent_id":"a1"}}"#)
                == [.permissao(PedidoPermissao(id: "p", ferramenta: "Bash", entrada: .objeto([:]), ajudante: "a1"))])
    }
    @Test func acentosByteAByte() async throws {
        let s = try sessao(); let e = await rodar(s, "acento")
        #expect(textos(e) == ["ação é já ñ 🟧"])
        #expect(e.contains(.iniciou(sessao: "s1")))
        await s.fechar()
    }
    @Test func umMegaNosDoisSentidosNaoTrava() async throws {
        let s = try sessao(); let t = "grande" + String(repeating: "a", count: 1_048_576)
        #expect(textos(await rodar(s, t)) == ["recebi \(t.count)"])
        await s.fechar()
    }
    @Test func quedaDoProcesso() async throws {
        let e = await rodar(try sessao(), "morre")
        #expect(e.last == .encerrou(codigo: 3, erros: "caiu feio"))
    }
    @Test func permitirDevolveEntradaIntactaUmaVezSo() async throws {
        let s = try sessao()
        let e = await rodar(s, "permissao eco") { p in
            #expect(await s.responder(p.id, MensagemSaida.permitir(p.id, entrada: p.entrada)))
            #expect(await !s.responder(p.id, MensagemSaida.negar(p.id, motivo: "x")))
        }
        #expect(textos(e).first?.contains(#""behavior": "allow""#) == true)
        #expect(textos(e).first?.contains(#""n": 3, "x": 1.5"#) == true)
        await s.fechar()
    }
    @Test func negar() async throws {
        let s = try sessao()
        let e = await rodar(s, "permissao") { p in await s.responder(p.id, MensagemSaida.negar(p.id, motivo: "não")) }
        #expect(textos(e) == ["Tudo bem, não vou fazer isso."])
        await s.fechar()
    }
    @Test func perguntaLevaRespostaEOriginal() async throws {
        let s = try sessao()
        let e = await rodar(s, "pergunta eco") { p in
            await s.responder(p.id, MensagemSaida.responderPergunta(p, respostas: ["Qual cor você prefere?": "Laranja"]))
        }
        #expect(textos(e).first?.contains(#""answers": {"Qual cor você prefere?": "Laranja"}"#) == true)
        #expect(textos(e).first?.contains(#""questions""#) == true)
        await s.fechar()
    }
    @Test func controleDesconhecidoRecebeErro() async throws {
        let s = try sessao()
        #expect(textos(await rodar(s, "desconhecido")) == ["recusado:d1"])
        await s.fechar()
    }
    @Test func interromperMantemSessao() async throws {
        let s = try sessao()
        Task { try? await Task.sleep(for: .milliseconds(300)); await s.interromper() }
        #expect(await rodar(s, "espera").last == .terminouTurno(sessao: "s1", erro: "interrompido"))
        await s.fechar()
    }
    /// Parar um turno não derruba o seguinte, que o Claude abriu sozinho nos cinco segundos de tolerância.
    @Test func pararNaoDerrubaOTurnoSeguinte() async throws {
        let s = try sessao()
        Task { try? await Task.sleep(for: .milliseconds(300)); await s.interromper() }
        #expect(await rodar(s, "espera e recomeca").last == .terminouTurno(sessao: "s1", erro: "interrompido"))
        var depois: EventoClaude?; for await e in s.eventos { if case .terminouTurno = e { depois = e; break }; if case .encerrou = e { depois = e; break } }
        #expect(depois == .terminouTurno(sessao: "s1", erro: nil)); await s.fechar()
    }
    @Test func ambienteSoComOLiberado() async throws {
        let s = try sessao(acessos: ["ACESSO_MINHA": "x", "DYLD_INSERT_LIBRARIES": "mal", "PATH": "mal"])
        let nomes = Set(textos(await rodar(s, "ambiente"))[0].split(separator: ",").map(String.init))
        #expect(nomes.contains("ACESSO_MINHA") && !nomes.contains("DYLD_INSERT_LIBRARIES"))
        #expect(nomes.filter { $0.hasPrefix("CLAUDE") || $0.hasPrefix("ANTHROPIC") }.sorted() == ["CLAUDE_CODE_DISABLE_CRON", "CLAUDE_CODE_DISABLE_PERMISSION_PROMPT_NOTIFY_HOOKS"])
        await s.fechar()
    }
    @Test func comandoLentoEstoura() async {
        await #expect(throws: ErroProcesso.demorou) {
            try await Executor.rodar(URL(filePath: "/bin/sleep"), ["20"], ambiente: [:], pasta: URL(filePath: "/tmp"), limite: .milliseconds(200))
        }
    }
    /// Muitos comandos presos ao mesmo tempo não impedem o limite de tempo de valer para cada um.
    @Test func muitosPresosParamNoLimite() async {
        let ini = ContinuousClock.now
        await withTaskGroup(of: Bool.self) { g in
            for _ in 0..<30 { g.addTask { (try? await Executor.rodar(URL(filePath: "/bin/bash"), ["-c", "sleep 30 & exit 0"], ambiente: ["PATH": "/bin:/usr/bin"], pasta: URL(filePath: "/tmp"), limite: .seconds(1))) == nil } }
            for await parou in g { #expect(parou) }
        }
        #expect(ContinuousClock.now - ini < .seconds(10))
    }
    /// Parar um roteiro para também o que ele chamou: por limite de tempo, por cancelamento e quando só o ajudante ficou para trás.
    @Test(arguments: ["sleep 30 & echo $! > \"$F\"; wait", "sleep 30 & echo $! > \"$F\""]) func pararLevaOsAjudantes(_ roteiro: String) async throws {
        for cancela in [false, true] {
            let f = PastaDeTeste.nova("ajudante"); defer { try? FileManager.default.removeItem(at: f) }
            let t = Task { try await Executor.rodar(URL(filePath: "/bin/bash"), ["-c", roteiro], ambiente: ["F": f.path, "PATH": "/bin:/usr/bin"], pasta: URL(filePath: "/tmp"), limite: cancela ? .seconds(20) : .seconds(1)) }
            var pid: Int32?
            for _ in 0..<100 { pid = (try? String(contentsOf: f, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }; if pid != nil { break }; try await Task.sleep(for: .milliseconds(20)) }
            let ajudante = try #require(pid); #expect(kill(ajudante, 0) == 0)
            if cancela { t.cancel() }
            let ini = ContinuousClock.now
            await #expect(throws: (any Error).self) { try await t.value }
            #expect(ContinuousClock.now - ini < .seconds(6))
            for _ in 0..<100 where kill(ajudante, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
            #expect(kill(ajudante, 0) != 0)
        }
    }
}

@Suite struct Seguranca {
    @Test func argumentosNuncaPulamPermissao() {
        for m in ModoPermissao.allCases {
            let a = AmbienteClaude.argumentosCanal(sessao: "s", retomar: false, agente: nil, modo: m, regras: URL(filePath: "/r.md"))
            #expect(!a.contains { $0.contains("bypass") || $0.contains("dangerously") } && a.contains("--session-id") && !a.contains("--resume"))
        }
        #expect(AmbienteClaude.argumentosCanal(sessao: "s", retomar: true, agente: "revisor", modo: .perguntar, regras: URL(filePath: "/r")).contains("--resume"))
    }
    @Test func conversaDeForaContinuaNumaCopia() {
        func a(_ retomar: Bool) -> [String] { AmbienteClaude.argumentosCanal(sessao: "minha", retomar: retomar, copiar: "de-fora", agente: nil, modo: .perguntar, regras: URL(filePath: "/r")) }
        #expect(a(false).suffix(3) == ["--resume", "de-fora", "--fork-session"] && !a(false).contains("--session-id"))
        // Depois da primeira mensagem, segue na própria cópia.
        #expect(a(true).suffix(2) == ["--resume", "minha"] && !a(true).contains("--fork-session"))
    }
    @Test(arguments: ["PATH", "DYLD_X", "ANTHROPIC_API_KEY", "CLAUDE_X", "GIT_SSH", "HTTPS_PROXY", "X_BASE_URL", "minha", "ACESSO_", "ACESSO_A B", "ACESSO_A=B", "ACESSO_AB\n"])
    func nomesProibidos(_ n: String) { #expect(!NomeAcesso.valido(n)) }
    @Test func nomeSugerido() {
        #expect(NomeAcesso.sugerir("Senha do e-mail da Clínica") == "ACESSO_SENHA_DO_E_MAIL_DA_CLINICA")
        #expect(NomeAcesso.valido("ACESSO_SENHA_DO_E_MAIL_DA_CLINICA"))
        #expect(NomeAcesso.sugerir("ACESSO_X_Y") == "ACESSO_X_Y")
    }
    @Test func pastaBaixadaNaoTrazConfiguracao() throws {
        let a = AmbienteClaude.argumentosCanal(sessao: "s", retomar: false, agente: nil, modo: .editar, regras: URL(filePath: "/r"))
        let i = try #require(a.firstIndex(of: "--setting-sources")); #expect(a[i + 1] == "user")
    }
    @Test func cartaoMostraDestinoEInvisiveis() {
        let (d, r) = ResumoFerramenta.completo(.objeto(["content": .texto(String(repeating: "x\n", count: 90)), "file_path": .texto("/a\u{202E}b")]))
        #expect(d.map(\.valor) == ["/a⟨U+202E⟩b"] && d[0].suspeito && r.count == 1 && !r[0].suspeito)
        #expect(ResumoFerramenta.visivel("ação 🟧\n\tok") == ("ação 🟧\n\tok", false))
    }
    @Test func seloSoLe() throws {
        let p = try pastaNova()
        for (n, t) in [("a", "tools: Read, Bash"), ("b", "tools:\n  - Write"), ("c", "tools: Read, Grep"), ("d", "model: opus")] {
            try Data("---\nname: \(n)\n\(t)\n---\n".utf8).write(to: p.appending(path: n + ".md"))
        }
        #expect(Catalogo.agentes(em: p).map(\.soLeitura) == [false, false, true, false])
    }
    @Test func resumoVaiInteiroParaSerLimpoAntesDoCorte() {
        let c = String(repeating: "a", count: 150) + "segredo-bem-comprido"
        #expect(ResumoFerramenta.curto("Bash", .objeto(["command": .texto(c)])) == c)
    }
    @Test func redator() {
        let r = Redator(["segredo-forte"])
        #expect(r.limpar("a segredo-forte b") == "a ••• b")
        #expect(r.limparParcial("valor segredo-fo") == "valor ")
        #expect(r.limparParcial("texto normal") == "texto normal")
        #expect(r.limpar(Data("segredo-forte".utf8).base64EncodedString()) == "•••")
    }
    @Test func agenteNaoEscapaDoCabecalho() throws {
        let p = try pastaNova()
        let d = RascunhoAgente(nome: "bom", descricao: "a \"b\"\ntools: Bash\n---\nx", instrucoes: "faça", podeEditar: false)
        try d.salvar(em: p)
        let a = try #require(Catalogo.agentes(em: p).first)
        #expect(a.nome == "bom" && a.soLeitura && a.descricao == "a \"b\" tools: Bash --- x")
        #expect(throws: ErroAgente.existe) { try d.salvar(em: p) }
        for n in ["../fora", "A", "a/b", "", "com espaço", "a\nb"] {
            #expect(throws: ErroAgente.nome) { try RascunhoAgente(nome: n, descricao: "d", instrucoes: "i", podeEditar: true).salvar(em: p) }
        }
        try FileManager.default.createSymbolicLink(at: p.appending(path: "atalho.md"), withDestinationURL: p.appending(path: "alvo"))
        #expect(throws: ErroAgente.existe) { try RascunhoAgente(nome: "atalho", descricao: "d", instrucoes: "i", podeEditar: true).salvar(em: p) }
    }
}

@Suite struct Dados {
    /// Usa um serviço próprio de teste e apaga o item no final.
    @Test func cofreDoMac() throws {
        let c = CofreMac(servico: "Painel Claude Testes \(UUID())")
        defer { try? c.apagar("X") }
        #expect(try c.ler("X") == nil)
        try c.guardar("fictício", nome: "X"); try c.guardar("trocado", nome: "X")
        #expect(try c.ler("X") == "trocado")
        #expect(try !c.adicionar("intruso", nome: "X") && c.ler("X") == "trocado")
        try c.apagar("X"); #expect(try c.ler("X") == nil)
        #expect(try c.adicionar("novo", nome: "X") && c.ler("X") == "novo")
    }
    @Test func gravaPrivadoEGuardaCorrompido() throws {
        let r = try pastaNova(), a = try Armazem(raiz: r)
        let c = Canal(titulo: "T", agente: nil, pasta: "/tmp")
        try a.salvar([c]); #expect(a.canais() == [c])
        let u = r.appending(path: "canais.json")
        #expect(try FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions] as? Int == 0o600)
        try Data("estragado".utf8).write(to: u)
        #expect(a.canais().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: r.path).contains { $0.contains("corrompido") })
    }
    @Test func regrasNaoSobrescrevemEdicaoDoObsidian() throws {
        let n = NotasObsidian(base: try pastaNova()), lida = try n.lerRegras()
        #expect(lida.texto.contains("Regras fixas"))
        try Data("mudou no Obsidian".utf8).write(to: n.regras)
        #expect(throws: ErroNota.self) { try n.salvarRegras("do app", lida: lida) }
        #expect(try n.lerRegras().texto == "mudou no Obsidian")
        #expect(try n.salvarRegras("novo", lida: n.lerRegras()).texto == "novo")
    }
    @Test func pastaAntigaVaiJunto() throws {
        let b = try pastaNova(), antiga = b.appending(path: "Painel Claude")
        try FileManager.default.createDirectory(at: antiga, withIntermediateDirectories: true)
        try Data("minhas regras".utf8).write(to: antiga.appending(path: "Regras fixas.md"))
        #expect(try NotasObsidian(base: b).lerRegras().texto == "minhas regras")
        #expect(!FileManager.default.fileExists(atPath: antiga.path))
    }
    @Test func canalAntigoSemFantasiaAbre() throws {
        let j = #"{"id":"CEF1050F-11CA-48D4-AA21-D526E8DBB6C1","titulo":"T","pasta":"/tmp","modo":"manual","acessos":[],"atualizado":1}"#
        #expect(try JSONDecoder().decode(Canal.self, from: Data(j.utf8)).fantasia == nil)
    }
    @Test func regrasIlegiveisBloqueiam() throws {
        let n = NotasObsidian(base: try pastaNova()); _ = try n.lerRegras()
        try Data([0xFF, 0xFE, 0x80]).write(to: n.regras)
        #expect(throws: ErroNota.ilegivel("Regras fixas.md")) { try n.lerRegras() }
        #expect(throws: ErroNota.semBase) { try NotasObsidian(base: URL(filePath: "/nao/existe")).lerRegras() }
    }
    @Test func acessosPreservamOTextoDaPessoa() throws {
        let n = NotasObsidian(base: try pastaNova())
        try n.espelharAcessos([Acesso(nome: "UM", descricao: "a|b")])
        var t = try String(contentsOf: n.acessos, encoding: .utf8) + "\nminha anotação"
        try Data(t.utf8).write(to: n.acessos)
        try n.espelharAcessos([Acesso(nome: "DOIS", descricao: "c")])
        t = try String(contentsOf: n.acessos, encoding: .utf8)
        #expect(t.contains("minha anotação") && t.contains("`DOIS`") && !t.contains("`UM`"))
    }
}

@Suite struct Rotas {
    let canal = Canal(titulo: "Conversa", agente: nil, pasta: "/tmp")
    var r: Roteador {
        Roteador(agentes: [Agente(nome: "depurador", descricao: "bugs", soLeitura: false)],
                 projetos: [Projeto(nome: "Financeiro", pasta: "empresa-financeiro", descricao: "")], canais: [canal])
    }
    func resp(_ tipo: String, _ alvo: String, extra: String = "") -> Data {
        Data(#"{"is_error":false,"structured_output":{"tipo":"\#(tipo)","alvo":"\#(alvo)","projeto":"inventado","titulo":"T","motivo":"m"\#(extra)}}"#.utf8)
    }
    @Test func aceitaSoOQueExiste() {
        #expect(r.interpretar(resp("agente", "depurador"), texto: "x")?.destino == .agente("depurador"))
        #expect(r.interpretar(resp("agente", "depurador"), texto: "x")?.projeto == nil)
        #expect(r.interpretar(resp("agente", "fantasma"), texto: "x") == nil)
        #expect(r.interpretar(resp("canal", canal.id.uuidString), texto: "x")?.destino == .canal(canal.id))
        #expect(r.interpretar(resp("canal", UUID().uuidString), texto: "x") == nil)
        #expect(r.interpretar(Data("quebrado".utf8), texto: "x") == nil)
        let ruim = #","rascunho":{"nome":"../x","descricao":"d","instrucoes":"i","podeEditar":true}"#
        #expect(r.interpretar(resp("criar", "", extra: ruim), texto: "x") == nil)
        #expect(r.interpretar(resp("criar", "", extra: ruim.replacing("../x", with: Videos.agente)), texto: "x") == nil)
    }
    @Test func palavras() {
        let a = r.porPalavras("Deu ERRO no financeiro hoje cedo")
        #expect(a.destino == .agente("depurador") && a.projeto == "empresa-financeiro" && !a.porIA)
        #expect(r.porPalavras("me conta uma ideia").destino == .geral)
    }
    /// O começo que vários projetos têm igual não aparece no pedido: vale o resto do nome da pasta.
    @Test func comecoRepetidoNaoConta() {
        func rota(_ pastas: [String], _ t: String) -> String? { Roteador(agentes: [], projetos: pastas.map { Projeto(nome: "Sem nome igual", pasta: $0, descricao: "") }, canais: []).porPalavras(t).projeto }
        #expect(rota(["empresa-vitrine", "empresa-estoque"], "arruma a vitrine") == "empresa-vitrine" && rota(["empresa-vitrine", "empresa-estoque"], "olha o estoque hoje") == "empresa-estoque")
        #expect(rota(["empresa-vitrine", "outra-estoque"], "arruma a vitrine") == nil && rota(["empresa-vitrine", "outra-estoque"], "mexe na empresa vitrine") == "empresa-vitrine")
    }
}

@Suite struct ListaDeAcessos {
    let todos = (1...19).map { Acesso(nome: "ACESSO_CONTA_\($0 + 10)", descricao: "Serviço \($0)") }
        + [Acesso(nome: "ACESSO_SENHA_DO_E_MAIL", descricao: "Caixa de entrada")]
    @Test func dividePaginasSemPerderNinguem() {
        let p = (0..<3).map { ListaAcessos(todos, pagina: $0) }
        #expect(p.map(\.itens.count) == [8, 8, 4] && p.allSatisfy { $0.paginas == 3 && $0.total == 20 })
        #expect(p.flatMap(\.itens) == todos)
        #expect(ListaAcessos(Array(todos.prefix(8))).paginas == 1)
        #expect(ListaAcessos(todos).pagina == 0 && ListaAcessos.pagina(de: "ACESSO_SENHA_DO_E_MAIL", em: todos) == 2)
    }
    @Test func paginaForaDoLimiteVoltaParaAUltima() {
        // Acontece ao apagar o único acesso da última página.
        #expect(ListaAcessos(Array(todos.prefix(16)), pagina: 2).pagina == 1)
        #expect(ListaAcessos(todos, pagina: -1).pagina == 0)
        let vazia = ListaAcessos([], pagina: 3)
        #expect(vazia.pagina == 0 && vazia.paginas == 1 && vazia.itens.isEmpty)
    }
    @Test func pesquisaNomeEDescricao() {
        for t in ["e-mail", "Senha do e-mail", "CAIXA", " entrada ", "acesso_senha"] { #expect(ListaAcessos(todos, busca: t).itens.map(\.nome) == ["ACESSO_SENHA_DO_E_MAIL"], "\(t)") }
        #expect(ListaAcessos(todos, busca: "servico").total == 19)
        #expect(ListaAcessos(todos, busca: "nada disso").total == 0)
        #expect(ListaAcessos(todos, busca: "   ").total == 20)
    }
}

@Suite struct ConversasPorAgente {
    @Test func maisRecenteNaFrenteEAntigasAtras() {
        func c(_ t: String, _ a: String?, _ quando: Double) -> Canal { var x = Canal(titulo: t, agente: a, pasta: "/tmp"); x.atualizado = Date(timeIntervalSince1970: quando); return x }
        // Fora de ordem de propósito.
        let g = GrupoCanais.agrupar([c("g1", nil, 1), c("d2", "depurador", 5), c("r1", "revisor", 3), c("d1", "depurador", 2), c("g2", nil, 9), c("d0", "depurador", 0)])
        #expect(g.map(\.id) == ["", "depurador", "revisor"])
        #expect(g.map(\.recente.titulo) == ["g2", "d2", "r1"])
        #expect(g.map { $0.antigas.map(\.titulo) } == [["g1"], ["d1", "d0"], []])
        #expect(GrupoCanais.agrupar([]).isEmpty)
    }
}

@Suite struct ContaDoClaude {
    private func ler(_ status: String, _ config: String? = nil) -> (logado: Bool, conta: ContaClaude?)? {
        ContaClaude.ler(status: Data(status.utf8), config: config.map { Data($0.utf8) })
    }
    private let status = #"{"loggedIn":true,"email":"ana@exemplo.com","subscriptionType":"max"}"#

    @Test func mostraNomeEPlano() {
        let c = ler(status, #"{"oauthAccount":{"fullName":" Ana Souza ","displayName":"Ana","emailAddress":"Ana@exemplo.com"},"outra":[1]}"#)?.conta
        #expect(c == ContaClaude(nome: "Ana Souza", email: "ana@exemplo.com", plano: "Claude Max"))
        #expect(c?.primeiroNome == "Ana")
    }
    @Test func nomeDeOutraContaNaoAparece() {
        #expect(ler(status, #"{"oauthAccount":{"fullName":"Beto","emailAddress":"beto@exemplo.com"}}"#)?.conta?.nome == "ana")
        #expect(ler(status, "quebrado")?.conta?.nome == "ana")
        #expect(ler(#"{"loggedIn":true}"#)?.conta == ContaClaude(nome: "Minha conta", email: nil, plano: "Claude"))
    }
    @Test func semLoginNaoTemConta() {
        #expect(ler(#"{"loggedIn":false,"email":"ana@exemplo.com"}"#)?.logado == false && ler(#"{"loggedIn":false}"#)?.conta == nil)
        #expect(ler("erro") == nil)
    }
}
