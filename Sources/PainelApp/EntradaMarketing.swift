import SwiftUI

/// O estúdio do Marketing: a cena de entrada, com a claquete, e as que passam enquanto o vídeo fica pronto.
@MainActor enum Estudio {
    static let duracao = 3.4
    static let altura = 112.0
    private static let fundo: Tinta = 0x05050a, rosa: Tinta = 0xff5fa2, ciano: Tinta = 0x22d3ee, creme: Tinta = 0xf4f0e6, breu: Tinta = 0x10131d

    private static func leva(_ t: Double, _ de: Double, _ ate: Double) -> Double { min(max((t - de) / (ate - de), 0), 1) }
    private static func suave(_ u: Double) -> Double { u * u * (3 - 2 * u) }
    private static func chao(_ q: Quadro) -> Int { max(q.a - max(q.a / 5, 14), 6) }

    // MARK: entrada

    static func entrada(_ q: Quadro, _ t: Double) {
        let chao = chao(q), cx = q.l / 2
        cenario(q, chao, luzes: [t > 0.25, t > 0.5, t > 0.75], t)
        camera(q, cx + 46, chao, t)
        let anda = suave(leva(t, 0, 1.0)), x = Int(-12 + anda * Double(cx - 28 + 12))
        q.boneco(.diretor, anda < 1 ? (Int(t * 9) % 2 == 0 ? .passoA : .passoB) : t < 1.7 ? .acena : Int(t * 7) % 2 == 0 ? .bracosAltos : .parado, x, chao)
        // A claquete cai, balança e bate.
        let cai = leva(t, 0.95, 1.3), quica = cai < 1 ? cai * cai : 1 - sin(leva(t, 1.3, 1.5) * .pi) * 0.06
        if cai > 0 {
            let bate = leva(t, 1.62, 1.74), treme = t > 1.74 && t < 1.9 ? (Int(t * 40) % 2 == 0 ? 1 : -1) : 0
            claquete(q, cx + treme, Int(-60 + quica * Double(q.a / 2 - 18 + 60)), aberta: 1 - bate * bate)
            if t > 1.74, t < 2.0 {
                let r = 6 + Int((t - 1.74) * 60)
                for k in 0..<8 { let a = Double(k) * .pi / 4 + 0.3; q.r(cx + Int(cos(a) * Double(r + 24)), q.a / 2 - 16 + Int(sin(a) * Double(r)), 3, 2, k % 2 == 0 ? 0xfff1c4 : rosa) }
            }
        }
        // Fecha em círculo, como nos filmes antigos: para um instante no diretor e apaga.
        let fecha = leva(t, 2.2, 2.75), some = leva(t, 3.0, 3.3)
        if fecha > 0 {
            let cheio = Double(q.l + q.a) * 0.75, r = (cheio + (17 - cheio) * suave(fecha)) * (1 - suave(some)) - (some >= 1 ? 1 : 0)
            for y in 0..<q.a { for i in 0..<q.l {
                let dx = Double(i - x), dy = Double(y - chao + 8), d = (dx * dx + dy * dy).squareRoot()
                if d > r { q[i, y] = d < r + 1.5 && some < 1 ? rosa : fundo }
            } }
        }
    }

    // MARK: carregamento

    private static let ato = 6.0
    /// Três cenas que se revezam sem fim; `t` só cresce.
    static func gravando(_ q: Quadro, _ t: Double) {
        let n = Int(t / ato), u = t - Double(n) * ato
        switch n % 3 { case 0: filmar(q, u); case 1: cortar(q, u); default: projetar(q, u) }
        // Troca de cena com um rolo de filme passando.
        let passa = u < 0.35 ? 0.5 + u / 0.7 : u > ato - 0.35 ? (u - ato + 0.35) / 0.7 : 0
        if passa > 0, t > 0.35 {
            let larg = q.l + 24, x = Int(Double(-larg) + passa * Double(larg * 2))
            q.r(x, 0, larg, q.a, breu)
            for y in stride(from: 2, to: q.a, by: 9) { for c in [x + 3, x + larg - 9] { q.r(c, y, 6, 5, creme) } }
        }
    }

