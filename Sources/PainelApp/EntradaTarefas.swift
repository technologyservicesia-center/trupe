import SwiftUI

/// O despertador dá corda no relógio grande, as horas voam, o quadro vai sendo cumprido e, na hora marcada, a trupe entra para trabalhar. A cena fecha como um ponteiro.
@MainActor enum EntradaTarefas {
    static let duracao = 3.4, altura = 112.0
    private static let breu: Tinta = 0x05050a, creme: Tinta = 0xf4f0e6, ouro: Tinta = 0xf2c14e, laranja: Tinta = 0xe8794f, verde: Tinta = 0x58b98a, aco: Tinta = 0x59627a, ferro: Tinta = 0x3b4254

    private static func leva(_ t: Double, _ de: Double, _ ate: Double) -> Double { min(max((t - de) / (ate - de), 0), 1) }
    private static func suave(_ u: Double) -> Double { u * u * (3 - 2 * u) }

    static func pintar(_ q: Quadro, _ t: Double) {
        let chao = max(q.a - 20, 8), cx = q.l / 2, cy = chao - 32
        // As horas voam enquanto ele dá corda; depois, o relógio toca.
        let voa = suave(leva(t, 0.9, 2.0)), toca = t > 2.0
        sala(q, chao, cx, voa)
        calendario(q, cx - 64, 32, voa, chao, t)
        quadro(q, cx + 37, 30, t)
        let treme = toca ? (Int(t * 30) % 2 == 0 ? 1 : -1) : 0
        relogio(q, cx + treme, cy, voa, toca, t)
        letreiro(q, cx, t)
        // A manivela gira com a corda.
        let g = voa * 40, mx = cx - 29, my = cy + 23
        q.r(mx, my - 1, 17, 2, aco); q.disco(mx, my, 3, ferro)
        q.r(mx + Int((cos(g) * 5).rounded()) - 1, my + Int((sin(g) * 5).rounded()) - 1, 3, 3, ouro)
        // O despertador chega, gira a manivela e comemora.
        let anda = suave(leva(t, 0, 0.85)), x = Int(-14 + anda * Double(cx - 42 + 14))
        q.boneco(.despertador, anda < 1 ? (Int(t * 9) % 2 == 0 ? .passoA : .passoB) : toca ? .bracosAltos : Int(t * 14) % 2 == 0 ? .digitaA : .digitaB, x, chao + 4 - (toca && Int(t * 8) % 2 == 0 ? 3 : 0))
        // Na hora marcada, os outros entram correndo pela direita.
        for (k, f) in [Fantasia.mago, .pirata].enumerated() {
            let vem = suave(leva(t, 2.05 + Double(k) * 0.12, 2.6 + Double(k) * 0.12)); guard vem > 0 else { continue }
            let fim = min(cx + 40 + k * 18, q.l - 26 + k * 17), onde = Int(Double(q.l + 14) + vem * Double(fim - q.l - 14))
            q.boneco(f, vem < 1 ? (Int(t * 10) % 2 == 0 ? .passoA : .passoB) : .bracosAltos, onde, chao + 4, espelho: true)
        }
        fechar(q, cx, cy, leva(t, 2.7, 3.25))
    }

    /// Um ponteiro dá a volta e leva a cena embora.
    private static func fechar(_ q: Quadro, _ cx: Int, _ cy: Int, _ u: Double) {
        guard u > 0 else { return }
        let volta = suave(u) * 2 * .pi
        for y in 0..<q.a { for x in 0..<q.l {
            let dx = Double(x - cx) + 0.5, dy = Double(y - cy) + 0.5
            var a = atan2(dx, -dy); if a < 0 { a += 2 * .pi }
            if u >= 1 || a < volta { q[x, y] = u < 1 && (volta - a) * (dx * dx + dy * dy).squareRoot() < 2.5 ? ouro : breu }
        } }
    }

    private static func ponteiro(_ q: Quadro, _ cx: Int, _ cy: Int, _ voltas: Double, _ longe: Double, _ cor: Tinta) {
        let a = voltas * 2 * .pi
        for s in stride(from: 0.0, through: longe, by: 0.5) { q.r(cx + Int((sin(a) * s).rounded()) - 1, cy - Int((cos(a) * s).rounded()) - 1, 2, 2, cor) }
    }

