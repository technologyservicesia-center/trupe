import Foundation

public struct Agente: Sendable, Identifiable, Equatable {
    public var id: String { nome }
    public let nome: String
    public let descricao: String
    public let soLeitura: Bool
    public init(nome: String, descricao: String, soLeitura: Bool) { self.nome = nome; self.descricao = descricao; self.soLeitura = soLeitura }
}

public struct Projeto: Sendable, Identifiable, Equatable, Hashable {
    public var id: String { pasta }
    public let nome: String
    public let pasta: String
    public let descricao: String
}

public enum Catalogo {
    /// Só estas ferramentas garantem que o agente não muda nada (Bash muda).
    private static let seguras: Set<String> = ["Read", "Grep", "Glob", "WebFetch", "WebSearch"]

    static func cabecalho(_ texto: String) -> [String: String] {
        let l = texto.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard l.first?.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }
        var r: [String: String] = [:]
        for linha in l.dropFirst() {
            if linha.trimmingCharacters(in: .whitespaces) == "---" { return r }
            guard let p = linha.firstIndex(of: ":"), linha.first?.isLetter == true else { continue }
            var v = linha[linha.index(after: p)...].trimmingCharacters(in: .whitespaces)
            if v.hasPrefix("\""), let s = try? JSONDecoder().decode(String.self, from: Data(v.utf8)) { v = s }
            r[String(linha[..<p])] = v
        }
        return [:]
    }

    public static func agentes(em pasta: URL) -> [Agente] {
        arquivosMd(pasta).compactMap { u in
            guard let t = try? String(contentsOf: u, encoding: .utf8) else { return nil }
            let c = cabecalho(t)
            guard let nome = c["name"], !nome.isEmpty, !nome.hasPrefix("-") else { return nil }
            let f = c["tools"].map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
            return Agente(nome: nome, descricao: c["description"] ?? "", soLeitura: f.map { !$0.isEmpty && Set($0).isSubset(of: seguras) } ?? false)
        }.sorted { $0.nome < $1.nome }
    }

    /// Pastas reais dentro de ~/Projetos, com a descrição vinda da ficha no Obsidian.
    public static func projetos(em raiz: URL, fichas: URL) -> [Projeto] {
        var notas: [String: (String, String)] = [:]
        for u in arquivosMd(fichas) {
            guard let t = try? String(contentsOf: u, encoding: .utf8), let p = cabecalho(t)["pasta"], !p.isEmpty else { continue }
            let corpo = t.split(separator: "\n").map(String.init)
            let titulo = corpo.first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)) } ?? u.deletingPathExtension().lastPathComponent
            let i = corpo.firstIndex { $0.hasPrefix("# ") } ?? 0
            let desc = corpo.dropFirst(i + 1).first { !$0.hasPrefix("#") && !$0.hasPrefix("-") } ?? ""
            notas[URL(filePath: p).lastPathComponent] = (titulo, String(desc.prefix(200)))
        }
        let itens = (try? FileManager.default.contentsOfDirectory(at: raiz, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? []
        return itens.compactMap { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard v?.isDirectory == true, v?.isSymbolicLink != true else { return nil }
            let n = notas[u.lastPathComponent]
            return Projeto(nome: n?.0 ?? u.lastPathComponent, pasta: u.lastPathComponent, descricao: n?.1 ?? "")
        }.sorted { $0.nome.localizedCaseInsensitiveCompare($1.nome) == .orderedAscending }
    }

    private static func arquivosMd(_ p: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: p, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "md" }
    }
}

public enum ErroAgente: Error, LocalizedError, Equatable {
    case nome, vazio, existe, gravacao
    public var errorDescription: String? {
        switch self {
        case .nome: "Use só letras minúsculas sem acento, números e hífen no nome."
        case .vazio: "O agente precisa de descrição e instruções."
        case .existe: "Já existe um agente com esse nome."
        case .gravacao: "Não consegui gravar o agente."
        }
    }
}

