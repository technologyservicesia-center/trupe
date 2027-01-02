import SwiftUI

/// A faxineira atravessa a sala varrendo; o que fica atrás dela brilha. No fim, a espuma lava a tela e a página aparece.
@MainActor enum EntradaFaxina {
    static let duracao = 3.4
    /// Altura da cena em pixels grandes; a largura acompanha a janela.
    static let altura = 112.0

    private static func leva(_ t: Double, _ de: Double, _ ate: Double) -> Double { min(max((t - de) / (ate - de), 0), 1) }
    private static func suave(_ u: Double) -> Double { u * u * (3 - 2 * u) }

    static func pintar(_ q: Quadro, _ t: Double) {
        let chao = max(q.a - max(q.a / 5, 16), 6), lixo = q.l - 26, parada = lixo - 25
        let anda = leva(t, 0, 1.8), x = Int(-12 + anda * Double(parada + 12))
        // Depois do lixo na lixeira, o brilho corre até o fim da sala.
        let limpo = t < 2.3 ? x + 12 : x + 12 + Int(suave(leva(t, 2.3, 2.6)) * Double(q.l - x))
        sala(q, chao)
        sujar(q, chao, de: limpo)
        brilhos(q, chao, ate: limpo, t)
        lixeira(q, lixo, chao, aberta: leva(t, 1.55, 1.75) - leva(t, 2.3, 2.4), pula: t > 2.4 && t < 2.5)
        sujeira(q, chao, frente: x + 17, lixo: lixo + 7, t)

        let varre = t < 1.85, passo = Int(t * 9) % 2 == 0
        faxineira(q, varre ? (passo ? .passoA : .passoB) : t < 2.4 ? .parado : Int(t * 7) % 2 == 0 ? .bracosAltos : .acena, x, chao, balanco: varre ? sin(t * 16) : 0, vassoura: t < 2.4)
        espuma(q, leva(t, 2.65, duracao - 0.05), t)
    }

    // MARK: sala

    private static func sala(_ q: Quadro, _ chao: Int) {
        let meio = chao - max(chao / 3, 4)
        for y in 0..<chao { for x in 0..<q.l {
            q[x, y] = y < meio ? mistura(0x1f4c63, 0x2f7489, ((Double(y) / Double(max(meio, 1)) * 5 + Quadro.trama(x, y)).rounded(.down) / 5)) : x % 12 == 0 ? 0x9fbac4 : 0xc9dde2
        } }
        q.r(0, meio, q.l, 2, 0xf4f0e6); q.r(0, chao - 3, q.l, 3, 0xf4f0e6); q.r(0, chao - 1, q.l, 1, 0x9fbac4)
        // Piso xadrez em perspectiva.
        for y in chao..<max(q.a, chao) { for x in 0..<q.l {
            let fundo = Double(y - chao) / 22 + 1, casa = Int(((Double(x) - Double(q.l) / 2) / (14 * fundo) + 40).rounded(.down)) + (y - chao) / 8
            q[x, y] = casa % 2 == 0 ? 0xe9f3f5 : 0x5fa3b3
        } }
        janela(q, q.l / 6 - 9, 39); estante(q, q.l - 44, meio)
        // Placa pendurada.
        let texto = "FAXINA", larg = (texto.count * 6 - 1) * 2, px = q.l / 2 - larg / 2
        for i in [px + 4, px + larg - 5] { q.r(i, 0, 1, 10, 0x10131d) }
        q.r(px - 7, 9, larg + 14, 25, 0x10131d); q.r(px - 6, 10, larg + 12, 23, 0xe8794f); q.r(px - 6, 31, larg + 12, 2, 0xa84f30)
        q.letras(texto, px, 14, 2, 0xfff6e6)
    }
    private static func janela(_ q: Quadro, _ x: Int, _ y: Int) {
        q.r(x - 2, y - 2, 26, 21, 0xf4f0e6); q.r(x, y, 22, 17, 0x16224a)
        q.disco(x + 16, y + 8, 4, 0xfff1c4); q.disco(x + 18, y + 7, 3, 0x16224a)
        for (i, j) in [(3, 3), (7, 9), (4, 14), (13, 2), (8, 5)] { q[x + i, y + j] = 0xf4f0e6 }
        q.r(x + 10, y, 1, 17, 0xf4f0e6); q.r(x - 4, y + 19, 30, 2, 0x9fbac4)
    }
    private static func estante(_ q: Quadro, _ x: Int, _ meio: Int) {
        for (n, y) in [meio - 20, meio - 5].enumerated() {
            q.r(x, y, 36, 2, 0x8a5a34); q.r(x + 3, y + 2, 2, 3, 0x5e3b21); q.r(x + 31, y + 2, 2, 3, 0x5e3b21)
            var i = x + 2
            for k in 0..<5 {
                let alto = 8 + acaso(k, n) % 4, cor: Tinta = [0xe8794f, 0xf2c14e, 0x58b98a, 0x7a8fe0, 0xf594b3][(k + n * 2) % 5]
                q.r(i, y - alto, 5, alto, cor); q.r(i + 1, y - alto + 2, 3, 2, 0xf4f0e6); i += 6 + (k == 2 ? 2 : 0)
            }
        }
    }

