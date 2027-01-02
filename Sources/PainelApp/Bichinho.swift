import SwiftUI

enum Humor: Equatable { case andando, parado, pensando, feliz, dormindo, chamando }

enum Pose: Hashable, CaseIterable { case parado, olhosFechados, passoA, passoB, bracosAltos, digitaA, digitaB, acena }

/// O bichinho laranja, desenhado pixel a pixel.
/// "#" corpo, "o" olho, "." vazio.
enum Sprite {
    private static let cabeca = [
        "..############..",
        "..############..",
        "..##o######o##..",
        "..##o######o##..",
        "################",
        "################",
        "..############..",
        "..############..",
    ]
    private static let piscando = [
        "..############..",
        "..############..",
        "..############..",
        "..##o######o##..",
        "################",
        "################",
        "..############..",
        "..############..",
    ]
    private static let bracosAltos = [
        "..############..",
        "..############..",
        "####o######o####",
        "####o######o####",
        "..############..",
        "..############..",
        "..############..",
        "..############..",
    ]
    private static let digitando = [
        "..############..",
        "..############..",
        "..##o######o##..",
        "..##o######o##..",
        "##############..",
        "################",
        "..##############",
        "..############..",
    ]
    private static let acenando = [
        "..############..",
        "..############..",
        "..##o######o####",
        "..##o######o####",
        "##############..",
        "##############..",
        "..############..",
        "..############..",
    ]
    private static let pernasA = ["...#.#....#.#...", "...#.#....#.#..."]
    private static let pernasB = ["...#.#....#.#...", ".....#......#..."]
    private static let pernasC = ["...#.#....#.#...", "...#......#....."]

    /// Posições soltas, para quem monta a própria cena.
    static func corpo(_ pose: Pose) -> [String] {
        switch pose {
        case .parado: cabeca + pernasA
        case .olhosFechados: piscando + pernasA
        case .passoA: cabeca + pernasB
        case .passoB: cabeca + pernasC
        case .bracosAltos: bracosAltos + pernasA
        case .digitaA: digitando + pernasA
        case .digitaB: digitando.map { String($0.reversed()) } + pernasA
        case .acena: acenando + pernasA
        }
    }

    static func quadro(_ humor: Humor, _ t: Int) -> [String] {
        switch humor {
        case .andando: return (t % 23 == 0 ? piscando : cabeca) + (t % 2 == 0 ? pernasB : pernasC)
        case .parado: return (t % 17 == 0 ? piscando : cabeca) + pernasA
        case .pensando: return (t % 6 < 1 ? piscando : cabeca) + (t % 4 < 2 ? pernasA : pernasB)
        case .feliz, .chamando: return (t % 4 < 2 ? bracosAltos : cabeca) + pernasA
        case .dormindo: return piscando + pernasA
        }
    }
}

struct Bichinho: View {
    var fantasia: Fantasia?
    var humor: Humor = .parado
    var ponto: CGFloat = 4
    var espelhado = false
    var animado = true
    /// No lugar do chapéu do personagem.
    var chapeu: [String]?
    /// O passo em que está, quando quem está em volta já marca o compasso.
    var passo: Int?
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    @Environment(\.controlActiveState) private var janela
    /// Com a janela em segundo plano, só se mexe quem está trabalhando ou chamando.
    private var quieto: Bool { semMovimento || !animado || (janela == .inactive && humor != .pensando && humor != .chamando) }

    var body: some View {
        Compasso(cada: Self.ritmo, parado: quieto || passo != nil) { agora in
            let t = passo ?? (quieto ? 1 : Self.passo(agora))
            let pulo: CGFloat = (humor == .feliz || humor == .chamando) && t % 4 < 2 ? -ponto : 0
            Canvas { ctx, _ in Self.pintar(Sprite.quadro(humor, t), fantasia, chapeu: chapeu, ponto, ctx, y: CGFloat(acima) * ponto + pulo) }
                .frame(width: 16 * ponto, height: CGFloat(10 + acima) * ponto)
                .scaleEffect(x: espelhado ? -1 : 1)
                .overlay(alignment: .topTrailing) { balao(t) }
        }
        .accessibilityHidden(true)
    }

    private static let ritmo = 0.16
    static func passo(_ agora: Date) -> Int { Int(agora.timeIntervalSinceReferenceDate / ritmo) }
    /// Espaço para o chapéu e o pulo.
    private var acima: Int { fantasia == nil ? 2 : 6 }

    @ViewBuilder private func balao(_ t: Int) -> some View {
        switch humor {
        case .pensando:
            HStack(spacing: ponto) {
                ForEach(0..<3, id: \.self) { i in
                    Rectangle().fill(i <= (t / 2) % 4 - 1 ? Tema.texto : Tema.linha).frame(width: ponto, height: ponto)
                }
            }
        case .dormindo: TextoPixel(t % 12 < 6 ? "z" : "", ponto: max(1, ponto / 2), cor: Tema.apagado)
        case .chamando: TextoPixel("!", ponto: max(2, ponto / 2), cor: Tema.amarelo).offset(x: 2 * ponto)
        default: EmptyView()
        }
    }

