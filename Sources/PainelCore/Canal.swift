import Foundation

public struct Canal: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    public var titulo: String
    public var agente: String?
    public let pasta: String
    public var sessao: String?
    public var modo: ModoPermissao
    public var acessos: [String]
    /// Nomes das senhas que já estiveram liberadas aqui e saíram. Só os nomes: servem para esconder o valor ao mostrar um passo antigo.
    public var jaLiberados: [String]?
    public var atualizado: Date
    /// Personagem do canal; vazio em canais criados antes da Trupe.
    public var fantasia: String?
    /// Quando saiu do menu, pela faxina. Nada se perde: a conversa pode voltar.
    public var arquivado: Date?
    /// Quando a pessoa a trouxe de volta: a faxina conta os dias a partir daí.
    public var mantido: Date?
    /// De onde veio, quando a conversa começou fora da Trupe.
    public var origem: Origem?
    /// Preenchido quando a conversa é um vídeo do Marketing: ela abre na tela do vídeo e fica fora da lista de canais.
    public var video: PedidoVideo?

    public struct Origem: Codable, Sendable, Equatable, Hashable {
        public let id: String
        /// Sessão que será copiada na primeira mensagem enviada por aqui; a original continua como está.
        public var sessao: String?
        /// Até quando a conversa de fora já foi trazida.
        public var visto: Date
        public init(id: String, sessao: String?, visto: Date) { self.id = id; self.sessao = sessao; self.visto = visto }
    }

    public init(titulo: String, agente: String?, pasta: String, acessos: [String] = [], modo: ModoPermissao = .perguntar) {
        id = UUID(); self.titulo = Self.nome(titulo); self.agente = agente; self.pasta = pasta
        self.modo = modo; self.acessos = acessos; atualizado = Date()
    }
    /// Título em uma linha, sem emoji, que a letra de pixel não desenha, e sem caracteres invisíveis, que podem inverter o texto em volta.
    public static func nome(_ t: String) -> String {
        let limpo = t.filter { c in
            !c.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F || ($0.properties.isEmoji && $0.value > 0x2100) || (!c.isWhitespace && [.control, .format].contains($0.properties.generalCategory)) }
        }.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return limpo.isEmpty ? "Conversa" : limpo
    }
}

public struct ItemConversa: Codable, Sendable, Identifiable, Equatable {
    public enum Tipo: String, Codable, Sendable { case pessoa, claude, ferramenta, aviso }
    public let id: UUID
    public let tipo: Tipo
    public var texto: String
    public var detalhe: String?
    /// Arquivos que foram com a mensagem da pessoa.
    public var anexos: [Anexo]?
    /// O número do passo no arquivo do Claude, de onde sai o código quando a pessoa clica. Vazio nos passos antigos.
    public var passo: String?
    public init(_ tipo: Tipo, _ texto: String, detalhe: String? = nil, anexos: [Anexo]? = nil, passo: String? = nil) {
        id = UUID(); self.tipo = tipo; self.texto = texto; self.detalhe = detalhe; self.anexos = anexos; self.passo = passo
    }
}

public struct Acesso: Codable, Sendable, Identifiable, Equatable {
    public var id: String { nome }
    public let nome: String
    public var descricao: String
    /// De onde veio, quando foi importado de um projeto.
    public var projeto: String?
    /// Arquivo e variável exatos: dizem se uma chave do projeto já veio, mesmo que o nome aqui seja outro.
    public var origem: String?
    public var pasta: String? { origem.map(Self.pasta) }
    static func pasta(_ origem: String) -> String { String(origem.prefix { $0 != "/" }) }
    public init(nome: String, descricao: String, projeto: String? = nil, origem: String? = nil) { self.nome = nome; self.descricao = descricao; self.projeto = projeto; self.origem = origem }
}