    private static func filmar(_ q: Quadro, _ t: Double) {
        let chao = chao(q), cx = q.l / 2, ator = max(cx - 26, 10)
        cenario(q, chao, luzes: [true, true, true], t)
        // O ator dança na frente da câmera; o diretor anda com ela.
        let elenco = Fantasia.sorteaveis, quem = elenco[Int(t / 2) % elenco.count], pulo = Int(abs(sin(t * 6)) * 5)
        q.boneco(quem, Int(t * 6) % 2 == 0 ? .bracosAltos : .acena, ator, chao - pulo)
        let vai = Int(sin(t * 1.4) * 6), c = min(cx + 24, q.l - 22) + vai
        q.r(cx - 6, chao - 1, max(q.l - cx, 10), 1, 0x59627a)
        camera(q, c, chao - 1, t)
        q.boneco(.diretor, Int(t * 5) % 2 == 0 ? .passoA : .passoB, c + 20, chao)
        // Luzinha de gravação.
        let y = q.a - 14; q.r(4, y, 27, 11, breu); if Int(t * 2) % 2 == 0 { q.disco(10, y + 5, 3, 0xe0404a) }; q.letrinhas("REC", 16, y + 3, creme)
    }

    private static func cortar(_ q: Quadro, _ t: Double) {
        let chao = chao(q), cx = q.l / 2
        cenario(q, chao, luzes: [false, true, false], t)
        // O filme corre pela mesa; a cada batida a tesoura corta um pedaço.
        let y = chao - 38, batida = t.truncatingRemainder(dividingBy: 1.2), corta = batida > 0.85, corre = Int(t / 1.2) * 22 + Int(suave(leva(batida, 0, 0.7)) * 22)
        q.r(0, y - 3, q.l, 26, breu)
        for k in -2...(q.l / 22 + 2) {
            let x = k * 22 + corre % 22, n = k - corre / 22
            quadrinho(q, x + 2, y, abs(n &* 7) % 5, t)
            for i in stride(from: x, to: x + 22, by: 6) { q.r(i + 1, y - 2, 3, 1, creme); q.r(i + 1, y + 21, 3, 1, creme) }
        }
        tesoura(q, cx + 1, y + 24, fecha: corta ? 1 : 1 - leva(batida, 0, 0.3) + leva(batida, 0.7, 0.85))
        if corta { for k in 0..<4 { q.r(cx - 6 + k * 4, y - 6 - Int((batida - 0.85) * 30) - k % 2 * 3, 2, 2, k % 2 == 0 ? rosa : ciano) } }
        // O pedaço que sobrou cai rodopiando.
        let queda = leva(batida, 0, 0.8); if t > 1.2, queda < 1 { quadrinho(q, cx + 10 + Int(sin(queda * 9) * 5), y + 24 + Int(queda * queda * 40), Int(t / 1.2) % 5, t) }
        q.boneco(.diretor, corta ? .bracosAltos : Int(t * 8) % 2 == 0 ? .digitaA : .digitaB, max(cx - 34, 10), chao + 6)
    }

