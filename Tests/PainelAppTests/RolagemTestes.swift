import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

extension Trait where Self == ConditionTrait {
    /// Com a tela do Mac apagada, a rolagem animada não anda: o teste é pulado, com aviso, em vez de acusar um defeito que não existe.
    static var telaAcesa: Self { .enabled(if: CGDisplayIsAsleep(CGMainDisplayID()) == 0, "a tela do Mac está apagada") }
}

/// Janela de teste que não apita: o macOS toca o som de alerta quando ninguém recebe a tecla, e os testes fazem isso de propósito.
final class JanelaMuda: NSWindow { override func noResponder(for s: Selector) {} }

/// Rolagem sem barra, numa janela invisível, com a rodinha do mouse de verdade.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct RolagemTestes {
    @Test(arguments: [(0.0, false, true), (3, false, true), (100, true, true), (800, true, false), (797, true, false)])
    func avisaDoLadoQueTemMais(_ y: Double, _ acima: Bool, _ abaixo: Bool) {
        let s = SobraRolagem(visivel: CGRect(x: 0, y: y, width: 10, height: 200), altura: 1000)
        #expect(s.acima == acima && s.abaixo == abaixo)
    }
    @Test func semSobraNaoAvisa() {
        #expect(SobraRolagem(visivel: CGRect(x: 0, y: 0, width: 10, height: 200), altura: 150) == SobraRolagem())
        #expect(SobraRolagem(visivel: .zero, altura: 1000) == SobraRolagem())
    }

    func modelo(canais: Int, cofre: CofreTeste = CofreTeste()) throws -> ModeloPainel {
        let raiz = PastaDeTeste.nova("rolagem")
        // Sem isto, as telas dos testes mudariam com a época do ano.
        UserDefaults.standard.register(defaults: [Festa.chave: Festa.nunca])
        try FileManager.default.createDirectory(at: raiz.appending(path: "Cerebro"), withIntermediateDirectories: true)
        let falso = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "claude-falso.py")
        let m = try ModeloPainel(casa: raiz, raiz: raiz.appending(path: "dados"), base: raiz.appending(path: "Cerebro"), pastaAgentes: raiz.appending(path: "agentes"), executavel: falso, cofre: cofre)
        for i in 0..<canais {
            var c = Canal(titulo: "Canal \(i)", agente: "agente-\(i)", pasta: "/tmp"); c.fantasia = Fantasia.sorteaveis[i % Fantasia.sorteaveis.count].rawValue
            m.canais.append(c)
        }
        return m
    }
    /// Com TEMA=claro a bateria inteira roda no tema claro, para olhar as fotos.
    static let temaDaRodada: ColorScheme = ProcessInfo.processInfo.environment["TEMA"] == "claro" ? .light : .dark
    /// Sem `tema`, vale o que a própria tela escolher.
    func janela(_ v: some View, _ l: CGFloat, _ a: CGFloat, tema: ColorScheme? = temaDaRodada) async throws -> (NSWindow, NSView) {
        _ = NSApplication.shared
        let w = JanelaMuda(contentRect: NSRect(x: -4000, y: -4000, width: l, height: a), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.alphaValue = 0
        let h = NSHostingView(rootView: tema == nil ? AnyView(v.frame(width: l, height: a)) : AnyView(v.frame(width: l, height: a).preferredColorScheme(tema))); w.contentView = h
        w.orderFrontRegardless(); try await Task.sleep(for: .milliseconds(500))
        return (w, h)
    }
    func rolagens(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(rolagens) }
    func barraAparece(_ s: NSScrollView) -> Bool { s.hasVerticalScroller && s.verticalScroller?.isHidden == false && (s.verticalScroller?.alphaValue ?? 0) > 0 }

    @Test(.telaAcesa, arguments: [false, true]) func menuRolaSemBarra(_ encolhida: Bool) async throws {
        let m = try modelo(canais: 30)
        let (w, h) = try await janela(BarraCanais(encolhida: .constant(encolhida)).environment(m), encolhida ? 78 : 270, 700); defer { w.close() }
        let s = try #require(rolagens(h).first)
        s.scrollerStyle = .legacy; h.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(200))
        #expect(!barraAparece(s))
        // Sem a barra, os bichinhos usam a largura toda.
        #expect(s.contentView.bounds.width == s.bounds.width)
        #expect((s.documentView?.frame.height ?? 0) > s.contentView.bounds.height)
        let antes = s.contentView.bounds.origin.y
        let e = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -300, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))
        s.scrollWheel(with: e); try await Task.sleep(for: .milliseconds(400))
        #expect(s.contentView.bounds.origin.y != antes)
    }
    /// A conversa aberta aparece no menu mesmo quando estava lá embaixo.
    @Test(.telaAcesa) func menuVaiAteAConversaAberta() async throws {
        let m = try modelo(canais: 40)
        let (w, h) = try await janela(BarraCanais(encolhida: .constant(false)).environment(m), 270, 700); defer { w.close() }
        let s = try #require(rolagens(h).first)
        let ultimo = try #require(GrupoCanais.agrupar(m.canais).last)
        let antes = s.contentView.bounds.origin.y
        m.tela = .canal(ultimo.recente.id); try await Task.sleep(for: .milliseconds(900))
        #expect(abs(s.contentView.bounds.origin.y - antes) > 300)
    }
    /// Na menor janela, com o título mais longo, o topo não pode passar da largura.
    @Test func topoComTituloLongoCabe() async throws {
        let m = try modelo(canais: 1); m.canais[0].titulo = String(repeating: "título comprido ", count: 8)
        _ = m.estado(m.canais[0].id)
        let v = NSHostingController(rootView: ConversaView(id: m.canais[0].id).environment(m))
        #expect(v.sizeThatFits(in: CGSize(width: 688, height: 620)).width <= 688)
    }
    /// Um mouse comum não rola para o lado: sem esta barra, a linha comprida ficaria cortada sem aviso.
    @Test func codigoCompridoTemBarraDeLado() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id
        m.estado(id).itens = [ItemConversa(.claude, "```\n" + String(repeating: "comando-comprido ", count: 80) + "\n```")]
        let (w, h) = try await janela(ConversaView(id: id).environment(m), 688, 620); defer { w.close() }
        let codigo = try #require(rolagens(h).flatMap { [$0] + rolagens($0.documentView ?? NSView()) }.first { ($0.documentView?.frame.width ?? 0) > $0.contentView.bounds.width + 100 })
        #expect(codigo.hasHorizontalScroller)
    }
    @Test func editorDeRegrasSemBarra() async throws {
        let (w, h) = try await janela(TextEditor(text: .constant((0..<200).map { "Regra \($0)" }.joined(separator: "\n"))).rolagemLimpa(editor: true), 400, 300); defer { w.close() }
        let s = try #require(rolagens(h).first)
        s.scrollerStyle = .legacy; h.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(200))
        #expect(!barraAparece(s))
        let t = try #require(s.documentView as? NSTextView)
        #expect(!t.isAutomaticDashSubstitutionEnabled && !t.isAutomaticQuoteSubstitutionEnabled)
    }
    /// Clicar de novo em Cérebro com o cursor nas regras: o cofre cobre a tela e a digitação não entra na nota.
    @Test func cofreTiraOCursorDasRegras() async throws {
        let m = try modelo(canais: 0); m.tela = .cerebro
        let (w, h) = try await janela(CerebroView().environment(m), 800, 600); defer { w.close() }
        try await Task.sleep(for: .seconds(EntradaCofre.duracao))
        let editor = try #require(rolagens(h).compactMap { $0.documentView as? NSTextView }.first)
        w.makeFirstResponder(editor); try await Task.sleep(for: .milliseconds(200))
        #expect(w.firstResponder === editor)
        m.visitas += 1; try await Task.sleep(for: .milliseconds(400))
        #expect(w.firstResponder !== editor)
    }
}
