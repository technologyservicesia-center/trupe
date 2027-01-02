import SwiftUI

/// O policial abre o cofre e a tela aparece lá de dentro. Desenho por segundo, um pixel por vez, como a viagem do World.
@MainActor enum EntradaCofre {
    static let duracao = 3.0
    private static let raio = 44

    private static func leva(_ t: Double, _ de: Double, _ ate: Double) -> Double { min(max((t - de) / (ate - de), 0), 1) }
    private static func suave(_ u: Double) -> Double { u * u * (3 - 2 * u) }

    static func pintar(_ q: Quadro, _ t: Double) {
        let cx = q.l / 2, chao = max(q.a - max(q.a / 6, 18), 6), cy = chao - raio - 5
        sala(q, cx, cy, chao)
        let abre = suave(leva(t, 1.75, 2.35)), entra = pow(leva(t, 2.2, 2.95), 2.2)
        // O batente e o que há lá dentro.
        q.disco(cx, cy, raio + 7, 0x3b4254); q.disco(cx, cy, raio + 5, 0x6d7589); q.disco(cx, cy, raio + 1, 0x14161f)
        if abre > 0 { dentro(q, cx, cy, t) }
        porta(q, cx, cy, abre: abre, giro: suave(leva(t, 1.05, 1.7)) * 2.4 * .pi, livre: t > 1.6)
        painel(q, cx + raio + 16, cy - 4, t)

        // Entra pela esquerda, faz a saudação e dá um passo para o lado quando a porta vem.
        let anda = leva(t, 0, 0.85), x = Int(-10 + anda * Double(cx - raio - 12)), passo = Int(t * 9) % 2 == 0
        let pose: Pose = anda < 1 ? (passo ? .passoA : .passoB) : t < 1.7 ? .acena : t < 2.3 ? .parado : .bracosAltos
        q.boneco(.policial, pose, x, chao)

        // A câmera entra no cofre: a luz cresce até cobrir tudo.
        if entra > 0 {
            let alcance = Double(q.l + q.a) * 0.62 * entra
            for y in 0..<q.a { for x in 0..<q.l {
                let d = (Double((x - cx) * (x - cx) + (y - cy) * (y - cy))).squareRoot()
                if d < alcance - Quadro.trama(x, y) * 14 { q[x, y] = mistura(0xffd98a, 0x05050a, min(max((entra - 0.35) / 0.65 + Quadro.trama(x, y) * 0.12, 0), 1)) }
            } }
        }
    }

    private static func sala(_ q: Quadro, _ cx: Int, _ cy: Int, _ chao: Int) {
        for y in 0..<chao { for x in 0..<q.l {
            // Penumbra: mais clara perto do cofre.
            let d = (Double((x - cx) * (x - cx)) / 2.4 + Double((y - cy) * (y - cy))).squareRoot() / 120
            q[x, y] = mistura(0x2a3247, 0x0b0d15, ((min(d, 1) * 7 + Quadro.trama(x, y)).rounded(.down) / 7))
        } }
        // Chapas de aço com rebites.
        for x in stride(from: cx % 48 - 48, to: q.l, by: 48) {
            for y in 0..<chao { q[x, y] = 0x10131d }
            for y in stride(from: 8, to: chao, by: 24) { q[x + 4, y] = 0x4a536b; q[x - 4, y] = 0x4a536b }
        }
        q.r(0, chao, q.l, q.a, 0x15161f); q.r(0, chao, q.l, 2, 0x4a536b)
        for i in stride(from: cx % 32 - 32, to: q.l, by: 32) { q.r(i, chao + 2, 1, q.a, 0x1f2230) }
        for (x, sinal) in [(cx - raio - 34, -1), (cx + raio + 34, 1)] {
            q.r(x - 5, 0, 10, 3, 0x6d7589); q.r(x - 4, 3, 8, 2, 0xfff1c4)
            for j in 0..<(chao - 5) { q.luz(x - 4 - j / 5 + sinal * -j / 9, 5 + j, 8 + j / 5 * 2, 1, 0xfff1c4, 0.07) }
        }
        let e = 2, texto = "CEREBRO", larg = (texto.count * 6 - 1) * e, y = cy - raio - 30
        q.r(cx - larg / 2 - 7, y - 6, larg + 14, 7 * e + 11, 0x10131d); q.r(cx - larg / 2 - 6, y - 5, larg + 12, 7 * e + 9, 0x1d3a78)
        q.letras(texto, cx - larg / 2, y + 1, e, 0xf4f0e6)
        // O acento do É.
        q.r(cx - larg / 2 + 6 * e + 3 * e, y - 3, e, 1, 0xf4f0e6); q.r(cx - larg / 2 + 6 * e + 2 * e, y - 2, e, 1, 0xf4f0e6)
    }

