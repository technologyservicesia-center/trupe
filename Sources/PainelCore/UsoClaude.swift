import Foundation

/// Quanto do plano já foi usado, como o próprio Claude Code informa. A consulta não gasta mensagem nem cria conversa.
public struct UsoClaude: Sendable, Equatable {
    public struct Janela: Sendable, Equatable {
        public let usado: Double
        public let renova: Date?
        public init(usado: Double, renova: Date?) { self.usado = usado; self.renova = renova }
        /// Porcentagem livre. Passada a hora de renovar, a janela volta cheia.
        public func resta(_ agora: Date) -> Int {
            if let renova, renova <= agora { return 100 }
            return Int((100 - min(max(usado, 0), 100)).rounded(.down))
        }
    }
    public let sessao: Janela, semana: Janela?
    public init(sessao: Janela, semana: Janela?) { self.sessao = sessao; self.semana = semana }

    public static let argumentos = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                                    "--no-session-persistence", "--safe-mode", "--tools", "", "--strict-mcp-config"]
    public static let pedido = #"{"type":"control_request","request_id":"uso","request":{"subtype":"get_usage","skip_behaviors":true}}"# + "\n"

    private struct Linha: Decodable {
        struct Fora: Decodable { let response: Dentro? }
        struct Dentro: Decodable { let rate_limits: Limites? }
        struct Limites: Decodable { let five_hour: Valor?, seven_day: Valor? }
        struct Valor: Decodable { let utilization: Double?, resets_at: String? }
        let response: Fora?
    }
    /// `nil` quando a conta não tem esse limite, como nas pagas por uso.
    public static func ler(_ saida: Data) -> UsoClaude? {
        func janela(_ v: Linha.Valor?) -> Janela? {
            guard let u = v?.utilization else { return nil }
            // O horário pode vir com ou sem frações de segundo.
            let hora = v?.resets_at.flatMap { t in (try? Date(t, strategy: .iso8601)) ?? (try? Date(t, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) }
            return Janela(usado: u, renova: hora)
        }
        for l in saida.split(separator: 0x0A) {
            if let r = (try? JSONDecoder().decode(Linha.self, from: Data(l)))?.response?.response?.rate_limits, let s = janela(r.five_hour) {
                return UsoClaude(sessao: s, semana: janela(r.seven_day))
            }
        }
        return nil
    }
}