    private static func relogio(_ q: Quadro, _ cx: Int, _ cy: Int, _ voa: Double, _ toca: Bool, _ t: Double) {
        // Pés, alça, sinos e martelo.
        for l in [-1, 1] {
            for k in 0..<8 { q.r(cx + l * (15 + k / 2) - 2, cy + 22 + k, 4, 1, ferro) }
            q.disco(cx + l * 15, cy - 25, 8, 0xb98a2a); q.disco(cx + l * 15, cy - 26, 7, ouro); q.r(cx + l * 15 - 4, cy - 31, 3, 2, 0xfff1c4)
        }
        let bate = toca ? (Int(t * 30) % 2 == 0 ? -5 : 5) : 0
        q.r(cx - 1, cy - 34, 2, 10, aco); q.r(cx + bate - 3, cy - 36, 6, 4, creme)
        q.disco(cx, cy, 26, 0x9a4527); q.disco(cx, cy, 25, laranja); q.disco(cx, cy, 21, 0x9a4527); q.disco(cx, cy, 20, creme)
        for k in 0..<12 {
            let a = Double(k) * .pi / 6, forte = k % 3 == 0
            q.r(cx + Int((sin(a) * 17).rounded()) - 1, cy - Int((cos(a) * 17).rounded()) - 1, forte ? 3 : 2, forte ? 3 : 2, forte ? laranja : 0x9aa5bd)
        }
        // Das três às nove, com o ponteiro grande dando seis voltas.
        ponteiro(q, cx, cy, (3 + voa * 6) / 12, 9, ferro); ponteiro(q, cx, cy, voa * 6, 14, 0x10131d); q.disco(cx, cy, 2, laranja)
        guard toca else { return }
        // O som, em arcos dos dois lados.
        for n in 0..<3 {
            let raio = 32 + Double((Int(t * 26) + n * 9) % 27)
            for l in [-1.0, 1.0] { for k in -7...7 {
                let a = Double(k) * 0.07 + 0.95; q.r(cx + Int((l * sin(a) * raio).rounded()), cy - 8 - Int((cos(a) * raio).rounded()), 2, 2, mistura(ouro, 0x2b4a5c, (raio - 32) / 27))
            } }
        }
    }

    private static func letreiro(_ q: Quadro, _ cx: Int, _ t: Double) {
        let nome = "TAREFAS", e = q.l > 130 ? 2 : 1, l = (nome.count * 6 - 1) * e, desce = Int((1 - suave(leva(t, 0.1, 0.6))) * -26), y = 5 + desce
        guard q.l > l + 8 else { return }
        for x in [cx - l / 2 + 4, cx + l / 2 - 5] { q.r(x, 0, 1, max(y - 2, 0), aco) }
        q.r(cx - l / 2 - 5, y - 3, l + 10, 7 * e + 6, ouro); q.r(cx - l / 2 - 4, y - 2, l + 8, 7 * e + 4, 0x10131d)
        q.letras(nome, cx - l / 2, y, e, creme)
    }

    /// Os dias viram e as folhas caem.
    private static func calendario(_ q: Quadro, _ x: Int, _ y: Int, _ voa: Double, _ chao: Int, _ t: Double) {
        q.r(x - 1, y - 1, 26, 28, ferro); q.r(x, y, 24, 26, creme); q.r(x, y, 24, 7, 0xe0404a)
        for i in [5, 17] { q.r(x + i, y - 3, 2, 5, 0x9aa5bd) }
        let dia = min(1 + Int(voa * 6), 7), n = String(dia); q.letras(n, x + 7, y + 10, 2, 0x10131d)
        for k in 0..<6 {
            let u = leva(t, 1.05 + Double(k) * 0.16, 1.95 + Double(k) * 0.16); guard u > 0, u < 1 else { continue }
            let fx = x + 4 - Int(u * Double(10 + k * 5)) + Int(sin(u * 9 + Double(k)) * 5), fy = y + 6 + Int(u * u * Double(max(chao - y - 4, 1))), larg = 6 + Int(abs(cos(u * 8)) * 8)
            q.r(fx, fy, larg, 10, creme); q.r(fx, fy, larg, 3, 0xe0404a); q.r(fx + larg / 2 - 1, fy + 5, 3, 3, 0x9aa5bd)
        }
    }

