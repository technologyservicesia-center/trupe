import SwiftUI

/// Cor 0xRRGGBB. Dentro do quadro, o byte de cima diz se o pixel está pintado (0xFF) ou vazio (0).
typealias Tinta = UInt32

extension Color {
    /// A mesma cor das telas, pronta para o quadro de pixels. As cenas pintadas são sempre de noite.
    var tinta: Tinta {
        var noite = EnvironmentValues(); noite.colorScheme = .dark
        let c = resolve(in: noite)
        func byte(_ v: Float) -> Tinta { Tinta((min(max(v, 0), 1) * 255).rounded()) }
        return 0xFF00_0000 | byte(c.red) << 16 | byte(c.green) << 8 | byte(c.blue)
    }
}

/// `q` vai de 0 (só `a`) a 1 (só `b`).
func mistura(_ a: Tinta, _ b: Tinta, _ q: Double) -> Tinta {
    let k = UInt32(min(max(q, 0), 1) * 256)
    func canal(_ d: UInt32) -> UInt32 { ((((a >> d) & 0xFF) * (256 - k) + ((b >> d) & 0xFF) * k) >> 8) << d }
    return 0xFF00_0000 | canal(16) | canal(8) | canal(0)
}
/// Clareia ou escurece sem mudar o tom.
func brilho(_ c: Tinta, _ q: Double) -> Tinta {
    func canal(_ d: UInt32) -> UInt32 { UInt32(min(Double((c >> d) & 0xFF) * max(q, 0), 255)) << d }
    return 0xFF00_0000 | canal(16) | canal(8) | canal(0)
}
/// Número "sorteado" que é sempre o mesmo para as mesmas coordenadas.
func acaso(_ x: Int, _ y: Int) -> Int {
    var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
    h = (h ^ (h >> 13)) &* 1_274_126_177
    return Int((h ^ (h >> 16)) & 0x7FFF)
}

/// Desenho pronto, com pixels vazios onde aparece o fundo.
struct Figura {
    let l: Int, a: Int
    let px: [Tinta]
}

/// Tela de pixels em memória, ampliada sem suavizar na hora de mostrar.
final class Quadro {
    let l: Int, a: Int
    private var px: [Tinta]
    /// Onde fica o (0, 0) de quem desenha.
    var ox = 0, oy = 0

    init(_ l: Int, _ a: Int) {
        self.l = max(l, 1); self.a = max(a, 1)
        px = Array(repeating: 0, count: self.l * self.a)
    }

