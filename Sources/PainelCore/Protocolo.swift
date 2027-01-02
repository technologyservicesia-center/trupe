import Foundation

/// Junta pedaços de bytes e devolve só linhas completas (o UTF-8 pode vir partido no meio de um acento).
public struct SeparadorDeLinhas: Sendable {
    private var resto = Data()
    public init() {}
    public mutating func receber(_ dados: Data) -> [Data] {
        resto.append(dados)
        var linhas: [Data] = []
        var inicio = resto.startIndex
        while let fim = resto[inicio...].firstIndex(of: 0x0A) {
            if fim > inicio { linhas.append(Data(resto[inicio..<fim])) }
            inicio = resto.index(after: fim)
        }
        resto = Data(resto[inicio...])
        return linhas
    }
    public mutating func finalizar() -> Data? {
        defer { resto = Data() }
        return resto.isEmpty ? nil : resto
    }
}

public struct PedidoPermissao: Sendable, Equatable, Identifiable {
    public let id: String
    public let ferramenta: String
    public let entrada: ValorJSON
    /// O ajudante que pediu; vazio quando foi a própria conversa.
    public let ajudante: String?
    /// Está na lista do que sempre pergunta: publicar, apagar ou enviar.
    public let sempre: Bool
    /// Uma ação no Chrome que só pergunta por causa da regra da própria Trupe. Com outra origem (uma regra da pessoa, um alerta do Claude), quem responde é a pessoa.
    public let doChrome: Bool
    /// O site aberto no Chrome em que a ação acontece.
    public let site: String?
    public init(id: String, ferramenta: String, entrada: ValorJSON, ajudante: String? = nil, sempre: Bool = false, doChrome: Bool = false, site: String? = nil) {
        self.id = id; self.ferramenta = ferramenta; self.entrada = entrada; self.ajudante = ajudante; self.sempre = sempre; self.doChrome = doChrome; self.site = site
    }
}

/// Agente chamado por uma conversa.
public struct Ajudante: Sendable, Equatable {
    public let agente: String
    /// A chamada da conversa que espera por ele.
    public let chamada: String?
    public init(agente: String, chamada: String? = nil) { self.agente = agente; self.chamada = chamada }
}

public enum EventoClaude: Sendable, Equatable {
    case iniciou(sessao: String)
    case delta(String)
    case texto(String)
    case ferramenta(id: String, nome: String, resumo: String)
    case ferramentaFalhou(id: String, motivo: String)
    /// O Claude leu uma mensagem mandada no meio do trabalho.
    case leu(UUID)
    /// Um ajudante começou e a conversa espera por ele.
    case ajudanteComecou(id: String, Ajudante)
    /// `id` é o do ajudante ou o da chamada que o criou.
    case ajudanteTerminou(id: String)
    /// Todos os ajudantes que trabalham em segundo plano agora; troca a lista anterior.
    case segundoPlano([String: Ajudante])
    case permissao(PedidoPermissao)
    case cancelouPedido(String)
    case controleDesconhecido(String)
    case semLogin
    /// Os comandos que seguem rodando depois da resposta. A conversa retoma sozinha quando cada um acaba.
    case comandos(Set<String>)
    case comandoComecou(id: String, chamada: String)
    /// Esta chamada abre algo que não acaba, como um servidor de teste: ninguém espera por ele.
    case ficaLigado(chamada: String)
    case terminouTurno(sessao: String, erro: String?)
    /// O modo de permissão que o Claude está usando, dito no começo de cada turno.
    case modoAtivo(String)
    /// O Claude não aceitou a troca de modo pedida no meio da conversa.
    case modoRecusado
    case encerrou(codigo: Int32, erros: String)

