import Foundation

/// Uma chave encontrada num projeto: o nome e o lugar, nunca o valor.
public struct ChaveAchada: Sendable, Identifiable, Equatable {
    /// Nome com que entra no cofre.
    public let nome: String
    /// Nome no arquivo do projeto.
    public let variavel: String
    public let projeto: String
    /// Caminho dentro do projeto, para a pessoa reconhecer.
    public let lugar: String
    public let arquivo: URL
    public let origem: String
    /// Valor curto ou de dicionário, como "postgres": escondê-lo atrapalharia a leitura das conversas.
    public let comum: Bool
    /// O nome pode passar para outra chave numa busca nova; a origem, não.
    public var id: String { origem }
    /// A pasta de verdade: duas podem ficar com o mesmo nome na tela.
    public var pasta: String { Acesso.pasta(origem) }
    public var descricao: String { "\(variavel) do projeto \(projeto) (\(lugar))" }
}

/// Procura chaves nos arquivos `.env` dos projetos. Só lê, e só quando a pessoa pede pela tela.
public struct ChavesProjetos: Sendable {
    public let pasta: URL
    public init(pasta: URL) { self.pasta = pasta }

    private static let niveis = 4, tamanhoMaximo = 256 * 1024
    /// Nenhum projeto de verdade chega perto; um arquivo feito para travar o app, sim.
    private static let chavesPorArquivo = 200, valorMaximo = 16 * 1024
    static let puladas: Set<String> = ["node_modules", "vendor", "venv", "env", "pods", "build", "dist", "bin", "obj", "target", "deriveddata", "__pycache__"]
    /// Modelos e cópias velhas: não têm a chave em uso.
    private static let modelos: Set<String> = ["example", "exemplo", "sample", "template", "modelo", "dist", "defaults", "vault", "bak", "backup", "old", "copy", "copia", "save", "orig", "antigo", "antiga"]

    private static func pedacos(_ t: String) -> [String] {
        t.lowercased().split { !$0.isLetter && !$0.isNumber }.map { p in
            let semNumero = p.reversed().drop { $0.isNumber }.reversed()
            return semNumero.isEmpty ? String(p) : String(semNumero)
        }
    }
    static func serve(_ arquivo: String) -> Bool {
        let n = arquivo.lowercased()
        return (n == ".envrc" || n.hasSuffix(".env") || [".env.", ".env-", ".env_"].contains { n.hasPrefix($0) }) && modelos.isDisjoint(with: pedacos(n))
    }

    /// As chaves que ainda não vieram, e quantas já estão na lista.
    public func procurar(_ lista: [Acesso] = []) -> (novas: [ChaveAchada], guardadas: Int) {
        let vieram = Set(lista.compactMap(\.origem))
        // Um nome já ocupado nunca é dado a outra chave: ela seria tomada por guardada.
        var novas: [ChaveAchada] = [], guardadas = 0, usados = Set(lista.map(\.nome))
        for (projeto, raiz) in projetos() {
            var vistas = Set<[String]>()
            // Do mais simples para o mais fundo: com o mesmo valor em dois lugares, fica o primeiro.
            let arquivos = Self.arquivos(raiz, projeto == nil ? 0 : Self.niveis).sorted { ($0.partes.count, $0.url.path) < ($1.partes.count, $1.url.path) }
            for a in arquivos where !Task.isCancelled {
                let p = projeto ?? pasta.lastPathComponent
                for (variavel, valor) in Self.chaves(a.url) where vistas.insert([variavel, valor]).inserted {
                    let origem = "\(projeto ?? "")/\(a.lugar)#\(variavel)"
                    if vieram.contains(origem) { guardadas += 1; continue }
                    let nome = Self.nomear([p] + a.partes, variavel, usados); usados.insert(nome)
                    novas.append(ChaveAchada(nome: nome, variavel: variavel, projeto: projeto == nil ? "Soltas em \(p)" : Self.limpo(p), lugar: Self.limpo(a.lugar), arquivo: a.url, origem: origem, comum: Self.comum(valor)))
                }
            }
        }
        return (novas, guardadas)
    }
    /// Lido de novo na hora de guardar: a busca não deixa valores na memória do app.
    public func valores(_ lista: [ChaveAchada]) -> [String: String] {
        var r: [String: String] = [:]
        for (arquivo, grupo) in Dictionary(grouping: lista, by: \.arquivo) {
            let v = Dictionary(uniqueKeysWithValues: Self.chaves(arquivo))
            for c in grupo { r[c.nome] = v[c.variavel] }
        }
        return r
    }

    // MARK: pastas

