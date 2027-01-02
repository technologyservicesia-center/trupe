import Foundation

/// O caminho de uma rota separado no que é fixo e no que a pessoa preenche. Vem do código do projeto: aqui ele nunca escolhe o servidor.
public struct CaminhoRota: Sendable, Equatable {
    public enum Parte: Sendable, Equatable {
        case fixa(String)
        /// `resto`: aceita barras, como em "/arquivos/*".
        case variavel(String, resto: Bool, opcional: Bool)
        /// "…/": o começo, que não está escrito perto da rota.
        case comeco
    }
    public let partes: [Parte]

    /// Entende `*`, `:id`, `:id?`, `:nome*`, `{id}`, `{id:int}`, `{*resto}`, `[id]`, `[...resto]` e `[[...resto]]`.
    public static func ler(_ t: String) -> CaminhoRota {
        var r: [Parte] = [], fixo = "", s = Substring(t.prefix(1000))
        func fechar() { if !fixo.isEmpty { r.append(.fixa(fixo)); fixo = "" } }
        func por(_ nome: Substring, resto: Bool = false, opcional: Bool = false) { fechar(); r.append(.variavel(String(nome), resto: resto, opcional: opcional)) }
        if s.hasPrefix("…") { r.append(.comeco); s.removeFirst(); if !s.hasPrefix("/") { fixo = "/" } }
        while let c = s.first {
            if c == ":", let x = s.prefixMatch(of: /:([A-Za-z_]\w*)/) {
                s = Self.semParenteses(s[x.range.upperBound...])
                let sinal = s.first.flatMap { "?*+".contains($0) ? $0 : nil }; if sinal != nil { s.removeFirst() }
                por(x.1, resto: sinal == "*" || sinal == "+", opcional: sinal == "?" || sinal == "*")
            } else if c == "{", let x = s.prefixMatch(of: /\{(\*{0,2})(\w+)(?::[^{}\/]*?)?(\??)\}/) {
                por(x.2, resto: !x.1.isEmpty || x.0.contains(":path"), opcional: !x.1.isEmpty || !x.3.isEmpty); s = s[x.range.upperBound...]
            } else if c == "[", let x = s.prefixMatch(of: /\[\[\.\.\.(\w+)\]\]/) { por(x.1, resto: true, opcional: true); s = s[x.range.upperBound...] }
            else if c == "[", let x = s.prefixMatch(of: /\[(\.\.\.)?([\w\-]+)\]/) { por(x.2, resto: x.1 != nil); s = s[x.range.upperBound...] }
            else if c == "*" {
                s = s.drop { $0 == "*" }
                // "/*resto": o asterisco também pode ter nome.
                let nome = fixo.hasSuffix("/") ? s.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") } : "", depois = s.dropFirst(nome.count)
                let vale = !nome.isEmpty && (depois.isEmpty || depois.hasPrefix("/")); if vale { s = depois }
                por(vale ? nome : "*", resto: s.isEmpty, opcional: s.isEmpty)
            } else { fixo.append(c); s.removeFirst() }
        }
        fechar(); return CaminhoRota(partes: r)
    }

    /// ":id(\\d+)" é só ":id": a regra entre parênteses é do servidor.
    private static func semParenteses(_ s: Substring) -> Substring {
        guard s.first == "(" else { return s }
        var fundo = 0
        for i in s.indices { if s[i] == "(" { fundo += 1 } else if s[i] == ")" { fundo -= 1; if fundo == 0 { return s[s.index(after: i)...] } } }
        return s
    }

    /// O caminho pronto para o endereço. `valores`: pelo lugar de cada parte em `partes`.
    public func montar(_ valores: [Int: String]) throws -> String {
        var r = ""
        for (i, p) in partes.enumerated() {
            let v = valores[i] ?? ""
            switch p {
            case .fixa(let t):
                // A barra antes de uma parte que ficou vazia já saiu com ela.
                r += Self.arrumar(r.hasSuffix("/") && t.hasPrefix("/") ? String(t.dropFirst()) : t)
            case .comeco:
                try Self.conferir(v, "no começo do endereço")
                r += v.split(separator: "/").map { "/" + Self.proteger(String($0)) }.joined()
            case .variavel(let nome, let resto, let opcional):
                try Self.conferir(v, "em “\(nome)”")
                let limpo = resto ? v.split(separator: "/", omittingEmptySubsequences: false).drop { $0.isEmpty }.joined(separator: "/") : v
                if limpo.isEmpty {
                    guard opcional else { throw ErroPedido.falta(nome) }
                    // "/clientes/:id?" sem o número é "/clientes".
                    if nome != "*", r.hasSuffix("/"), r.count > 1 { r.removeLast() }
                } else { r += resto ? limpo.split(separator: "/", omittingEmptySubsequences: false).map { Self.proteger(String($0)) }.joined(separator: "/") : Self.proteger(limpo) }
            }
        }
        if !r.hasPrefix("/") { r = "/" + r }
        r = Self.umaBarra(r)
        try Self.semSubir(r); return r
    }

    // MARK: letras

    /// Tudo o que não é letra sem acento, número, "-", ".", "_" ou "~" vai codificado, inclusive "/", "?" e "%".
    static func proteger(_ t: String) -> String {
        t.utf8.map { Self.livres.contains($0) ? String(UnicodeScalar($0)) : Self.codigo($0) }.joined()
    }
    /// O que já veio como endereço: fica como está o que cabe num caminho.
    private static func arrumar(_ t: String) -> String {
        let b = Array(t.utf8)
        return b.indices.map { i in
            let pronto = b[i] == 0x25 && i + 2 < b.count && Self.hexa(b[i + 1]) && Self.hexa(b[i + 2])
            return pronto || Self.doCaminho.contains(b[i]) ? String(UnicodeScalar(b[i])) : Self.codigo(b[i])
        }.joined()
    }
    /// A base que a pessoa escreveu: "/api/" vira "/api".
    static func limpar(_ t: String) throws -> String {
        var r = umaBarra(arrumar(t)); while r.hasSuffix("/") { r.removeLast() }
        try semSubir(r); return r
    }
    private static let livres = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8), doCaminho = livres.union("/!$&'()*+,;=:@".utf8)
    private static func hexa(_ b: UInt8) -> Bool { UnicodeScalar(b).properties.isASCIIHexDigit }
    private static func codigo(_ b: UInt8) -> String { (b < 16 ? "%0" : "%") + String(b, radix: 16, uppercase: true) }
    private static func umaBarra(_ t: String) -> String { t.replacing(/\/{2,}/, with: "/") }
    /// "..", mesmo codificado, faria o servidor atender outro caminho.
    private static func semSubir(_ t: String) throws {
        guard !t.split(separator: "/").contains(where: { [".", ".."].contains($0.replacing("%2E", with: ".").replacing("%2e", with: ".")) }) else { throw ErroPedido.sobe }
    }
    private static func conferir(_ v: String, _ onde: String) throws { guard !v.unicodeScalars.contains(where: EnderecoSistema.controle) else { throw ErroPedido.invisivel(onde) } }
}
