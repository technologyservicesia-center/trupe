import Foundation

/// Quem está conectado no Claude Code. A foto da conta não é informada por ele.
public struct ContaClaude: Equatable, Sendable {
    public let nome: String, email: String?, plano: String

    public var primeiroNome: String { nome.split(separator: " ").first.map(String.init) ?? nome }
    public init(nome: String, email: String?, plano: String) { self.nome = nome; self.email = email; self.plano = plano }

    /// `status` é a saída de `claude auth status`; `config`, o `~/.claude.json`, de onde só saem o nome e o e-mail.
    public static func ler(status: Data, config: Data?) -> (logado: Bool, conta: ContaClaude?)? {
        guard let s = ValorJSON.ler(status), let logado = s["loggedIn"]?.comoLogico else { return nil }
        guard logado else { return (false, nil) }
        let email = s["email"]?.comoTexto.flatMap(limpo)
        // O arquivo pode ser de um login anterior: o nome só vale se o e-mail for o mesmo.
        let perfil = config.flatMap { try? JSONDecoder().decode(Config.self, from: $0) }?.oauthAccount
        let mesmo = email != nil && perfil?.emailAddress?.lowercased() == email?.lowercased()
        let nome = mesmo ? perfil?.fullName.flatMap(limpo) ?? perfil?.displayName.flatMap(limpo) : nil
        let apelido = email?.split(separator: "@").first.map(String.init)
        return (true, ContaClaude(nome: nome ?? apelido ?? "Minha conta", email: email, plano: plano(s["subscriptionType"]?.comoTexto)))
    }
    private struct Config: Decodable {
        struct Perfil: Decodable { let fullName: String?, displayName: String?, emailAddress: String? }
        let oauthAccount: Perfil?
    }
    private static func limpo(_ t: String) -> String? {
        let l = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return l.isEmpty ? nil : l
    }
    private static func plano(_ t: String?) -> String {
        guard let t = t.flatMap(limpo) else { return "Claude" }
        return "Claude \(t.prefix(1).uppercased())\(t.dropFirst())"
    }
}