    private func projetos() -> [(String?, URL)] {
        let nomes = (try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []
        return [(nil, pasta)] + nomes.sorted().filter { !$0.hasPrefix(".") }.map { ($0, pasta.appending(path: $0)) }.filter { Self.pastaDeVerdade($0.1) }
    }
    private static func pastaDeVerdade(_ u: URL) -> Bool {
        let v = try? u.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        return v?.isSymbolicLink == false && v?.isDirectory == true
    }
    private static func arquivos(_ pasta: URL, _ niveis: Int, _ dentro: [String] = []) -> [(url: URL, partes: [String], lugar: String)] {
        guard !Task.isCancelled, let nomes = try? FileManager.default.contentsOfDirectory(atPath: pasta.path) else { return [] }
        var r: [(url: URL, partes: [String], lugar: String)] = []
        for n in nomes.sorted() {
            let u = pasta.appending(path: n)
            if serve(n), abrir(u) != nil {
                // ".env.production" em "api" vira API_PRODUCTION; ".env" na raiz não precisa de complemento.
                r.append((u, dentro + n.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["env", "envrc"].contains($0.lowercased()) }, (dentro + [n]).joined(separator: "/")))
            } else if niveis > 0, !n.hasPrefix("."), !puladas.contains(n.lowercased()), pastaDeVerdade(u) {
                r += arquivos(u, niveis - 1, dentro + [n])
            }
        }
        return r
    }
    /// Um atalho poderia levar a um arquivo de fora do projeto. Pergunta direto ao disco: `URL` guarda respostas antigas.
    private static func abrir(_ u: URL) -> FileHandle? {
        let d = open(u.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard d >= 0 else { return nil }
        let f = FileHandle(fileDescriptor: d, closeOnDealloc: true)
        var s = stat()
        return fstat(d, &s) == 0 && s.st_mode & S_IFMT == S_IFREG && s.st_size <= tamanhoMaximo ? f : nil
    }

    // MARK: nomes

    /// O nome da pasta aparece na tela e na nota do Obsidian: só letras, números e pontuação de caminho.
    private static func limpo(_ t: String) -> String {
        String(String.UnicodeScalarView(t.precomposedStringWithCanonicalMapping.unicodeScalars.map { s in
            s.value < 0x250 && s.properties.isAlphabetic || ("0"..."9").contains(s) || " ._-/".unicodeScalars.contains(s) ? s : "_"
        }).prefix(80))
    }
    /// Corta o nome do projeto antes do nome da chave, que é o que mais ajuda a reconhecer.
    static func nomear(_ lugar: [String], _ variavel: String, _ usados: Set<String>) -> String {
        func codigo(_ t: String) -> String { String(NomeAcesso.sugerir(t).dropFirst(NomeAcesso.prefixo.count)) }
        let v = codigo(variavel).isEmpty ? "CHAVE" : codigo(variavel), l = codigo(lugar.joined(separator: "_"))
        var n = 1
        while true {
            let fim = n == 1 ? "" : "_\(n)", cabe = 50 - fim.count, sobra = cabe - v.count - 1
            let nome = NomeAcesso.sugerir((sobra >= 3 ? "\(l.prefix(sobra))_\(v)" : String(v.prefix(cabe))) + fim)
            if NomeAcesso.valido(nome), !usados.contains(nome) { return nome }
            n += 1
        }
    }

    // MARK: o que é chave

    private static let palavras: Set<String> = ["key", "keys", "token", "tokens", "secret", "secrets", "senha", "senhas", "pass", "password", "passwords", "passwd", "pwd", "passphrase",
                                                "credential", "credentials", "credencial", "credenciais", "chave", "chaves", "webhook", "dsn", "pat"]
    /// "TOKEN_EXPIRES_IN" fala de uma chave, mas não é uma.
    private static let ajustes: Set<String> = ["expires", "expiration", "expiry", "in", "ttl", "timeout", "minutes", "hours", "days", "seconds", "length", "size", "limit", "count", "algorithm", "name", "type",
                                               "enabled", "header", "prefix", "rounds", "path", "file", "url", "uri", "host", "port", "issuer", "region", "version", "provider"]
    static func pareceChave(_ variavel: String, _ valor: String) -> Bool {
        guard valor.utf8.count <= valorMaximo, valor.count >= 4, !deMentira(valor) else { return false }
        if Segredos.esconder(valor) != valor { return true }
        // "senhaBanco" e "SENHA_BANCO" são o mesmo nome.
        let partes = pedacos(variavel.replacing(/([a-z0-9])([A-Z])/) { "\($0.1)_\($0.2)" })
        guard let fim = partes.last, !partes.contains("max"), !partes.contains("min") else { return false }
        if fim == "auth" || partes.contains("webhook") && fim == "url" { return true }
        return !ajustes.contains(fim) && partes.contains { p in
            palavras.contains(p) || !["monkey", "bypass", "compass"].contains(p) && ["key", "token", "secret", "password", "senha", "pass", "pwd"].contains { p.hasSuffix($0) }
        }
    }
    /// Texto de modelo ou referência a outra variável: guardado, não serviria para nada.
    private static func deMentira(_ valor: String) -> Bool {
        let v = valor.lowercased().replacing(/[_\-\s]+/, with: " ")
        return ["true", "false", "null", "none", "undefined"].contains(v) || Set(v).count == 1
            || v.hasPrefix("<") && v.hasSuffix(">") || v.hasPrefix("{{") || v.hasPrefix("$(") || valor.contains(/\$\{[A-Za-z_][^}]{0,99}\}/) || valor.wholeMatch(of: /\$[A-Z_][A-Z0-9_]*/) != nil
            || ["your ", "seu ", "sua ", "insira", "insert ", "coloque", "digite", "replace", "troque", "changeme", "change me", "xxx", "placeholder", "example", "exemplo"].contains { v.hasPrefix($0) }
            // Metade de uma chave não abre nada.
            || valor.contains("-----BEGIN") && !valor.contains("-----END")
            || v.hasSuffix(" aqui") || v.hasSuffix(" here")
    }
    public static func comum(_ v: String) -> Bool { v.count < 8 || v.count < 14 && v.allSatisfy(\.isLowercase) }

