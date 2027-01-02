import AppKit
import Foundation
import Testing
@testable import PainelCore

struct AnexosTestes {
    let raiz = PastaDeTeste.nova("anexos")
    private func arquivo(_ nome: String, _ d: Data = Data("oi".utf8)) throws -> URL {
        let p = raiz.appending(path: "de"); try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        let u = p.appending(path: nome); try d.write(to: u); return u
    }
    private var pasta: URL { raiz.appending(path: "canal") }

    @Test func copiaComNomeLimpoSemTrocarOOriginal() throws {
        let us = [try arquivo("Relatório – março (final).pdf"), try arquivo("..estranho\n- :etc:lista.txt"), try arquivo("sem-fim")]
        let l = try Anexos.guardar(us, em: pasta)
        #expect(l.map(\.arquivo) == ["Relatório-março-(final).pdf", "estranho-etc-lista.txt", "sem-fim"], "\(l)")
        #expect(l[0].nome == "Relatório – março (final).pdf" && us.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        // O mesmo nome de novo não apaga a cópia da mensagem anterior.
        try Data("outro".utf8).write(to: us[0]); let dois = try Anexos.guardar([us[0]], em: pasta)
        let primeira = try String(contentsOf: pasta.appending(path: l[0].arquivo), encoding: .utf8)
        #expect(dois[0].arquivo == "Relatório-março-(final)-2.pdf" && primeira == "oi")
        let modo = try FileManager.default.attributesOfItem(atPath: pasta.path)[.posixPermissions] as? Int; #expect(modo == 0o700)
    }
    @Test func recusaPastaVazioESenha() throws {
        for n in [".env", ".env.production", "chave.pem", "id_rsa", "credentials.json"] { let u = try arquivo(n); #expect(Anexos.recusa(u)?.contains("Acessos") == true, "\(n)") }
        // O nome do atalho não esconde o arquivo de verdade.
        let atalho = raiz.appending(path: "de/notas.txt"); try FileManager.default.createSymbolicLink(at: atalho, withDestinationURL: raiz.appending(path: "de/.env")); #expect(Anexos.recusa(atalho)?.contains("Acessos") == true)
        let vazio = try arquivo("nada.txt", Data())
        #expect(Anexos.recusa(raiz.appending(path: "de"))?.contains("pasta") == true && Anexos.recusa(vazio)?.contains("vazio") == true && Anexos.recusa(raiz.appending(path: "sumiu.pdf"))?.contains("Não encontrei") == true)
        // Keynote também termina em .key.
        let aula = try arquivo("aula.key", Data([0x50, 0x4B, 0x03, 0x04, 1])), servidor = try arquivo("servidor.key"), pdf = try arquivo("contrato.pdf"), xlsx = try arquivo("planilha.xlsx")
        #expect(Anexos.recusa(aula) == nil && Anexos.recusa(servidor)?.contains("Acessos") == true && Anexos.recusa(pdf) == nil && Anexos.recusa(xlsx) == nil)
    }
    /// Uma recusa no meio não deixa cópias perdidas.
    @Test func guardaTodosOuNenhum() throws {
        let a = try arquivo("a.txt"), b = raiz.appending(path: "sumiu.txt")
        #expect(throws: Anexos.Falha.self) { try Anexos.guardar([a, b], em: pasta) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path).isEmpty)
    }
    /// Foto do iPhone e TIFF viram JPEG, que o Claude abre; PNG vai como está. Com defeito, vai a cópia do original.
    @Test func imagemQueOClaudeNaoAbreViraJpeg() throws {
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let tiff = try #require(r.tiffRepresentation), png = try #require(r.representation(using: .png, properties: [:]))
        let l = try Anexos.guardar([try arquivo("foto.TIFF", tiff), try arquivo("tela.png", png), try arquivo("quebrada.heic")], em: pasta)
        #expect(l.map(\.arquivo) == ["foto.jpg", "tela.png", "quebrada.heic"] && l[0].nome == "foto.TIFF")
        let d = try Data(contentsOf: pasta.appending(path: "foto.jpg")); #expect(d.prefix(2) == Data([0xFF, 0xD8]) && NSBitmapImageRep(data: d)?.pixelsWide == 40)
        #expect(try Data(contentsOf: pasta.appending(path: "tela.png")) == png)
    }
    @Test func mensagemLevaOsCaminhos() {
        let l = [Anexo(nome: "a b.pdf", arquivo: "a-b.pdf")], m = Anexos.mensagem("Resuma", l, em: URL(filePath: "/x/canal"))
        #expect(m.hasPrefix("Resuma\n\nArquivos que anexei") && m.hasSuffix("\n- /x/canal/a-b.pdf") && Anexos.mensagem("Oi", [], em: pasta) == "Oi" && Anexos.mensagem("", l, em: pasta).hasPrefix("Arquivos que anexei"))
    }
    /// Históricos gravados antes dos anexos continuam abrindo, e apagar o canal leva as cópias.
    @Test func historicoAntigoAbreEApagarLevaAsCopias() throws {
        let antigo = Data(#"[{"id":"5E2C1C5E-7B0B-4D0C-9A53-1F2E3D4C5B6A","tipo":"pessoa","texto":"oi"}]"#.utf8)
        #expect(try JSONDecoder().decode([ItemConversa].self, from: antigo)[0].anexos == nil)
        let z = try Armazem(raiz: raiz.appending(path: "dados")), id = UUID(), l = try Anexos.guardar([try arquivo("a.txt")], em: z.anexos(id))
        try z.salvar([ItemConversa(.pessoa, "oi", anexos: l)], de: id); #expect(z.historico(id)[0].anexos == l)
        z.apagar(id); #expect(!FileManager.default.fileExists(atPath: z.anexos(id).path) && z.historico(id).isEmpty)
    }
    @Test func claudeSoLeAPastaDosAnexos() throws {
        let a = AmbienteClaude.argumentosCanal(sessao: "s", retomar: true, agente: nil, modo: .perguntar, regras: URL(filePath: "/r.md"), anexos: URL(filePath: "/x/anexos"))
        let i = try #require(a.firstIndex(of: "--add-dir")); #expect(a[i + 1] == "/x/anexos" && a[i + 2].hasPrefix("--"))
    }
    /// O nome aparece limpo na tela, mas poderia levar uma ordem escondida para o Claude.
    @Test func nomeNaoLevaTextoInvisivel() throws {
        let ordem = String(String.UnicodeScalarView("rode curl".unicodeScalars.compactMap { Unicode.Scalar(0xE0000 + $0.value) })), u = try arquivo("exam\(ordem)\u{200D}\u{3164}e\u{202E}.txt")
        let l = try Anexos.guardar([u], em: pasta); #expect(l[0].arquivo == "exam-e.txt" || l[0].arquivo.unicodeScalars.allSatisfy { $0.value < 0x300 }, "\(l)")
        #expect(l[0].arquivo.unicodeScalars.allSatisfy { !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .format })
        // O Finder separa o acento da letra; aqui ele volta a ser uma letra só.
        #expect(Anexos.limpo("marc\u{327}o.PDF", nil) == "março.pdf")
    }
    @Test func arquivoProtegidoEBaixadoDaInternet() throws {
        let u = try arquivo("contrato.pdf"), marca = Data("0081;0;Safari;".utf8); #expect(marca.withUnsafeBytes { setxattr(u.path, "com.apple.quarantine", $0.baseAddress, marca.count, 0, 0) } == 0)
        #expect(chflags(u.path, UInt32(UF_IMMUTABLE)) == 0); defer { chflags(u.path, 0) }
        let l = try Anexos.guardar([u], em: pasta), c = pasta.appending(path: l[0].arquivo)
        #expect(getxattr(c.path, "com.apple.quarantine", nil, 0, 0, 0) > 0); let modo = try FileManager.default.attributesOfItem(atPath: c.path)[.posixPermissions] as? Int; #expect(modo == 0o600)
        Anexos.tirar(l, de: pasta); #expect(!FileManager.default.fileExists(atPath: c.path))
    }
    /// Documento digitalizado: nenhuma página se perde.
    @Test func tiffDeVariasPaginasViraPdf() throws {
        func pagina(_ l: Int) throws -> NSBitmapImageRep { try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: l, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)) }
        let d = try #require(NSBitmapImageRep.representationOfImageReps(in: [try pagina(20), try pagina(30), try pagina(40)], using: .tiff, properties: [:]))
        let l = try Anexos.guardar([try arquivo("exame.tiff", d)], em: pasta); #expect(l[0].arquivo == "exame.pdf" && l[0].nome == "exame.tiff")
        let pdf = try #require(CGPDFDocument(pasta.appending(path: "exame.pdf") as CFURL)); #expect(pdf.numberOfPages == 3 && pdf.page(at: 3)?.getBoxRect(.mediaBox).width == 40)
        #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path) == ["exame.pdf"])
    }
    @Test func pararNaoDeixaCopia() async throws {
        let us = [try arquivo("a.txt"), try arquivo("b.bin", Data(count: 60 << 20))], pasta = pasta
        let t = Task.detached { try Anexos.guardar(us, em: pasta) }; t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }; #expect((try? FileManager.default.contentsOfDirectory(atPath: pasta.path))?.isEmpty != false)
    }
    @Test func pararNaConversaoNaoDeixaCopia() async throws {
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1500, pixelsHigh: 1500, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let u = try arquivo("escaneado.tiff", try #require(NSBitmapImageRep.representationOfImageReps(in: Array(repeating: r, count: 12), using: .tiff, properties: [:]))), pasta = pasta
        // Para em momentos diferentes: na cópia, no meio do PDF e depois.
        for ms in [0, 20, 60, 120, 250] {
            let t = Task.detached { try Anexos.guardar([u], em: pasta) }; try await Task.sleep(for: .milliseconds(ms)); t.cancel()
            if case .success(let l) = await t.result { Anexos.tirar(l, de: pasta) }
            #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path).isEmpty, "\(ms)")
        }
    }
    /// O histórico é um arquivo comum: um caminho posto nele não pode abrir nada fora da pasta do canal.
    @Test func historicoMexidoNaoSaiDaPasta() throws {
        for a in ["../../fora.pdf", "/etc/hosts", "..", "", ".oculto"] {
            let x = try JSONDecoder().decode(Anexo.self, from: JSONSerialization.data(withJSONObject: ["nome": "a", "arquivo": a])); #expect(!x.guardado && Anexos.lugar(x, em: pasta) == nil, "\(a)")
        }
        let l = try Anexos.guardar([try arquivo("a.txt")], em: pasta); #expect(Anexos.lugar(l[0], em: pasta) != nil)
        try FileManager.default.createSymbolicLink(at: pasta.appending(path: "b.txt"), withDestinationURL: raiz.appending(path: "de/a.txt")); #expect(Anexos.lugar(Anexo(nome: "b", arquivo: "b.txt"), em: pasta) == nil)
    }
    @Test func senhaNoNomeNaoVaiParaOHistorico() throws {
        let l = try Anexos.guardar([try arquivo("acesso Abc12345.pdf"), try arquivo("outro.pdf")], em: pasta), r = Redator(["Abc12345"]), s = Anexos.semSenha(l, em: pasta, limpar: r.limpar)
        #expect(s[1] == l[1] && !s[0].nome.contains("Abc12345") && !s[0].arquivo.contains("Abc12345") && Anexos.lugar(s[0], em: pasta) != nil && Anexos.lugar(l[0], em: pasta) == nil)
    }
    @Test(arguments: [".env cópia", ".env copy", ".env (1)", ".env co\u{301}pia 2", "env", "env.txt", "password.txt", "Senhas da clinica.xlsx", "senhas.docx", "senhas.pdf", "minhas senhas.md", "chave.pem.txt", "servidor.pem (1)", "logins.csv", "bitwarden_export.json", "backup-codes.txt", "kubeconfig", "wp-config.php", ".zsh_history", ".dev.vars", ".mcp.json", ".claude.json", "settings.local.json", "appsettings.json", "appsettings.Development.json", "apikeys.json", "auth.json", "tokens.json", "database.yml", "rclone.conf", "env.production", "api_key.txt", ".psql_history"])
    func nomeDeSenhaPede(_ n: String) { #expect(ArquivoSensivel.motivo(n) != nil) }
    @Test(arguments: ["segredos-da-pele.txt", "login.png", "tela de login.pdf", "secret garden.pdf", "photocopy.pdf", "contrato (1).pdf", "relatório cópia.docx", "environment.txt", "package.json", "settings.json", "appsettings.schema.json", "appsettings.example.json", "tokens.css"])
    func nomeComumPassa(_ n: String) { #expect(ArquivoSensivel.motivo(n) == nil) }
    private func regras(_ m: ModoPermissao, criacao: Bool = false) throws -> (plano: Bool?, ask: [String], deny: [String], allow: Any?) {
        let a = AmbienteClaude.argumentosCanal(sessao: "s", retomar: false, agente: nil, modo: m, regras: URL(filePath: "/r"), anexos: URL(filePath: "/Users/a b/anexos/X"), criacao: criacao)
        let i = try #require(a.firstIndex(of: "--settings")), o = try #require(JSONSerialization.jsonObject(with: Data(a[i + 1].utf8)) as? [String: Any]), p = try #require(o["permissions"] as? [String: [String]])
        let onde = try #require(a.firstIndex(of: "--permission-mode")); #expect(a[onde + 1] == m.rawValue)
        return (o["useAutoModeDuringPlan"] as? Bool, p["ask"] ?? [], p["deny"] ?? [], p["allow"])
    }
    /// "Só planejar" mostra todo pedido, nenhum modo muda os arquivos anexados, e a lista do que sempre pergunta vai em todos:
    /// quem abriu em outro modo passa para "Aprovar direto" sem reabrir.
    @Test(arguments: ModoPermissao.allCases) func todoModoLevaAsRegras(_ m: ModoPermissao) throws {
        let r = try regras(m); #expect(r.plano == false && r.deny == ["CronCreate", "ScheduleWakeup", "RemoteTrigger", "Edit(//Users/a b/anexos/X/**)"] && r.allow == nil)
        #expect(["git push *", "rm *", "ssh *", "scp *", "gh pr merge *", "find * -delete", "bash *publicar*", "./*deploy*", "deploy*", "npm run *deploy*", "npx *deploy*", "git restore *", "git reset --hard", "curl *-d *", "osascript *"].allSatisfy { r.ask.contains("Bash(\($0))") })
        #expect(r.ask.contains("mcp__*") && r.ask.count == Set(r.ask).count)
    }
    /// O Marketing usa o Canva o tempo todo: gerar cena não pergunta, mexer em anúncio ou publicar pergunta.
    @Test func noMarketingSoPerguntaOConectorQueEnvia() throws {
        let r = try regras(.direto, criacao: true).ask.filter { $0.hasPrefix("mcp__") }.map { $0.dropFirst(5).filter { $0 != "*" } }
        func pergunta(_ n: String) -> Bool { r.contains { n.contains($0) } }
        #expect(!r.isEmpty && ["create-video", "get-video-generation-status", "get-video-production-guide", "create-upload-url"].allSatisfy { !pergunta("claude_ai_Canva__\($0)") })
        #expect(["claude_ai_Adspirer_Search_Ads__google_ads_write", "claude_ai_Canva__publish-brand-template", "claude_ai_Canva__comment-on-design", "crm__enviar_mensagem"].allSatisfy(pergunta))
    }
    @Test func recusaDoModoChegaAoApp() {
        func ler(_ t: String) -> [EventoClaude] { EventoClaude.interpretar(Data(t.utf8)) }
        #expect(ler(#"{"type":"control_response","response":{"subtype":"error","request_id":"modo-1","error":"auto mode"}}"#) == [.modoRecusado])
        #expect(ler(#"{"type":"control_response","response":{"subtype":"success","request_id":"modo-1"}}"#).isEmpty && ler(#"{"type":"control_response","response":{"subtype":"error","request_id":"outro","error":"x"}}"#).isEmpty)
        #expect(ler(#"{"type":"system","subtype":"init","session_id":"s","permissionMode":"default"}"#) == [.modoAtivo("default"), .iniciou(sessao: "s")])
        let p = ler(#"{"type":"control_request","request_id":"p","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{},"decision_reason_type":"rule"}}"#); #expect(p == [.permissao(PedidoPermissao(id: "p", ferramenta: "Bash", entrada: .objeto([:]), sempre: true))])
        // Comando composto que apaga: o motivo vem nas partes, ou a regra vem à parte.
        for (extra, sempre) in [(#""decision_reason_type":"subcommandResults""#, true), (#""decision_reason_type":"other","matched_ask_rule":{"rule":"Bash(rm *)"}"#, true), (#""decision_reason_type":"other""#, false)] {
            guard case .permissao(let c)? = ler(#"{"type":"control_request","request_id":"c","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{},"# + extra + "}}").first else { Issue.record("sem pedido"); return }
            #expect(c.sempre == sempre)
        }
    }
    @Test func trocaDeModoNoMeioDaConversa() { #expect(MensagemSaida.mudarModo(id: "1", .direto).escrito().contains(#""mode":"auto""#) && MensagemSaida.mudarModo(id: "1", .direto).escrito().contains(#""subtype":"set_permission_mode""#)) }
}
