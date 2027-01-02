import AppKit
import SwiftUI
import Testing
@testable import PainelApp

/// O botão Pular é o mesmo, no mesmo canto, em todas as telas que podem ser puladas.
extension RolagemTestes {
    /// O miolo do botão, sem as bordas, que deixam ver a cena atrás.
    func canto(_ h: NSView) throws -> Data {
        let r = try #require(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r)
        let e = Double(r.pixelsWide) / h.bounds.width, alto = h.bounds.height
        let corte = CGRect(x: (h.bounds.width - 76) * e, y: (alto - 50) * e, width: 46 * e, height: 20 * e)
        let c = try #require(r.cgImage?.cropping(to: corte)), l = c.width, a = c.height
        var px = Data(count: l * a * 4)
        try px.withUnsafeMutableBytes { b in
            let ctx = try #require(CGContext(data: b.baseAddress, width: l, height: a, bitsPerComponent: 8, bytesPerRow: l * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: l, height: a))
        }
        return px
    }
    func apertarPular(_ w: NSWindow) async throws { let v = w.contentView!.bounds; try await clicar(w, v.width - 53, v.height - 40) }

    @Test func pularIgualEmTodasAsTelas() async throws {
        let m = try modelo(canais: 2)
        // O modelo do botão, sozinho sobre o fundo.
        let (w0, h0) = try await janela(Tema.fundo.botaoPular {}, 700, 500); defer { w0.close() }
        let padrao = try canto(h0); #expect(Set(padrao).count > 4)
        let (w1, h1) = try await janela(Tema.fundo, 700, 500); defer { w1.close() }
        #expect(try canto(h1) != padrao)

        var cofre = false, faxina = false, marketing = false, codigo = false, tarefas = false, abertura = false
        let (wc, hc) = try await janela(CofreAbrindo { cofre = true }, 700, 500); defer { wc.close() }
        #expect(try canto(hc) == padrao); try foto(hc, "pular-cofre")
        try await apertarPular(wc); #expect(cofre)

        let (wf, hf) = try await janela(FaxineiraVarrendo { faxina = true }, 700, 500); defer { wf.close() }
        #expect(try canto(hf) == padrao); try foto(hf, "pular-faxina")
        try await apertarPular(wf); #expect(faxina)

        let (wk, hk) = try await janela(ClaqueteBatendo { marketing = true }, 700, 500); defer { wk.close() }
        #expect(try canto(hk) == padrao); try foto(hk, "pular-marketing")
        try await apertarPular(wk); #expect(marketing)

        let (wp, hp) = try await janela(MonitorLigando { codigo = true }, 700, 500); defer { wp.close() }
        #expect(try canto(hp) == padrao); try foto(hp, "pular-codigo")
        try await apertarPular(wp); #expect(codigo)

        let (wt, ht) = try await janela(DespertadorTocando { tarefas = true }, 700, 500); defer { wt.close() }
        #expect(try canto(ht) == padrao); try foto(ht, "pular-tarefas")
        try await apertarPular(wt); #expect(tarefas)

        let (wm, hm) = try await janela(MundoView().environment(m), 700, 500); defer { wm.close() }
        #expect(try canto(hm) == padrao); try foto(hm, "pular-mundo")
        try await apertarPular(wm); for _ in 0..<60 { if try canto(hm) != padrao { break }; try await Task.sleep(for: .milliseconds(50)) }; #expect(try canto(hm) != padrao)

        // As cenas já conferidas continuariam animando e atrasariam a próxima num Mac ocupado.
        for w in [w0, w1, wc, wf, wk, wp, wt, wm] { w.orderOut(nil); w.contentView = nil }
        // Na abertura são duas telas seguidas: a historinha e a Trupe.
        var (wa, ha) = try await janela(Abertura(pix: nil) { abertura = true }, 700, 500); defer { wa.close() }
        #expect(try canto(ha) == padrao); try foto(ha, "pular-historinha")
        // A tela segura o clique duplo por meio segundo. Se a máquina atrasou o primeiro clique mais que isso, a prova recomeça.
        for _ in 0..<8 {
            let antes = ContinuousClock.now; try await apertarPular(wa); if ContinuousClock.now - antes < .milliseconds(450) { break }
            wa.contentView = nil; wa.close(); abertura = false; (wa, ha) = try await janela(Abertura(pix: nil) { abertura = true }, 700, 500)
        }
        // Um segundo clique logo em seguida não pula a Trupe junto.
        try await apertarPular(wa); #expect(!abertura)
        try await Task.sleep(for: .milliseconds(300))
        #expect(try canto(ha) == padrao); try foto(ha, "pular-trupe")
        // Bem antes de a Trupe sair sozinha: quem a fechou foi o clique.
        try await apertarPular(wa); for _ in 0..<50 where !abertura { try await Task.sleep(for: .milliseconds(20)) }
        #expect(abertura)
    }
}
