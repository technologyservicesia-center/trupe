import Foundation

/// Descobre o que um projeto tem só pela pasta dele, sem abrir programa nenhum. Lê arquivos: rode fora da thread principal.
public enum DetectorProjeto {
    private static let composes = 20, bancos = 50
    private static let cabecalho = Array("SQLite format 3\0".utf8)

    public static func olhar(_ projeto: URL) -> RetratoProjeto {
        guard let a = ArquivosProjeto(projeto) else { return RetratoProjeto() }
        var r = RetratoProjeto(), tem: Set<Ferramenta> = [.codigo]
        if temGit(a.raiz) { tem.insert(.git) }

        let deCompose = a.itens.filter { eCompose($0.nome) }
        for i in deCompose.prefix(composes) {
            if ArquivoSensivel.motivo(i.nome) != nil { r.recados.append("\(i.lugar) costuma guardar senhas e não foi aberto.") }
            else if let t = a.ler(i, ate: LeitorCompose.limite) {
                let (servicos, recados) = LeitorCompose.ler(String(decoding: t, as: UTF8.self), arquivo: i.lugar)
                r.servicos += servicos; r.recados += recados
            } else { r.recados.append("Não deu para ler \(i.lugar).") }
        }
        if !deCompose.isEmpty || a.itens.contains(where: { eDockerfile($0.nome) }) { tem.insert(.containers) }

        r.arquivosBanco = Array(a.itens.lazy.filter { eBanco($0, em: a) }.prefix(bancos)).map { projeto.appending(path: $0.lugar) }
        let deps = Dependencias(a), estrutura = EstruturaBanco.ler(a)
        r.tabelas = estrutura.tabelas
        // A imagem diz também a versão; o arquivo pode ser só o banco de testes de quem desenvolve.
        r.banco = r.servicos.lazy.compactMap { $0.imagem.flatMap(bancoDaImagem) }.first ?? estrutura.tipo ?? deps.banco ?? (r.arquivosBanco.isEmpty ? nil : "SQLite")
        r.maisTabelas = estrutura.mais
        if r.banco != nil || !r.tabelas.isEmpty || !r.arquivosBanco.isEmpty { tem.insert(.banco) }
        if deps.servidor || temRotas(a) { tem.insert(.rotas) }

        r.ferramentas = Ferramenta.allCases.filter(tem.contains)
        return r
    }