    private static func projetar(_ q: Quadro, _ t: Double) {
        let chao = chao(q), cx = q.l / 2
        for y in 0..<q.a { for x in 0..<q.l { q[x, y] = mistura(0x1a1230, fundo, ((Double(y) / Double(q.a) * 5 + Quadro.trama(x, y)).rounded(.down) / 5)) } }
        // A tela, com o filme passando, e a luz que sai do projetor.
        let l = max(min(q.l - 16, 92), 2), a = max(min(l * 9 / 16 + 4, max(chao - 34, 8)), 1), x0 = cx - l / 2, y0 = 8
        q.r(x0 - 3, y0 - 3, l + 6, a + 6, 0x59627a); q.r(x0 - 1, y0 - 1, l + 2, a + 2, breu)
        let cena = Int(t / 1.5) % 4, tom: [Tinta] = [0x22d3ee, 0xff5fa2, 0xf2c14e, 0x58b98a]
        for y in 0..<a { for x in 0..<l { q[x0 + x, y0 + y] = mistura(tom[cena], creme, ((Double(y) / Double(a) * 4 + Quadro.trama(x, y)).rounded(.down) / 4) * 0.7) } }
        q.disco(x0 + l / 2 + Int(cos(t * 2) * Double(l) / 5), y0 + a / 3, max(a / 9, 2), creme)
        let quem = Fantasia.sorteaveis[(cena * 3 + 1) % Fantasia.sorteaveis.count]
        q.boneco(quem, Int(t * 7) % 2 == 0 ? .passoA : .passoB, x0 + 10 + Int(leva(t.truncatingRemainder(dividingBy: 1.5), 0, 1.5) * Double(max(l - 20, 1))), y0 + a - 1)
        for y in y0..<(y0 + a) where (y + Int(t * 24)) % 14 == 0 { q.luz(x0, y, l, 1, creme, 0.35) }
        for y in (y0 + a + 3)..<max(chao + 2, y0 + a + 4) {
            let u = Double(y - y0 - a - 3) / Double(max(chao - y0 - a - 3, 1)), meia = Int(Double(l / 2) * (1 - u) + 3 * u)
            for x in (cx - meia)..<(cx + meia) where Quadro.trama(x, y) < 0.28 + 0.1 * sin(t * 30) { q.luz(x, y, 1, 1, 0xfff1c4, 0.4) }
        }
        // O projetor no meio e a plateia de costas.
        q.r(cx - 9, chao - 2, 18, 11, 0x3b4254); q.r(cx - 9, chao - 2, 18, 2, 0x59627a); q.r(cx - 3, chao - 5, 6, 3, 0xfff1c4)
        rolo(q, cx - 11, chao + 3, t); rolo(q, cx + 11, chao + 3, t)
        for (k, x) in [cx - 58, cx - 34, cx + 34, cx + 58].enumerated() where x > -8 && x < q.l + 8 {
            let f: Fantasia = k == 1 ? .diretor : Fantasia.sorteaveis[(k * 5 + 2) % Fantasia.sorteaveis.count], sobe = Int(t * 3 + Double(k)) % 4 == 0 ? 1 : 0
            q.boneco(f, k == 1 && Int(t) % 3 == 0 ? .bracosAltos : .parado, x, q.a - 2 - sobe)
            q.r(x - 9, q.a - 6, 18, 8, 0x5a1f33); q.r(x - 9, q.a - 6, 18, 1, 0x8a3350)
        }
    }

    // MARK: peças

