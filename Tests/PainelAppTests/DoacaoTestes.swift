import AppKit
import PainelCore
import SwiftUI
import Testing
import Vision
@testable import PainelApp

extension RolagemTestes {
    private var pixTeste: Pix { Pix(chave: "123e4567-e12b-12d1-a456-426655440000", nome: "TRUPE", cidade: "BRASIL")! }
    private func ler(_ h: NSView) throws -> [String] {
        let r = try #require(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r)
        let p = VNDetectBarcodesRequest(); p.symbologies = [.qr]; try VNImageRequestHandler(cgImage: #require(r.cgImage)).perform([p])
        return (p.results ?? []).compactMap(\.payloadStringValue)
    }
    private func apertar(_ w: NSWindow, _ c: String, _ codigo: UInt16) throws {
        _ = w.performKeyEquivalent(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: codigo)))
    }
    /// A animação acaba, o convite aparece, um leitor de verdade lê o código, e só o clique entra no app.
    @Test func doacaoDepoisDaAnimacao() async throws {
        var entrou = false; let area = NSPasteboard(name: .init("trupe-doacao-\(UUID())")); defer { area.releaseGlobally() }
        let (w, h) = try await janela(Abertura(pix: pixTeste, area: area) { entrou = true }, 960, 620); defer { w.close() }
        #expect(try ler(h).isEmpty); try apertar(w, "\u{1b}", 53); try await Task.sleep(for: .milliseconds(900)); #expect(try ler(h).isEmpty && !entrou)
        try await apertarPular(w); try await esperar { (try? ler(h)) == [pixTeste.codigo] }; try await Task.sleep(for: .milliseconds(600)); try foto(h, "doacao-1")
        // Fica à espera: ninguém entra sozinho.
        #expect(!entrou && area.string(forType: .string) == nil)
        try await clicar(w, 480, 552); try await esperar { entrou }
    }
    @Test func doacaoCopiaEEntraPelaTecla() async throws {
        for (c, n) in [("\r", 36), ("\u{1b}", 53)] as [(String, UInt16)] {
            var entrou = 0; let area = NSPasteboard(name: .init("trupe-doacao-\(UUID())")); defer { area.releaseGlobally() }; area.clearContents(); area.setString("de antes", forType: .string)
            let (w, h) = try await janela(TelaDoacao(pix: pixTeste, area: area) { entrou += 1 }.cenaNoturna(), 1512, 900); defer { w.close() }
            #expect(area.string(forType: .string) == "de antes" && entrou == 0); try await clicar(w, 808, 577); try foto(h, "doacao-2-copiado"); #expect(area.string(forType: .string) == pixTeste.codigo)
            try await Task.sleep(for: .milliseconds(600)); try apertar(w, c, n); try apertar(w, c, n); try await esperar { entrou > 0 }; try await Task.sleep(for: .milliseconds(200)); #expect(entrou == 1)
        }
    }
    /// A tecla repetida que pulou a animação não leva o convite junto.
    @Test func teclaRepetidaNaoPulaODoacao() async throws {
        var entrou = false; let (w, _) = try await janela(Color.clear, 960, 620); defer { w.close() }
        w.contentView = NSHostingView(rootView: TelaDoacao(pix: pixTeste) { entrou = true }); let antes = ContinuousClock.now
        repeat { try apertar(w, "\u{1b}", 53); try await Task.sleep(for: .milliseconds(30)) } while ContinuousClock.now - antes < .milliseconds(250)
        try await Task.sleep(for: .milliseconds(450)); #expect(!entrou)
        try apertar(w, "\u{1b}", 53); try await esperar { entrou }
    }
    /// O código do app de verdade, na menor janela: um leitor lê e nada fica cortado.
    @Test func doacaoDoAppSeLe() async throws {
        let p = try #require(Doacao.pix), (w, h) = try await janela(Raiz().environment(modelo(canais: 1)), 960, 620); defer { w.close() }
        for _ in 0..<2 { try await Task.sleep(for: .milliseconds(700)); try await apertarPular(w) }
        try await esperar { (try? ler(h)) == [p.codigo] }; try await Task.sleep(for: .milliseconds(600)); try foto(h, "doacao-3-app")
    }
    /// Sem chave não há o que mostrar: a abertura entra direto.
    @Test func semChaveEntraDireto() async throws {
        var entrou = false; let (w, h) = try await janela(Abertura(pix: nil) { entrou = true }, 960, 620); defer { w.close() }
        try await Task.sleep(for: .milliseconds(600)); try await apertarPular(w); try await Task.sleep(for: .milliseconds(900)); try await apertarPular(w); try await esperar { entrou }; #expect(try ler(h).isEmpty)
    }
}
