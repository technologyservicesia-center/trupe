import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O tema claro e o escuro: a escolha em Configurações, a leitura das cores e as cenas de noite.
extension RolagemTestes {
    func componentes(_ c: Color, _ tema: ColorScheme) -> [Double] {
        var e = EnvironmentValues(); e.colorScheme = tema
        let r = c.resolve(in: e); return [r.red, r.green, r.blue].map(Double.init)
    }
    func contraste(_ a: Color, _ b: Color, _ tema: ColorScheme) -> Double {
        func luz(_ c: Color) -> Double {
            let v = componentes(c, tema).map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
        }
        let l = [luz(a), luz(b)].sorted(); return (l[1] + 0.05) / (l[0] + 0.05)
    }
    /// 4,5 para 1 é o mínimo recomendado para letra pequena.
    @Test(arguments: [ColorScheme.light, .dark]) func tudoSeLeNosDoisTemas(_ tema: ColorScheme) {
        let cores = [("laranja", Tema.laranja), ("verde", Tema.verde), ("amarelo", Tema.amarelo), ("vermelho", Tema.vermelho)]
        for (nome, c) in cores + [("texto", Tema.texto), ("apagado", Tema.apagado)] {
            for (onde, f) in [("fundo", Tema.fundo), ("painel", Tema.painel), ("elevado", Tema.elevado)] { #expect(contraste(c, f, tema) >= 4.5, "\(nome) em \(onde), \(tema)") }
        }
        for (nome, c) in cores { #expect(contraste(Tema.sobreCor, c, tema) >= 4.5, "letra sobre \(nome), \(tema)") }
    }
    /// As cenas são desenhos de noite: a roupa branca não pode escurecer no tema claro.
    @Test func cenasFicamNoTomDaNoite() {
        #expect(Fantasia.cor("W").tinta == Color(red: 0.95, green: 0.94, blue: 0.90).tinta)
        #expect(componentes(Tema.pano, .light) != componentes(Tema.pano, .dark))
    }
    func fundo(_ h: NSView, _ x: Double, _ y: Double) throws -> Double {
        let r = try #require(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r); let k = Double(r.pixelsWide) / h.bounds.width
        let c = try #require(r.colorAt(x: Int(x * k), y: Int(y * k))?.usingColorSpace(.sRGB)); return (c.redComponent + c.greenComponent + c.blueComponent) / 3
    }
    /// O medidor da sessão fica por cima das cenas: enquanto uma passa, ele usa as letras da noite.
    @Test func medidorSeLeSobreACenaNoTemaClaro() async throws {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false; await m.lerUso(); m.tela = .cerebro
        let (w, h) = try await janela(Raiz().environment(m), 960, 640, tema: .light); defer { w.close() }
        /// O ponto mais claro e o mais escuro em volta da palavra “Sessão”.
        func faixa() throws -> (Double, Double) {
            let r = try #require(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r); let k = Double(r.pixelsWide) / h.bounds.width
            let v = (748 * Int(k)..<790 * Int(k)).flatMap { x in (12 * Int(k)..<24 * Int(k)).compactMap { y in r.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.greenComponent } }.map(Double.init)
            return (try #require(v.max()), try #require(v.min()))
        }
        let cena = try faixa(); #expect(cena.0 > 0.5 && cena.1 < 0.2, "\(cena)"); try foto(h, "claro-cofre")
        try await clicar(w, 906, 632); try await Task.sleep(for: .milliseconds(500)); let tela = try faixa(); #expect(tela.0 > 0.9 && tela.1 < 0.6, "\(tela)"); try foto(h, "claro-cerebro")
        m.tela = .mundo; try await Task.sleep(for: .milliseconds(400)); try await clicar(w, 906, 632); try await Task.sleep(for: .milliseconds(500)); let mundo = try faixa(); #expect(mundo.0 > 0.9, "\(mundo)"); try foto(h, "claro-mundo")
        m.tela = .canal(m.canais[0].id); try await Task.sleep(for: .milliseconds(300)); try foto(h, "claro-conversa")
        m.novoCanal = true; try await Task.sleep(for: .milliseconds(300)); try foto(h, "claro-novo"); await m.fecharTudo()
    }
    /// O clique muda o app na hora, fica guardado, e a próxima abertura já vem no tema escolhido.
    @Test func escolherOTemaMudaEFicaGuardado() async throws {
        let nome = "tema-\(UUID())", d = try #require(UserDefaults(suiteName: nome)); defer { d.removePersistentDomain(forName: nome) }
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; m.tela = .inicio
        let (w, h) = try await janela(Raiz().environment(m).defaultAppStorage(d), 960, 640, tema: nil); defer { w.close() }
        #expect(d.string(forKey: Aparencia.chave) == nil); let antes = try fundo(h, 12, 600); #expect(antes < 0.15)
        m.configuracoes = true; try await Task.sleep(for: .milliseconds(300)); try foto(h, "tema-escuro")
        try await clicar(w, 703, 251); try await Task.sleep(for: .milliseconds(400)); try foto(h, "tema-claro")
        #expect(d.string(forKey: Aparencia.chave) == Aparencia.claro.rawValue)
        m.configuracoes = false; try await Task.sleep(for: .milliseconds(300)); let claro = try fundo(h, 12, 600); #expect(claro > 0.85)
        let (n, hn) = try await janela(Raiz().environment(m).defaultAppStorage(d), 960, 640, tema: nil); defer { n.close() }
        let nova = try fundo(hn, 12, 600); #expect(nova > 0.85)
        // E volta.
        m.configuracoes = true; try await Task.sleep(for: .milliseconds(300)); try await clicar(w, 625, 251); m.configuracoes = false; try await Task.sleep(for: .milliseconds(400))
        let volta = try fundo(h, 12, 600); #expect(volta < 0.15 && d.string(forKey: Aparencia.chave) == Aparencia.escuro.rawValue)
        await m.fecharTudo()
    }
}
