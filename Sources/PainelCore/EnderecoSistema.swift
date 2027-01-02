import Foundation

/// O que há de errado no que a pessoa escreveu para rodar uma rota, em palavras simples.
public enum ErroPedido: Error, LocalizedError, Equatable {
    case semEndereco, enderecoTorto, enderecoComSenha, enderecoComSobra, invisivel(String), textoAberto, saiu
    case falta(String), sobe, metodo, nomeDoCabecalho(String), cabecalhoReservado(String), valorDoCabecalho(String), cabecalhoRepetido(String)
    case senhaDeOutroLugar, semSenha, senhaNaoCabe, corpoGrande
    public var errorDescription: String? {
        switch self {
        case .semEndereco: "Escreva o endereço do sistema, como localhost:3000."
        case .enderecoTorto: "Este endereço não parece certo. Escreva como localhost:3000 ou https://site.com.br."
        case .enderecoComSenha: "O endereço não pode ter usuário nem senha dentro. Use a senha do cofre, mais abaixo."
        case .enderecoComSobra: "Escreva só o começo do endereço, sem “?” nem “#”. O resto vai nos parâmetros."
        case .invisivel(let onde): "Há uma quebra de linha ou uma letra invisível \(onde). Apague e escreva de novo."
        case .textoAberto: "Fora deste Mac, só endereços que começam por https://. No http://, qualquer um no caminho leria o que você envia."
        case .saiu: "O endereço montado sairia do sistema que você escreveu. Nada foi enviado."
        case .falta(let n): "Preencha “\(n)”, que faz parte do endereço."
        case .sobe: "Uma parte do endereço não pode ser “.” nem “..”."
        case .metodo: "Este método não roda por aqui."
        case .nomeDoCabecalho(let n): "O nome do cabeçalho “\(n)” só pode ter letras sem acento, números, “-” e “_”."
        case .cabecalhoReservado(let n): "O cabeçalho “\(n)” é preenchido sozinho. Tire essa linha."
        case .valorDoCabecalho(let n): "O valor do cabeçalho “\(n)” tem quebra de linha ou letra invisível."
        case .cabecalhoRepetido(let n): "O cabeçalho “\(n)” aparece duas vezes. Deixe um só."
        case .senhaDeOutroLugar: "Esta senha foi escolhida para outro endereço. Escolha de novo."
        case .semSenha: "Esta senha não está mais no cofre. Escolha outra."
        case .corpoGrande: "O corpo passa de 100 KB, o limite para dar para conferir antes de enviar."
        case .senhaNaoCabe: "Esta senha está vazia, tem mais de uma linha ou tem letras que não cabem num cabeçalho."
        }
    }
}

/// Onde o sistema da pessoa atende: "http://localhost:3000" ou "https://site.com.br/api". Só vem do que ela escreve, nunca do projeto.
public struct EnderecoSistema: Codable, Sendable, Equatable {
    public let esquema: String
    /// Como o macOS vai procurar: um nome com letras de outro alfabeto aparece por extenso ("xn--…"), e não parecido com outro.
    public let servidor: String
    /// Nula quando é a de sempre.
    public let porta: Int?
    /// "/api", já pronto para o endereço, ou vazio.
    public let base: String