    /// Numa cópia de trabalho do Git, `.git` é um arquivo. Um atalho poderia levar a um repositório de fora.
    private static func temGit(_ raiz: String) -> Bool {
        var s = stat()
        return lstat(raiz + "/.git", &s) == 0 && [S_IFDIR, S_IFREG].contains(s.st_mode & S_IFMT)
    }
    /// Sempre com o nome em minúsculas.
    static func eCompose(_ n: String) -> Bool {
        (n.hasSuffix(".yml") || n.hasSuffix(".yaml")) && (n.hasPrefix("compose.") || n.hasPrefix("docker-compose"))
    }
    private static func eDockerfile(_ n: String) -> Bool { n == "dockerfile" || n == "containerfile" || n.hasPrefix("dockerfile.") || n.hasSuffix(".dockerfile") }
    /// Só os 16 primeiros bytes: o conteúdo do banco não é lido aqui.
    private static func eBanco(_ i: ArquivosProjeto.Item, em a: ArquivosProjeto) -> Bool {
        guard ["db", "db3", "sqlite", "sqlite3", "s3db", "sl3"].contains((i.nome as NSString).pathExtension), ArquivoSensivel.motivo(i.nome) == nil else { return false }
        return comecaComoSQLite(a.raiz + "/" + i.lugar)
    }
    static func comecaComoSQLite(_ caminho: String) -> Bool {
        let d = open(caminho, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard d >= 0 else { return false }
        defer { close(d) }
        var s = stat(), b = [UInt8](repeating: 0, count: cabecalho.count)
        return fstat(d, &s) == 0 && s.st_mode & S_IFMT == S_IFREG && read(d, &b, b.count) == b.count && b == cabecalho
    }

    /// "postgres:16-alpine" vira "PostgreSQL 16".
    static func bancoDaImagem(_ imagem: String) -> String? {
        // O endereço do registro pode ter porta: a versão é o que vem depois dos dois-pontos do último pedaço.
        let caminho = imagem.lowercased().split(separator: "@").first.map(String.init) ?? "", ultimo = caminho.split(separator: "/").last.map(String.init) ?? ""
        let nome = String(ultimo.prefix { $0 != ":" }), versao = ultimo.dropFirst(nome.count + 1)
        let banco: String
        switch nome {
        case "postgres", "postgresql", "postgis", "pgvector", "timescaledb", "timescaledb-ha": banco = "PostgreSQL"
        case "mysql", "mysql-server": banco = "MySQL"
        case "mariadb": banco = "MariaDB"
        case "mongo", "mongodb", "mongodb-community-server": banco = "MongoDB"
        case "server" where caminho.contains("mssql/"), "azure-sql-edge": banco = "SQL Server"
        default: return nil
        }
        guard let n = versao.prefixMatch(of: /(?:pg)?(\d{1,4})(\.\d{1,2})?/)?.output else { return banco }
        // No PostgreSQL, o que vem depois do ponto é só correção; nos outros, muda a versão.
        return "\(banco) \(n.1)" + (banco == "PostgreSQL" ? "" : n.2 ?? "")
    }

    /// Sinal barato de que existe um servidor. Quem lista os endereços é outro leitor.
    private static func temRotas(_ a: ArquivosProjeto) -> Bool {
        let codigo: Set<String> = ["js", "mjs", "cjs", "ts", "mts", "tsx", "jsx"]
        func fim(_ i: ArquivosProjeto.Item) -> String { (i.nome as NSString).pathExtension }
        for i in a.itens where !i.deTeste {
            let l = "/" + i.lugar.lowercased()
            if i.nome == "urls.py" || l.contains("/base44/functions/") { return true }
            if codigo.contains(fim(i)), i.nome.hasPrefix("route.") && l.contains("/app/") || l.contains("/pages/api/") { return true }
        }
        // O servidor costuma ter nome de servidor: esses são abertos primeiro, e a conta para no primeiro achado.
        let provaveis = ["server", "servidor", "main", "index", "app", "api", "program", "startup", "endpoints"]
        func ordem(_ i: ArquivosProjeto.Item) -> Int { provaveis.contains { i.nome.hasPrefix($0) } ? 0 : l(i).contains("/endpoints/") || l(i).contains("/controllers/") ? 1 : l(i).contains("servidor") || l(i).contains("server") ? 2 : 3 }
        func l(_ i: ArquivosProjeto.Item) -> String { "/" + i.lugar.lowercased() }
        let js = ["createServer(", "Deno.serve(", "Bun.serve("].map { Array($0.utf8) }, pedido = ["pathname", ".url"].map { Array($0.utf8) }
        let cs = [".MapGet(", ".MapPost(", ".MapGroup(", "[HttpGet", "[HttpPost"].map { Array($0.utf8) }
        let candidatos = a.itens.filter { !$0.deTeste && (codigo.contains(fim($0)) || fim($0) == "cs") }.map { (ordem($0), $0) }.filter { $0.0 < 3 }.sorted { $0.0 < $1.0 }
        for (_, i) in candidatos.prefix(80) {
            if Task.isCancelled { return false }
            guard let b = a.ler(i, ate: 256 * 1024) else { continue }
            if fim(i) == "cs" ? cs.contains(where: { b.tem($0) }) : js.contains(where: { b.tem($0) }) && pedido.contains(where: { b.tem($0) }) { return true }
        }
        return false
    }
}

/// O que o projeto diz que usa: `package.json`, `requirements.txt`, `.csproj`…
struct Dependencias {
    private(set) var banco: String?, servidor = false
    private static let bancos: [(String, Set<String>)] = [
        ("PostgreSQL", ["pg", "postgres", "@neondatabase/serverless", "@vercel/postgres", "psycopg", "psycopg2", "psycopg2-binary", "asyncpg", "npgsql", "npgsql.entityframeworkcore.postgresql"]),
        ("MySQL", ["mysql", "mysql2", "mysqlclient", "pymysql", "mysqlconnector", "pomelo.entityframeworkcore.mysql", "mysql.entityframeworkcore"]),
        ("SQL Server", ["mssql", "pyodbc", "microsoft.data.sqlclient", "microsoft.entityframeworkcore.sqlserver"]),
        ("MongoDB", ["mongodb", "mongoose", "pymongo", "motor", "mongodb.driver"]),
        // Por último: junto com outro, costuma ser só o dos testes.
        ("SQLite", ["better-sqlite3", "sqlite3", "sqlite", "@libsql/client", "aiosqlite", "microsoft.data.sqlite", "microsoft.entityframeworkcore.sqlite"]),
    ]
    private static let servidores: Set<String> = ["express", "fastify", "hono", "koa", "@nestjs/core", "@hapi/hapi", "restify", "polka", "elysia", "fastapi", "flask", "sanic", "litestar"]

