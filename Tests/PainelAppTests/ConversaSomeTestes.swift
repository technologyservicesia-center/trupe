import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

extension RolagemTestes {
    /// Uma conversa com respostas de tamanhos bem diferentes, como as de verdade.
    static func conversaVariada(_ n: Int, semente: Int = 7) -> [ItemConversa] {
        var s = UInt64(semente); func r(_ m: Int) -> Int { s = s &* 6364136223846793005 &+ 1442695040888963407; return Int(s >> 33) % m }
        func frase(_ p: Int) -> String { (0..<p).map { _ in ["conversa", "arquivo", "do", "projeto", "tela", "para", "mudar", "agora", "com", "teste"][r(10)] }.joined(separator: " ") + "." }
        return (0..<n).map { i in
            switch r(10) {
            case 0, 1: ItemConversa(.pessoa, frase(4 + r(30)))
            case 2, 3, 4, 5: ItemConversa(.ferramenta, "Bash", detalhe: frase(6), passo: "p\(i)")
            case 6: ItemConversa(.aviso, "Você parou a tarefa.")
            case 7: ItemConversa(.claude, frase(12))
            default: ItemConversa(.claude, "## Resultado\n" + frase(40) + "\n\n" + (0..<(4 + r(24))).map { _ in "- **Item:** " + frase(5 + r(25)) }.joined(separator: "\n") + "\n\n```\n" + (0..<(2 + r(14))).map { _ in frase(6) }.joined(separator: "\n") + "\n```\n" + frase(30))
            }
        }
    }
    /// A rolagem da conversa: a maior da janela, e não a do menu.
    func rolagemDaConversa(_ h: NSView) throws -> NSScrollView { try #require(rolagens(h).max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) }
    /// A maior faixa sem nada desenhado dentro da conversa, em pontos.
    func faixaVazia(_ h: NSView, em rolagem: NSScrollView? = nil) throws -> (vazia: Double, alto: Double) {
        let s = try rolagem ?? rolagemDaConversa(h), f = h.convert(s.bounds, from: s), b = try imagem(h), e = Double(b.pixelsHigh) / h.bounds.height
        let d = try #require(b.bitmapData), bpp = b.bitsPerPixel / 8, bpr = b.bytesPerRow, y0 = h.isFlipped ? f.minY : h.bounds.height - f.maxY
        var maior = 0, corrida = 0
        for y in Int(y0 * e) + 2..<min(Int((y0 + f.height) * e) - 2, b.pixelsHigh) {
            let l = d + y * bpr; var cheia = false
            let x0 = Int(f.minX * e) + 4
            for x in x0 + 4..<Int(f.maxX * e) - 4 { let p = l + x * bpp, q = l + x0 * bpp; if abs(Int(p[0]) - Int(q[0])) + abs(Int(p[1]) - Int(q[1])) + abs(Int(p[2]) - Int(q[2])) > 24 { cheia = true; break } }
            corrida = cheia ? 0 : corrida + 1; maior = max(maior, corrida)
        }
        return (Double(maior) / e, f.height)
    }
    @Test func conversaCurtaNaoSome() async throws { try await conversaNaoSome(8) }
    @Test func conversaMediaNaoSome() async throws { try await conversaNaoSome(40) }
    @Test func conversaLongaNaoSome() async throws { try await conversaNaoSome(200) }
    /// A resposta chega, vira mensagem, vem comando, a pessoa rola, para e troca de canal: em nenhum momento a conversa fica vazia.
    private func conversaNaoSome(_ n: Int) async throws {
        let m = try modelo(canais: 2), id = m.canais[0].id, e = m.estado(id); e.itens = Self.conversaVariada(n); m.estado(m.canais[1].id).itens = Self.conversaVariada(5, semente: 3)
        m.tela = .canal(id); m.logado = true; m.abertura = false
        let (w, h) = try await janela(Raiz().environment(m), 1400, 900); defer { w.close() }
        var vazios = Set<String>()
        func olhar(_ o: String) async throws {
            for _ in 0..<2 { try await Task.sleep(for: .milliseconds(40)); let (v, a) = try faixaVazia(h); if v > a * 0.35 { if vazios.isEmpty { try foto(h, "conversa-some-\(n)") }; vazios.insert(o) } }
        }
        try await olhar("aberta")
        for volta in 0..<3 {
            e.itens.append(ItemConversa(.pessoa, "Pedido \(volta)")); e.trabalhando = true; try await olhar("pontinhos")
            let t = Self.conversaVariada(30, semente: 11 + volta).last { $0.tipo == .claude && $0.texto.count > 900 }!.texto
            for k in stride(from: 60, through: t.count, by: 300) { e.parcial = String(t.prefix(k)); try await olhar("escrevendo") }
            e.parcial = ""; e.itens.append(ItemConversa(.claude, t)); try await olhar("virou mensagem")
            for k in 0..<3 { e.itens.append(ItemConversa(.ferramenta, "Bash", detalhe: "Passo \(k)", passo: "x\(volta)\(k)")); try await olhar("comando") }
            if volta == 1 { let s = try rolagemDaConversa(h); for _ in 0..<4 { s.scrollWheel(with: try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 400, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))); try await olhar("rolou para cima") } }
            if volta == 2 { e.trabalhando = false; e.itens.append(ItemConversa(.aviso, "Você parou a tarefa.")); try await olhar("parou") }
            m.tela = .canal(m.canais[1].id); try await olhar("outro canal"); m.tela = .canal(id); try await olhar("voltou")
            e.trabalhando = false; try await olhar("fim")
        }
        #expect(vazios.isEmpty, "a conversa ficou vazia: \(vazios.sorted().joined(separator: ", "))"); await m.fecharTudo()
    }
}
