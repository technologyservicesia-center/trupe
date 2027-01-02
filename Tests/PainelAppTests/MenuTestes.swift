import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O menu do botão direito, com cliques de verdade numa janela invisível.
extension RolagemTestes {
    func clicar(_ w: NSWindow, _ x: Double, _ y: Double, direito: Bool = false) async throws {
        // Ninguém clica no que ainda não apareceu: com o Mac ocupado, o botão podia não estar montado, e o clique se perdia.
        w.contentView!.layoutSubtreeIfNeeded(); w.displayIfNeeded()
        let alto = w.contentView!.bounds.height
        for t in direito ? [NSEvent.EventType.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
            let e = try #require(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: alto - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let antes = CliqueDireito.evento; CliqueDireito.evento = { e }; defer { CliqueDireito.evento = antes }
            w.sendEvent(e)
        }
        try await Task.sleep(for: .milliseconds(300))
    }
    func foto(_ h: NSView, _ n: String) throws {
        guard let p = ProcessInfo.processInfo.environment["FOTOS"] else { return }
        try imagem(h).representation(using: .png, properties: [:])!.write(to: URL(filePath: "\(p)/\(n).png"))
    }
    func comMenu() async throws -> (ModeloPainel, NSWindow, NSView) {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false
        for i in 0..<14 { try RascunhoAgente(nome: "ajudante-\(i)", descricao: "Teste", instrucoes: "Teste", podeEditar: false, completo: false).salvar(em: m.pastaAgentes) }
        m.recarregar()
        let (w, h) = try await janela(Raiz().environment(m), 960, 640)
        return (m, w, h)
    }
    @Test func botaoDireitoAbreOMenuDaTrupe() async throws {
        let (m, w, h) = try await comMenu(); defer { w.close() }
        // O clique comum continua abrindo a conversa.
        try await clicar(w, 120, 427); let id = m.canais[0].id
        #expect(m.tela == .canal(id) && m.menuCanal == nil)
        m.tela = .inicio
        try await clicar(w, 120, 427, direito: true)
        let aberto = try #require(m.menuCanal)
        #expect(aberto.id == id && abs(aberto.ponto.x - 120) < 2 && abs(aberto.ponto.y - 427) < 2 && m.tela == .inicio)
        try foto(h, "menu")
        // Renomear é o segundo da lista; depois dele, o menu some e a pergunta aparece.
        try await clicar(w, 200, 533)
        #expect(m.menuCanal == nil && m.renomeando?.id == id)
        try foto(h, "renomear"); m.renomeando = nil; m.apagando = m.canais[0]
        try await Task.sleep(for: .milliseconds(300)); try foto(h, "apagar"); #expect(m.canais.count == 3)
    }
    @Test func menuFechaNoCliqueForaECabeNaJanela() async throws {
        let (m, w, h) = try await comMenu(); defer { w.close() }
        m.menuCanal = MenuCanal(id: m.canais[1].id, ponto: CGPoint(x: 950, y: 630)); try await Task.sleep(for: .milliseconds(300))
        try foto(h, "canto")
        // Inteiro dentro da janela: o último item, com o menu encostado no canto, ainda recebe o clique.
        try await clicar(w, 760, 642); #expect(m.menuCanal == nil && m.apagando?.id == m.canais[1].id); m.apagando = nil
        m.menuCanal = MenuCanal(id: m.canais[1].id, ponto: CGPoint(x: 300, y: 300)); try await Task.sleep(for: .milliseconds(200))
        try await clicar(w, 800, 100); #expect(m.menuCanal == nil && m.canais.count == 3)
        m.menuCanal = MenuCanal(id: m.canais[1].id, ponto: CGPoint(x: 300, y: 300)); try await Task.sleep(for: .milliseconds(200))
        try await clicar(w, 700, 500, direito: true); #expect(m.menuCanal == nil)
    }
    @Test func menuPassaAConversaParaOutroAgente() async throws {
        let (m, w, h) = try await comMenu(); defer { w.close() }
        let id = m.canais[1].id; #expect(m.canais[1].agente == "agente-1")
        m.menuCanal = MenuCanal(id: id, ponto: CGPoint(x: 300, y: 200)); try await Task.sleep(for: .milliseconds(300))
        try await clicar(w, 400, 274); #expect(m.menuCanal != nil); try foto(h, "agentes")
        try await clicar(w, 400, 307); #expect(m.menuCanal == nil && m.canal(id)?.agente == nil)
    }
    @Test func renomearEApagarPelasJanelinhas() async throws {
        let (m, w, h) = try await comMenu(); defer { w.close() }
        let id = m.canais[0].id
        m.renomeando = m.canais[0]; try await Task.sleep(for: .milliseconds(400))
        let campo = try await cursor(w); campo.selectAll(nil); campo.insertText("Nome novo", replacementRange: campo.selectedRange())
        try await Task.sleep(for: .milliseconds(200)); try await clicar(w, 645, 398)
        #expect(m.renomeando == nil && m.canal(id)?.titulo == "Nome novo")
        // Cancelar não apaga; Apagar, sim.
        m.apagando = m.canal(id); try await Task.sleep(for: .milliseconds(300)); try await clicar(w, 597, 380); #expect(m.apagando == nil && m.canal(id) != nil)
        m.apagando = m.canal(id); try await Task.sleep(for: .milliseconds(300)); try await clicar(w, 689, 380); #expect(m.apagando == nil && m.canal(id) == nil)
        _ = h
    }
    func teclar(_ w: NSWindow, _ letra: String, _ codigo: UInt16) async throws {
        for t in [NSEvent.EventType.keyDown, .keyUp] {
            w.sendEvent(try #require(NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                                      characters: letra, charactersIgnoringModifiers: letra, isARepeat: false, keyCode: codigo)))
        }
        try await Task.sleep(for: .milliseconds(200))
    }
    /// O campo de pesquisa da sala, e não o dos canais, que fica no menu.
    func campoDaSala(_ h: NSView) -> NSTextField? { textos(h).compactMap { $0 as? NSTextField }.first { $0.convert($0.bounds, to: h).minX > 270 } }
    func textos(_ v: NSView) -> [NSView] { (v is NSTextView || (v as? NSTextField)?.isEditable == true ? [v] : []) + v.subviews.flatMap(textos) }
    /// Com o menu aberto, o teclado não chega ao campo de trás; sem ele, Enter envia, como sempre.
    @Test(arguments: [true, false]) func enterComOMenuAbertoNaoEnvia(_ comOMenu: Bool) async throws {
        let (m, w, h) = try await comMenu(); defer { w.close() }
        let id = m.canais[0].id
        m.tela = .canal(id); try await Task.sleep(for: .milliseconds(400))
        let e = m.estado(id); e.rascunho = "pela metade"; try await Task.sleep(for: .milliseconds(200))
        if !(w.firstResponder is NSTextView) { let campo = textos(h).last; w.makeFirstResponder(campo) }
        #expect(w.firstResponder is NSTextView)
        if comOMenu { m.menuCanal = MenuCanal(id: m.canais[1].id, ponto: CGPoint(x: 300, y: 200)); try await Task.sleep(for: .milliseconds(300)) }
        try await teclar(w, "\r", 36)
        #expect(e.rascunho == (comOMenu ? "pela metade" : "") && e.itens.isEmpty == comOMenu)
    }
    @Test func perguntaDeApagarNaoDeixaEscreverNasRegras() async throws {
        let (m, w, h) = try await comMenu(); defer { w.close() }
        m.tela = .cerebro; try await Task.sleep(for: .seconds(EntradaCofre.duracao + 0.6))
        let editor = try #require(textos(h).compactMap { $0 as? NSTextView }.first)
        w.makeFirstResponder(editor); let antes = m.regrasTexto
        try await teclar(w, "a", 0); #expect(m.regrasTexto.count == antes.count + 1)
        let escrito = m.regrasTexto
        m.apagando = m.canais[0]; try await Task.sleep(for: .milliseconds(300))
        try await teclar(w, "b", 11); try await teclar(w, "\r", 36)
        #expect(m.regrasTexto == escrito && m.canais.count == 3)
    }
    @Test func nadaAbrePorCimaDoMenu() throws {
        let m = try modelo(canais: 1); m.logado = true; m.abertura = false; m.verImportacao = true
        #expect(m.mostraImportacao)
        m.menuCanal = MenuCanal(id: m.canais[0].id, ponto: .zero); #expect(!m.mostraImportacao)
    }
    @Test(arguments: [(139, 115), (90, 60), (300, 113), (1, 1)]) func faxineiraPintaEmQualquerTamanho(_ l: Int, _ a: Int) {
        for t in stride(from: 0.0, through: EntradaFaxina.duracao, by: 0.2) {
            let q = Quadro(l, a); EntradaFaxina.pintar(q, t); #expect(q[l - 1, a - 1] != 0 && q[0, 0] != 0)
        }
        // Termina no fundo das telas, sem sobra de espuma.
        let q = Quadro(l, a); EntradaFaxina.pintar(q, EntradaFaxina.duracao)
        #expect((0..<a).allSatisfy { y in (0..<l).allSatisfy { q[$0, y] == 0xFF05_050A } })
    }
    @Test func faxineiraVarreETerminaNaTela() async throws {
        let m = try modelo(canais: 0); m.tela = .faxina
        var acabou = false
        let (w, _) = try await janela(FaxineiraVarrendo { acabou = true }.environment(m), 700, 500); defer { w.close() }
        #expect(!acabou)
        try await Task.sleep(for: .seconds(EntradaFaxina.duracao)); #expect(acabou)
    }
}
