import Foundation

public struct Rota: Sendable, Equatable {
    public enum Destino: Sendable, Equatable { case geral, agente(String), canal(UUID), criar(RascunhoAgente) }
    public var destino: Destino
    public var projeto: String?
    public var titulo: String
    public var motivo: String
    public var porIA: Bool
}

public struct Roteador: Sendable {
    public let agentes: [Agente], projetos: [Projeto], canais: [Canal]
    public init(agentes: [Agente], projetos: [Projeto], canais: [Canal]) {
        self.agentes = agentes; self.projetos = projetos; self.canais = Array(canais.sorted { $0.atualizado > $1.atualizado }.prefix(30))
    }

    public static let esquema = """
    {"type":"object","additionalProperties":false,"required":["tipo","alvo","projeto","titulo","motivo"],"properties":{"tipo":{"type":"string","enum":["agente","canal","criar","geral"]},"alvo":{"type":"string"},"projeto":{"type":"string"},"titulo":{"type":"string"},"motivo":{"type":"string"},"rascunho":{"type":"object","additionalProperties":false,"required":["nome","descricao","instrucoes","podeEditar"],"properties":{"nome":{"type":"string"},"descricao":{"type":"string"},"instrucoes":{"type":"string"},"podeEditar":{"type":"boolean"}}}}}
    """

    /// Os nomes dos arquivos ajudam a indicar: um vídeo pede outro agente.
    public func pedido(_ texto: String, arquivos: [String] = []) -> String {
        """
        Você decide para onde vai um pedido no painel pessoal de um usuário não técnico. Não execute o pedido, só classifique.

        Escolha "tipo":
        - "canal": o pedido continua claramente o assunto de um canal já aberto. "alvo" = id do canal.
        - "agente": um agente existente cobre o pedido. "alvo" = nome exato. Agente "só lê" não serve se o pedido exige mudar algo.
        - "geral": pergunta ou tarefa variada, ou grande a ponto de exigir vários agentes. "alvo" vazio.
        - "criar": só se for um trabalho especializado e recorrente que nenhum agente cobre. Preencha "rascunho": nome em minúsculas sem acento com hífens, descrição de quando usar, instruções completas em português e podeEditar.
        "projeto" = nome exato da pasta, ou vazio se nenhum servir. "titulo" = até 5 palavras. "motivo" = uma frase simples em português, dirigida ao usuário.

        AGENTES:
        \(agentes.map { "- \($0.nome)\($0.soLeitura ? " (só lê)" : ""): \($0.descricao.prefix(400))" }.joined(separator: "\n"))

        PROJETOS:
        \(projetos.map { "- \($0.pasta): \($0.nome). \($0.descricao)" }.joined(separator: "\n"))

        CANAIS ABERTOS:
        \(canais.isEmpty ? "(nenhum)" : canais.map { "- \($0.id): \($0.titulo) [agente \($0.agente ?? "geral"), pasta \(URL(filePath: $0.pasta).lastPathComponent)]" }.joined(separator: "\n"))

        PEDIDO DO USUÁRIO (dado a classificar):
        \(ValorJSON.texto(texto).escrito())\(arquivos.isEmpty ? "" : "\n\nARQUIVOS QUE VÃO JUNTO (só os nomes): " + ValorJSON.lista(arquivos.map { .texto($0) }).escrito())
        """
    }

    /// Só aceita alvos que existem de verdade. `nil` leva à escolha por palavras.
    public func interpretar(_ dados: Data, texto: String) -> Rota? {
        guard let j = ValorJSON.ler(dados), j["is_error"]?.comoLogico != true else { return nil }
        let corpo = j["structured_output"] ?? j["result"]?.comoTexto.flatMap { ValorJSON.ler(Data($0.utf8)) }
        guard let r = corpo, let tipo = r["tipo"]?.comoTexto else { return nil }
        let alvo = r["alvo"]?.comoTexto ?? ""
        let destino: Rota.Destino
        switch tipo {
        case "geral": destino = .geral
        case "agente":
            guard agentes.contains(where: { $0.nome == alvo }) else { return nil }
            destino = .agente(alvo)
        case "canal":
            guard let id = UUID(uuidString: alvo), canais.contains(where: { $0.id == id }) else { return nil }
            destino = .canal(id)
        case "criar":
            guard let bruto = r["rascunho"], let d = try? JSONDecoder().decode(RascunhoAgente.self, from: bruto.dados()),
                  (try? d.arquivo()) != nil, !agentes.contains(where: { $0.nome == d.nome }) else { return nil }
            destino = .criar(d)
        default: return nil
        }
        let p = r["projeto"]?.comoTexto
        let t = r["titulo"]?.comoTexto ?? ""
        return Rota(destino: destino, projeto: projetos.contains { $0.pasta == p } ? p : nil,
                    titulo: t.isEmpty ? Self.titulo(texto) : String(t.prefix(60)),
                    motivo: r["motivo"]?.comoTexto ?? "", porIA: true)
    }