    init(_ a: ArquivosProjeto) {
        var nomes: Set<String> = []
        for i in a.itens.lazy.filter({ !$0.deTeste && Self.serve($0.nome) }).prefix(30) {
            guard let b = a.ler(i) else { continue }
            let t = String(decoding: b, as: UTF8.self)
            if i.nome == "package.json" {
                var l = LeitorYAML(b)
                guard case .mapa(let m)? = l.json() else { continue }
                for c in ["dependencies", "devDependencies"] { if case .mapa(let d)? = m.valores[c]?.no { nomes.formUnion(d.chaves.map { $0.lowercased() }) } }
            } else if i.nome.hasSuffix(".csproj") {
                for m in t.matches(of: /PackageReference\s{1,20}Include="([^"]{1,100})"/) { nomes.insert(m.1.lowercased()) }
            } else {
                // Uma dependência por linha ou entre aspas: vale o nome antes da versão. "psycopg[binary]~=3.2" é "psycopg".
                for linha in t.split(whereSeparator: \.isNewline).prefix(2000) {
                    for p in linha.prefix(500).prefix(while: { $0 != "#" }).split(whereSeparator: { "\"',".contains($0) }) {
                        nomes.insert(p.trimmingCharacters(in: .whitespaces).prefix { $0.isLetter || $0.isNumber || "-_.".contains($0) }.lowercased())
                    }
                }
            }
        }
        banco = Self.bancos.first { !$0.1.isDisjoint(with: nomes) }?.0
        servidor = !Self.servidores.isDisjoint(with: nomes)
    }
    private static func serve(_ n: String) -> Bool {
        n == "package.json" || n.hasSuffix(".csproj") || n.hasPrefix("requirements") && n.hasSuffix(".txt") || n == "pyproject.toml" || n == "pipfile"
    }
}

/// Os arquivos do projeto, dos níveis de cima para os de baixo, sem abrir nenhum. Não segue atalhos nem entra em pastas de pacotes.
/// Mais direto que `BuscaProjeto.percorrer`, que pergunta ao disco sobre cada arquivo e o confere pelo nome: aqui, isso só é feito com os que serão abertos.
struct ArquivosProjeto: Sendable {
    struct Item: Sendable {
        /// `nome` em minúsculas; `lugar` como está no disco.
        let nome: String, lugar: String
        /// Está numa pasta de testes ou de exemplos: o que ela descreve não é o projeto.
        let deTeste: Bool
    }
    private static let niveis = 6, maximo = 20_000, pastas = 4_000
    private static let testes: Set<String> = ["test", "tests", "__tests__", "teste", "testes", "spec", "specs", "e2e", "fixtures", "mocks", "__mocks__", "examples", "example", "exemplos", "exemplo"]
    /// Pastas escondidas que são do projeto. As outras são de ferramentas, e `.claude` pode ter cópias inteiras dele.
    private static let escondidas: Set<String> = [".devcontainer", ".docker"]

