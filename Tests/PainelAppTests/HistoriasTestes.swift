import AppKit
import SwiftUI
import Testing
@testable import PainelApp

@MainActor @Suite struct HistoriasTestes {
    @Test func saoDozeHistoriasCompletas() {
        #expect(Historia.todas.count == 12 && Set(Historia.todas.map(\.id)).count == 12)
        for h in Historia.todas {
            #expect(FontePixel.desenha(h.titulo), "\(h.id)")
            #expect(h.legendas.map(\.0) == h.legendas.map(\.0).sorted(), "\(h.id)")
            // A última legenda fica tempo suficiente para ler.
            #expect(h.duracao - (h.legendas.last?.0 ?? h.duracao) >= 2, "\(h.id)")
        }
    }
    @Test func objetosDeCenaSaoRetangulares() {
        for o in Objeto.todos { #expect(Set(o.map(\.count)).count == 1, "\(o)") }
    }
    @Test func passaPorTodasAntesDeRepetir() {
        let ids = Historia.todas.map(\.id)
        var fila: [String] = [], ultima: String?
        for _ in 0..<20 {
            var vistas: [String] = []
            for _ in ids {
                let r = Historia.proxima(restantes: fila, ultima: ultima)
                #expect(r.id != ultima)
                fila = r.restantes; ultima = r.id; vistas.append(r.id)
            }
            #expect(Set(vistas) == Set(ids))
        }
        // Fila antiga com historinha que não existe mais não atrapalha.
        #expect(ids.contains(Historia.proxima(restantes: ["sumiu"], ultima: nil).id))
    }
    @Test func sorteioFicaGuardadoEntreAberturas() throws {
        let nome = "teste-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: nome))
        defer { d.removePersistentDomain(forName: nome) }
        #expect(Set((0..<12).map { _ in Historia.sortear(d).id }).count == 12)
    }
    /// Desenha todas as cenas em janelas de vários tamanhos. Com PAINEL_CENAS=<pasta>, salva folhas para conferir.
    @Test(arguments: Historia.todas) func desenhaDoComecoAoFim(_ h: Historia) throws {
        func quadro(_ t: Double, _ tam: CGSize) -> CGImage? {
            ImageRenderer(content: QuadroHistoria(historia: h, t: t, tamanho: tam).frame(width: tam.width, height: tam.height)).cgImage
        }
        for t in stride(from: 0, through: h.duracao, by: 0.2) { #expect(quadro(t, CGSize(width: 400, height: 300)) != nil, "\(h.id) em \(t)") }
        for tam in [CGSize(width: 1, height: 1), CGSize(width: 1900, height: 700)] { #expect(quadro(h.duracao, tam) != nil) }
        guard let pasta = ProcessInfo.processInfo.environment["PAINEL_CENAS"] else { return }
        let tam = CGSize(width: 620, height: 400)
        let folha = VStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { l in
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { c in
                        QuadroHistoria(historia: h, t: 0.6 + (h.duracao - 0.7) * Double(l * 3 + c) / 11, tamanho: tam).frame(width: tam.width, height: tam.height).clipped()
                    }
                }
            }
        }.background(.gray)
        let r = ImageRenderer(content: folha)
        let png = try #require(r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        try png.write(to: URL(fileURLWithPath: pasta).appendingPathComponent("\(h.id).png"))
    }
}