    subscript(x: Int, y: Int) -> Tinta {
        get { let i = x + ox, j = y + oy; return i >= 0 && j >= 0 && i < l && j < a ? px[j * l + i] : 0 }
        set { let i = x + ox, j = y + oy; if i >= 0, j >= 0, i < l, j < a { px[j * l + i] = newValue | 0xFF00_0000 } }
    }
    func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ cor: Tinta) {
        let x0 = max(x + ox, 0), x1 = min(x + ox + w, l), y0 = max(y + oy, 0), y1 = min(y + oy + h, a)
        guard x0 < x1, y0 < y1 else { return }
        let c = cor | 0xFF00_0000
        px.withUnsafeMutableBufferPointer { p in
            for j in y0..<y1 { for i in (j * l + x0)..<(j * l + x1) { p[i] = c } }
        }
    }
    /// Mistura a cor com o que já está desenhado; pixels vazios continuam vazios.
    func luz(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ cor: Tinta, _ q: Double) {
        for j in y..<(y + max(h, 0)) { for i in x..<(x + max(w, 0)) { let c = self[i, j]; if c != 0 { self[i, j] = mistura(c, cor, q) } } }
    }
    func disco(_ cx: Int, _ cy: Int, _ raio: Int, _ cor: Tinta) {
        for y in -raio..<raio {
            let d = Double(y) + 0.5, meia = Int((Double(raio * raio) - d * d).squareRoot().rounded())
            r(cx - meia, cy + y, meia * 2, 1, cor)
        }
    }
    /// Troca o conteúdo pelo de outro quadro do mesmo tamanho.
    func copiar(_ o: Quadro) { if o.px.count == px.count { px = o.px } }

    /// Desenha por cima só os pixels pintados. `linhas` recorta o desenho; `subir` o desloca para cima dentro do recorte.
    func cobrir(_ o: Quadro, _ x: Int = 0, _ y: Int = 0, linhas: Range<Int>? = nil, subir: Int = 0) {
        cobrir(o.px, o.l, o.a, x, y, linhas ?? 0..<o.a, subir, false)
    }
    func figura(_ f: Figura, _ x: Int, _ y: Int, espelho: Bool = false, linhas: Range<Int>? = nil) {
        cobrir(f.px, f.l, f.a, x, y, linhas ?? 0..<f.a, 0, espelho)
    }
    private func cobrir(_ o: [Tinta], _ ol: Int, _ oa: Int, _ x: Int, _ y: Int, _ linhas: Range<Int>, _ subir: Int, _ espelho: Bool) {
        let x = x + ox, y = y + oy, i0 = max(-x, 0), i1 = min(l - x, ol)
        guard i0 < i1 else { return }
        o.withUnsafeBufferPointer { o in px.withUnsafeMutableBufferPointer { p in
            for j in linhas where j < oa && y + j - subir >= 0 && y + j - subir < a {
                let de = j * ol, para = (y + j - subir) * l + x
                for i in i0..<i1 { let c = o[de + (espelho ? ol - 1 - i : i)]; if c != 0 { p[para + i] = c } }
            }
        } }
    }

    /// Limiar de 0 a 1 que quebra um degradê em pontinhos, como nos jogos antigos.
    static func trama(_ x: Int, _ y: Int) -> Double { Double(matriz[(y & 3) * 4 + (x & 3)]) / 16 }
    private static let matriz = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

    func imagem() -> CGImage? {
        let dados = px.withUnsafeBytes { Data($0) }
        guard let fonte = CGDataProvider(data: dados as CFData), let cores = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: l, height: a, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: l * 4, space: cores,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: fonte, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    // MARK: letras

    /// Letrinhas de 5 linhas das placas. Acentos ficam acima da letra; a cedilha, embaixo.
    func letrinhas(_ s: String, _ x: Int, _ y: Int, _ cor: Tinta, _ e: Int = 1) {
        var x = x
        for c in s {
            let partes = String(c).decomposedStringWithCanonicalMapping.unicodeScalars
            guard let base = partes.first, let mapa = Self.letras[Character(base)] else { continue }
            let larg = Self.larga(Character(base))
            for (j, bits) in mapa.enumerated() { for i in 0..<larg where bits & (1 << (larg - 1 - i)) != 0 { r(x + i * e, y + j * e, e, e, cor) } }
            for s in partes.dropFirst() { for (i, j) in Self.acentos[s] ?? [] { r(x + i * e, y + j * e, e, e, cor) } }
            x += (larg + 1) * e
        }
    }
    private static func larga(_ c: Character) -> Int { c == "M" || c == "W" ? 5 : c == "N" ? 4 : 3 }
    static func largura(_ s: String) -> Int {
        s.reduce(-1) { $0 + larga(Character(String($1).decomposedStringWithCanonicalMapping.unicodeScalars.first.map(String.init) ?? " ")) + 1 }
    }
    static let letras: [Character: [Int]] = [
        "A": [2, 5, 7, 5, 5], "B": [6, 5, 6, 5, 6], "C": [3, 4, 4, 4, 3], "D": [6, 5, 5, 5, 6], "E": [7, 4, 6, 4, 7], "F": [7, 4, 6, 4, 4],
        "G": [3, 4, 5, 5, 3], "H": [5, 5, 7, 5, 5], "I": [7, 2, 2, 2, 7], "J": [1, 1, 1, 5, 2], "K": [5, 5, 6, 5, 5], "L": [4, 4, 4, 4, 7],
        "M": [17, 27, 21, 17, 17], "N": [9, 13, 11, 9, 9], "O": [2, 5, 5, 5, 2], "P": [6, 5, 6, 4, 4], "Q": [2, 5, 5, 6, 3], "R": [6, 5, 6, 5, 5],
        "S": [3, 4, 2, 1, 6], "T": [7, 2, 2, 2, 2], "U": [5, 5, 5, 5, 7], "V": [5, 5, 5, 5, 2], "W": [17, 17, 21, 27, 17], "X": [5, 5, 2, 5, 5],
        "Y": [5, 5, 2, 2, 2], "Z": [7, 1, 2, 4, 7], "0": [7, 5, 5, 5, 7], "1": [2, 6, 2, 2, 7], "2": [7, 1, 7, 4, 7], "3": [7, 1, 3, 1, 7],
        "4": [5, 5, 7, 1, 1], "5": [7, 4, 7, 1, 7], "6": [7, 4, 7, 5, 7], "7": [7, 1, 1, 2, 2], "8": [7, 5, 7, 5, 7], "9": [7, 5, 7, 1, 7],
        ":": [0, 2, 0, 2, 0], "!": [2, 2, 2, 0, 2], " ": [0, 0, 0, 0, 0],
    ]
    private static let acentos: [Unicode.Scalar: [(Int, Int)]] = [
        "\u{301}": [(2, -3), (1, -2)], "\u{302}": [(1, -3), (0, -2), (2, -2)], "\u{303}": [(1, -3), (2, -3), (0, -2), (1, -2)], "\u{327}": [(1, 5)],
    ]

    /// Letras grandes, as mesmas dos títulos.
    func letras(_ s: String, _ x: Int, _ y: Int, _ escala: Int, _ cor: Tinta) {
        for (n, c) in s.enumerated() {
            func desenhar(_ mapa: [UInt8], _ acima: Int) { for (j, bits) in mapa.enumerated() { for i in 0..<5 where bits & (16 >> UInt8(i)) != 0 { r(x + (n * 6 + i) * escala, y + (j + acima) * escala, escala, escala, cor) } } }
            let partes = String(c).decomposedStringWithCanonicalMapping.unicodeScalars
            guard let base = partes.first else { continue }
            desenhar(FontePixel.letras[Character(base)] ?? [], 0)
            for s in partes.dropFirst() { desenhar(FontePixel.acentos[s] ?? [], s == "\u{327}" ? 7 : -3) }
        }
    }
}

