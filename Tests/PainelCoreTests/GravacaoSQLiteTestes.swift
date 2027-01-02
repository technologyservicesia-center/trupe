import Foundation
import Testing
@testable import PainelCore

/// Só bancos e senhas inventados, em pasta temporária.
@Suite(.timeLimit(.minutes(1))) struct GravacaoSQLiteTestes {
    let p: ProjetoDeTeste, vazia: URL, copias: URL
    var banco: URL { p.pasta.appending(path: "dados/loja.db") }
    init() throws {
        p = try ProjetoDeTeste(); vazia = p.base.appending(path: "vazia"); copias = p.base.appending(path: "dados do app/copias-banco")
        for u in [vazia, copias.deletingLastPathComponent(), p.pasta.appending(path: "dados")] { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
    }
    /// O `sqlite3` como outro programa o usaria.
    @discardableResult func fora(_ sql: String, _ u: URL? = nil) throws -> String {
        let x = Process(), e = Pipe(), s = Pipe(); x.executableURL = URL(filePath: "/usr/bin/sqlite3"); x.arguments = ["-init", "/dev/null", (u ?? banco).path]; x.standardInput = e; x.standardOutput = s
        try x.run(); try e.fileHandleForWriting.write(contentsOf: Data(sql.utf8)); try e.fileHandleForWriting.close()
        let d = try s.fileHandleForReading.readToEnd() ?? Data(); x.esperarFim(); return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .newlines)
    }
    func criar(_ sql: String, livre: @escaping @Sendable (URL) -> Int64 = GravacaoSQLite.livreNoDisco) throws -> GravacaoSQLite {
        try fora(sql); return GravacaoSQLite(ConsultaSQLite(arquivo: banco, dentroDe: p.pasta, pasta: vazia), copias, livre: livre)
    }
    func efeito(_ g: GravacaoSQLite, _ sql: String) async throws -> EfeitoSQL { guard case .muda(let e) = try await g.ensaiar(sql) else { throw ErroBanco.falhou }; return e }
    func leitura(_ g: GravacaoSQLite, _ sql: String) async throws -> RespostaSQL { guard case .leitura(let r) = try await g.ensaiar(sql) else { throw ErroBanco.falhou }; return r }
    func recusa(_ parte: String, _ f: () async throws -> Void) async { do { try await f(); Issue.record("deveria recusar: \(parte)") } catch ErroBanco.recusou(let t) { #expect(t.contains(parte), "\(t)") } catch { Issue.record("outro erro: \(error)") } }
    static let clientes = """
    CREATE TABLE clientes(id INTEGER PRIMARY KEY, nome TEXT NOT NULL, email TEXT UNIQUE, saldo REAL, idade INTEGER, senha TEXT, livre, dobro AS (saldo * 2));
    INSERT INTO clientes(id, nome, email, saldo, idade, senha, livre) VALUES (1, 'Bia', 'bia@exemplo.com', 10.5, 30, 'inventada-1', 5), (2, 'Caio', NULL, NULL, NULL, NULL, 'x'), (7, 'Davi', 'davi@exemplo.com', 1, 41, 'inventada-7', NULL);
    """

    // MARK: uma linha

    @Test func incluiAlteraEExclui() async throws {
        let g = try criar(Self.clientes)
        let m = try await g.modelo("clientes").campos; #expect(m.map(\.nome) == ["id", "nome", "email", "saldo", "idade", "senha", "livre", "dobro"] && m.filter(\.calculado).map(\.nome) == ["dobro"] && m.filter(\.secreto).map(\.nome) == ["senha"] && m.filter(\.numerica).map(\.nome) == ["id", "saldo", "idade"] && m[0].chave && m[1].obrigatorio)
        // O que a pessoa digita é sempre valor, nunca comando.
        let mau = "O'Brien\"; DROP TABLE clientes; --\n.shell touch \(p.fora.path)/x\n' || char(0)"
        #expect(try await g.incluir("clientes", ["nome": mau, "idade": "20"]) == "8")
        #expect(try fora("SELECT count(*), typeof(idade), email IS NULL FROM clientes WHERE id = 8;") == "1|integer|1")
        let l = try await g.linha("clientes", "8"); #expect(l.campos[1].valor == .texto(mau) && l.campos[4].valor == .numero("20") && l.campos[2].valor == .vazio)
        try await g.alterar("clientes", "8", era: l, para: ["nome": "Zé; --", "email": "", "idade": nil])
        #expect(try fora("SELECT nome, email = '', idade IS NULL FROM clientes WHERE id = 8;") == "Zé; --|1|1")
        try await g.excluir("clientes", "8", era: g.linha("clientes", "8")); #expect(try fora("SELECT group_concat(id ORDER BY id) FROM clientes;") == "1,2,7" && p.nomes(p.fora).isEmpty)
        // Sem escrever nada, vale o que o banco põe sozinho.
        try fora("CREATE TABLE notas(id INTEGER PRIMARY KEY, texto TEXT DEFAULT 'novo');"); try await g.incluir("notas", [:]); #expect(try fora("SELECT * FROM notas;") == "1|novo")
    }
    @Test func senhaTrocaMasNaoAparece() async throws {
        let g = try criar(Self.clientes), l = try await g.linha("clientes", "1"), sem = try await g.linha("clientes", "2")
        #expect(l.campos[5].valor == .oculto && sem.campos[5].valor == .vazio && !"\(l)".contains("inventada"))
        try await g.alterar("clientes", "1", era: l, para: ["senha": "outra-inventada"]); #expect(try fora("SELECT senha FROM clientes WHERE id = 1;") == "outra-inventada")
        // Trocada por fora depois de aberta, a senha também conta como mudança.
        let antes = try await g.linha("clientes", "1"); try fora("UPDATE clientes SET senha = 'x' WHERE id = 1;")
        await #expect(throws: ErroBanco.mudou) { try await g.alterar("clientes", "1", era: antes, para: ["nome": "Ana"]) }
    }
    @Test func mudadaPorForaNaoGrava() async throws {
        let g = try criar(Self.clientes), l = try await g.linha("clientes", "1")
        try fora("UPDATE clientes SET saldo = 99 WHERE id = 1;")
        await #expect(throws: ErroBanco.mudou) { try await g.alterar("clientes", "1", era: l, para: ["nome": "Ana"]) }
        await #expect(throws: ErroBanco.mudou) { try await g.excluir("clientes", "1", era: l) }
        #expect(try fora("SELECT nome, saldo FROM clientes WHERE id = 1;") == "Bia|99.0")
        // O mesmo número interno pode passar a ser de outra linha.
        let d = try await g.linha("clientes", "7"); try fora("DELETE FROM clientes WHERE id = 7; INSERT INTO clientes(id, nome) VALUES (7, 'Eva');")
        await #expect(throws: ErroBanco.mudou) { try await g.excluir("clientes", "7", era: d) }
        await #expect(throws: ErroBanco.mudou) { _ = try await g.linha("clientes", "55") }
        #expect(try fora("SELECT nome FROM clientes WHERE id = 7;") == "Eva")
    }
    @Test func numerosEArquivosContinuamComoSao() async throws {
        let g = try criar(Self.clientes), l = try await g.linha("clientes", "1")
        #expect(l.campos[6].valor == .numero("5")); try await g.alterar("clientes", "1", era: l, para: ["livre": "6"]); #expect(try fora("SELECT typeof(livre) FROM clientes WHERE id = 1;") == "integer")
        try await g.alterar("clientes", "1", era: g.linha("clientes", "1"), para: ["livre": "seis"]); #expect(try fora("SELECT typeof(livre) FROM clientes WHERE id = 1;") == "text")
        try fora("CREATE TABLE f(id INTEGER PRIMARY KEY, foto BLOB, zero TEXT, longo TEXT, torto TEXT, nota TEXT); INSERT INTO f VALUES (1, x'00ff10', 'a' || char(0) || 'b', printf('%.*c', 20001, 'x'), CAST(x'ff41' AS TEXT), 'n');")
        let f = try await g.linha("f", "1"); for i in 1...4 { guard case .fora = f.campos[i].valor else { Issue.record("\(f.campos[i])"); continue } }
        #expect(f.campos[1].valor == .fora("um arquivo de 3 bytes")); try await g.alterar("f", "1", era: f, para: ["nota": "m"]); #expect(try fora("SELECT hex(foto), length(CAST(zero AS BLOB)), length(longo), hex(torto), nota FROM f;") == "00FF10|3|20001|FF41|m")
        for (t, sim) in [("1", true), ("-1.5", true), (".5", true), ("1e9", true), ("1,5", false), ("", false), ("1 2", false), ("01310-100", false)] { #expect(GravacaoSQLite.eNumero(t) == sim, "\(t)") }
    }
    @Test func tabelaSemNumeroInternoSoSeVe() async throws {
        let g = try criar("CREATE TABLE s(k TEXT PRIMARY KEY, v) WITHOUT ROWID; INSERT INTO s VALUES ('a', 1); CREATE TABLE r(rowid TEXT, oid TEXT, x); INSERT INTO r VALUES ('q', 'w', 1); CREATE TABLE tres(rowid, _rowid_, oid);")
        for (n, certas) in [("s", nil), ("tres", nil), ("r", ["1"])] as [(String, [String]?)] { #expect(try await g.consulta.linhas(n, pagina: 0).chaves == certas, "\(n)") }
        await #expect(throws: ErroBanco.soVer) { try await g.incluir("s", ["k": "b"]) }
        await #expect(throws: ErroBanco.soVer) { _ = try await g.linha("s", "1") }
        try await g.alterar("r", "1", era: g.linha("r", "1"), para: ["rowid": "novo"]); #expect(try fora("SELECT * FROM r;") == "novo|w|1")
        for (t, c) in [("nada", "k"), ("r", "nada"), ("r\" --", "x")] { await #expect(throws: ErroBanco.semTabela) { try await g.incluir(t, [c: "1"]) } }
        await #expect(throws: ErroBanco.mudou) { _ = try await g.linha("r", "1 OR 1=1") }
    }
    /// As linhas que o banco muda sozinho entram na conta, e a pessoa precisa saber delas antes.
    @Test func ligacoesEGatilhos() async throws {
        let g = try criar("""
        CREATE TABLE a(id INTEGER PRIMARY KEY, n TEXT); INSERT INTO a VALUES (1, 'x'), (2, 'y');
        CREATE TABLE filhas(id INTEGER PRIMARY KEY, a_id INT REFERENCES a(id) ON DELETE CASCADE); INSERT INTO filhas VALUES (1, 1), (2, 1), (3, 1);
        CREATE TABLE presas(id INTEGER PRIMARY KEY, a_id INT REFERENCES a(id)); INSERT INTO presas VALUES (1, 2);
        CREATE TABLE diario(t); CREATE TRIGGER gat AFTER UPDATE ON a BEGIN INSERT INTO diario VALUES (new.id); END;
        """)
        let um = try await g.linha("a", "1"), dois = try await g.linha("a", "2")
        await #expect(throws: ErroBanco.outras(4)) { try await g.excluir("a", "1", era: um) }; #expect(try fora("SELECT count(*) FROM filhas;") == "3")
        await recusa("ligada a outra tabela") { try await g.excluir("a", "2", era: dois) }
        await recusa("ligada a outra tabela") { try await g.incluir("presas", ["a_id": "99"]) }
        await #expect(throws: ErroBanco.outras(2)) { try await g.alterar("a", "2", era: dois, para: ["n": "z"]) }; #expect(try fora("SELECT count(*) FROM diario;") == "0")
        try await g.alterar("a", "2", era: dois, para: ["n": "z"], esperadas: 2); try await g.excluir("a", "1", era: um, esperadas: 4)
        #expect(try fora("SELECT (SELECT count(*) FROM filhas), (SELECT count(*) FROM diario), (SELECT group_concat(n) FROM a);") == "0|1|z")
    }
    @Test func regrasDoBancoEmPalavrasSimples() async throws {
        let g = try criar(Self.clientes + "CREATE TABLE r(n INT CHECK(n > 0)); CREATE TABLE firme(n INT) STRICT;")
        await recusa("clientes.nome não pode ficar vazio") { try await g.incluir("clientes", ["idade": "1"]) }
        await recusa("clientes.email") { try await g.incluir("clientes", ["nome": "x", "email": "bia@exemplo.com"]) }
        await recusa("n > 0") { try await g.incluir("r", ["n": "-1"]) }
        await recusa("firme.n não aceita") { try await g.incluir("firme", ["n": "abc"]) }
        #expect(try fora("SELECT count(*) FROM clientes;") == "3")
    }

    // MARK: em uso, WAL e protegido

    @Test func bancoEmWAL() async throws {
        let g = try criar("PRAGMA journal_mode=WAL; CREATE TABLE t(id INTEGER PRIMARY KEY, a); INSERT INTO t VALUES (1, 'um');")
        let x = Process(), e = Pipe(), s = Pipe(); x.executableURL = URL(filePath: "/usr/bin/sqlite3"); x.arguments = ["-init", "/dev/null", banco.path]; x.standardInput = e; x.standardOutput = s; try x.run()
        func pedir(_ sql: String) throws -> String { try e.fileHandleForWriting.write(contentsOf: Data((sql + "\nSELECT 'fim';\n").utf8)); var v = ""; while !v.contains("fim") { let d = s.fileHandleForReading.availableData; if d.isEmpty { break }; v += String(decoding: d, as: UTF8.self) }; return v }
        // O que ainda está só no `-wal` também vai para a cópia e para o ensaio.
        _ = try pedir("PRAGMA wal_autocheckpoint=0; INSERT INTO t VALUES (2, 'dois');"); let c = try await g.copiar()
        #expect(try fora("SELECT group_concat(a) FROM t;", copias.appending(path: FileManager.default.contentsOfDirectory(atPath: copias.path)[0]).appending(path: c.id)) == "um,dois")
        #expect(try await efeito(g, "UPDATE t SET a = 'x'").linhas == 2)
        try await g.alterar("t", "2", era: g.linha("t", "2"), para: ["a": "2"]); #expect(try pedir("SELECT a FROM t WHERE id = 2;").hasPrefix("2\n"))
        // Quem está com o banco aberto vê a volta inteira.
        try await g.voltar(c); #expect(try pedir("SELECT group_concat(a) FROM t; PRAGMA journal_mode;").hasPrefix("um,dois\nwal\n"))
        // Com outro gravando, nada é forçado.
        _ = try pedir("BEGIN IMMEDIATE;"); await #expect(throws: ErroBanco.emUso) { try await g.incluir("t", ["a": "3"]) }; await #expect(throws: ErroBanco.emUso) { try await g.voltar(c) }
        _ = try pedir("ROLLBACK;"); try e.fileHandleForWriting.close(); x.esperarFim(); #expect(try fora("SELECT count(*) FROM t; PRAGMA integrity_check;") == "2\nok")
    }
    /// Num banco em WAL que ninguém está usando, sem os arquivos ao lado.
    @Test func bancoEmWALParado() async throws {
        let g = try criar("PRAGMA journal_mode=WAL; CREATE TABLE t(id INTEGER PRIMARY KEY, a); INSERT INTO t VALUES (1, 'um'); PRAGMA wal_checkpoint(TRUNCATE);"); for f in ["-wal", "-shm"] { unlink(banco.path + f) }
        #expect(try await efeito(g, "DELETE FROM t").linhas == 1); let c = try await g.copiar(); #expect(try p.nomes(p.pasta.appending(path: "dados")) == ["loja.db"])
        try await g.incluir("t", ["a": "dois"]); #expect(try await g.consulta.linhas("t", pagina: 0).total == 2); try await g.voltar(c); #expect(try await g.consulta.linhas("t", pagina: 0).total == 1)
    }
    @Test func arquivoProtegido() async throws {
        let g = try criar(Self.clientes); _ = p.modo(banco, 0o444); await #expect(throws: ErroBanco.protegido) { try await g.incluir("clientes", ["nome": "x"]) }
        _ = p.modo(banco, 0o644); let d = p.pasta.appending(path: "dados"); _ = p.modo(d, 0o555); await #expect(throws: ErroBanco.protegido) { try await g.rodar("DELETE FROM clientes", esperadas: 3) }; _ = p.modo(d, 0o755)
        // Um atalho para fora do projeto não vale, nem para copiar.
        let real = p.fora.appending(path: "f.db"); try FileManager.default.moveItem(at: banco, to: real); try FileManager.default.createSymbolicLink(at: banco, withDestinationURL: real)
        await #expect(throws: ErroBanco.fora) { try await g.incluir("clientes", ["nome": "x"]) }; await #expect(throws: ErroBanco.fora) { try await g.copiar() }
    }

    // MARK: a consulta da pessoa

    @Test func consultaQueSoLe() async throws {
        let g = try criar(Self.clientes)
        let r = try await leitura(g, "SELECT id, nome AS \"o nome\", saldo, NULL AS nada, x'0011' AS foto, 'a''b,' || char(10) || '\\c' AS t FROM clientes ORDER BY id LIMIT 1; -- só uma")
        #expect(r.pagina == PaginaBanco(colunas: ["id", "o nome", "saldo", "nada", "foto", "t"], linhas: [["1", "Bia", "10.5", nil, "(2 bytes)", "a'b,\n\\c"]], total: 1) && !r.mais && r.comandos == 1)
        // Com vários comandos, vale o resultado do último.
        let v = try await leitura(g, "SELECT 1;\nSELECT 2 AS dois;\n/* fim */"); #expect(v.pagina.colunas == ["dois"] && v.pagina.linhas == [["2"]] && v.comandos == 2)
        #expect(try await leitura(g, "SELECT * FROM clientes WHERE 0").pagina.linhas.isEmpty)
        #expect(try await leitura(g, "EXPLAIN QUERY PLAN SELECT * FROM notas_x".replacingOccurrences(of: "notas_x", with: "clientes")).pagina.colunas == ["resultado"])
        let muitas = try await leitura(g, "WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < 5000) SELECT i FROM s"); #expect(muitas.pagina.linhas.count == 1000 && muitas.mais && muitas.pagina.linhas.last == ["1000"])
        let pesada = try await leitura(g, "WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < 9000000) SELECT i, printf('%.*c', 9000, 'x') FROM s"); #expect(pesada.mais && pesada.pagina.linhas.count > 100 && pesada.pagina.linhas.allSatisfy { $0.count == 2 } && pesada.pagina.linhas[0][1]?.count == 501)
        #expect(try p.nomes(p.pasta.appending(path: "dados")) == ["loja.db"] && !FileManager.default.fileExists(atPath: copias.path))
    }
    @Test func senhaNaoApareceNaConsulta() async throws {
        let g = try criar(Self.clientes + "CREATE VIEW visao AS SELECT nome, senha AS apelido FROM clientes; CREATE VIEW dentro AS SELECT apelido AS b FROM visao;")
        for (sql, certa) in [("SELECT * FROM clientes WHERE id = 1", "•••"), ("SELECT senha AS x FROM clientes WHERE id = 1", "•••"), ("SELECT substr(senha, 1, 2) || 'z' FROM clientes WHERE id = 1", "••z"), ("SELECT c.senha FROM clientes c JOIN clientes d ON c.id = d.id WHERE c.id = 1", "•••"), ("SELECT apelido FROM visao LIMIT 1", "•••"), ("SELECT b FROM dentro LIMIT 1", "•••")] {
            let r = try await leitura(g, sql); #expect(r.pagina.linhas.first?.contains(certa) == true && !"\(r)".contains("inventada"), "\(sql)")
        }
        #expect(try await leitura(g, "SELECT senha IS NULL FROM clientes ORDER BY id").pagina.linhas == [["0"], ["1"], ["0"]])
        for sql in ["SELECT senha FROM main.clientes", "SELECT senha FROM \"main\" . [clientes]", "SELECT senha FROM 'main'/**/.'clientes'", "SELECT apelido FROM MAIN.visao"] { await recusa("main.") { _ = try await g.ensaiar(sql) } }
    }
    @Test func contaOQueMudariaNumaCopia() async throws {
        let g = try criar(Self.clientes + "CREATE TABLE filhas(id INTEGER PRIMARY KEY, c INT REFERENCES clientes(id) ON DELETE CASCADE); INSERT INTO filhas(c) VALUES (1), (1); CREATE TABLE velha(a); INSERT INTO velha VALUES (1), (2), (3);"), antes = try Data(contentsOf: banco)
        #expect(try await efeito(g, "UPDATE clientes SET saldo = 1") == EfeitoSQL(linhas: 3, estrutura: false, grava: true, saem: [], entram: []))
        // As que saem junto também contam, e a consulta que começa por WITH não engana.
        #expect(try await efeito(g, "DELETE FROM clientes WHERE id = 1").linhas == 3); #expect(try await efeito(g, "WITH x AS (SELECT 2 AS i) DELETE FROM clientes WHERE id IN (SELECT i FROM x)").linhas == 1)
        #expect(try await efeito(g, "DROP TABLE velha; CREATE TABLE nova(a);") == EfeitoSQL(linhas: 0, estrutura: true, grava: true, saem: [.init(nome: "velha", linhas: 3)], entram: ["nova"]))
        #expect(try await efeito(g, "UPDATE clientes SET saldo = 1 WHERE id = 99") == EfeitoSQL(linhas: 0, estrutura: false, grava: false, saem: [], entram: []))
        #expect(try await efeito(g, "PRAGMA user_version = 4").grava)
        #expect(try await efeito(g, "CREATE TRIGGER g AFTER INSERT ON velha BEGIN DELETE FROM velha WHERE a = 1; UPDATE velha SET a = 2; END; INSERT INTO velha VALUES (9);").linhas == 5)
        #expect(try Data(contentsOf: banco) == antes && p.nomes(copias).isEmpty)
    }
    @Test func gravaSoOQueFoiPerguntado() async throws {
        let g = try criar(Self.clientes)
        await #expect(throws: ErroBanco.outras(3)) { try await g.rodar("UPDATE clientes SET saldo = 0", esperadas: 2) }; #expect(try fora("SELECT count(*) FROM clientes WHERE saldo = 0;") == "0")
        try await g.rodar("UPDATE clientes SET nome = 'a;b\n.shell x\n''' WHERE id = 1; -- fim\nDELETE FROM clientes WHERE id = 2", esperadas: 2); #expect(try fora("SELECT nome FROM clientes;") == "a;b\n.shell x\n'\nDavi")
    }
    /// O `sqlite3` segue na mesma linha depois de um erro: sem um comando por linha, o que viesse depois ficaria gravado.
    @Test func falhaNoMeioDesfazTudo() async throws {
        let g = try criar(Self.clientes)
        for sql in ["UPDATE clientes SET saldo = 0; UPDATE clientes SET nome = NULL; UPDATE clientes SET idade = 1", "UPDATE clientes SET saldo = 0; INSERT OR ROLLBACK INTO clientes(id, nome) VALUES (1, 'x'); UPDATE clientes SET idade = 1", "DELETE FROM clientes; SELECT * FROM nada", "DELETE FROM clientes; COMMIT; SELECT * FROM nada", "DELETE FROM clientes; END; SELECT 1", "CREATE TRIGGER g AFTER INSERT ON clientes BEGIN SELECT 1; END; END; DELETE FROM clientes"] {
            await #expect(throws: ErroBanco.self, "\(sql)") { try await g.rodar(sql, esperadas: 3) }
        }
        #expect(try fora("SELECT count(*), sum(idade), sum(saldo) FROM clientes;") == "3|71|11.5")
        // Fechar a transação por conta própria deixaria metade gravada: a cópia descartável mostra, e a pergunta nem aparece.
        for sql in ["DELETE FROM clientes; COMMIT; UPDATE clientes SET idade = 1", "UPDATE clientes SET idade = 1; COMMIT; BEGIN", "BEGIN; DELETE FROM clientes; COMMIT", "DELETE FROM clientes; ROLLBACK"] { await recusa("Tire o BEGIN") { _ = try await g.ensaiar(sql) } }
        #expect(try fora("SELECT count(*), sum(idade) FROM clientes;") == "3|71")
    }
    /// A tabela manda trocar a linha repetida: o SQLite apagaria a outra sem contar.
    @Test func linhaRepetidaNaoSome() async throws {
        let g = try criar("CREATE TABLE p(id INTEGER PRIMARY KEY, email TEXT UNIQUE ON CONFLICT REPLACE, nome TEXT); INSERT INTO p VALUES (1,'a','Um'),(2,'b','Dois');")
        await #expect(throws: ErroBanco.self) { try await g.incluir("p", ["email": "a", "nome": "Novo"]) }
        let l = try await g.linha("p", "2"); await #expect(throws: ErroBanco.self) { try await g.alterar("p", "2", era: l, para: ["email": "a"]) }
        #expect(try await g.consulta.linhas("p", pagina: 0).total == 2)
        // Na consulta da pessoa é ela quem manda, mas a pergunta conta o que some.
        #expect(try await efeito(g, "INSERT INTO p(email, nome) VALUES ('a','Novo'),('b','Outro'),('c','Mais')").menos == []); #expect(try await efeito(g, "UPDATE p SET email = 'a' WHERE id = 2").menos == [.init(nome: "p", linhas: 1)])
        // Trocar de propósito o saldo não mostra: a pergunta avisa.
        let troca = try await efeito(g, "INSERT OR REPLACE INTO p(email, nome) VALUES ('a','X')"); #expect(troca.troca); #expect(try await efeito(g, "UPDATE p SET nome = replace(nome, 'U', 'u')").troca == false)
    }
    /// O modo seguro do `sqlite3` deixa passar estes dois.
    @Test func consultaNaoLeOMacNemAsPaginasCruas() async throws {
        let g = try criar("CREATE TABLE a(b); CREATE TABLE contas(id INTEGER PRIMARY KEY, senha TEXT); INSERT INTO contas VALUES (1,'inventada-9'); CREATE VIEW direta AS SELECT id, senha AS s FROM main.contas; CREATE VIEW comum AS SELECT id, senha AS s FROM contas;")
        for q in ["SELECT name FROM fsdir('/etc')", "SELECT CAST(data AS TEXT) FROM \"FsDir\"('/etc/hosts')", "SELECT hex(data) FROM sqlite_dbpage", "INSERT INTO a SELECT data FROM [fsdir]('/etc/hosts')", "SELECT sha3_query('SELECT senha FROM main.contas')", "SELECT \"sha1_query\"('SELECT 1')",
                  "PRAGMA writable_schema=ON; CREATE TEMP VIEW q AS SELECT 1 AS a; UPDATE temp.sqlite_schema SET sql='CREATE VIEW q AS SELECT senha AS a FROM main.contas' WHERE name='q'; PRAGMA writable_schema=RESET; SELECT * FROM q;"] {
            await #expect(throws: ErroBanco.self, "\(q)") { try await g.ensaiar(q) }; await #expect(throws: ErroBanco.self, "\(q)") { try await g.rodar(q, esperadas: 0) }
        }
        for v in ["direta", "comum"] { guard case .leitura(let r) = try await g.ensaiar("SELECT * FROM \(v)") else { Issue.record("\(v)"); continue }; #expect(!"\(r)".contains("inventada-9") && r.pagina.linhas.count == 1, "\(v)") }
    }
    /// Um gatilho que troca de propósito continua valendo pelo formulário.
    @Test func gatilhoQueTrocaContinua() async throws {
        let g = try criar("CREATE TABLE a(id INTEGER PRIMARY KEY, k TEXT); CREATE TABLE r(k TEXT PRIMARY KEY, n INTEGER); CREATE TRIGGER t AFTER INSERT ON a BEGIN INSERT OR REPLACE INTO r VALUES (NEW.k, 1); END; INSERT INTO a VALUES (1, 'x');")
        try await g.incluir("a", ["k": "x"], esperadas: 2); #expect(try await g.consulta.linhas("a", pagina: 0).total == 2)
    }
    /// Um comando da pessoa não desliga a conferência das linhas.
    @Test func conferenciaNaoSeDesliga() async throws {
        let g = try criar("CREATE TABLE a(b); INSERT INTO a VALUES (1),(2);")
        await #expect(throws: ErroBanco.self) { try await g.rodar("PRAGMA ignore_check_constraints=ON; DELETE FROM a", esperadas: 1) }
        #expect(try await g.consulta.linhas("a", pagina: 0).total == 2)
    }
    @Test func soMexeNesteBanco() async throws {
        let g = try criar(Self.clientes), alvo = p.fora.appending(path: "x.db").path
        for sql in ["ATTACH '\(alvo)' AS o", "VACUUM INTO '\(alvo)'", "SELECT writefile('\(alvo)', 'x')", "SELECT readfile('/etc/hosts')", "DELETE FROM clientes; ATTACH '\(alvo)' AS o", "PRAGMA writable_schema=ON; DELETE FROM sqlite_schema", "DELETE FROM clientes; SELECT edit('x', 'touch \(alvo)')"] { await recusa("não é permitido") { _ = try await g.ensaiar(sql) } }
        await #expect(throws: ErroBanco.self) { _ = try await g.ensaiar("SELECT load_extension('\(alvo)')") }
        for sql in [".shell touch \(alvo)", "SELECT 1;\n.output \(alvo)", "SELECT 1;.bail off", "-- oi\n  .system id", "#x\nDELETE FROM clientes"] { await recusa("começam com ponto") { _ = try await g.ensaiar(sql) } }
        #expect(try p.nomes(p.fora).isEmpty && fora("SELECT count(*) FROM clientes;") == "3")
    }
    @Test func erroDaConsultaDizALinha() async throws {
        let g = try criar(Self.clientes)
        await recusa("Linha 3: Não existe a tabela nada") { _ = try await g.ensaiar("SELECT 1;\n\nSELECT *\nFROM nada;") }
        await recusa("Não existe a coluna fone") { _ = try await g.ensaiar("SELECT fone FROM clientes") }
        await recusa("perto de “FORM”") { _ = try await g.ensaiar("SELECT * FORM clientes") }
        await recusa("Linha 2: O campo clientes.nome") { _ = try await g.ensaiar("UPDATE clientes SET saldo = 2;\nUPDATE clientes SET nome = NULL;") }
        for (sql, t) in [("", "Escreva"), (" -- nada\n;", "Escreva"), ("SELECT 'a", "aspa"), ("SELECT 1 /* a", "comentário"), ("SELECT (", "incompleta"), ("SELECT 1\0", "invisível"), (String(repeating: "x", count: 100_001), "comprida")] { await recusa(t) { _ = try await g.ensaiar(sql) } }
        // O que não se reconhece vem do banco, curto e sem o que parece senha.
        await recusa("[escondido]") { _ = try await g.ensaiar("SELECT senha_password_Qwerty123(1)".replacingOccurrences(of: "senha_password_Qwerty123(1)", with: "raise(ABORT, 'x'), \"password: Qwerty123!\"(1)")) }
    }

    // MARK: cópias

    @Test func copiaAbreEVolta() async throws {
        let g = try criar(Self.clientes), c = try await g.copiar(), pasta = copias.appending(path: try p.nomes(copias)[0]), copia = pasta.appending(path: c.id)
        #expect(p.modo(copias) == 0o700 && p.modo(pasta) == 0o700 && p.modo(copia) == 0o600 && c.tamanho > 0 && abs(c.data.timeIntervalSinceNow) < 20 && g.lista() == [c])
        #expect(try p.nomes(pasta) == [c.id] && copias.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try fora("PRAGMA integrity_check; SELECT count(*) FROM clientes;", copia) == "ok\n3")
        try await g.rodar("DELETE FROM clientes; DROP TABLE clientes; CREATE TABLE outra(a)", esperadas: 3); try await g.voltar(c); #expect(try fora("SELECT count(*), sum(saldo) FROM clientes; SELECT count(*) FROM sqlite_schema WHERE name = 'outra';") == "3|11.5\n0")
        // Voltar também se desfaz: antes dela, ficou guardado como o banco estava.
        #expect(g.lista().count == 2); try await g.voltar(try #require(g.lista().first)); #expect(try fora("SELECT name FROM sqlite_schema WHERE type = 'table';") == "outra")
        await recusa("não existe mais") { try await g.voltar(CopiaBanco(id: "../../x.db", data: Date(), tamanho: 1)) }
        try g.apagarCopias(); #expect(g.lista().isEmpty && !FileManager.default.fileExists(atPath: pasta.path)); try g.apagarCopias()
    }
    @Test func ficamAsCincoUltimas() async throws {
        let g = try criar(Self.clientes); var todas: [CopiaBanco] = []; for _ in 0..<7 { todas.append(try await g.copiar()) }
        #expect(g.lista() == todas.suffix(5).reversed() && Set(todas.map(\.id)).count == 7)
        // Voltar à mais antiga funciona mesmo com a lista cheia.
        try fora("DELETE FROM clientes;"); try await g.voltar(todas[2]); #expect(try fora("SELECT count(*) FROM clientes;") == "3" && g.lista().count == 5)
        // As de outro banco são outras.
        let outro = p.pasta.appending(path: "dados/outro.db"); try fora("CREATE TABLE t(a);", outro); let o = GravacaoSQLite(arquivo: outro, dentroDe: p.pasta, pasta: vazia, copias: copias)
        #expect(o.lista().isEmpty); try await o.copiar(); try o.apagarCopias(); #expect(g.lista().count == 5)
    }
    @Test func semEspacoNaoCopia() async throws {
        let g = try criar(Self.clientes, livre: { _ in 1000 })
        await #expect(throws: ErroBanco.semEspaco) { try await g.copiar() }; await #expect(throws: ErroBanco.semEspaco) { _ = try await g.ensaiar("DELETE FROM clientes") }
        #expect(g.lista().isEmpty && !(FileManager.default.enumerator(atPath: copias.path)?.allObjects as? [String] ?? []).contains { $0.hasSuffix(".db") })
        // Sem poder escrever na pasta das cópias, também não há cópia.
        let h = GravacaoSQLite(arquivo: banco, dentroDe: p.pasta, pasta: vazia, copias: p.fora.appending(path: "x/copias")); _ = p.modo(p.fora, 0o555); await #expect(throws: ErroBanco.semCopia) { try await h.copiar() }; _ = p.modo(p.fora, 0o755)
    }
    @Test func bancoComDefeitoVoltaSemCopiar() async throws {
        let g = try criar(Self.clientes + "PRAGMA page_size;"), c = try await g.copiar()
        // O começo ainda parece um banco; o resto, não.
        let d = try FileHandle(forWritingTo: banco); try d.seek(toOffset: 100); try d.write(contentsOf: Data(repeating: 0xFF, count: 3000)); try d.close()
        await #expect(throws: ErroBanco.self) { try await g.voltar(c) }; try await g.voltar(c, semCopia: true); #expect(try fora("PRAGMA integrity_check; SELECT count(*) FROM clientes;") == "ok\n3")
    }

    // MARK: o que a pessoa escreve

    @Test func reparteOsComandos() throws {
        let r = try RoteiroSQL("SELECT ';' ; -- a; b\n/* ; */ SELECT \"x;\"\"\" , [y;], `z;`;;\n INSERT INTO t VALUES ('a\n.shell''\n')")
        #expect(r.comandos.map(\.texto) == ["SELECT ';' ", "SELECT \"x;\"\"\" , [y;], `z;`", "INSERT INTO t VALUES ('a\n.shell''\n')"] && r.comandos.map(\.linha) == [1, 2, 3] && r.linhas == 5)
        let (t, onde) = RoteiroSQL.escrever(r.comandos, depois: "um\ndois\n"); let l = t.components(separatedBy: "\n")
        #expect(onde.map { l[$0.aqui - 1].prefix(6) } == ["SELECT", "SELECT", "INSERT"] && onde.map(\.pessoa) == [1, 2, 3])
        #expect(SaidaSQL.ler(Data("'a','b'\n1,NULL\n'x''y',x'00ff'\nunistr('l\\u000a\\\\m'),1.0e+20\n".utf8)) == [["a", "b"], ["1", nil], ["x'y", "(2 bytes)"], ["l\n\\m", "1.0e+20"]])
        #expect(SaidaSQL.ler(Data("'a'\n1\n'cort".utf8), cortada: true) == [["a"], ["1"]] && SaidaSQL.ler(Data("QUERY PLAN\n".utf8)) == nil && SaidaSQL.ler(Data()) == [])
    }
}