    // MARK: leitura

    private static func chaves(_ u: URL) -> [(String, String)] {
        guard let d = try? abrir(u)?.readToEnd(), let t = texto(d) else { return [] }
        var ordem: [String] = [], valores: [String: String] = [:]
        // Repetida no mesmo arquivo, vale a última, como nos programas que leem o `.env`.
        for (n, v) in separar(t) { if valores.updateValue(v, forKey: n) == nil { ordem.append(n) } }
        return Array(ordem.lazy.map { ($0, valores[$0]!) }.filter { pareceChave($0.0, $0.1) }.prefix(chavesPorArquivo))
    }
    /// Projetos vindos do Windows podem não estar em UTF-8.
    static func texto(_ d: Data) -> String? {
        if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]) { return String(data: d, encoding: .utf16) }
        return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) ?? String(data: d, encoding: .isoLatin1)
    }
    private static func atribuicao(_ linha: String) -> (nome: String, resto: String)? {
        linha.wholeMatch(of: /\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_.\-]{0,99})\s*=\s*(.*)/).map { (String($0.1), String($0.2)) }
    }
    /// Linha de base64 também pode terminar em "=", "==" ou na aspa que fecha o texto: não é outra variável.
    private static func outraVariavel(_ linha: String, _ aspa: Character = "\"") -> Bool {
        guard let a = atribuicao(linha) else { return false }
        return !a.resto.isEmpty && !a.resto.hasPrefix("=") && a.resto != String(aspa)
    }
    /// Formato dos arquivos `.env`: `NOME=valor`, com ou sem `export`, aspas (que podem ocupar várias linhas) e comentários.
    static func separar(_ texto: String) -> [(String, String)] {
        let linhas = texto.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: "\n")
        var r: [(String, String)] = [], i = 0
        while i < linhas.count {
            defer { i += 1 }
            guard let (nome, resto) = atribuicao(linhas[i]) else { continue }
            if let aspa = resto.first, "\"'`".contains(aspa) {
                var corpo = String(resto.dropFirst()), j = i, dentro = fechado(corpo, aspa)
                while dentro == nil, j + 1 < linhas.count, j - i < 200 {
                    // Outra variável antes de a aspa fechar: faltou a aspa, e juntar tudo daria uma chave errada.
                    if outraVariavel(linhas[j + 1], aspa) { break }
                    j += 1; corpo += "\n" + linhas[j]; dentro = fechado(corpo, aspa)
                }
                if let dentro { r.append((nome, dentro)); i = j }
                continue
            }
            if resto.hasPrefix("-----BEGIN"), !resto.contains("-----END"), let f = linhas[(i + 1)...].prefix(200).prefix(while: { !outraVariavel($0) }).firstIndex(where: { $0.contains("-----END") }) {
                r.append((nome, ([resto] + linhas[(i + 1)...f]).joined(separator: "\n"))); i = f; continue
            }
            let semComentario = resto.firstRange(of: /\s#/).map { String(resto[..<$0.lowerBound]) } ?? (resto.hasPrefix("#") ? "" : resto)
            r.append((nome, semComentario.trimmingCharacters(in: .whitespaces)))
        }
        return r
    }
    /// O texto até a aspa que fecha, ou nil se ela ainda não apareceu.
    private static func fechado(_ t: String, _ aspa: Character) -> String? {
        var r = "", escapado = false
        for c in t {
            if escapado {
                r += c == "n" ? "\n" : c == "r" ? "\r" : c == "t" ? "\t" : c == aspa || c == "\\" ? String(c) : "\\" + String(c)
                escapado = false
            } else if c == "\\", aspa == "\"" { escapado = true }
            else if c == aspa { return r }
            else { r.append(c) }
        }
        return nil
    }
}