/// O bichinho já fantasiado, em 16 x 15 pixels, com os pés na última linha.
@MainActor enum Boneco {
    private struct Chave: Hashable { let fantasia: Fantasia, pose: Pose, festa: Festa? }
    /// Quem pinta a cena diz a festa antes, e os personagens vestem o chapéu dela.
    static var festa: Festa?
    private static var prontos: [Chave: Figura] = [:]
    static let largura = 16, altura = 15

    static func figura(_ f: Fantasia, _ pose: Pose) -> Figura {
        let chapeu = festa.flatMap { $0.veste(f) ? $0.chapeu : nil } ?? f.chapeu, chave = Chave(fantasia: f, pose: pose, festa: festa)
        if let pronto = prontos[chave] { return pronto }
        var px = [Tinta](repeating: 0, count: largura * altura)
        func linha(_ t: String, _ y: Int) {
            guard y >= 0, y < altura else { return }
            for (x, c) in t.enumerated() where c != "." && x < largura { px[y * largura + x] = Fantasia.cor(c).tinta }
        }
        for (j, t) in Sprite.corpo(pose).enumerated() { linha(t, j + 5) }
        for (j, t) in f.rosto { linha(t, j + 5) }
        for (j, t) in chapeu.enumerated() { linha(t, j + 5 - chapeu.count) }
        let nova = Figura(l: largura, a: altura, px: px)
        prontos[chave] = nova
        return nova
    }
}

extension Quadro {
    /// Personagem com o meio em `x` e os pés logo acima de `pe`.
    @MainActor func boneco(_ f: Fantasia, _ pose: Pose, _ x: Int, _ pe: Int, espelho: Bool = false) {
        figura(Boneco.figura(f, pose), x - 8, pe - Boneco.altura, espelho: espelho)
    }
}