    public init(lendo bruto: String) throws {
        let t = bruto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ErroPedido.semEndereco }
        guard !t.unicodeScalars.contains(where: Self.controle) else { throw ErroPedido.invisivel("no endereço") }
        guard !t.unicodeScalars.contains(where: { $0.properties.generalCategory == .spaceSeparator }) else { throw ErroPedido.enderecoTorto }
        let marca = t.range(of: "://"), resto = marca.map { t[$0.upperBound...] } ?? t[...]
        guard !resto.contains("\\") else { throw ErroPedido.enderecoTorto }
        guard !resto.contains("?"), !resto.contains("#") else { throw ErroPedido.enderecoComSobra }
        let fim = resto.firstIndex(of: "/") ?? resto.endIndex, lugar = resto[..<fim]
        guard !lugar.contains("@") else { throw ErroPedido.enderecoComSenha }
        let (nome, numero) = try Self.separar(lugar)
        servidor = try Self.conferir(nome)
        let aqui = Self.local(servidor)
        esquema = marca.map { t[..<$0.lowerBound].lowercased() } ?? (aqui ? "http" : "https")
        guard ["http", "https"].contains(esquema) else { throw ErroPedido.enderecoTorto }
        guard esquema == "https" || aqui else { throw ErroPedido.textoAberto }
        porta = numero == (esquema == "https" ? 443 : 80) ? nil : numero
        base = try CaminhoRota.limpar(String(resto[fim...]))
    }
    /// O começo de um endereço pronto, com as mesmas regras.
    public init(de u: URL) throws {
        guard let c = URLComponents(url: u, resolvingAgainstBaseURL: false), let e = c.scheme, let s = c.encodedHost, !s.isEmpty else { throw ErroPedido.enderecoTorto }
        guard c.user == nil, c.password == nil else { throw ErroPedido.enderecoComSenha }
        try self.init(lendo: "\(e)://\(s)\(c.port.map { ":\($0)" } ?? "")")
    }
    /// Gravado como texto e conferido de novo na leitura: o arquivo pode ter sido mexido.
    public init(from d: Decoder) throws { try self.init(lendo: d.singleValueContainer().decode(String.self)) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(texto) }

    public var local: Bool { Self.local(servidor) }
    /// "localhost:3000".
    public var lugar: String { servidor + (porta.map { ":\($0)" } ?? "") }
    /// Esquema, servidor e porta: é a isto que uma senha fica presa.
    public var origem: String { "\(esquema)://\(lugar)" }
    public var texto: String { origem + base }

    /// O endereço inteiro. Confere, depois de montado, que o caminho não levou para outro lugar.
    public func url(_ caminho: String, _ parametros: [(nome: String, valor: String)] = []) throws -> URL {
        guard !parametros.contains(where: { ($0.nome + $0.valor).unicodeScalars.contains(where: Self.controle) }) else { throw ErroPedido.invisivel("num parâmetro") }
        let q = parametros.map { "\(CaminhoRota.proteger($0.nome))=\(CaminhoRota.proteger($0.valor))" }.joined(separator: "&"), inteiro = base + caminho
        guard caminho.hasPrefix("/"), let u = URL(string: origem + inteiro + (q.isEmpty ? "" : "?" + q), encodingInvalidCharacters: false),
              let c = URLComponents(url: u, resolvingAgainstBaseURL: false), c.scheme == esquema, c.encodedHost == servidor, c.port == porta,
              c.user == nil, c.password == nil, c.fragment == nil, c.percentEncodedPath == inteiro else { throw ErroPedido.saiu }
        return u
    }

    // MARK: conferir

    static func controle(_ s: Unicode.Scalar) -> Bool { [.control, .format, .lineSeparator, .paragraphSeparator].contains(s.properties.generalCategory) }

    private static func separar(_ lugar: Substring) throws -> (String, Int?) {
        var nome = lugar, porta: Substring?
        if lugar.hasPrefix("[") {
            guard let f = lugar.firstIndex(of: "]") else { throw ErroPedido.enderecoTorto }
            let depois = lugar[lugar.index(after: f)...]; nome = lugar[...f]
            guard depois.isEmpty || depois.hasPrefix(":") else { throw ErroPedido.enderecoTorto }
            porta = depois.isEmpty ? nil : depois.dropFirst()
        } else if let d = lugar.firstIndex(of: ":") { nome = lugar[..<d]; porta = lugar[lugar.index(after: d)...] }
        guard let porta else { return (String(nome), nil) }
        guard porta.utf8.count <= 5, !porta.isEmpty, porta.utf8.allSatisfy({ (48...57).contains($0) }), let n = Int(porta), (1...65535).contains(n) else { throw ErroPedido.enderecoTorto }
        return (String(nome), n)
    }
    private static func conferir(_ nome: String) throws -> String {
        if nome.hasPrefix("[") {
            // O macOS aceitaria "%" aqui dentro, para escolher uma placa de rede.
            var a = in6_addr(); guard !nome.contains("%"), inet_pton(AF_INET6, String(nome.dropFirst().dropLast()), &a) == 1 else { throw ErroPedido.enderecoTorto }
            var t = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN)); inet_ntop(AF_INET6, &a, &t, socklen_t(t.count))
            return "[\(String(decoding: t.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self))]"
        }
        guard !nome.contains("%"), let s = URLComponents(string: "https://\(nome)")?.encodedHost?.lowercased(), s.utf8.count <= 253,
              s.wholeMatch(of: /[a-z0-9_](?:[a-z0-9_\-]*[a-z0-9_])?(?:\.[a-z0-9_](?:[a-z0-9_\-]*[a-z0-9_])?)*/) != nil else { throw ErroPedido.enderecoTorto }
        // "127.1" e "0x7f000001" também são números de rede: só vale a forma que se reconhece ao ler.
        if s.split(separator: ".").last?.wholeMatch(of: /[0-9]+|0x[0-9a-f]*/) != nil {
            let p = s.split(separator: ".", omittingEmptySubsequences: false)
            guard p.count == 4, p.allSatisfy({ x in Int(x).map { String($0) == x && $0 < 256 } ?? false }) else { throw ErroPedido.enderecoTorto }
        }
        return s
    }
    private static func local(_ s: String) -> Bool { s == "localhost" || s == "[::1]" || s.wholeMatch(of: /127\.\d+\.\d+\.\d+/) != nil }
}
