import Foundation
import Testing
@testable import PainelCore

/// Só bancos inventados, em pasta temporária.
@Suite(.timeLimit(.minutes(1))) struct ConsultaSQLiteTestes {
    let p: ProjetoDeTeste, vazia: URL
    init() throws { p = try ProjetoDeTeste(); vazia = p.base.appending(path: "vazia"); try FileManager.default.createDirectory(at: vazia, withIntermediateDirectories: true) }
    func criar(_ sql: String, em nome: String = "dados/loja.db") throws -> ConsultaSQLite {
        let u = p.pasta.appending(path: nome); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let x = Process(), e = Pipe(); x.executableURL = URL(filePath: "/usr/bin/sqlite3"); x.arguments = ["-init", "/dev/null", u.path]; x.standardInput = e; x.standardOutput = FileHandle.nullDevice
        try x.run(); try e.fileHandleForWriting.write(contentsOf: Data(sql.utf8)); try e.fileHandleForWriting.close(); x.esperarFim()
        return ConsultaSQLite(arquivo: u, dentroDe: p.pasta, pasta: vazia)
    }
    func vizinhos() throws -> [String] { try p.nomes(p.pasta.appending(path: "dados")) }

    @Test func tabelasELinhas() async throws {
        let c = try criar("""
        CREATE TABLE clinicas(id INTEGER PRIMARY KEY, nome TEXT NOT NULL);
        CREATE TABLE "pessoas ""x"" ' ; --"(id INTEGER PRIMARY KEY, nome TEXT, clinica_id INT REFERENCES clinicas(id), foto BLOB, saldo REAL, "a""b" TEXT, dobro AS (saldo * 2));
        CREATE VIEW visao AS SELECT * FROM clinicas; CREATE VIRTUAL TABLE busca USING fts5(x); CREATE TABLE vazia(a);
        INSERT INTO "pessoas ""x"" ' ; --"(id, nome, clinica_id, foto, saldo, "a""b") VALUES (1, 'Ação "1"' || char(10) || 'x', 7, x'00ff10', 1.5, NULL), (2, '', NULL, NULL, 2.25, 'b');
        """)
        let t = try await c.tabelas()
        #expect(t.map(\.nome) == ["clinicas", "pessoas \"x\" ' ; --", "vazia"] && t.allSatisfy { $0.arquivo == "dados/loja.db" && $0.linha == 0 })
        #expect(t[0].colunas == [.init("id", "INTEGER", detalhe: "chave"), .init("nome", "TEXT", detalhe: "obrigatório")] && t[1].colunas[2] == .init("clinica_id", "INT", detalhe: "liga em clinicas"))
        let r = try await c.linhas(t[1].nome, pagina: 0)
        #expect(r.total == 2 && r.colunas == ["id", "nome", "clinica_id", "foto", "saldo", "a\"b", "dobro"])
        #expect(r.linhas == [["1", "Ação \"1\"\nx", "7", "(3 bytes)", "1.5", nil, "3.0"], ["2", "", nil, nil, "2.25", "b", "4.5"]])
        #expect(try await c.linhas("vazia", pagina: 0) == PaginaBanco(colunas: ["a"], linhas: [], total: 0, chaves: []))
        #expect(try vizinhos() == ["loja.db"] && p.nomes(vazia).isEmpty)
    }
    @Test func paginasDe50ECampoDe500() async throws {
        let c = try criar("CREATE TABLE t(n INT, texto TEXT); WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < 120) INSERT INTO t SELECT i, printf('%.*c', 498 + i, 'é') FROM s;")
        let a = try await c.linhas("t", pagina: 0), b = try await c.linhas("t", pagina: 2)
        #expect(a.total == 120 && a.linhas.count == 50 && b.linhas.count == 20 && b.linhas.first?.first == "101")
        #expect(a.linhas[1][1]?.count == 500 && a.linhas[2][1]?.count == 501 && a.linhas[2][1]?.hasSuffix("…") == true)
        for (n, certa) in [(3, []), (.max, []), (-1, a.linhas)] { #expect(try await c.linhas("t", pagina: n).linhas == certa, "\(n)") }
    }
    @Test func colunasDeSenhaNuncaSaem() async throws {
        let c = try criar("""
        CREATE TABLE usuarios(id INT, email TEXT, senha_hash TEXT, "tokenAcesso" TEXT, cpf TEXT, api_key TEXT, "Chave Pix" TEXT);
        INSERT INTO usuarios VALUES (1, 'a@b.c', 'inventada', 'inventada', 'inventada', NULL, 'inventada');
        CREATE TABLE ajustes(chave TEXT, valor TEXT); INSERT INTO ajustes VALUES ('smtp_senha', 'inventada');
        """)
        let u = try await c.linhas("usuarios", pagina: 0), a = try await c.linhas("ajustes", pagina: 0)
        #expect(u.linhas == [["1", "a@b.c", "•••", "•••", "•••", nil, "•••"]] && a.linhas == [["•••", "•••"]])
        func esconde(_ c: TabelaBanco.Coluna, _ outra: String) -> Bool { ConsultaSQLite.esconde(c, entre: [.init(outra, "TEXT"), c]) }
        #expect(esconde(.init("value", "varchar(9)"), "Name") && esconde(.init("valor", ""), "nome") && esconde(.init("valor", "INTEGER"), "chave"))
        #expect(!esconde(.init("valor", "TEXT"), "id") && !esconde(.init("valor", "NUMERIC(10,2)"), "nome"))
        #expect(esconde(.init("option_value", "longtext"), "option_name") && esconde(.init("meta_value", "TEXT"), "meta_key") && !esconde(.init("option_value", "INTEGER"), "option_name") && !esconde(.init("meta_value", "TEXT"), "option_name"))
    }

    // MARK: só leitura

    /// Aberto do jeito comum, um banco em WAL ganharia dois arquivos ao lado.
    @Test func bancoEmWALNaoGanhaArquivos() async throws {
        let c = try criar("PRAGMA journal_mode=WAL; CREATE TABLE t(a); INSERT INTO t VALUES (1);"), u = p.pasta.appending(path: "dados/loja.db")
        for f in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: u.path + f) }
        let antes = try Data(contentsOf: u)
        #expect(try await c.linhas("t", pagina: 0).linhas == [["1"]] && vizinhos() == ["loja.db"] && Data(contentsOf: u) == antes)
        // Gravação pela metade, sem o arquivo que a organiza: abrir teria de criá-lo.
        try Data(repeating: 1, count: 100).write(to: URL(filePath: u.path + "-wal"))
        await #expect(throws: ErroBanco.ocupado) { _ = try await c.tabelas() }
        #expect(try vizinhos() == ["loja.db", "loja.db-wal"])
    }
    @Test func leJuntoComQuemEstaUsando() async throws {
        let c = try criar("PRAGMA journal_mode=WAL; CREATE TABLE t(a); INSERT INTO t VALUES (1);"), u = p.pasta.appending(path: "dados/loja.db")
        let x = Process(), e = Pipe(), s = Pipe(); x.executableURL = URL(filePath: "/usr/bin/sqlite3"); x.arguments = ["-init", "/dev/null", u.path]; x.standardInput = e; x.standardOutput = s
        try x.run(); try e.fileHandleForWriting.write(contentsOf: Data("PRAGMA wal_autocheckpoint=0;\nINSERT INTO t VALUES (2);\nSELECT 'pronto';\n".utf8))
        var visto = ""; while !visto.contains("pronto") { let d = s.fileHandleForReading.availableData; if d.isEmpty { break }; visto += String(decoding: d, as: UTF8.self) }
        let antes = try ["", "-wal"].map { try Data(contentsOf: URL(filePath: u.path + $0)) }
        #expect(try await c.linhas("t", pagina: 0).linhas == [["1"], ["2"]])
        #expect(try ["", "-wal"].map { try Data(contentsOf: URL(filePath: u.path + $0)) } == antes && antes[1].count > 0)
        try e.fileHandleForWriting.close(); x.esperarFim()
    }

    // MARK: hostis

    @Test func soTabelasDaLista() async throws {
        let c = try criar("CREATE TABLE t(a);")
        for n in ["", "x", "T", "sqlite_schema", "t\" UNION SELECT 1 --", "t;.shell id", "t\n.shell id"] { await #expect(throws: ErroBanco.semTabela) { _ = try await c.linhas(n, pagina: 0) } }
    }
    @Test func nomesFeitosParaEnganar() async throws {
        let c = try criar("CREATE TABLE \"a\n.shell touch \(p.fora.path)/x\n\"(b); CREATE TABLE ok(\"c\n.quit\" INT, \"${x}\" INT, \"'); --\" INT, \"$(id)\" INT); INSERT INTO ok VALUES (1, 2, 3, 4);")
        #expect(try await c.tabelas().map(\.nome) == ["ok"])
        #expect(try await c.linhas("ok", pagina: 0) == PaginaBanco(colunas: ["${x}", "'); --", "$(id)"], linhas: [["2", "3", "4"]], total: 1, chaves: ["1"]))
        #expect(try p.nomes(p.fora).isEmpty)
    }
    @Test func soArquivosDoProjeto() async throws {
        _ = try criar("CREATE TABLE t(a);"); let real = p.pasta.appending(path: "dados/loja.db"), fora = p.fora.appending(path: "f.db")
        try FileManager.default.copyItem(at: real, to: fora)
        func ler(_ u: URL) async throws { _ = try await ConsultaSQLite(arquivo: u, dentroDe: p.pasta, pasta: vazia).tabelas() }
        let atalho = try p.atalho("a.db", para: fora)
        for u in [atalho, fora, p.pasta.appending(path: "../fora/f.db"), p.pasta.appending(path: "nada.db"), p.pasta] { await #expect(throws: ErroBanco.fora, "\(u.path)") { try await ler(u) } }
        let segredo = p.pasta.appending(path: ".env"); try FileManager.default.copyItem(at: real, to: segredo)
        for u in [segredo, try p.criar("texto.db", "nada disso"), try p.criar("vazio.db", ""), p.pasta.appending(path: "dados")] { await #expect(throws: ErroBanco.naoEBanco, "\(u.path)") { try await ler(u) } }
        // O nome do arquivo entra num endereço: nada nele pode virar opção.
        let torto = p.pasta.appending(path: "-a b?mode=rwc&x#%20ç.db"); try FileManager.default.copyItem(at: real, to: torto); try await ler(torto)
        #expect(try p.nomes().contains("-a b?mode=rwc&x#%20ç.db"))
    }
    @Test func bancoComDefeitoOuPesado() async throws {
        let ruim = try p.criar("ruim.db", DetectorProjetoTestes.sqlite + Data(repeating: 0xFF, count: 5000))
        await #expect(throws: ErroBanco.falhou) { _ = try await ConsultaSQLite(arquivo: ruim, dentroDe: p.pasta, pasta: vazia).tabelas() }
        // 200 colunas cheias passam de 2 MB: vem menos de cada uma.
        let n = 1...200
        let c = try criar("CREATE TABLE larga(\(n.map { "c\($0)" }.joined(separator: ","))); WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < 60) INSERT INTO larga SELECT \(n.map { _ in "printf('%.*c', 600, 'x')" }.joined(separator: ",")) FROM s;")
        let r = try await c.linhas("larga", pagina: 0); #expect(r.linhas.count == 50 && r.linhas[0].count == 200 && r.linhas[0][0]?.count == 61)
        // Uma coluna calculada que nunca termina: o prazo encerra.
        let lento = try criar("CREATE TABLE t(a); INSERT INTO t VALUES (1); ALTER TABLE t ADD COLUMN b AS (instr(printf('%.*c', 5000000, 'a'), printf('%.*c', 500000, 'a') || 'b'));", em: "dados/lento.db")
        let k = ContinuousClock(), antes = k.now
        await #expect(throws: ErroBanco.demorou) { _ = try await lento.linhas("t", pagina: 0) }
        #expect(k.now - antes < .seconds(15))
    }
}