    static func pintar(_ mapa: [String], _ f: Fantasia? = nil, chapeu: [String]? = nil, _ p: CGFloat, _ ctx: GraphicsContext, x: CGFloat = 0, y: CGFloat) {
        func linha(_ texto: String, _ l: Int) {
            for (c, ch) in texto.enumerated() where ch != "." {
                ctx.fill(Path(CGRect(x: CGFloat(c) * p + x, y: CGFloat(l) * p + y, width: p, height: p)), with: .color(Fantasia.cor(ch)))
            }
        }
        for (l, t) in mapa.enumerated() { linha(t, l) }
        guard let f else { return }
        for (l, t) in f.rosto { linha(t, l) }
        let alto = chapeu ?? f.chapeu
        for (l, t) in alto.enumerated() { linha(t, l - alto.count) }
    }
}

/// Faixa em que o bichinho passeia de um lado para o outro, com estrelas e, se não houver uma linha embaixo, chão de pixel.
struct Passeio: View {
    var humor: Humor
    var fantasia: Fantasia?
    var chao = true
    var ponto: CGFloat = 3
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    @Environment(\.controlActiveState) private var janela
    @State private var base = 120.0
    @State private var desde = Date()

    private var quieto: Bool { semMovimento || (janela == .inactive && humor != .pensando && humor != .chamando) }

    private func distancia(_ agora: Date, _ h: Humor) -> Double {
        let v: Double = h == .andando ? 34 : h == .pensando ? 80 : 0
        return semMovimento ? base : base + max(agora.timeIntervalSince(desde), 0) * v
    }

    var body: some View {
        GeometryReader { g in
            Compasso(cada: 0.1, parado: quieto) { agora in
                let seg = agora.timeIntervalSinceReferenceDate
                let pista = max(Double(g.size.width - 16 * ponto - 24), 1)
                let bruto = distancia(agora, humor).truncatingRemainder(dividingBy: pista * 2)
                let indo = bruto < pista
                let x = (CGFloat(indo ? bruto : pista * 2 - bruto) / ponto).rounded() * ponto
                ZStack(alignment: .bottomLeading) {
                    Canvas { ctx, tam in
                        guard tam.width > 1, tam.height > 20 else { return }
                        for i in 0..<Int(tam.width / 46) {
                            let sx = CGFloat((i * 97) % Int(tam.width)), sy = CGFloat((i * 53) % Int(tam.height - 16))
                            let brilho = (Int(seg * 1.5) + i) % 5 == 0 ? 0.55 : 0.18
                            ctx.fill(Path(CGRect(x: sx, y: sy, width: 2, height: 2)), with: .color(Tema.texto.opacity(brilho)))
                        }
                        guard chao else { return }
                        var gx: CGFloat = 0
                        while gx < tam.width {
                            ctx.fill(Path(CGRect(x: gx, y: tam.height - 3, width: 9, height: 3)), with: .color(Tema.linha))
                            gx += 12
                        }
                    }
                    Bichinho(fantasia: fantasia, humor: humor, ponto: ponto, espelhado: !indo, passo: quieto ? 1 : Bichinho.passo(agora)).offset(x: 12 + x, y: chao ? -3 : -2)
                }
            }
        }
        .clipped()
        .onChange(of: humor) { antes, _ in
            let agora = Date()
            base = distancia(agora, antes); desde = agora
        }
    }
}

/// O compasso de uma animação que não acaba. O `TimelineView` prende a janela ao ritmo do monitor: com um bichinho só, ela era refeita inteira 120 vezes por segundo, em vez de 6.
/// As entradas, que duram poucos segundos, continuam com ele: lá a suavidade vale o gasto.
struct Compasso<Conteudo: View>: View {
    let cada: Double
    var parado = false
    @ViewBuilder let conteudo: (Date) -> Conteudo
    @State private var agora = Date()

    var body: some View {
        let anda = !parado && Olho.comum.aVista
        conteudo(agora).task(id: anda ? cada : 0) {
            guard anda else { return }
            while !Task.isCancelled {
                agora = .now
                // Acorda na virada do passo, igual para todos: começando cada um na sua hora, oito bichinhos refaziam a janela oito vezes por passo.
                let resto = Date.now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cada)
                try? await Task.sleep(for: .seconds(cada - resto + 0.001), tolerance: .seconds(cada / 10))
            }
        }
    }
}
/// Sabe se alguém vê a Trupe. Com a janela minimizada, coberta ou em outra área de trabalho, nada precisa se mexer.
@Observable @MainActor final class Olho {
    static let comum = Olho()
    var aVista = true
    private init() {
        // A volta ao app confere de novo: um aviso perdido não pode deixar tudo parado.
        for aviso in [NSApplication.didChangeOcclusionStateNotification, NSApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: aviso, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { let v = NSApp.occlusionState.contains(.visible); if Olho.comum.aVista != v { Olho.comum.aVista = v } }
            }
        }
    }
}