public enum ArquivoPrivado {
    public static func pasta(_ u: URL) throws {
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    /// Grava num temporário 0600 e troca de uma vez.
    public static func gravar(_ d: Data, em u: URL) throws {
        let tmp = u.deletingLastPathComponent().appending(path: ".\(u.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: tmp.path, contents: d, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        guard rename(tmp.path, u.path) == 0 else {
            try? FileManager.default.removeItem(at: tmp)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

/// O que a sala Código lembra de uma vez para a outra. Nunca o conteúdo nem o nome de um arquivo.
public struct AjustesCodigo: Codable, Sendable, Equatable {
    /// A pasta do último projeto aberto.
    public var ultimo: String?
    public var alturaTerminal: Double
    public init(ultimo: String? = nil, alturaTerminal: Double = 240) { self.ultimo = ultimo; self.alturaTerminal = alturaTerminal }
}

/// As salas que a pessoa pode desligar nas Configurações. Uma que não está no arquivo vale como ligada.
public struct SalasLigadas: Codable, Sendable, Equatable {
    public var marketing: Bool, codigo: Bool
    public init(marketing: Bool = true, codigo: Bool = true) { self.marketing = marketing; self.codigo = codigo }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(marketing: try c.decodeIfPresent(Bool.self, forKey: .marketing) ?? true, codigo: try c.decodeIfPresent(Bool.self, forKey: .codigo) ?? true)
    }
}

/// Canais, históricos e lista de acessos (sem valores) em Application Support.
public struct Armazem: Sendable {
    public let raiz: URL
    public init(raiz: URL) throws {
        self.raiz = raiz
        for p in ["", "historico", "regras", "vazia", "anexos"] { try ArquivoPrivado.pasta(raiz.appending(path: p)) }
    }
    public func canais() -> [Canal] { ler("canais.json") ?? [] }
    public func salvar(_ c: [Canal]) throws { try gravar(c, "canais.json") }
    public func acessos() -> [Acesso] { ler("acessos.json") ?? [] }
    public func salvar(_ a: [Acesso]) throws { try gravar(a, "acessos.json") }
    /// Como as conversas novas começam. Na dúvida, perguntando.
    public func permissoes() -> ModoPermissao { ler("permissoes.json") ?? .perguntar }
    public func salvar(_ m: ModoPermissao) throws { try gravar(m, "permissoes.json") }
    public func faxina() -> AjustesFaxina { (ler("faxina.json") as AjustesFaxina?)?.atualizados() ?? AjustesFaxina() }
    public func salvar(_ a: AjustesFaxina) throws { try gravar(a, "faxina.json") }
    public func codigo() -> AjustesCodigo { ler("codigo.json") ?? AjustesCodigo() }
    public func salvar(_ a: AjustesCodigo) throws { try gravar(a, "codigo.json") }
    public func tarefas() -> [TarefaAgendada] { ler("tarefas.json") ?? [] }
    /// Havia uma lista e ela não abriu: `ler` guarda uma cópia e recomeça.
    public var temTarefas: Bool { FileManager.default.fileExists(atPath: raiz.appending(path: "tarefas.json").path) }
    public func salvar(_ t: [TarefaAgendada]) throws { try gravar(t, "tarefas.json") }
    public func salas() -> SalasLigadas { ler("salas.json") ?? SalasLigadas() }
    public func salvar(_ s: SalasLigadas) throws { try gravar(s, "salas.json") }
    /// O endereço de cada projeto, pelo caminho da pasta. De uma senha, só o nome.
    public func rotas() -> [String: AjustesRotas] { ler("rotas.json") ?? [:] }
    public func salvar(_ r: [String: AjustesRotas]) throws { try gravar(r, "rotas.json") }
    public func avisos() -> AjustesAvisos { ler("avisos.json") ?? AjustesAvisos() }
    public func salvar(_ a: AjustesAvisos) throws { try gravar(a, "avisos.json") }
    /// Conversas de fora que já vieram, inclusive as apagadas daqui depois: não voltam sozinhas.
    public func importadas() -> Set<String> { ler("importadas.json") ?? [] }
    public func salvar(importadas: Set<String>) throws { try gravar(importadas.sorted(), "importadas.json") }
    public func historico(_ id: UUID) -> [ItemConversa] { ler("historico/\(id).json") ?? [] }
    public func salvar(_ h: [ItemConversa], de id: UUID) throws { try gravar(h, "historico/\(id).json") }
    public func apagar(_ id: UUID) {
        for p in ["historico/\(id).json", "regras/\(id).md", "anexos/\(id)"] { try? FileManager.default.removeItem(at: raiz.appending(path: p)) }
    }
    /// Onde ficam os arquivos anexados a este canal.
    public func anexos(_ id: UUID) -> URL { raiz.appending(path: "anexos/\(id)") }
    public func gravarRegras(_ t: String, de id: UUID) throws -> URL {
        let u = raiz.appending(path: "regras/\(id).md")
        try ArquivoPrivado.gravar(Data(t.utf8), em: u)
        return u
    }
    private func gravar<T: Encodable>(_ v: T, _ nome: String) throws {
        try ArquivoPrivado.gravar(try JSONEncoder().encode(v), em: raiz.appending(path: nome))
    }
    private func ler<T: Decodable>(_ nome: String) -> T? {
        let u = raiz.appending(path: nome)
        guard let d = try? Data(contentsOf: u) else { return nil }
        if let v = try? JSONDecoder().decode(T.self, from: d) { return v }
        // Arquivo estragado vira cópia, para nada ser perdido em silêncio.
        try? FileManager.default.moveItem(at: u, to: u.appendingPathExtension("corrompido-\(Int(Date().timeIntervalSince1970))"))
        return nil
    }
}
