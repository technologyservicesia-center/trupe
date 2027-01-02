import Foundation
import Security

public protocol Cofre: Sendable {
    func guardar(_ valor: String, nome: String) throws
    /// Só cria: se já houver um item com esse nome, devolve falso e não mexe nele.
    func adicionar(_ valor: String, nome: String) throws -> Bool
    func ler(_ nome: String) throws -> String?
    func apagar(_ nome: String) throws
}

public struct ErroCofre: Error, LocalizedError {
    public let codigo: OSStatus
    public var errorDescription: String? {
        "O cofre do macOS recusou a operação: \(SecCopyErrorMessageString(codigo, nil) as String? ?? "código \(codigo)")"
    }
}

/// Senhas no Keychain de login do macOS. O valor nunca vai para arquivo, argumento ou log.
public struct CofreMac: Cofre {
    let servico: String
    public init(servico: String = "Painel Claude") { self.servico = servico }
    private func base(_ nome: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: servico, kSecAttrAccount: nome]
    }
    public func guardar(_ valor: String, nome: String) throws {
        let novo = [kSecValueData: Data(valor.utf8)] as CFDictionary
        var s = SecItemUpdate(base(nome) as CFDictionary, novo)
        if s == errSecItemNotFound { s = criar(valor, nome) }
        guard s == errSecSuccess else { throw ErroCofre(codigo: s) }
    }
    public func adicionar(_ valor: String, nome: String) throws -> Bool {
        let s = criar(valor, nome)
        if s == errSecDuplicateItem { return false }
        guard s == errSecSuccess else { throw ErroCofre(codigo: s) }
        return true
    }
    private func criar(_ valor: String, _ nome: String) -> OSStatus {
        var q = base(nome); q[kSecValueData] = Data(valor.utf8); q[kSecAttrLabel] = "Painel Claude: \(nome)"
        return SecItemAdd(q as CFDictionary, nil)
    }
    public func ler(_ nome: String) throws -> String? {
        var q = base(nome); q[kSecReturnData] = true
        var r: CFTypeRef?
        let s = SecItemCopyMatching(q as CFDictionary, &r)
        if s == errSecItemNotFound { return nil }
        guard s == errSecSuccess, let d = r as? Data else { throw ErroCofre(codigo: s) }
        return String(decoding: d, as: UTF8.self)
    }
    public func apagar(_ nome: String) throws {
        let s = SecItemDelete(base(nome) as CFDictionary)
        guard s == errSecSuccess || s == errSecItemNotFound else { throw ErroCofre(codigo: s) }
    }
}

/// Troca valores secretos por ••• na tela e no histórico do app.
public struct Redator: Sendable {
    private let segredos: [String]
    public init(_ s: some Sequence<String>) {
        var todos = Set<String>()
        for v in s where v.count >= 4 {
            todos.insert(v)
            for l in v.split(whereSeparator: \.isNewline) where l.count >= 8 { todos.insert(String(l)) }
            let j = ValorJSON.texto(v).escrito().dropFirst().dropLast()
            todos.insert(String(j)); todos.insert(Data(v.utf8).base64EncodedString())
        }
        segredos = todos.sorted { $0.count > $1.count }
    }
    public func limpar(_ t: String) -> String { segredos.reduce(t) { $0.replacingOccurrences(of: $1, with: "•••") } }
    /// Para texto ainda chegando: também esconde o começo de um segredo que ficou na ponta.
    public func limparParcial(_ t: String) -> String {
        let r = limpar(t)
        var corte = 0
        for s in segredos {
            var n = min(s.count - 1, r.count)
            while n > max(corte, 2) { if r.hasSuffix(s.prefix(n)) { corte = n; break }; n -= 1 }
        }
        return corte > 0 ? String(r.dropLast(corte)) : r
    }
}
