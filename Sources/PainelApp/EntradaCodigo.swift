import SwiftUI

/// O programador chega de noite, liga os monitores, escreve o nome da sala e a câmera entra na tela dele.
@MainActor enum EntradaCodigo {
    static let duracao = 3.4, altura = 112.0
    private static let breu: Tinta = 0x0a0d14, tela: Tinta = 0x0e1420, verde: Tinta = 0x7ddc8c, ciano: Tinta = 0x22d3ee, ouro: Tinta = 0xf2c14e, rosa: Tinta = 0xff7a9c, creme: Tinta = 0xf4f0e6
    /// O código de mentira: recuo e tamanho de cada pedaço.
    private static let codigo: [(recuo: Int, pedacos: [(Int, Tinta)])] = [
        (0, [(9, rosa), (14, ciano), (4, creme)]), (1, [(7, ouro), (18, verde)]), (1, [(12, ciano), (6, creme), (10, verde)]), (2, [(16, creme), (8, ouro)]), (2, [(6, rosa), (20, verde)]), (1, [(4, creme)]), (0, [(4, creme)]),
    ]

    private static func leva(_ t: Double, _ de: Double, _ ate: Double) -> Double { min(max((t - de) / (ate - de), 0), 1) }
    private static func suave(_ u: Double) -> Double { u * u * (3 - 2 * u) }

    static func pintar(_ q: Quadro, _ t: Double) {
        let chao = max(q.a - 22, 8), cx = q.l / 2, liga = t > 1.0 ? (t < 1.12 ? 0.4 : t < 1.18 ? 0.1 : 1) : 0
        sala(q, chao, cx, liga, t)
        // Três monitores na mesa: o do meio é onde a câmera entra.
        let l = max(min(108, q.l - 24), 8), a = 50, x0 = cx - l / 2, y0 = max(chao - 72, 4)
        for lado in [-1, 1] {
            let x = cx + lado * (l / 2 + 28) - 21
            q.r(x + 18, y0 + 44, 6, chao - y0 - 56, 0x2b3142); q.r(x, y0 + 12, 42, 32, 0x3b4254); q.r(x + 2, y0 + 14, 38, 28, liga > 0 ? mistura(breu, tela, liga) : breu)
            if liga == 1 { for k in 0..<6 { let n = 6 + (k &* 7 + Int(t * 5) &+ (lado > 0 ? 3 : 0)) % 24; q.r(x + 5, y0 + 17 + k * 4, n, 2, [verde, ciano, ouro][(k + (lado > 0 ? 1 : 0)) % 3]) } }
        }
        q.r(cx - 4, y0 + a, 8, max(chao - y0 - a - 12, 0), 0x2b3142); q.r(cx - 16, chao - 14, 32, 3, 0x3b4254)
        q.r(x0 - 3, y0 - 3, l + 6, a + 6, 0x59627a); q.r(x0 - 2, y0 - 2, l + 4, a + 4, 0x3b4254)
        conteudo(q, x0, y0, l, a, liga, t, grande: false)
        // A mesa, o teclado e a caneca com fumaça.
        q.r(0, chao - 12, q.l, 3, 0x6b4a34); q.r(0, chao - 9, q.l, 2, 0x4a3226)
        for x in [cx - 82, cx + 78] { q.r(x, chao - 7, 5, q.a - chao + 7, 0x4a3226) }
        q.r(cx + 40, chao - 19, 8, 7, rosa); q.r(cx + 48, chao - 17, 2, 3, rosa)
        for k in 0..<3 { q.r(cx + 42 + Int(sin(t * 4 + Double(k)) * 1.6), chao - 23 - k * 3, 2, 2, mistura(0x3b4254, creme, 0.5 - Double(k) * 0.14)) }
        // O programador chega, digita e comemora.
        let anda = suave(leva(t, 0, 0.95)), x = Int(-14 + anda * Double(cx - 30 + 14))
        let festa = t > 2.2
        q.boneco(.programador, anda < 1 ? (Int(t * 9) % 2 == 0 ? .passoA : .passoB) : festa ? .bracosAltos : Int(t * 12) % 2 == 0 ? .digitaA : .digitaB, x, q.a - 3 - (festa && Int(t * 8) % 2 == 0 ? 2 : 0))
        // A luz da tela cai no chão em volta dele, redonda.
        if liga == 1 { for y in (chao + 2)..<max(q.a, chao + 2) { for i in 0..<q.l { let dx = Double(i - cx) / 90, dy = Double(y - q.a + 6) / 14, f = 1 - dx * dx - dy * dy; if f > 0, abs(i - x) > 8 || y > q.a - 4, Quadro.trama(i, y) < f * 0.5 { q.luz(i, y, 1, 1, ciano, 0.14) } } } }
        // A câmera entra no monitor.
        let entra = suave(leva(t, 2.45, 3.05))
        if entra > 0 {
            func de(_ a: Int, _ b: Int) -> Int { a + Int(Double(b - a) * entra) }
            let nx = de(x0, 0), ny = de(y0, 0), nl = de(l, q.l), na = de(a, q.a)
            q.r(nx - 3, ny - 3, nl + 6, na + 6, 0x59627a)
            conteudo(q, nx, ny, nl, na, 1, t, grande: true)
            let some = leva(t, 3.05, 3.35)
            if some > 0 { for y in 0..<q.a { for i in 0..<q.l where Quadro.trama(i, y) < some * 1.05 { q[i, y] = 0x05050a } } }
        }
    }