    let raiz: String
    private(set) var itens: [Item] = []
    /// Havia mais arquivos do que o limite.
    private(set) var mais = false

    init?(_ projeto: URL) {
        guard let r = try? ArquivoTexto.real(projeto, dentroDe: projeto) else { return nil }
        raiz = r
        var fila = [(dentro: "", nivel: 0, teste: false)], n = 0
        while n < fila.count {
            let (dentro, nivel, teste) = fila[n]; n += 1
            guard !Task.isCancelled, n <= Self.pastas, itens.count < Self.maximo else { mais = true; return }
            let (arquivos, subpastas) = Self.listar(raiz + "/" + dentro, ate: Self.maximo - itens.count)
            for a in arquivos { itens.append(Item(nome: a.lowercased(), lugar: dentro + a, deTeste: teste)) }
            guard nivel < Self.niveis else { continue }
            for p in subpastas {
                let l = p.lowercased()
                if l.hasPrefix(".") ? Self.escondidas.contains(l) : !ArvoreProjeto.pesadas.contains(l) { fila.append((dentro + p + "/", nivel + 1, teste || Self.testes.contains(l))) }
            }
        }
    }
    /// O tipo vem junto com o nome, sem perguntar ao disco por arquivo.
    private static func listar(_ caminho: String, ate maximo: Int) -> ([String], [String]) {
        let d = open(caminho, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard d >= 0 else { return ([], []) }
        guard let pasta = fdopendir(d) else { close(d); return ([], []) }
        defer { closedir(pasta) }
        var arquivos: [String] = [], pastas: [String] = []
        let lugarDoNome = MemoryLayout<dirent>.offset(of: \.d_name) ?? 21
        while arquivos.count + pastas.count < maximo, let e = readdir(pasta) {
            // O registro vai só até o fim do nome: copiá-lo inteiro leria além dele.
            let nome = String(cString: (UnsafeRawPointer(e) + lugarDoNome).assumingMemoryBound(to: CChar.self))
            var tipo = Int32(e.pointee.d_type)
            if tipo == DT_UNKNOWN {
                var s = stat()
                if fstatat(d, nome, &s, AT_SYMLINK_NOFOLLOW) == 0 { tipo = s.st_mode & S_IFMT == S_IFDIR ? DT_DIR : s.st_mode & S_IFMT == S_IFREG ? DT_REG : DT_UNKNOWN }
            }
            if tipo == DT_REG { arquivos.append(nome) } else if tipo == DT_DIR, nome != ".", nome != ".." { pastas.append(nome) }
        }
        return (arquivos.sorted(), pastas.sorted())
    }

    /// O texto em UTF-8. Nulo se é grande, não é texto ou costuma guardar senhas.
    func ler(_ i: Item, ate limite: Int = 512 * 1024) -> [UInt8]? {
        guard ArquivoSensivel.motivo(i.nome) == nil, let d = try? ArquivoTexto.ler(raiz + "/" + i.lugar, ate: limite) else { return nil }
        // Quase todo código é só ASCII, e assim dispensa o caminho mais lento.
        if d.allSatisfy({ $0 < 128 }) { return d.contains(0) ? nil : Array(d) }
        return (try? ArquivoTexto.decodificar(d)).map { Array($0.0.utf8) }
    }
}

extension [UInt8] {
    /// Onde `t` aparece a partir de `de`.
    func achar(_ t: [UInt8], de: Int = 0) -> Int? {
        guard de >= 0, de < count, !t.isEmpty else { return nil }
        return withUnsafeBytes { b in
            guard let inicio = b.baseAddress, let p = memmem(inicio + de, b.count - de, t, t.count) else { return nil }
            return inicio.distance(to: UnsafeRawPointer(p))
        }
    }
    func tem(_ t: [UInt8]) -> Bool { achar(t) != nil }
}
