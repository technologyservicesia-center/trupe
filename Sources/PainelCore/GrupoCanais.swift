/// Conversas de um mesmo agente: a mais recente à vista e as antigas atrás da setinha.
public struct GrupoCanais: Identifiable, Equatable, Sendable {
    /// Nome do agente, ou vazio para o Claude geral.
    public let id: String
    public let recente: Canal
    public let antigas: [Canal]

    /// Os grupos seguem a conversa mais recente de cada agente.
    public static func agrupar(_ canais: [Canal]) -> [GrupoCanais] {
        let ordem = canais.sorted { $0.atualizado > $1.atualizado }
        let porAgente = Dictionary(grouping: ordem) { $0.agente ?? "" }
        var vistos = Set<String>()
        return ordem.compactMap { c in
            let chave = c.agente ?? ""
            guard vistos.insert(chave).inserted else { return nil }
            return GrupoCanais(id: chave, recente: c, antigas: Array((porAgente[chave] ?? []).dropFirst()))
        }
    }
}