    /// Pó e manchas sobre a sala pronta, só do lado que ela ainda não limpou.
    private static func sujar(_ q: Quadro, _ chao: Int, de limpo: Int) {
        guard limpo < q.l else { return }
        let manchas = (0..<12).map { (acaso($0, 3) % max(q.l, 1), acaso($0, 7) % max(q.a, 1), 6 + acaso($0, 11) % 9) }
        for y in 0..<q.a { for x in max(limpo + acaso(y / 3, 5) % 5 - 2, 0)..<max(q.l, limpo + 3) where x < q.l {
            var pó = 0.52
            for (mx, my, raio) in manchas where (x - mx) * (x - mx) + (y - my) * (y - my) * 2 < raio * raio { pó += 0.13 }
            q[x, y] = mistura(brilho(q[x, y], 0.62), 0x45382a, min(pó + (Quadro.trama(x, y) - 0.5) * 0.12, 0.85))
        } }
        // Teias nos cantos de cima.
        for (cx, lado) in [(0, 1), (q.l - 1, -1)] {
            for k in 0..<4 { for i in 0..<18 { pontoSujo(q, cx + lado * i, i * k / 3, limpo) } }
            for anel in [6, 11, 16] { for i in 0...anel { pontoSujo(q, cx + lado * i, anel - i, limpo) } }
        }
    }
    private static func pontoSujo(_ q: Quadro, _ x: Int, _ y: Int, _ limpo: Int) { if x > limpo { q[x, y] = 0xb9b0a0 } }