    public static func interpretar(_ linha: Data) -> [EventoClaude] {
        guard let j = ValorJSON.ler(linha), let tipo = j["type"]?.comoTexto else { return [] }
        let deSubagente = j["parent_tool_use_id"]?.comoTexto != nil
        switch tipo {
        case "system": return interpretarSistema(j)
        case "stream_event":
            guard !deSubagente, let d = j["event"]?["delta"], d["type"]?.comoTexto == "text_delta",
                  let t = d["text"]?.comoTexto else { return [] }
            return [.delta(t)]
        case "assistant":
            if j["error"]?.comoTexto == "authentication_failed" { return [.semLogin] }
            return (j["message"]?["content"]?.comoLista ?? []).flatMap { b -> [EventoClaude] in
                switch b["type"]?.comoTexto {
                case "text":
                    guard !deSubagente, let t = b["text"]?.comoTexto, !t.isEmpty else { return [] }
                    return [.texto(t)]
                case "tool_use":
                    guard let nome = b["name"]?.comoTexto, nome != "AskUserQuestion" else { return [] }
                    let id = b["id"]?.comoTexto ?? "", passo = EventoClaude.ferramenta(id: id, nome: nome, resumo: ResumoFerramenta.curto(nome, b["input"] ?? .nulo))
                    return nome == "Bash" && ResumoFerramenta.ficaLigado(b["input"]?["command"]?.comoTexto ?? "") ? [.ficaLigado(chamada: id), passo] : [passo]
                default: return []
                }
            }
        case "user":
            // Cada mensagem volta quando é lida; só as do meio do trabalho têm identificação dada por nós.
            if j["isReplay"]?.comoLogico == true { return j["uuid"]?.comoTexto.flatMap(UUID.init(uuidString:)).map { [.leu($0)] } ?? [] }
            return (j["message"]?["content"]?.comoLista ?? []).flatMap { b -> [EventoClaude] in
                guard b["type"]?.comoTexto == "tool_result", let id = b["tool_use_id"]?.comoTexto else { return [] }
                guard b["is_error"]?.comoLogico == true else { return [.ajudanteTerminou(id: id)] }
                let c = b["content"]
                let t = c?.comoTexto ?? c?.comoLista?.compactMap { $0["text"]?.comoTexto }.joined(separator: "\n") ?? ""
                return [.ajudanteTerminou(id: id), .ferramentaFalhou(id: id, motivo: t)]
            }
        case "control_request":
            guard let id = j["request_id"]?.comoTexto else { return [] }
            guard let r = j["request"], r["subtype"]?.comoTexto == "can_use_tool", let f = r["tool_name"]?.comoTexto
            else { return [.controleDesconhecido(id)] }
            // Num comando composto ("npm test && rm -rf dist"), o Claude diz só que o motivo está nas partes: na dúvida, conta como o que sempre pergunta.
            let motivo = r["decision_reason_type"]?.comoTexto, sempre = motivo == "rule" || motivo == "subcommandResults" || r["matched_ask_rule"] != nil
            return [.permissao(PedidoPermissao(id: id, ferramenta: f, entrada: r["input"] ?? .objeto([:]), ajudante: r["agent_id"]?.comoTexto, sempre: sempre,
                                               doChrome: ChromeClaude.regraNossa(r), site: ChromeClaude.regraNossa(r) ? ChromeClaude.site(r["decision_reason"]?.comoTexto) : nil))]
        case "control_cancel_request":
            return j["request_id"]?.comoTexto.map { [.cancelouPedido($0)] } ?? []
        case "control_response":
            guard let r = j["response"], r["subtype"]?.comoTexto == "error", r["request_id"]?.comoTexto?.hasPrefix(MensagemSaida.trocaDeModo) == true else { return [] }
            return [.modoRecusado]
        case "result":
            let falhou = j["is_error"]?.comoLogico == true || (j["subtype"]?.comoTexto ?? "success") != "success"
            let lista = j["errors"]?.comoLista?.compactMap(\.comoTexto).joined(separator: "\n")
            let motivo = j["result"]?.comoTexto ?? (lista?.isEmpty == false ? lista : nil) ?? j["subtype"]?.comoTexto ?? "erro desconhecido"
            return [.terminouTurno(sessao: j["session_id"]?.comoTexto ?? "", erro: falhou ? motivo : nil)]
        default: return []
        }
    }

