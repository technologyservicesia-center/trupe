import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// As janelinhas de confirmação da Trupe e a Faxina com muitos itens.
extension RolagemTestes {
    private func app(_ canais: Int, tela: Tela = .faxina) async throws -> (ModeloPainel, NSWindow, NSView) {
        let m = try modelo(canais: canais); m.logado = true; m.abertura = false; m.tela = tela
        let (w, h) = try await janela(Raiz().environment(m), 960, 640)
        return (m, w, h)
    }
    private func respirar(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    /// A janelinha é centrada e muda de altura com o texto: o botão que confirma é achado pela cor dele, e o Cancelar fica logo à esquerda.
    func responder(_ w: NSWindow, _ h: NSView, _ sim: Bool) async throws {
        // Com a máquina cheia, a janelinha pode demorar a aparecer.
        for _ in 0..<20 { if let p = try botao(h) { try await clicar(w, sim ? 718 : p.x - 50, p.y); try await respirar(); return }; try await respirar(100) }
        Issue.record("a janelinha não apareceu")
    }
    private func botao(_ h: NSView) throws -> CGPoint? {
        let r = try #require(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r)
        let e = Double(r.pixelsWide) / h.bounds.width, alto = h.bounds.height
        let cores = [Tema.laranja, Tema.vermelho].map { componentes($0, Self.temaDaRodada) }
        func cheio(_ x: Double, _ y: Double) -> Bool {
            guard let c = r.colorAt(x: Int(x * e), y: Int(y * e))?.usingColorSpace(.sRGB) else { return false }
            return cores.contains { zip($0, [c.redComponent, c.greenComponent, c.blueComponent]).allSatisfy { abs($0 - $1) < 0.1 } }
        }
        // De baixo para cima, junto à margem direita da caixa: a borda é fina, o botão não.
        let alvo = stride(from: alto - 60, to: 100.0, by: -2.0).first { (y: Double) in (0..<8).allSatisfy { cheio(718, y - Double($0)) } }
        guard let alvo else { return nil }
        let y = alvo - 10
        let inicio = stride(from: 718.0, to: 220.0, by: -1.0).first { (x: Double) in !cheio(x, y - 10) && !cheio(x - 3, y - 10) }
        return inicio.map { CGPoint(x: $0, y: y) }
    }
    func atalho(_ w: NSWindow, _ letra: String, _ codigo: UInt16) async throws {
        _ = w.performKeyEquivalent(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: letra, charactersIgnoringModifiers: letra, isARepeat: false, keyCode: codigo)))
        try await respirar()
    }
    /// A busca que roda ao abrir reordena a lista pela data quando termina: os nomes são dados já na ordem final.
    private func arquivar(_ m: ModeloPainel, _ n: Int) { m.canais.sort { $0.atualizado > $1.atualizado }; for i in 0..<n { m.canais[i].arquivado = Date(); m.canais[i].titulo = i % 5 == 0 ? "Vídeo \(i)" : "Conversa \(i)" } }

    // MARK: a pergunta

    @Test func perguntaSoFazComOSim() async throws {
        let (m, w, h) = try await app(1, tela: .inicio); defer { w.close() }
        var feito = 0
        func perguntar(_ perigo: Bool) async throws { m.pergunta = Pergunta(titulo: "Apagar a senha?", texto: "Sai do cofre.", acao: "Apagar", perigo: perigo) { feito += 1 }; try await respirar() }
        try await perguntar(true); #expect(m.perguntando); try foto(h, "pergunta-perigo")
        try await responder(w, h, false); #expect(m.pergunta == nil && feito == 0)
        // Clique fora e Esc também desistem.
        try await perguntar(true); try await clicar(w, 100, 300); #expect(m.pergunta == nil && feito == 0)
        try await perguntar(true); try await atalho(w, "\u{1b}", 53); #expect(m.pergunta == nil && feito == 0)
        // O que não tem volta não aceita Enter; o resto aceita.
        try await perguntar(true); try await atalho(w, "\r", 36); #expect(m.pergunta != nil && feito == 0)
        try await responder(w, h, true); #expect(m.pergunta == nil && feito == 1)
        try await perguntar(false); try await atalho(w, "\r", 36); #expect(m.pergunta == nil && feito == 2)
    }
    /// Avisos, sair da conta, abrir um link e apagar usam a mesma janelinha, uma por vez.
    @Test func todasAsPerguntasTemODesenhoDaTrupe() async throws {
        let (m, w, h) = try await app(1, tela: .inicio); defer { w.close() }
        m.aviso = "Não consegui guardar os ajustes."; m.confirmarSaida = true; m.link = URL(string: "https://site.com/uma/pagina?x=1"); m.apagando = m.canais[0]
        #expect(m.perguntaAberta?.titulo == "Apagar o canal?" && m.perguntaAberta?.perigo == true)
        try await respirar(); try foto(h, "pergunta-apagar"); try await responder(w, h, false)
        #expect(m.canais.count == 1 && m.perguntaAberta?.texto == "https://site.com/uma/pagina?x=1"); try foto(h, "pergunta-link"); try await responder(w, h, false)
        #expect(m.perguntaAberta?.titulo == "Sair da conta do Claude?"); try foto(h, "pergunta-sair"); try await responder(w, h, false)
        #expect(m.logado == true && m.perguntaAberta?.aviso == true); try foto(h, "pergunta-aviso")
        // Um aviso não some com um clique qualquer na janela.
        try await clicar(w, 100, 300); #expect(m.aviso != nil)
        try await responder(w, h, true); #expect(!m.perguntando && m.aviso == nil)
    }
    /// O título de uma conversa trazida de fora não pode escrever o resto da pergunta.
    @Test func nomeNaoMudaAPergunta() throws {
        let m = try modelo(canais: 1); m.canais[0].titulo = "Plano” continua na Lixeira por 30 dias. “x" + String(repeating: "a", count: 200); m.apagando = m.canais[0]
        let t = try #require(m.perguntaAberta?.texto); #expect(t.hasPrefix("“Plano continua") && t.filter { $0 == "”" }.count == 1 && t.contains("a…” some deste painel com as cópias dos arquivos que você anexou, e não dá para recuperar.") && t.count < 230)
        m.apagando = nil; m.link = URL(string: "https://xn--80ak6aa92e.com/login"); #expect(m.perguntaAberta?.destinos.first?.o == "xn--80ak6aa92e.com")
    }
    /// O formulário da senha fica parado atrás da pergunta: o Esc fecha só a de cima.
    @Test func perguntaFicaPorCimaDoFormulario() async throws {
        let (m, w, h) = try await app(0, tela: .cerebro); defer { w.close() }
        m.formularioAcesso = .novo; try await respirar(500)
        m.pergunta = Pergunta(titulo: "Substituir a senha?", texto: ModeloPainel.jaNoCofre, fantasia: .policial, acao: "Substituir", perigo: true); try await respirar(); try foto(h, "pergunta-formulario")
        #expect(!(w.firstResponder is NSText)); try await atalho(w, "\u{1b}", 53); #expect(m.pergunta == nil && m.formularioAcesso != nil)
    }
    /// Fechar no meio de uma tarefa pergunta dentro do app.
    @Test func fecharComTarefaPerguntaNoApp() async throws {
        let m = try modelo(canais: 1), delegado = Delegado(), antes = Delegado.modelo; Delegado.modelo = m; defer { Delegado.modelo = antes }
        // Abrir um link também é trabalho: fechar a janela não encerra o app nem perde o pedido.
        m.marketing.baixando = true; #expect(m.haTrabalho && !delegado.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared)); m.marketing.baixando = false
        #expect(!m.haTrabalho && delegado.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
        m.pergunta = Pergunta(titulo: "Outra?", texto: "", acao: "Sim"); m.marketing.criando = true
        #expect(delegado.applicationShouldTerminate(NSApplication.shared) == .terminateCancel && m.perguntaAberta?.titulo == "Fechar a Trupe?" && m.perguntaAberta?.perigo == true)
        // A que estava aberta volta depois do Cancelar.
        m.fecharPergunta(); #expect(m.perguntaAberta?.titulo == "Outra?"); m.fecharPergunta(); #expect(!m.perguntando)
    }

    /// Fechada no X, a janela volta para mostrar a pergunta.
    @Test func janelaFechadaVoltaParaPerguntar() async throws {
        let m = try modelo(canais: 0), (w, _) = try await janela(Raiz().environment(m), 400, 300); defer { w.close() }
        let painel = NSPanel(contentRect: NSRect(x: -4000, y: -4000, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: false); painel.isReleasedWhenClosed = false
        w.orderOut(nil); #expect(!w.isVisible && !w.canBecomeMain)
        Delegado.trazerJanela([painel, w]); #expect(w.isVisible && !painel.isVisible)
    }

    // MARK: faxina

    /// Numa janela de 960 por 640 cabem cinco linhas. O alto da primeira é 301, e as outras vêm de 56 em 56.
    private enum Onde { static let acao = (866.0, 130.0), anterior = (679.0, 632.0), proxima = (896.0, 632.0), marca = 317.0, voltar = 872.0, lixeira = 911.0; static func linha(_ i: Int) -> Double { 301 + 56 * Double(i) } }
    /// O nome da conversa numa linha, dito pela pergunta de apagar.
    private func nome(_ m: ModeloPainel, _ w: NSWindow, _ linha: Int) async throws -> String? {
        try await clicar(w, Onde.lixeira, Onde.linha(linha)); let t = m.pergunta?.texto.split(whereSeparator: { "“”".contains($0) }).first.map(String.init); m.pergunta = nil; try await respirar(); return t
    }
    private func arquivadas(_ total: Int, _ n: Int) async throws -> (ModeloPainel, NSWindow, NSView) {
        let (m, w, h) = try await app(total); arquivar(m, n); m.faxina.aba = .arquivadas; try await apertarPular(w); try await respirar(500); return (m, w, h)
    }

    @Test func apagarTudoPedeUmSimEApagaSoAsArquivadas() async throws {
        let (m, w, h) = try await arquivadas(26, 23); defer { w.close() }
        try foto(h, "faxina-arquivadas")
        try await clicar(w, Onde.acao.0, Onde.acao.1); try await respirar()
        #expect(m.pergunta?.titulo == "Apagar 23 conversas?" && m.pergunta?.perigo == true && m.canais.count == 26); try foto(h, "faxina-apagar-tudo")
        // Uma que voltou ao menu com a pergunta aberta fica.
        let volta = m.canais[0].id; m.arquivar(volta, false)
        try await responder(w, h, true); #expect(m.canais.count == 4 && m.canal(volta) != nil && m.canais.allSatisfy { $0.arquivado == nil } && m.armazem.canais().count == 4)
        try foto(h, "faxina-sem-arquivadas")
    }
    @Test func arquivadasTemPaginasMarcasEIcones() async throws {
        let (m, w, h) = try await arquivadas(23, 23); defer { w.close() }
        #expect(try await nome(m, w, 0) == "Vídeo 0"); #expect(try await nome(m, w, 4) == "Conversa 4")
        try await clicar(w, Onde.proxima.0, Onde.proxima.1); try foto(h, "faxina-pagina-2"); #expect(try await nome(m, w, 0) == "Vídeo 5")
        try await clicar(w, Onde.anterior.0, Onde.anterior.1); #expect(try await nome(m, w, 0) == "Vídeo 0")
        // Com alguma marcada, o botão vale só para as marcadas, mesmo as de outra página.
        for i in [1, 2] { try await clicar(w, Onde.marca, Onde.linha(i)) }
        try await clicar(w, Onde.proxima.0, Onde.proxima.1); try await clicar(w, Onde.marca + 100, Onde.linha(1)); try foto(h, "faxina-marcadas")
        try await clicar(w, Onde.acao.0, Onde.acao.1); try await respirar(); #expect(m.pergunta?.titulo == "Apagar 3 conversas?"); try await responder(w, h, true)
        #expect(m.canais.count == 20 && !m.canais.contains { ["Conversa 1", "Conversa 2", "Conversa 6"].contains($0.titulo) })
        // Os ícones da linha valem só para ela.
        try await clicar(w, Onde.anterior.0, Onde.anterior.1); let primeira = m.canais[0].id
        try await clicar(w, Onde.voltar, Onde.linha(0)); #expect(m.canal(primeira)?.arquivado == nil && m.canais.count == 20)
        let some = try await nome(m, w, 0); #expect(some == "Conversa 3"); try await clicar(w, Onde.lixeira, Onde.linha(0)); try await respirar(); try await responder(w, h, true)
        #expect(m.canais.count == 19 && !m.canais.contains { $0.titulo == some })
        // O título marca todas de uma vez.
        try await clicar(w, Onde.marca, 240); try await clicar(w, Onde.acao.0, Onde.acao.1); try await respirar(); #expect(m.pergunta?.titulo == "Apagar 18 conversas?")
    }
    private func pesquisar(_ w: NSWindow, _ h: NSView, _ t: String) async throws {
        let campo = try #require(campoDaSala(h)); w.makeFirstResponder(campo)
        let e = try await cursor(w); e.selectAll(nil); e.insertText(t, replacementRange: e.selectedRange()); try await respirar()
    }
    @Test func pesquisaDaFaxinaEncontraEFecha() async throws {
        let (m, w, h) = try await arquivadas(23, 23); defer { w.close() }
        func pesquisar(_ t: String) async throws { try await self.pesquisar(w, h, t) }
        // A pesquisa volta para a primeira página. Sem acento também acha, e o botão passa a valer só para o que apareceu.
        try await clicar(w, Onde.proxima.0, Onde.proxima.1); try await pesquisar("video"); try foto(h, "faxina-pesquisa"); #expect(try await nome(m, w, 1) == "Vídeo 5")
        try await clicar(w, Onde.acao.0, Onde.acao.1); try await respirar(); #expect(m.pergunta?.titulo == "Apagar 5 conversas?"); m.fecharPergunta(); try await respirar()
        try await pesquisar("nada disso"); try foto(h, "faxina-nada"); try await clicar(w, Onde.acao.0, Onde.acao.1); #expect(m.pergunta == nil)
        // Uma marcada que a pesquisa esconde não é apagada junto.
        try await pesquisar(""); try await clicar(w, Onde.marca, Onde.linha(1)); try await clicar(w, Onde.marca, Onde.linha(0)); try await pesquisar("video")
        try await clicar(w, Onde.acao.0, Onde.acao.1); try await respirar(); #expect(m.pergunta?.titulo == "Apagar a conversa?" && m.pergunta?.texto.contains("“Vídeo 0”") == true); try foto(h, "faxina-escondida")
        try await responder(w, h, true); #expect(m.canais.count == 22 && m.canais.contains { $0.titulo == "Conversa 1" })
        try await pesquisar("nada disso"); try await clicar(w, Onde.acao.0, Onde.acao.1); #expect(m.pergunta == nil)
        // Trocar de aba limpa a pesquisa.
        m.faxina.aba = .limpar; try await respirar(); m.faxina.aba = .arquivadas; try await respirar(); #expect(try await nome(m, w, 0) == "Conversa 1")
    }
    @Test func limparTemPesquisaEPaginas() async throws {
        let (m, w, h) = try await app(3); defer { w.close() }
        try await apertarPular(w)
        m.faxina.achados = (1...17).map { Achado(tipo: $0 < 12 ? .instaladores : .registros, nome: "Arquivo \($0).pkg", alvo: .arquivo(m.casa.appending(path: "nao-existe/\($0)")), tamanho: 40_000_000, usado: Date().addingTimeInterval(-90 * 86400)) }
            + [Achado(tipo: .conversas, nome: "Canal 0", alvo: .canal(m.canais[0].id), tamanho: 0, usado: m.canais[0].atualizado)]
        try await respirar(500); try foto(h, "faxina-limpar")
        // Desmarca uma linha da primeira página e outra da segunda.
        try await clicar(w, Onde.marca, Onde.linha(0)); try await clicar(w, Onde.proxima.0, Onde.proxima.1); try foto(h, "faxina-limpar-2"); #expect(m.faxina.marcados.count == 17)
        try await clicar(w, Onde.acao.0, Onde.acao.1); try await respirar()
        #expect(m.pergunta?.titulo == "Limpar 17 itens?" && m.pergunta?.destinos.map(\.para) == ["Lixeira", "Arquivadas"] && m.pergunta?.perigo == false); try foto(h, "faxina-limpar-pergunta")
        try await responder(w, h, false); #expect(m.faxina.achados.count == 18 && m.canais[0].arquivado == nil)
        // Com pesquisa, o botão vale só para o que ela mostra.
        try await pesquisar(w, h, "17"); try await clicar(w, Onde.acao.0, Onde.acao.1); try await respirar(); try foto(h, "faxina-limpar-pesquisa")
        #expect(m.pergunta?.titulo == "Limpar 1 item?" && m.pergunta?.destinos.map(\.para) == ["Lixeira"])
    }
}