public struct RascunhoAgente: Codable, Sendable, Equatable {
    public var nome: String, descricao: String, instrucoes: String, podeEditar: Bool
    /// Todas as ferramentas, como numa conversa comum. Quem continua conversas antigas precisa das mesmas que elas usavam.
    public var completo: Bool?
    public init(nome: String, descricao: String, instrucoes: String, podeEditar: Bool, completo: Bool? = nil) {
        self.nome = nome; self.descricao = descricao; self.instrucoes = instrucoes; self.podeEditar = podeEditar; self.completo = completo
    }

    public func arquivo() throws -> String {
        guard nome.wholeMatch(of: /[a-z][a-z0-9\-]{1,40}/) != nil else { throw ErroAgente.nome }
        // O diretor do Marketing só nasce da tela dele.
        guard nome != Videos.agente else { throw ErroAgente.existe }
        let d = descricao.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let i = instrucoes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !d.isEmpty, !i.isEmpty else { throw ErroAgente.vazio }
        // Uma string JSON é também uma string YAML válida entre aspas: nada escapa do cabeçalho.
        let ferramentas = podeEditar ? "Read, Edit, Write, Grep, Glob, Bash" : "Read, Grep, Glob, WebFetch, WebSearch"
        let linha = completo == true ? "" : "tools: \(ferramentas)\n"
        return "---\nname: \(nome)\ndescription: \(ValorJSON.texto(d).escrito())\n\(linha)model: inherit\n---\n\n\(i)\n"
    }

    /// "Sistema de Agenda" vira "sistema-de-agenda": a pessoa escreve o nome como quiser.
    public static func apelido(_ t: String) -> String {
        let s = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        let p = s.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : " " }.split(separator: " ").map { String($0) }
        var r = p.joined(separator: "-"); while let c = r.first, !c.isLetter { r.removeFirst() }
        r = String(r.prefix(40)); while r.hasSuffix("-") { r.removeLast() }
        return r
    }
    /// Um agente pronto para usar, feito só com o que a pessoa já escreveu. O Claude melhora em seguida, se puder.
    public static func inicial(pedido: String, titulo: String, projeto: String, usados: Set<String>) -> RascunhoAgente {
        let base = [apelido(projeto), apelido(titulo)].first { $0.count > 1 } ?? "agente-novo"
        var nome = base, n = 2; while usados.contains(nome) || nome == Videos.agente { nome = "\(base.prefix(37))-\(n)"; n += 1 }
        let assunto = pedido.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return RascunhoAgente(nome: nome, descricao: "Use para \(projeto.isEmpty ? titulo : "o projeto \(projeto)").", instrucoes: """
        Você cuida deste trabalho: \(assunto.count > 600 ? assunto.prefix(600) + "…" : assunto[...])

        Antes de mudar algo, veja o que já existe e siga o jeito do projeto.
        Mude só o que foi pedido.
        Explique em linguagem simples e teste antes de dizer que terminou.
        """, podeEditar: true)
    }
    /// O que vai para o arquivo: nome arrumado, sem senha no texto e com a pasta do projeto. Quem pode mexer trabalha com as mesmas ferramentas de uma conversa comum.
    public func pronto(projeto: String) -> RascunhoAgente {
        var r = self; r.nome = Self.apelido(nome); r.descricao = Segredos.esconder(descricao); r.instrucoes = Segredos.esconder(instrucoes); r.completo = podeEditar ? true : nil
        if !projeto.isEmpty, !r.instrucoes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { r.instrucoes += "\n\nA pasta do projeto é \(projeto). Se houver um CLAUDE.md nela, leia antes de começar." }
        return r
    }

    /// Nunca sobrescreve nem segue atalho: O_EXCL falha se já houver algo no caminho.
    public func salvar(em pasta: URL) throws {
        let dados = Data(try arquivo().utf8)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        if Catalogo.agentes(em: pasta).contains(where: { $0.nome == nome }) { throw ErroAgente.existe }
        let fd = open(pasta.appending(path: "\(nome).md").path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw errno == EEXIST ? ErroAgente.existe : ErroAgente.gravacao }
        do { let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true); try h.write(contentsOf: dados); try h.close() }
        catch { throw ErroAgente.gravacao }
    }
}
