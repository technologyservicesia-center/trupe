import SwiftUI

/// Vai de `a` até `b` entre os instantes `de` e `ate`, parado antes e depois.
func leva(_ t: Double, _ de: Double, _ ate: Double, _ a: Double, _ b: Double) -> Double {
    a + (b - a) * min(max((t - de) / (ate - de), 0), 1)
}
/// Sobe até `alto` e volta a zero entre `de` e `ate`.
func arco(_ t: Double, _ de: Double, _ ate: Double, _ alto: Double) -> Double {
    let u = min(max((t - de) / (ate - de), 0), 1)
    return alto * 4 * u * (1 - u)
}

/// Palco de 120 x 65 pixels grandes, centralizado na janela. O chão fica na linha 46.
/// `esq`, `dir`, `topo` e `base` são as bordas reais da janela, para o cenário nunca acabar antes dela.
struct Palco {
    static let largura = 120.0, altura = 65.0, chao = 46.0
    let ctx: GraphicsContext
    let ponto: Double
    private let ox: Double, oy: Double
    let esq: Double, dir: Double, topo: Double, base: Double

    init(_ ctx: GraphicsContext, _ tam: CGSize) {
        self.ctx = ctx
        ponto = Self.ponto(tam)
        ox = ((tam.width - Self.largura * ponto) / 2).rounded(); oy = ((tam.height - Self.altura * ponto) / 2).rounded()
        esq = -ox / ponto; dir = Self.largura + ox / ponto + 1
        topo = -oy / ponto; base = Self.altura + oy / ponto + 1
    }
    static func ponto(_ tam: CGSize) -> Double { max(1, min(tam.width / largura, tam.height / altura).rounded(.down)) }

    func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) {
        guard w > 0, h > 0 else { return }
        // Bordas em pontos inteiros: sem isso aparecem listras entre as linhas de quem está em movimento.
        let x0 = (ox + x * ponto).rounded(), y0 = (oy + y * ponto).rounded()
        let x1 = (ox + (x + w) * ponto).rounded(), y1 = (oy + (y + h) * ponto).rounded()
        ctx.fill(Path(CGRect(x: x0, y: y0, width: max(x1 - x0, 1), height: max(y1 - y0, 1))), with: .color(c))
    }
    func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Character) { r(x, y, w, h, Fantasia.cor(c)) }

    /// Desenho em texto; `x` e `y` são o canto de cima, à esquerda. Pixels iguais vizinhos viram um retângulo só.
    func mapa(_ linhas: [String], _ x: Double, _ y: Double, espelho: Bool = false) {
        let x = (x * 2).rounded() / 2, y = (y * 2).rounded() / 2
        for (l, texto) in linhas.enumerated() {
            let cs = espelho ? Array(texto.reversed()) : Array(texto)
            var i = 0
            while i < cs.count {
                var f = i + 1
                while f < cs.count, cs[f] == cs[i] { f += 1 }
                if cs[i] != "." { r(x + Double(i), y + Double(l), Double(f - i), 1, cs[i]) }
                i = f
            }
        }
    }

    /// Personagem com o meio em `x` e os pés em `y`.
    func ator(_ f: Fantasia?, _ x: Double, _ humor: Humor = .parado, _ t: Double, y: Double = chao, espelho: Bool = false, chapeu: Bool = true) {
        let n = Int(t / 0.14) + 1
        let y = y - 10 - (humor == .feliz && n % 4 < 2 ? 1 : 0)
        mapa(Sprite.quadro(humor, n), x - 8, y, espelho: espelho)
        guard let f else { return }
        for (l, linha) in f.rosto { mapa([linha], x - 8, y + Double(l), espelho: espelho) }
        if chapeu { mapa(f.chapeu, x - 8, y - Double(f.chapeu.count), espelho: espelho) }
    }

    /// Letras soltas do cenário.
    func letras(_ s: String, _ x: Double, _ y: Double, _ cor: Color = Tema.texto) {
        TextoPixel.pintar(s.uppercased(), CGFloat(ponto / 2), cor, ctx, x: ox + x * ponto, y: oy + y * ponto)
    }
    /// Fala curta em um balão; `x` é o meio dele e `y` a ponta de baixo.
    func fala(_ s: String, _ x: Double, _ y: Double, cor: Color = .black) {
        let larg = Double(s.count) * 3 + 3
        let x = min(max(x - larg / 2, esq + 1), dir - larg - 2)
        r(x, y - 8, larg, 6, "W"); r(x + 1, y - 9, larg - 2, 8, "W"); r(x + larg / 2 - 1, y - 1, 2, 1, "W")
        letras(s, x + 2, y - 8.5, cor)
    }

    func ceu(_ cor: Color, _ t: Double, estrelas: Int = 60) {
        r(esq, topo, dir - esq, base - topo, cor)
        for i in 0..<estrelas {
            let x = esq + Double((i * 197) % 1000) / 1000 * (dir - esq), y = topo + Double((i * 131) % 997) / 997 * (Self.chao - topo - 4)
            r(x, y, 0.4, 0.4, .white.opacity((Int(t * 3) + i) % 7 == 0 ? 0.8 : 0.25))
        }
    }
    func terra(_ cor: Color, _ borda: Color) {
        r(esq, Self.chao, dir - esq, base - Self.chao, cor)
        r(esq, Self.chao, dir - esq, 1, borda)
    }
    func disco(_ cx: Double, _ cy: Double, _ raio: Double, _ c: Color) {
        var y = -raio
        while y < raio {
            let meia = (raio * raio - (y + 0.5) * (y + 0.5)).squareRoot().rounded()
            if meia > 0 { r(cx - meia, cy + y, meia * 2, 1, c) }
            y += 1
        }
    }
}
