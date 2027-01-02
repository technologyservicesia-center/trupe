import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Mudar os dados do banco pela tela. Só bancos e senhas inventados.
extension RolagemTestes {
    private typealias Aberta = (m: ModeloPainel, e: EspacoProjeto, w: NSWindow, h: NSView, u: URL)
    private func abrirBanco(_ l: Double = 960, _ a: Double = 640, claro: Bool = temaDaRodada == .light, ligado: Bool = true, tabela: String? = "pedidos", antes sql: String = "") async throws -> Aberta {
        let (m, e, w, h) = try await abrirLoja(l, a, claro: claro, git: false, ligado: ligado), f = e.ferramentas, u = try #require(f.retrato.arquivosBanco.first)
        if !sql.isEmpty { try noBanco(e, sql) }
        f.atual = .banco; try await pausarLoja(); await f.abrirBanco(u)
        if let tabela { f.escolher("d \(u.path) \(tabela)"); try await esperarLoja("os dados") { f.dados != nil } }
        return (m, e, w, h, u)
    }
    /// Faz de outro programa. A Trupe pode estar relendo a tabela: ele espera a vez em vez de desistir.
    @discardableResult private func noBanco(_ e: EspacoProjeto, _ sql: String) throws -> String { try rodarNaLoja("/usr/bin/sqlite3", ["-init", "/dev/null", "dados/loja.db"], e.pasta, ".timeout 5000\n" + sql).trimmingCharacters(in: .newlines) }
    private func campo(_ x: EstadoMexerBanco, _ n: String) throws -> CampoBanco { try #require(x.ficha?.era.campos.first { $0.nome == n }) }
    /// O "sim" da pergunta que está na tela.
    private func sim(_ m: ModeloPainel, _ x: EstadoMexerBanco, _ acao: String) async throws {
        try await esperarLoja("a pergunta \(acao)") { m.pergunta != nil }; let p = try #require(m.pergunta); #expect(p.acao == acao); let v = x.vez; m.fecharPergunta(); p.fazer(); try await esperarLoja(acao) { x.vez > v && x.fazendo == nil || m.pergunta != nil }
    }
    private func copias(_ m: ModeloPainel) -> [String] { ((FileManager.default.enumerator(atPath: m.armazem.raiz.appending(path: "copias-banco").path)?.allObjects as? [String]) ?? []).filter { $0.hasSuffix(".db") } }

    @Test func fotosBancoEscuro960() async throws { try await fotosDoBanco(false, 960) }
    @Test func fotosBancoEscuro1900() async throws { try await fotosDoBanco(false, 1900) }
    @Test func fotosBancoClaro960() async throws { try await fotosDoBanco(true, 960) }
    @Test func fotosBancoClaro1900() async throws { try await fotosDoBanco(true, 1900) }
    private func fotosDoBanco(_ claro: Bool, _ l: Double) async throws {
        guard ProcessInfo.processInfo.environment["FOTOS"] != nil else { return }
        let s = "banco-\(Int(l))-\(claro ? "claro" : "escuro")"
        let (m, e, w, h, u) = try await abrirBanco(l, l == 960 ? 640 : 1054, claro: claro, tabela: nil, antes: "CREATE TABLE produtos(id INTEGER PRIMARY KEY, nome TEXT NOT NULL, preco REAL, estoque INTEGER DEFAULT 0, descricao TEXT, foto BLOB, criado_em DATETIME DEFAULT CURRENT_TIMESTAMP, categoria_id INTEGER REFERENCES pedidos(id), com_desconto AS (preco * 0.9), token_loja TEXT); INSERT INTO produtos(nome, preco, estoque, descricao, foto, criado_em, categoria_id, token_loja) VALUES ('Caneca azul', 39.9, 12, 'Caneca de porcelana, 300 ml.' || char(10) || 'Pode ir ao micro-ondas.', x'0011', '2026-12-01 10:00:00', 1, 'inventado'), ('Caderno', 25, 40, NULL, NULL, '2026-12-02 11:30:00', 2, NULL);"), f = e.ferramentas, x = e.mexerBanco
        try await pausarLoja(400); try foto(h, "\(s)-1-aberto")
        f.escolher("d \(u.path) produtos"); try await esperarLoja("os dados") { f.dados != nil }; try await pausarLoja(400); try foto(h, "\(s)-2-linhas")
        await m.abrirLinha(e, u, "produtos", "1"); try await pausarLoja(400); try foto(h, "\(s)-3-linha")
        x.escrever(try campo(x, "preco"), "42,5"); x.escrever(try campo(x, "token_loja"), "outro-inventado"); x.escrever(try campo(x, "descricao"), "Caneca de louça"); try await pausarLoja(400); try foto(h, "\(s)-4-mudada")
        x.escrever(try campo(x, "preco"), "42.5"); m.gravarFicha(e); try await pausarLoja(500); try foto(h, "\(s)-5-pergunta"); try await sim(m, x, "Gravar"); try await pausarLoja(500); try foto(h, "\(s)-6-gravada")
        await m.abrirLinha(e, u, "produtos", nil); try await pausarLoja(400); try foto(h, "\(s)-7-nova"); m.sairDaFicha(e)
        x.aba = .consulta; x.sql[u] = "SELECT cliente, total, total * 2 AS dobro\nFROM pedidos\nWHERE total > 100\nORDER BY total DESC;"; m.rodarConsulta(e, u); try await esperarLoja("a consulta") { x.resposta != nil }; try await pausarLoja(400); try foto(h, "\(s)-8-consulta")
        x.sql[u] = "UPDATE pedidos SET total = total + 5;"; m.rodarConsulta(e, u); try await esperarLoja("a pergunta") { m.pergunta != nil }; try await pausarLoja(500); try foto(h, "\(s)-9-perigo"); m.fecharPergunta()
        x.sql[u] = "SELECT *\nFROM pedido;"; m.rodarConsulta(e, u); try await esperarLoja("o erro") { x.recado != nil }; try await pausarLoja(400); try foto(h, "\(s)-10-erro")
        x.aba = .copias; x.recado = nil; try await pausarLoja(400); try foto(h, "\(s)-11-copias")
        await fecharLoja(m, w)
    }

    // MARK: uma linha

    /// O caminho todo pelo mouse: clicar na linha, escrever, gravar e só então mudar o banco, já com a cópia feita.
    @Test func linhaMudaSoDepoisDoSim() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco
        try await clicar(w, 700, 280); try await esperarLoja("o formulário") { x.ficha != nil }; #expect(try x.ficha?.chave == "1" && x.texto(campo(x, "cliente")) == "Cliente 1" && !x.podeGravar)
        let mau = "Zé'); DROP TABLE pedidos; --\n  agora: 1"; x.escrever(try campo(x, "cliente"), mau); x.escrever(try campo(x, "total"), "77"); try await pausarLoja()
        try await clicar(w, 909, 160); let p = try #require(m.pergunta); #expect(p.acao == "Gravar" && !p.perigo && p.texto.contains("Muda 1 linha de “pedidos”") && p.trecho?.contains("total\n  antes: 10\n  agora: 77") == true && p.trecho?.contains("--\n        agora: 1") == true)
        // Cancelar não grava nem copia, e o que foi escrito continua.
        m.fecharPergunta(); try await pausarLoja(); #expect(try noBanco(e, "SELECT cliente, total FROM pedidos WHERE id = 1;") == "Cliente 1|10" && copias(m).isEmpty && x.ficha?.mudou == true)
        m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(try noBanco(e, "SELECT cliente, total, typeof(total), (SELECT count(*) FROM pedidos) FROM pedidos WHERE id = 1;") == "\(mau)|77|integer|120" && x.recado?.certo == true && x.ficha == nil)
        #expect(copias(m).count == 1 && x.copias[u]?.count == 1); try await esperarLoja("a linha relida") { e.ferramentas.dados?.linhas.first == ["1", mau, "77"] }
        // Na mesma abertura, a segunda gravação não faz outra cópia.
        await m.abrirLinha(e, u, "pedidos", "2"); x.escrever(try campo(x, "total"), "5"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(copias(m).count == 1)
        // Outro programa gravou: a cópia de antes já não serve, e a pergunta diz que vem outra.
        try noBanco(e, "UPDATE pedidos SET cliente = 'De fora' WHERE id = 9;"); await m.abrirLinha(e, u, "pedidos", "2"); x.escrever(try campo(x, "total"), "8"); m.gravarFicha(e); #expect(m.pergunta?.texto.contains("Antes, a Trupe guarda") == true); try await sim(m, x, "Gravar"); #expect(copias(m).count == 2)
        // Fechar e abrir de novo conta como outra abertura.
        e.ferramentas.fecharBanco(u); x.fechou(u); await e.ferramentas.abrirBanco(u); await m.abrirLinha(e, u, "pedidos", "2"); x.escrever(try campo(x, "total"), "6"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(copias(m).count == 3)
        await fecharLoja(m, w)
    }
    @Test func linhaNovaEExcluida() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco
        try await clicar(w, 884, 160); try await esperarLoja("o formulário") { x.ficha != nil }; #expect(x.ficha?.chave == nil && x.podeGravar)
        // Sem o que é obrigatório, o banco recusa e o formulário continua aberto.
        x.escrever(try campo(x, "total"), "9"); m.gravarFicha(e); #expect(m.pergunta?.trecho == "total: 9"); try await sim(m, x, "Incluir"); #expect(x.recado?.texto.contains("pedidos.cliente não pode ficar vazio") == true && x.ficha != nil)
        x.escrever(try campo(x, "cliente"), "Nova"); m.gravarFicha(e); try await sim(m, x, "Incluir"); #expect(try noBanco(e, "SELECT * FROM pedidos WHERE id > 120;") == "121|Nova|9")
        // A tela vai para o fim da tabela, onde ela entrou.
        try await esperarLoja("a última página") { x.pagina == 2 && e.ferramentas.dados?.linhas.last == ["121", "Nova", "9"] }
        await m.abrirLinha(e, u, "pedidos", "121"); try await pausarLoja(); try await clicar(w, 850, 160); let p = try #require(m.pergunta); #expect(p.perigo && p.acao == "Excluir" && p.texto.contains("Sai 1 linha") && p.trecho == "id: 121\ncliente: Nova\ntotal: 9")
        try await sim(m, x, "Excluir"); #expect(try noBanco(e, "SELECT count(*), max(id) FROM pedidos;") == "120|120" && x.ficha == nil)
        await fecharLoja(m, w)
    }
    @Test func senhaTrocaSemAparecer() async throws {
        let (m, e, w, _, u) = try await abrirBanco(tabela: "clientes"), x = e.mexerBanco
        await m.abrirLinha(e, u, "clientes", "1"); let c = try campo(x, "senha"); #expect(c.valor == .oculto && x.texto(c).isEmpty && !x.vazio(c))
        x.escrever(c, "outra-inventada"); m.gravarFicha(e); let p = try #require(m.pergunta); #expect(p.trecho == "senha\n  antes: •••\n  agora: valor novo, que não aparece aqui" && !p.texto.contains("inventada"))
        try await sim(m, x, "Gravar"); #expect(try noBanco(e, "SELECT senha FROM clientes;") == "outra-inventada\nx"); try await esperarLoja("a linha relida") { e.ferramentas.dados?.linhas.first == ["1", "Bia", "•••"] }
        // Esvaziar é possível; apagar o que ia escrever é desistir.
        await m.abrirLinha(e, u, "clientes", "1"); x.escrever(c, "a"); x.escrever(c, ""); #expect(!x.podeGravar); x.esvaziar(c, true); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(try noBanco(e, "SELECT senha IS NULL FROM clientes WHERE id = 1;") == "1")
        x.sql[u] = "SELECT senha AS s FROM clientes WHERE id = 2"; m.rodarConsulta(e, u); try await esperarLoja("a consulta") { x.resposta != nil }; #expect(x.resposta?.dados.pagina.linhas == [["•••"]])
        await fecharLoja(m, w)
    }
    @Test func camposVaziosENumeros() async throws {
        let (m, e, w, _, u) = try await abrirBanco(antes: "CREATE TABLE n(id INTEGER PRIMARY KEY, preco REAL, qtd INT NOT NULL, nota TEXT); INSERT INTO n VALUES (1, 2.5, 3, 'oi'), (2, NULL, 1, NULL);"), x = e.mexerBanco
        e.ferramentas.escolher("d \(u.path) n"); await m.abrirLinha(e, u, "n", "1"); let preco = try campo(x, "preco"), qtd = try campo(x, "qtd"), nota = try campo(x, "nota")
        x.escrever(preco, "10,5"); #expect(x.aviso(preco)?.texto.contains("10.5") == true && x.podeGravar); x.escrever(preco, ""); #expect(x.vazio(preco) && x.aviso(preco) == nil)
        x.escrever(qtd, ""); #expect(x.aviso(qtd)?.impede == true && !x.podeGravar); m.gravarFicha(e); #expect(m.pergunta == nil); x.escrever(qtd, "3"); #expect(x.ficha?.novos.keys.sorted() == ["preco"])
        x.escrever(nota, ""); #expect(!x.vazio(nota) && x.aviso(nota) != nil); x.esvaziar(nota, true); #expect(x.vazio(nota)); x.esvaziar(nota, false); #expect(x.texto(nota) == "oi")
        x.escrever(nota, ""); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(try noBanco(e, "SELECT preco IS NULL, qtd, nota = '' FROM n WHERE id = 1;") == "1|3|1")
        await fecharLoja(m, w)
    }
    /// A linha mudou por fora: nada é gravado, e o que a pessoa escreveu não se perde.
    @Test func mudouPorForaRele() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco
        await m.abrirLinha(e, u, "pedidos", "3"); x.escrever(try campo(x, "cliente"), "Meu"); try noBanco(e, "UPDATE pedidos SET total = 999 WHERE id = 3;")
        m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(x.recado?.reler == true && x.ficha?.mudou == true); #expect(try noBanco(e, "SELECT cliente FROM pedidos WHERE id = 3;") == "Cliente 3")
        await m.relerFicha(e); #expect(try x.texto(campo(x, "total")) == "999" && x.texto(campo(x, "cliente")) == "Meu"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(try noBanco(e, "SELECT cliente, total FROM pedidos WHERE id = 3;") == "Meu|999")
        await m.abrirLinha(e, u, "pedidos", "4"); x.escrever(try campo(x, "total"), "1"); try noBanco(e, "DELETE FROM pedidos WHERE id = 4;"); await m.relerFicha(e); #expect(x.ficha == nil && x.recado?.texto.contains("não existe mais") == true)
        await fecharLoja(m, w)
    }
    /// A primeira tentativa não grava: ela só descobre quantas linhas o banco mudaria junto.
    @Test func outrasLinhasTemOutraPergunta() async throws {
        let (m, e, w, _, u) = try await abrirBanco(antes: "CREATE TABLE itens(id INTEGER PRIMARY KEY, p INT REFERENCES pedidos(id) ON DELETE CASCADE); INSERT INTO itens(p) VALUES (5), (5), (6);"), x = e.mexerBanco
        await m.abrirLinha(e, u, "pedidos", "5"); m.excluirFicha(e); try await sim(m, x, "Excluir"); let p = try #require(m.pergunta); #expect(p.titulo == "São 3 linhas ao todo" && p.perigo && p.texto.contains("mais 2 linhas")); #expect(try noBanco(e, "SELECT count(*) FROM itens;") == "3")
        try await sim(m, x, "Excluir assim mesmo"); #expect(try noBanco(e, "SELECT (SELECT count(*) FROM itens), (SELECT count(*) FROM pedidos);") == "1|119" && x.recado?.certo == true)
        await fecharLoja(m, w)
    }
    @Test func sairSemGravarPergunta() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco, f = e.ferramentas
        await m.abrirLinha(e, u, "pedidos", "1"); try await pausarLoja(); try await clicar(w, 810, 160); #expect(x.ficha == nil && m.pergunta == nil)
        await m.abrirLinha(e, u, "pedidos", "1"); x.escrever(try campo(x, "total"), "3"); try await pausarLoja()
        // Outra tabela da lista: a pergunta vem antes.
        try await clicar(w, 400, 267); let p = try #require(m.pergunta); #expect(p.perigo && x.ficha != nil && f.tabela == "d \(u.path) pedidos"); m.fecharPergunta()
        // Ir ao código e voltar não perde o que foi escrito, e os dados da tabela somem nesse meio.
        f.atual = .codigo; try await pausarLoja(500); #expect(f.dentro.isEmpty && f.dados == nil && x.ficha?.mudou == true); f.atual = .banco; try await esperarLoja("o banco de volta") { f.dentro[u] != nil }; #expect(x.texto(try campo(x, "total")) == "3")
        m.sairDaFicha(e) { f.escolher("d \(u.path) clientes"); x.trocou() }; let q = try #require(m.pergunta); m.fecharPergunta(); q.fazer(); #expect(x.ficha == nil && f.tabela == "d \(u.path) clientes")
        // Sem nada escrito, sair da tela esquece tudo.
        await m.abrirLinha(e, u, "clientes", "1"); f.atual = .codigo; try await pausarLoja(500); #expect(x.ficha == nil && copias(m).isEmpty)
        await fecharLoja(m, w)
    }

    /// Fechar o banco no meio de uma gravação: ela termina, e a próxima abertura ainda ganha a cópia dela.
    @Test func fecharNoMeioDaGravacao() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco
        await m.abrirLinha(e, u, "pedidos", "1"); x.escrever(try campo(x, "total"), "3"); m.gravarFicha(e); let p = try #require(m.pergunta); m.fecharPergunta(); p.fazer(); while x.fazendo == nil { await Task.yield() }
        // Já está gravando: sair agora não pergunta nem descarta.
        m.sairDaFicha(e); #expect(m.pergunta == nil && x.ficha != nil); x.esquecer(); try await esperarLoja("a gravação") { x.fazendo == nil }
        #expect(!x.jaGuardou(u) && copias(m).count == 1); #expect(try noBanco(e, "SELECT total FROM pedidos WHERE id = 1;") == "3")
        await m.abrirLinha(e, u, "pedidos", "1"); x.escrever(try campo(x, "total"), "4"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(x.jaGuardou(u) && copias(m).count == 2)
        await fecharLoja(m, w)
    }

    // MARK: a consulta

    @Test func consultaLeSemPerguntaEMudaComPergunta() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco
        try await clicar(w, 677, 203); #expect(x.aba == .consulta); x.sql[u] = "SELECT id, cliente FROM pedidos;"; try await pausarLoja(); try await clicar(w, 902, 357); try await esperarLoja("a consulta") { x.resposta != nil }
        #expect(m.pergunta == nil && x.resposta?.dados.pagina.linhas.count == 120 && x.resposta?.dados.pagina.colunas == ["id", "cliente"] && copias(m).isEmpty)
        // A pergunta traz o SQL inteiro e o tanto certo de linhas.
        let sql = "UPDATE pedidos SET total = 0 WHERE id <= 40; -- \u{202E}zerar\nDELETE FROM clientes"; x.sql[u] = sql; m.rodarConsulta(e, u); try await esperarLoja("a pergunta") { m.pergunta != nil }
        let p = try #require(m.pergunta); #expect(p.titulo == "Mudar 42 linhas?" && p.perigo && p.trecho == sql.replacingOccurrences(of: "\u{202E}", with: "⟨U+202E⟩")); #expect(try noBanco(e, "SELECT count(*) FROM pedidos WHERE total = 0;") == "0" && copias(m).isEmpty)
        try await sim(m, x, "Rodar"); try await esperarLoja("o fim") { x.recado != nil }; #expect(try noBanco(e, "SELECT (SELECT count(*) FROM pedidos WHERE total = 0), (SELECT count(*) FROM clientes);") == "40|0" && copias(m).count == 1 && x.recado?.certo == true)
        // O banco mudou enquanto a pessoa decidia: o tanto já não é o da pergunta.
        x.sql[u] = "DELETE FROM pedidos WHERE total = 0"; m.rodarConsulta(e, u); try await esperarLoja("a pergunta") { m.pergunta != nil }; #expect(m.pergunta?.titulo == "Mudar 40 linhas?"); try noBanco(e, "UPDATE pedidos SET total = 0 WHERE id = 100;")
        try await sim(m, x, "Rodar"); try await esperarLoja("a recusa") { x.recado != nil }; #expect(x.recado?.texto.contains("41 linhas") == true); #expect(try noBanco(e, "SELECT count(*) FROM pedidos;") == "120")
        // O que não mudaria nada nem pergunta, e um erro diz o porquê.
        x.sql[u] = "UPDATE pedidos SET total = 1 WHERE id = 9999"; m.rodarConsulta(e, u); try await esperarLoja("o recado") { x.recado != nil }; #expect(m.pergunta == nil && x.recado?.texto.contains("não mudaria nenhuma linha") == true)
        x.sql[u] = ".shell id"; m.rodarConsulta(e, u); try await esperarLoja("a recusa") { x.recado?.texto.contains("ponto") == true }; #expect(m.pergunta == nil)
        // As tabelas novas aparecem na lista, e a que sai é dita na pergunta.
        x.sql[u] = "CREATE TABLE nova(a); DROP TABLE pedidos"; m.rodarConsulta(e, u); try await esperarLoja("a pergunta") { m.pergunta != nil }; #expect(m.pergunta?.texto.contains("Sai a tabela “pedidos”, com 120 linhas.") == true && m.pergunta?.texto.contains("Entra a tabela “nova”.") == true)
        try await sim(m, x, "Rodar"); try await esperarLoja("as tabelas") { e.ferramentas.dentro[u]?.map(\.nome) == ["clientes", "nova"] }
        await fecharLoja(m, w)
    }

    // MARK: cópias

    @Test func voltaComoEstavaEApagaAsCopias() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco
        x.sql[u] = "DELETE FROM pedidos WHERE id > 10"; m.rodarConsulta(e, u); try await sim(m, x, "Rodar"); #expect(try noBanco(e, "SELECT count(*) FROM pedidos;") == "10")
        try await clicar(w, 761, 203); #expect(x.aba == .copias); x.recado = nil; try await pausarLoja(400); try await clicar(w, 904, 324); let p = try #require(m.pergunta); #expect(p.perigo && p.acao == "Voltar como estava")
        try await sim(m, x, "Voltar como estava"); try await esperarLoja("a volta") { x.recado?.certo == true }; #expect(try noBanco(e, "SELECT count(*) FROM pedidos;") == "120" && copias(m).count == 2 && x.copias[u]?.count == 2)
        x.recado = nil; try await pausarLoja(400); try await clicar(w, 929, 252); let q = try #require(m.pergunta); #expect(q.perigo && q.acao == "Apagar" && q.texto.contains("As 2 cópias")); m.fecharPergunta(); q.fazer(); try await esperarLoja("apagar") { x.copias[u]?.isEmpty == true }
        #expect(copias(m).isEmpty); #expect(try noBanco(e, "SELECT count(*) FROM pedidos;") == "120")
        // Sem cópia nenhuma, a próxima gravação faz outra antes.
        x.recado = nil; x.aba = .linhas; await m.abrirLinha(e, u, "pedidos", "1"); x.escrever(try campo(x, "total"), "3"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(copias(m).count == 1)
        await fecharLoja(m, w)
    }
    @Test func semCopiaNaoGrava() async throws {
        let (m, e, w, _, u) = try await abrirBanco(), x = e.mexerBanco
        // Um arquivo no lugar da pasta das cópias.
        try Data().write(to: m.armazem.raiz.appending(path: "copias-banco")); await m.abrirLinha(e, u, "pedidos", "1"); x.escrever(try campo(x, "total"), "3"); m.gravarFicha(e); try await sim(m, x, "Gravar")
        #expect(x.recado?.texto.contains("cópia") == true && x.recado?.certo == false && x.ficha?.mudou == true); #expect(try noBanco(e, "SELECT total FROM pedidos WHERE id = 1;") == "10")
        await fecharLoja(m, w)
    }
    /// As travas do banco não atravessam para a máquina do Docker: em modo WAL, com o container deste projeto no ar, gravar poderia estragar o arquivo.
    @Test func containerNoArNaoGravaEmWAL() async throws {
        let (m, e, w, _, u) = try await abrirBanco(antes: "PRAGMA journal_mode=WAL; UPDATE pedidos SET total = 11 WHERE id = 1;"), x = e.mexerBanco; #expect(x.motor(u).comWAL)
        await m.abrirLinha(e, u, "pedidos", "1"); x.escrever(try campo(x, "total"), "3"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(x.recado?.texto.contains("“loja-app-1”") == true && copias(m).isEmpty)
        // Parado, ou de outro projeto, não atrapalha.
        let ps = m.casa.appending(path: "ps.json"), t = try String(contentsOf: ps, encoding: .utf8); try Data(t.replacingOccurrences(of: #""running","Status":"Up 3 hours""#, with: #""exited","Status":"Exited (0) 1 hour ago""#).utf8).write(to: ps)
        m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(x.recado?.certo == true); #expect(try noBanco(e, "SELECT total FROM pedidos WHERE id = 1;") == "3" && copias(m).count == 1)
        await fecharLoja(m, w)
    }
}