    private static func interpretarSistema(_ j: ValorJSON) -> [EventoClaude] {
        /// Só agentes interessam: comandos demorados e tarefas internas do Claude Code usam os mesmos avisos.
        func ajudante(_ t: ValorJSON) -> Ajudante? {
            guard t["task_type"]?.comoTexto == "local_agent", t["ambient"]?.comoLogico != true else { return nil }
            return Ajudante(agente: t["subagent_type"]?.comoTexto ?? "", chamada: t["tool_use_id"]?.comoTexto)
        }
        /// Os vigias do próprio Claude Code não contam: não são trabalho de ninguém.
        func comando(_ t: ValorJSON) -> Bool { ["local_bash", "local_workflow", "remote_agent"].contains(t["task_type"]?.comoTexto ?? "") && t["ambient"]?.comoLogico != true }
        let id = j["task_id"]?.comoTexto
        switch j["subtype"]?.comoTexto {
        case "init":
            let modo = j["permissionMode"]?.comoTexto.map { [EventoClaude.modoAtivo($0)] } ?? []
            return modo + (j["session_id"]?.comoTexto.map { [.iniciou(sessao: $0)] } ?? [])
        case "task_started":
            if let id, comando(j), let c = j["tool_use_id"]?.comoTexto { return [.comandoComecou(id: id, chamada: c)] }
            // Os de segundo plano chegam pela lista completa, em background_tasks_changed.
            guard let id, let a = ajudante(j), j["is_backgrounded"]?.comoLogico != true else { return [] }
            return [.ajudanteComecou(id: id, a)]
        case "task_updated":
            // Foi para segundo plano no meio do caminho: a conversa não espera mais por ele.
            guard let id, j["patch"]?["is_backgrounded"]?.comoLogico == true else { return [] }
            return [.ajudanteTerminou(id: id)]
        case "task_notification": return id.map { [.ajudanteTerminou(id: $0)] } ?? []
        case "background_tasks_changed":
            let todos = j["tasks"]?.comoLista ?? [], vivos = todos.compactMap { t in t["task_id"]?.comoTexto.flatMap { i in ajudante(t).map { (i, $0) } } }
            return [.segundoPlano(Dictionary(vivos) { a, _ in a }), .comandos(Set(todos.filter(comando).compactMap { $0["task_id"]?.comoTexto }))]
        default: return []
        }
    }
}

public enum ResumoFerramenta {
    /// A linha que fica na conversa. Os segredos saem antes do corte: cortado ao meio, um deles não seria reconhecido.
    public static func linha(_ resumo: String, _ limpar: Redator) -> String { String(limpar.limpar(resumo).split(separator: "\n").first?.prefix(160) ?? "") }
    public static func nome(_ f: String) -> String {
        switch f {
        case "Bash": "Comando"
        case "Read": "Leu"
        case "Edit", "NotebookEdit": "Editou"
        case "Write": "Escreveu"
        case "Grep", "Glob": "Procurou"
        case "WebFetch", "WebSearch": "Internet"
        case "Task", "Agent": "Chamou um agente"
        default: ChromeClaude.acao(f) == nil ? f : "Chrome"
        }
    }
    private static let campos = ["command": "Comando", "description": "Para quê", "file_path": "Arquivo", "old_string": "Texto atual",
                                 "new_string": "Texto novo", "content": "Conteúdo", "url": "Endereço", "query": "Busca", "plan": "Plano", "actions": "Ações", "action": "Ação", "text": "Texto", "tabId": "Aba"]
    /// Texto inteiro: quem mostra deve primeiro esconder segredos e só depois cortar.
    public static func curto(_ nome: String, _ e: ValorJSON) -> String {
        if let a = ChromeClaude.acao(nome) { return ChromeClaude.resumo(a, e) }
        for chave in ["description", "file_path", "command", "pattern", "url", "query", "path", "prompt", "skill"] {
            if let t = e[chave]?.comoTexto, !t.isEmpty { return t }
        }
        return ""
    }
    public struct Campo: Sendable, Equatable { public let rotulo: String, valor: String, suspeito: Bool }
    private static let ordem = ["file_path", "notebook_path", "url", "command", "path"]
    public static let destinos: Set<String> = ["file_path", "notebook_path", "url"]

