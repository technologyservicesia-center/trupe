import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// As tarefas agendadas com o Claude de mentira e um relógio dado pelo teste.
extension RolagemTestes {
    private var sp: Relogio { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!; return Relogio(c) }
    /// 29/12/2026, 9:00:05 em São Paulo.
    private var nove: Date { Date(timeIntervalSince1970: 1_798_545_605) }
    private func pausa(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    private func ate(_ c: () -> Bool) async throws { for _ in 0..<300 { if c() { return }; try await pausa(20) }; Issue.record("não aconteceu a tempo") }
    private func agendado(_ canais: Int = 0) throws -> ModeloPainel {
        let m = try modelo(canais: canais); m.logado = true; m.abertura = false
        try FileManager.default.createDirectory(at: m.pastaProjetos, withIntermediateDirectories: true); return m
    }
    /// Guardada na véspera: a das 9:00 de hoje ainda não rodou.
    @discardableResult private func criar(_ m: ModeloPainel, _ pedido: String, nome: String = "Resumo", projeto: String = "", repete: Repeticao = .dia) throws -> UUID {
        if !projeto.isEmpty { try FileManager.default.createDirectory(at: m.pastaProjetos.appending(path: projeto), withIntermediateDirectories: true) }
        #expect(m.guardarTarefa(RascunhoTarefa(nome: nome, pedido: pedido, projeto: projeto, repete: repete), agora: nove.addingTimeInterval(-43200), sp) == nil)
        return try #require(m.agenda.tarefas.first).id
    }

    @Test func naHoraAbreAConversaSemTirarDaTela() async throws {
        let m = try agendado(); m.tela = .cerebro
        try RascunhoAgente(nome: "ajudante", descricao: "Teste", instrucoes: "Teste", podeEditar: true, completo: true).salvar(em: m.pastaAgentes); m.recarregar()
        try FileManager.default.createDirectory(at: m.pastaProjetos.appending(path: "loja"), withIntermediateDirectories: true)
        #expect(m.guardarTarefa(RascunhoTarefa(nome: "Resumo", pedido: "Conte as novidades", agente: "ajudante", projeto: "loja", modo: .direto), agora: nove.addingTimeInterval(-43200), sp) == nil)
        await m.olharAgenda(nove.addingTimeInterval(-10), sp); #expect(m.canais.isEmpty)
        await m.olharAgenda(nove, sp); await m.olharAgenda(nove, sp)
        let c = try #require(m.canais.first), id = m.agenda.tarefas[0].id
        #expect(m.canais.count == 1 && c.titulo == "Resumo" && c.agente == "ajudante" && c.modo == .direto && c.pasta.hasSuffix("/loja") && m.tela == .cerebro && m.agenda.tarefas[0].andamento?.canal == c.id)
        try await ate { m.carregado(c.id)?.ocupado == false && m.carregado(c.id)?.enviando == 0 }; await m.olharAgenda(nove.addingTimeInterval(20), sp)
        #expect(m.agenda.tarefas[0].rodadas.map(\.fim) == [.certo] && m.situacao(m.agenda.tarefas[0], nove, sp) == .ativa)
        // Na conversa aparece só o pedido: a nota vai apenas para o Claude.
        #expect(m.estado(c.id).itens.first?.texto == "Conte as novidades")
        // Quem abriu foi a pessoa: não há nota. Na hora marcada, há.
        for (vez, a_mais) in [(nil, 0), (Vez(quando: nove, chave: 1), ModeloPainel.notaDaAgenda.count + 2)] as [(Vez?, Int)] {
            let antes = m.canais.map(\.id), x = try criar(m, "grande"); m.rodar(x, vez: vez, agora: nove, sp); let n = try #require(m.canais.first { !antes.contains($0.id) }).id
            try await ate { m.estado(n).itens.last?.tipo == .claude }; #expect(m.estado(n).itens.last?.texto == "recebi \(6 + a_mais)"); try await ate { !m.estado(n).ocupado && m.estado(n).enviando == 0 }
            m.conferirRodadas(); m.pedirExclusao(x); m.pergunta?.fazer(); m.pergunta = nil; m.apagar(n)
        }
        // Abrir de novo no mesmo dia não repete; no dia seguinte, roda e arquiva a anterior, em que ninguém mexeu.
        #expect(EstadoAgenda(m.armazem.tarefas()).tarefas == m.agenda.tarefas); await m.olharAgenda(nove.addingTimeInterval(3600), sp); #expect(m.canais.count == 1)
        m.canais[0].atualizado = m.agenda.tarefas[0].rodadas[0].quando
        await m.olharAgenda(nove.addingTimeInterval(86400), sp); await m.olharAgenda(nove.addingTimeInterval(86470), sp)
        #expect(m.canais.count == 2 && m.canal(c.id)?.arquivado != nil && m.agenda.tarefa(id)?.rodadas.count == 2); await m.fecharTudo()
    }
    /// Sem conta ou sem disco, nada roda pela metade.
    @Test func semContaOuSemDiscoNaoRoda() async throws {
        let m = try agendado(); let id = try criar(m, "Oi"); m.logado = false
        await m.olharAgenda(nove, sp); #expect(m.canais.isEmpty && m.situacao(m.agenda.tarefas[0], nove, sp) == .comecando)
        m.rodar(id); #expect(m.canais.isEmpty && m.agenda.recado?.contains("Entre na sua conta") == true); m.logado = true
        let j = m.armazem.raiz; try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: j.path)
        await m.olharAgenda(nove, sp); #expect(m.canais.isEmpty && m.agenda.recado?.contains("Não consegui guardar") == true && m.agenda.tarefas[0].rodadas.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: j.path)
        await m.olharAgenda(nove, sp); #expect(m.canais.count == 1); await m.fecharTudo()
    }
    @Test func pulaSeAAnteriorNaoAcabouERespeitaAsVagas() async throws {
        let m = try agendado(); let id = try criar(m, "espera", projeto: "a"); m.rodar(id, agora: nove.addingTimeInterval(-60)); #expect(m.canais.count == 1)
        m.rodar(id); #expect(m.canais.count == 1)
        await m.olharAgenda(nove, sp); #expect(m.canais.count == 1 && m.agenda.tarefa(id)?.rodadas.map(\.fim) == [.pulou, nil])
        // Mais uma vaga só, e nunca duas no mesmo projeto.
        let mesma = try criar(m, "espera", nome: "Mesma pasta", projeto: "a"); try criar(m, "espera", nome: "B", projeto: "b"); try criar(m, "espera", nome: "C", projeto: "c")
        await m.olharAgenda(nove.addingTimeInterval(20), sp); #expect(m.canais.count == 2 && !m.canais.contains { $0.titulo == "Mesma pasta" })
        await m.olharAgenda(nove.addingTimeInterval(40), sp); #expect(m.canais.count == 2 && m.avisoAgenda.texto == "Rodando 2 tarefas")
        // Nem com a pessoa mandando: ela fica sabendo o motivo.
        m.rodar(mesma); #expect(m.canais.count == 2 && m.agenda.recado?.contains("ainda não terminou neste projeto") == true); await m.fecharTudo()
        #expect(m.agenda.tarefas.allSatisfy { t in t.andamento == nil || EstadoAgenda(m.armazem.tarefas()).tarefa(t.id)?.rodadas.contains { $0.motivo?.contains("fechou antes") == true } == true })
    }
    /// Quatro horas acordado sem resposta viram "não". Nunca um "sim".
    @Test(arguments: ["permissao", "pergunta"]) func duvidaSemRespostaViraNao(_ pedido: String) async throws {
        let m = try agendado(); let id = try criar(m, pedido); await m.olharAgenda(nove, sp); let c = try #require(m.canais.first).id
        try await ate { m.carregado(c)?.pedidos.isEmpty == false }; #expect(m.avisoAgenda.texto == "Precisa de você")
        // Com o Mac dormindo ou a pessoa olhando para o pedido, o tempo não conta.
        m.agenda.olhando = { true }
        await m.olharAgenda(nove.addingTimeInterval(40000), sp); m.tela = .canal(c); for _ in 0..<600 { m.conferirRodadas(passou: 30) }; #expect(!m.estado(c).pedidos.isEmpty)
        // A janela fechada nessa conversa, ou a pessoa longe do Mac, conta.
        m.agenda.olhando = { false }
        for _ in 0..<478 { m.conferirRodadas(passou: 30) }; #expect(!m.estado(c).pedidos.isEmpty)
        m.conferirRodadas(passou: 30); #expect(m.estado(c).pedidos.isEmpty && m.agenda.tarefa(id)?.rodadas[0].motivo?.contains("disse não") == true)
        try await ate { !m.estado(c).ocupado }; m.conferirRodadas(); #expect(m.agenda.tarefa(id)?.rodadas[0].fim == .certo); await m.fecharTudo()
    }
    @Test func oQueDeuErradoFicaNoHistorico() async throws {
        let m = try agendado(); let id = try criar(m, "morre", projeto: "a"); m.rodar(id); let c = try #require(m.canais.first).id
        try await ate { !m.estado(c).ocupado && m.estado(c).itens.last?.tipo == .aviso }; m.conferirRodadas()
        #expect(m.agenda.tarefa(id)?.rodadas[0].fim == .parou && m.situacao(m.agenda.tarefa(id)!, nove.addingTimeInterval(-60), sp) == .parou)
        try FileManager.default.removeItem(at: m.pastaProjetos.appending(path: "a")); m.rodar(id); #expect(m.canais.count == 1 && m.agenda.tarefa(id)?.rodadas[0].motivo?.contains("pasta") == true && m.agenda.recado?.contains("não rodou") == true)
        #expect(m.guardarTarefa(RascunhoTarefa(id: id, nome: "Resumo", pedido: "Oi", agente: "sumiu")) == nil); m.rodar(id); #expect(m.canais.count == 1 && m.agenda.tarefa(id)?.rodadas[0].motivo?.contains("“sumiu”") == true)
        #expect(m.guardarTarefa(RascunhoTarefa(id: id, nome: "Resumo", pedido: "Oi")) == nil); m.rodar(id); let n = try #require(m.canais.first).id; m.apagar(n); m.conferirRodadas()
        #expect(m.agenda.tarefa(id)?.rodadas[0].motivo?.contains("apagada") == true); await m.fecharTudo()
    }
    /// Retomar e mudar o horário não disparam o que já passou.
    @Test func pausarRetomarEEditar() async throws {
        let m = try agendado(); let id = try criar(m, "Oi"); m.pausar(id, true); await m.olharAgenda(nove, sp); #expect(m.canais.isEmpty && !m.agendaAtiva)
        m.pausar(id, false, agora: nove, sp); await m.olharAgenda(nove, sp); #expect(m.canais.isEmpty && m.agendaAtiva)
        m.editarTarefa(id); var r = try #require(m.agenda.rascunho); #expect(r.hora == "9:00" && r.projeto.isEmpty && r == m.agenda.original); r.hora = "8:30"; r.repete = .uteis
        #expect(m.guardarTarefa(r, agora: nove, sp) == nil && m.agenda.rascunho == nil); await m.olharAgenda(nove, sp); #expect(m.canais.isEmpty && m.agenda.tarefas.count == 1 && m.agenda.tarefas[0].horario == Horario(.uteis, hora: 8, minuto: 30))
        for (nome, pedido, hora) in [(" ", "a", "9"), ("a", " \n", "9"), ("a", "b", "25"), ("a", "use a chave sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789", "9")] { #expect(m.guardarTarefa(RascunhoTarefa(nome: nome, pedido: pedido, hora: hora)) != nil) }
        #expect(m.agenda.tarefas.count == 1); m.novaTarefa(); m.largarRascunho(); #expect(m.agenda.rascunho == nil && m.pergunta == nil)
        m.novaTarefa(); m.agenda.rascunho?.nome = "x"; m.largarRascunho(); #expect(m.agenda.rascunho != nil); m.pergunta?.fazer(); #expect(m.agenda.rascunho == nil); m.pergunta = nil
        m.mudarModoDeTodas(.direto); #expect(m.agenda.tarefas[0].modo == .direto)
        m.pedirExclusao(id); #expect(m.agenda.tarefas.count == 1); m.pergunta?.fazer(); #expect(m.agenda.tarefas.isEmpty && m.armazem.tarefas().isEmpty)
    }
    /// De hora em hora, a Trupe aberta por dias não pode juntar um processo do Claude por vez.
    @Test func processoDaVezAnteriorEFechado() async throws {
        let m = try agendado(), id = try criar(m, "Oi"); var vistos: [UUID] = []
        for d in 0..<4 {
            m.rodar(id, vez: Vez(quando: nove.addingTimeInterval(Double(d) * 86400), chave: 20261229 + d), agora: nove, sp); let c = try #require(m.canais.first { !vistos.contains($0.id) }).id; vistos.append(c)
            try await ate { m.estado(c).itens.last?.tipo == .claude && !m.estado(c).ocupado && m.estado(c).enviando == 0 }; m.conferirRodadas()
            #expect(vistos.filter { m.carregado($0)?.sessao != nil } == [c])
        }
        // A última espera meia hora: um comando em segundo plano ainda pode acabar. Depois fecha, e uma mensagem a reabre.
        let c = vistos[3]; for _ in 0..<59 { m.conferirRodadas(passou: 30) }; #expect(m.carregado(c)?.sessao != nil); m.conferirRodadas(passou: 30); #expect(m.carregado(c)?.sessao == nil && !m.estado(c).ocupado)
        m.enviar("Continue", para: c); try await ate { m.estado(c).itens.filter { $0.tipo == .claude }.count == 2 && !m.estado(c).ocupado }
        // Agora a conversa é da pessoa: não fecha sozinha nem vai para Arquivadas.
        for _ in 0..<70 { m.conferirRodadas(passou: 30) }; #expect(m.carregado(c)?.sessao != nil)
        m.rodar(id); #expect(m.canal(c)?.arquivado == nil); await m.fecharTudo()
    }
    /// Renomear, trocar o agente ou a permissão também é mexer.
    @Test func conversaMexidaNaoVaiParaArquivadas() async throws {
        let m = try agendado()
        for (i, mexer) in ([{ $0.titulo = "Meu nome" }, { $0.modo = .editar }, { $0.agente = "outro" }] as [(inout Canal) -> Void]).enumerated() {
            let id = try criar(m, "Oi", nome: "T\(i)"); m.rodar(id); let c = try #require(m.canais.first { $0.titulo == "T\(i)" }).id
            try await ate { !m.estado(c).ocupado && m.estado(c).enviando == 0 }; m.conferirRodadas(); mexer(&m.canais[m.canais.firstIndex { $0.id == c }!])
            m.rodar(id); #expect(m.canal(c)?.arquivado == nil && m.agenda.tarefa(id)?.rodadas.count == 2, "\(i)")
        }
        await m.fecharTudo()
    }
    /// Cada pedido tem as suas quatro horas, e nada é recusado na frente da pessoa.
    @Test func cadaPedidoTemOSeuTempo() async throws {
        let m = try agendado(); _ = try criar(m, "permissao"); await m.olharAgenda(nove, sp); let c = try #require(m.canais.first).id
        try await ate { m.carregado(c)?.pedidos.isEmpty == false }; for _ in 0..<470 { m.conferirRodadas(passou: 30) }; #expect(m.estado(c).pedidos.count == 1)
        let outro = PedidoPermissao(id: "p2", ferramenta: "Bash", entrada: .objeto(["command": .texto("ls")])); m.estado(c).pedidos.append(outro)
        for _ in 0..<20 { m.conferirRodadas(passou: 30) }; #expect(m.estado(c).pedidos.map(\.id) == ["p2"])
        for _ in 0..<455 { m.conferirRodadas(passou: 30) }; m.agenda.olhando = { true }; m.tela = .canal(c)
        for _ in 0..<40 { m.conferirRodadas(passou: 30) }; #expect(m.estado(c).pedidos.map(\.id) == ["p2"]); await m.fecharTudo()
    }
    /// Uma dentro da outra também é o mesmo projeto; esperar resposta não libera a pasta. Quem não tem projeto não segura ninguém.
    @Test func umaTarefaPorProjeto() async throws {
        let m = try agendado(); try criar(m, "permissao", nome: "A", projeto: "loja"); await m.olharAgenda(nove, sp); let c = try #require(m.canais.first).id; try await ate { m.carregado(c)?.pedidos.isEmpty == false }
        try criar(m, "Oi", nome: "Igual", projeto: "loja"); try criar(m, "Oi", nome: "Dentro", projeto: "loja/site"); try criar(m, "Oi", nome: "Parecida", projeto: "loja-2"); try criar(m, "Oi", nome: "Geral")
        for i in 1...3 { await m.olharAgenda(nove.addingTimeInterval(Double(i) * 20), sp) }
        #expect(Set(m.canais.map(\.titulo)) == ["A", "Parecida", "Geral"]); await m.fecharTudo()
    }
    @Test func rodarAntesDaHoraNaoRepete() async throws {
        let m = try agendado(), id = try criar(m, "Oi"); m.logado = false; await m.olharAgenda(nove, sp); m.logado = true
        m.rodar(id, agora: nove.addingTimeInterval(30), sp); let c = try #require(m.canais.first).id; try await ate { !m.estado(c).ocupado && m.estado(c).enviando == 0 }
        await m.olharAgenda(nove.addingTimeInterval(40), sp); await m.olharAgenda(nove.addingTimeInterval(60), sp); #expect(m.canais.count == 1); await m.fecharTudo()
    }
    /// Num Mac novo, a pasta Projetos ainda não existe.
    @Test func semAPastaProjetosTambemRoda() async throws {
        let m = try agendado(); try FileManager.default.removeItem(at: m.pastaProjetos)
        #expect(m.guardarTarefa(RascunhoTarefa(nome: "Resumo", pedido: "Oi")) == nil); m.rodar(m.agenda.tarefas[0].id); let c = try #require(m.canais.first).id
        try await ate { m.estado(c).itens.last?.tipo == .claude }; try await ate { !m.estado(c).ocupado }
        // Uma conversa comum também.
        try FileManager.default.removeItem(at: m.pastaProjetos); let n = Canal(titulo: "Nova", agente: nil, pasta: m.pastaProjetos.path); m.abrir(n, mensagem: "Oi", mostrar: false); try await ate { m.estado(n.id).itens.last?.tipo == .claude }; await m.fecharTudo()
    }
    @Test func semInternetEsperaEUmTravadoPara() async throws {
        let m = try agendado(), id = try criar(m, "espera"); m.agenda.semRede = { true }; await m.olharAgenda(nove, sp); #expect(m.canais.isEmpty && m.situacao(m.agenda.tarefas[0], nove, sp) == .comecando)
        m.agenda.semRede = { false }; await m.olharAgenda(nove.addingTimeInterval(20), sp); let c = try #require(m.canais.first).id; try await ate { m.estado(c).iniciou }
        for _ in 0..<719 { m.conferirRodadas(passou: 30) }; #expect(m.estado(c).ocupado); m.conferirRodadas(passou: 30); m.conferirRodadas()
        #expect(!m.estado(c).ocupado && m.estado(c).sessao == nil && m.agenda.tarefa(id)?.rodadas[0].fim == .parou && m.agenda.tarefa(id)?.rodadas[0].motivo?.contains("6 horas") == true); await m.fecharTudo()
    }
    /// O relógio do Mac cai para 2001 ao ligar e se acerta em seguida.
    @Test func relogioErradoPorUnsMinutosNaoRepete() async throws {
        let m = try agendado(); let id = try criar(m, "Oi"); await m.olharAgenda(nove, sp); let c = try #require(m.canais.first).id; try await ate { !m.estado(c).ocupado && m.estado(c).enviando == 0 }
        let velho = Date(timeIntervalSince1970: 1_000_000_000); for i in 0..<20 { await m.olharAgenda(velho.addingTimeInterval(Double(i) * 20), sp) }
        for i in 5..<12 { await m.olharAgenda(nove.addingTimeInterval(Double(i) * 20), sp) }; #expect(m.canais.count == 1 && m.agenda.tarefa(id)?.feita == 20261229)
        // Se ficar assim, é o relógio que vale.
        for i in 0..<30 { await m.olharAgenda(velho.addingTimeInterval(Double(i) * 20), sp) }; #expect(m.agenda.tarefa(id)?.feita == 20010908); await m.fecharTudo()
    }
    /// O laço de verdade, com o relógio do Mac: roda sozinho, e o Mac não dorme enquanto ela trabalha.
    @Test func oLacoRodaSozinhoESeguraOMac() async throws {
        let m = try agendado(), h = Calendar.current.dateComponents([.hour, .minute], from: Date())
        #expect(m.guardarTarefa(RascunhoTarefa(nome: "Agora", pedido: "espera", hora: "\(h.hour!):\(h.minute! < 10 ? "0" : "")\(h.minute!)"), agora: Date().addingTimeInterval(-86400)) == nil)
        #expect(m.agenda.segurando == nil); m.ligarAgenda(cada: .milliseconds(50)); #expect(m.agenda.segurando == .userInitiatedAllowingIdleSystemSleep)
        try await ate { m.canais.count == 1 && m.agenda.segurando == .userInitiated }; m.parar(m.canais[0].id); try await ate { m.agenda.tarefas[0].andamento == nil && m.agenda.segurando == .userInitiatedAllowingIdleSystemSleep }
        m.desligarAgenda(); #expect(m.agenda.segurando == nil); await m.fecharTudo()
    }

    @Test func fecharAJanelaNaoParaAsTarefas() throws {
        let m = try agendado(), antes = Delegado.modelo, d = Delegado(); defer { Delegado.modelo = antes }; Delegado.modelo = m
        #expect(d.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared)); let id = try criar(m, "Oi")
        #expect(!d.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared)); m.pausar(id, true); #expect(d.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }
    /// O horário fica ao lado de "Quando"; embaixo, Cancelar no canto esquerdo e Criar tarefa no direito.
    @Test func formularioDaTarefaPelosCliques() async throws {
        let m = try agendado(); m.tela = .tarefas; let (w, h) = try await janela(Raiz().environment(m), 960, 620); defer { w.close() }
        let embaixo = 613.0, hora = (x: 897.0, y: 566.0)
        m.novaTarefa(); m.agenda.rascunho?.nome = "Resumo"; m.agenda.rascunho?.pedido = "Oi"; m.agenda.rascunho?.repete = .uteis; try await pausa()
        try await clicar(w, hora.x, hora.y); let e = try #require(w.firstResponder as? NSTextView); #expect(e.string == "9:00"); e.selectAll(nil); e.insertText("8:30", replacementRange: e.selectedRange()); try await pausa(); #expect(m.agenda.rascunho?.hora == "8:30")
        try await clicar(w, 877, embaixo); try await pausa(); #expect(m.agenda.rascunho == nil && m.agenda.tarefas.map(\.horario) == [Horario(.uteis, hora: 8, minuto: 30)])
        m.novaTarefa(); try await pausa(); try await clicar(w, 340, embaixo); try await pausa(); #expect(m.agenda.rascunho == nil && m.agenda.tarefas.count == 1)
        // Sem hora para escolher, o campo continua no lugar, apagado, e guarda a hora de antes.
        m.novaTarefa(); m.agenda.rascunho?.hora = "7:15"; m.agenda.rascunho?.repete = .manual; try await pausa(); w.makeFirstResponder(nil); try await clicar(w, hora.x, hora.y); try await pausa()
        #expect(!(w.firstResponder is NSTextView) && m.agenda.rascunho?.hora == "7:15"); try foto(h, "tarefas-manual"); m.agenda.rascunho = nil; await m.fecharTudo()
    }
    @Test(arguments: [(960.0, 620.0), (1900, 1000)]) func salaDasTarefas(_ l: Double, _ a: Double) async throws {
        #expect(!Fantasia.sorteaveis.contains(.despertador) && Fantasia.despertador.rosto.allSatisfy { $0.1.count == 16 } && Fantasia.despertador.chapeu.allSatisfy { $0.count == 16 } && IconePixel.allCases.allSatisfy { $0.mapa.count == 11 && $0.mapa.allSatisfy { $0.count == 11 } })
        let m = try agendado(6), n = "tarefas-\(Int(l))-\(Self.temaDaRodada == .light ? "claro" : "escuro")"; m.tela = .tarefas
        let (w, h) = try await janela(Raiz().environment(m), l, a); defer { w.close() }
        try foto(h, "\(n)-1-vazia"); m.novaTarefa(); try await pausa(); try foto(h, "\(n)-2-nova")
        m.agenda.rascunho?.nome = "Resumo da semana"; m.agenda.rascunho?.pedido = "Leia as mudanças da semana nos projetos e escreva um resumo curto."; m.agenda.rascunho?.repete = .semana; try await pausa(); try foto(h, "\(n)-3-semana")
        #expect(m.guardarTarefa(try #require(m.agenda.rascunho)) == nil)
        for i in 0..<11 { try criar(m, "Pedido \(i)", nome: ["Conferir os e-mails novos", "Fechar o caixa do dia", "Ver se o site está no ar", "Backup do Cérebro"][i % 4] + " \(i)", projeto: ["loja", "site"][i % 2], repete: Repeticao.allCases[i % 5]) }
        m.pausar(m.agenda.tarefas[1].id, true); try await pausa(); try foto(h, "\(n)-4-lista")
        let id = m.agenda.tarefas[2].id; m.agenda.aberta = id; m.rodar(id); let c = try #require(m.canais.first).id; try await ate { !m.estado(c).ocupado && m.estado(c).enviando == 0 }; m.conferirRodadas(); m.rodar(id)
        try await pausa(); try foto(h, "\(n)-5-aberta"); await m.fecharTudo()
    }
    /// Do começo ao fim, em qualquer tamanho de janela, e termina no fundo das telas.
    @Test(arguments: [(194, 117), (125, 112), (60, 40), (400, 113), (1, 1)]) func despertadorPintaEmQualquerTamanho(_ l: Int, _ a: Int) {
        for t in stride(from: 0.0, through: EntradaTarefas.duracao, by: 0.1) { let q = Quadro(l, a); EntradaTarefas.pintar(q, t); #expect(q[l - 1, a - 1] != 0 && q[0, 0] != 0) }
        let q = Quadro(l, a); EntradaTarefas.pintar(q, EntradaTarefas.duracao); #expect((0..<a).allSatisfy { y in (0..<l).allSatisfy { q[$0, y] == 0xFF05_050A } })
    }
    /// Pelo menu, a cena passa e termina sozinha; clicar de novo repete. Quem está escrevendo uma tarefa volta direto para ela.
    @Test func entrarNasTarefasTemCena() async throws {
        let m = try agendado(); let (w, h) = try await janela(Raiz().environment(m), 1100, 860); defer { w.close() }
        m.entrarNasTarefas(); #expect(m.tela == .tarefas && m.agenda.vista != m.visitas); try await pausa(1800); try foto(h, "tarefas-cena")
        try await ate { m.agenda.vista == m.visitas }
        m.entrarNasTarefas(); #expect(m.agenda.vista != m.visitas); try await pausa(); try await apertarPular(w); #expect(m.agenda.vista == m.visitas)
        m.novaTarefa(); m.agenda.rascunho?.pedido = "Escrevendo"; m.tela = .faxina; m.visitas += 1; m.entrarNasTarefas(); #expect(m.agenda.vista == m.visitas && m.agenda.rascunho?.pedido == "Escrevendo")
        await m.fecharTudo()
    }
    /// A pesquisa e as páginas estão sempre ali, com nenhuma, uma ou muitas tarefas.
    @Test func tarefasTemPesquisaEPaginas() async throws {
        let m = try agendado(); m.tela = .tarefas; let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }
        func campo() -> NSTextField? { campos(h).first { $0.placeholderAttributedString?.string == "Pesquisar tarefa" || $0.placeholderString == "Pesquisar tarefa" || $0.accessibilityLabel() == "Pesquisar tarefa" } }
        try foto(h, "tarefas-pesquisa-0"); let c0 = try #require(campo()); #expect(w.makeFirstResponder(c0))
        for i in 0..<14 { try criar(m, "Pedido \(i)", nome: i == 3 ? "Backup do Cérebro" : "Tarefa \(i)") }
        try await pausa(); try foto(h, "tarefas-pesquisa-14")
        // A próxima página fica no canto de baixo.
        let antes = try imagem(h).tiffRepresentation; try await clicar(w, 1100 - 24 - 40, h.bounds.height - 40); #expect(try imagem(h).tiffRepresentation != antes); try foto(h, "tarefas-pagina-2")
        let e = try #require({ w.makeFirstResponder(campo()); return w.firstResponder as? NSTextView }()); e.insertText("cerebro", replacementRange: NSRange(location: 0, length: 0)); try await pausa(); try foto(h, "tarefas-achada")
        await m.fecharTudo()
    }
    private func campos(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? v.subviews.flatMap(campos) }
}