    private static func cenario(_ q: Quadro, _ chao: Int, luzes: [Bool], _ t: Double) {
        let cx = q.l / 2, acesas = luzes.filter { $0 }.count, claro = 0.35 + 0.65 * Double(acesas) / 3
        for y in 0..<chao { for x in 0..<q.l { q[x, y] = brilho(mistura(0x3a2566, 0x1a1230, ((Double(y) / Double(max(chao, 1)) * 5 + Quadro.trama(x, y)).rounded(.down) / 5)), claro) } }
        // Painéis de madeira do estúdio e o pano de fundo colorido.
        for x in stride(from: cx % 26, to: q.l, by: 26) { q.r(x, 0, 1, chao, brilho(0x140d24, claro)) }
        let meia = min(58, q.l / 2 - 4), topo = min(38, chao / 2)
        for y in chao..<max(q.a, chao) { for x in 0..<q.l { q[x, y] = brilho(abs(x - cx) < meia + (y - chao) * 2 ? 0x4a3470 : 0x241a3c, claro) } }
        if meia > 6 {
            for y in topo..<(chao + 6) { for x in (cx - meia)..<(cx + meia) {
                q[x, y] = brilho(mistura(0xff5fa2, 0x22d3ee, ((Double(x - cx + meia) / Double(meia * 2) * 8 + Quadro.trama(x, y)).rounded(.down) / 8)), claro * (0.62 + 0.3 * Double(y - topo) / Double(max(chao - topo, 1))))
            } }
            q.r(cx - meia - 3, topo - 3, meia * 2 + 6, 3, 0x59627a); for x in [cx - meia - 3, cx + meia + 1] { q.r(x, topo - 3, 2, chao - topo + 3, 0x59627a) }
        }
        // Refletores no teto.
        for (k, x) in [cx - meia + 4, cx + meia - 4, cx].enumerated() where k < 2 {
            q.r(x - 1, 0, 2, 5, breu); q.r(x - 6, 5, 12, 8, 0x3b4254); q.r(x - 7, 12, 14, 2, luzes[k] ? 0xfff1c4 : 0x59627a)
            guard luzes[k] else { continue }
            let lado = k == 0 ? 1 : -1
            for j in 0..<max(chao - 14, 0) { let l = 12 + j / 2; for i in 0..<l where Quadro.trama(x + i, j) < 0.3 { q.luz(x - 6 - j / 4 + lado * j / 3 + i, 14 + j, 1, 1, 0xfff1c4, 0.35) } }
        }
        // O letreiro.
        let texto = "MARKETING", e = q.l > 130 ? 2 : 1, larg = (texto.count * 6 - 1) * e, y = 9
        if q.l > larg + 10 {
            let aceso = luzes[2]
            q.r(cx - larg / 2 - 6, y - 5, larg + 12, 7 * e + 10, breu)
            q.r(cx - larg / 2 - 5, y - 4, larg + 10, 7 * e + 8, aceso ? 0x3a1030 : 0x1d1626)
            q.letras(texto, cx - larg / 2, y, e, aceso ? 0xffd3e6 : 0x59506b)
            for i in stride(from: cx - larg / 2 - 5, to: cx + larg / 2 + 5, by: 6) {
                let pisca = aceso && (i / 6 + Int(t * 4)) % 2 == 0
                q.r(i, y - 5, 2, 1, pisca ? 0xfff1c4 : 0x7a4a62); q.r(i, y + 7 * e + 4, 2, 1, pisca ? 0x7a4a62 : 0xfff1c4)
            }
        }
    }