    /// O que está na tela: o nome sendo digitado e o código aparecendo por baixo. Tudo acompanha o tamanho do monitor.
    private static func conteudo(_ q: Quadro, _ x: Int, _ y: Int, _ l: Int, _ a: Int, _ liga: Double, _ t: Double, grande: Bool) {
        q.r(x, y, l, a, mistura(breu, tela, liga)); guard liga == 1, l > 40 else { return }
        let e = max(min(l / 60, a / 24), 1), nome = Array("CÓDIGO"), n = min(Int(leva(t, 1.25, 1.95) * Double(nome.count + 1)), nome.count)
        let largo = (nome.count * 6 - 1) * e, tx = x + (l - largo) / 2, ty = y + a / 7
        q.letras(String(nome.prefix(n)), tx, ty, e, creme)
        if n < nome.count || Int(t * 5) % 2 == 0 { q.r(tx + n * 6 * e, ty, 3 * e, 7 * e, verde) }
        // As linhas nascem uma depois da outra, da esquerda para a direita.
        let passo = max((a - a / 7 - 7 * e - 6) / (codigo.count + 1), 2), alto = max(passo / 2, 1), un = Double(l) / 74
        for (k, c) in codigo.enumerated() {
            var sobra = Int(leva(t, 1.45 + Double(k) * 0.12, 1.75 + Double(k) * 0.12) * 60), px = Double(x) + (6 + Double(c.recuo) * 6) * un
            for (w, cor) in c.pedacos where sobra > 0 {
                let mostra = min(w, sobra); q.r(Int(px), ty + 7 * e + passo / 2 + k * passo + 3, max(Int(Double(mostra) * un * 0.9), 1), alto, cor)
                px += Double(w + 2) * un; sobra -= w
            }
        }
        // As linhas finas de um monitor antigo.
        for j in stride(from: y, to: y + a, by: 3) { q.luz(x, j, l, 1, 0x000000, grande ? 0.10 : 0.16) }
    }

    private static func sala(_ q: Quadro, _ chao: Int, _ cx: Int, _ liga: Double, _ t: Double) {
        for y in 0..<q.a { for x in 0..<q.l { q[x, y] = y < chao ? mistura(0x1b2440, 0x0f1424, ((Double(y) / Double(max(chao, 1)) * 5 + Quadro.trama(x, y)).rounded(.down) / 5)) : mistura(0x241c30, 0x15101e, Double(y - chao) / Double(max(q.a - chao, 1))) } }
        // A janela com a cidade de noite, dos dois lados quando couber.
        for x in [cx - 150, cx + 104] where x > -46 && x < q.l {
            q.r(x - 2, 12, 50, 40, 0x3b4254); q.r(x, 14, 46, 36, 0x0b1030)
            for k in 0..<9 { let i = (k &* 17 + 5) % 44, j = (k &* 11 + 3) % 16; if (k + Int(t * 3)) % 5 != 0 { q.r(x + i, 15 + j, 1, 1, creme) } }
            q.disco(x + 36, 22, 4, creme); q.disco(x + 34, 21, 3, 0x0b1030)
            for (k, h) in [12, 18, 9, 15, 11].enumerated() { q.r(x + k * 9, 50 - h, 9, h, 0x1a2145); for j in stride(from: 50 - h + 2, to: 48, by: 4) where (k + j) % 3 != 0 { q.r(x + k * 9 + 2 + j % 3, j, 2, 1, ouro) } }
            q.r(x + 22, 14, 2, 36, 0x3b4254); q.r(x, 31, 46, 2, 0x3b4254)
        }
        // A luz dos monitores bate na parede quando eles acendem.
        if liga > 0 { for y in 0..<chao { for x in 0..<q.l { let dx = Double(x - cx) / 120, dy = Double(y - chao + 46) / 62, f = 1 - (dx * dx + dy * dy); if f > 0, Quadro.trama(x, y) < f * 0.75 { q.luz(x, y, 1, 1, ciano, 0.16 * liga) } } } }
    }
}

struct MonitorLigando: View {
    let acabou: () -> Void
    var body: some View { CenaDeEntrada(altura: EntradaCodigo.altura, duracao: EntradaCodigo.duracao, rotulo: "O programador liga o monitor", pintar: EntradaCodigo.pintar, acabou: acabou) }
}
