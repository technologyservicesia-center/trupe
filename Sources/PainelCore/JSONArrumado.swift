import Foundation

/// Quebra o JSON em linhas para ler. Só mexe nos espaços de fora das aspas: a ordem, os nomes repetidos e os números enormes ficam como vieram.
public enum JSONArrumado {
    /// Se um servidor exigente aceitaria. O leitor do macOS perdoa a vírgula que sobra no fim de uma lista; quase nenhum outro perdoa.
    public static func vale(_ t: String) -> Bool {
        guard ValorJSON.ler(Data(t.utf8)) != nil else { return false }
        var dentro = false, pula = false, antes: UInt8 = 0
        for x in t.utf8 {
            if dentro { if pula { pula = false } else if x == UInt8(ascii: "\\") { pula = true } else if x == UInt8(ascii: "\"") { dentro = false }; continue }
            if [0x20, 0x09, 0x0A, 0x0D].contains(x) { continue }
            if antes == UInt8(ascii: ","), x == UInt8(ascii: "]") || x == UInt8(ascii: "}") { return false }
            dentro = x == UInt8(ascii: "\""); antes = x
        }
        return true
    }
    /// Nulo quando não é JSON ou quando ficaria grande demais. `cortado`: o texto parou no meio, e o que chegou ainda vale.
    public static func arrumar(_ t: String, cortado: Bool = false, teto: Int = 8_000_000) -> String? {
        let b = Array(t.utf8), aspas = UInt8(ascii: "\"")
        func espaco(_ x: UInt8) -> Bool { x == 0x20 || x == 0x0A || x == 0x0D || x == 0x09 }
        guard let c = b.first(where: { !espaco($0) }), c == UInt8(ascii: "{") || c == UInt8(ascii: "[") else { return nil }
        var r: [UInt8] = [], abertos: [UInt8] = [], i = 0, acabou = false, solto = false
        r.reserveCapacity(min(b.count * 2, teto))
        // Uma resposta feita de colchetes dentro de colchetes viraria só recuo.
        let recuos = (0...40).map { [0x0A] + [UInt8](repeating: 0x20, count: $0 * 2) }
        func linha() { r += recuos[min(abertos.count, 40)] }
        while i < b.count {
            let x = b[i]
            if espaco(x) { i += 1; solto = true; continue }
            guard !acabou, r.count < teto else { return nil }
            let abre = x == aspas || (0x30...0x39).contains(x) || (0x61...0x7A).contains(x) || x == UInt8(ascii: "E") || x == UInt8(ascii: "-") || x == UInt8(ascii: "+") || x == UInt8(ascii: ".")
            // Dois valores sem vírgula no meio não são JSON, e juntá-los mudaria o que veio.
            if abre, let a = r.last, a != 0x20, a != 0x0A, solto || x == aspas || a == aspas { return nil }
            switch x {
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                let fecha = x == UInt8(ascii: "{") ? UInt8(ascii: "}") : UInt8(ascii: "]")
                var j = i + 1; while j < b.count, espaco(b[j]) { j += 1 }
                r.append(x)
                if j < b.count, b[j] == fecha { r.append(fecha); i = j; acabou = abertos.isEmpty } else { abertos.append(fecha); linha() }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                guard abertos.popLast() == x else { return nil }
                linha(); r.append(x); acabou = abertos.isEmpty
            case UInt8(ascii: ","): r.append(x); linha()
            case UInt8(ascii: ":"): r.append(x); r.append(0x20)
            case aspas:
                var j = i + 1
                while j < b.count, b[j] != x { j += b[j] == UInt8(ascii: "\\") ? 2 : 1 }
                guard j < b.count || cortado else { return nil }
                r += b[i...min(j, b.count - 1)]; i = j
            default:
                // true, false, null e números.
                guard abre else { return nil }
                r.append(x)
            }
            solto = false; i += 1
        }
        return acabou || cortado ? String(decoding: r, as: UTF8.self) : nil
    }
}
