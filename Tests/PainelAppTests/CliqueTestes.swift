import AppKit
import Foundation
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// A tela World numa janela invisível, com cliques de verdade do macOS.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct CliqueTestes {
    let raiz = PastaDeTeste.nova("clique")

    func janela(_ m: ModeloPainel) -> NSWindow {
        _ = NSApplication.shared
        let w = JanelaMuda(contentRect: NSRect(x: -4000, y: -4000, width: 968, height: 800), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: MundoView().environment(m).frame(width: 968, height: 800))
        w.alphaValue = 0
        w.orderFrontRegardless()
        return w
    }
    func passar(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func evento(_ t: NSEvent.EventType, _ p: CGPoint, _ w: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: NSPoint(x: p.x, y: 800 - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0)!
    }
    func clicar(_ p: CGPoint, _ w: NSWindow) async {
        // Ninguém clica no que ainda não apareceu: com o Mac ocupado, o botão podia não estar montado, e o clique se perdia.
        w.contentView?.layoutSubtreeIfNeeded(); w.displayIfNeeded()
        // Sem espera no meio: com o Mac ocupado, ela viraria um clique longo, que não é reconhecido.
        w.sendEvent(evento(.leftMouseDown, p, w)); w.sendEvent(evento(.leftMouseUp, p, w)); await passar(0.3)
    }

    /// O primeiro clique já vale, mesmo com outro app na frente: sem isso o macOS só ativaria a janela.
    @Test func cliquesNoPredio() async throws {
        try FileManager.default.createDirectory(at: raiz.appending(path: "Cerebro"), withIntermediateDirectories: true)
        let falso = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "claude-falso.py")
        let m = try ModeloPainel(casa: raiz, raiz: raiz.appending(path: "dados"), base: raiz.appending(path: "Cerebro"), pastaAgentes: raiz.appending(path: "agentes"), executavel: falso, cofre: CofreTeste())
        m.tela = .mundo
        let w = janela(m); defer { w.close() }
        await passar(0.6)
        #expect(!w.isKeyWindow)
        // Durante a viagem, um clique em qualquer lugar vai direto para o prédio, mesmo em cima do policial.
        await clicar(CGPoint(x: 333, y: 752), w)
        #expect(m.tela == .mundo)
        await passar(0.5)
        await clicar(CGPoint(x: 333, y: 752), w)
        #expect(m.tela == .cerebro)
    }
}
