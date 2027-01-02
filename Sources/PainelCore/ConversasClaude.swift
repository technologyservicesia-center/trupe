import Foundation

/// Uma conversa do Claude Code feita fora da Trupe: no app do Claude, no terminal ou no VS Code.
public struct ConversaAchada: Sendable, Equatable, Identifiable {
    /// Não muda quando a conversa é retomada, ao contrário do id da sessão.
    public let id: String
    public let titulo: String
    public let pasta: String
    /// A sessão atual, de onde a memória continua.
    public let sessao: String
    /// Todas as sessões por onde a conversa passou, da mais velha à atual.
    public let versoes: [String]
    public let atualizado: Date
}

/// Só lê. Os arquivos do Claude nunca são alterados.
public struct LeitorConversas: Sendable {
    private let registros: URL, transcricoes: URL
    public init(casa: URL) {
        registros = casa.appending(path: "Library/Application Support/Claude/claude-code-sessions")
        transcricoes = casa.appending(path: ".claude/projects")
    }

    /// Do registro do app do Claude só saem estes campos; o resto pode ter dados de conexões e nem é decodificado.
    private struct Registro: Decodable {
        let sessionId: String, cliSessionId: String?, priorCliSessionIds: [String]?, cwd: String?, title: String?, lastActivityAt: Double?
    }
    private struct Linha: Decodable {
        struct Origem: Decodable { let kind: String? }
        struct Bloco: Decodable { let type: String, text: String? }
        struct Mensagem: Decodable {
            let blocos: [Bloco]
            enum Chaves: String, CodingKey { case content }
            init(from d: any Decoder) throws {
                let c = try d.container(keyedBy: Chaves.self)
                if let t = try? c.decode(String.self, forKey: .content) { blocos = [Bloco(type: "text", text: t)] }
                else { blocos = try c.decode([Bloco].self, forKey: .content) }
            }
        }
        let type: String?, uuid: String?, timestamp: String?, cwd: String?, entrypoint: String?
        let isMeta: Bool?, isSidechain: Bool?, isCompactSummary: Bool?
        let customTitle: String?, aiTitle: String?
        let origin: Origem?, message: Mensagem?
        enum Chaves: String, CodingKey { case type, uuid, timestamp, cwd, entrypoint, isMeta, isSidechain, isCompactSummary, customTitle, aiTitle, origin, message }
        /// O formato não é documentado: um campo estranho não pode derrubar a linha inteira.
        init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Chaves.self)
            func t(_ k: Chaves) -> String? { try? c.decodeIfPresent(String.self, forKey: k) }
            func b(_ k: Chaves) -> Bool? { try? c.decodeIfPresent(Bool.self, forKey: k) }
            type = t(.type); uuid = t(.uuid); timestamp = t(.timestamp); cwd = t(.cwd); entrypoint = t(.entrypoint)
            isMeta = b(.isMeta); isSidechain = b(.isSidechain); isCompactSummary = b(.isCompactSummary)
            customTitle = t(.customTitle); aiTitle = t(.aiTitle)
            origin = try? c.decodeIfPresent(Origem.self, forKey: .origin)
            message = try? c.decodeIfPresent(Mensagem.self, forKey: .message)
        }
    }

    // MARK: lista

    /// `proprias` são as sessões que já nasceram na Trupe.
    public func listar(proprias: Set<String> = []) -> [ConversaAchada] {
        let arquivos = mapa()
        var usadas = proprias, r: [ConversaAchada] = []
        for u in Self.dentro(registros).flatMap(Self.dentro).flatMap(Self.dentro) where u.lastPathComponent.hasPrefix("local_") && u.pathExtension == "json" {
            guard let d = try? Data(contentsOf: u), let j = try? JSONDecoder().decode(Registro.self, from: d) else { continue }
            var vistas = Set<String>()
            let versoes = ((j.priorCliSessionIds ?? []) + [j.cliSessionId].compactMap { $0 }).reversed().filter { arquivos[$0] != nil && vistas.insert($0).inserted }.reversed()
            usadas.formUnion(versoes)
            guard let atual = j.cliSessionId, arquivos[atual] != nil, !proprias.contains(atual) else { continue }
            r.append(ConversaAchada(id: j.sessionId, titulo: Self.titulo(j.title), pasta: j.cwd ?? "", sessao: atual, versoes: Array(versoes),
                                    atualizado: j.lastActivityAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantPast))
        }
        for (s, u) in arquivos where !usadas.contains(s) { if let c = avulsa(s, u) { r.append(c) } }
        return r.sorted { $0.atualizado > $1.atualizado }
    }

    /// Conversa sem registro no app do Claude. Só vale a que alguém abriu: programas e testes automáticos também gravam aqui.
    private func avulsa(_ sessao: String, _ u: URL) -> ConversaAchada? {
        var pasta: String?, deGente: Bool?, dado: String?, sugerido: String?
        Self.linhas(u) { l in
            if deGente == nil, l.tem("\"entrypoint\":"), let j = l.ler(Linha.self), let e = j.entrypoint {
                deGente = ["cli", "claude-vscode"].contains(e); pasta = j.cwd
            } else if l.tem("-title\""), let j = l.ler(Linha.self) { dado = j.customTitle ?? dado; sugerido = j.aiTitle ?? sugerido }
            return deGente != false
        }
        guard deGente == true, let pasta else { return nil }
        let data = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        let c = ConversaAchada(id: sessao, titulo: Self.titulo(dado ?? sugerido), pasta: pasta, sessao: sessao, versoes: [sessao], atualizado: data)
        // Aberta e fechada sem escrever nada.
        return comeco(c).isEmpty ? nil : c
    }

    private func mapa() -> [String: URL] {
        var r: [String: URL] = [:]
        for u in Self.dentro(transcricoes).flatMap(Self.dentro) where u.pathExtension == "jsonl" {
            let nome = u.deletingPathExtension().lastPathComponent
            // O nome vai para a linha de comando: começando com "-", viraria uma opção.
            if nome.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9\-]*/) != nil { r[nome] = u }
        }
        return r
    }
    private static func dentro(_ u: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }
    private static func titulo(_ t: String?) -> String {
        let l = (t ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return l.isEmpty ? "Conversa sem título" : Segredos.esconder(l)
    }

    // MARK: mensagens

    /// O que a pessoa e o Claude escreveram, na ordem. Cada retomada copia as mensagens anteriores, então as repetidas saem.
    public func itens(_ c: ConversaAchada) -> [ItemConversa] {
        let arquivos = mapa()
        var vistas = Set<String>(), r: [(hora: String, ordem: Int, item: ItemConversa)] = []
        for u in c.versoes.compactMap({ arquivos[$0] }) {
            Self.linhas(u) { l in
                if let (j, item) = Self.mensagem(l), vistas.insert(j.uuid ?? UUID().uuidString).inserted { r.append((j.timestamp ?? "", r.count, item)) }
                return true
            }
        }
        return r.sorted { ($0.hora, $0.ordem) < ($1.hora, $1.ordem) }.map(\.item)
    }
    /// A primeira coisa que a pessoa escreveu.
    public func comeco(_ c: ConversaAchada) -> String {
        let arquivos = mapa()
        for u in c.versoes.compactMap({ arquivos[$0] }) {
            var achado: String?
            Self.linhas(u) { l in
                if let (_, item) = Self.mensagem(l), item.tipo == .pessoa { achado = item.texto }
                return achado == nil
            }
            if let achado { return achado }
        }
        return ""
    }

    private static func mensagem(_ l: Trecho) -> (Linha, ItemConversa)? {
        // A maior parte do arquivo é resultado de ferramenta: descartada sem decodificar.
        guard !l.tem("\"toolUseResult\":"), l.tem("\"type\":\"user\"") || l.tem("\"type\":\"text\""), let j = l.ler(Linha.self),
              j.isMeta != true, j.isSidechain != true, j.isCompactSummary != true, let blocos = j.message?.blocos else { return nil }
        let t = blocos.compactMap { $0.type == "text" ? $0.text : nil }.joined(separator: "\n")
        switch j.type {
        case "user":
            guard j.origin?.kind ?? "human" == "human", !blocos.contains(where: { $0.type == "tool_result" }) else { return nil }
            let texto = [limpar(t), blocos.contains { $0.type == "image" } ? "(imagem)" : ""].filter { !$0.isEmpty }.joined(separator: "\n")
            return texto.isEmpty ? nil : (j, ItemConversa(.pessoa, Segredos.esconder(texto)))
        case "assistant":
            let texto = t.trimmingCharacters(in: .whitespacesAndNewlines)
            return texto.isEmpty ? nil : (j, ItemConversa(.claude, Segredos.esconder(texto)))
        default: return nil
        }
    }
    /// Tira os recados que o próprio programa coloca na mensagem da pessoa.
    static func limpar(_ t: String) -> String {
        var s = t.replacingOccurrences(of: "(?s)<system-reminder>.*?</system-reminder>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "</?pasted_content[^>]*>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        let internas = ["<task-notification", "<command-", "<local-command", "<bash-", "<system-reminder", "[Request interrupted"]
        return s == "Tool loaded." || internas.contains(where: s.hasPrefix) ? "" : s
    }

    // MARK: um passo

    /// O que o Claude fez num passo, com a resposta. Nulo quando o Claude não guarda mais aquela conversa.
    /// `id` falta nos passos antigos: esses são achados pelo nome e pela linha que ficou na conversa. `depois`: quantos iguais vêm a seguir.
    public func passo(_ sessao: String, id: String?, nome: String, linha: String, depois: Int = 0, limpar: Redator) -> PassoCodigo? {
        guard let principal = mapa()[sessao] else { return nil }
        // O que um ajudante fez fica em arquivos ao lado do da conversa.
        let ajudantes = Self.dentro(principal.deletingPathExtension().appending(path: "subagents")).filter { $0.pathExtension == "jsonl" }
        for u in [principal] + ajudantes {
            if Task.isCancelled { return nil }
            if let p = Self.passo(em: u, id: id, nome: nome, linha: linha, depois: depois, limpar: limpar) { return p }
        }
        return nil
    }
    private static func passo(em u: URL, id: String?, nome: String, linha: String, depois: Int, limpar: Redator) -> PassoCodigo? {
        var achados: [(id: String, entrada: ValorJSON)] = [], respostas: [String: ValorJSON] = [:]
        linhas(u) { l in
            if l.tem("\"type\":\"tool_use\""), id.map(l.tem) ?? l.tem(nome), let j = l.ler(ValorJSON.self) {
                for b in j["message"]?["content"]?.comoLista ?? [] where b["type"]?.comoTexto == "tool_use" && b["name"]?.comoTexto == nome {
                    guard let i = b["id"]?.comoTexto, !achados.contains(where: { $0.id == i }) else { continue }
                    let e = b["input"] ?? .nulo
                    if let id { if i == id { achados = [(i, e)] } } else if ResumoFerramenta.linha(ResumoFerramenta.curto(nome, e), limpar) == linha { achados.append((i, e)) }
                }
            } else if !achados.isEmpty, l.tem("\"tool_use_id\":"), l.tamanho < PassoCodigo.maiorLinha, let j = l.ler(ValorJSON.self) {
                for b in j["message"]?["content"]?.comoLista ?? [] { if let i = b["tool_use_id"]?.comoTexto, achados.contains(where: { $0.id == i }) { respostas[i] = .objeto(["bloco": b, "pronto": j["toolUseResult"] ?? .nulo]) } }
                return id == nil || respostas.isEmpty
            }
            return !Task.isCancelled
        }
        let n = achados.count - 1 - (id == nil ? depois : 0)
        guard achados.indices.contains(n) else { return nil }
        let r = respostas[achados[n].id]
        return PassoCodigo(nome: nome, entrada: achados[n].entrada, resposta: r?["bloco"], pronto: r?["pronto"], limpar: limpar)
    }

    /// Quantas vezes a conversa cita cada uma das pastas de `raiz`. Serve para saber de que projeto ela trata.
    public func citadas(_ sessoes: [String], em raiz: URL, nomes: [String]) -> [String: Int] {
        let arquivos = mapa(), marca = "/" + raiz.lastPathComponent + "/", conhecidos = nomes.sorted { $0.utf8.count > $1.utf8.count }.map { ($0, Array($0.utf8)) }
        var r: [String: Int] = [:]
        for u in sessoes.compactMap({ arquivos[$0] }) {
            Self.linhas(u) { l in
                l.depois(de: marca) { resto in
                    // O maior nome que cabe, e inteiro: "crm" não conta dentro de "crm-novo".
                    if let (n, _) = conhecidos.first(where: { _, b in resto.starts(with: b) && resto.dropFirst(b.count).first.map { !($0 == 45 || $0 == 46 || $0 == 95 || $0 > 127 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)) } ?? true }) { r[n, default: 0] += 1 }
                }
                return !Task.isCancelled
            }
        }
        return r
    }

    /// O mesmo, num texto já lido.
    public static func citadas(noTexto t: String, em raiz: URL, nomes: [String]) -> [String: Int] {
        var r: [String: Int] = [:]
        let conhecidos = nomes.sorted { $0.utf8.count > $1.utf8.count }
        for resto in t.components(separatedBy: raiz.lastPathComponent + "/").dropFirst() {
            if let n = conhecidos.first(where: { n in resto.hasPrefix(n) && !(resto.dropFirst(n.count).first.map { $0.isLetter || $0.isNumber || "-_.".contains($0) } ?? false) }) { r[n, default: 0] += 1 }
        }
        return r
    }

    // MARK: leitura rápida

    /// Uma linha do arquivo, sem copiar. Há arquivos de mais de 100 MB.
    private struct Trecho {
        let inicio: UnsafeRawPointer, tamanho: Int
        func tem(_ t: StaticString) -> Bool { memmem(inicio, tamanho, t.utf8Start, t.utf8CodeUnitCount) != nil }
        func tem(_ t: String) -> Bool { var t = t; return t.withUTF8 { !$0.isEmpty && memmem(inicio, tamanho, $0.baseAddress!, $0.count) != nil } }
        /// Entrega o que vem depois de cada vez que `t` aparece.
        func depois(de t: String, _ f: (UnsafeRawBufferPointer) -> Void) {
            var t = t, i = 0
            t.withUTF8 { m in
                while i < tamanho, let p = memmem(inicio + i, tamanho - i, m.baseAddress!, m.count) { i = UnsafeRawPointer(p) - inicio + m.count; f(UnsafeRawBufferPointer(start: inicio + i, count: tamanho - i)) }
            }
        }
        func ler<T: Decodable>(_ tipo: T.Type) -> T? { try? JSONDecoder().decode(tipo, from: Data(bytes: inicio, count: tamanho)) }
    }
    /// Entrega linha por linha até o fim ou até `f` devolver falso.
    private static func linhas(_ u: URL, _ f: (Trecho) -> Bool) {
        autoreleasepool {
            // Sem mapear na memória: a conversa pode estar sendo escrita agora.
            guard let d = try? Data(contentsOf: u) else { return }
            d.withUnsafeBytes { b in
                guard let base = b.baseAddress else { return }
                var i = 0
                while i < b.count {
                    let fim = memchr(base + i, 0x0A, b.count - i).map { UnsafeRawPointer($0) - base } ?? b.count
                    if fim > i, !f(Trecho(inicio: base + i, tamanho: fim - i)) { return }
                    i = fim + 1
                }
            }
        }
    }
}