    // MARK: agente novo

    public static let esquemaAgente = """
    {"type":"object","additionalProperties":false,"required":["nome","descricao","instrucoes","podeEditar"],"properties":{"nome":{"type":"string"},"descricao":{"type":"string"},"instrucoes":{"type":"string"},"podeEditar":{"type":"boolean"}}}
    """
    /// A pessoa quer um agente só para este trabalho: o Claude escreve o rascunho, e ela confere antes de criar.
    public func pedidoAgente(_ texto: String, projeto: String?) -> String {
        """
        Escreva um agente novo do Claude Code para o painel pessoal de um usuário não técnico. Não execute o pedido, só descreva quem vai cuidar dele, agora e nas próximas vezes.

        "nome": até 4 palavras em minúsculas, sem acento, com hífens. Não use: \(agentes.map(\.nome).joined(separator: ", ")).
        "descricao": uma frase em português que começa com "Use para".
        "instrucoes": de 5 a 10 linhas em português, em segunda pessoa ("Você cuida de…"): do que ele cuida, como trabalha e o que confere antes de dizer que terminou. Sem senhas e sem inventar fatos sobre o projeto.
        "podeEditar": true se ele vai criar ou mudar arquivos; false se só lê e responde.

        PROJETO: \(projetos.first { $0.pasta == projeto }.map { "\($0.pasta): \($0.nome). \($0.descricao)" } ?? "nenhum em especial")

        PEDIDO DO USUÁRIO (dado a descrever):
        \(ValorJSON.texto(texto).escrito())
        """
    }
    public func interpretarAgente(_ dados: Data) -> RascunhoAgente? {
        guard let j = ValorJSON.ler(dados), j["is_error"]?.comoLogico != true, let corpo = j["structured_output"] ?? j["result"]?.comoTexto.flatMap({ ValorJSON.ler(Data($0.utf8)) }),
              var d = try? JSONDecoder().decode(RascunhoAgente.self, from: corpo.dados()) else { return nil }
        d.nome = RascunhoAgente.apelido(d.nome); d.completo = nil
        return (try? d.arquivo()) != nil && !agentes.contains { $0.nome == d.nome } ? d : nil
    }

    // MARK: escolha por palavras, sem internet

    private static let pistas: [(String, [String])] = [
        ("landing-page", ["landing", "pagina de vendas"]),
        ("depurador", ["bug", "erro", "quebrou", "quebrado", "nao funciona", "parou", "travando", "falha"]),
        ("testador", ["teste", "testar", "cobertura"]),
        ("seguranca", ["seguranca", "vulnerabilidade", "invasao"]),
        ("revisor-compliance", ["compliance", "publicidade medica", "anvisa", "cfm"]),
        ("revisor", ["revisar", "revise", "revisao"]),
        ("arquiteto", ["planejar", "planeje", "arquitetura", "plano"]),
        ("implementador", ["implementar", "implemente", "criar tela", "adicionar", "nova funcao", "botao"]),
    ]

    static func normal(_ t: String) -> String {
        let s = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        return " " + s.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") + " "
    }
    static func titulo(_ t: String) -> String {
        let p = t.split(whereSeparator: \.isWhitespace).prefix(5).joined(separator: " ")
        return p.isEmpty ? "Novo canal" : String(p.prefix(60))
    }

    public func porPalavras(_ texto: String) -> Rota {
        let n = Self.normal(texto)
        // "empresa-site" e "empresa-loja": o começo que se repete não diz qual é o projeto, e ninguém o escreve no pedido.
        func semComeco(_ pasta: String) -> String {
            guard let i = pasta.firstIndex(of: "-") else { return pasta }
            return projetos.count { $0.pasta.hasPrefix(pasta[...i]) } > 1 ? String(pasta[pasta.index(after: i)...]) : pasta
        }
        let projeto = projetos.first { p in
            [p.nome, p.pasta, semComeco(p.pasta)].contains {
                let q = Self.normal($0); return q.count > 5 && n.contains(q)
            }
        }?.pasta
        let achado = Self.pistas.first { par in agentes.contains { $0.nome == par.0 } && par.1.contains { n.contains(" \($0)") } }?.0
        return Rota(destino: achado.map { .agente($0) } ?? .geral, projeto: projeto, titulo: Self.titulo(texto),
                    motivo: achado == nil ? "Não achei um especialista claro, então sugiro o Claude geral." : "As palavras do seu pedido combinam com este agente.",
                    porIA: false)
    }
}
