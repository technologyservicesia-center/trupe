import Foundation
import Testing
@testable import PainelCore

@Suite struct AvisosTestes {
    private let comum = #"osascript -e 'display notification \"Um agente precisa de você\" with title \"Claude Code\"' || true"#
    private func casa(_ texto: String? = nil) throws -> URL {
        let c = PastaDeTeste.nova("avisos '").resolvingSymlinksInPath(); try FileManager.default.createDirectory(at: c.appending(path: ".claude"), withIntermediateDirectories: true)
        if let texto { try Data(texto.utf8).write(to: ajustes(c)) }; return c
    }
    private func ajustes(_ c: URL) -> URL { c.appending(path: ".claude/settings.json") }
    private func ler(_ c: URL) throws -> String { try String(contentsOf: ajustes(c), encoding: .utf8) }
    private func comandos(_ c: URL) throws -> [String] {
        let o = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: ajustes(c))) as? [String: Any]), h = o["hooks"] as? [String: Any], g = h?["Notification"] as? [[String: Any]] ?? []
        return g.flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }
    }
    private func pasta(_ c: URL) -> URL { c.appending(path: "Dados da Trupe/avisos") }

    // MARK: a configuração do Claude Code

    /// O resto do arquivo continua letra por letra: ordem, recuo e acentos.
    @Test func trocaSoOAvisoEDevolveAoDesligar() throws {
        let topo = "{\n  \"$schema\": \"https://x/y.json\",\n  \"permissions\": { \"allow\": [\"Bash(ls \\\"a, b\\\" }:*)\"],   \"deny\": [] },\n  \"hooks\": {\n    \"Stop\": [{\"hooks\": [{\"type\": \"command\", \"command\": \"echo } ] \\\\\"}]}],\n    \"Notification\": "
        let fim = "\n  },\n\t\"language\": \"português\", \"n\": 1.50, \"z\": null, \"v\": true\n}\n"
        let c = try casa(topo + "[{\"hooks\": [{\"type\": \"command\", \"command\": \"\(comum)\"}, {\"type\": \"command\", \"command\": \"meu-som\"}]}, {\"matcher\": \"idle_prompt\", \"hooks\": [{\"type\": \"command\", \"command\": \"outro\"}]}]" + fim)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: ajustes(c).path)
        let g = try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: nil); #expect(g?.contains("Um agente precisa") == true && g?.contains("meu-som") == false)
        #expect(try comandos(c) == ["meu-som", "outro", GanchoAviso.comando]); var t = try ler(c); #expect(t.hasPrefix(topo) && t.hasSuffix(fim))
        #expect(try FileManager.default.attributesOfItem(atPath: ajustes(c).path)[.posixPermissions] as? Int == 0o644)
        // Ligar de novo não muda nada, nem perde o que foi guardado, nem mexe no que a pessoa pôs depois.
        #expect(try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: g) == g); #expect(try ler(c) == t)
        try GanchoAviso.desligar(casa: c, antigos: g); t = try ler(c); #expect(t.hasPrefix(topo) && t.hasSuffix(fim))
        #expect(try comandos(c).filter { !$0.contains("display notification") } == ["meu-som", "outro"] && comandos(c).count == 3)
        try GanchoAviso.desligar(casa: c, antigos: g); #expect(try ler(c) == t)
    }
    /// O aviso antigo é guardado antes de o arquivo mudar: se guardar falhar, nada muda. E volta mesmo que o da Trupe tenha sido tirado à mão.
    @Test func avisoAntigoNuncaSePerde() throws {
        let t = "{\"hooks\": {\"Notification\": [{\"hooks\": [{\"type\": \"command\", \"command\": \"\(comum)\"}, {\"type\": \"command\", \"command\": \"terminal-notifier -message x\"}]}]}}", c = try casa(t)
        #expect(throws: CocoaError.self) { try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: nil) { _ in throw CocoaError(.fileWriteOutOfSpace) } }; #expect(try ler(c) == t)
        var visto: String?; let g = try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: nil) { visto = $0; let agora = try ler(c); #expect(agora == t) }; #expect(visto == g && g?.contains("terminal-notifier") == true); #expect(try comandos(c) == [GanchoAviso.comando])
        try Data("{\"hooks\": {\"Notification\": []}}".utf8).write(to: ajustes(c)); try GanchoAviso.desligar(casa: c, antigos: g); #expect(try comandos(c).count == 2)
    }
    @Test(arguments: ["{}", "{ }\n", "{\"theme\": \"dark\"}", "{\n  \"hooks\": {}\n}\n", "{\"hooks\": {\"Stop\": []}, \"a\": [1, {\"hooks\": 2}]}", "{\"hooks\": {\"Notification\": []}}"]) func entraEmQualquerFormato(_ t: String) throws {
        let c = try casa(t); #expect(try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: nil) == nil); #expect(try comandos(c) == [GanchoAviso.comando])
        let o = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: ajustes(c))) as? NSDictionary), a = try #require(try JSONSerialization.jsonObject(with: Data(t.utf8)) as? NSDictionary)
        #expect(o["theme"] as? String == a["theme"] as? String && Set(a.allKeys as! [String]).isSubset(of: Set(o.allKeys as! [String])))
        try GanchoAviso.desligar(casa: c, antigos: nil); #expect(try comandos(c).isEmpty)
    }
    @Test func semArquivoCriaUm() throws {
        let c = try casa(); try GanchoAviso.desligar(casa: c, antigos: nil); #expect(!FileManager.default.fileExists(atPath: ajustes(c).path))
        try FileManager.default.removeItem(at: c.appending(path: ".claude")); _ = try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: nil); #expect(try comandos(c) == [GanchoAviso.comando])
    }
    /// Um arquivo que a Trupe não entende fica exatamente como está.
    @Test(arguments: ["{ // nota\n}", "[]", "", "{\"hooks\": []}", "{\"hooks\": {\"Notification\": \"x\"}}", "{\"disableAllHooks\": true}"]) func naoMexeNoQueNaoEntende(_ t: String) throws {
        let c = try casa(t); #expect(throws: GanchoAviso.Erro.self) { try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: nil) }; #expect(try ler(c) == t)
    }
    /// Quem guarda a configuração em outra pasta, com um atalho, continua com o atalho.
    @Test func atalhoContinuaAtalho() throws {
        let c = try casa(), real = c.appending(path: "pontos.json"); try Data("{}".utf8).write(to: real); try FileManager.default.createSymbolicLink(at: ajustes(c), withDestinationURL: real)
        _ = try GanchoAviso.ligar(casa: c, pasta: pasta(c), antigos: nil)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: ajustes(c).path) == real.path && String(contentsOf: real, encoding: .utf8).contains("trupe/avisar"))
    }

    // MARK: o roteiro

    private func chamar(_ c: URL, _ json: String, _ extra: [String: String] = [:]) throws -> Process {
        let p = Process(), e = Pipe(); p.executableURL = URL(filePath: "/bin/sh"); p.arguments = ["-c", GanchoAviso.comando]
        p.environment = ["HOME": c.path, "PATH": "/usr/bin:/bin", "__CFBundleIdentifier": "com.apple.Terminal"].merging(extra) { $1 }; p.standardInput = e; p.standardOutput = FileHandle.nullDevice
        try p.run(); try e.fileHandleForWriting.write(contentsOf: Data(json.utf8)); try e.fileHandleForWriting.close(); return p
    }
    @Test func oRoteiroEntregaEEsperaATrupePegar() async throws {
        let c = try casa("{}"), d = pasta(c); try ArquivoPrivado.pasta(d); _ = try GanchoAviso.ligar(casa: c, pasta: d, antigos: nil)
        // O aviso comum do macOS não pode aparecer no Mac durante o teste.
        let r = GanchoAviso.roteiro(casa: c); func trocar(_ espera: String) throws { try Data(GanchoAviso.texto(pasta: d).replacing("/usr/bin/osascript -e", with: "/usr/bin/touch \"$HOME/comum\" #").replacing("/bin/sleep 0.2", with: "/bin/sleep \(espera)").utf8).write(to: r) }
        // Com a bateria inteira rodando, o próprio teste pode levar mais de dois segundos para olhar a pasta.
        try trocar("2")
        let p = try chamar(c, #"{"cwd":"/Users/ana/Projetos/loja da ana","notification_type":"permission_prompt","message":"segredo"}"#); var u: URL?
        for _ in 0..<1000 where u == nil { u = try FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil).first { $0.pathExtension == "aviso" }; try await Task.sleep(for: .milliseconds(10)) }
        let a = try #require(u); #expect(try FileManager.default.attributesOfItem(atPath: a.path)[.posixPermissions] as? Int == 0o600)
        #expect(try AvisoDeFora(Data(contentsOf: a)) == AvisoDeFora(Data("com.apple.Terminal\n{\"cwd\":\"/x/loja da ana\",\"notification_type\":\"permission_prompt\"}".utf8)))
        try FileManager.default.removeItem(at: a); p.esperarFim(); #expect(p.terminationStatus == 0 && !FileManager.default.fileExists(atPath: c.appending(path: "comum").path))
        // Dentro da Trupe, fica calado.
        let q = try chamar(c, "{}", [GanchoAviso.marca: "1"]); q.esperarFim(); #expect(try FileManager.default.contentsOfDirectory(atPath: d.path).isEmpty && !FileManager.default.fileExists(atPath: c.appending(path: "comum").path))
        // Com ela fechada, ninguém pega: recolhe o arquivo e mostra o comum.
        try trocar("0.2"); let s = try chamar(c, "{}"); s.esperarFim(); #expect(try FileManager.default.contentsOfDirectory(atPath: d.path).isEmpty && FileManager.default.fileExists(atPath: c.appending(path: "comum").path))
        // Sem o roteiro, o Claude Code não vê erro nenhum.
        try FileManager.default.removeItem(at: r); let n = try chamar(c, "{}"); n.esperarFim(); #expect(n.terminationStatus == 0)
    }
    @Test func soOTipoViraTexto() throws {
        func ler(_ p: String, _ t: String, _ cwd: String = "/a/loja") -> AvisoDeFora? { AvisoDeFora(Data("\(p)\n{\"cwd\":\"\(cwd)\",\"notification_type\":\"\(t)\",\"message\":\"Claude quer rodar x\"}".utf8)) }
        let a = try #require(ler("com.microsoft.VSCode", "permission_prompt")); #expect(a.programa == "com.microsoft.VSCode" && a.projeto == "loja" && a.espera && !a.texto.contains("rodar"))
        #expect(ler("", "idle_prompt")?.programa == nil && ler("", "idle_prompt")?.espera == false && ler("x", "novidade")?.texto == "Tem um aviso para você." && ler("x", "worker_permission_prompt")?.espera == true && AvisoDeFora(Data("x\n{}".utf8))?.texto == "Tem um aviso para você.")
        #expect(ler("x", "auth_success") == nil && AvisoDeFora(Data()) == nil && AvisoDeFora(Data("x\n[]".utf8)) == nil && AvisoDeFora(Data("{\"notification_type\":\"idle_prompt\"}".utf8)) == nil)
        #expect(ler("a b; rm", "idle_prompt")?.programa == nil && ler("x", "idle_prompt", "/")?.projeto == nil && ler("x", "idle_prompt", "/a/b\\u202Ec\\nd")?.projeto == "bcd")
    }
    /// Nas conversas da Trupe o aviso do Claude Code fica calado; no terminal dela, que é da pessoa, não.
    @Test func ambienteCalaSoAsConversas() {
        let c = URL(filePath: "/tmp/casa"), v = AmbienteClaude.variaveis(casa: c, usuario: "eu"), t = AmbienteClaude.terminal(casa: c, usuario: "eu"), o = "CLAUDE_CODE_DISABLE_PERMISSION_PROMPT_NOTIFY_HOOKS"
        #expect(v[GanchoAviso.marca] == "1" && v[o] == "1" && t[GanchoAviso.marca] == nil && t[o] == nil)
    }

    /// O programa do navegador baixado fica dentro de uma pasta com o mesmo nome dele.
    @Test func leitorDeLinksAchaOProgramaENaoAPasta() throws {
        let node = [URL.homeDirectory.appending(path: ".local/node/bin/node").path, "/opt/homebrew/bin/node", "/usr/local/bin/node"].first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let node else { return }
        let c = try casa(), d = c.appending(path: ".cache/hyperframes/chrome/chrome-headless-shell/mac-1/chrome-headless-shell"), p = d.appending(path: "chrome-headless-shell"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try Data("#!/bin/sh\ntouch \"$HOME/abriu\"\n".utf8).write(to: p); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p.path)
        // Neste Mac há um Chrome instalado: o teste olha só o baixado.
        let r = c.appending(path: "navegador.mjs"); try Data(LinkVideo.navegador.replacing("['/Applications', join(homedir(), 'Applications')]", with: "['/nada']").utf8).write(to: r)
        let x = Process(); x.executableURL = URL(filePath: node); x.arguments = [r.path, "https://exemplo.com", c.path]; x.environment = ["HOME": c.path, "PATH": "/usr/bin:/bin"]; x.standardOutput = FileHandle.nullDevice; x.standardError = FileHandle.nullDevice
        try x.run(); for _ in 0..<500 where !FileManager.default.fileExists(atPath: c.appending(path: "abriu").path) { Thread.sleep(forTimeInterval: 0.01) }
        x.terminate(); x.esperarFim(); #expect(FileManager.default.fileExists(atPath: c.appending(path: "abriu").path))
    }

    // MARK: agente novo

    @Test func nomeDoAgenteAceitaQualquerJeito() {
        #expect(["Sistema de Agenda", "  Atenção: Clínica 2! ", "123 já", "já-pronto", "🟧", "a" + String(repeating: "b", count: 60)].map(RascunhoAgente.apelido) == ["sistema-de-agenda", "atencao-clinica-2", "ja", "ja-pronto", "", "a" + String(repeating: "b", count: 39)])
    }
    @Test func rascunhoInicialJaServe() throws {
        let r = RascunhoAgente.inicial(pedido: "criar uma\nagenda", titulo: "Sistema de agenda", projeto: "", usados: ["sistema-de-agenda"]); #expect(r.nome == "sistema-de-agenda-2" && r.instrucoes.contains("criar uma agenda") && r.podeEditar); _ = try r.arquivo()
        #expect(RascunhoAgente.inicial(pedido: "x", titulo: "T", projeto: "loja", usados: []).nome == "loja" && RascunhoAgente.inicial(pedido: "x", titulo: "🟧", projeto: "", usados: []).nome == "agente-novo")
        // Quem pode mexer trabalha com as ferramentas de uma conversa comum; quem só lê, com as que não mudam nada.
        var p = r.pronto(projeto: "loja"); #expect(try !p.arquivo().contains("tools:") && p.instrucoes.contains("A pasta do projeto é loja"))
        var q = r; q.podeEditar = false; q.nome = "Só Lê"; q.instrucoes = "Use a chave sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789"; p = q.pronto(projeto: ""); #expect(try p.arquivo().contains("tools: Read, Grep, Glob") && p.nome == "so-le" && !p.instrucoes.contains("abcdefghij"))
        q.instrucoes = " "; #expect(throws: ErroAgente.vazio) { try q.pronto(projeto: "loja").arquivo() }
    }
    @Test func rascunhoDoClaudeSoEntraSeServir() {
        let r = Roteador(agentes: [Agente(nome: "ja-tem", descricao: "", soLeitura: false)], projetos: [], canais: [])
        func ler(_ n: String, _ i: String = "Faz") -> RascunhoAgente? { r.interpretarAgente(Data("{\"is_error\":false,\"structured_output\":{\"nome\":\"\(n)\",\"descricao\":\"D\",\"instrucoes\":\"\(i)\",\"podeEditar\":true}}".utf8)) }
        #expect(ler("Cuida da Agenda")?.nome == "cuida-da-agenda" && ler("Já tem") == nil && ler("x", "") == nil && ler(Videos.agente) == nil && r.interpretarAgente(Data("{}".utf8)) == nil)
        #expect(r.pedidoAgente("faça \"isto\"", projeto: nil).contains("faça \\\"isto\\\""))
    }
}