    private static func brilhos(_ q: Quadro, _ chao: Int, ate limpo: Int, _ t: Double) {
        for i in 0..<16 {
            let x = acaso(i, 21) % max(q.l, 1), y = acaso(i, 22) % max(q.a - 8, 1) + 4, fase = (t * 1.6 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
            guard x < limpo - 6, fase < 0.45 else { continue }
            let r = fase < 0.12 || fase > 0.33 ? 1 : 2
            q.r(x - r, y, r * 2 + 1, 1, 0xffffff); q.r(x, y - r, 1, r * 2 + 1, 0xffffff)
        }
    }

    // MARK: quem anda na sala

    /// Sem a vassoura parada da fantasia: aqui ela segura uma que varre de verdade. O chapéu, nas cinco linhas de cima, pode ter as mesmas cores e fica.
    private static func faxineira(_ q: Quadro, _ pose: Pose, _ x: Int, _ pe: Int, balanco: Double, vassoura: Bool) {
        let f = Boneco.figura(.faxineira, pose), cabo = [Fantasia.cor("M").tinta, Fantasia.cor("Y").tinta]
        for j in 0..<f.a { for i in 0..<f.l { let c = f.px[j * f.l + i]; if c != 0, j < 5 || !cabo.contains(c) { q[x - 8 + i, pe - f.a + j] = c } } }
        guard vassoura else { return }
        let ponta = x + 14 + Int((balanco * 2.4).rounded()), alto = pe - 19
        for k in 0...15 { q.r(x + 7 + (ponta - x - 7) * k / 15, alto + k, 2, 1, 0x8a5a34) }
        q.r(ponta - 1, pe - 4, 5, 1, 0xd0503f); q.r(ponta - 2, pe - 3, 7, 2, 0xf2c14e); q.r(ponta - 3, pe - 1, 9, 1, 0xd9a238)
    }

    private static func lixeira(_ q: Quadro, _ x: Int, _ chao: Int, aberta: Double, pula: Bool) {
        let y = chao - 17 - (pula ? 1 : 0)
        q.r(x, y, 15, 17, 0x59627a); q.r(x + 1, y, 4, 17, 0x7d879f); q.r(x + 12, y, 2, 17, 0x454d62)
        for i in [6, 9] { q.r(x + i, y + 3, 1, 11, 0x454d62) }
        // A tampa sobe e tomba para trás.
        let sobe = Int(max(aberta, 0) * 7)
        q.r(x - 1 + sobe, y - 3 - sobe, 17, 3, 0x9aa5bd); q.r(x + 5 + sobe, y - 5 - sobe, 5, 2, 0x7d879f)
    }

    /// Papéis e poeira que ela vai juntando, e as bolinhas de pó que fogem na frente.
    private static func sujeira(_ q: Quadro, _ chao: Int, frente: Int, lixo: Int, _ t: Double) {
        let vaga = max(lixo - 34, 1), voa = t > 1.8
        var monte = 0
        for i in 0..<9 {
            let x = 20 + (vaga - 14) * i / 9 + acaso(i, 31) % 7
            if x > frente { item(q, i, x, chao - 1) } else { monte += 1 }
        }
        if !voa {
            for k in 0..<min(monte, 7) { item(q, k, frente + [0, 5, 2, 7, 3, -1, 5][k], chao - 1 - [0, 0, 3, 1, 5, 2, 4][k]) }
            // Nuvem de pó na ponta da vassoura.
            for k in 0..<4 {
                let f = (t * 3 + Double(k) * 0.25).truncatingRemainder(dividingBy: 1), px = frente + 4 + Int(f * 9) + k * 2, py = chao - 2 - Int(f * 9) - k
                let r = 1 + Int((1 - f) * 2.4)
                for j in -r...r { for i in -r...r where i * i + j * j <= r * r && Quadro.trama(px + i, py + j) > f * 0.9 { q[px + i, py + j] = 0xa8987c } }
            }
        } else {
            // Tudo pula para dentro da lixeira, um atrás do outro.
            for k in 0..<7 { salto(q, frente + k % 4 * 2, chao, lixo, leva(t, 1.8 + Double(k) * 0.045, 2.1 + Double(k) * 0.045)) { item(q, k, $0, $1) } }
        }
        for b in 0..<2 {
            let pulo = Int(abs(sin(t * 11 + Double(b) * 1.3)) * 5), x = max(vaga * (4 + b * 2) / 8, frente + 13 + b * 10)
            if t < 1.9 + Double(b) * 0.1 { bolinha(q, min(x, lixo - 12 + b * 2), chao - 4 - pulo, t) }
            else { salto(q, min(x, lixo - 12 + b * 2), chao - 3, lixo, leva(t, 1.9 + Double(b) * 0.1, 2.25 + Double(b) * 0.05)) { bolinha(q, $0, $1, t) } }
        }
    }
    private static func salto(_ q: Quadro, _ x: Int, _ chao: Int, _ lixo: Int, _ u: Double, _ desenhar: (Int, Int) -> Void) {
        guard u < 1 else { return }
        desenhar(x + Int(Double(lixo - x) * u), chao - 1 - Int(18 * u + sin(u * .pi) * 22))
    }
    private static func item(_ q: Quadro, _ i: Int, _ x: Int, _ y: Int) {
        switch i % 4 {
        case 0: q.r(x - 2, y - 3, 4, 4, 0xe6dfcf); q.r(x - 1, y - 4, 2, 1, 0xe6dfcf); q[x - 1, y - 2] = 0xa89f8c; q[x + 1, y - 1] = 0xa89f8c
        case 1: q.r(x - 2, y - 4, 5, 5, 0xf4f0e6); q.r(x - 1, y - 3, 3, 1, 0x7a8fe0); q.r(x - 1, y - 1, 2, 1, 0xa89f8c)
        case 2: q.r(x - 1, y - 4, 3, 5, 0xd0503f); q.r(x - 1, y - 4, 3, 1, 0xc4ccda); q.r(x - 1, y - 2, 3, 1, 0xf4f0e6)
        default: q.r(x - 2, y - 1, 5, 2, 0x8c7c62); q.r(x - 1, y - 2, 3, 1, 0xa8987c)
        }
    }
    private static func bolinha(_ q: Quadro, _ x: Int, _ y: Int, _ t: Double) {
        q.disco(x, y, 4, 0x8c7c62); q.disco(x - 1, y - 1, 2, 0xa8987c)
        for (i, j) in [(-5, -2), (4, -3), (-4, 3), (4, 2), (0, -5)] { q[x + i, y + j] = 0x8c7c62 }
        q.r(x - 2, y - 1, 2, 2, 0xffffff); q.r(x + 1, y - 1, 2, 2, 0xffffff); q[x - 1, y] = 0x10131d; q[x + 2, y] = 0x10131d
        q.r(x, y + 2, 1, 1, 0x10131d)
    }

    // MARK: espuma

    /// Sobe do chão ao teto e deixa atrás o fundo limpo das telas.
    private static func espuma(_ q: Quadro, _ u: Double, _ t: Double) {
        guard u > 0 else { return }
        let borda = q.a + 12 - Int(suave(u) * Double(q.a + 34))
        for i in 0..<14 {
            let x = acaso(i, 41) % max(q.l, 1), y = borda - 8 - acaso(i, 42) % 26 + Int(sin(t * 5 + Double(i)) * 2), r = 2 + acaso(i, 43) % 3
            q.disco(x, y, r, 0xd7f1f8); q.disco(x, y, r - 1, 0x9fd8e8); q[x - 1, y - 1] = 0xffffff
        }
        let bolhas = stride(from: -4, to: q.l + 8, by: 6).map { x in (x, borda + Int(sin(t * 7 + Double(x)) * 1.5) + acaso(x, 51) % 5, 6 + acaso(x, 52) % 4) }
        for (x, y, r) in bolhas { q.disco(x, y, r, 0xbfe6f2) }
        for (x, y, r) in bolhas { q.disco(x - 1, y - 1, r - 2, 0xf7fdff) }
        q.r(0, borda + 6, q.l, q.a + 40, 0x05050a)
        for (x, y, r) in bolhas where x % 4 == 0 { q.disco(x, y + 5, r - 2, 0xe3f6fb) }
        q.r(0, borda + 12, q.l, q.a + 40, 0x05050a)
    }
}

struct FaxineiraVarrendo: View {
    let acabou: () -> Void
    var body: some View {
        CenaDeEntrada(altura: EntradaFaxina.altura, duracao: EntradaFaxina.duracao, rotulo: "A faxineira varre a sala", pintar: EntradaFaxina.pintar, acabou: acabou)
    }
}
