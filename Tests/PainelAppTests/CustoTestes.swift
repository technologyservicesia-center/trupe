import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O conteúdo de uma janela de teste, que conta as vezes em que ela é refeita.
private final class Contada: NSHostingView<AnyView> { var vezes = 0; override func layout() { vezes += 1; super.layout() } }

/// Com a tela parada, a janela só é refeita quando um bichinho dá um passo. Presa ao ritmo do monitor, ela gastava processador e bateria o dia todo.
extension RolagemTestes {
    private static func processador() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
    private func contada(_ v: some View) -> (JanelaMuda, Contada) {
        _ = NSApplication.shared
        let w = JanelaMuda(contentRect: NSRect(x: -4000, y: -4000, width: 1240, height: 800), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        let h = Contada(rootView: AnyView(v.frame(width: 1240, height: 800).environment(\.controlActiveState, .key).preferredColorScheme(Self.temaDaRodada)))
        w.isReleasedWhenClosed = false; w.alphaValue = 0; w.contentView = h; w.orderFrontRegardless(); return (w, h)
    }
    /// Quantas vezes por segundo a janela inteira é refeita. O gasto sai no registro, para comparar.
    private func vezes(_ h: Contada, _ nome: String, depois: Double, durante: Double = 2) async throws -> Double {
        try await Task.sleep(for: .seconds(depois)); let antes = Self.processador(), n = h.vezes, c = ContinuousClock.now
        try await Task.sleep(for: .seconds(durante)); let d = (ContinuousClock.now - c) / .seconds(1), v = Double(h.vezes - n) / d
        print("GASTO \(nome): \(Int((Self.processador() - antes) / d * 100))% · \(String(format: "%.1f", v)) vezes por segundo"); return v
    }
    private func pronto() throws -> ModeloPainel { let m = try modelo(canais: 8); m.logado = true; m.abertura = false; return m }

    @Test(arguments: [false, true]) func conversaSoSeRefazNoPasso(_ trabalhando: Bool) async throws {
        let m = try pronto(), id = m.canais[0].id, e = m.estado(id); e.itens = Self.conversaVariada(60); e.trabalhando = trabalhando; m.tela = .canal(id)
        let (w, h) = contada(Raiz().environment(m)); defer { w.close() }
        let v = try await vezes(h, trabalhando ? "trabalhando" : "conversa", depois: 2.5); #expect(v > 3 && v < 40); await m.fecharTudo()
    }
    /// As salas têm uma cena de entrada, de poucos segundos, no ritmo do monitor: mede depois dela.
    @Test(arguments: [Tela.inicio, .mundo, .cerebro, .faxina, .marketing, .codigo, .tarefas]) func salaSoSeRefazNoPasso(_ t: Tela) async throws {
        let m = try pronto(); m.tela = t; let (w, h) = contada(Raiz().environment(m)); defer { w.close() }
        let v = try await vezes(h, "\(t)", depois: [.inicio, .codigo, .tarefas].contains(t) ? 2.5 : 6.5); #expect(v > 3 && v < 40); await m.fecharTudo()
    }
    /// Cada um começa numa hora, mas todos dão o passo juntos: oito custam o mesmo que um.
    @Test func oitoBichinhosDaoOPassoJuntos() async throws {
        struct Fila: View {
            @State private var n = 1
            var body: some View { HStack { ForEach(0..<n, id: \.self) { _ in Bichinho(humor: .pensando) } }.task { while n < 8 { try? await Task.sleep(for: .milliseconds(70)); n += 1 } } }
        }
        let (w, h) = contada(Fila()); defer { w.close() }; let v = try await vezes(h, "oito bichinhos", depois: 1.5); #expect(v > 3 && v < 14)
    }
    /// Com a janela coberta ou minimizada, ninguém se mexe; ao voltar, todos continuam.
    @Test func escondidaNadaSeMexe() async throws {
        defer { Olho.comum.aVista = true }; let (w, h) = contada(Passeio(humor: .pensando)); defer { w.close() }
        for (nome, sim) in [("à vista", true), ("escondida", false), ("de volta", true)] {
            Olho.comum.aVista = sim; let v = try await vezes(h, nome, depois: 0.5, durante: 1); #expect(sim ? v > 5 : v < 1, "\(nome): \(v)")
        }
    }
}
