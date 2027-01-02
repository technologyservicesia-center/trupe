import Foundation

/// Um banco Postgres, MySQL ou MariaDB num container que está no ar neste Mac e nasceu na pasta do projeto.
/// O programa do banco roda dentro do container, por um roteiro fixo. A consulta vai sempre pela entrada, e nunca vira parte de um comando.
/// O usuário e a senha são lidos lá dentro, das variáveis do próprio container: nunca chegam a este Mac.
/// Aqui não há cópia de antes: o que é gravado não volta atrás, e quem chama já perguntou à pessoa.
public struct BancoContainer: Sendable {
    public enum Tipo: Sendable, Equatable { case postgres, mysql }
    struct Tabela: Sendable {
        struct Detalhe: Sendable { let chave: Bool, obrigatoria: Bool, calculada: Bool, padrao: String? }
        /// `alcanca`: dá para escrever só o nome dela, sem o esquema antes. `desfaz`: uma gravação nela pode ser desfeita.
        /// `parte`: um pedaço de uma tabela dividida. Não aparece na lista, mas a consulta pode citar.
        let esquema: String, nome: String, alcanca: Bool, vista: Bool, desfaz: Bool, parte: Bool
        var colunas: [TabelaBanco.Coluna] = [], detalhes: [Detalhe] = []
        /// A vista lê uma senha de outra tabela, com o nome que ela quiser.
        var leSenha = false
        var naTela: String { alcanca ? nome : "\(esquema).\(nome)" }
        var secretas: [TabelaBanco.Coluna] { colunas.filter { ConsultaSQLite.esconde($0, entre: colunas) } }
    }
    static let maximoTabelas = 500, teto = 4 * 1024 * 1024
    let docker: DockerMac, id: String
    public let tipo: Tipo, nome: String

    /// Nulo quando o container não serve: parado, de outra pasta ou com uma imagem que não é a de um desses bancos.
    public init?(_ c: ContainerDocker, projeto: URL, docker: DockerMac) {
        guard c.estado == .rodando || c.estado == .comProblema, Self.daqui(c, projeto), let tipo = Self.tipo(c.imagem) else { return nil }
        self.docker = docker; id = c.id; nome = c.nome; self.tipo = tipo
    }
    /// O container pode ter parado ou sido trocado desde que a tela o mostrou.
    /// Vale o nome, e não o número: o mesmo banco volta com outro número quando o projeto é derrubado e sobe de novo.
    public static func achar(_ u: URL, projeto: URL, docker: DockerMac) async throws -> BancoContainer {
        guard case .ligado(let l) = await docker.olhar() else { try Task.checkCancellation(); throw ErroBanco.recusou("O Docker está desligado neste Mac.") }
        guard let b = l.first(where: { $0.projeto == u.host() && $0.nome == u.lastPathComponent }).flatMap({ BancoContainer($0, projeto: projeto, docker: docker) }) else { throw ErroBanco.recusou("O container deste banco não está mais no ar. Suba o projeto em Containers e tente de novo.") }
        return b
    }
    /// O container nasceu na pasta do projeto, pelo Compose.
    public static func daqui(_ c: ContainerDocker, _ projeto: URL) -> Bool {
        let p = projeto.standardizedFileURL.path
        return c.projeto != nil && c.pasta.map { $0 == p || $0.hasPrefix(p + "/") } ?? false
    }
    public static func tipo(_ imagem: String) -> Tipo? {
        let b = DetectorProjeto.bancoDaImagem(imagem) ?? ""
        return b.hasPrefix("PostgreSQL") ? .postgres : b.hasPrefix("MySQL") || b.hasPrefix("MariaDB") ? .mysql : nil
    }

    // MARK: dentro do container