    private static func camera(_ q: Quadro, _ x: Int, _ chao: Int, _ t: Double) {
        for k in 0..<13 { q.r(x - 1 - k * 7 / 13, chao - 13 + k, 2, 1, 0x7d879f); q.r(x - 1 + k * 7 / 13, chao - 13 + k, 2, 1, 0x59627a) }
        q.r(x - 8, chao - 24, 17, 11, 0x3b4254); q.r(x - 8, chao - 24, 17, 2, 0x59627a); q.r(x - 6, chao - 19, 5, 3, ciano)
        q.r(x - 12, chao - 22, 4, 7, 0x7d879f); q.r(x - 14, chao - 23, 2, 9, breu)
        q.r(x + 5, chao - 21, 2, 2, Int(t * 3) % 2 == 0 ? 0xe0404a : 0x5a1f33)
        rolo(q, x - 4, chao - 29, t); rolo(q, x + 6, chao - 29, t)
    }
    private static func rolo(_ q: Quadro, _ x: Int, _ y: Int, _ t: Double) {
        q.disco(x, y, 5, 0x7d879f); q.disco(x, y, 4, breu)
        for k in 0..<3 { let a = t * 5 + Double(k) * 2.094; q.r(x + Int((cos(a) * 2.6).rounded()) - 1, y + Int((sin(a) * 2.6).rounded()) - 1, 2, 2, 0x9aa5bd) }
        q.r(x - 1, y - 1, 2, 2, creme)
    }
    private static func claquete(_ q: Quadro, _ cx: Int, _ y: Int, aberta: Double) {
        let l = 62, a = 40, x = cx - l / 2
        q.r(x - 1, y - 1, l + 2, a + 2, creme); q.r(x, y, l, a, breu)
        // O braço listrado gira pela ponta esquerda.
        for i in 0..<l {
            let sobe = Int(Double(i) * 0.42 * aberta), cor: (Int) -> Tinta = { (i + $0) / 7 % 2 == 0 ? creme : rosa }
            for j in 0..<8 { q[x + i, y + j] = cor(j); q[x + i, y - 9 - sobe + j] = cor(8 - j) }
            q[x + i, y - 10 - sobe] = breu; q[x + i, y - 1 - sobe] = breu
        }
        q.r(x, y + 8, l, 1, creme); q.disco(x + 3, y - 1, 3, 0x9aa5bd)
        q.letras("TRUPE", x + 17, y + 13, 1, creme)
        q.r(x + 4, y + 23, l - 8, 1, 0x59627a); q.r(x + l / 2, y + 23, 1, 14, 0x59627a)
        q.letrinhas("CENA", x + 5, y + 28, ciano); q.letrinhas("1", x + 24, y + 28, creme); q.letrinhas("TOMA", x + 35, y + 28, ciano); q.letrinhas("1", x + 56, y + 28, creme)
    }
    /// Um quadro do filme, cada um com a sua ceninha.
    private static func quadrinho(_ q: Quadro, _ x: Int, _ y: Int, _ n: Int, _ t: Double) {
        let ceu: [Tinta] = [0x22d3ee, 0xff5fa2, 0xf2c14e, 0x7a8fe0, 0x58b98a]
        q.r(x, y, 18, 20, brilho(ceu[n], 0.85)); q.r(x, y + 15, 18, 5, brilho(ceu[(n + 2) % 5], 0.6)); q.disco(x + 13, y + 5, 2, creme)
        let pulo = Int(t * 6 + Double(n)) % 2
        q.r(x + 4, y + 9 - pulo, 7, 5, 0xe8794f); q.r(x + 5, y + 10 - pulo, 1, 2, breu); q.r(x + 9, y + 10 - pulo, 1, 2, breu); q.r(x + 5, y + 14 - pulo, 1, 1, 0xe8794f); q.r(x + 9, y + 14 - pulo, 1, 1, 0xe8794f)
    }
    private static func tesoura(_ q: Quadro, _ x: Int, _ y: Int, fecha: Double) {
        let abre = 1 - min(max(fecha, 0), 1)
        for lado in [-1, 1] {
            for k in 0..<26 { let d = Int((Double(k) * 0.55 * abre).rounded()) * lado; q.r(x + d - (lado < 0 ? 1 : 0), y - k, 2, 1, lado < 0 ? 0xc4ccda : 0x9aa5bd) }
            let c = x - lado * (4 + Int(3 * abre)); q.disco(c, y + 7, 5, rosa); q.disco(c, y + 7, 2, breu); q.r(min(x, c), y + 1, abs(c - x) + 1, 2, rosa)
        }
        q.r(x - 1, y - 1, 2, 2, breu)
    }
}

struct ClaqueteBatendo: View {
    let acabou: () -> Void
    var body: some View {
        CenaDeEntrada(altura: Estudio.altura, duracao: Estudio.duracao, rotulo: "O diretor bate a claquete", pintar: Estudio.entrada, acabou: acabou)
    }
}

/// A telinha de carregar: ocupa o espaço que tiver e repete até a peça ficar pronta.
struct EstudioGravando: View {
    @Environment(\.displayScale) private var densidade
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    @State private var inicio = Date()
    var body: some View {
        GeometryReader { g in
            Compasso(cada: 1 / 15, parado: semMovimento) { agora in
                let ponto = max((g.size.height / Estudio.altura * densidade).rounded(.down) / densidade, 1)
                let q = Quadro(Int((g.size.width / ponto).rounded(.up)), Int((g.size.height / ponto).rounded(.up)))
                let _ = Estudio.gravando(q, semMovimento ? 1 : agora.timeIntervalSince(inicio))
                if let i = q.imagem() {
                    Image(decorative: i, scale: 1).interpolation(.none).resizable().frame(width: Double(i.width) * ponto, height: Double(i.height) * ponto)
                }
            }
        }
        .clipped().accessibilityElement(children: .ignore).accessibilityLabel("Fazendo a sua peça").accessibilityAddTraits(.isImage)
    }
}
