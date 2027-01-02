import Foundation
import Testing
@testable import PainelCore

@Suite struct ChromeClaudeTestes {
    private func pedido(_ n: String, _ entrada: String = "{}", site: String? = "example.com", tipo: String = "browser", regra: String = #""decision_reason_type":"other","matched_ask_rule":{"source":"flagSettings","tool_name":"mcp__*"}"#) throws -> PedidoPermissao {
        let motivo = site.map { "Claude in Chrome action on \($0)" } ?? "Claude in Chrome action"
        let l = #"{"type":"control_request","request_id":"p","request":{"subtype":"can_use_tool","tool_name":"\#(n)","tool_kind":"\#(tipo)","decision_reason":"\#(motivo)",\#(regra),"input":\#(entrada)}}"#
        guard case .permissao(let p)? = EventoClaude.interpretar(Data(l.utf8)).first else { throw CocoaError(.coderInvalidValue) }
        return p
    }
    private func chrome(_ n: String, _ entrada: String = "{}", site: String? = "example.com") throws -> PedidoPermissao { try pedido("mcp__claude-in-chrome__\(n)", entrada, site: site) }

    /// Liga nas conversas comuns, e cada ação continua perguntando. No Marketing, onde os conectores não perguntam sempre, fica desligado.
    @Test func ligaSoOndeCadaAcaoPergunta() {
        for m in ModoPermissao.allCases { for criacao in [false, true] { for chrome in [false, true] {
            let a = AmbienteClaude.argumentosCanal(sessao: "s", retomar: true, agente: "revisor", modo: m, regras: URL(filePath: "/r"), criacao: criacao, chrome: chrome)
            #expect(a.contains("--chrome") == (chrome && !criacao) && a.contains("--no-chrome") != a.contains("--chrome") && (!a.contains("--chrome") || a.contains { $0.contains("\"mcp__*\"") }))
        } } }
        #expect(!ChromeClaude.temNavegador([URL(filePath: "/pasta/que/nao/existe")]))
    }
    @Test func liberaSoOSiteEscolhido() throws {
        let um: Set = ["example.com"]
        for p in try [chrome("navigate", #"{"url":"https://example.com/a?b=1#c"}"#), chrome("navigate", #"{"url":"EXAMPLE.com"}"#), chrome("computer", #"{"action":"left_click"}"#), chrome("get_page_text"), chrome("form_input", #"{"value":"x"}"#),
                      chrome("browser_batch", #"{"actions":[{"name":"computer","input":{"action":"type","text":"oi"}},{"name":"navigate","input":{"url":"https://example.com/x"}}]}"#)] {
            #expect(ChromeClaude.sites(p) == um && ChromeClaude.cabe(p, em: um) && !ChromeClaude.cabe(p, em: []) && !ChromeClaude.cabe(p, em: ["www.example.com", "com", "example.org"]), "\(p)")
        }
        // As abas são da própria conversa: seguem depois do primeiro site liberado, e não antes.
        for n in ["tabs_context_mcp", "tabs_create_mcp", "tabs_close_mcp"] { let p = try chrome(n, site: nil); #expect(ChromeClaude.sites(p) == [] && ChromeClaude.cabe(p, em: um) && !ChromeClaude.cabe(p, em: [])) }
        // O lote diz o site do começo, e a ida para outro aparece.
        let lote = try chrome("browser_batch", #"{"actions":[{"name":"get_page_text","input":{}},{"name":"navigate","input":{"url":"https://example.org"}}]}"#)
        #expect(ChromeClaude.sites(lote) == ["example.com", "example.org"] && !ChromeClaude.cabe(lote, em: um) && ChromeClaude.cabe(lote, em: ["example.com", "example.org"]))
        #expect(try ChromeClaude.sites(chrome("computer", site: "localhost:3000")) == ["localhost:3000"] && ChromeClaude.sites(chrome("navigate", #"{"url":"http://localhost:3000/x"}"#, site: "localhost:3000")) == ["localhost:3000"])
        // Com três sites, o botão não aparece: um ruim passaria despercebido na lista.
        func ida(_ l: [String]) throws -> PedidoPermissao { try chrome("browser_batch", "{\"actions\":[" + l.map { "{\"name\":\"navigate\",\"input\":{\"url\":\"https://\($0)\"}}" }.joined(separator: ",") + "]}") }
        #expect(try ChromeClaude.aLiberar(ida(["example.org"])) == ["example.com", "example.org"] && ChromeClaude.aLiberar(ida(["example.org", "example.net"])) == [] && ChromeClaude.aLiberar(chrome("tabs_context_mcp", site: nil)) == [])
    }
    @Test func oQueSemprePergunta() throws {
        let tudo: Set = ["example.com", "example.org", "evil.com"]
        for n in ["javascript_tool", "file_upload", "upload_image", "gif_creator", "read_network_requests", "shortcuts_execute", "novidade", ""] {
            #expect(ChromeClaude.sites(try chrome(n)) == nil); let l = try chrome("browser_batch", "{\"actions\":[{\"name\":\"computer\",\"input\":{}},{\"name\":\"\(n)\",\"input\":{}}]}"); #expect(ChromeClaude.sites(l) == nil && !ChromeClaude.cabe(l, em: tudo))
        }
        for l in ["{}", #"{"actions":[]}"#, #"{"actions":"x"}"#, #"{"actions":[{}]}"#, #"{"actions":[{"name":"browser_batch","input":{"actions":[]}}]}"#] { #expect(ChromeClaude.sites(try chrome("browser_batch", l)) == nil) }
        // Sem o site dito pelo Claude Code, ou de outro conector com nome parecido, nada passa.
        #expect(try ChromeClaude.sites(chrome("computer", site: nil)) == nil && ChromeClaude.sites(pedido("mcp__outro__computer")) == nil && ChromeClaude.sites(pedido("mcp__claude-in-chrome__computer", tipo: "mcp")) == nil && ChromeClaude.sites(pedido("Bash")) == nil)
    }
    /// Uma regra da própria pessoa, um alerta do Claude ou o motivo que falta: quem responde é ela, mesmo com o site liberado.
    @Test(arguments: [#""decision_reason_type":"other","matched_ask_rule":{"source":"userSettings","tool_name":"mcp__claude-in-chrome__computer"}"#, #""decision_reason_type":"other","matched_ask_rule":{"source":"userSettings","tool_name":"mcp__*"}"#, #""decision_reason_type":"other","matched_ask_rule":{"source":"flagSettings","tool_name":"Bash"}"#,
                      #""decision_reason_type":"safetyCheck","matched_ask_rule":{"source":"flagSettings","tool_name":"mcp__*"}"#, #""decision_reason_type":"rule","decision_reason_rule_source":"userSettings""#, #""decision_reason_type":"other""#, #""x":1"#])
    func regraDeForaPergunta(_ regra: String) throws {
        for n in ["computer", "tabs_close_mcp"] { let p = try pedido("mcp__claude-in-chrome__\(n)", regra: regra); #expect(!p.doChrome && p.site == nil && ChromeClaude.sites(p) == nil) }
    }
    @Test func abasSemMotivoSaoDaRegraNossa() throws {
        let nossa = #""decision_reason_type":"rule","decision_reason_rule_source":"flagSettings""#
        #expect(try ChromeClaude.sites(pedido("mcp__claude-in-chrome__tabs_close_mcp", site: nil, regra: nossa)) == [] && ChromeClaude.sites(pedido("mcp__claude-in-chrome__tabs_close_mcp", site: nil, tipo: "mcp", regra: nossa)) == nil)
    }
    @Test func abasDiferentesEImagemGuardadaPerguntam() throws {
        func lote(_ a: String, _ b: String) throws -> Set<String>? { ChromeClaude.sites(try chrome("browser_batch", "{\"actions\":[{\"name\":\"computer\",\"input\":{\(a)}},{\"name\":\"get_page_text\",\"input\":{\(b)}}]}")) }
        for (a, b, certo) in [("\"tabId\":1", "\"tabId\":1", ["example.com"]), ("\"tabId\":1", "\"tabId\":2", nil), ("\"tabId\":1", "", nil), ("\"tabId\":1,\"save_to_disk\":true", "\"tabId\":1", nil)] as [(String, String, Set<String>?)] { let r = try lote(a, b); #expect(r == certo, "\(a) \(b)") }
        for (v, certo) in [("true", nil), ("\"sim\"", nil), ("false", ["example.com"])] as [(String, Set<String>?)] { let p = try chrome("computer", "{\"action\":\"screenshot\",\"save_to_disk\":\(v)}"); #expect(ChromeClaude.sites(p) == certo, "\(v)") }
    }
    /// O navegador lê estes endereços de um jeito, e uma leitura apressada, de outro.
    @Test(arguments: [#"https://evil.com\\@example.com"#, "https://example.com@evil.com", "https://user:x@example.com", #"https://example.com\\.evil.com"#, #"https://example.com\t.evil.com"#, #"https://exa\nmple.com"#, "https:evil.com", "https:/evil.com", "//evil.com", "javascript:alert(1)", "file:///etc/passwd", "chrome://settings", "data:text/html,x", "back", "forward", "", "http://example.com", " https://example.com", "https://example.com:99999999", "https://exаmple.com"])
    func enderecoQueEnganaPergunta(_ u: String) throws { #expect(ChromeClaude.sites(try chrome("navigate", "{\"url\":\"\(u)\"}")) == nil) }
    @Test func outroEnderecoNaoCabe() throws {
        for u in ["https://example.com.evil.com", "https://sub.example.com", "http://example.com:8443", "https://evil.com/example.com", "https://evil.com?example.com"] { #expect(!ChromeClaude.cabe(try chrome("navigate", "{\"url\":\"\(u)\"}"), em: ["example.com"]), "\(u)") }
        for s in ["example.com evil.com", "https://example.com", "example.com/", "", "example.com, which may also leave that site", "example.com tab"] { #expect(try chrome("computer", site: s).site == nil, "\(s)") }
    }
    @Test func dizEmPortugues() throws {
        #expect(ResumoFerramenta.nome("mcp__claude-in-chrome__navigate") == "Chrome" && ResumoFerramenta.nome("mcp__outro__x") == "mcp__outro__x")
        #expect(ResumoFerramenta.curto("mcp__claude-in-chrome__navigate", .objeto(["url": .texto("https://example.com")])) == "Abrir https://example.com" && ResumoFerramenta.curto("mcp__claude-in-chrome__browser_batch", .objeto(["actions": .lista([.nulo, .nulo])])) == "2 ações na página")
        let lote = try chrome("browser_batch", #"{"actions":[{"name":"navigate","input":{"url":"https://example.org"}}]}"#); #expect(ChromeClaude.pedido(lote) == "usar example.com e example.org no seu Chrome")
        #expect(try ChromeClaude.pedido(chrome("computer")) == "usar example.com no seu Chrome" && ChromeClaude.pedido(chrome("javascript_tool")) == "rodar um código em example.com, no seu Chrome" && ChromeClaude.pedido(chrome("tabs_close_mcp", site: nil)) == "fechar uma aba que abriu no seu Chrome" && ChromeClaude.pedido(pedido("Bash")) == nil)
        // Escondido no meio de um lote, o mais sério ainda aparece no título.
        for (n, t) in [("javascript_tool", "rodar um código em example.com, no seu Chrome"), ("file_upload", "mandar um arquivo em example.com, pelo seu Chrome"), ("upload_image", "mandar um arquivo em example.com, pelo seu Chrome")] {
            #expect(ChromeClaude.pedido(try chrome("browser_batch", "{\"actions\":[{\"name\":\"computer\",\"input\":{}},{\"name\":\"\(n)\",\"input\":{}}]}")) == t)
        }
    }
}
