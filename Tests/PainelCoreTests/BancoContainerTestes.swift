import Foundation
import Testing
@testable import PainelCore

/// Neste Mac não há Postgres nem MySQL: o roteiro roda de verdade num `sh`, como no container, e dois programas de mentira anotam o que receberam e respondem.
@Suite(.timeLimit(.minutes(1))) struct BancoContainerTestes {
    let casa: URL, projeto: URL
    let id = String(repeating: "ab12", count: 16)
    init() throws {
        casa = try pastaNova(); projeto = casa.appending(path: "loja")
        for p in ["loja", "vazia", "bin", "notas"] { try FileManager.default.createDirectory(at: casa.appending(path: p), withIntermediateDirectories: true) }
    }
    private func programa(_ nome: String, _ t: String) throws { let u = casa.appending(path: nome); try ("#!/bin/sh\n" + t).write(to: u, atomically: true, encoding: .utf8); chmod(u.path, 0o755) }
    /// `ambiente` é o do container. `respostas` são os ramos de um `case` pela consulta: "*count*) echo 1;;". Tudo o que o programa do banco recebe fica em `notas`.
    private func banco(_ tipo: BancoContainer.Tipo = .postgres, _ respostas: String = "", ambiente: String = "POSTGRES_USER=loja POSTGRES_DB=vendas POSTGRES_PASSWORD=inventada-1 MYSQL_USER=loja MYSQL_DATABASE=vendas MYSQL_PASSWORD=inventada-1 MYSQL_ROOT_PASSWORD=inventada-raiz", nome: String? = nil, ligacoes: Int = 0) throws -> BancoContainer {
        let notas = casa.path + "/notas"
        try programa("docker", """
        printf '%s\\n' "$*" >> '\(notas)/docker'
        shift 5
        exec /usr/bin/env -i PATH='\(casa.path)/bin:/usr/bin:/bin' PGHOST=fora.exemplo MYSQL_HOST=fora.exemplo \(ambiente) /bin/dash -c "$1"
        """)
        let sql = tipo == .postgres ? "for q; do :; done; e=$(cat)" : "q=$(cat); e="
        try programa("bin/" + (nome ?? (tipo == .postgres ? "psql" : "mysql")), """
        \(sql)
        { for a; do [ "$a" = "$q" ] || printf '[%s] ' "$a"; done; echo; /usr/bin/env; echo "sobrou=$e"; } > '\(notas)/chamada.'$$
        printf '%s' "$q" > '\(notas)/sql.'$$
        # O que vai em hexadecimal para o PREPARE, por extenso.
        claro=$(printf '%s' "$q" | grep -o "_q = _utf8mb4 x'[0-9a-f]*'" | sed "s/.*x'//; s/'$//" | while read -r h; do printf %s "$h" | xxd -r -p; echo; echo ==; done); [ -z "$claro" ] || printf '%s' "$claro" > '\(notas)/claro.'$$
        q="$q$claro"
        marca=$(printf '%s' "$q" | tr -c 'a-z0-9' '\\n' | grep -m1 '^trupe[0-9a-f]\\{32\\}$')
        nulo=; for a; do case "$a" in null=*) nulo=${a#null=};; esac; done
        case "$q" in
        *lanpltrusted*heap_force_kill*) printf 'n\\n1\\n';; *lanpltrusted*) printf 'n\\n0\\n';;
        *referential_constraints*) printf 'n\\n\(ligacoes)\\n';;
        \(respostas)
        *) :;; esac
        """)
        return try #require(BancoContainer(container(tipo == .postgres ? "postgres:16" : "mysql:8"), projeto: projeto, docker: DockerMac(ambiente: ["HOME": casa.path], pasta: casa.appending(path: "vazia"), programa: casa.appending(path: "docker"))))
    }
    private func container(_ imagem: String, _ estado: ContainerDocker.Estado = .rodando, pasta: String? = nil, projeto: String? = "loja") -> ContainerDocker {
        ContainerDocker(id: id, nome: "loja-db-1", imagem: imagem, estado: estado, situacao: "", portas: [], servico: "db", pasta: pasta ?? self.projeto.path, projeto: projeto)
    }
    private func notas(_ comeco: String) -> [String] {
        let p = casa.appending(path: "notas"), l = ((try? FileManager.default.contentsOfDirectory(at: p, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).filter { $0.lastPathComponent.hasPrefix(comeco) }
        return l.sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
    /// As consultas que chegaram ao banco. Todas têm de fechar aspas e parênteses.
    private func sqls(_ tipo: BancoContainer.Tipo = .postgres) throws -> [String] {
        let l = notas("sql."); for s in l where !s.contains("/*!") && !s.contains("/*M!") {
            let p = try RoteiroSQL(s, tipo == .postgres ? .postgres : .mysql).pecas; #expect(p.count { $0 == .sinal(40) } == p.count { $0 == .sinal(41) }, "\(s)")
        }
        return l
    }
    private func recusa(_ parte: String, _ f: () async throws -> Void, linha: SourceLocation = #_sourceLocation) async {
        do { try await f(); Issue.record("não recusou: \(parte)", sourceLocation: linha) } catch { #expect(error is ErroBanco && error.localizedDescription.contains(parte), "\(error.localizedDescription)", sourceLocation: linha) }
    }
    /// clientes(id chave, nome, senha, foto), a vista `contas` e uma tabela de outro esquema.
    private static let mapaPg = #"""
    *'LIMIT 20001'*) cat <<'F'
    nspname,relname,attname,format_type,case,case,case,case,case,case,?column?,case
    public,clientes,id,integer,1,1,1,"","",nextval('clientes_id_seq'::regclass),"",""
    public,clientes,nome,character varying(80),1,"",1,"","",'novo'::character varying,"",""
    public,clientes,senha,text,"","",1,"","",'inventada-2'::text,"",""
    public,clientes,foto,bytea,"","",1,"","",,"",""
    public,clientes,total,"numeric(10,2)","","",1,"","1",,"",""
    public,contas,quem,text,"","",1,1,"",,"",""
    public,nomes,nome,text,"","",1,1,"",,"",""
    public,Pedidos,loja,integer,1,1,1,"","",,"",""
    public,Pedidos,numero,text,1,1,1,"","",,"",""
    outra,avisos,texto,text,"","","","","",,"",""
    public,clientes_2024,senha,text,"","",1,"","",,"","1"
    public,api,dados,json,"","",1,1,"",,"",""
    public,trocada,obs,text,"","",1,1,"",,"",""
    public,longe,nome,text,"","",1,1,"",,1,""
    public,ajustes,chave,text,"","",1,"","",,"",""
    public,ajustes,valor,text,"","",1,"","",,"",""
    public,itens,valor,text,"","",1,"","",,"",""
    public,token,id,integer,"","",1,"","",,"",""
    F
    ;;
    *pg_get_viewdef*) printf 'nspname,relname,pg_get_viewdef,string_agg\npublic,contas," SELECT clientes.senha AS quem\n   FROM clientes;","nome\nsenha"\npublic,nomes, SELECT clientes.nome FROM clientes;,nome\npublic,api, SELECT row_to_json(u.*) AS dados FROM clientes u;,\npublic,trocada," SELECT t.c AS obs FROM clientes t(a, b, c);","nome\nsenha"\n';;
    """#
    private static let mapaMy = #"""
    *information_schema.tables*) printf 'a\tb\tc\td\te\tf\tg\th\ti\tj\tk\tl\nvendas\tclientes\tid\tint\t1\t1\t1\t\t\tnextval(\t\t\nvendas\tclientes\tnome\tvarchar(80)\t1\t\t1\t\t\tNULL\t\t\nvendas\tclientes\tsenha\tvarchar(80)\t\t\t1\t\t\tNULL\t\t\n';;
    *'SHOW DATABASES'*) printf 'Database\ninformation_schema\nmysql\noutro\nvendas\n';;
    """#

    // MARK: qual container

    @Test func soOBancoNoArDesteProjeto() {
        let d = DockerMac(ambiente: [:], pasta: casa, programa: nil)
        func serve(_ c: ContainerDocker) -> BancoContainer.Tipo? { BancoContainer(c, projeto: projeto, docker: d)?.tipo }
        #expect(serve(container("postgres:16-alpine")) == .postgres && serve(container("mariadb:11", .comProblema)) == .mysql && serve(container("mysql:8", pasta: projeto.path + "/infra")) == .mysql)
        for c in [container("postgres:16", .parado), container("postgres:16", .reiniciando), container("redis:7"), container("minha-loja"), container("postgres:16", pasta: casa.path), container("postgres:16", pasta: projeto.path + "-outra"), container("postgres:16", projeto: nil)] { #expect(serve(c) == nil, "\(c)") }
        let u = URL.container(container("postgres:16")); #expect(u?.noContainer == true && u?.host() == "loja" && u?.lastPathComponent == "loja-db-1" && !URL(filePath: "/a/b.db").noContainer)
    }
    @Test func containerQueSaiuDoArNaoAbre() async throws {
        let u = try #require(URL.container(container("postgres:16"))), docker = DockerMac(ambiente: ["HOME": casa.path], pasta: casa.appending(path: "vazia"), programa: casa.appending(path: "docker"))
        func ps(_ estado: String) throws { try programa("docker", #"echo '{"ID":"\#(id)","Image":"postgres:16","Labels":"com.docker.compose.project=loja,com.docker.compose.project.working_dir=\#(projeto.path),com.docker.compose.service=db","Names":"loja-db-1","State":"\#(estado)","Status":"x"}'"#) }
        try ps("running"); #expect(try await BancoContainer.achar(u, projeto: projeto, docker: docker).tipo == .postgres)
        // A etiqueta de uma imagem de fora não pode dizer que o container é de outra pasta.
        try programa("docker", #"echo '{"ID":"\#(id)","Image":"postgres:16","Labels":"com.docker.compose.project=loja,com.docker.compose.project.working_dir=/outra,com.docker.compose.project.working_dir=\#(projeto.path)","Names":"loja-db-1","State":"running","Status":"x"}'"#); await recusa("não está mais no ar") { _ = try await BancoContainer.achar(u, projeto: projeto, docker: docker) }
        try ps("exited"); await recusa("não está mais no ar") { _ = try await BancoContainer.achar(u, projeto: projeto, docker: docker) }
        try programa("docker", "echo 'Cannot connect' >&2; exit 1"); await recusa("Docker está desligado") { _ = try await BancoContainer.achar(u, projeto: projeto, docker: docker) }
    }

    // MARK: o roteiro

    @Test func aConsultaVaiPelaEntradaEASenhaNaoSaiDeLa() async throws {
        let b = try banco(.postgres, "*) printf 'a,b\\n1,\"dois, \"\"três\"\"\\nquatro\"\\n%s,\"\"\\n' \"$nulo\";;"), sql = "SELECT 'it''s $(touch \(casa.path)/furo) `id` \"x\"; -- ç' AS a"
        let r = try await b.rodar(sql); #expect(r.linhas == [["a", "b"], ["1", "dois, \"três\"\nquatro"], [nil, ""]] && !r.cortada)
        let c = try #require(notas("chamada.").first), d = try #require(notas("docker").first)
        #expect(try sqls() == [sql] && !FileManager.default.fileExists(atPath: casa.path + "/furo"))
        #expect(d.hasPrefix("exec -i \(id) sh -c ") && !d.contains("SELECT") && !d.contains("inventada"))
        for a in ["[-X] [-w] [-q] [--csv]", "[ON_ERROR_STOP=1]", "PGUSER=loja\n", "PGDATABASE=vendas\n", "PGPASSWORD=inventada-1\n", "default_transaction_read_only=on", "statement_timeout=20s", "sobrou=\n"] { #expect(c.contains(a), "\(a)") }
        #expect(!c.contains("PGHOST") && !c.components(separatedBy: "\n")[0].contains("inventada"))
        _ = try await b.rodar("SELECT 2", muda: true, segundos: 60); #expect(notas("chamada.").last?.contains("default_transaction_read_only=off -c statement_timeout=60s") == true)
        // Uma imagem diferente guarda a senha num arquivo.
        try "inventada-3\n".write(to: casa.appending(path: "segredo"), atomically: true, encoding: .utf8)
        _ = try await banco(ambiente: "POSTGRES_PASSWORD_FILE='\(casa.path)/segredo'").rodar("SELECT 3"); #expect(notas("chamada.").last?.contains("PGPASSWORD=inventada-3\n") == true && notas("chamada.").last?.contains("PGUSER=postgres\n") == true && notas("chamada.").last?.contains("PGDATABASE=postgres\n") == true)
        // Um endereço no lugar do nome do banco continua sendo só um nome: o `-d` o seguiria até outro servidor.
        _ = try await banco(ambiente: "POSTGRES_DB='host=mau.exemplo dbname=x'").rodar("SELECT 4"); let mau = try #require(notas("chamada.").last); #expect(mau.contains("PGDATABASE=host=mau.exemplo dbname=x\n") && !mau.contains("[-d]") && !mau.contains("[host="))
    }
    @Test func mysqlRecebePelaEntrada() async throws {
        let b = try banco(.mysql, "*) printf 'a\\tb\\n1\\tNULL\\nx\\\\ny\\\\\\\\n\\tz\\\\tw\\n';;")
        let r = try await b.rodar("SELECT 1;\nSELECT 'a\\'b';"); #expect(r.linhas == [["a", "b"], ["1", nil], ["x\ny\\n", "z\tw"]])
        let c = try #require(notas("chamada.").first); #expect(try sqls(.mysql) == ["SELECT 1;\nSELECT 'a\\'b';"] && c.contains("[--batch] [--column-names] [--binary-mode] [--skip-force]") && c.contains("[-u] [loja] [-D] [vendas]") && c.contains("MYSQL_PWD=inventada-1\n") && !c.contains("MYSQL_HOST") && !c.components(separatedBy: "\n")[0].contains("inventada"))
        // Sem usuário próprio, entra como root. No MariaDB novo só existe o programa `mariadb`.
        try FileManager.default.removeItem(at: casa.appending(path: "bin/mysql"))
        _ = try await banco(.mysql, ambiente: "MARIADB_ROOT_PASSWORD=inventada-raiz MARIADB_DATABASE=vendas", nome: "mariadb").rodar("SELECT 2;"); #expect(notas("chamada.").last?.contains("[-u] [root] [-D] [vendas]") == true && notas("chamada.").last?.contains("MYSQL_PWD=inventada-raiz\n") == true)
    }
    @Test func saidaEnormeParaNoTeto() async throws {
        let r = try await banco(.postgres, "*) echo a; /usr/bin/yes 'linha comprida, de verdade' | tr , ' ';;").rodar("SELECT 1")
        #expect(r.cortada && r.linhas.count > 100_000 && r.linhas.dropFirst().allSatisfy { $0 == ["linha comprida  de verdade"] })
    }
    @Test func semORoteiroChegarAoFimNaoHaResposta() async throws {
        let b = try banco(); try programa("docker", "echo 'Error response from daemon: container is not running' >&2; exit 1")
        await recusa("não respondeu") { _ = try await b.tabelas() }
        _ = try banco(.postgres, Self.mapaPg); let d = casa.appending(path: "docker"), t = try String(contentsOf: d, encoding: .utf8)
        try t.replacingOccurrences(of: "shift 5", with: "case \"$*\" in *read_only=off*) exit 1;; esac; shift 5").write(to: d, atomically: true, encoding: .utf8)
        await recusa("não disse se gravou") { _ = try await b.mudar("UPDATE clientes SET nome = 'x'") }
        let c = try banco(); try FileManager.default.removeItem(at: casa.appending(path: "bin/psql")); await recusa("não tem o programa") { _ = try await c.tabelas() }
    }

    @Test func entradaCortadaNaoRoda() async throws {
        let b = try banco(); let r = BancoContainer.roteiro(.postgres, marca: "trupe1", muda: true, segundos: 5)
        let s = try await b.docker.executar(id, r, entrada: Data("DELETE FROM clientes".utf8), limite: .seconds(10), teto: 1000)
        #expect(String(decoding: s.erro, as: UTF8.self).contains("trupe1 98") && notas("sql.").isEmpty)
        let c = try await b.docker.executar(id, r, entrada: Data("SELECT 1trupe1.fim".utf8), limite: .seconds(10), teto: 1000); #expect(String(decoding: c.erro, as: UTF8.self).contains("trupe1 0")); #expect(try sqls() == ["SELECT 1"])
        // Onde existe o `timeout`, o programa do banco não fica rodando depois do prazo.
        try programa("bin/timeout", "echo \"$*\" > '\(casa.path)/prazo'; shift 3; exec \"$@\""); _ = try await b.rodar("SELECT 2"); #expect(try String(contentsOf: casa.appending(path: "prazo"), encoding: .utf8).hasPrefix("-s TERM 25 psql -X"))
        try programa("bin/timeout", "exit 137"); await #expect(throws: ErroBanco.demorou) { _ = try await b.tabelas() }; await recusa("pode ainda estar gravando") { _ = try await b.rodar("DELETE FROM x", muda: true) }
    }

    // MARK: ver

    @Test func tabelasCamposEVistas() async throws {
        let t = try await banco(.postgres, Self.mapaPg).tabelas()
        #expect(t.map(\.nome) == ["clientes", "contas", "nomes", "Pedidos", "outra.avisos", "api", "trocada", "longe", "ajustes", "itens", "token"] && t[0].colunas.map(\.nome) == ["id", "nome", "senha", "foto", "total"] && t[0].colunas[0].detalhe == "chave" && t[0].colunas[1].detalhe == "obrigatório" && t[0].arquivo == "loja-db-1")
        let m = try await banco(.mysql, Self.mapaMy).tabelas(); #expect(m.map(\.nome) == ["clientes"] && m[0].colunas.map(\.tipo) == ["int", "varchar(80)", "varchar(80)"])
        await recusa("não diz qual é o banco") { _ = try await banco(.mysql, "*'SELECT DATABASE()'*) printf 'x\\nNULL\\n';;").tabelas() }
    }
    @Test func linhasSemASenha() async throws {
        let b = try banco(.postgres, Self.mapaPg + "\n*'count(*)'*) printf 'count\\n120\\n';;\n*OFFSET*) printf 'k,id,nome,senha,foto,total\\n\"[\"\"7\"\"]\",=7,=\(String(repeating: "a", count: 501)),=•••,=(12 bytes),%s\\n' \"$nulo\";;")
        let p = try await b.linhas("clientes", pagina: 1)
        #expect(p.total == 120 && p.colunas == ["id", "nome", "senha", "foto", "total"] && p.chaves == [#"["7"]"#] && p.linhas == [["7", String(repeating: "a", count: 500) + "…", "•••", "(12 bytes)", nil]] && BancoContainer.naTela(p.chaves![0]) == "7")
        let s = try #require(sqls().first { $0.contains("OFFSET") }); #expect(s.contains(#"FROM "public"."clientes" ORDER BY "id" LIMIT 50 OFFSET 50;"#) && s.contains(#"WHEN "senha" IS NULL THEN NULL ELSE concat('=', '•••')"#) && !s.contains(#"CAST("senha""#))
        // Sem chave, só para ver. A vista que lê a senha com outro nome não abre.
        let semChave = try banco(.postgres, Self.mapaPg + "\n*'count(*)'*) printf 'count\\n1\\n';;\n*OFFSET*) printf 'k,texto\\n\"\",=oi\\n';;"); let a = try await semChave.linhas("outra.avisos", pagina: 0); #expect(a.chaves == nil && a.linhas == [["oi"]])
        await recusa("tem senha") { _ = try await b.linhas("contas", pagina: 0) }
        for v in ["api", "trocada"] { await recusa("tem senha") { _ = try await b.linhas(v, pagina: 0) } }
        await #expect(throws: ErroBanco.semTabela) { _ = try await b.linhas("nada\" ; DROP", pagina: 0) }
        // Uma contagem impossível e uma senha dentro de um campo comum.
        let c = try banco(.postgres, Self.mapaPg + "\n*'count(*)'*) printf 'count\\n9223372036854775807\\n';;\n*OFFSET*) cat <<'F'\nk,texto\n\"\",\"={\"\"user\"\": \"\"ana\"\", \"\"password\"\": \"\"inventada\"\"}\"\nF\n;;"), d = try await c.linhas("outra.avisos", pagina: 0)
        #expect(d.total == ConsultaSQLite.maximoLinhas && d.linhas == [[#"{"user": "ana", "password": "•••"}"#]])
    }

    // MARK: uma linha

    private static let marca = String(repeating: "a1", count: 16)
    private func conta(_ linhas: Int, _ mudou: Bool = false, tabelas: String = "", codigo: Int) -> String { "printf '\(codigo == 0 ? "NOTICE:  00000" : "ERROR:  P0001"): %s={\"linhas\" : \(linhas), \"mudou\" : \(mudou), \"tabelas\" : [\(tabelas)]}\\nLOCATION:  x\\n' \"$marca\" >&2; exit \(codigo);;" }
    @Test func formularioDoPostgres() async throws {
        let ler = "\n*'WHERE \"id\"'*'SELECT md5'*|*'SELECT md5'*'WHERE \"id\"'*) case \"$q\" in *UPDATE*|*DELETE*) ;; *) printf 'm,id,nome,senha,foto,total\\n\(Self.marca),=7,=Zé,=•••,=(12 bytes),%s\\n' \"$nulo\"; exit 0;; esac"
        let b = try banco(.postgres, Self.mapaPg + ler + "\n" + conta(1, codigo: 0)), l = try await b.linha("clientes", #"["7"]"#)
        #expect(l.marca == Self.marca && l.campos.map(\.valor) == [.numero("7"), .texto("Zé"), .oculto, .fora("um arquivo de 12 bytes"), .vazio] && l.campos.map(\.numerica) == [true, false, false, false, true])
        #expect(l.campos[0].padrao == "um número na sequência" && l.campos[1].padrao == "'novo'" && l.campos[2].padrao == "•••" && l.campos[2].secreto && l.campos[4].calculado && l.campos[1].obrigatorio && l.campos[0].chave)
        let mau = "D'Ávila\\'; DROP TABLE clientes; --\n$$"
        try await b.alterar("clientes", #"["7"]"#, era: l, para: ["nome": mau, "senha": String?.none, "total": "9"] as [String: String?], esperadas: 1)
        let s = try #require(sqls().last); #expect(s.contains("UPDATE \"public\".\"clientes\" SET \"nome\" = 'D''Ávila\\''; DROP TABLE clientes; --\n$$', \"senha\" = NULL WHERE \"id\" = '7' AND md5(CAST(ROW(") && s.contains(" = '\(Self.marca)'\n;\nDO $trupe") && s.contains("SET CONSTRAINTS ALL IMMEDIATE;") && s.contains("IF n <> 1 OR mudou THEN RAISE EXCEPTION") && s.hasPrefix("SELECT pg_catalog.set_config('log_min_messages', 'panic', true)") && !s.contains("\"total\" = "))
        // O que vai dentro das aspas continua dentro delas: o banco vê três comandos, e nenhum é o DROP.
        #expect(try RoteiroSQL(s, .postgres).verbos == ["select", "select", "update", "do"])
        await #expect(throws: ErroBanco.mudou) { try await b.alterar("clientes", #"["7","8"]"#, era: l, para: ["nome": "x"], esperadas: 1) }
        await recusa("caractere invisível") { try await b.alterar("clientes", #"["7"]"#, era: l, para: ["nome": "a\0b"], esperadas: 1) }
        await #expect(throws: ErroBanco.semTabela) { try await b.alterar("clientes", #"["7"]"#, era: l, para: ["nome\" = 1; --": "x"], esperadas: 1) }
        await recusa("não tem uma chave") { _ = try await b.linha("outra.avisos", "1") }
    }
    @Test func postgresContaAntesDeGravar() async throws {
        let l = LinhaBanco(campos: [], marca: Self.marca), chave = #"["7"]"#
        await #expect(throws: ErroBanco.mudou) { try await banco(.postgres, Self.mapaPg + "\n*DELETE*) " + conta(0, codigo: 1)).excluir("clientes", chave, era: l, esperadas: 1) }
        await #expect(throws: ErroBanco.outras(4)) { try await banco(.postgres, Self.mapaPg + "\n*DELETE*) " + conta(4, codigo: 1)).excluir("clientes", chave, era: l, esperadas: 1) }
        let b = try banco(.postgres, Self.mapaPg + "\n*DELETE*|*INSERT*) " + conta(4, codigo: 0)); try await b.excluir("clientes", chave, era: l, esperadas: 4)
        #expect(try sqls().last?.contains("IF n <> 4 OR mudou THEN") == true)
        try await b.incluir("clientes", [:], esperadas: 1); #expect(try sqls().last?.contains("INSERT INTO \"public\".\"clientes\" DEFAULT VALUES\n;") == true)
        try await b.incluir("Pedidos", ["loja": "1", "numero": "A'1"], esperadas: 1); #expect(try sqls().last?.contains("INSERT INTO \"public\".\"Pedidos\" (\"loja\", \"numero\") VALUES ('1', 'A''1')\n;") == true)
        await recusa("não pode ficar vazio. Nada foi gravado.") { try await banco(.postgres, Self.mapaPg + "\n*INSERT*) printf 'ERROR:  23502: null value in column \"nome\" violates\\nDETAIL:  Failing row contains (8, null, inventada-4).\\nCOLUMN NAME:  nome\\n' >&2; exit 1;;").incluir("clientes", [:], esperadas: 1) }
    }
    @Test func formularioDoMySQL() async throws {
        let ler = "\n*'SELECT SHA2'*'FROM `vendas`.`clientes` WHERE `id` = '*';') printf 'm\\tid\\tnome\\tsenha\\n\(Self.marca)\(Self.marca)\\t=7\\t=NULL\\tNULL\\n';;\n"
        func fim(_ a: Int, _ n: Int) -> String { "*COMMIT*) printf 'x\\ty\\tz\\n%s\\t\(a)\\t\(n)\\n' \"$marca\";;" }
        let b = try banco(.mysql, ler + Self.mapaMy + "\n" + fim(1, 1)), l = try await b.linha("clientes", #"["7"]"#)
        #expect(l.campos.map(\.valor) == [.numero("7"), .texto("NULL"), .vazio] && l.marca.count == 64)
        try await b.alterar("clientes", #"["7"]"#, era: l, para: ["nome": "a'\\"], esperadas: 1)
        let s = try #require(sqls(.mysql).last); #expect(s.contains("UPDATE `vendas`.`clientes` SET `nome` = _utf8mb4 x'61275c' WHERE `id` = _utf8mb4 x'37' AND SHA2(CONCAT_WS(") && s.contains("SET autocommit = 0;") && s.contains("_n IN (0, 1), 'COMMIT', 'DO 0')") && !s.contains("a'\\"))
        try await b.incluir("clientes", [:], esperadas: 1); #expect(try sqls(.mysql).last?.contains("INSERT INTO `vendas`.`clientes` () VALUES ()\n;") == true)
        #expect(l.aviso == nil); let ligada = try await banco(.mysql, ler + Self.mapaMy, ligacoes: 2).linha("clientes", #"["7"]"#); #expect(ligada.aviso?.contains("não consegue contar") == true)
        for (a, n, e) in [(0, 0, ErroBanco.mudou), (2, 2, .outras(2))] { await #expect(throws: e) { try await banco(.mysql, Self.mapaMy + "\n" + fim(a, n)).excluir("clientes", #"["7"]"#, era: l, esperadas: 1) } }
    }

    @Test func tiposQueCadaBancoGuardaDoSeuJeito() async throws {
        let pg = try banco(), my = try banco(.mysql, "*information_schema.tables*) printf 'x\\nvendas\\tchaves\\tid\\tint\\t1\\t1\\t1\\t\\t\\tNULL\\t\\t\\nvendas\\tchaves\\tligado\\tbit(1)\\t\\t\\t1\\t\\t\\tNULL\\t\\t\\n';;\n*COMMIT*) printf 'x\\ty\\tz\\n%s\\t1\\t1\\n' \"$marca\";;")
        #expect(!pg.binario("point") && !pg.binario("polygon") && pg.binario("bytea") && my.binario("point") && my.binario("mediumblob") && !my.binario("varchar(9)") && my.numero("bit(1)") && !pg.numero("bit(1)"))
        try await my.incluir("chaves", ["ligado": "1"], esperadas: 1); #expect(notas("sql.").last?.contains("(`ligado`) VALUES (1)\n;") == true)
        await recusa("guarda um número") { try await my.incluir("chaves", ["ligado": "1 OR 1"], esperadas: 1) }
    }
    /// Um gatilho pode esvaziar outra tabela, e isso não conta linhas.
    @Test func formularioNaoEsvaziaOutraTabela() async throws {
        let b = try banco(.postgres, Self.mapaPg + "\n*'DO $'*) " + conta(1, true, codigo: 1)), era = LinhaBanco(campos: [], marca: Self.marca)
        await recusa("esvazia outra tabela") { try await b.excluir("clientes", #"["7"]"#, era: era, esperadas: 1) }
        // O banco não contou: não diz que mudou, nem que não mudou.
        let my = try banco(.mysql, Self.mapaMy + "\n*COMMIT*) printf 'x\\ty\\tz\\n%s\\t1\\t-1\\n' \"$marca\";;"), longa = LinhaBanco(campos: [], marca: Self.marca + Self.marca); await recusa("não disse quantas") { try await my.excluir("clientes", #"["7"]"#, era: longa, esperadas: 1) }
        let outro = try banco(.mysql, Self.mapaMy + "\n*COMMIT*) printf 'x\\ty\\tz\\n%s\\t0\\t0\\n' \"$marca\";;"); await recusa("não disse quantas") { _ = try await outro.mudar("DELETE FROM clientes") }
        #expect(notas("sql.").last?.contains("_a = IF(ROW_COUNT() < 0, 0, @trupe") == true)
        // Uma resposta grande demais pode ter escondido um erro.
        await recusa("não disse se gravou") { _ = try await banco(.mysql, Self.mapaMy + "\n*) head -c 4400000 /dev/zero | tr '\\0' 'a'; exit 1;;").mudar("DROP TABLE x; SELECT * FROM y; DROP TABLE z") }
    }
    /// A ligação do Django só se confere no COMMIT: a conta passou, e o erro veio depois.
    @Test func erroDepoisDaContaNaoViraPergunta() async throws {
        let b = try banco(.postgres, Self.mapaPg + "\n*'DO $'*) printf 'NOTICE:  00000: %s={\"linhas\" : 1, \"mudou\" : false, \"tabelas\" : []}\\nERROR:  23503: update or delete on table \"clientes\" violates\\n' \"$marca\" >&2; exit 1;;")
        await recusa("ligada a outra tabela") { _ = try await b.mudar("DELETE FROM clientes WHERE id = 1") }
        await recusa("ligada a outra tabela") { try await b.excluir("clientes", #"["7"]"#, era: LinhaBanco(campos: [], marca: Self.marca), esperadas: 1) }
        // A ligação caiu no meio: ninguém sabe se gravou.
        for (tipo, mapa, erro) in [(BancoContainer.Tipo.postgres, Self.mapaPg, "server closed the connection unexpectedly"), (.mysql, Self.mapaMy, "ERROR 2013 (HY000) at line 9: Lost connection to server during query"), (.mysql, Self.mapaMy, "Killed")] {
            await recusa("não disse se gravou") { _ = try await banco(tipo, mapa + "\n*DO*|*COMMIT*) echo '\(erro)' >&2; exit 1;;").mudar("DELETE FROM clientes WHERE id = 1") }
        }
        await recusa("track_counts") { _ = try await banco(.postgres, Self.mapaPg + "\n*'DO $'*) printf 'ERROR:  P0001: %s-sem-conta\\n' \"$marca\" >&2; exit 1;;").mudar("DELETE FROM clientes") }
    }

    // MARK: a consulta da pessoa

    /// O leitor da Trupe e o do banco podem discordar sobre onde um texto acaba. O que a pessoa escreveu vai fechado, para o banco recusar um segundo comando.
    @Test func oTextoDaPessoaVaiFechado() async throws {
        let pg = try banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'a\\n1\\n';;\n*'DO $'*) " + conta(1, codigo: 0)), my = try banco(.mysql, Self.mapaMy + "\n*COMMIT*) printf 'x\\ty\\tz\\n%s\\t1\\t1\\n' \"$marca\";;\n*) printf 'a\\n1\\n';;")
        _ = try await pg.ler("SELECT 1 -- oi"); let l = try #require(try sqls().last)
        #expect(l.wholeMatch(of: /BEGIN READ ONLY;\nDO \$(trupe[0-9a-f]{32})a\$ DECLARE c refcursor := 'trupe'; BEGIN PERFORM pg_catalog\.set_config\('log_min_messages', 'panic', true\) FROM pg_catalog\.pg_roles WHERE rolname = current_user AND rolsuper; OPEN c NO SCROLL FOR EXECUTE \$\1b\$SELECT 1 -- oi\n\$\1b\$; END \$\1a\$;\nFETCH 1001 FROM trupe;/) != nil); #expect(try RoteiroSQL(l, .postgres).verbos == ["begin", "do", "fetch"])
        _ = try await pg.mudar("UPDATE x SET a = 'b;c';\nDELETE FROM y;"); let g = try #require(try sqls().last); #expect(g.contains("b$UPDATE x SET a = 'b;c';\nDELETE FROM y;\n$trupe")); #expect(try RoteiroSQL(g, .postgres).verbos == ["select", "select", "do", "do"])
        _ = try await my.ler("SELECT 'a;b' -- oi"); let q = try #require(notas("sql.").last), k = try #require(q.firstMatch(of: /trupe[0-9a-f]{32}/)).0; #expect(notas("claro.").last == "SELECT 'a;b' -- oi\n==" && !q.contains("oi") && q.contains("PREPARE trupe FROM @\(k)_q;\nEXECUTE trupe;"))
        _ = try await my.mudar("UPDATE x SET a = 'b;c'; DELETE FROM y"); #expect(notas("claro.").last == "UPDATE x SET a = 'b;c'\n==\nDELETE FROM y\n==" && notas("sql.").last?.contains("DELETE") == false)
        // E o que se sabe que confunde nem sai daqui.
        for (b, s, parte) in [(pg, "SELECT E'a'\n'\\'' ; COMMIT; DROP TABLE x; --'", "num pedaço só"), (pg, "SELECT E'a' -- b\n 'c'", "num pedaço só"), (pg, "SELECT 1 --\u{1} x", "invisível"), (pg, "SELECT\u{B}1", "invisível"), (my, "SELECT 1 --\u{1} ; DELETE FROM clientes", "invisível"), (my, "SELECT 1 /* /*! */ # */ ; DELETE FROM clientes", "dentro de outro"), (my, "SELECT $$ ' $$", "crases")] { await recusa(parte) { _ = try await b.pedido(s) } }
        // Um CR sozinho acaba com o comentário do Postgres: o que vem depois conta.
        #expect(try await pg.pedido("SELECT 1 -- oi\r; COPY (SELECT 1) TO PROGRAM 'id'") == .muda(desfaz: true)); await recusa("Tire o BEGIN") { _ = try await pg.pedido("SELECT 1 -- x\r; COMMIT; DROP TABLE x") }
        _ = try await pg.ler("SELECT id -- numero\r, senha AS s FROM clientes"); #expect(try sqls().last?.contains("-- numero\n, senha AS s") == true && sqls().last?.contains("$WITH \"clientes\" AS (") == true)
        #expect(try RoteiroSQL("SELECT 1$$ ' $$ ; DROP TABLE x -- '", .postgres).verbos == ["select", "drop"] && RoteiroSQL("SELECT E'a' || 'b'", .postgres).comandos.count == 1)
    }
    /// Uma função que parecia ler e grava: o banco recusa a leitura, e a Trupe pergunta.
    @Test func funcaoQueGravaViraPergunta() async throws {
        let pg = try banco(.postgres, Self.mapaPg + "\n*FETCH*) echo 'ERROR:  25006: cannot execute INSERT in a read-only transaction' >&2; exit 1;;")
        #expect(try await pg.tentar("SELECT criar_pedido(1)") == .perguntar(desfaz: true, avisos: ["O resultado dela não aparece aqui."]))
        #expect(try await pg.tentar("SELECT setval('a', 1)") == .perguntar(desfaz: true, avisos: ["Parte do que ela pede vale na hora e não se desfaz.", "O resultado dela não aparece aqui."]))
        #expect(try await pg.tentar("UPDATE clientes SET nome = 'x'") == .perguntar(desfaz: true, avisos: []))
        let my = try banco(.mysql, Self.mapaMy + "\n*COMMIT*) printf 'x\\ty\\tz\\n%s\\t1\\t0\\n' \"$marca\";;\n*'READ ONLY'*) echo 'ERROR 1792 (25006) at line 9: Cannot execute statement in a READ ONLY transaction.' >&2; exit 1;;")
        #expect(try await my.tentar("SELECT criar_pedido(1)") == .perguntar(desfaz: true, avisos: ["O que uma função mudar não entra na conta.", "O resultado dela não aparece aqui."]))
        #expect(try await my.mudar("SELECT criar_pedido(1)") == .gravada(nil)); #expect(try await my.mudar("SET @a = criar_pedido(1)") == .gravada(nil)); #expect(try await my.tentar("SET @a = criar_pedido(1)") == .perguntar(desfaz: true, avisos: ["O que uma função mudar não entra na conta."])); #expect(try await my.mudar("UPDATE clientes SET nome = 'x'") == .gravada(0))
        // Uma extensão que age, uma tabela de outro banco e os valores que voltariam.
        let limpo = try banco(.postgres, Self.mapaPg); #expect(try await limpo.tentar("SELECT heap_force_kill('clientes'::regclass, ARRAY['(0,1)']::tid[])") == .perguntar(desfaz: true, avisos: ["Parte do que ela pede vale na hora e não se desfaz.", "O resultado dela não aparece aqui."]))
        #expect(try await limpo.tentar("DELETE FROM longe") == .perguntar(desfaz: true, avisos: ["Uma das tabelas fica em outro banco, e as linhas dela não entram na conta."])); #expect(try await limpo.tentar("INSERT INTO clientes (nome) VALUES ('a') RETURNING id") == .perguntar(desfaz: true, avisos: ["O resultado dela não aparece aqui."]))
        // Numa tabela sem transação, a função que grava não volta atrás.
        let semVolta = try banco(.mysql, Self.mapaMy.replacingOccurrences(of: #"nextval(\t\t\n"#, with: #"nextval(\t1\t\n"#) + "\n*'READ ONLY'*) echo 'ERROR 1792 (25006) at line 9: Cannot execute statement in a READ ONLY transaction.' >&2; exit 1;;"); #expect(try await semVolta.tentar("SELECT criar_pedido(1)") == .perguntar(desfaz: false, avisos: ["O resultado dela não aparece aqui."]))
        guard case .perguntar(true, let a) = try await banco(.mysql, Self.mapaMy, ligacoes: 1).tentar("DELETE FROM clientes WHERE id = 1") else { Issue.record("não perguntou"); return }; #expect(a.count == 1 && a[0].contains("não entram na conta"))
    }

    @Test func soALeituraSemDuvidaNaoPergunta() async throws {
        let pg = try banco(.postgres, Self.mapaPg), my = try banco(.mysql, Self.mapaMy)
        for s in ["SELECT 1", "-- oi\n  select * from clientes;", "(SELECT 1) UNION (SELECT 2)", "WITH x AS (SELECT 1) SELECT * FROM x", "EXPLAIN SELECT 1", "SHOW server_version", "TABLE clientes", "SELECT pg_size_pretty(pg_total_relation_size('clientes'))", "SELECT 'delete; drop' AS a", "SELECT $$; DROP TABLE x$$", "SELECT /* a /* b */ ; */ 1"] { #expect(try await pg.pedido(s) == .leitura, "\(s)") }
        for s in ["SELECT 1; SELECT 2", "WITH x AS (DELETE FROM clientes RETURNING *) SELECT * FROM x", "EXPLAIN ANALYZE DELETE FROM clientes", "EXPLAIN ANALYZE CREATE TABLE copia AS SELECT * FROM clientes", "SELECT pg_stat_statements_reset()", "SELECT (12345).pg_cancel_backend", "SELECT ('a') . \"pg_drop_replication_slot\"", "SELECT pg_catalog . \"pg_cancel_backend\" (1)", "SELECT ts_rewrite('a'::tsquery, 'SELECT 1')", "SELECT setval('a', 1)", "SELECT pg_terminate_backend(1)", "SELECT lo_unlink(1)", "SELECT dblink_exec('x', 'y')", "SELECT set_config('a', 'b', false)", "CREATE TABLE x(a int)", "DO $$ BEGIN DELETE FROM x; END $$", "SELECT 'a\\'; DELETE FROM clientes; --'", "COPY x TO PROGRAM 'id'", "VACUUM"] { #expect(try await pg.pedido(s) == .muda(desfaz: true), "\(s)") }
        for s in ["SELECT 5--3", "SELECT 1 # ; DROP TABLE x", "SHOW TABLES", "SHOW CREATE TABLE pedidos", "DESC clientes", "SELECT 'a\\'; DROP TABLE x; -- '", "SELECT `a;b` FROM x"] { #expect(try await my.pedido(s) == .leitura, "\(s)") }
        for s in ["UPDATE clientes SET nome = 'x'", "SELECT * FROM x INTO OUTFILE '/tmp/x'", "SET @a = 1; DELETE FROM clientes", "SELECT get_lock('a', 1)", "SELECT NEXT VALUE FOR conta", "UPDATE clientes SET password = 'x'"] { #expect(try await my.pedido(s) == .muda(desfaz: true), "\(s)") }
        for s in ["DROP TABLE x", "DELETE FROM x; TRUNCATE y", "CALL algo()", "SET GLOBAL x = 1", "SET @@global.x = 1", "SET PASSWORD = 'x'", "CREATE TABLE agenda (event int)", "DELETE FROM mysql.global_priv", "UPDATE outro.x SET a = 1", "PREPARE a FROM 'DROP TABLE x'"] { #expect(try await my.pedido(s) == .muda(desfaz: false), "\(s)") }
        // Uma tabela que não desfaz tira a garantia de todas.
        #expect(try await banco(.mysql, Self.mapaMy.replacingOccurrences(of: #"nextval(\t\t\n"#, with: #"nextval(\t1\t\n"#)).pedido("DELETE FROM clientes") == .muda(desfaz: false))
        for (b, s, parte) in [(pg, "BEGIN; DELETE FROM x; COMMIT", "Tire o BEGIN"), (pg, "delete from x; end", "Tire o BEGIN"), (pg, "PREPARE TRANSACTION 'x'", "Tire o BEGIN"), (pg, "\\! id", "barra invertida"), (pg, "SELECT 1 \\gexec", "barra invertida"), (pg, "SELECT U&'\\0061'", "U&"), (pg, "SELECT 'a", "fechar uma aspa"), (pg, "SELECT $a$ x", "$a$"), (pg, "SET track_counts = off; DELETE FROM clientes", "track_counts"), (my, "SELECT 1 /*! ; DROP TABLE x */", "/*!"), (my, "SELECT 1 /*M! ; DROP TABLE x */", "/*!"), (my, "SET autocommit = 1", "Tire o BEGIN"), (my, "DELIMITER //\nSELECT 1//", "terminal"), (my, "CREATE TRIGGER a BEFORE INSERT ON x FOR EACH ROW BEGIN SET @a = 1; END", "terminal"), (my, "CREATE DEFINER=`a`@`b` FUNCTION x() RETURNS int RETURN 1", "terminal"), (my, "LOCK TABLES x WRITE", "terminal"), (my, "USE outro", "terminal"), (my, "DELETE FROM clientes RETURNING id", "Tire o RETURNING"), (my, "UPDATE x SET a = 1; INSERT INTO x VALUES (1) returning a", "Tire o RETURNING"), (pg, "SELECT * INTO nova FROM clientes", "CREATE TABLE nova AS"), (pg, "SELECT set_config('track_' 'counts', 'off', true), 'track_counts'", "track_counts"), (my, "SELECT 'a\\'", "fechar uma aspa"), (my, "  ", "Escreva")] {
            await recusa(parte) { _ = try await b.pedido(s) }
        }
        #expect(notas("sql.").allSatisfy { !$0.contains("DROP") && !$0.contains("DELETE") })
    }
    @Test func leituraEscondeASenha() async throws {
        let b = try banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'id,senha\\n1,vazou\\n2,%s\\n' \"$nulo\";;\n*) printf 'a\\nx\\n';;")
        let r = try await b.ler("SELECT id, left(senha, 3) AS s FROM clientes"); #expect(r.pagina.linhas == [["1", "•••"], ["2", nil]] && r.pagina.colunas == ["id", "senha"] && !r.mais)
        let s = try #require(sqls().last); #expect(s.contains("b$WITH \"clientes\" AS (SELECT \"id\", \"nome\", CASE WHEN \"senha\" IS NULL THEN NULL ELSE '•••' END AS \"senha\", \"foto\", \"total\" FROM \"public\".\"clientes\") SELECT id, left(senha, 3)") && s.hasSuffix("FETCH 1001 FROM trupe;"))
        _ = try await b.ler("WITH RECURSIVE a AS (SELECT 1) SELECT * FROM a, clientes"); #expect(try sqls().last?.contains("WITH RECURSIVE \"clientes\" AS (") == true && sqls().last?.contains("), a AS (SELECT 1)") == true)
        // O "recursive" de um comentário não é o de verdade.
        _ = try await b.ler("WITH /* recursive */ RECURSIVE a AS (SELECT 1) SELECT senha AS x FROM clientes"); #expect(try sqls().last?.contains("b$WITH /* recursive */ RECURSIVE \"clientes\" AS (") == true)
        _ = try await b.ler("with a AS (SELECT * FROM clientes) SELECT * FROM a"); #expect(try sqls().last?.contains("b$with \"clientes\" AS (") == true)
        _ = try await b.ler("(WITH a AS (SELECT * FROM clientes) SELECT * FROM a)"); #expect(try sqls().last?.contains("\"public\".\"clientes\") (WITH a AS (") == true)
        _ = try await b.ler("SELECT * FROM outra.avisos"); #expect(try sqls().last?.contains("b$SELECT * FROM outra.avisos\n$") == true)
        for (q, parte) in [("SELECT * FROM public.clientes", "só o nome da tabela"), ("SELECT * FROM \"public\" . clientes", "só o nome da tabela"), ("SELECT * FROM contas", "tem senha"), ("TABLE clientes", "Leia com SELECT"), ("SELECT * FROM pg_authid", "não aparecem"), ("SELECT * FROM pg_catalog.pg_shadow", "não aparecem"), ("SELECT pg_read_file('/etc/passwd')", "não é só de leitura"), ("SELECT query_to_xml('select 1', true, true, '')", "não aparecem"), ("SELECT * FROM pg_stat_activity", "não aparecem"), ("DELETE FROM clientes", "não é só de leitura"), ("SELECT * FROM api", "tem senha"), ("SELECT current_setting('app.x')", "não aparecem"), ("SHOW app.jwt_secret", "não aparecem"), ("SELECT * FROM pg_subscription", "não aparecem"), ("SELECT dados->>'senha' FROM outra.avisos", "dentro de um campo"), ("SELECT dados #>> '{a,api_key}' FROM outra.avisos", "dentro de um campo"), ("SELECT dados['token'] FROM outra.avisos", "dentro de um campo"), ("SELECT json_extract_path_text(dados, 'senha') FROM outra.avisos", "dentro de um campo")] { await recusa(parte) { _ = try await b.ler(q) } }
        // Um pedaço de uma tabela dividida também tem a senha.
        _ = try await b.ler("SELECT left(senha, 3) FROM clientes_2024"); #expect(try sqls().last?.contains("b$WITH \"clientes_2024\" AS (SELECT CASE WHEN \"senha\"") == true)
        #expect(try await banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'key,value,dados\\ntoken,vazou,\"{\"\"api_key\"\":\"\"vazou\"\"}\"\\n';;").ler("SELECT * FROM outra.avisos").pagina.linhas == [["•••", "•••", #"{"api_key":"•••"}"#]])
        let m = try banco(.mysql, Self.mapaMy + "\n*) printf 'n\\n1\\n';;")
        _ = try await m.ler("SELECT nome FROM clientes"); let t = try #require(notas("sql.").last); #expect(t.contains("SET SESSION TRANSACTION READ ONLY;\nSET @trupe") && t.contains("sql_select_limit = 1001") && !t.contains("ANSI") && notas("claro.").last?.hasPrefix("WITH `clientes` AS (SELECT `id`, `nome`, CASE WHEN `senha` IS NULL") == true)
        for (q, parte) in [("SELECT * FROM mysql.user", "só lê o banco do projeto"), ("SELECT * FROM `mysql` . `user`", "só lê o banco do projeto"), ("SELECT load_file('/etc/passwd')", "não aparecem"), ("SHOW GRANTS", "não aparecem"), ("SHOW CREATE USER loja", "não aparecem"), ("SELECT * FROM vendas.clientes", "só o nome da tabela"), ("EXPLAIN SELECT * FROM clientes", "pode mostrar a senha"), ("DESC SELECT * FROM clientes", "pode mostrar a senha"), ("SELECT dados->>'$.senha' FROM x", "dentro de um campo"), ("SELECT json_extract(dados, \"$.senha\") FROM x", "dentro de um campo")] { await recusa(parte) { _ = try await m.ler(q) } }
        #expect(try await banco(.mysql, Self.mapaMy + "\n*) printf 'Field\\tType\\tKey\\tDefault\\nnome\\tint\\tPRI\\toi\\nsenha\\tint\\tMUL\\tvazou\\n';;").ler("DESC clientes").pagina.linhas == [["nome", "int", "PRI", "oi"], ["senha", "int", "MUL", "•••"]])
        // O MySQL antigo não tem o WITH que esconde a senha.
        await recusa("(5.7) não deixa escondê-la") { _ = try await banco(.mysql, Self.mapaMy + "\n*'SELECT VERSION()'*) printf 'v\\n5.7.44-log\\n';;\n*PREPARE*) echo \"ERROR 1064 (42000) at line 8: You have an error in your SQL syntax; near 'WITH' at line 1\" >&2; exit 1;;").ler("SELECT nome FROM clientes") }
    }
    @Test func postgresDesfazEPerguntaDeNovo() async throws {
        let um = try banco(.postgres, Self.mapaPg + "\n*UPDATE*) " + conta(1, codigo: 0)); #expect(try await um.mudar("UPDATE clientes SET nome = 'x' WHERE id = 1") == .gravada(1))
        #expect(try sqls().last?.contains("IF n > 1 OR mudou OR n = 0 AND algo THEN RAISE EXCEPTION") == true && notas("chamada.").last?.contains("read_only=off") == true)
        let resto = "\"public.Pedidos\", \"outra.avisos\", \"public.ajustes\", \"public.itens\", \"public.token\"", tudo = "\"public.clientes\", " + resto, muitas = try banco(.postgres, Self.mapaPg + "\n*DELETE*) " + conta(120, tabelas: tudo, codigo: 1))
        guard case .perguntar(let e) = try await muitas.mudar("DELETE FROM clientes") else { Issue.record("gravou"); return }
        #expect(e.linhas == 120 && !e.estrutura && e.grava && e.saem.isEmpty && e.entram.isEmpty)
        _ = try? await muitas.mudar("DELETE FROM clientes", aceita: e); #expect(try sqls().contains { $0.contains("IF n <> 120 OR mudou THEN") })
        // A estrutura sempre passa pela segunda pergunta, com o que sai e o que entra.
        let cai = try banco(.postgres, Self.mapaPg + "\n*DROP*) " + conta(0, true, tabelas: "\"public.nova\", " + resto, codigo: 1).replacingOccurrences(of: ";;", with: ";;\n*'count(*)'*) printf 'count\\n120\\n';;"))
        guard case .perguntar(let d) = try await cai.mudar("CREATE TABLE nova(a int); DROP TABLE clientes") else { Issue.record("gravou"); return }
        #expect(d.estrutura && d.grava && d.saem.map(\.nome) == ["clientes"] && d.saem.first?.linhas == 120 && d.entram == ["nova"]); #expect(try sqls().contains { $0.contains("IF true THEN RAISE EXCEPTION") })
        // Esvaziar não conta linhas: a pergunta diz quantas somem.
        let vazia = conta(0, true, tabelas: tudo, codigo: 1).replacingOccurrences(of: "]}", with: "], \"vazias\" : [\"public.clientes\", \"outra.avisos\"]}")
        guard case .perguntar(let z) = try await banco(.postgres, Self.mapaPg + "\n*TRUNCATE*) " + vazia + "\n*pg_relation_size*) printf 'x\\npublic.clientes\\n';;\n*'count(*)'*) printf 'count\\n120\\n';;").mudar("TRUNCATE clientes") else { Issue.record("gravou"); return }
        #expect(z.menos.map(\.nome) == ["clientes"] && z.menos.first?.linhas == 120 && z.saem.isEmpty && z.estrutura)
        await recusa("não disse se gravou") { _ = try await banco(.postgres, Self.mapaPg).mudar("DELETE FROM clientes") }
        await recusa("Linha 2: O banco não entendeu a consulta perto de “FORM”. Nada foi gravado.") { _ = try await banco(.postgres, Self.mapaPg + "\n*FORM*) printf 'ERROR:  42601: syntax error at or near \"FORM\"\\nLINE 2: DELETE FORM clientes\\n' >&2; exit 1;;").mudar("SELECT 1;\nDELETE FORM clientes") }
    }
    @Test func mysqlDesfazEPerguntaDeNovo() async throws {
        func fim(_ n: Int) -> String { Self.mapaMy + "\n*COMMIT*) printf 'x\\ty\\tz\\n%s\\t1\\t\(n)\\n' \"$marca\";;" }
        #expect(try await banco(.mysql, fim(1)).mudar("UPDATE clientes SET nome = 'x'") == .gravada(1)); #expect(try sqls(.mysql).last?.contains("_a = 1 AND @\(try #require(notas("sql.").last?.firstMatch(of: /trupe[0-9a-f]{32}/)).0)_n <= 1, 'COMMIT', 'DO 0')") == true)
        let b = try banco(.mysql, fim(30)); guard case .perguntar(let e) = try await b.mudar("UPDATE clientes SET nome = 'x'") else { Issue.record("gravou"); return }
        #expect(e.linhas == 30 && !e.estrutura); #expect(try await b.mudar("UPDATE clientes SET nome = 'x'", aceita: e) == .gravada(30)); #expect(try sqls(.mysql).last?.contains("_n = 30, 'COMMIT', 'DO 0')") == true)
        // A estrutura não se desfaz: vai sem transação, e quem chama já avisou.
        #expect(try await b.mudar("DROP TABLE clientes") == .gravada(nil)); #expect(try sqls(.mysql).last?.contains("autocommit") == false)
        await recusa("Linha 2: Não existe a tabela y neste banco. Os comandos de antes dele já valem.") { _ = try await banco(.mysql, Self.mapaMy + "\n*'DROP TABLE y'*) echo \"ERROR 1146 (42S02) at line 8: Table 'vendas.y' doesn't exist\" >&2; exit 1;;").mudar("DROP TABLE x;\nDROP TABLE y") }
    }

    /// O que a consulta compara com uma senha escondida daria uma resposta errada. Mostrar, contar as preenchidas e perguntar se está vazia continuam certos.
    @Test func colunaEscondidaNaoFiltra() async throws {
        let b = try banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'a\\n1\\n';;")
        for q in ["SELECT * FROM clientes WHERE senha = 'x'", "SELECT * FROM clientes c JOIN clientes_2024 d ON c.senha = d.\"senha\"", "SELECT * FROM clientes JOIN clientes_2024 USING (senha)", "SELECT count(DISTINCT c.senha) FROM clientes c", "SELECT nome FROM clientes ORDER BY lower(senha)", "SELECT * FROM clientes NATURAL JOIN clientes_2024", "SELECT * FROM clientes WHERE nome IS DISTINCT FROM 'a' AND senha = 'b'", "SELECT nome FROM clientes GROUP BY nome HAVING max(senha) > 'a'", "SELECT CASE WHEN senha = 'a' THEN 1 END FROM clientes", "SELECT CASE senha WHEN 'a' THEN 1 END FROM clientes", "SELECT nome FROM clientes WHERE senha IS DISTINCT FROM 'a'", "SELECT DISTINCT ON (senha) nome FROM clientes", "SELECT c.nome FROM clientes AS c WHERE c.senha = 'a'", "SELECT z.nome FROM (SELECT * FROM clientes) z WHERE z.senha = 'a'", "SELECT nome FROM clientes WHERE CASE WHEN id = 1 THEN 2 ELSE 3 END = 2 AND senha = 'a'"] { await recusa("não dá para filtrar") { _ = try await b.ler(q) } }
        for q in ["SELECT senha, nome FROM clientes WHERE id = 1", "SELECT count(senha) FROM clientes", "SELECT CASE WHEN id = 1 THEN senha ELSE nome END, senha FROM clientes", "SELECT CASE WHEN senha IS NULL THEN 'sem' ELSE 'com' END FROM clientes", "SELECT nome FROM clientes WHERE senha IS NULL AND id > 1", "SELECT nome FROM clientes WHERE senha IS NOT NULL", "SELECT c.nome FROM clientes c JOIN token ON token.id = c.id WHERE token.id > 1", "SELECT 1 FROM ajustes a, itens AS i, clientes WHERE i.valor > 100", "SELECT (SELECT max(id) FROM clientes WHERE id > 1), senha FROM clientes", "SELECT c.\"where\", senha FROM clientes c", "SELECT a.nome FROM clientes a JOIN clientes_2024 d ON a.id = 1 LIMIT 5"] { #expect(try await b.ler(q).pagina.linhas == [["1"]], "\(q)") }
        // Um texto comum que parece nome de senha não é um pedaço de campo.
        for q in ["SELECT 1 FROM outra.avisos WHERE texto <> 'token'", "SELECT 1 FROM outra.avisos WHERE texto > 'key'", "SELECT 1 FROM outra.avisos WHERE texto = ANY(ARRAY['token', 'x'])", "SELECT dados->>'nome' FROM outra.avisos", "SELECT jsonb_object_keys(dados) FROM outra.avisos"] { #expect(try await b.ler(q).pagina.linhas == [["1"]], "\(q)") }
        for q in ["SELECT jsonb_path_query(dados, 'lax $.senha') FROM outra.avisos", "SELECT e.value AS v FROM outra.avisos, jsonb_each_text(dados) e WHERE e.key = 'senha'", "SELECT x.senha AS v FROM outra.avisos, jsonb_to_record(dados) AS x(senha text)", "SELECT dados->E'senha' FROM outra.avisos", "SELECT (jsonb_populate_record(NULL::x, dados)).senha FROM outra.avisos", "SELECT dados->'a'->>'token' FROM outra.avisos"] { await recusa("dentro de um campo") { _ = try await b.ler(q) } }
        for q in ["EXPLAIN SELECT * FROM clientes WHERE senha = 'x'", "SELECT DISTINCT ON (id) id, senha FROM clientes ORDER BY id", "SELECT json_agg(json_build_object('id', id, 'senha', senha)) FROM clientes", "SELECT senha, jsonb_pretty(dados) FROM clientes, outra.avisos", "SELECT uuid_generate_v4()"] { #expect(try await b.tentar(q) == .lida(try await b.ler(q)), "\(q)") }
        for q in ["EXPLAIN ANALYZE SELECT senha::regclass FROM clientes", "EXPLAIN (ANALYSE) SELECT senha::regclass FROM clientes"] { await recusa("pode mostrar a senha") { _ = try await b.ler(q) } }
    }
    @Test func senhaDentroDeUmCampo() {
        for (v, certo) in [(#"{"body":"{\"password\":\"Hunter2024\"}","a":1}"#, #"{"body":"{\"password\":\"•••\"}","a":1}"#), (#"{"tokens":["abcDEF123456","b"],"nome":"Ana"}"#, #"{"tokens":"•••","nome":"Ana"}"#), (#""password"=>"Hunter2024", "cor"=>"azul""#, #""password"=>"•••", "cor"=>"azul""#), (#"{"a":[{"senha":"x\"y"},{"senha":null}]}"#, #"{"a":[{"senha":"•••"},{"senha":null}]}"#), (#"{"credentials":{"user":"a","v":"b"},"c":1}"#, #"{"credentials":"•••""#), (#"{"nome":"Ana","idade":30}"#, #"{"nome":"Ana","idade":30}"#), (#"{"pin":1234}"#, #"{"pin":"•••"}"#)] { #expect(BancoContainer.semSegredo(v) == certo, "\(v)") }
        // Uma chave comprida não deixa um pedaço de fora, e um valor feito para demorar não demora.
        #expect(BancoContainer.semSegredo("{\"private_key\":\"" + String(repeating: "Ab1", count: 600)) == "{\"private_key\":\"•••\"")
        for t in [String(repeating: "\"a\":", count: 400), String(repeating: "\\\"", count: 1000), String(repeating: "\"senha\":\\\"", count: 180), String(repeating: "\"", count: 2000)] { let antes = ContinuousClock.now; for _ in 0..<20 { _ = BancoContainer.semSegredo(t) }; #expect(antes.duration(to: .now) < .seconds(4), "\(t.prefix(12))") }
    }
    @Test func ajustesDoBancoComNomeDeSenha() async throws {
        #expect(try await banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'name,setting,description\\napp.jwt_secret,vazou,x\\nport,5432,y\\n';;").ler("SHOW ALL").pagina.linhas == [["app.jwt_secret", "•••", "x"], ["port", "5432", "y"]])
        #expect(try await banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'column_name,column_default\\nsenha,vazou\\nnome,oi\\n';;").ler("SELECT column_name, column_default FROM information_schema.columns").pagina.linhas == [["senha", "•••"], ["nome", "oi"]])
        #expect(try await banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'column_default\\nvazou\\n';;").ler("SELECT column_default FROM information_schema.columns").pagina.linhas == [["•••"]])
        let my = try banco(.mysql, Self.mapaMy + "\n*) printf 'Table\\tCreate Table\\nclientes\\tCREATE TABLE `clientes` (\\\\n  `nome` varchar(80) DEFAULT '\\''oi'\\'',\\\\n  `senha` varchar(80) DEFAULT '\\''vazou'\\'',\\\\n  KEY `a` (`nome`)\\\\n)\\n';;"), t = try await my.ler("SHOW CREATE TABLE clientes").pagina.linhas[0][1]
        #expect(t?.contains("`nome` varchar(80) DEFAULT 'oi'") == true && t?.contains("`senha` varchar(80) DEFAULT '•••',\n  KEY") == true && t?.contains("vazou") == false)
        for q in ["SHOW TABLE STATUS WHERE Engine = 'InnoDB'", "SHOW CREATE TABLE user", "SELECT JSON_VALUE(dados, '$.idade' RETURNING UNSIGNED) FROM x"] { _ = try await my.ler(q) }
        for q in ["SHOW CREATE USER loja", "SHOW BINLOG EVENTS", "SHOW ENGINE INNODB STATUS", "SELECT * FROM information_schema.innodb_trx"] { await recusa("não aparecem") { _ = try await my.ler(q) } }
    }
    /// Um mapa que não coube inteiro pode ter deixado de fora a tabela da senha.
    @Test func mapaCortadoNaoLeConsulta() async throws {
        let linhas = "*'LIMIT 20001'*) echo a,b,c,d,e,f,g,h,i,j,k,l; awk 'BEGIN { for (i = 0; i < 20001; i++) printf \"public,t%05d,a,text,,,1,,,,,\\n\", i }';;"
        let b = try banco(.postgres, linhas + "\n*) printf 'a\\n1\\n';;"); await recusa("tabelas demais") { _ = try await b.ler("SELECT * FROM t00001") }; await recusa("tabelas demais") { _ = try await b.ler("EXPLAIN SELECT * FROM t00001") }
        #expect(try await b.tabelas().count == BancoContainer.maximoTabelas); await #expect(throws: ErroBanco.semTabela) { _ = try await b.achar("t20000") }
    }

    /// O segundo sim vale para o que a pessoa leu: as mesmas linhas e as mesmas tabelas.
    @Test func segundoSimSoValeParaOMesmo() async throws {
        func resposta(_ lista: String, _ algo: Bool = true) -> String { conta(0, !lista.isEmpty, tabelas: "\"public.Pedidos\"", codigo: 1).replacingOccurrences(of: "]}", with: "], \"algo\" : \(algo), \"lista\" : \"\(lista)\"}") }
        let soma = String(repeating: "0f", count: 16), b = try banco(.postgres, Self.mapaPg + "\n*'DROP TABLE'*) " + resposta(soma))
        guard case .perguntar(let e) = try await b.mudar("DROP TABLE clientes") else { Issue.record("gravou"); return }; #expect(e.resumo == soma && e.saem.map(\.nome).contains("clientes"))
        _ = try await b.mudar("DROP TABLE clientes", aceita: e); #expect(try sqls().contains { $0.contains("IF n <> 0 OR lista <> '\(soma)' THEN RAISE EXCEPTION") })
        // Um banco que responde outra coisa no lugar da soma não escreve no comando seguinte.
        guard case .perguntar(let m) = try await banco(.postgres, Self.mapaPg + "\n*'DROP TABLE'*) " + resposta("x'\\'' OR true --")).mudar("DROP TABLE clientes") else { Issue.record("gravou"); return }; #expect(m.resumo == nil)
        // Gravou sem contar linhas: a pessoa fica sabendo, e nunca lê que "não mudou nenhuma".
        guard case .perguntar(let c) = try await banco(.postgres, Self.mapaPg + "\n*UPDATE*) " + resposta("")).mudar("UPDATE longe SET nome = 'x'") else { Issue.record("gravou"); return }; #expect(c.grava && c.linhas == 0 && !c.estrutura)
        #expect(try await banco(.postgres, Self.mapaPg + "\n*UPDATE*) " + resposta("").replacingOccurrences(of: "ERROR:  P0001", with: "NOTICE:  00000").replacingOccurrences(of: "exit 1", with: "exit 0")).mudar("UPDATE longe SET nome = 'x'", aceita: c) == .gravada(nil))
        // Numa tabela de outro banco, ou com uma extensão, o Postgres não conta: a tela não diz que nada mudou.
        let calado = try banco(.postgres, Self.mapaPg + "\n*'DO $'*) " + conta(0, codigo: 0)); for q in ["UPDATE longe SET nome = 'x'", "SELECT dblink_exec('a', 'DELETE FROM x')", "SELECT heap_force_kill('x')"] { #expect(try await calado.mudar(q) == .gravada(nil), "\(q)") }
        #expect(try await calado.mudar("UPDATE clientes SET nome = lower(nome) WHERE id = 99") == .gravada(0))
        _ = try? await b.mudar("SELECT setval('a', 1)"); #expect(try sqls().last?.contains("IF n > 1 OR mudou THEN RAISE") == true)
    }

    // MARK: erros

    @Test func errosEmPalavrasSimplesESemDados() {
        func pg(_ t: String, _ codigo: Int = 1) -> String { Recusa(erro: t, codigo: codigo, tipo: .postgres) { _, l in l }.explicada().localizedDescription }
        func my(_ t: String) -> String { Recusa(erro: t, codigo: 1, tipo: .mysql) { _, _ in nil }.explicada().localizedDescription }
        #expect(pg("WARNING:  01000: aviso\nERROR:  23505: duplicate key\nDETAIL:  Key (cpf)=(123.inventado) already exists.\nCONSTRAINT NAME:  clientes_cpf_key") == "Já existe uma linha com um valor que não pode se repetir (clientes_cpf_key).")
        #expect(pg("ERROR:  42P01: relation \"pedido\" does not exist\nLINE 1: SELECT") == "Linha 1: Não existe a tabela pedido neste banco." && pg("ERREUR:  42703: la colonne « x » n'existe pas") == "Não existe a coluna x.")
        #expect(pg("ERROR:  57014: canceling statement due to statement timeout") == ErroBanco.demorou.localizedDescription && pg("ERROR:  22P02: invalid input syntax for type integer: \"inventado\"") == "Um dos valores não serve para o tipo do campo.")
        #expect(pg("psql: error: connection to server on socket \"/x\" failed: FATAL:  the database system is starting up", 2).contains("não está atendendo") && pg("psql: error: FATAL:  password authentication failed for user \"loja\"", 2).contains("não aceitou o usuário") && pg("psql: unrecognized option: csv").contains("antigo demais"))
        #expect(pg("ERROR:  XX000: algo com senha=inventada-9 dentro") == "O banco respondeu: algo com senha=[escondido] dentro")
        #expect(my("ERROR 1062 (23000) at line 4: Duplicate entry 'inventado@exemplo' for key 'clientes.email'") == "Já existe uma linha com um valor que não pode se repetir." && my("ERROR 1045 (28000): Access denied for user 'loja'@'localhost'").contains("não aceitou o usuário") && my("ERROR 1698 (28000): Access denied for user 'root'@'localhost'").contains("não aceitou o usuário") && !pg("psql: error: FATAL:  no pg_hba.conf entry for host \"[local]\", user \"inventado\"", 2).contains("inventado"))
        #expect(my("ERROR 1364 (HY000) at line 9: Field 'nome' doesn't have a default value") == "O campo nome não pode ficar vazio." && my("mysql: [Warning] x\nERROR 1064 (42000) at line 1: You have an error in your SQL syntax; near 'FORM x' at line 1").contains("perto de “FORM x”") && my("ERROR 2002 (HY000): Can't connect").contains("não está atendendo"))
    }
    /// Vistos só com um banco de verdade.
    @Test func achadosDoBancoDeVerdade() async throws {
        func pg(_ erro: String) throws -> BancoContainer { try banco(.postgres, Self.mapaPg + "\n*'DO $'*) echo \"\(erro)\" >&2; exit 1;;") }
        // Uma ligação que a própria consulta tentou abrir não é a da Trupe. E o que vale na hora não volta com o resto.
        await recusa("could not establish connection. O resto foi desfeito, mas o que vale na hora pode já ter mudado o banco.") { _ = try await pg("ERROR:  08001: could not establish connection").mudar("SELECT dblink_exec('a', 'b')") }
        await recusa("division by zero. O resto foi desfeito, mas") { _ = try await pg("ERROR:  22012: division by zero").mudar("SELECT setval('a', 1); SELECT 1 / 0") }
        await recusa("division by zero. Nada foi gravado.") { _ = try await pg("ERROR:  22012: division by zero").mudar("UPDATE clientes SET total = 1 / 0") }
        await recusa("Tire o BEGIN, o COMMIT e o ROLLBACK") { _ = try await pg("ERROR:  2D000: invalid transaction termination").mudar("DO 'x'") }
        await recusa("Não existe a tabela y neste banco.") { _ = try await banco(.mysql, Self.mapaMy + "\n*'DROP TABLE y'*) echo \"ERROR 1051 (42S02) at line 8: Unknown table 'vendas.y'\" >&2; exit 1;;").mudar("DROP TABLE y") }
        await recusa("Uma parte do comando pode já ter valido.") { _ = try await banco(.mysql, Self.mapaMy + "\n*'DROP TABLE x'*) echo \"ERROR 1051 (42S02) at line 8: Unknown table 'vendas.y'\" >&2; exit 1;;").mudar("DROP TABLE x, y") }
        // Uma função de extensão, ou um arquivo escrito no servidor, também não volta: nem no erro, nem na segunda pergunta.
        for q in ["SELECT heap_force_kill('x'); SELECT 1 / 0", "COPY clientes TO '/tmp/x'"] { await recusa("pode já ter mudado o banco") { _ = try await pg("ERROR:  22012: division by zero").mudar(q) }; guard case .perguntar(_, let a) = try await pg("x").tentar(q) else { Issue.record("leu"); continue }; #expect(a.first == "Parte do que ela pede vale na hora e não se desfaz.") }
        for (q, h) in [("SELECT dblink_exec('a', 'b'); UPDATE clientes SET total = 1", true), ("UPDATE clientes SET total = 1", false)] { guard case .perguntar(let e) = try await banco(.postgres, Self.mapaPg + "\n*'DO $'*) " + conta(120, codigo: 1)).mudar(q) else { Issue.record("gravou"); continue }; #expect(e.naHora == h && e.linhas == 120) }
        // O nome de uma tabela ou de uma coluna não é uma chamada, e um valor inicial só fica guardado. O corpo de um DO conta.
        for (q, h) in [("UPDATE clientes SET program = 1", false), ("INSERT INTO http_logs (url) SELECT nome FROM clientes", false), ("INSERT INTO public.http_logs (url) SELECT nome FROM clientes", false), ("CREATE TABLE IF NOT EXISTS lo_x (id int DEFAULT nextval('a'))", false), ("INSERT INTO clientes (id) SELECT nextval('a')", true), ("SELECT * FROM clientes JOIN dblink('a', 'b') t(a int) ON true", true),
                       ("INSERT INTO http_logs (url) SELECT http('a')", true), ("COPY clientes TO PROGRAM 'x'", true), ("DO $$ BEGIN PERFORM dblink_exec('a', 'b'); END $$", true), ("DO LANGUAGE plpgsql $$ BEGIN COPY clientes TO '/tmp/x'; END $$", true), ("DO $$ BEGIN UPDATE clientes SET total = 1; END $$", false), ("INSERT INTO clientes (id) VALUES (1) ON CONFLICT DO NOTHING", false)] {
            guard case .perguntar(let e) = try await banco(.postgres, Self.mapaPg + "\n*'DO $'*) " + conta(120, codigo: 1)).mudar(q) else { Issue.record("gravou"); continue }; #expect(e.naHora == h, "\(q)")
        }
        // A tabela de outro banco conta também dentro de um DO: a Trupe avisa antes, e não diz que nada mudou.
        let bloco = "DO $$ BEGIN UPDATE longe SET nome = 'x'; END $$", semConta = try banco(.postgres, Self.mapaPg + "\n*'DO $'*) " + conta(0, codigo: 0))
        #expect(try await semConta.mudar(bloco) == .gravada(nil)); guard case .perguntar(_, let avisos) = try await semConta.tentar(bloco) else { Issue.record("leu"); return }; #expect(avisos == ["Uma das tabelas fica em outro banco, e as linhas dela não entram na conta."])
        // Um procedimento pode falhar depois de já ter gravado, mesmo por uma coluna que não existe. Um erro de digitação para antes.
        func my(_ q: String, _ erro: String) async throws { _ = try await banco(.mysql, Self.mapaMy + "\n*'\(q)'*) echo \"ERROR \(erro)\" >&2; exit 1;;").mudar(q) }
        await recusa("Uma parte do comando pode já ter valido.") { try await my("CALL fechar(1)", "1062 (23000) at line 8: Duplicate entry 'x' for key 'clientes.nome'") }
        await recusa("Uma parte do comando pode já ter valido.") { try await my("CALL fechar(1)", "1054 (42S22) at line 8: Unknown column 'nope' in 'field list'") }
        for (q, erro) in [("CALL fechar(1)", "1305 (42000) at line 8: PROCEDURE vendas.fechar does not exist"), ("UPDATE clientes SET nope = 1", "1054 (42S22) at line 8: Unknown column 'nope' in 'field list'")] { do { try await my(q, erro); Issue.record("gravou") } catch { #expect(!"\(error)".contains("já ter valido"), "\(q)") } }
        // O outro banco de uma tabela externa grava antes deste: se algo falha aí, ninguém sabe.
        await recusa("não disse se gravou") { _ = try await banco(.postgres, Self.mapaPg + "\n*'DO $'*) printf 'NOTICE:  00000: %s={\"linhas\" : 0, \"mudou\" : false, \"tabelas\" : []}\\nERROR:  23503: violates\\n' \"$marca\" >&2; exit 1;;").mudar("UPDATE longe SET nome = 'x'") }
        await recusa("não disse se gravou") { _ = try await banco(.postgres, Self.mapaPg + "\n*'DO $'*) printf 'NOTICE:  00000: %s={\"linhas\" : 0, \"mudou\" : false, \"tabelas\" : []}\\nERROR:  08006: server closed\\n' \"$marca\" >&2; exit 1;;").mudar("UPDATE longe SET nome = 'x'") }
        // Os nomes dos campos de um JSON não são senhas, e uma coluna sem valor inicial não ganha um.
        #expect(try await banco(.postgres, Self.mapaPg + "\n*FETCH*) printf 'jsonb_object_keys\\nsenha\\n';;").ler("SELECT jsonb_object_keys(dados) FROM outra.avisos").pagina.linhas == [["senha"]])
        let cria = try await banco(.mysql, Self.mapaMy + "\n*PREPARE*) printf 'Table\\tCreate Table\\nx\\t  `senha` text DEFAULT NULL,\\\\n  `token` text DEFAULT abc,\\n';;").ler("SHOW CREATE TABLE x").pagina.linhas[0][1]; #expect(cria == "  `senha` text DEFAULT NULL,\n  `token` text DEFAULT '•••',")
        // A tabela de outro banco aparece como as outras, a não ser que uma coluna dela seja, lá, uma senha.
        #expect(try await banco(.postgres, "*pg_get_viewdef*) printf 'a,b,c,d\\npublic,longe,,public\\n';;\n" + Self.mapaPg).mapa().first { $0.nome == "longe" }?.leSenha == false)
        await recusa("traz de outro banco uma senha") { _ = try await banco(.postgres, "*pg_get_viewdef*) printf 'a,b,c,d\\npublic,longe,,senha\\n';;\n" + Self.mapaPg).linhas("longe", pagina: 0) }
    }
}
