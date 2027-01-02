import SwiftUI

/// Fonte 5x7 desenhada à mão, usada só em títulos. Cada linha é um número de 5 bits.
enum FontePixel {
    static let letras: [Character: [UInt8]] = [
        "A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30],
        "C": [14, 17, 16, 16, 16, 17, 14], "D": [30, 17, 17, 17, 17, 17, 30],
        "E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
        "G": [14, 17, 16, 23, 17, 17, 14], "H": [17, 17, 17, 31, 17, 17, 17],
        "I": [14, 4, 4, 4, 4, 4, 14], "J": [7, 2, 2, 2, 2, 18, 12],
        "K": [17, 18, 20, 24, 20, 18, 17], "L": [16, 16, 16, 16, 16, 16, 31],
        "M": [17, 27, 21, 21, 17, 17, 17], "N": [17, 25, 21, 19, 17, 17, 17],
        "O": [14, 17, 17, 17, 17, 17, 14], "P": [30, 17, 17, 30, 16, 16, 16],
        "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
        "S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4],
        "U": [17, 17, 17, 17, 17, 17, 14], "V": [17, 17, 17, 17, 17, 10, 4],
        "W": [17, 17, 17, 21, 21, 27, 17], "X": [17, 17, 10, 4, 10, 17, 17],
        "Y": [17, 17, 10, 4, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31],
        "0": [14, 17, 19, 21, 25, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14],
        "2": [14, 17, 1, 6, 8, 16, 31], "3": [30, 1, 1, 14, 1, 1, 30],
        "4": [18, 18, 18, 31, 2, 2, 2], "5": [31, 16, 30, 1, 1, 17, 14],
        "6": [14, 16, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8],
        "8": [14, 17, 17, 14, 17, 17, 14], "9": [14, 17, 17, 15, 1, 1, 14],
        "-": [0, 0, 0, 14, 0, 0, 0], ".": [0, 0, 0, 0, 0, 0, 4],
        "!": [4, 4, 4, 4, 4, 0, 4], "?": [14, 17, 1, 6, 4, 0, 4],
        ":": [0, 4, 0, 0, 0, 4, 0], ",": [0, 0, 0, 0, 0, 4, 8], "'": [4, 4, 0, 0, 0, 0, 0], "\"": [10, 10, 0, 0, 0, 0, 0],
        "(": [2, 4, 8, 8, 8, 4, 2], ")": [8, 4, 2, 2, 2, 4, 8], "_": [0, 0, 0, 0, 0, 0, 31], "&": [12, 18, 20, 8, 21, 18, 13],
        "#": [10, 10, 31, 10, 31, 10, 10], "%": [24, 25, 2, 4, 8, 19, 3], "$": [4, 15, 20, 14, 5, 30, 4], "@": [14, 17, 23, 21, 23, 16, 14], "…": [0, 0, 0, 0, 0, 0, 21], "+": [0, 4, 4, 31, 4, 4, 0], "=": [0, 0, 31, 0, 31, 0, 0], "/": [1, 1, 2, 4, 8, 16, 16],
    ]
    /// Falso se algum caractere não tem desenho (emoji, travessão…): aí o texto usa a fonte comum.
    static func desenha(_ t: String) -> Bool {
        t.uppercased().allSatisfy { c in
            let u = String(c).decomposedStringWithCanonicalMapping.unicodeScalars
            guard let b = u.first else { return true }
            return (b == " " || letras[Character(b)] != nil) && u.dropFirst().allSatisfy { acentos[$0] != nil }
        }
    }
    /// Acentos ocupam duas linhas acima da letra; a cedilha, duas abaixo.
    static let acentos: [Unicode.Scalar: [UInt8]] = [
        "\u{301}": [2, 4], "\u{300}": [8, 4], "\u{302}": [4, 10], "\u{303}": [13, 22], "\u{327}": [4, 8],
    ]
}

struct TextoPixel: View {
    let texto: String
    var ponto: CGFloat = 2
    var cor: Color = Tema.texto

    init(_ texto: String, ponto: CGFloat = 2, cor: Color = Tema.texto) {
        self.texto = texto.uppercased(); self.ponto = ponto; self.cor = cor
    }

    var body: some View {
        Canvas { ctx, _ in Self.pintar(texto, ponto, cor, ctx) }
        .frame(width: CGFloat(max(texto.count * 6 - 1, 1)) * ponto, height: 12 * ponto)
        .accessibilityElement()
        .accessibilityLabel(texto.capitalized)
    }

    /// Desenha o texto (já em maiúsculas) em qualquer canvas.
    nonisolated static func pintar(_ texto: String, _ ponto: CGFloat, _ cor: Color, _ ctx: GraphicsContext, x x0: CGFloat = 0, y y0: CGFloat = 0) {
        func desenhar(_ mapa: [UInt8], x: Int, y: Int) {
            for (l, bits) in mapa.enumerated() {
                for c in 0..<5 where bits & (16 >> UInt8(c)) != 0 {
                    ctx.fill(Path(CGRect(x: x0 + CGFloat(x + c) * ponto, y: y0 + CGFloat(y + l) * ponto, width: ponto, height: ponto)), with: .color(cor))
                }
            }
        }
        for (i, c) in texto.enumerated() {
            let partes = String(c).decomposedStringWithCanonicalMapping.unicodeScalars
            guard let base = partes.first, let mapa = FontePixel.letras[Character(base)] else { continue }
            desenhar(mapa, x: i * 6, y: 3)
            for s in partes.dropFirst() {
                if let a = FontePixel.acentos[s] { desenhar(a, x: i * 6, y: s == "\u{327}" ? 10 : 0) }
            }
        }
    }
}
