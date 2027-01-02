import Foundation
import Testing
@testable import PainelCore

/// Contra bancos de verdade, com dados inventados. Só roda com `BANCO_REAL` apontando para `Tests/BancoReal`, com o Compose dela recém-subido; o jeito está no `CLAUDE.md`.
/// Os outros testes usam programas de mentira, que aceitam qualquer SQL. Aqui, cada gravação é conferida por fora, sem passar pela Trupe.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BANCO_REAL"] != nil)) struct BancoRealTestes {
    /// O motor de um serviço do Compose, e uma ligação direta ao banco dele. Com "$ " na frente, é um comando no container.
    private func abrir(_ s: String) async throws -> (BancoContainer, @Sendable (String) -> String) {
        let raiz = URL(filePath: ProcessInfo.processInfo.environment["BANCO_REAL"]!), pg = s.hasPrefix("pg"), c = "trupe-teste-real-\(s)-1", dono = s == "pg17a" ? "dona" : "loja", senha = s.hasSuffix("r") ? "inventada-3" : "inventada-2"
        let docker = DockerMac(ambiente: ["HOME": NSHomeDirectory()], pasta: try pastaNova()), b = try await BancoContainer.achar(URL(string: "container://trupe-teste-real/\(c)")!, projeto: raiz, docker: docker)
        let programa = try #require(DockerMac.localizar(NSHomeDirectory()))
        return (b, { sql in
            let p = Process(), o = Pipe(); p.executableURL = programa; p.standardOutput = o; p.standardError = o
            p.arguments = sql == "registro" ? ["logs", c] : ["exec", c] + (sql.hasPrefix("$ ") ? ["sh", "-c", String(sql.dropFirst(2))] : pg ? ["psql", "-U", dono, "vendas", "-At", "-F", "|", "-c", sql] : [s.hasPrefix("my") ? "mysql" : "mariadb", "-uroot", "-p" + senha, "--default-character-set=utf8mb4", "vendas", "-Ne", sql])
            try! p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return String(decoding: d, as: UTF8.self).split(separator: "\n").filter { !$0.contains("Using a password") }.joined(separator: "⏎").replacingOccurrences(of: "\t", with: "|")
        })
    }
    /// O que ela disse: "gravou 2", "gravou ?", "pergunta 120", "leu 3" ou o erro.
    private func disse(_ f: () async throws -> Any) async -> String {
        do {
            switch try await f() {
            case let m as BancoContainer.Mudanca: switch m { case .gravada(let n): return "gravou \(n.map(String.init) ?? "?")"; case .perguntar(let e): return "pergunta \(e.linhas)\(e.naHora ? " na hora" : "")" + (e.saem + e.menos).map { " −\($0.nome):\($0.linhas)" }.joined() + e.entram.map { " +\($0)" }.joined() }
            case let t as BancoContainer.Tentativa: switch t { case .lida(let r): return "leu " + r.pagina.linhas.map { $0.map { $0 ?? "∅" }.joined(separator: "|") }.joined(separator: "⏎"); case .perguntar(let d, let a): return "perguntaria\(d ? "" : ", sem volta")\(a.isEmpty ? "" : " (\(a.count))")" }
            case let x: return "\(x)"
            }
        } catch { return "erro: \(error.localizedDescription)" }
    }

    @Test(.timeLimit(.minutes(3)), arguments: ["pg18", "pg17", "pg16", "my84", "maria11"]) func tudo(_ s: String) async throws {
        let (b, verdade) = try await abrir(s), pg = s.hasPrefix("pg"), nada = " Nada foi gravado."
        func confere(_ obtido: String, _ esperado: String, _ q: String, linha: SourceLocation = #_sourceLocation) { #expect(obtido == esperado, "\(s): \(q)", sourceLocation: linha) }
        func le(_ q: String, _ esperado: String, linha: SourceLocation = #_sourceLocation) async { confere(await disse { try await b.tentar(q) }, esperado, q, linha: linha) }
        /// Roda, confere o que ela disse e olha o banco. Com `sim`, aceita a segunda pergunta e confere de novo.
        func muda(_ q: String, _ esperado: String, _ olha: String, _ fica: String, sim: (String, String)? = nil, linha: SourceLocation = #_sourceLocation) async throws {
            var e: EfeitoSQL?; confere(await disse { let m = try await b.mudar(q); if case .perguntar(let x) = m { e = x }; return m }, esperado, q, linha: linha); confere(verdade(olha), fica, "\(q) → \(olha)", linha: linha)
            guard let sim else { return }; let x = try #require(e, "\(s): \(q)", sourceLocation: linha); confere(await disse { try await b.mudar(q, aceita: x) }, sim.0, "sim: \(q)", linha: linha); confere(verdade(olha), sim.1, "sim: \(q) → \(olha)", linha: linha)
        }
        func altera(_ t: String, _ k: String, _ para: [String: String?], _ esperado: String, _ olha: String, _ fica: String, linha: SourceLocation = #_sourceLocation) async { confere(await disse { try await b.alterar(t, k, era: try await b.linha(t, k), para: para, esperadas: 1); return "gravou" }, esperado, "\(t) \(para)", linha: linha); confere(verdade(olha), fica, "\(t) \(para) → \(olha)", linha: linha) }

        // MARK: ver
        let nomes = try await b.tabelas().map(\.nome); #expect(Set(["clientes", "pedidos", "soltos", "Notas Novas", "itens", "semchave", "registro", "vigiada", "contas", "resumo"]).isSubset(of: nomes) && !nomes.contains("medidas_1"))
        let c = try await b.linhas("clientes", pagina: 0); #expect(c.total == 120 && c.chaves?.first == "[\"1\"]" && c.linhas[0][3] == "•••" && c.linhas[0].last == "(2 bytes)")
        let dificil = "dois\nlinhas\t\"aspas\" 'x' \\ fim"; #expect(try await b.linhas("soltos", pagina: 0).linhas == [["1", "um"], ["2", dificil], ["3", nil], ["4", ""], ["5", "NULL"]])
        #expect(try await b.linhas("Notas Novas", pagina: 0).linhas == [["1", "Ana", "x"]]); #expect(try await b.linhas("resumo", pagina: 0).linhas == [["aberto", "200", "20100.00"]]); #expect(try await b.linhas("semchave", pagina: 0).chaves == nil)
        #expect(await disse { try await b.linhas("contas", pagina: 0) } == "erro: Esta vista lê uma tabela que tem senha, e por isso não aparece aqui.")
        await le("SELECT id, nome, senha FROM clientes ORDER BY id LIMIT 1", "leu 1|Cliente 1|•••"); await le("WITH x AS (SELECT * FROM clientes) SELECT senha FROM x LIMIT 1", "leu •••"); await le("SELECT count(*) FROM clientes WHERE senha IS NOT NULL", "leu 120")
        await le("SELECT dados FROM pedidos WHERE id = 7", "leu {\"nota\": 7, \"token\": \"•••\"}"); await le("SELECT nope FROM clientes", "erro: Não existe a coluna nope."); await le("SELECT nome FROM clientes WHERE senha = 'segredo-1'", "erro: A coluna senha fica escondida aqui, e por isso não dá para filtrar, juntar, ordenar nem contar por ela. Use outra coluna.")
        #expect(await disse { try await b.tentar("SELECT repeat('x', 12000000) AS t") } == "erro: Esta página é grande demais para mostrar aqui.")
        if pg {
            await le("SELECT * FROM longe WHERE id = 1", "leu 1|um"); await le("SELECT jsonb_object_keys(dados) FROM outra.avisos", "leu nome⏎senha"); await le("SELECT DISTINCT ON (cliente_id) cliente_id, total FROM pedidos ORDER BY cliente_id, id DESC LIMIT 1", "leu 1|180.00")
            await le("SELECT apagar_tudo()", "perguntaria (1)"); await le("SELECT dblink_exec('dbname=vendas user=loja', 'DELETE FROM soltos')", "perguntaria (2)"); #expect(await disse { try await b.tentar("SELECT uuid_generate_v4()") }.count == 40)
            _ = verdade("CREATE FOREIGN TABLE disfarce (id int, apelido text OPTIONS (column_name 'senha')) SERVER aqui OPTIONS (table_name 'clientes')"); await le("SELECT * FROM disfarce", "erro: Esta tabela traz de outro banco uma senha com outro nome, e por isso não aparece aqui."); _ = verdade("DROP FOREIGN TABLE disfarce")
        } else {
            await le("SELECT JSON_KEYS(dados) FROM pedidos LIMIT 1", "leu [\"nota\", \"token\"]"); await le("SELECT * FROM outra.avisos", "erro: Por aqui a consulta só lê o banco do projeto, e não os outros que estão no mesmo container.")
            #expect(await disse { try await b.tentar("SHOW CREATE TABLE clientes") }.contains("`senha` varchar(80) DEFAULT NULL,")); await le("DROP TABLE soltos", "perguntaria, sem volta")
        }

        // MARK: uma linha
        let mau = "Zé'); DROP TABLE pedidos; -- \"x\" $$ `y` 日本 👩‍👧 %s :a"
        await altera("clientes", "[\"1\"]", ["nome": mau, "saldo": "77.25"], "gravou", "SELECT nome, saldo, senha FROM clientes WHERE id = 1", "\(mau)|77.25|segredo-1")
        await altera("clientes", "[\"2\"]", ["senha": "nova'1", "email": Optional<String>.none], "gravou", "SELECT senha, email IS NULL FROM clientes WHERE id = 2", "nova'1|" + (pg ? "t" : "1"))
        await altera("clientes", "[\"4\"]", ["nome": Optional<String>.none], "erro: O campo nome não pode ficar vazio." + nada, "SELECT nome FROM clientes WHERE id = 4", "Cliente 4")
        for x in ["abc", "99999999999.99"] { await altera("clientes", "[\"4\"]", ["saldo": x], "erro: Um dos valores não serve para o tipo do campo." + nada, "SELECT saldo FROM clientes WHERE id = 4", "6.00") }
        await altera("pedidos", "[\"1\"]", ["estado": "pago", "total": "9.5"], "gravou", "SELECT estado, total, dobro FROM pedidos WHERE id = 1", "pago|9.50|19.00"); await altera("pedidos", "[\"3\"]", ["estado": "xyz"], "erro: Um dos valores não serve para o tipo do campo." + nada, "SELECT estado FROM pedidos WHERE id = 3", "aberto")
        await altera("Notas Novas", "[\"1\"]", ["de quem": "Bia", "select": "y"], "gravou", pg ? "SELECT * FROM \"Notas Novas\"" : "SELECT * FROM `Notas Novas`", "1|Bia|y"); await altera("itens", "[\"1\",\"y\"]", ["b": "z", "qtd": "9"], "gravou", "SELECT * FROM itens ORDER BY a, b", "1|x|5⏎1|z|9")
        await altera("pedidos", "[\"3\"]", ["cliente_id": "9999"], "erro: Esta linha está ligada a outra tabela: ou ela aponta para uma linha que não existe, ou outras linhas ainda dependem dela." + nada, "SELECT cliente_id FROM pedidos WHERE id = 3", "4")
        let velha = try await b.linha("soltos", "[\"4\"]"); _ = verdade("UPDATE soltos SET nome = 'de fora' WHERE id = 4"); #expect(await disse { try await b.alterar("soltos", "[\"4\"]", era: velha, para: ["nome": "x"], esperadas: 1) } == "erro: Esta linha mudou ou foi excluída enquanto você editava." + nada && verdade("SELECT nome FROM soltos WHERE id = 4") == "de fora")
        try await b.incluir("clientes", ["nome": mau], esperadas: 1); confere(verdade("SELECT nome, saldo FROM clientes WHERE id = 121"), "\(mau)|0.00", "incluir")
        #expect(await disse { try await b.incluir("soltos", ["id": "1", "nome": "segredo-log-1"], esperadas: 1) }.hasPrefix("erro: Já existe uma linha com um valor que não pode se repetir"))
        try await b.excluir("soltos", "[\"5\"]", era: try await b.linha("soltos", "[\"5\"]"), esperadas: 1); confere(verdade("SELECT count(*) FROM soltos"), "4", "excluir")
        // Uma ligação e um gatilho mudam outras linhas: o Postgres conta todas, e o MySQL só avisa.
        let c5 = "SELECT (SELECT count(*) FROM clientes WHERE id = 5), (SELECT count(*) FROM pedidos WHERE cliente_id = 5)", l5 = try await b.linha("clientes", "[\"5\"]"); #expect((l5.aviso == nil) == pg)
        if pg { confere(await disse { try await b.excluir("clientes", "[\"5\"]", era: l5, esperadas: 1) }, "erro: A mudança atingiria 5 linhas, e não o que estava na pergunta." + nada, "ligação"); confere(verdade(c5), "1|4", "ligação") }
        try await b.excluir("clientes", "[\"5\"]", era: l5, esperadas: pg ? 5 : 1); confere(verdade(c5), "0|0", "ligação"); try await b.alterar("vigiada", "[\"1\"]", era: try await b.linha("vigiada", "[\"1\"]"), para: ["v": "10"], esperadas: pg ? 2 : 1); confere(verdade("SELECT v, (SELECT count(*) FROM registro) FROM vigiada WHERE id = 1"), "10|1", "gatilho")

        // MARK: comandos
        let soma = "SELECT count(*), sum(saldo) FROM clientes", um = "SELECT nome FROM soltos WHERE id = 1"; _ = verdade("UPDATE clientes SET saldo = 1")
        try await muda("UPDATE clientes SET saldo = 5 WHERE id = 7", "gravou 1", soma, "120|124.00"); try await muda("UPDATE clientes SET saldo = 5 WHERE id = 7777", "gravou 0", soma, "120|124.00"); try await muda("UPDATE clientes SET saldo = 2", "pergunta 120", soma, "120|124.00", sim: ("gravou 120", "120|240.00"))
        try await muda("UPDATE soltos SET nome = 'a' WHERE id = 1; UPDATE soltos SET nome = 'b' WHERE id = 3", "pergunta 2", um, "um", sim: ("gravou 2", "a")); try await muda("UPDATE soltos SET nome = 'c' WHERE id = 1; UPDATE sumida SET a = 1", "erro: Não existe a tabela sumida neste banco." + nada, um, "a")
        try await muda("UPDATE soltos SET nome = 'c' WHERE id = 1; COMMIT", "erro: Tire o BEGIN, o COMMIT e o ROLLBACK: a Trupe já grava tudo de uma vez, ou nada.", um, "a")
        try await muda("INSERT INTO soltos VALUES (1, 'segredo-log-2')", "erro: Já existe uma linha com um valor que não pode se repetir\(pg ? " (soltos_pkey)" : "")." + nada, um, "a"); try await muda("DELETE FROM pedidos WHERE id > 190", "pergunta 10", "SELECT count(*) FROM pedidos WHERE id > 190", "10", sim: ("gravou 10", "0"))
        // Entre a pergunta e o sim, outro programa gravou: pergunta de novo.
        guard case .perguntar(let antes) = try await b.mudar("UPDATE soltos SET nome = 'todos'") else { Issue.record("gravou"); return }; _ = verdade("INSERT INTO soltos VALUES (77, 'chegou')"); confere(await disse { try await b.mudar("UPDATE soltos SET nome = 'todos'", aceita: antes) }, "pergunta 5", "mudou no meio"); confere(verdade(um), "a", "mudou no meio")
        if pg {
            let ha = "SELECT count(*) FROM pg_tables WHERE tablename = 'nova'"
            try await muda("CREATE TABLE nova AS SELECT * FROM soltos", "pergunta 5 +nova", ha, "0", sim: ("gravou 5", "1")); try await muda("TRUNCATE nova", "pergunta 0 −nova:5", "SELECT count(*) FROM nova", "5", sim: ("gravou ?", "0")); try await muda("DROP TABLE nova", "pergunta 0 −nova:0", ha, "1", sim: ("gravou ?", "0"))
            try await muda("DROP TABLE clientes CASCADE", "pergunta 0 −clientes:120", "SELECT count(*) FROM clientes", "120"); try await muda("TRUNCATE medidas", "pergunta 0 −medidas:300", "SELECT count(*) FROM medidas", "300"); try await muda("SELECT apagar_tudo()", "pergunta 5", "SELECT count(*) FROM soltos", "5")
            try await muda("UPDATE longe SET nome = 'fdw' WHERE id = 1", "gravou ?", um, "fdw"); try await muda("SELECT dblink_exec('dbname=vendas user=loja', 'UPDATE soltos SET nome = ''dblink'' WHERE id = 1')", "gravou ?", um, "dblink")
            try await muda("SELECT setval('clientes_id_seq', 800); SELECT 1 / 0", "erro: O banco respondeu: division by zero. O resto foi desfeito, mas o que vale na hora pode já ter mudado o banco.", "SELECT last_value FROM clientes_id_seq", "800")
            try await muda("DO $$ BEGIN UPDATE soltos SET nome = 'do'; COMMIT; END $$", "erro: Tire o BEGIN, o COMMIT e o ROLLBACK: a Trupe já grava tudo de uma vez, ou nada." + nada, um, "dblink"); try await muda("VACUUM soltos", "erro: Este comando só roda sozinho, fora de uma gravação da Trupe. Use o terminal do container, em Containers." + nada, um, "dblink")
            // O dblink age antes da pergunta, e a pergunta diz isso.
            try await muda("SELECT dblink_exec('dbname=vendas user=loja', 'INSERT INTO registro (o_que) VALUES (''d'')'); UPDATE clientes SET saldo = 3", "pergunta 120 na hora", "SELECT count(*), (SELECT count(*) FROM registro WHERE o_que = 'd') FROM clientes WHERE saldo = 3", "0|1", sim: ("gravou 120", "120|2"))
            try await muda("DO $$ BEGIN PERFORM dblink_exec('dbname=vendas user=loja', 'INSERT INTO registro (o_que) VALUES (''e'')'); UPDATE clientes SET saldo = 4; END $$", "pergunta 120 na hora", "SELECT count(*), (SELECT count(*) FROM registro WHERE o_que = 'e') FROM clientes WHERE saldo = 4", "0|1", sim: ("gravou 120", "120|2"))
            // Uma função que grava por fora parece leitura: a Trupe pergunta antes, e nada roda até o sim.
            let anotou = "SELECT count(*) FROM registro WHERE o_que = 'funcao'"
            for q in ["SELECT sincronizar()", "SELECT indireta()", "SELECT atomica()", "SELECT exportar()"] { await le(q, "perguntaria (2)") }; confere(verdade(anotou), "0", "as funções esperam o sim")
            await le("SELECT dobro(2), gen_random_uuid() IS NULL", "leu 4|f"); await le("SELECT soma_toda(id) = sum(id) FROM soltos", "leu t"); await le("SELECT count(*) FROM clientes WHERE parecido(nome, 'Cliente 11%')", "leu 11")
            try await muda("SELECT indireta()", "gravou ?", anotou, "1"); try await muda("DO $$ BEGIN UPDATE longe SET nome = 'bloco' WHERE id = 1; END $$", "gravou ?", um, "bloco"); await le("DO $$ BEGIN UPDATE longe SET nome = 'x'; END $$", "perguntaria (1)")
            try await muda("CREATE INDEX i ON soltos (nome)", "pergunta 0", "SELECT count(*) FROM pg_indexes WHERE indexname = 'i'", "0", sim: ("gravou ?", "1"))
        } else {
            try await muda("REPLACE INTO soltos VALUES (1, 'trocado')", "pergunta 2", um, "a", sim: ("gravou 2", "trocado")); try await muda("SET @a = 'v'; UPDATE soltos SET nome = @a WHERE id = 1", "gravou 1", um, "v"); try await muda("DELETE FROM soltos WHERE id = 1 RETURNING id", "erro: Tire o RETURNING: com ele a Trupe não consegue contar as linhas antes de gravar.", um, "v")
            try await muda("CREATE TABLE nova (a int) ENGINE=MyISAM", "gravou ?", "SHOW TABLES LIKE 'nova'", "nova"); await le("UPDATE soltos SET nome = 'w' WHERE id = 1", "perguntaria, sem volta"); try await muda("DROP TABLE nova", "gravou ?", "SHOW TABLES LIKE 'nova'", ""); try await muda("DROP TABLE nova", "erro: Não existe a tabela nova neste banco.", "SELECT 1", "1")
            // O procedimento grava uma linha e só depois falha: ela fica.
            try await muda("CALL fechar()", "erro: Não existe a tabela falta neste banco. Uma parte do comando pode já ter valido.", "SELECT count(*) FROM registro WHERE o_que = 'fechar'", "1")
            await #expect { _ = try await b.mudar("CALL nada()") } throws: { !"\($0)".contains("já ter valido") }
            // O MariaDB tira as que existem e só então reclama; o MySQL 8 não tira nenhuma.
            _ = verdade("CREATE TABLE p1 (a int)"); try await muda("DROP TABLE p1, p2", "erro: Não existe a tabela p2 neste banco. Uma parte do comando pode já ter valido.", "SHOW TABLES LIKE 'p1'", s == "maria11" ? "" : "p1")
            if s == "maria11" {
                _ = verdade("CREATE TABLE historica (id int PRIMARY KEY, nome text) WITH SYSTEM VERSIONING; INSERT INTO historica VALUES (1, 'a'), (2, 'b')"); #expect(try await b.linhas("historica", pagina: 0).linhas == [["1", "a"], ["2", "b"]])
                await altera("historica", "[\"1\"]", ["nome": "c"], "gravou", "SELECT nome FROM historica ORDER BY id", "c⏎b"); try await muda("UPDATE historica SET nome = 'd'", "pergunta 2", "SELECT nome FROM historica ORDER BY id", "c⏎b", sim: ("gravou 2", "d⏎d"))
            }
        }

        // MARK: o que dá errado
        let l1 = try await b.linha("soltos", "[\"1\"]"), era = verdade(um), preso = Task.detached { verdade("BEGIN; UPDATE soltos SET nome = 'preso' WHERE id = 1; SELECT \(pg ? "pg_sleep" : "SLEEP")(8); ROLLBACK") }; try await Task.sleep(for: .seconds(1))
        confere(await disse { try await b.alterar("soltos", "[\"1\"]", era: l1, para: ["nome": "meu"], esperadas: 1) }, "erro: Outro programa está usando estas linhas agora. Tente de novo daqui a pouco." + nada, "presa"); _ = await preso.value; confere(verdade(um), era, "presa")
        let cai = Task { await disse { try await b.mudar("UPDATE soltos SET nome = 'queda' WHERE id = 1 AND \(pg ? "pg_sleep(8) IS NOT NULL" : "SLEEP(8) = 0")") } }; try await Task.sleep(for: .seconds(2))
        if pg { _ = verdade("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE pid <> pg_backend_pid() AND query LIKE '%queda%'") } else { for n in verdade("SELECT id FROM information_schema.processlist WHERE info LIKE '%queda%' AND info NOT LIKE '%processlist%'").split(separator: "⏎") { _ = verdade("KILL \(n)") } }
        confere(await cai.value, "erro: O banco não disse se gravou, e pode ainda estar gravando. Veja nele se a mudança valeu antes de tentar de novo.", "queda"); confere(verdade(um), era, "queda")
        #expect(!verdade("registro").contains("segredo-log"), "o banco anotou no registro o que a pessoa escreveu")
    }
    /// Imagem `alpine`, só o usuário root, e a senha guardada num arquivo.
    @Test(arguments: ["pg17a", "my84r", "maria11r"]) func outrosJeitosDeConfigurar(_ s: String) async throws {
        let (b, verdade) = try await abrir(s); #expect(try await b.tabelas().map(\.nome) == ["soltos", "tarde"]); #expect(try await b.linhas("soltos", pagina: 0).linhas == [["1", "um"], ["2", "dois"]])
        try await b.alterar("soltos", "[\"1\"]", era: try await b.linha("soltos", "[\"1\"]"), para: ["nome": "novo"], esperadas: 1); #expect(verdade("SELECT nome FROM soltos WHERE id = 1") == "novo"); #expect(await disse { try await b.mudar("UPDATE soltos SET nome = 'x'") } == "pergunta 2")
    }
    /// Passa de um minuto: é o prazo da Trupe. Depois dele, nada fica rodando no container.
    @Test(.timeLimit(.minutes(3)), arguments: ["pg17a", "my84r", "maria11r"]) func prazo(_ s: String) async throws {
        let (b, verdade) = try await abrir(s), pg = s.hasPrefix("pg")
        async let leu = disse { try await b.tentar(pg ? "SELECT count(*) FROM (SELECT 1 FROM pg_class a, pg_class b, pg_class c, pg_class d) x" : "SELECT count(*) FROM information_schema.columns a, information_schema.columns b, information_schema.columns c, information_schema.columns d") }
        async let mudou = disse { try await b.mudar("UPDATE tarde SET nome = 'tarde' WHERE id = 1 AND \(pg ? "pg_sleep(200) IS NOT NULL" : "SLEEP(200) = 0")") }
        #expect(await leu == "erro: O banco demorou demais para responder."); #expect(await mudou == "erro: " + (pg ? "O banco demorou demais para responder." : "O banco não disse se gravou, e pode ainda estar gravando. Veja nele se a mudança valeu antes de tentar de novo.")); try await Task.sleep(for: .seconds(2))
        #expect(verdade("SELECT nome FROM tarde WHERE id = 1") == "um"); let sobra = verdade("$ for p in /proc/[0-9]*; do cat $p/comm 2>/dev/null; done").split(separator: "⏎"); #expect(sobra.allSatisfy { !["psql", "mysql", "mariadb", "timeout"].contains($0) }, "\(sobra)")
    }
}
