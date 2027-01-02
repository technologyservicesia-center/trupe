import Foundation

/// O Chrome da pessoa, já com as contas dela abertas, usado pela extensão Claude in Chrome. Sem `--chrome`, o Claude Code não liga essas ferramentas.
public enum ChromeClaude {
    static let prefixo = "mcp__claude-in-chrome__"
    /// Olhar, andar, clicar e escrever: o que cabe em "permitir este site". Rodar código na página, mandar um arquivo do Mac, ler o tráfego
    /// e tudo o que uma versão nova trouxer ficam de fora, e perguntam sempre.
    static let comuns: Set<String> = ["navigate", "computer", "form_input", "find", "read_page", "get_page_text", "read_console_messages"]
    /// Mexem só na janela que a própria conversa abriu, sem site nenhum.
    static let abas: Set<String> = ["tabs_context_mcp", "tabs_create_mcp", "tabs_close_mcp"]

    public static func acao(_ ferramenta: String) -> String? { ferramenta.hasPrefix(prefixo) ? String(ferramenta.dropFirst(prefixo.count)) : nil }
    /// Como o pedido chega quando é só a regra `mcp__*` de `AmbienteClaude.ajustes` que o faz perguntar.
    static func regraNossa(_ r: ValorJSON) -> Bool {
        guard r["tool_kind"]?.comoTexto == "browser" else { return false }
        if let q = r["matched_ask_rule"] { return q["source"]?.comoTexto == "flagSettings" && q["tool_name"]?.comoTexto == "mcp__*" && r["decision_reason_type"]?.comoTexto == "other" }
        return r["decision_reason_type"]?.comoTexto == "rule" && r["decision_reason_rule_source"]?.comoTexto == "flagSettings"
    }
    /// O site da ação, dito pelo Claude Code, e nunca pela página (comprovado no CLI 2.1.311).
    static func site(_ motivo: String?) -> String? {
        let comeco = "Claude in Chrome action on "
        guard let motivo, motivo.hasPrefix(comeco) else { return nil }
        return lugar(String(motivo.dropFirst(comeco.count)), so: true)
    }
    /// Os sites que o pedido usa; vazio quando ele só mexe nas abas da conversa. nil quando algo nele pede uma leitura própria.
    /// Num lote, o Claude Code diz só o site do começo: a ida para outro endereço, no meio dele, passaria sem ninguém ver.
    public static func sites(_ p: PedidoPermissao) -> Set<String>? {
        guard p.doChrome, let a = acao(p.ferramenta) else { return nil }
        if abas.contains(a) { return [] }
        guard let site = p.site else { return nil }
        let passos = passos(p)
        // Cada aba pode estar num site, e o Claude Code diz só o da primeira.
        guard !passos.isEmpty, passos.dropFirst().allSatisfy({ $0.1["tabId"] == passos[0].1["tabId"] }) else { return nil }
        var r: Set = [site]
        for (n, e) in passos {
            // Guardar a imagem da página no Mac é mais do que olhar: ela pode ter dados de paciente.
            guard comuns.contains(n), e["save_to_disk"] == nil || e["save_to_disk"] == .logico(false) else { return nil }
            if n == "navigate" { guard let s = e["url"]?.comoTexto.flatMap({ lugar($0) }) else { return nil }; r.insert(s) }
        }
        return r
    }
    private static func passos(_ p: PedidoPermissao) -> [(String, ValorJSON)] {
        guard let a = acao(p.ferramenta) else { return [] }
        return a == "browser_batch" ? (p.entrada["actions"]?.comoLista ?? []).map { ($0["name"]?.comoTexto ?? "", $0["input"] ?? .nulo) } : [(a, p.entrada)]
    }
    /// Os que o botão do cartão oferece liberar. Numa lista comprida, um site ruim passaria despercebido.
    public static func aLiberar(_ p: PedidoPermissao) -> [String] { let s = sites(p) ?? []; return s.count > 2 ? [] : s.sorted() }
    /// A pessoa já liberou, nesta conversa, tudo o que o pedido usa.
    public static func cabe(_ p: PedidoPermissao, em liberados: Set<String>) -> Bool {
        guard let s = sites(p), !liberados.isEmpty else { return false }
        return s.isSubset(of: liberados)
    }
    /// `exemplo.com` ou `localhost:3000`. O navegador lê `\`, `@` e espaços escondidos de outro jeito: com qualquer um deles antes do caminho, não há certeza de para onde vai.
    static func lugar(_ t: String, so: Bool = false) -> String? {
        let l = t.lowercased(), fim = so ? "$" : "(?:[/?#].*)?$"
        guard let m = l.wholeMatch(of: try! Regex("^\(so ? "" : "(?:https?://)?")([a-z0-9](?:[a-z0-9.-]*[a-z0-9])?(?::[0-9]{1,5})?)\(fim)", as: (Substring, Substring).self)) else { return nil }
        // Sem ponto, "back" e "forward" andam no histórico, e não se sabe até onde.
        let s = String(m.1), noMac = s == "localhost" || s.hasPrefix("localhost:") || s == "127.0.0.1" || s.hasPrefix("127.0.0.1:")
        // Sem o `s`, a rede no meio do caminho pode trocar a página: só vale para o que roda neste Mac.
        return (s.contains(".") || noMac) && (noMac || !l.hasPrefix("http:")) ? s : nil
    }

    /// O que a conversa mostra de cada passo. Não diz que já fez: a linha aparece antes de a pessoa permitir.
    static func resumo(_ a: String, _ e: ValorJSON) -> String {
        switch a {
        case "navigate": return "Abrir \(e["url"]?.comoTexto ?? "uma página")"
        case "computer":
            return switch e["action"]?.comoTexto ?? "" {
            case "screenshot", "zoom": "Olhar a página"
            case "type": "Escrever na página"
            case "key": "Apertar uma tecla"
            case "scroll", "scroll_to": "Rolar a página"
            case "wait": "Esperar a página"
            case "hover": "Passar o mouse na página"
            default: "Clicar na página"
            }
        case "form_input": return "Preencher um campo"
        case "find": return "Procurar na página"
        case "read_page", "get_page_text", "read_console_messages": return "Ler a página"
        case "browser_batch": let n = e["actions"]?.comoLista?.count ?? 0; return n == 1 ? "1 ação na página" : "\(n) ações na página"
        case "javascript_tool": return "Rodar um código na página"
        case "file_upload", "upload_image": return "Mandar um arquivo para a página"
        default: return abas.contains(a) ? "Cuidar das abas" : a
        }
    }
    /// O que o cartão pergunta, depois de "O Claude quer".
    public static func pedido(_ p: PedidoPermissao) -> String? {
        guard let a = acao(p.ferramenta) else { return nil }
        // Num lote, o título diz o que há de mais sério dentro dele.
        let nomes = Set(passos(p).map(\.0)), onde = p.site.map { "em \($0), " } ?? ""
        if nomes.contains("javascript_tool") { return "rodar um código \(onde)no seu Chrome" }
        if !nomes.isDisjoint(with: ["file_upload", "upload_image"]) { return "mandar um arquivo \(onde)pelo seu Chrome" }
        return switch a {
        case "tabs_context_mcp": "abrir uma janela no seu Chrome e ver as abas dela"
        case "tabs_create_mcp": "abrir uma aba no seu Chrome"
        case "tabs_close_mcp": "fechar uma aba que abriu no seu Chrome"
        case "navigate": p.site.map { "abrir \($0) no seu Chrome" } ?? "abrir uma página no seu Chrome"
        // O lote pode ir a mais de um site: o título diz todos.
        default: (sites(p) ?? p.site.map { [$0] }).map { "usar \($0.sorted().joined(separator: " e ")) no seu Chrome" } ?? "usar o seu Chrome"
        }
    }
    /// Há um navegador em que a extensão funciona.
    public static func temNavegador(_ aplicativos: [URL]) -> Bool {
        ["Google Chrome", "Chromium", "Microsoft Edge", "Brave Browser"].contains { n in aplicativos.contains { FileManager.default.isExecutableFile(atPath: $0.appending(path: "\(n).app/Contents/MacOS/\(n)").path) } }
    }
}