/// Esconde o que tem cara de senha ou chave, para a cópia das conversas não espalhar segredos.
/// Reduz o risco, mas não garante: uma senha solta, sem nada em volta que a identifique, passa.
public enum Segredos {
    public static let marca = "[escondido]"
    // As repetições têm limite: sem ele, um texto longo e repetitivo levaria minutos.
    private static let regras: [(NSRegularExpression, String)] = [
        (#"(?s)-----BEGIN [A-Z ]{0,30}PRIVATE KEY(?: BLOCK)?-----.*?(-----END [A-Z ]{0,30}PRIVATE KEY(?: BLOCK)?-----|$)"#, marca),
        (#"\b(?:sk|pk|rk|whsec|npm|glpat|github_pat|gh[pousr]|xox[abeoprs]|hf)[-_][A-Za-z0-9_\-]{16,}"#, marca),
        (#"\b(?:GOCSPX-|ya29\.|EAA[A-Za-z0-9]|SG\.|APP_USR-|sbp_|shpat_)[A-Za-z0-9_\-.]{16,}|\$aact_[^\s"'`]{16,}|\b\d{8,10}:AA[A-Za-z0-9_\-]{30,}"#, marca),
        (#"\bAKIA[0-9A-Z]{16}\b|\bAIza[0-9A-Za-z_\-]{30,}"#, marca),
        (#"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}"#, marca),
        (#"(?i)\b(bearer\s{1,3}|authorization:\s{0,3}basic\s{1,3})[A-Za-z0-9_\-.=+/]{12,}"#, "$1" + marca),
        // Senha passada em comando.
        (#"(?i)((?:--pass(?:word)?[=\s]|\bsshpass\s{1,3}-p|\bmysql(?:dump)?\b[^\n]{0,80}?\s(?-i:-p))[=\s]{0,3}["']?)[^\s"'\-][^\s"']{3,}"#, "$1" + marca),
        (#"(\bcurl\b[^\n]{0,200}?\s(?:-u|--user)\s{1,3}["']?[^\s:"']{1,60}:)[^\s"']+"#, "$1" + marca),
        // "a senha do servidor é Abc12345", "**Senha:** `Abc12345`", "| Senha | Abc12345 |", "DB_PASSWORD=…".
        // Exige número ou símbolo, para não apagar código como `password: string`.
        (#"(?i)((?:senha|password|passwd|pwd|\bpass\b|secret|token|api[_ \-]?key|chave|credencial)[A-Z0-9_]{0,40}[^\n:=|]{0,30}?(?:[:=|]|\s(?:é|eh|is)\b:?)[\s"'`*|]{0,10})(?=[^\s"'`|]{0,200}[\d!@#$%&])[^\s"'`|]{6,}"#, "$1" + marca),
        (#"(?i)(\b(?:senha|password)\s{1,3})(?=[^\s"'`|]{0,200}\d)(?=[^\s"'`|]{0,200}[A-Z])[^\s"'`|]{6,}"#, "$1" + marca),
        (#"(?i)(\bsenha\s{1,3})\d{4,12}\b"#, "$1" + marca),
        // usuario:senha@servidor
        (#"(\b[a-z][a-z0-9+.\-]{0,20}://[^\s:/@]{0,100}:)[^\s@/]{1,200}(?=@)"#, "$1" + marca),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    public static func esconder(_ t: String) -> String {
        regras.reduce(t) { s, r in r.0.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: r.1) }
    }
}