    /// As tarefas do quadro ganham o "feito" uma por uma.
    private static func quadro(_ q: Quadro, _ x: Int, _ y: Int, _ t: Double) {
        q.r(x - 2, y - 2, 34, 44, 0x6b4a34); q.r(x, y, 30, 40, 0xb98a5a)
        for k in 0..<3 {
            let j = y + 3 + k * 12, feito = leva(t, 1.2 + Double(k) * 0.3, 1.32 + Double(k) * 0.3), salta = feito > 0 && feito < 1 ? 1 : 0
            q.r(x + 2, j - salta, 26, 10, feito == 1 ? 0xdff0e0 : creme)
            q.r(x + 4, j + 2 - salta, 6, 6, feito > 0 ? verde : 0x9aa5bd); if feito == 0 { q.r(x + 5, j + 3, 4, 4, creme) }
            if feito > 0 { for (a, b) in [(5, 5), (6, 6), (7, 5), (8, 4)] { q.r(x + a, j + b - 1 - salta, 1, 2, creme) } }
            q.r(x + 12, j + 3 - salta, [13, 10, 12][k], 2, 0x59627a); q.r(x + 12, j + 6 - salta, [8, 12, 6][k], 1, 0x9aa5bd)
        }
    }

    private static func sala(_ q: Quadro, _ chao: Int, _ cx: Int, _ voa: Double) {
        let claro = 0.8 + 0.2 * voa
        for y in 0..<q.a { for x in 0..<q.l {
            q[x, y] = y < chao ? brilho(mistura(0x23566a, 0x12303e, (Double(y) / Double(max(chao, 1)) * 5 + Quadro.trama(x, y)).rounded(.down) / 5), claro) : brilho((y - chao) % 7 == 0 ? 0x3a2620 : 0x5a3b2c, claro - Double(y - chao) / 90)
        } }
        for x in stride(from: ((cx % 22) + 22) % 22, to: q.l, by: 22) { q.r(x, chao - 12, 1, 12, 0x0e2530) }
        q.r(0, chao - 13, q.l, 1, 0x3a7288); q.r(0, chao - 2, q.l, 2, 0x0e2530)
        // Pela janela, a noite vira dia.
        for x in [cx - 118, cx + 76] where x > -44 && x < q.l {
            q.r(x - 2, 24, 46, 40, ferro)
            for j in 0..<36 { for i in 0..<42 {
                let u = Double(j) / 36, noite = mistura(0x0b1030, 0x26306a, u), aurora = mistura(0x5a4a9a, 0xff9a6a, u), dia = mistura(0x4fa8dc, 0xbfe6f5, u)
                q[x + i, 26 + j] = voa < 0.5 ? mistura(noite, aurora, voa * 2) : mistura(aurora, dia, voa * 2 - 1)
            } }
            if voa < 0.5 { for k in 0..<10 { q.r(x + (k &* 17 + 5) % 41, 27 + (k &* 11 + 3) % 22, 1, 1, creme) } }
            // Quem passa pela janela é a lua e, depois, o sol.
            let lua = voa < 0.45, u = lua ? voa / 0.45 : (voa - 0.45) / 0.55, ax = 6 + Int(u * (lua ? 30 : 20)), ay = 26 + 24 - Int(sin(u * (lua ? 3.1 : 1.6)) * 16)
            for j in -5..<5 { for i in -5..<5 where i * i + j * j < 24 && ax + i >= 0 && ax + i < 42 && ay + j >= 26 && ay + j < 62 { q[x + ax + i, ay + j] = lua ? creme : 0xffd166 } }
            q.r(x + 20, 26, 2, 36, ferro); q.r(x, 43, 42, 2, ferro); q.r(x - 4, 64, 50, 3, aco)
        }
    }
}

struct DespertadorTocando: View {
    let acabou: () -> Void
    var body: some View { CenaDeEntrada(altura: EntradaTarefas.altura, duracao: EntradaTarefas.duracao, rotulo: "O despertador toca e a trupe começa a trabalhar", pintar: EntradaTarefas.pintar, acabou: acabou) }
}