    /// Tudo o que a pessoa vai autorizar, com o destino primeiro e sem nada invisível.
    public static func completo(_ e: ValorJSON) -> (destino: [Campo], resto: [Campo]) {
        guard case .objeto(let campos) = e else { return ([], [campo("Pedido", e)]) }
        let chaves = campos.keys.sorted { (ordem.firstIndex(of: $0) ?? 99, $0) < (ordem.firstIndex(of: $1) ?? 99, $1) }
        let todos = chaves.map { ($0, campo(Self.campos[$0] ?? $0, campos[$0] ?? .nulo)) }
        return (todos.filter { destinos.contains($0.0) }.map(\.1), todos.filter { !destinos.contains($0.0) }.map(\.1))
    }
    private static func campo(_ rotulo: String, _ v: ValorJSON) -> Campo {
        let (r, a) = visivel(rotulo), (t, b) = visivel(v.comoTexto ?? v.escrito(bonito: true))
        return Campo(rotulo: r, valor: t, suspeito: a || b)
    }
    /// Caracteres de controle ou de formato aparecem como ⟨U+202E⟩ em vez de alterar a leitura.
    public static func visivel(_ t: String) -> (String, Bool) {
        var r = String.UnicodeScalarView(), achou = false
        for s in t.unicodeScalars {
            let c = s.properties.generalCategory
            let oculto = (c == .control && s != "\n" && s != "\t") || c == .format || c == .lineSeparator || c == .paragraphSeparator
                || (c == .spaceSeparator && s != " ")
            if oculto { achou = true; r.append(contentsOf: "⟨U+\(String(format: "%04X", s.value))⟩".unicodeScalars) } else { r.append(s) }
        }
        return (String(r), achou)
    }
}

public enum MensagemSaida {
    /// Com `id`, o Claude diz quando leu, e dá para retirar antes disso.
    public static func usuario(_ texto: String, id: UUID? = nil) -> ValorJSON {
        .objeto(["type": .texto("user"), "message": .objeto(["role": .texto("user"), "content": .texto(texto)])].merging(id.map { ["uuid": .texto($0.uuidString.lowercased())] } ?? [:]) { $1 })
    }
    /// Tira da fila uma mensagem que o Claude ainda não leu (comprovado no CLI 2.1.311).
    public static func retirar(id: String, _ mensagem: UUID) -> ValorJSON { controle(id, "cancel_async_message", ["message_uuid": .texto(mensagem.uuidString.lowercased())]) }
    public static func inicializar(id: String) -> ValorJSON { controle(id, "initialize") }
    public static func interromper(id: String) -> ValorJSON { controle(id, "interrupt") }
    static let trocaDeModo = "modo-"
    /// Vale já para a próxima ação, no meio do trabalho (comprovado no CLI 2.1.311).
    public static func mudarModo(id: String, _ m: ModoPermissao) -> ValorJSON { controle(trocaDeModo + id, "set_permission_mode", ["mode": .texto(m.rawValue)]) }
    private static func controle(_ id: String, _ sub: String, _ mais: [String: ValorJSON] = [:]) -> ValorJSON {
        .objeto(["type": .texto("control_request"), "request_id": .texto(id), "request": .objeto(mais.merging(["subtype": .texto(sub)]) { $1 })])
    }
    public static func permitir(_ id: String, entrada: ValorJSON) -> ValorJSON {
        resposta(id, .objeto(["behavior": .texto("allow"), "updatedInput": entrada]))
    }
    public static func negar(_ id: String, motivo: String) -> ValorJSON {
        resposta(id, .objeto(["behavior": .texto("deny"), "message": .texto(motivo)]))
    }
    private static func resposta(_ id: String, _ corpo: ValorJSON) -> ValorJSON {
        .objeto(["type": .texto("control_response"),
                 "response": .objeto(["subtype": .texto("success"), "request_id": .texto(id), "response": corpo])])
    }
    public static func naoSuportado(_ id: String) -> ValorJSON {
        .objeto(["type": .texto("control_response"),
                 "response": .objeto(["subtype": .texto("error"), "request_id": .texto(id), "error": .texto("Não suportado pelo Trupe")])])
    }
    /// Devolve a pergunta original acrescida das respostas escolhidas.
    public static func responderPergunta(_ p: PedidoPermissao, respostas: [String: String]) -> ValorJSON {
        var campos: [String: ValorJSON] = [:]
        if case .objeto(let o) = p.entrada { campos = o }
        campos["answers"] = .objeto(respostas.mapValues { .texto($0) })
        return permitir(p.id, entrada: .objeto(campos))
    }
}
