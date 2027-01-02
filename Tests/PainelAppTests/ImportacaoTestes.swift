import Foundation
import PainelCore
import Testing
@testable import PainelApp

@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct ImportacaoTestes {
    let raiz = PastaDeTeste.nova("puxar")
    func gravar(_ caminho: String, _ t: String) throws {
        let u = raiz.appending(path: caminho)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(t.utf8).write(to: u)
    }
    func conversa(_ id: String, _ titulo: String, _ mensagens: [String] = ["oi"], quando: Double = 1000, pasta: String = "/tmp") throws {
        try gravar("Library/Application Support/Claude/claude-code-sessions/c/o/local_\(id).json",
                   #"{"sessionId":"local_\#(id)","cliSessionId":"s-\#(id)","cwd":"\#(pasta)","title":"\#(titulo)","lastActivityAt":\#(quando)}"#)
        try gravar(".claude/projects/p/s-\(id).jsonl", mensagens.enumerated().map { #"{"type":"user","uuid":"\#(id)-\#($0)","timestamp":"\#($0)","message":{"content":"\#($1)"}}"# }.joined(separator: "\n"))
    }
    func modelo() throws -> ModeloPainel {
        try FileManager.default.createDirectory(at: raiz.appending(path: "Cerebro"), withIntermediateDirectories: true)
        let falso = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "claude-falso.py")
        return try ModeloPainel(casa: raiz, raiz: raiz.appending(path: "dados"), base: raiz.appending(path: "Cerebro"),
                                pastaAgentes: raiz.appending(path: "agentes"), executavel: falso, cofre: CofreTeste())
    }
    func resumo(_ m: ModeloPainel) -> ResumoImportacao? { if case .pronta(let r) = m.importacao { r } else { nil } }

    @Test func conectarTrazOrganizaECriaAgentes() async throws {
        try conversa("1", "Financeiro erro", ["um", "dois"], quando: 3000); try conversa("2", "Financeiro tela", quando: 2000, pasta: "/pasta/que/sumiu"); try conversa("3", "Solta pergunta", quando: 9000)
        let m = try modelo()
        await m.conectar()
        #expect(m.verImportacao && m.canais.map(\.titulo) == ["Solta pergunta", "Financeiro erro", "Financeiro tela"] && m.canais.map(\.agente) == [nil, "financeiro", "financeiro"])
        // O do Marketing chega sozinho ao abrir e não recebe conversa.
        #expect(m.agentesDeConversa.map(\.nome) == ["financeiro"] && m.canais[1].fantasia == m.canais[2].fantasia && m.canais[0].fantasia != m.canais[1].fantasia)
        #expect(m.estado(m.canais[1].id).itens.map(\.texto) == ["um", "dois"] && m.canais[2].pasta == raiz.path)
        #expect(resumo(m)?.total == 3 && resumo(m)?.equipes.map(\.agente) == ["financeiro", ""] && resumo(m)?.equipes.map(\.novo) == [true, false])
        // O World mostra os mesmos do menu, mais a faxineira, que é fixa.
        #expect(Set(m.fichas.map(\.id)) == Set(GrupoCanais.agrupar(m.canais).map(\.id) + [ModeloPainel.faxineira]))
        #expect(try modelo().canais == m.canais)
    }
    @Test func naoRepeteNemVoltaOQueFoiApagado() async throws {
        try conversa("1", "Financeiro a"); try conversa("2", "Solta b")
        let m = try modelo(); await m.conectar()
        m.importacao = nil; m.verImportacao = false
        m.apagar(try #require(m.canais.first { $0.agente == nil }?.id))
        await m.conectar()
        #expect(m.canais.count == 1 && m.importacao == nil && !m.verImportacao)
        // Uma nova, de agente que já existe, chega sem abrir janela.
        try conversa("3", "Financeiro c"); await m.conectar()
        #expect(m.canais.count == 2 && m.importacao == nil && !m.verImportacao)
        // Quando cria agente, conta para a pessoa.
        try conversa("4", "Videos d"); await m.conectar()
        #expect(m.verImportacao && resumo(m)?.equipes.map(\.agente) == ["videos"])
        await m.fecharTudo()
    }
    @Test func continuaNumaCopiaEDepoisNaPropria() async throws {
        try conversa("1", "Solta a")
        let m = try modelo(); await m.conectar()
        let id = m.canais[0].id
        for _ in 0..<2 {
            m.enviar("oi", para: id)
            for _ in 0..<300 where m.estado(id).trabalhando { try await Task.sleep(for: .milliseconds(20)) }
            #expect(m.canal(id)?.sessao == "copia-de-s-1" && m.estado(id).itens.last?.tipo == .claude, "\(String(describing: m.canal(id))) \(m.estado(id).itens.suffix(2))")
            await m.fecharTudo()
        }
        // Continuada aqui, não é mais trocada pela versão de fora.
        try conversa("1", "Solta a", ["oi", "x", "y", "z", "w", "v", "u"], quando: 9_999_999); await m.conectar()
        #expect(m.canais.count == 1 && !m.estado(id).itens.contains { $0.texto == "z" })
        m.recomecar(id)
        #expect(m.canal(id)?.sessao == nil && m.canal(id)?.origem?.sessao == nil && m.canal(id)?.origem?.id == "local_1")
    }
    @Test func janelaAbertaNoMeioSempreTermina() async throws {
        try conversa("1", "Financeiro a")
        let m = try modelo(); await m.conectar()
        for nova in [false, true] {
            m.importacao = nil; m.verImportacao = false
            if nova { try conversa("2", "Financeiro b") }
            var t = Task { await m.puxarConversas() }
            // Sem nada novo, a procura pode acabar antes de esta tarefa ter a vez: começa outra.
            while m.importacao == nil { await Task.yield(); if m.importacao == nil, !m.puxando { t = Task { await m.puxarConversas() } } }
            // Clicou no andamento, ou em "Puxar agora", enquanto vinha em silêncio.
            if nova { m.verImportacao = true } else { await m.puxarConversas(pedido: true) }
            await t.value
            #expect(resumo(m)?.total == (nova ? 1 : 0) && m.verImportacao)
        }
    }
    @Test func falhaNaPrimeiraVezApareceMesmoComAJanelaFechada() async throws {
        try conversa("1", "Financeiro a")
        let m = try modelo(); try Data().write(to: m.armazem.raiz.appending(path: "vazia/quebra-organizar"))
        let t = Task { await m.conectar() }
        while !m.verImportacao { try await Task.sleep(for: .milliseconds(5)) }
        m.verImportacao = false  // "Continuar usando"
        await t.value
        #expect(m.verImportacao && m.importacao?.andando == false && resumo(m) == nil)
    }
    @Test func naoDuplicaSemOArquivoDeControle() async throws {
        try conversa("1", "Financeiro a")
        try gravar(".claude/projects/p/terminal.jsonl", #"{"type":"user","uuid":"t1","timestamp":"1","cwd":"/tmp","entrypoint":"cli","message":{"content":"solta"}}"#)
        let m = try modelo(); await m.conectar()
        #expect(m.canais.count == 2)
        try FileManager.default.removeItem(at: m.armazem.raiz.appending(path: "importadas.json"))
        // E a do terminal foi aberta depois no app do Claude.
        try gravar("Library/Application Support/Claude/claude-code-sessions/c/o/local_9.json", #"{"sessionId":"local_9","cliSessionId":"terminal","cwd":"/tmp","title":"Outra","lastActivityAt":1}"#)
        await m.conectar()
        #expect(m.canais.count == 2)
        // Continuada lá, com sessão nova: o canal acompanha.
        try gravar("Library/Application Support/Claude/claude-code-sessions/c/o/local_9.json", #"{"sessionId":"local_9","cliSessionId":"nova","priorCliSessionIds":["terminal"],"cwd":"/tmp","title":"Outra","lastActivityAt":9999999999999}"#)
        try gravar(".claude/projects/p/nova.jsonl", #"{"type":"user","uuid":"t2","timestamp":"2","message":{"content":"mais uma"}}"#)
        await m.conectar()
        let c = try #require(m.canais.first { $0.origem?.id == "terminal" })
        #expect(m.canais.count == 2 && c.origem?.sessao == "nova" && m.estado(c.id).itens.map(\.texto) == ["solta", "mais uma"])
        await m.fecharTudo()
    }
    @Test func oQueFoiEscritoAquiNaoSome() async throws {
        try conversa("1", "Solta a", ["um"])
        let m = try modelo(); await m.conectar()
        let id = m.canais[0].id
        m.enviar("não saiu", para: id); m.parar(id)
        for _ in 0..<300 where m.estado(id).trabalhando { try await Task.sleep(for: .milliseconds(20)) }
        #expect(m.canal(id)?.sessao == nil)
        try conversa("1", "Solta a", ["um", "dois", "três", "quatro", "cinco"], quando: 9_999_999); await m.conectar()
        #expect(m.estado(id).itens.contains { $0.texto == "não saiu" })
        await m.fecharTudo()
    }
    @Test func janelaEsperaAVez() throws {
        let m = try modelo(); m.verImportacao = true
        #expect(m.abertura && !m.mostraImportacao)
        m.abertura = false; #expect(m.mostraImportacao)
        m.novoCanal = true; #expect(!m.mostraImportacao)
        m.novoCanal = false; m.configuracoes = true; #expect(!m.mostraImportacao)
    }
    @Test func senhaDoCofreSaiDaConversaTrazida() async throws {
        try conversa("1", "Solta a", ["use palavrasecreta por favor"])
        let m = try modelo(); await m.conectar()
        let id = m.canais[0].id
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "palavrasecreta") == nil)
        m.alterar(id) { $0.acessos = ["ACESSO_XY"] }
        m.enviar("oi", para: id)
        for _ in 0..<300 where m.estado(id).trabalhando { try await Task.sleep(for: .milliseconds(20)) }
        await m.fecharTudo()
        #expect(try modelo().armazem.historico(id).first?.texto.contains("palavrasecreta") == false)
    }
    @Test func passarParaOutroAgenteMantemAConversa() async throws {
        try conversa("1", "Financeiro a"); try conversa("2", "Solta b")
        let m = try modelo(); await m.conectar()
        let id = try #require(m.canais.first { $0.agente == nil }?.id), dele = try #require(m.canais.first { $0.agente == "financeiro" })
        m.enviar("oi", para: id)
        m.passar(id, para: "financeiro")
        #expect(m.canal(id)?.agente == nil)  // ocupado, não muda no meio
        for _ in 0..<300 where m.estado(id).trabalhando { try await Task.sleep(for: .milliseconds(20)) }
        let itens = m.estado(id).itens, sessao = m.canal(id)?.sessao
        m.passar(id, para: "financeiro")
        #expect(m.canal(id)?.agente == "financeiro" && m.canal(id)?.fantasia == dele.fantasia && m.estado(id).sessao == nil)
        #expect(m.estado(id).itens == itens && m.canal(id)?.sessao == sessao && sessao != nil)
        #expect(try modelo().canal(id)?.agente == "financeiro")
        await m.fecharTudo()
    }
    @Test func atualizaQuemAndouLaFora() async throws {
        try conversa("1", "Solta a", ["um"])
        let m = try modelo(); await m.conectar()
        let id = m.canais[0].id
        try conversa("1", "Solta a", ["um", "dois"], quando: 5000); await m.conectar()
        #expect(m.estado(id).itens.map(\.texto) == ["um", "dois"] && m.canais.count == 1 && m.canal(id)?.atualizado == Date(timeIntervalSince1970: 5))
        await m.fecharTudo()
        #expect(try modelo().estado(id).itens.count == 2)
    }
    @Test func semRespostaDoClaudeNadaSePerde() async throws {
        try conversa("1", "Financeiro a")
        let m = try modelo()
        let trava = m.armazem.raiz.appending(path: "vazia/quebra-organizar")
        try Data().write(to: trava)
        await m.conectar()
        #expect(m.canais.isEmpty && m.verImportacao && m.agentesDeConversa.isEmpty)
        if case .falhou = m.importacao {} else { Issue.record("devia avisar") }
        try FileManager.default.removeItem(at: trava)
        await m.puxarConversas(pedido: true)
        #expect(m.canais.map(\.agente) == ["financeiro"])
    }
    @Test func trazSemSeparar() async throws {
        try conversa("1", "Financeiro a"); try conversa("2", "Videos b")
        let m = try modelo(); await m.puxarConversas(pedido: true, semOrganizar: true)
        #expect(m.canais.count == 2 && m.canais.allSatisfy { $0.agente == nil } && m.agentes.isEmpty)
        await m.puxarConversas(pedido: true)
        #expect(m.importacao == .pronta(ResumoImportacao()))
    }
    @Test func semContaNaoPuxa() async throws {
        try conversa("1", "Financeiro a")
        let m = try modelo(); try Data().write(to: m.armazem.raiz.appending(path: "vazia/saiu-da-conta"))
        await m.conectar()
        #expect(m.logado == false && m.canais.isEmpty && m.importacao == nil)
        // Ao entrar, puxa sozinho.
        await m.entrar()
        for _ in 0..<300 where resumo(m) == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(m.canais.count == 1)
    }
}