    /// Lá dentro: o cérebro num pedestal, com as chaves guardadas em volta.
    private static func dentro(_ q: Quadro, _ cx: Int, _ cy: Int, _ t: Double) {
        for y in -raio..<raio { for x in -raio..<raio where x * x + y * y < raio * raio {
            let d = Double(x * x + y * y).squareRoot() / Double(raio)
            q[cx + x, cy + y] = mistura(0xffd98a, 0x7a4a1c, ((d * 6 + Quadro.trama(x + raio, y + raio)).rounded(.down) / 6))
        } }
        for (i, p) in [(-27, -16), (27, -16), (-31, 6), (31, 6), (-14, -31), (14, -31)].enumerated() {
            chave(q, cx + p.0, cy + p.1 + (Int(t * 5) + i) % 2, i % 2 == 0 ? 0xf2c14e : 0xe8edf5)
        }
        q.r(cx - 12, cy + 16, 24, 4, 0x8a90a5); q.r(cx - 9, cy + 20, 18, 14, 0x6d7589); q.r(cx - 9, cy + 20, 3, 14, 0x8a90a5)
        let pulsa = Int(t * 6) % 2
        for (j, l) in cerebro.enumerated() { for (i, c) in l.enumerated() where c != "." {
            q.r(cx - 16 + i * 2, cy - 6 - pulsa + j * 2, 2, 2, c == "#" ? 0xf594b3 : c == "+" ? 0xffc3d5 : 0xc4587f)
        } }
    }
    private static let cerebro = [
        "....####.####...", "..##++#-##++##..", ".##+##-###-###..", ".#-##-##-##-###.", "###--###-##--##.",
        "##-###--##-###-#", "##--##-###--##-#", ".###-###-###-##.", "..-###-####-##..", "...--####---....", ".......##.......",
    ]
    private static func chave(_ q: Quadro, _ x: Int, _ y: Int, _ cor: Tinta) {
        q.r(x - 5, y - 2, 5, 5, cor); q.r(x - 4, y - 1, 3, 3, 0xb5772c); q.r(x, y, 7, 1, cor); q.r(x + 4, y + 1, 1, 2, cor); q.r(x + 6, y + 1, 1, 2, cor)
    }

