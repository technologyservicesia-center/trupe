import Foundation

/// Passa a saída de um programa para a tela com no máximo 32 acentos na mesma letra. A tela guarda uma cópia nova da letra a cada acento:
/// um texto feito para isso, com 65 mil numa letra só, custaria uns 8 GB.
///
/// Recebe um bloco por vez, em ordem, e lembra onde o anterior parou, até no meio de um caractere. Depois de um comando de tela (cor, cursor),
/// acento sem letra nova é retirado: ele cairia numa letra que já passou, e a conta dela recomeçaria. O que não é UTF-8 vira "�".
public struct LimiteAcentos: Sendable {
    static let maximo = 32
    /// Dentro de um comando nada é letra: `ESC [ 1 ; 1 H` leva o cursor de volta, e o "H" não aparece.
    private enum Lugar { case texto, escape, codigo, mensagem }
    private var lugar = Lugar.texto
    private var partido: [UInt8] = []
    private var cabem = 0
    /// A tela tem a própria tabela de letras, que nem sempre combina com a do macOS. Esta conta só recomeça numa letra que as duas dizem ser nova.
    /// O preço: escrita rara numa linha com mais de 128 letras e nenhum espaço, como 43 sílabas coreanas separadas em partes, perde o que passar disso.
    static let maximoSeguidos = 128
    private var seguidos = 0
    /// Depois de uma emenda, a próxima letra pode entrar na anterior mesmo com caracteres sem lugar entre as duas: ela ainda não recomeça a conta.
    private var pendente = false
    private var ultimo: Unicode.Scalar = " "
    /// Depois destes, até uma letra comum entra na anterior: é assim que se escreve uma família de emojis.
    private var emenda = false

    public init() {}

    public mutating func passar(_ bloco: [UInt8]) -> [UInt8] {
        let b = partido.isEmpty ? bloco : partido + bloco
        partido = []
        var saida: [UInt8] = [], daqui = 0, i = 0
        b.withUnsafeBufferPointer { p in
            func copiar(ate fim: Int) { if fim > daqui { saida.append(contentsOf: p[daqui..<fim]) } }
            while i < p.count {
                if p[i] < 0x80 { comum(p[i]); i += 1; continue }
                switch Self.ler(p, i) {
                case .metade: copiar(ate: i); partido = Array(p[i...]); i = p.count; daqui = i
                case .errado:
                    copiar(ate: i); if lugar == .texto { saida += [0xEF, 0xBF, 0xBD] }
                    cabem = 0; i += 1; daqui = i
                case .certo(let s, let n):
                    // Num comando só há ASCII. Um byte alto ali poderia começar outro comando sem este contador ver.
                    if lugar != .texto || !aceita(s) { copiar(ate: i); daqui = i + n }
                    i += n
                }
            }
            if daqui > 0 { copiar(ate: p.count) }
        }
        return daqui == 0 ? b : saida
    }

    private mutating func comum(_ x: UInt8) {
        switch lugar {
        case .texto:
            if x >= 0x20, x != 0x7F { cabem = Self.maximo; seguidos = 0; pendente = false; ultimo = Unicode.Scalar(x); emenda = false } else { cabem = 0; if x == 0x1B { lugar = .escape } }
        case .escape:
            switch x {
            case 0x5B: lugar = .codigo                              // [
            case 0x50, 0x58, 0x5D, 0x5E, 0x5F: lugar = .mensagem    // P X ] ^ _
            case 0x18, 0x1A, 0x30...0x7E: lugar = .texto
            default: break
            }
        case .codigo: if x == 0x1B { lugar = .escape } else if x == 0x18 || x == 0x1A || (0x40...0x7E).contains(x) { lugar = .texto }
        case .mensagem: if x == 0x1B { lugar = .escape } else if x == 0x07 || x == 0x18 || x == 0x1A { lugar = .texto }
        }
    }

    private mutating func aceita(_ s: Unicode.Scalar) -> Bool {
        if Self.propria(s), !pendente { seguidos = 0 } else if seguidos == Self.maximoSeguidos { return false } else { seguidos += 1 }
        if s == "\u{200D}" || s.properties.canonicalCombiningClass == .virama { pendente = true } else if Self.propria(s) { pendente = false }
        let gruda = emenda || Self.gruda(s, em: ultimo)
        if gruda { if cabem == 0 { return false }; cabem -= 1 } else { cabem = s.value < 0xA0 ? 0 : Self.maximo }
        let marca = Self.marca(s)
        emenda = s == "\u{200D}" || marca && (emenda || s.properties.canonicalCombiningClass == .virama)
        ultimo = s
        return true
    }

    /// As letras, os traços e os desenhos mais usados, que sempre ocupam lugar próprio.
    static func propria(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0xA0...0xAC, 0xAE...0x2FF, 0x370...0x482, 0x48A...0x52F, 0x2010...0x2027, 0x2030...0x205F, 0x2190...0x2BFF, 0x3041...0x3096, 0x30A0...0x30FF, 0x4E00...0x9FFF, 0xAC00...0xD7A3: true
        // Armênio, hebraico, árabe, hindi, tailandês, laosiano, georgiano, ícones de prompt e emojis.
        case 0x531...0x556, 0x561...0x587, 0x5D0...0x5EA, 0x620...0x64A, 0x671...0x6D3, 0x904...0x939, 0xE01...0xE30, 0xE40...0xE46, 0xE50...0xE59, 0xEC0...0xEC4, 0x10D0...0x10FF, 0xE000...0xF8FF, 0x1F300...0x1F3FA, 0x1F400...0x1FAFF: true
        default: false
        }
    }
    private static func marca(_ s: Unicode.Scalar) -> Bool {
        if propria(s) { return false }
        switch s.properties.generalCategory { case .nonspacingMark, .enclosingMark, .spacingMark, .format, .unassigned: return true; default: return false }
    }
    private static func gruda(_ s: Unicode.Scalar, em anterior: Unicode.Scalar) -> Bool {
        if propria(s), propria(anterior) || anterior.isASCII { return false }
        // Bandeiras são pares de letras, e o par já se fecha sozinho.
        if (0x1F1E6...0x1F1FF).contains(s.value) { return false }
        // As vogais e os finais soltos do coreano não têm largura, nem sozinhos.
        if marca(s) || s.properties.isDefaultIgnorableCodePoint || s.properties.isEmojiModifier || (0x1160...0x11FF).contains(s.value) || (0xD7B0...0xD7FF).contains(s.value) { return true }
        var par = String.UnicodeScalarView(); par.append(anterior); par.append(s)
        return String(par).count == 1
    }

    private enum Lido { case certo(Unicode.Scalar, Int), metade, errado }
    private static func ler(_ p: UnsafeBufferPointer<UInt8>, _ i: Int) -> Lido {
        let x = p[i], n: Int, menor: UInt32
        switch x {
        case 0xC2...0xDF: n = 2; menor = 0x80
        case 0xE0...0xEF: n = 3; menor = 0x800
        case 0xF0...0xF4: n = 4; menor = 0x10000
        default: return .errado
        }
        var v = UInt32(x) & (0x7F >> UInt32(n))
        for k in 1..<n {
            guard i + k < p.count else { return .metade }
            guard p[i + k] & 0xC0 == 0x80 else { return .errado }
            v = v << 6 | UInt32(p[i + k] & 0x3F)
        }
        guard v >= menor, let s = Unicode.Scalar(v) else { return .errado }
        return .certo(s, n)
    }
}
