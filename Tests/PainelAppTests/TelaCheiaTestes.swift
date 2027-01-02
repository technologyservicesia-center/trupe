import AppKit
import SwiftUI
import Testing
@testable import PainelApp

/// Diz que está em tela cheia sem tomar a tela do Mac. Sem som, como a `JanelaMuda`.
private final class JanelaCheia: NSWindow {
    override func noResponder(for s: Selector) {}
    override var styleMask: NSWindow.StyleMask { get { super.styleMask.union(.fullScreen) } set { super.styleMask = newValue } }
}
extension RolagemTestes {
    /// Em tela cheia o app vai até o alto, sem uma faixa vazia em cima.
    @Test func telaCheiaVaiAteOAlto() async throws {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false; _ = NSApplication.shared
        let w = JanelaCheia(contentRect: NSRect(x: -4000, y: -4000, width: 960, height: 640), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.alphaValue = 0
        let h = NSHostingView(rootView: Raiz().environment(m).frame(width: 960, height: 640).preferredColorScheme(Self.temaDaRodada)); w.contentView = h; w.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(300)); #expect(NSApp.windows.contains { $0.styleMask.contains(.fullScreen) })
        NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: w); try await Task.sleep(for: .milliseconds(400))
        let r = try #require(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r); let e = r.pixelsWide / 960
        // A linha que separa o menu da sala começa no primeiro ponto da tela.
        let alto = try #require(r.colorAt(x: 271 * e, y: 4 * e)), meio = try #require(r.colorAt(x: 271 * e, y: 300 * e)), sala = try #require(r.colorAt(x: 280 * e, y: 4 * e))
        #expect(alto == meio && alto != sala); await m.encerrar(); w.close()
    }
}