    /// A porta gira na dobradiça da esquerda: vista de lado, fica cada vez mais estreita.
    private static func porta(_ q: Quadro, _ cx: Int, _ cy: Int, abre: Double, giro: Double, livre: Bool) {
        let aperto = 1 - abre * 0.86, meio = cx - raio + Int(Double(raio) * aperto)
        func elipse(_ r: Int, _ cor: Tinta, _ dx: Int = 0) {
            for y in -r..<r {
                let d = Double(y) + 0.5, m = Int((Double(r * r) - d * d).squareRoot() * aperto)
                q.r(meio - m + dx, cy + y, m * 2, 1, cor)
            }
        }
        if abre > 0 { elipse(raio, 0x3b4254, Int(abre * 7)) }
        elipse(raio, 0x8a90a5); elipse(raio - 3, 0xa9b0c4); elipse(raio - 9, 0x8a90a5); elipse(raio - 11, 0x9aa2b5)
        for i in 0..<12 {
            let g = Double(i) * .pi / 6
            q.r(meio + Int(cos(g) * Double(raio - 6) * aperto) - 1, cy + Int(sin(g) * Double(raio - 6)) - 1, 2, 2, 0x5b6276)
        }
        elipse(17, 0x6d7589); elipse(14, 0x4a536b)
        // Volante de cinco braços.
        for i in 0..<5 {
            let g = giro + Double(i) * .pi * 0.4
            for r in stride(from: 3.0, through: 21, by: 0.5) { q.r(meio + Int((cos(g) * r * aperto).rounded()) - 1, cy + Int((sin(g) * r).rounded()) - 1, 2, 2, 0xd9dfec) }
            q.disco(meio + Int((cos(g) * 22 * aperto).rounded()), cy + Int((sin(g) * 22).rounded()), 3, 0xe8794f)
        }
        elipse(5, 0xf2c14e); elipse(2, livre ? 0x58e08a : 0xff4f5e)
    }
    private static func painel(_ q: Quadro, _ x: Int, _ y: Int, _ t: Double) {
        q.r(x, y, 16, 22, 0x10131d); q.r(x + 1, y + 1, 14, 20, 0x4a536b)
        q.r(x + 3, y + 3, 10, 4, t > 1.6 ? 0x58e08a : t > 0.95 && Int(t * 10) % 2 == 0 ? 0xf2c14e : 0xff4f5e)
        for i in 0..<9 { q.r(x + 3 + i % 3 * 4, y + 9 + i / 3 * 4, 2, 2, t > 0.95 && t < 1.6 && Int(t * 14) % 9 == i ? 0xffffff : 0xa9b0c4) }
    }
}

struct CofreAbrindo: View {
    let acabou: () -> Void
    var body: some View {
        CenaDeEntrada(altura: 170, duracao: EntradaCofre.duracao, rotulo: "O policial abre o cofre", pintar: EntradaCofre.pintar, acabou: acabou)
    }
}

/// Uma cena curta por cima da tela, que dá para pular. `altura` é quantos pixels grandes cabem de cima a baixo.
struct CenaDeEntrada: View {
    let altura: Double, duracao: Double, rotulo: String
    let pintar: @MainActor (Quadro, Double) -> Void
    let acabou: () -> Void
    @Environment(\.displayScale) private var densidade
    @Environment(\.festa) private var festa
    @State private var inicio = Date()
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 30)) { linha in
                // Sempre alinhados aos pixels do monitor.
                let ponto = max((g.size.height / altura * densidade).rounded(.down) / densidade, 1)
                let q = Quadro(Int((g.size.width / ponto).rounded(.up)), Int((g.size.height / ponto).rounded(.up)))
                let _ = instante(q, min(max(linha.date.timeIntervalSince(inicio), 0), duracao))
                if let i = q.imagem() {
                    Image(decorative: i, scale: 1).interpolation(.none).resizable().frame(width: Double(i.width) * ponto, height: Double(i.height) * ponto)
                }
            }
        }
        .clipped().background(Tema.fundo).contentShape(Rectangle())
        .onTapGesture(perform: acabou)
        .botaoPular(acao: acabou).cenaNoturna()
        .accessibilityElement(children: .contain).accessibilityLabel(rotulo)
        .task { try? await Task.sleep(for: .seconds(duracao)); if !Task.isCancelled { acabou() } }
    }
    private func instante(_ q: Quadro, _ t: Double) {
        Boneco.festa = festa; pintar(q, t)
        // Some antes do fim: a cena sempre termina no fundo liso.
        if let festa { Enfeites.ar(q, festa, t + 40, forca: 0.45 * min(t / 0.4, 1) * min(max((duracao - 0.5 - t) / 0.6, 0), 1)) }
    }
}