    /// O que aponta para um arquivo (`_FILE`) é o jeito de as imagens oficiais lerem uma senha guardada à parte.
    /// O endereço que o container traga nas variáveis não vale: ele poderia levar ao banco de um servidor.
    /// A consulta termina com a marca: se a entrada chegar pela metade, nada roda. O `timeout` acaba com o programa lá dentro: o fim do `docker` daqui não acaba com ele. Com KILL, ele morreria junto e deixaria um processo zumbi no container.
    /// `head` corta a saída lá dentro, e o programa do banco para por não ter mais quem o ouça. O código dele volta numa última linha do erro.
    static func roteiro(_ tipo: Tipo, marca: String, muda: Bool, segundos: Int) -> String {
        let ler = #"ler() { if [ -z "$1" ] && [ -n "$2" ] && [ -r "$2" ]; then cat "$2"; else printf %s "$1"; fi; }"#
        let corpo = switch tipo {
        case .postgres: #"""
        unset PGHOST PGHOSTADDR PGSERVICE PGSERVICEFILE PGUSER PGDATABASE PSQLRC
        u=$(ler "${POSTGRES_USER:-${POSTGRESQL_USERNAME:-$POSTGRESQL_USER}}" "$POSTGRES_USER_FILE"); u=${u:-postgres}
        d=$(ler "${POSTGRES_DB:-$POSTGRESQL_DATABASE}" "$POSTGRES_DB_FILE"); d=${d:-$u}
        PGUSER=$u; PGDATABASE=$d
        PGPASSWORD=$(ler "${POSTGRES_PASSWORD:-$POSTGRESQL_PASSWORD}" "${POSTGRES_PASSWORD_FILE:-$POSTGRESQL_PASSWORD_FILE}")
        PGOPTIONS='-c default_transaction_read_only=\#(muda ? "off" : "on") -c statement_timeout=\#(segundos)s -c lock_timeout=5s -c standard_conforming_strings=on -c client_min_messages=notice'
        PGCLIENTENCODING=UTF8; LC_ALL=C; export PGUSER PGDATABASE PGPASSWORD PGOPTIONS PGCLIENTENCODING LC_ALL
        rodar() { $t psql -X -w -q --csv -P null=\#(marca) -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$s"; }
        """#
        case .mysql: #"""
        unset MYSQL_HOST MYSQL_TCP_PORT
        u=${MYSQL_USER:-$MARIADB_USER}; d=$(ler "${MYSQL_DATABASE:-$MARIADB_DATABASE}" "${MYSQL_DATABASE_FILE:-$MARIADB_DATABASE_FILE}")
        r=$(ler "${MYSQL_ROOT_PASSWORD:-$MARIADB_ROOT_PASSWORD}" "${MYSQL_ROOT_PASSWORD_FILE:-$MARIADB_ROOT_PASSWORD_FILE}")
        if [ -n "$u" ]; then MYSQL_PWD=$(ler "${MYSQL_PASSWORD:-$MARIADB_PASSWORD}" "${MYSQL_PASSWORD_FILE:-$MARIADB_PASSWORD_FILE}"); else u=root; MYSQL_PWD=$r; fi; export MYSQL_PWD
        p=mysql; command -v mysql >/dev/null 2>&1 || p=mariadb
        rodar() { printf '%s\n' "$s" | $t "$p" --protocol=socket --host=localhost --batch --column-names --binary-mode --skip-force --skip-reconnect --default-character-set=utf8mb4 -u "$u" ${d:+-D "$d"}; }
        """#
        }
        let entrada = #"""
        s=$(cat); f=${s%\#(marca).fim}; if [ "$f" = "$s" ]; then printf '\n\#(marca) 98\n' >&2; exit 0; fi; s=$f
        t=; if command -v timeout >/dev/null 2>&1; then t='timeout -s TERM \#(segundos + 5)'; fi
        """#
        return "\(ler)\n\(entrada)\n\(corpo)\n{ rodar 2>&3; printf '\\n\(marca) %s\\n' \"$?\" >&3; } 3>&2 | head -c \(teto)\n"
    }
    struct Resposta { let linhas: [[String?]], erro: String, cortada: Bool }
    /// `sql` já conferido por quem chama. `linha` diz em que linha da pessoa caiu um erro, pela linha do que foi enviado e pela linha dentro do comando.
    func rodar(_ sql: String, marca: String = Self.sorteio(), muda: Bool = false, segundos: Int = 20, linha: (Int, Int?) -> Int? = { _, _ in nil }) async throws -> Resposta {
        // O Linux não passa mais que isto num argumento só.
        guard tipo == .mysql || sql.utf8.count < 125_000 else { throw ErroBanco.recusou("Esta consulta é comprida demais para rodar aqui.") }
        let semResposta = muda ? Self.semNoticia : ErroBanco.recusou("O container deste banco não respondeu. Veja se ele está no ar.")
        let s: SaidaPrograma
        do { s = try await docker.executar(id, Self.roteiro(tipo, marca: marca, muda: muda, segundos: segundos), entrada: Data((sql + marca + ".fim").utf8), limite: .seconds(segundos + 12), teto: Self.teto + 1) }
        catch ErroProcesso.demorou { throw muda ? semResposta : .demorou } catch let e as CancellationError { throw e } catch let e as ErroDocker { throw e } catch { throw ErroBanco.falhou }
        let erro = String(decoding: s.erro, as: UTF8.self), partes = erro.components(separatedBy: "\n\(marca) "), cortada = s.saida.count >= Self.teto
        // Sem a última linha, o roteiro nem chegou ao fim: o container parou ou não tem o programa.
        guard partes.count == 2, let codigo = Int(partes[1].prefix { $0.isNumber }) else { throw semResposta }
        // Com a resposta cortada, o erro que veio depois dela pode ter se perdido.
        if muda, cortada { throw Self.semNoticia }
        guard codigo != 98 else { throw ErroBanco.recusou("A consulta não chegou inteira ao banco. Nada foi gravado.") }
        // Morto pelo prazo.
        if [124, 137, 143].contains(codigo) { throw muda ? Self.semNoticia : .demorou }
        if codigo != 0, !cortada {
            let r = Recusa(erro: partes[0], codigo: codigo, tipo: tipo, linha: linha)
            throw muda && r.perdeuContato ? Self.semNoticia : r
        }
        return Resposta(linhas: tipo == .postgres ? Self.csv(s.saida, vazio: marca, cortada: cortada) : Self.tabulado(s.saida, cortada: cortada), erro: partes[0], cortada: cortada)
    }
    /// Para o que a própria Trupe lê: o erro já sai em palavras simples.
    private func consultar(_ sql: String) async throws -> Resposta { do { return try await rodar(sql) } catch let e as Recusa { throw e.explicada() } }
    static let semNoticia = ErroBanco.recusou("O banco não disse se gravou, e pode ainda estar gravando. Veja nele se a mudança valeu antes de tentar de novo.")
    static func sorteio() -> String { "trupe" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

    // MARK: a saída

    /// Aspas dobradas dentro do texto, e o vazio com a marca sorteada, que nenhum valor imita. Cortada, a última linha fica de fora.
    static func csv(_ d: Data, vazio: String, cortada: Bool = false) -> [[String?]] {
        let b = [UInt8](d), nulo = Array(vazio.utf8); var linhas: [[String?]] = [], atual: [String?] = [], v: [UInt8] = [], i = 0, dentro = false, aspas = false
        func campo() { atual.append(!aspas && v == nulo ? nil : String(decoding: v, as: UTF8.self)); v = []; aspas = false }
        while i < b.count {
            let c = b[i]
            if dentro { if c == 34 { if i + 1 < b.count, b[i + 1] == 34 { v.append(34); i += 1 } else { dentro = false } } else { v.append(c) } }
            else if c == 34 { dentro = true; aspas = true } else if c == 44 { campo() } else if c == 10 { campo(); linhas.append(atual); atual = [] } else { v.append(c) }
            i += 1
        }
        if !cortada, !v.isEmpty || !atual.isEmpty || aspas { campo(); linhas.append(atual) }
        return linhas
    }
    /// O `--batch` do MySQL: tab entre os campos, e `\n`, `\t`, `\0` e `\\` escritos por extenso. Ele não separa o vazio do texto "NULL": as consultas da Trupe põem um "=" antes do valor.
    static func tabulado(_ d: Data, cortada: Bool = false) -> [[String?]] {
        var l = d.split(separator: 10, omittingEmptySubsequences: false); if l.last?.isEmpty == true || cortada { l.removeLast() }
        return l.map { $0.split(separator: 9, omittingEmptySubsequences: false).map { x in
            if x.elementsEqual("NULL".utf8) { return nil }
            var r: [UInt8] = [], barra = false
            for c in x { if barra { r.append(c == 110 ? 10 : c == 116 ? 9 : c == 48 ? 0 : c); barra = false } else if c == 92 { barra = true } else { r.append(c) } }
            return String(decoding: r, as: UTF8.self)
        } }
    }
}

extension URL {
    /// Um banco num container é dito por `container://projeto/nome`. Os outros são arquivos do projeto.
    public static func container(_ c: ContainerDocker) -> URL? {
        guard let p = c.projeto else { return nil }
        var u = URLComponents(); u.scheme = "container"; u.host = p; u.path = "/" + c.nome; return u.url
    }
    public var noContainer: Bool { scheme == "container" }
}

// MARK: ver

extension BancoContainer {
    public func tabelas() async throws -> [TabelaBanco] { try await mapa().filter { !$0.parte }.prefix(Self.maximoTabelas).map { TabelaBanco(nome: $0.naTela, colunas: $0.colunas, arquivo: nome, linha: 0) } }

    func mapa() async throws -> [Tabela] { try await mapaInteiro().tabelas }
    /// As tabelas e os campos. O que é do próprio banco fica de fora. `cortado`: há mais do que coube, e a senha de alguma delas pode não estar aqui.
    private func mapaInteiro() async throws -> (tabelas: [Tabela], cortado: Bool) {
        let s = try await consultar(tipo == .postgres ? #"""
        SELECT n.nspname, c.relname, a.attname, format_type(a.atttypid, a.atttypmod), CASE WHEN a.attnotnull THEN '1' ELSE '' END,
          CASE WHEN EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = c.oid AND i.indisprimary AND a.attnum = ANY (i.indkey)) THEN '1' ELSE '' END,
          CASE WHEN pg_table_is_visible(c.oid) THEN '1' ELSE '' END, CASE WHEN c.relkind IN ('r', 'p') THEN '' ELSE '1' END,
          CASE WHEN a.attgenerated <> '' THEN '1' ELSE '' END, CASE WHEN a.attidentity <> '' THEN 'nextval(' ELSE left(pg_get_expr(d.adbin, d.adrelid), 80) END, CASE WHEN c.relkind = 'f' THEN '1' ELSE '' END, CASE WHEN c.relispartition THEN '1' ELSE '' END
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace JOIN pg_attribute a ON a.attrelid = c.oid LEFT JOIN pg_attrdef d ON d.adrelid = c.oid AND d.adnum = a.attnum
        WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f') AND n.nspname <> 'information_schema' AND n.nspname !~ '^pg_' AND a.attnum > 0 AND NOT a.attisdropped
        ORDER BY 7 DESC, 1, 2, a.attnum LIMIT 20001
        """# : """
        SELECT t.table_schema, t.table_name, c.column_name, c.column_type, IF(c.is_nullable = 'NO', '1', ''), IF(c.column_key = 'PRI', '1', ''), '1', IF(t.table_type IN ('BASE TABLE', 'SYSTEM VERSIONED'), '', '1'),
          IF(IFNULL(c.generation_expression, '') = '', '', '1'), IF(c.extra LIKE '%auto_increment%', 'nextval(', LEFT(c.column_default, 80)),
          IF(t.table_type IN ('BASE TABLE', 'SYSTEM VERSIONED') AND IFNULL(t.engine, '') NOT IN ('InnoDB', 'ndbcluster', 'ROCKSDB'), '1', ''), ''
        FROM information_schema.tables t JOIN information_schema.columns c ON c.table_schema = t.table_schema AND c.table_name = t.table_name
        WHERE t.table_schema = DATABASE() ORDER BY t.table_name, c.ordinal_position LIMIT 20001;
        """), l = s.linhas, cortado = s.cortada || l.count > 20_001
        var r: [Tabela] = []
        for x in l.dropFirst() where x.count == 12 {
            guard let e = x[0], let n = x[1], let c = x[2], ConsultaSQLite.comum(e), ConsultaSQLite.comum(n), ConsultaSQLite.comum(c) else { continue }
            if r.last?.esquema != e || r.last?.nome != n { r.append(Tabela(esquema: e, nome: n, alcanca: x[6] == "1", vista: x[7] == "1", desfaz: x[10] != "1", parte: x[11] == "1")) }
            let i = r.count - 1, chave = x[5] == "1", obrigatoria = x[4] == "1", calculada = x[8] == "1"
            r[i].colunas.append(.init(c, String(LeitorCompose.limpar(x[3] ?? "").prefix(60)), detalhe: chave ? "chave" : obrigatoria ? "obrigatório" : nil))
            r[i].detalhes.append(.init(chave: chave, obrigatoria: obrigatoria, calculada: calculada, padrao: calculada ? nil : x[9].flatMap(Self.padrao)))
        }
        if r.isEmpty, tipo == .mysql, try await consultar("SELECT DATABASE();").linhas.last?.first == .some(nil) { throw ErroBanco.recusou("O container não diz qual é o banco do projeto (MYSQL_DATABASE).") }
        // A última pode ter vindo pela metade, e uma vista pode ler uma que não veio.
        if cortado { r.removeLast(min(1, r.count)); for i in r.indices where r[i].vista { r[i].leSenha = true } }
        return (try await comVistas(r), cortado)
    }
    /// Uma vista pode mostrar a senha com outro nome. Vale também para a vista que lê essa vista.
    private func comVistas(_ t: [Tabela]) async throws -> [Tabela] {
        guard t.contains(where: \.vista), t.contains(where: { !$0.secretas.isEmpty || $0.vista && !$0.desfaz }) else { return t }
        let l = try await consultar(tipo == .postgres ? """
        SELECT n.nspname, c.relname, CASE WHEN c.relkind <> 'f' THEN pg_get_viewdef(c.oid) END, CASE WHEN c.relkind = 'f' THEN (SELECT string_agg(o, chr(10)) FROM (SELECT substr(x, strpos(x, '=') + 1) AS o FROM pg_attribute a, unnest(a.attfdwoptions) x WHERE a.attrelid = c.oid UNION ALL SELECT x FROM pg_foreign_table t, unnest(t.ftoptions) x WHERE t.ftrelid = c.oid AND x ILIKE '%select%') y) ELSE (SELECT string_agg(DISTINCT a.attname::text, chr(10)) FROM pg_rewrite w JOIN pg_depend d ON d.classid = 'pg_rewrite'::regclass AND d.objid = w.oid AND d.refclassid = 'pg_class'::regclass AND d.refobjsubid > 0 JOIN pg_attribute a ON a.attrelid = d.refobjid AND a.attnum = d.refobjsubid WHERE w.ev_class = c.oid) END
          FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.relkind IN ('v', 'm', 'f') AND n.nspname <> 'information_schema' AND n.nspname !~ '^pg_' LIMIT 2000
        """ : "SELECT table_schema, table_name, view_definition, NULL FROM information_schema.views WHERE table_schema = DATABASE() LIMIT 2000;").linhas
        var r = t, citados: [Int: Set<String>] = [:], inteira: Set<Int> = []
        for i in r.indices where r[i].vista {
            // A tabela de outro banco é como as outras, a não ser que diga que uma coluna dela é, lá, uma senha: `column_name=senha`, ou uma consulta que lê a senha.
            if !r[i].desfaz { r[i].leSenha = l.first { $0.count == 4 && $0[0] == r[i].esquema && $0[1] == r[i].nome }.map { ($0[3] ?? "").split { !$0.isLetter && !$0.isNumber && $0 != "_" }.contains { NomeSecreto.parece(String($0)) } } ?? true; continue }
            // Sem conseguir ler o que ela faz, conta como se lesse.
            guard let x = l.first(where: { $0.count == 4 && $0[0] == r[i].esquema && $0[1] == r[i].nome }), let d = x[2], !d.isEmpty, let p = try? RoteiroSQL(d, tipo == .postgres ? .postgres : .mysql) else { r[i].leSenha = true; continue }
            // `FROM usuarios t(a, b)` troca o nome das colunas: o Postgres guarda quais são as de verdade.
            citados[i] = p.nomes.union((x[3] ?? "").split(separator: "\n").map { $0.lowercased() })
            // `u.*` leva a linha toda, com a senha, sem dizer o nome dela.
            if p.pecas.indices.dropLast().contains(where: { p.pecas[$0] == .sinal(46) && p.pecas[$0 + 1] == .sinal(42) }) { inteira.insert(i) }
        }
        var mudou = true
        while mudou {
            mudou = false
            for (i, c) in citados where !r[i].leSenha && r.contains(where: { o in c.contains(o.nome.lowercased()) && (o.leSenha || !o.secretas.isEmpty && inteira.contains(i) || o.secretas.contains { c.contains($0.nome.lowercased()) }) && !(o.nome == r[i].nome && o.esquema == r[i].esquema) }) { r[i].leSenha = true; mudou = true }
        }
        return r
    }
    /// O que o banco põe sozinho, do jeito que o formulário conta.
    static func padrao(_ t: String) -> String? {
        let p = LeitorCompose.limpar(t).replacing(/::[a-z "]+(\(\d+\))?(\[\])?$/, with: ""), b = p.lowercased()
        if b.isEmpty || b == "null" { return nil }
        if b.hasPrefix("nextval(") { return "um número na sequência" }
        if b.contains("uuid") { return "um código único" }
        if ["now()", "current_timestamp", "localtimestamp"].contains(where: b.hasPrefix) { return "CURRENT_TIMESTAMP" }
        return b.hasPrefix("current_date") || b.hasPrefix("curdate") ? "CURRENT_DATE" : p
    }

    static func escondida(_ t: Tabela) -> ErroBanco { .recusou(t.desfaz ? "Esta vista lê uma tabela que tem senha, e por isso não aparece aqui." : "Esta tabela traz de outro banco uma senha com outro nome, e por isso não aparece aqui.") }
    func achar(_ tabela: String) async throws -> Tabela {
        guard let t = try await mapa().first(where: { $0.naTela == tabela }) else { throw ErroBanco.semTabela }
        guard !t.leSenha else { throw Self.escondida(t) }
        return t
    }
    /// Uma página. A senha não sai do banco: no lugar vem "•••". `chaves` leva, para cada linha, os valores da chave da tabela.
    public func linhas(_ tabela: String, pagina: Int) async throws -> PaginaBanco {
        let t = try await achar(tabela), de = inteiro(t), por = ConsultaSQLite.porPagina, letras = ConsultaSQLite.letras, chaves = Self.chaves(t)
        async let conta = consultar("SELECT count(*) FROM (SELECT 1 FROM \(de) LIMIT \(ConsultaSQLite.maximoLinhas)) x;")
        let campos = [chaves.map { c in "\(tipo == .postgres ? "json_build_array" : "JSON_ARRAY")(\(c.map { texto($0) }.joined(separator: ", ")))" } ?? "''"] + t.colunas.map { mostrar($0, t, letras) }
        // Sem uma ordem escrita, a mesma linha poderia aparecer em duas páginas.
        let ordem = chaves.map { " ORDER BY " + $0.map { nome($0.nome) }.joined(separator: ", ") } ?? ""
        let l = try await consultar("SELECT \(campos.joined(separator: ", ")) FROM \(de)\(ordem) LIMIT \(por) OFFSET \(max(0, min(pagina, ConsultaSQLite.maximoLinhas / por)) * por);")
        // O total vem de fora: um número absurdo não pode estourar a conta das páginas.
        guard let total = try await conta.linhas.dropFirst().first?.first.flatMap({ $0 }).flatMap({ Int($0) }) else { throw ErroBanco.falhou }
        guard !l.cortada else { throw ErroBanco.grande }
        let dados = l.linhas.dropFirst().filter { $0.count == t.colunas.count + 1 }
        return PaginaBanco(colunas: t.colunas.map(\.nome), linhas: dados.map { $0.dropFirst().map { Self.lido($0).map { Self.curto(Self.semSegredo($0)) } } }, total: min(max(total, 0), ConsultaSQLite.maximoLinhas), chaves: chaves == nil ? nil : dados.map { $0[0] ?? "" })
    }
    /// As colunas da chave. Nulo quando não há como apontar uma linha só: sem chave, numa vista, ou com uma chave que não pode aparecer.
    static func chaves(_ t: Tabela) -> [TabelaBanco.Coluna]? {
        let c = t.colunas.indices.filter { t.detalhes[$0].chave }.map { t.colunas[$0] }
        return t.vista || c.isEmpty || c.contains { $0.tipo.lowercased() == "bytea" || arquivoNoMySQL($0.tipo) || ConsultaSQLite.esconde($0, entre: t.colunas) } ? nil : c
    }
    /// `["12"]` vira "12".
    public static func naTela(_ chave: String) -> String { ((try? JSONDecoder().decode([String].self, from: Data(chave.utf8))) ?? [chave]).joined(separator: ", ") }

    /// Um valor vazio vem vazio; os outros, com "=" na frente.
    private func mostrar(_ c: TabelaBanco.Coluna, _ t: Tabela, _ letras: Int) -> String {
        let n = nome(c.nome), v = ConsultaSQLite.esconde(c, entre: t.colunas) ? "'\(ConsultaSQLite.oculto)'" : binario(c.tipo) ? "'(', octet_length(\(n)), ' bytes)'" : "left(\(texto(c)), \(letras + 1))"
        return "CASE WHEN \(n) IS NULL THEN NULL ELSE concat('=', \(v)) END"
    }
    static func lido(_ v: String?) -> String? { v.map { $0.hasPrefix("=") ? String($0.dropFirst()) : $0 } }
    static func curto(_ t: String, _ letras: Int = ConsultaSQLite.letras) -> String { t.unicodeScalars.count > letras ? String(String.UnicodeScalarView(t.unicodeScalars.prefix(letras))) + "…" : t }
    /// Um campo de bits do MySQL sairia como um caractere invisível.
    private func texto(_ c: TabelaBanco.Coluna) -> String { let n = nome(c.nome); return tipo == .postgres ? "CAST(\(n) AS text)" : c.tipo.lowercased().hasPrefix("bit") ? "CAST(\(n) + 0 AS CHAR)" : "CAST(\(n) AS CHAR)" }
    func inteiro(_ t: Tabela) -> String { nome(t.esquema) + "." + nome(t.nome) }
    func nome(_ n: String) -> String { let a = tipo == .postgres ? "\"" : "`"; return a + n.replacingOccurrences(of: a, with: a + a) + a }
    /// Um ponto num mapa (`point`) é um arquivo para o MySQL, e um texto para o Postgres.
    func binario(_ t: String) -> Bool { tipo == .postgres ? t.lowercased() == "bytea" : Self.arquivoNoMySQL(t) || ["point", "polygon"].contains(t.lowercased()) }
    private static func arquivoNoMySQL(_ t: String) -> Bool { let t = t.lowercased(); return t.contains("blob") || t.hasPrefix("binary") || t.hasPrefix("varbinary") || ["geometry", "linestring", "multipoint", "multilinestring", "multipolygon", "geometrycollection", "geomcollection"].contains(t) }
    /// Um campo comum também pode guardar uma senha: `{"password": "…"}`, também dentro de outro texto (`\"password\"`), num hstore (`=>`) ou numa lista.
    static func semSegredo(_ t: String) -> String {
        guard t.utf8.count > 7 else { return t }
        var r = "", resto = t[...]
        while resto.contains("\""), let c = resto.firstMatch(of: /(\\{0,3}")([^"\\\n]{1,60})\\{0,3}"\s{0,5}(?::|=>)\s{0,5}/) {
            r += resto[..<c.range.upperBound]; resto = resto[c.range.upperBound...]
            guard NomeSecreto.parece(String(c.2)), resto.prefixMatch(of: /(?i:null)(?![a-z])/) == nil else { continue }
            // O que não dá para saber onde acaba esconde o resto.
            let fim = resto.prefixMatch(of: /\\{1,3}"(?s:.{0,2000}?)\\{1,3}"(?=\s{0,5}[,}\]])|"(?:[^"\\]|\\.){0,2000}"|\[[^\[\]{]{0,2000}\]|[^\s,}\]\["\\{]{1,200}/)?.range.upperBound ?? resto.endIndex
            r += "\(c.1)\(ConsultaSQLite.oculto)\(c.1)"; resto = resto[fim...]
        }
        return Segredos.esconder(r + resto)
    }
    func numero(_ t: String) -> Bool { tipo == .mysql && t.lowercased().hasPrefix("bit") || t.lowercased().prefixMatch(of: /(smallint|integer|bigint|real|double|numeric|decimal|float|tinyint|mediumint|int)(?![a-z])/) != nil && !t.hasSuffix("[]") }
}

// MARK: uma linha

extension BancoContainer: LinhasDoBanco {
    private static let soVer = ErroBanco.recusou("Esta tabela não tem uma chave que dê para usar aqui, e por isso não muda pelo formulário. Pela aba Consulta, dá.")

    public func modelo(_ tabela: String) async throws -> LinhaBanco {
        let t = try await achar(tabela); return LinhaBanco(campos: t.colunas.indices.map { campo(t, $0, .vazio) }, marca: "", aviso: try await foraDaConta(t))
    }
    public func linha(_ tabela: String, _ chave: String) async throws -> LinhaBanco {
        let t = try await achar(tabela), l = GravacaoSQLite.maximoLetras
        let r = try await consultar("SELECT \(marca(t)), \(t.colunas.map { mostrar($0, t, l) }.joined(separator: ", ")) FROM \(inteiro(t)) WHERE \(try onde(t, chave));").linhas.dropFirst()
        guard let x = r.first, x.count == t.colunas.count + 1 else { throw ErroBanco.mudou }
        guard let marca = x[0] else { throw ErroBanco.recusou("Esta linha é grande demais para mudar pelo formulário. Pela aba Consulta, dá.") }
        return LinhaBanco(campos: t.colunas.enumerated().map { i, c in
            guard let v = Self.lido(x[i + 1]) else { return campo(t, i, .vazio) }
            if ConsultaSQLite.esconde(c, entre: t.colunas) { return campo(t, i, .oculto) }
            if binario(c.tipo) { return campo(t, i, .fora("um arquivo de \(v.filter(\.isNumber)) bytes")) }
            if v.unicodeScalars.count > l { return campo(t, i, .fora("um texto comprido demais para mudar aqui")) }
            // Escondida no formulário, a senha voltaria para o banco como "•••".
            if Self.semSegredo(v) != v { return campo(t, i, .fora("um texto com uma senha dentro, que não aparece aqui")) }
            return campo(t, i, numero(c.tipo) ? .numero(v) : .texto(v))
        }, marca: marca, aviso: try await foraDaConta(t))
    }
    @discardableResult public func incluir(_ tabela: String, _ valores: [String: String?], esperadas: Int) async throws -> String {
        let t = try await achar(tabela), v = try escritos(t, valores)
        guard !t.vista else { throw Self.soVer }
        try await uma(v.isEmpty ? "INSERT INTO \(inteiro(t)) \(tipo == .postgres ? "DEFAULT VALUES" : "() VALUES ()")" : "INSERT INTO \(inteiro(t)) (\(v.map(\.0).joined(separator: ", "))) VALUES (\(v.map(\.1).joined(separator: ", ")))", t, nil, esperadas)
        return ""
    }
    /// `era` é a linha como a pessoa viu. Se mudou por fora, nada é gravado.
    public func alterar(_ tabela: String, _ chave: String, era: LinhaBanco, para: [String: String?], esperadas: Int) async throws {
        let t = try await achar(tabela), v = try escritos(t, para), w = try onde(t, chave, era)
        guard !v.isEmpty else { return }
        try await uma("UPDATE \(inteiro(t)) SET \(v.map { "\($0.0) = \($0.1)" }.joined(separator: ", ")) WHERE \(w)", t, w, esperadas)
    }
    public func excluir(_ tabela: String, _ chave: String, era: LinhaBanco, esperadas: Int) async throws {
        let t = try await achar(tabela), w = try onde(t, chave, era); try await uma("DELETE FROM \(inteiro(t)) WHERE \(w)", t, w, esperadas)
    }

    /// No Postgres, a conta traz também as linhas que o banco muda sozinho, por ligação ou gatilho. No MySQL, só a própria.
    private func uma(_ comando: String, _ t: Tabela, _ onde: String?, _ esperadas: Int) async throws {
        let k = Self.sorteio()
        do {
            if tipo == .postgres {
                _ = try await rodar(Self.antes + comando + "\n;\n" + Self.depois(k, "n <> \(esperadas) OR mudou"), marca: k, muda: true, segundos: 30); return
            }
            let a = "@\(k)_a", n = "@\(k)_n", achou = onde.map { "SELECT count(*) INTO \(a) FROM \(inteiro(t)) WHERE \($0) FOR UPDATE;\n" } ?? "SET \(a) = 1;\n"
            let r = try await rodar(Self.sessao + "SET SESSION sql_mode = CONCAT(@@sql_mode, ',STRICT_ALL_TABLES');\nSET autocommit = 0;\n" + achou + comando + "\n;\nSET \(n) = ROW_COUNT();\n" + Self.fecho(k, "\(a) = 1 AND \(n) IN (0, 1)"), marca: k, muda: true, segundos: 30).linhas
            guard let f = r.last, f.count == 3, f[0] == k, let a = f[1].flatMap({ Int($0) }), let n = f[2].flatMap({ Int($0) }) else { throw Self.semNoticia }
            if a == 0 { throw ErroBanco.mudou }; if n < 0 { throw Self.naoContou }
            if a > 1 || n > 1 { throw ErroBanco.outras(max(a, n)) }
        } catch let e as Recusa {
            if e.erro.contains("\(k)-sem-conta") { throw Self.semConta }
            if let f = Self.recusado(e.erro, k) { throw f.linhas == 0 ? ErroBanco.mudou : f.mudou ? .recusou("Uma regra deste banco muda também a estrutura ou esvazia outra tabela quando esta linha muda. Nada foi gravado. Pela aba Consulta, a Trupe mostra antes o que mudaria.") : .outras(f.linhas) }
            throw e.explicada(" Nada foi gravado.")
        }
    }
    private func campo(_ t: Tabela, _ i: Int, _ v: CampoBanco.Valor) -> CampoBanco {
        let c = t.colunas[i], d = t.detalhes[i], secreto = ConsultaSQLite.esconde(c, entre: t.colunas)
        return CampoBanco(nome: c.nome, tipo: c.tipo, detalhe: c.detalhe, valor: v, chave: d.chave, obrigatorio: d.obrigatoria, calculado: d.calculada, secreto: secreto, padrao: secreto ? d.padrao.map { _ in ConsultaSQLite.oculto } : d.padrao, numerica: numero(c.tipo))
    }
    /// A soma da linha inteira. A senha entra nela, mas não sai do banco.
    private func marca(_ t: Tabela) -> String {
        let n = t.colunas.map { nome($0.nome) }
        return tipo == .postgres ? "md5(CAST(ROW(\(n.joined(separator: ", "))) AS text))" : "SHA2(CONCAT_WS('|', \(n.map { "QUOTE(\($0))" }.joined(separator: ", "))), 256)"
    }
    private func onde(_ t: Tabela, _ chave: String, _ era: LinhaBanco? = nil) throws -> String {
        guard let c = Self.chaves(t) else { throw Self.soVer }
        guard let v = try? JSONDecoder().decode([String].self, from: Data(chave.utf8)), v.count == c.count else { throw ErroBanco.mudou }
        let w = try zip(c, v).map { "\(nome($0.nome)) = \(try valor($1, $0))" }.joined(separator: " AND ")
        guard let era else { return w }
        guard [32, 64].contains(era.marca.count), era.marca.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { throw ErroBanco.mudou }
        return "\(w) AND \(marca(t)) = '\(era.marca)'"
    }
    /// Só colunas que o banco listou e que dá para escrever.
    private func escritos(_ t: Tabela, _ v: [String: String?]) throws -> [(String, String)] {
        guard v.keys.allSatisfy({ k in t.colunas.contains { $0.nome == k } }) else { throw ErroBanco.semTabela }
        return try t.colunas.enumerated().compactMap { i, c in
            guard let novo = v[c.nome], !t.detalhes[i].calculada else { return nil }
            return (nome(c.nome), try novo.map { try valor($0, c) } ?? "NULL")
        }
    }
    /// Um texto entre aspas, que o próprio banco converte para o tipo do campo. Com `standard_conforming_strings`, só a aspa é especial no Postgres; no MySQL o texto vai em hexadecimal.
    private func valor(_ t: String, _ c: TabelaBanco.Coluna) throws -> String {
        guard !t.utf8.contains(0) else { throw ErroBanco.recusou("O texto de “\(c.nome)” tem um caractere invisível que o banco não aceita.") }
        if tipo == .postgres { return "'" + t.replacingOccurrences(of: "'", with: "''") + "'" }
        // Num campo de bits, o texto "1" viraria o código da letra.
        if c.tipo.lowercased().hasPrefix("bit") { guard let n = UInt64(t) else { throw ErroBanco.recusou("O campo “\(c.nome)” guarda um número, sem vírgula nem sinal.") }; return "\(n)" }
        return "_utf8mb4 x'\(Self.hexa(t))'"
    }
    private static func hexa(_ t: String) -> String { t.utf8.map { String(format: "%02x", $0) }.joined() }
    /// O MySQL conta só as linhas do próprio comando. O Postgres conta todas, e não precisa disto.
    private func foraDaConta(_ t: Tabela? = nil) async throws -> String? {
        guard tipo == .mysql else { return nil }
        let so = try t.map { try valor($0.nome, .init("nome", "")) }
        let r = try await consultar("SELECT (SELECT count(*) FROM information_schema.referential_constraints WHERE constraint_schema = DATABASE() AND (delete_rule IN ('CASCADE', 'SET NULL') OR update_rule IN ('CASCADE', 'SET NULL'))\(so.map { " AND referenced_table_name = \($0)" } ?? "")) + (SELECT count(*) FROM information_schema.triggers WHERE trigger_schema = DATABASE()\(so.map { " AND event_object_table = \($0)" } ?? "")) AS n;")
        return r.linhas.last?.first == "0" ? nil : t == nil ? "Este banco tem ligações ou regras que mudam outras linhas sozinhas, e essas não entram na conta." : "Esta tabela tem ligações ou regras: o banco pode mudar ou apagar junto linhas de outras tabelas, e a Trupe não consegue contar quantas."
    }
}

// MARK: a consulta da pessoa

/// Uma consulta que parecia só ler pediu para gravar: o banco recusou, e nada mudou.
private struct QuerGravar: Error {}

extension BancoContainer {
    public enum Tentativa: Sendable, Equatable {
        case lida(RespostaSQL)
        /// Nada rodou ainda. `desfaz` falso: a mudança vale na hora, comando por comando, e não dá para contar antes.
        case perguntar(desfaz: Bool, avisos: [String])
    }
    enum Pedido: Sendable, Equatable { case leitura, muda(desfaz: Bool) }
    public enum Mudanca: Sendable, Equatable {
        /// Quantas linhas mudaram, quando dá para saber.
        case gravada(Int?)
        /// Nada foi gravado: isto é o que mudaria.
        case perguntar(EfeitoSQL)
    }
    private var lingua: RoteiroSQL.Lingua { tipo == .postgres ? .postgres : .mysql }

    /// Lê, se for só de leitura. Se não for, diz o que a pessoa precisa saber antes do sim.
    public func tentar(_ sql: String) async throws -> Tentativa {
        let r = try lerRoteiro(sql); var p = try await pedido(sql), avisos: [String] = [], naHora = false
        if p == .leitura {
            if try await usaExtensao(r.funcoes) { p = .muda(desfaz: true); naHora = true } else { do { return .lida(try await ler(sql)) } catch is QuerGravar { p = .muda(desfaz: try await desfaz(r)) } }
        }
        let desfaz = p == .muda(desfaz: true)
        if desfaz, !naHora { naHora = try await valeNaHora(r) }
        if desfaz, naHora { avisos.append("Parte do que ela pede vale na hora e não se desfaz.") }
        if desfaz, tipo == .mysql { if let a = try await foraDaConta() { avisos.append(a) } else if !Self.contavel(r) { avisos.append("O que uma função mudar não entra na conta.") } }
        if tipo == .postgres, citaDeFora(r, try await mapa()) { avisos.append("Uma das tabelas fica em outro banco, e as linhas dela não entram na conta.") }
        if r.nomes.contains("returning") || r.comandos.count == 1 && r.verbos.first.map(Self.leituras(tipo).contains) == true { avisos.append("O resultado dela não aparece aqui.") }
        return .perguntar(desfaz: desfaz, avisos: avisos)
    }
    /// Só vai sem perguntar o que é, sem nenhuma dúvida, um comando só e de leitura. Ainda assim, o texto vai fechado: o próprio banco recusa um segundo comando, mesmo que `RoteiroSQL` não o veja, e a ligação não grava.
    func pedido(_ sql: String) async throws -> Pedido {
        let r = try lerRoteiro(sql); if Self.soLe(r, tipo) { return .leitura }
        guard tipo == .mysql else { return .muda(desfaz: true) }
        // No MySQL, mudar a estrutura fecha a transação, e há tabelas que nem têm uma.
        let dados: Set<String> = ["insert", "update", "delete", "replace", "with", "select", "table", "values", "set", "do", "show", "explain", "desc", "describe"]
        let certos = r.verbos.allSatisfy(dados.contains) && r.nomes.isDisjoint(with: ["global", "persist", "persist_only"])
            && !r.pecas.indices.dropLast().contains { r.pecas[$0] == .nome("set") && r.pecas[$0 + 1] == .nome("password") && r.verbos.contains("set") }
        return .muda(desfaz: certos ? try await desfaz(r) : false)
    }
    /// No MySQL, uma tabela sem transação, ou de outro banco do container, pode não voltar atrás.
    private func desfaz(_ r: RoteiroSQL) async throws -> Bool {
        guard tipo == .mysql else { return true }
        let t = try await mapa(), outros = try await outrosBancos(t); return t.allSatisfy(\.desfaz) && !Self.comPonto(r).contains { outros.contains($0.0) }
    }
    private func outrosBancos(_ t: [Tabela]) async throws -> Set<String> {
        guard tipo == .mysql else { return [] }
        return Set(try await consultar("SHOW DATABASES;").linhas.dropFirst().compactMap { $0.first.flatMap { $0 }?.lowercased() }).subtracting([t.first?.esquema.lowercased() ?? "", "information_schema"])
    }
    private static func comPonto(_ r: RoteiroSQL) -> [(String, String)] { r.pecas.indices.dropLast(2).compactMap { i in if case .nome(let e) = r.pecas[i], r.pecas[i + 1] == .sinal(46), case .nome(let n) = r.pecas[i + 2] { (e, n) } else { nil } } }
    /// Uma função guardada no banco que age sem que a ligação que não grava a segure: a de extensão, escrita fora do SQL, e a que chega a uma dessas por dentro, mesmo passando por outras.
    private func usaExtensao(_ f: Set<String>) async throws -> Bool {
        let livres: Set<String> = ["uuid_generate_v1", "uuid_generate_v1mc", "uuid_generate_v4", "gen_random_uuid", "gen_random_bytes", "gen_salt"], f = f.subtracting(livres); guard tipo == .postgres, !f.isEmpty else { return false }
        func lista(_ l: Set<String>) -> String { l.sorted().map { "'" + $0.replacingOccurrences(of: "'", with: "''") + "'" }.joined(separator: ", ") }
        // O texto só é montado para as funções a que a consulta chega. Achar um nome a mais só faz perguntar.
        // O de uma função em C não diz o que ela chama, só cita a de apoio: segui-lo faria toda consulta do PostGIS perguntar.
        let campos = "p.oid, NOT l.lanpltrusted AND p.provolatile = 'v' AS fora, CASE WHEN l.lanname IN ('c', 'internal') OR EXISTS (SELECT 1 FROM pg_aggregate g WHERE g.aggfnoid = p.oid) THEN '' ELSE lower(pg_get_functiondef(p.oid)) END AS texto"
        let junta = "JOIN pg_language l ON l.oid = p.prolang JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname <> 'pg_catalog' AND lower(p.proname) NOT IN (\(lista(livres)))"
        return try await consultar("""
        WITH RECURSIVE a AS (SELECT \(campos) FROM pg_proc p \(junta) AND lower(p.proname) IN (\(lista(f)))
          UNION SELECT \(campos) FROM a JOIN pg_proc p ON strpos(a.texto, lower(p.proname)) > 0 \(junta))
          SELECT count(*) FROM a WHERE fora OR texto ~ '(^|[^a-z0-9_])(lo_|pg_(terminate|cancel|reload|rotate|switch|create|drop|promote|logical|notify|file)_|copy[^a-z0-9_].*[^a-z0-9_]to[^a-z0-9_])';
        """).linhas.last?.first != "0"
    }
    /// O corpo de cada `DO` do Postgres, que chega como um texto. `nil` se algum não der para ler.
    private func corpos(_ r: RoteiroSQL) -> [RoteiroSQL]? {
        var l: [RoteiroSQL] = []
        for i in r.pecas.indices where tipo == .postgres && r.pecas[i] == .nome("do") {
            guard let j = [i + 1, i + 3].first(where: { j in if j < r.pecas.count, case .texto = r.pecas[j] { j == i + 1 || r.pecas[i + 1] == .nome("language") } else { false } }), case .texto(let t) = r.pecas[j] else { continue }
            guard let d = try? RoteiroSQL(t, lingua) else { return nil }; l.append(d)
        }
        return l
    }
    /// Pede algo que não volta atrás com o resto: escrever num arquivo do servidor, falar com outro banco, andar com uma sequência.
    private func valeNaHora(_ r: RoteiroSQL) async throws -> Bool {
        guard !Self.naHora(r, tipo, copia: r.verbos.contains("copy")), let d = corpos(r), !d.contains(where: { Self.naHora($0, tipo, copia: $0.nomes.contains("copy")) }) else { return true }
        return try await usaExtensao(d.reduce(r.funcoes) { $0.union($1.funcoes) })
    }
    /// Cita uma tabela que fica em outro banco: as linhas dela não entram na conta.
    private func citaDeFora(_ r: RoteiroSQL, _ todas: [Tabela]) -> Bool {
        let fora = Set(todas.filter { !$0.desfaz }.map { $0.nome.lowercased() }); guard tipo == .postgres, !fora.isEmpty else { return false }
        guard let d = corpos(r) else { return true }; return !d.reduce(r.nomes) { $0.union($1.nomes) }.isDisjoint(with: fora)
    }
    /// Um nome antes de um parêntese pode ser só o da tabela, em `INSERT INTO http_logs (url)`, e o `nextval` de um valor inicial fica guardado, sem rodar.
    private static func naHora(_ r: RoteiroSQL, _ tipo: Tipo, copia: Bool) -> Bool {
        let p = r.pecas
        func soNome(_ n: String) -> Bool {
            let onde = p.indices.dropLast().filter { p[$0] == .nome(n) && p[$0 + 1] == .sinal(40) }
            return !onde.isEmpty && onde.allSatisfy { i in
                let j = i > 1 && p[i - 1] == .sinal(46) ? i - 3 : i - 1; guard j >= 0, case .nome(let a) = p[j] else { return false }
                return ["into", "table", "exists", "references"].contains(a) || n == "nextval" && a == "default"
            }
        }
        return r.funcoes.contains { age($0, tipo) && !soNome($0) } || copia && !r.nomes.isDisjoint(with: ["to", "program"])
            || p.indices.dropLast().contains { p[$0] == .nome("into") && (p[$0 + 1] == .nome("outfile") || p[$0 + 1] == .nome("dumpfile")) }
    }
    private func lerRoteiro(_ sql: String) throws -> RoteiroSQL {
        let r = try RoteiroSQL(sql, lingua), v = Set(r.verbos)
        guard !v.contains("delimiter") else { throw Self.noTerminal }
        if tipo == .mysql {
            // O MySQL só aceita estes soltos, e não dentro de um `PREPARE`.
            let alvos: Set<String> = ["procedure", "function", "trigger", "event"], outros: Set<String> = ["table", "view", "index", "database", "schema", "user", "role", "server", "sequence"]
            guard v.isDisjoint(with: ["use", "lock", "unlock", "load", "handler"]), !zip(r.comandos, r.verbos).contains(where: { c, v in v == "create" && r.pecas(de: c).lazy.compactMap { if case .nome(let n) = $0, alvos.contains(n) || outros.contains(n) { n } else { nil } }.first.map(alvos.contains) == true }) else { throw Self.noTerminal }
            // Com ele, o `DELETE` do MariaDB responde como uma leitura, e a conta das linhas se perde.
            guard !r.nomes.contains("returning") || v.isDisjoint(with: ["insert", "replace", "delete", "update", "with"]) else { throw ErroBanco.recusou("Tire o RETURNING: com ele a Trupe não consegue contar as linhas antes de gravar.") }
        } else if zip(r.comandos, r.verbos).contains(where: { c, v in let n = r.pecas(de: c); return ["select", "with"].contains(v) && n.contains(.nome("into")) && !n.contains(.nome("insert")) && !n.contains(.nome("merge")) }) { throw ErroBanco.recusou("Para criar uma tabela com o resultado, troque o SELECT … INTO por CREATE TABLE nova AS SELECT ….") }
        guard v.isDisjoint(with: ["begin", "start", "commit", "rollback", "end", "abort", "xa"]), !r.nomes.contains("autocommit"), !(v.contains("prepare") && r.nomes.contains("transaction")) else { throw Self.semTransacao }
        guard !r.texto.lowercased().contains("track_counts") else { throw ErroBanco.recusou("Tire o track_counts: é por ele que a Trupe conta as linhas antes de gravar.") }
        return r
    }
    static let noTerminal = ErroBanco.recusou("Este comando não roda por aqui. Use o terminal do container, em Containers."), semTransacao = ErroBanco.recusou("Tire o BEGIN, o COMMIT e o ROLLBACK: a Trupe já grava tudo de uma vez, ou nada.")
    private static func leituras(_ t: Tipo) -> Set<String> { t == .postgres ? ["select", "with", "show", "explain", "table", "values"] : ["select", "with", "show", "explain", "table", "values", "desc", "describe"] }
    static func soLe(_ r: RoteiroSQL, _ tipo: Tipo) -> Bool {
        guard r.comandos.count == 1, let v = r.verbos.first, leituras(tipo).contains(v) else { return false }
        // Um WITH também pode gravar, um EXPLAIN ANALYZE roda o que explica, e um SELECT pode escrever num arquivo do servidor.
        return r.nomes.isDisjoint(with: ["insert", "update", "delete", "merge", "outfile", "dumpfile", "into"]) && (v == "show" || !r.nomes.contains("create")) && !r.funcoes.contains { age($0, tipo) }
            && !r.pecas.indices.dropLast().contains { r.pecas[$0] == .nome("next") && r.pecas[$0 + 1] == .nome("value") }
    }
    /// Funções do próprio banco que agem mesmo numa ligação que não grava. Das `pg_`, só passam as conhecidas.
    private static func age(_ f: String, _ tipo: Tipo) -> Bool {
        if ["setval", "nextval"].contains(f) { return true }
        guard tipo == .postgres else { return ["get_lock", "release_lock", "release_all_locks", "sys_exec", "sys_eval", "sys_set"].contains(f) }
        if f.hasPrefix("pg_") { return !f.hasPrefix("pg_get_") && !["pg_typeof", "pg_column_size", "pg_size_pretty", "pg_size_bytes", "pg_relation_size", "pg_table_size", "pg_indexes_size", "pg_total_relation_size", "pg_database_size", "pg_backend_pid", "pg_postmaster_start_time", "pg_is_in_recovery", "pg_table_is_visible", "pg_encoding_to_char", "pg_char_to_encoding"].contains(f) }
        return ["set_config", "ts_rewrite"].contains(f) || ["lo_", "dblink", "http"].contains(where: f.hasPrefix)
    }
    /// O `ROW_COUNT()` do MySQL só fala destes.
    private static func contavel(_ r: RoteiroSQL) -> Bool { r.verbos.allSatisfy { ["insert", "update", "delete", "replace"].contains($0) || $0 == "set" && r.funcoes.isEmpty } }

    /// Uma leitura que não grava, com as senhas trocadas por "•••".
    func ler(_ sql: String) async throws -> RespostaSQL {
        let r = try lerRoteiro(sql); guard Self.soLe(r, tipo), let c = r.comandos.first, let v = r.verbos.first else { throw ErroBanco.recusou("Esta consulta não é só de leitura.") }
        let trocado = try await semSenhas(c, v, r), texto = trocado ?? c.texto, maximo = GravacaoSQLite.maximoLinhas, k = Self.sorteio()
        // `OPEN … FOR EXECUTE` e `PREPARE` só aceitam um comando. O cursor e o limite trazem só o começo: a tabela inteira encheria a memória do container.
        let envio = tipo == .postgres ? "BEGIN READ ONLY;\nDO $\(k)a$ DECLARE c refcursor := 'trupe'; BEGIN PERFORM \(Self.semRegistro); OPEN c NO SCROLL FOR EXECUTE $\(k)b$\(texto)\n$\(k)b$; END $\(k)a$;\nFETCH \(maximo + 1) FROM trupe;"
            : Self.sessao + "/*!50708 SET SESSION max_execution_time = 20000 */;\n/*M!100101 SET SESSION max_statement_time = 20 */;\nSET SESSION sql_select_limit = \(maximo + 1);\nSET SESSION TRANSACTION READ ONLY;\n" + Self.fechado(texto, k)
        let s: Resposta
        do { s = try await rodar(envio, linha: { _, dentro in r.linhas > 1 ? dentro.map { $0 + c.linha - 1 } : nil }) } catch let e as Recusa {
            if ["25006", "1792"].contains(e.doBanco) { throw QuerGravar() }
            // Esconder a senha pede o WITH, que o MySQL só tem desde a versão 8.
            if e.doBanco == "1064", trocado != nil, let n = try await consultar("SELECT VERSION();").linhas.last?.first ?? nil, let m = n.prefixMatch(of: /(\d+)\.(\d+)/), let a = Int(m.1), let b = Int(m.2), a < 8 || n.contains("MariaDB") && (a, b) < (10, 2) { throw ErroBanco.recusou("Esta tabela tem uma senha, e a versão deste banco (\(a).\(b)) não deixa escondê-la numa consulta. Veja as linhas dela na lista ao lado.") }
            throw e.explicada()
        }
        let nomes = (s.linhas.first ?? []).map { $0 ?? "" }, l = s.linhas.dropFirst(), colunas = nomes.map { TabelaBanco.Coluna($0, "TEXT") }
        guard !s.cortada || !l.isEmpty else { throw ErroBanco.grande }
        // O nome que chega ainda pode dizer que é uma senha: um catálogo do banco, por exemplo. Num EXPLAIN ou num SHOW, `key` é só um índice.
        let explica = !["select", "with", "table", "values"].contains(v), some = explica ? [] : Set(nomes.indices.filter { i in !["json_object_keys", "jsonb_object_keys"].contains(nomes[i]) && !nomes[i].lowercased().hasPrefix("json_keys(") && ConsultaSQLite.esconde(colunas[i], entre: colunas) }), cria = v == "show" && r.nomes.contains("create")
        // O valor inicial de uma coluna de senha também é uma senha, e um ajuste do banco pode ser uma: o nome dela está em outra coluna da linha.
        let minusculos = nomes.map { $0.lowercased() }, pares: [Int: Int?] = Dictionary([("default", "field"), ("column_default", "column_name"), ("setting", "name"), ("value", "variable_name")].compactMap { v, n in
            guard let i = minusculos.firstIndex(of: v) else { return nil }; let d = minusculos.firstIndex(of: n); return d == nil && v != "column_default" ? nil : (i, d)
        }, uniquingKeysWith: { a, _ in a })
        let linhas = l.prefix(maximo).map { x in x.enumerated().map { i, v -> String? in
            guard let v else { return nil }
            if some.contains(i) || pares[i].map({ d in d.flatMap { $0 < x.count ? x[$0] : nil }.map(NomeSecreto.parece) ?? true }) == true { return ConsultaSQLite.oculto }
            // Antes do filtro, porque um valor enorme o faria demorar.
            let curto = Self.curto(v, 2000)
            return Self.curto(Self.semSegredo(cria ? curto.replacing(/(?m)^(\s*`((?:[^`\n]|``){1,64})`.*?) DEFAULT (?!NULL\b).*$/) { NomeSecreto.parece(String($0.2)) ? "\($0.1) DEFAULT '\(ConsultaSQLite.oculto)'," : String($0.0) } : curto), cria ? 2000 : ConsultaSQLite.letras)
        } }
        return RespostaSQL(pagina: PaginaBanco(colunas: nomes, linhas: linhas, total: linhas.count), mais: s.cortada || l.count > maximo, comandos: 1)
    }

    /// A pessoa já viu a consulta e disse sim. Sem `aceita`, vale se mudar no máximo 1 linha; passou disso, ou mudou a estrutura, desfaz tudo e devolve o que mudaria.
    /// Com `aceita`, só vale se for o que ela viu na segunda pergunta.
    public func mudar(_ sql: String, aceita: EfeitoSQL? = nil) async throws -> Mudanca {
        let r = try lerRoteiro(sql), k = Self.sorteio(); var p = try await pedido(sql); if p == .leitura { p = .muda(desfaz: try await desfaz(r)) }
        do { return tipo == .postgres ? try await mudarPostgres(r, aceita, k) : try await mudarMySQL(r, p, aceita, k) }
        catch let e as Recusa {
            // Um DROP de várias tabelas tira as que existem, e uma tabela sem transação fica com as linhas de antes do erro.
            guard p == .muda(desfaz: true) else {
                let v = r.verbos.first ?? "", parte = v == "drop" ? r.pecas.contains(.sinal(44)) : ["insert", "update", "delete", "replace", "with", "load", "call", "select", "do", "set"].contains(v)
                throw e.explicada(r.comandos.count > 1 ? " Os comandos de antes dele já valem." : parte && !e.nemComecou(r) ? " Uma parte do comando pode já ter valido." : "")
            }
            throw e.explicada((try? await valeNaHora(r)) ?? true ? " O resto foi desfeito, mas o que vale na hora pode já ter mudado o banco." : " Nada foi gravado.")
        }
    }
    /// Vai tudo num pedido só, que o Postgres trata como uma transação: se a conferência do fim recusar, nada fica. Dentro do `EXECUTE`, ele mesmo recusa um COMMIT.
    private func mudarPostgres(_ r: RoteiroSQL, _ aceita: EfeitoSQL?, _ k: String) async throws -> Mudanca {
        let todas = try await mapa(), havia = todas.filter { !$0.vista && !$0.parte }, dados: Set<String> = ["insert", "update", "delete", "merge", "with", "select", "values", "table", "set", "show", "explain", "call", "do", "copy", "lock"], soDados = r.verbos.allSatisfy(dados.contains)
        // O que grava sem entrar na conta também volta para a pessoa. Uma sequência não: ela já andou.
        let passa = aceita.map { "n <> \($0.linhas)" + (!$0.estrutura ? " OR mudou" : $0.resumo.map { " OR lista <> '\($0)'" } ?? "") } ?? (!soDados ? "true" : r.funcoes.isDisjoint(with: ["setval", "nextval"]) ? "n > 1 OR mudou OR n = 0 AND algo" : "n > 1 OR mudou")
        do {
            let s = try await rodar(Self.antes + "DO $\(k)a$ BEGIN EXECUTE $\(k)b$\(r.texto)\n$\(k)b$; END $\(k)a$;\n" + Self.depois(k, passa), marca: k, muda: true, segundos: 60, linha: { _, dentro in r.linhas > 1 ? dentro : nil })
            // Sem a conta do fim, a resposta foi cortada no meio.
            guard let f = Self.feito(s.erro, k) else { throw Self.semNoticia }
            // Já gravou: daqui em diante, nada pode virar erro.
            // Uma função pode ter mexido numa tabela de outro banco, e isso não se vê daqui.
            let deFora = citaDeFora(r, todas) || todas.contains { !$0.desfaz } && !Set(r.verbos).isDisjoint(with: ["select", "do", "call"]), foraDaConta = f.linhas == 0 && (f.algo == true || deFora), naHora = f.linhas == 0 && !foraDaConta ? (try? await valeNaHora(r)) ?? true : false
            return .gravada(foraDaConta || naHora ? nil : f.linhas)
        } catch let e as Recusa {
            guard !e.erro.contains("\(k)-sem-conta") else { throw Self.semConta }
            // Depois da conta, só falta o COMMIT, e um erro nele desfaz tudo aqui. Mas o outro banco de uma tabela externa grava antes deste, e pode ter gravado.
            guard let f = Self.recusado(e.erro, k) else { throw Self.feito(e.erro, k) != nil && (e.doBanco.hasPrefix("08") || citaDeFora(r, todas)) ? Self.semNoticia : e }
            let id = { (t: Tabela) in "\(t.esquema).\(t.nome)" }, ficam = Set(f.tabelas), antes = Set(havia.map(id)), estrutura = f.mudou || !soDados; var efeito = (saem: [EfeitoSQL.Tabela](), entram: [String](), menos: [EfeitoSQL.Tabela]())
            func quantas(_ t: Tabela) async -> Int { (try? await rodar("SELECT count(*) FROM (SELECT 1 FROM \(inteiro(t)) LIMIT \(ConsultaSQLite.maximoLinhas)) x;"))?.linhas.last?.first.flatMap { $0 }.flatMap { Int($0) } ?? 0 }
            // Num banco enorme, a lista vem cortada e não diz o que saiu.
            if estrutura, ficam.count < Self.maximoNaConta {
                for t in havia where !ficam.contains(id(t)) { efeito.saem.append(.init(nome: t.naTela, linhas: efeito.saem.count < 4 ? await quantas(t) : 0)) }
                efeito.entram = f.tabelas.filter { !antes.contains($0) }.map { $0.hasPrefix("public.") ? String($0.dropFirst(7)) : $0 }
                // As que ficariam vazias e agora não estão: um TRUNCATE não conta linhas.
                if let vazias = f.vazias, !vazias.isEmpty, let l = try? await rodar("SELECT s.nspname || '.' || c.relname FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND NOT c.relispartition AND s.nspname <> 'information_schema' AND s.nspname !~ '^pg_' AND NOT \(Self.vazia) LIMIT 20000;").linhas {
                    let some = Set(vazias).intersection(l.compactMap { $0.first ?? nil })
                    for t in havia.filter({ some.contains(id($0)) }).prefix(20) { let n = await quantas(t); if n > 0 { efeito.menos.append(.init(nome: t.naTela, linhas: n)) } }
                }
            }
            var m = EfeitoSQL(linhas: f.linhas, estrutura: estrutura, grava: f.linhas > 0 || estrutura || f.algo == true, saem: efeito.saem, entram: efeito.entram); m.menos = efeito.menos; m.naHora = (try? await valeNaHora(r)) ?? true
            // Volta para o banco dentro de um comando: só o que for mesmo uma soma.
            m.resumo = f.lista.flatMap { $0.wholeMatch(of: /[0-9a-f]{32}/) == nil ? nil : $0 }
            return .perguntar(m)
        }
    }
    private func mudarMySQL(_ r: RoteiroSQL, _ p: Pedido, _ aceita: EfeitoSQL?, _ k: String) async throws -> Mudanca {
        let junto = p != .muda(desfaz: false), n = "@\(k)_n"; var t = Self.sessao + (junto ? "SET autocommit = 0;\nSET @\(k)_a = 1, \(n) = 0;\n" : ""), onde: [(aqui: Int, pessoa: Int)] = []
        for (c, v) in zip(r.comandos, r.verbos) {
            onde.append((t.utf8.count { $0 == 10 } + 1, c.linha)); t += Self.fechado(c.texto, k)
            // Os dois valores saem do mesmo SET: depois dele, a conta do comando já se perdeu. Num que muda linhas, -1 é não ter contado.
            if junto { t += "SET " + (["insert", "update", "delete", "replace"].contains(v) ? "@\(k)_a = IF(ROW_COUNT() < 0, 0, @\(k)_a), " : "") + "\(n) = \(n) + GREATEST(ROW_COUNT(), 0);\n" }
        }
        if junto { t += Self.fecho(k, "@\(k)_a = 1 AND " + (aceita.map { "\(n) = \($0.linhas)" } ?? "\(n) <= 1")) }
        let l = try await rodar(t, marca: k, muda: true, segundos: 60, linha: { fora, dentro in r.linhas > 1 ? onde.last { $0.aqui <= fora }.map { $0.pessoa + (dentro ?? 1) - 1 } : nil }).linhas
        guard junto else { return .gravada(nil) }
        guard let f = l.last(where: { $0.first == k }), f.count == 3, let n = f[2].flatMap({ Int($0) }) else { throw Self.semNoticia }
        guard f[1] == "1" else { throw Self.naoContou }
        if n == aceita?.linhas ?? min(n, 1) { return .gravada(n == 0 && !Self.contavel(r) ? nil : n) }
        var m = EfeitoSQL(linhas: n, estrutura: false, grava: n > 0, saem: [], entram: []); m.naHora = (try? await valeNaHora(r)) ?? true; return .perguntar(m)
    }

    // MARK: a conferência

    fileprivate static let semConta = ErroBanco.recusou("Este banco está com a conta de linhas desligada (track_counts), e sem ela a Trupe não grava. Nada foi gravado.")
    fileprivate static let naoContou = ErroBanco.recusou("O banco não disse quantas linhas mudariam, e por isso a Trupe desfez. Nada foi gravado.")
    private static let maximoNaConta = 2000
    /// O Postgres anota no registro dele o comando que deu erro, com os valores: uma senha nova iria junto. Só quem manda no banco pode desligar isso.
    private static let semRegistro = "pg_catalog.set_config('log_min_messages', 'panic', true) FROM pg_catalog.pg_roles WHERE rolname = current_user AND rolsuper"
    /// Numa tabela dividida, o que vale são as partes.
    private static let vazia = "(CASE c.relkind WHEN 'r' THEN pg_catalog.pg_relation_size(c.oid) ELSE (SELECT coalesce(sum(pg_catalog.pg_relation_size(z.relid)), 0) FROM pg_catalog.pg_partition_tree(c.oid) z) END = 0)"
    /// A estrutura do banco resumida num número: muda ao criar, mudar, esvaziar ou tirar uma tabela.
    private static let resumo = "SELECT md5(coalesce(string_agg(x, ',' ORDER BY x), '')) FROM (SELECT concat_ws(':', c.oid, c.relname, c.relfilenode, a.attnum, a.attname, a.atttypid, a.atttypmod, a.attnotnull, a.attisdropped) AS x FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace s ON s.oid = c.relnamespace LEFT JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 WHERE s.nspname <> 'information_schema' AND s.nspname !~ '^pg_') y"
    static let antes = "SELECT \(semRegistro);\nSELECT pg_catalog.set_config('trupe.antes', (\(resumo)), true);\n"
    /// `pg_stat_xact_user_tables` conta as linhas desta transação, também as que um gatilho ou uma ligação mudou; as do próprio banco contam como estrutura.
    /// As ligações que só se conferem no COMMIT são conferidas antes da conta, para o erro delas não vir depois. O erro no fim desfaz tudo.
    static func depois(_ k: String, _ recusa: String) -> String {
        """
        DO $\(k)$ DECLARE n bigint; mudou boolean; algo boolean; lista text := ''; conta text;
        BEGIN
          SET CONSTRAINTS ALL IMMEDIATE;
          PERFORM pg_catalog.set_config('search_path', 'pg_catalog', true);
          algo := pg_catalog.txid_current_if_assigned() IS NOT NULL;
          IF pg_catalog.current_setting('track_counts') <> 'on' THEN RAISE EXCEPTION '\(k)-sem-conta'; END IF;
          SELECT coalesce(sum(n_tup_ins + n_tup_upd + n_tup_del), 0) INTO n FROM pg_catalog.pg_stat_xact_user_tables;
          SELECT (\(resumo)) IS DISTINCT FROM pg_catalog.current_setting('trupe.antes', true) OR (SELECT coalesce(sum(n_tup_ins + n_tup_upd + n_tup_del), 0) FROM pg_catalog.pg_stat_xact_sys_tables WHERE schemaname = 'pg_catalog') > 0 INTO mudou;
          IF mudou THEN
            SELECT md5(coalesce(string_agg(x, ',' ORDER BY x), '')) INTO lista FROM (SELECT concat_ws(':', s.nspname, c.relname, c.relkind, a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, a.attisdropped) AS x FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace s ON s.oid = c.relnamespace LEFT JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 WHERE s.nspname <> 'information_schema' AND s.nspname !~ '^pg_') y;
          END IF;
          SELECT json_build_object('linhas', n, 'mudou', mudou, 'algo', algo, 'lista', md5(lista || coalesce(string_agg(t, ',') FILTER (WHERE vazia), '')), 'tabelas', coalesce(json_agg(t), '[]'), 'vazias', coalesce(json_agg(t) FILTER (WHERE vazia), '[]'))::text, md5(lista || coalesce(string_agg(t, ',') FILTER (WHERE vazia), '')) INTO conta, lista
            FROM (SELECT s.nspname || '.' || c.relname AS t, CASE WHEN mudou THEN \(vazia) ELSE false END AS vazia FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace s ON s.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND NOT c.relispartition AND s.nspname <> 'information_schema' AND s.nspname !~ '^pg_' ORDER BY 1 LIMIT \(maximoNaConta)) q;
          IF \(recusa) THEN RAISE EXCEPTION '%', '\(k)=' || conta; ELSE RAISE NOTICE '%', '\(k)=' || conta; END IF;
        END $\(k)$;
        """
    }
    struct Feito: Decodable { let linhas: Int, mudou: Bool, tabelas: [String], vazias: [String]?, algo: Bool?, lista: String? }
    static func feito(_ erro: String, _ k: String) -> Feito? {
        erro.split(separator: "\n").compactMap { l in l.range(of: "\(k)=").flatMap { try? JSONDecoder().decode(Feito.self, from: Data(l[$0.upperBound...].utf8)) } }.last
    }
    /// Só a conta que veio na própria recusa. Uma que passou e foi seguida de outro erro não explica nada.
    static func recusado(_ erro: String, _ k: String) -> Feito? { feito(erro.split(separator: "\n").filter { $0.contains("P0001: \(k)=") }.joined(separator: "\n"), k) }
    /// O texto de um comando, que o cliente não lê e o servidor só aceita se for um só.
    private static func fechado(_ comando: String, _ k: String) -> String { "SET @\(k)_q = _utf8mb4 x'\(hexa(comando))';\nPREPARE trupe FROM @\(k)_q;\nEXECUTE trupe;\n" }
    /// Do modo do servidor ficam só os que não mudam como uma aspa se fecha: sem eles, vale o que `RoteiroSQL` leu. Um modo composto, como ANSI, religaria os outros.
    fileprivate static let sessao = "SET SESSION sql_mode = CONCAT_WS(',', " + ["ONLY_FULL_GROUP_BY", "STRICT_TRANS_TABLES", "STRICT_ALL_TABLES", "NO_ZERO_IN_DATE", "NO_ZERO_DATE", "ERROR_FOR_DIVISION_BY_ZERO", "NO_ENGINE_SUBSTITUTION", "NO_AUTO_VALUE_ON_ZERO", "ALLOW_INVALID_DATES", "PIPES_AS_CONCAT"].map { "IF(FIND_IN_SET('\($0)', @@sql_mode), '\($0)', NULL)" }.joined(separator: ", ") + ");\nSET SESSION innodb_lock_wait_timeout = 5;\n"
    /// Fora de uma rotina o MySQL não tem IF: o comando que fecha é escolhido por extenso. Sem COMMIT, a ligação acaba e nada fica.
    fileprivate static func fecho(_ k: String, _ vale: String) -> String { "SET @\(k)_c = IF(\(vale), 'COMMIT', 'DO 0');\nPREPARE trupe FROM @\(k)_c;\nEXECUTE trupe;\nSELECT '\(k)', @\(k)_a, @\(k)_n;\n" }

    // MARK: as senhas

    /// Montam ou descrevem um JSON, sem tirar um valor de dentro dele.
    private static func soMonta(_ f: String) -> Bool {
        f.hasSuffix("_agg") || f.hasSuffix("arrayagg") || f.hasSuffix("objectagg") || f.contains("_build_") || f.hasPrefix("to_json") || f.hasSuffix("_typeof") || f.hasSuffix("_length") || f.hasSuffix("_pretty") || f.hasSuffix("_strip_nulls") || f.hasSuffix("_keys")
            || ["row_to_json", "array_to_json", "json_object", "jsonb_object", "json_array", "json_type", "json_valid", "json_quote", "json_depth"].contains(f)
    }
    private static let mostrariaSenha = ErroBanco.recusou("Esta consulta pode mostrar senhas ou arquivos do servidor do banco, e por aqui eles não aparecem.")
    /// De que tabela é cada apelido: `FROM pedidos p`, `JOIN clientes AS c` e o próprio nome dela.
    private static func donos(_ r: RoteiroSQL, _ tabelas: [Tabela]) -> [String: [Tabela]] {
        var d: [String: [Tabela]] = [:]
        for (i, p) in r.pecas.enumerated() {
            guard case .nome(let n) = p else { continue }; let t = tabelas.filter { $0.nome.lowercased() == n }; guard !t.isEmpty else { continue }
            d[n, default: []] += t; let j = i + 1 < r.pecas.count && r.pecas[i + 1] == .nome("as") ? i + 2 : i + 1
            if j < r.pecas.count, case .nome(let a) = r.pecas[j] { d[a, default: []] += t }
        }
        return d
    }
    /// As tabelas com senha ganham, só nesta leitura, uma troca de mesmo nome com "•••" no lugar dela: vale para apelido, conta e pedaço da coluna. Nulo quando não há o que trocar.
    private func semSenhas(_ c: RoteiroSQL.Comando, _ verbo: String, _ r: RoteiroSQL) async throws -> String? {
        let citados = r.nomes
        let proibidos: Set<String> = ["pg_authid", "pg_shadow", "pg_statistic", "pg_stats", "pg_statistic_ext_data", "pg_stats_ext", "pg_stats_ext_exprs", "pg_user_mapping", "pg_user_mappings", "user_mapping_options", "pg_subscription", "pg_db_role_setting", "pg_file_settings", "pg_largeobject", "pg_stat_activity", "pg_stat_get_activity", "pg_stat_statements", "current_setting", "ts_stat", "ts_rewrite", "load_file", "processlist", "grants", "xpath_table", "get_raw_page", "binlog", "relaylog", "innodb_trx", "column_statistics"]
        guard citados.isDisjoint(with: proibidos), !citados.contains(where: { n in n.hasSuffix("_to_xml") || n.hasSuffix("_to_xmlschema") || n.hasSuffix("_to_xml_and_xmlschema") || ["pg_read_", "pg_ls_", "crosstab", "connectby"].contains(where: n.hasPrefix) }),
              !(verbo == "show" && (r.pecas.dropFirst().first == .nome("engine") || Array(r.pecas.dropFirst().prefix(2)) == [.nome("create"), .nome("user")])), !(verbo == "show" && tipo == .postgres && citados.contains(where: NomeSecreto.parece)) else { throw Self.mostrariaSenha }
        // `dados->>'senha'` e `'$.senha'`: a senha está dentro de um campo comum. Com uma função que abre o campo, vale o que for dito em qualquer lugar da consulta.
        let abre = r.funcoes.contains { $0.contains("json") && !Self.soMonta($0) || ["each", "svals", "hstore", "xpath", "xmltable", "extractvalue"].contains($0) }
        func senha(_ t: String) -> Bool { t.split { !$0.isLetter && !$0.isNumber && $0 != "_" }.contains { NomeSecreto.parece(String($0)) } }
        func sinal(_ i: Int, _ c: UInt8...) -> Bool { i >= 0 && c.contains { r.pecas[i] == .sinal($0) } }
        guard !r.pecas.indices.contains(where: { i in
            switch r.pecas[i] {
            // O nome da própria função não conta: `jsonb_object_keys` só diz quais são os campos.
            case .nome(let n): return abre && NomeSecreto.parece(n) && !sinal(min(i + 1, r.pecas.count - 1), 40)
            case .texto(let t):
                guard senha(t) else { return false }
                // `->`, `->>`, `#>`, `#>>` e `dados['senha']`, mas não `<> 'token'` nem `ARRAY['token']`.
                let j = i > 0 && r.pecas[i - 1] == .nome("e") ? i - 1 : i, seta = sinal(j - 1, 62) && (sinal(j - 2, 45, 35) || sinal(j - 2, 62) && sinal(j - 3, 45, 35))
                return abre || seta || sinal(j - 1, 91) && j > 1 && r.pecas[j - 2] != .nome("array")
            case .sinal: return false
            }
        }) else { throw ErroBanco.recusou("Esta consulta pega uma senha de dentro de um campo, e por aqui ela não aparece.") }

        let (tabelas, cortado) = try await mapaInteiro(), deFora = try await outrosBancos(tabelas), comPonto = Self.comPonto(r)
        func cita(_ t: Tabela) -> Bool { comPonto.contains { $0.0 == t.esquema.lowercased() && $0.1 == t.nome.lowercased() } }
        guard !comPonto.contains(where: { deFora.contains($0.0) }) else { throw ErroBanco.recusou("Por aqui a consulta só lê o banco do projeto, e não os outros que estão no mesmo container.") }
        let usadas = tabelas.filter { t in (t.leSenha || !t.secretas.isEmpty) && citados.contains(t.nome.lowercased()) && (t.alcanca || cita(t)) }
        guard !cortado else { throw ErroBanco.recusou("Este banco tem tabelas demais para a Trupe saber onde estão as senhas. Veja as linhas de cada tabela na lista ao lado.") }
        if ["show", "explain", "desc", "describe"].contains(verbo) {
            // A explicação pode trazer o valor que já leu, ou o erro que ele deu.
            // Sem o ANALYZE, o Postgres não lê nada: mostra só o plano.
            let le = verbo == "explain" ? tipo == .mysql || !citados.isDisjoint(with: ["analyze", "analyse"]) : tipo == .mysql && !citados.isDisjoint(with: ["select", "with"])
            guard usadas.isEmpty || !le && !(citados.contains("create") && usadas.contains(where: \.leSenha)) else { throw ErroBanco.recusou("A resposta deste comando pode mostrar a senha que está nesta tabela, e por aqui ela não aparece.") }
            return nil
        }
        if let t = usadas.first(where: \.leSenha) { throw Self.escondida(t) }
        guard !usadas.isEmpty else { return nil }
        guard !usadas.contains(where: { !$0.alcanca || cita($0) }) else { throw ErroBanco.recusou("Escreva só o nome da tabela, sem nada antes: ela tem uma senha, que não aparece aqui. Se não der, veja as linhas dela na lista ao lado.") }
        guard verbo == "select" || verbo == "with" else { throw ErroBanco.recusou("Esta tabela tem uma senha, que não aparece aqui. Leia com SELECT.") }
        // A troca vem antes da consulta: comparar com "•••" daria uma resposta errada, e calada.
        let escondidas = Set(usadas.flatMap { $0.secretas.map { $0.nome.lowercased() } }), donos = Self.donos(r, tabelas)
        // `p.valor` é da tabela que o apelido diz. Quando não dá para saber qual é, vale a que tem o nome escondido.
        if let n = r.compara({ d, c in escondidas.contains(c) && (d.flatMap { donos[$0] }?.contains { $0.secretas.contains { $0.nome.lowercased() == c } } ?? true) }) ?? (citados.contains("natural") ? escondidas.sorted().first : nil) { throw ErroBanco.recusou("A coluna \(LeitorCompose.limpar(n)) fica escondida aqui, e por isso não dá para filtrar, juntar, ordenar nem contar por ela. Use outra coluna.") }
        // Com o esquema antes do nome, o de dentro é sempre a tabela de verdade, mesmo num WITH RECURSIVE.
        let trocas = usadas.map { t in "\(nome(t.nome)) AS (SELECT \(t.colunas.map { c in ConsultaSQLite.esconde(c, entre: t.colunas) ? "CASE WHEN \(nome(c.nome)) IS NULL THEN NULL ELSE '\(ConsultaSQLite.oculto)' END AS \(nome(c.nome))" : nome(c.nome) }.joined(separator: ", ")) FROM \(inteiro(t)))" }.joined(separator: ", ")
        guard verbo == "with", !c.texto.hasPrefix("(") else { return "WITH \(trocas) \(c.texto)" }
        // Logo depois do WITH ou do RECURSIVE de verdade, e não de um que esteja num comentário.
        let b = Array(c.texto.utf8), corte = r.fins[r.pecas.count > 1 && r.pecas[1] == .nome("recursive") ? 1 : 0] - c.inicio
        return String(decoding: b[..<corte], as: UTF8.self) + " \(trocas)," + String(decoding: b[corte...], as: UTF8.self)
    }
}

// MARK: erros

/// O banco recusou. O texto dele pode ter um pedaço dos dados: só sai daqui em palavras simples ou, na dúvida, curto e sem o que parecer senha.
struct Recusa: Error {
    let erro: String, codigo: Int, tipo: BancoContainer.Tipo, linha: Int?
    /// O código do erro, que não muda com o idioma do servidor, e a frase dele.
    let doBanco: String, frase: String
    /// `linha` recebe a linha do que foi enviado e, quando o banco diz, a de dentro do comando.
    init(erro: String, codigo: Int, tipo: BancoContainer.Tipo, linha: (Int, Int?) -> Int?) {
        self.erro = erro; self.codigo = codigo; self.tipo = tipo
        (doBanco, frase) = tipo == .postgres ? Self.postgres(erro) : Self.mysql(erro)
        let dentro = (tipo == .postgres ? erro.firstMatch(of: /(?m)^LINE (\d{1,9}):/)?.1 : erro.firstMatch(of: /at line (\d{1,9})\s*$/)?.1).flatMap { Int($0) }
        let fora = tipo == .postgres ? 1 : erro.firstMatch(of: /ERROR \d+ \([0-9A-Z]+\) at line (\d{1,9}):/).flatMap { Int($0.1) }
        self.linha = fora.flatMap { linha($0, dentro) }
    }
    private var opcaoDesconhecida: Bool { ["unrecognized option", "illegal option", "unknown option"].contains(where: erro.contains) }
    /// A ligação caiu no meio: não dá para saber se a gravação valeu. Quem nem chegou a entrar não gravou.
    var perdeuContato: Bool {
        guard codigo != 127, !opcaoDesconhecida else { return false }
        if tipo == .mysql { return ["", "2006", "2013", "2055"].contains(doBanco) }
        return erro.contains("server closed the connection") || erro.contains("was lost") || doBanco.hasPrefix("08") && codigo == 2 || doBanco.isEmpty && !erro.contains("psql:")
    }
    /// No MySQL: o erro é do que a pessoa escreveu, e o banco para antes de começar. Dentro de um procedimento, o mesmo erro pode vir depois de outros comandos.
    func nemComecou(_ r: RoteiroSQL) -> Bool {
        if ["1064", "1136", "1142", "1295"].contains(doBanco) { return r.verbos.first != "call" }
        guard ["1054", "1146", "1305"].contains(doBanco), let n = erro.firstMatch(of: /(?:Unknown column '|Table '|PROCEDURE |FUNCTION )([^' ]+)/)?.1.split(separator: ".").last else { return false }
        return r.nomes.contains(n.lowercased())
    }
    func explicada(_ fim: String = "") -> ErroBanco {
        if codigo == 127 { return .recusou("Este container não tem o programa que lê o banco.") }
        if opcaoDesconhecida { return .recusou("O banco deste container é antigo demais para abrir aqui.") }
        let c = doBanco, m = frase
        func entreAspas() -> String { m.firstMatch(of: /["'`«“]([^"'`»”]{1,80})["'`»”]/).map { LeitorCompose.limpar(String($0.1).split(separator: ".").last.map(String.init) ?? "").trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "\u{A0}\u{202F}"))) } ?? "" }
        func campo(_ n: String) -> String? { erro.firstMatch(of: try! Regex("(?m)^\(n):\\s+(.{1,100})$")).flatMap { $0.output[1].substring.map { LeitorCompose.limpar(String($0)) } } }
        let frase: String? = switch c {
        case "57014", "3024", "1969": nil
        case "55P03", "1205", "40P01", "1213": "Outro programa está usando estas linhas agora. Tente de novo daqui a pouco."
        case "23505", "1062": "Já existe uma linha com um valor que não pode se repetir\(tipo == .postgres ? campo("CONSTRAINT NAME").map { " (\($0))" } ?? "" : "")."
        case "23502", "1048", "1364": "O campo \(campo("COLUMN NAME") ?? entreAspas()) não pode ficar vazio."
        case "23503", "1451", "1452": "Esta linha está ligada a outra tabela: ou ela aponta para uma linha que não existe, ou outras linhas ainda dependem dela."
        case "23514", "3819", "4025": "O banco tem uma regra que não aceita esse valor: \(campo("CONSTRAINT NAME") ?? entreAspas())."
        case "22001", "1406": m.firstMatch(of: /\((\d+)\)/).map { "Um dos textos é comprido demais: cabem \($0.1) letras." } ?? "O texto é comprido demais para o campo \(entreAspas())."
        case "22P02", "22007", "22008", "22003", "1366", "1292", "1264", "1265", "3140": "Um dos valores não serve para o tipo do campo."
        case "428C9", "3105": "O próprio banco preenche o campo \(entreAspas()): deixe sem nada."
        case "42P01", "1146", "1051": "Não existe a tabela \(entreAspas()) neste banco."
        case "42703", "1054": "Não existe a coluna \(entreAspas())."
        case "42601", "1064": m.contains("end of input") || m.contains("near ''") ? "A consulta parece incompleta: ela termina antes do esperado." : m.firstMatch(of: /near ["'](.{1,40})/).map { "O banco não entendeu a consulta perto de “\(LeitorCompose.limpar(String($0.1.prefix { $0 != "\"" && $0 != "'" })))”." }
        case "42501", "1142", "1044", "1227": "O usuário deste container não tem permissão para isso."
        case "25006", "1792": "Esta consulta muda o banco, e foi pedida só para ler."
        case "25001": "Este comando só roda sozinho, fora de uma gravação da Trupe. Use o terminal do container, em Containers."
        case "0A000" where m.contains("transaction commands"), "2D000": "Tire o BEGIN, o COMMIT e o ROLLBACK: a Trupe já grava tudo de uma vez, ou nada."
        case "0A000", "42P11", "42P14", "1295": "Este comando não roda por aqui. Use o terminal do container, em Containers."
        case "53100", "1021": "Falta espaço no disco do banco."
        case "1045", "1698", "28P01", "28000": "O banco não aceitou o usuário e a senha que estão no container. Eles podem ter mudado depois que o banco foi criado."
        case "2002", "2006", "2013", "57P03": "O banco não está atendendo agora. Se ele acabou de subir, tente de novo daqui a pouco."
        default: nil
        }
        if ["57014", "3024", "1969"].contains(c) { return .demorou }
        return .recusou((linha.map { "Linha \($0): " } ?? "") + (frase ?? "O banco respondeu: " + String(Segredos.esconder(ResumoFerramenta.visivel(m).0).prefix(200)).trimmingCharacters(in: .whitespaces) + (fim.isEmpty || m.hasSuffix(".") ? "" : ".")) + fim)
    }
    private static func postgres(_ erro: String) -> (String, String) {
        for l in erro.split(separator: "\n") { if let x = l.firstMatch(of: /^(?:psql: )?\w+:\s+((?=[A-Z]*[0-9])[0-9A-Z]{5}): (.*)$/), !x.1.hasPrefix("00"), !x.1.hasPrefix("01") { return (String(x.1), String(x.2)) } }
        // Ao entrar, o `psql` não diz o código.
        let b = erro.lowercased()
        if b.contains("starting up") || b.contains("no such file") || b.contains("connection refused") || b.contains("shutting down") { return ("57P03", "") }
        if b.contains("authentication failed") || b.contains("no password supplied") || b.contains("pg_hba") || b.contains("does not exist") && b.contains("role") { return ("28P01", "") }
        return ("", erro.split(separator: "\n").first.map(String.init) ?? "")
    }
    private static func mysql(_ erro: String) -> (String, String) {
        for l in erro.split(separator: "\n") { if let x = l.firstMatch(of: /ERROR (\d{4})(?: \([0-9A-Z]+\))?(?: at line \d+)?: (.*)$/) { return (String(x.1), String(x.2)) } }
        return ("", erro.split(separator: "\n").last { !$0.contains("Deprecated") }.map(String.init) ?? "")
    }
}
