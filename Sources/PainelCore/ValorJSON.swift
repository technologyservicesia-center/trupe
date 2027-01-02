import Foundation

/// JSON genérico que atravessa o app sem perder campos desconhecidos.
public enum ValorJSON: Codable, Sendable, Equatable {
    case nulo, logico(Bool), inteiro(Int64), decimal(Double), texto(String)
    case lista([ValorJSON]), objeto([String: ValorJSON])

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .nulo }
        else if let v = try? c.decode(Bool.self) { self = .logico(v) }
        else if let v = try? c.decode(Int64.self) { self = .inteiro(v) }
        else if let v = try? c.decode(Double.self) { self = .decimal(v) }
        else if let v = try? c.decode(String.self) { self = .texto(v) }
        else if let v = try? c.decode([ValorJSON].self) { self = .lista(v) }
        else { self = .objeto(try c.decode([String: ValorJSON].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .nulo: try c.encodeNil()
        case .logico(let v): try c.encode(v)
        case .inteiro(let v): try c.encode(v)
        case .decimal(let v): try c.encode(v)
        case .texto(let v): try c.encode(v)
        case .lista(let v): try c.encode(v)
        case .objeto(let v): try c.encode(v)
        }
    }

    public subscript(_ chave: String) -> ValorJSON? {
        if case .objeto(let o) = self { return o[chave] }
        return nil
    }
    public var comoTexto: String? { if case .texto(let t) = self { return t }; return nil }
    public var comoLogico: Bool? { if case .logico(let b) = self { return b }; return nil }
    public var comoLista: [ValorJSON]? { if case .lista(let l) = self { return l }; return nil }

    public static func ler(_ dados: Data) -> ValorJSON? { try? JSONDecoder().decode(ValorJSON.self, from: dados) }

    public func dados(bonito: Bool = false) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = bonito ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)) ?? Data("null".utf8)
    }
    public func escrito(bonito: Bool = false) -> String { String(decoding: dados(bonito: bonito), as: UTF8.self) }
}
