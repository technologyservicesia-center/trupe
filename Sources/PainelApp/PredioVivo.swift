import Foundation

/// O que se mexe no prédio: pessoas, telas, fogo, água e portas.
extension Predio {
    /// Pinta um instante do prédio. A origem do quadro é o canto de cima, à esquerda, do prédio.
    static func pintar(_ q: Quadro, _ mundo: Mundo, hora: String, selecionado: String? = nil, festa: Festa? = nil, dia: Date = .now) {
        let t = mundo.agora, n = Int(t / 0.16)
        var ocupantes: [Int: Morador] = [:]
        for m in mundo.moradores where m.parado { if let v = m.vaga { ocupantes[v.id] = m } }
        let jogando = Dictionary(grouping: ocupantes.values.filter { !$0.ocupado }, by: { $0.vaga?.tipo }).mapValues(\.count)
        func quantos(_ a: Atividade) -> Int { jogando[a] ?? 0 }

        q.cobrir(festa.map(Enfeites.casa) ?? desenhos.fundo)
        if let festa { Enfeites.vivos(q, festa, t, ano: festa.anoQueChega(dia)) }
        letreiro(q, n, festa, dia)
        em(q, dir, escritorio) { q.letrinhas(hora, 51, 4, 0x63e08a) }
        em(q, esq, 4) { fogo(q, n) }
        em(q, esq, 2) { televisao(q, t, quantos(.videogame)); fliperamas(q, t, ocupantes) }
        em(q, dir, 2) { bolas(q, t, quantos(.sinuca), quantos(.pingue)) }
        em(q, dir, 0) { saco(q, t, quantos(.boxe) > 0) }
        em(q, dir + 75, 1) { q.r(35, 8, 3, 1, quantos(.vaso) > 0 ? 0xff4f5e : 0x58e08a) }
        em(q, guarda, 0) { q.boneco(.policial, n % 29 == 0 ? .olhosFechados : .parado, 0, 31, espelho: Int(t / 6) % 2 == 0) }

        for v in vagas { if let m = ocupantes[v.id] { em(q, v.x, v.andar) { pessoa(q, m, v, t + Double(v.id) * 0.37) } } }
        q.cobrir(desenhos.frente)
        for v in vagas where v.tipo == .mesa { em(q, v.x, v.andar) { monitor(q, t + Double(v.id), ocupantes[v.id]) } }
        for v in vagas { if let m = ocupantes[v.id] { em(q, v.x, v.andar) { porCima(q, m, v, t + Double(v.id) * 0.37, quantos(v.tipo)) } } }

        for m in mundo.moradores {
            if case .elevador = m.fase, mundo.aparece(m) { em(q, elevador, mundo.andarVisivel(m)) { q.boneco(m.ficha.fantasia, .parado, 0, 31) } }
        }
        for andar in 0...terraco { em(q, elevador, andar) { porta(q, andar, mundo.portaDoElevador(andar)) } }
        for m in mundo.moradores {
            let solto = m.parado && m.vaga == nil
            if m.fase == .andando || solto { em(q, Int(m.x.rounded()), m.andar) { solto ? emPe(q, m, t) : passos(q, m, t) } }
        }
        for m in mundo.moradores where mundo.aparece(m) { em(q, Int(m.x.rounded()), mundo.andarVisivel(m)) { aviso(q, m, t, m.id == selecionado) } }
    }

    private static func em(_ q: Quadro, _ x: Int, _ andar: Int, _ desenho: () -> Void) {
        let antes = (q.ox, q.oy)
        q.ox += x; q.oy += piso(andar) - 31
        desenho()
        (q.ox, q.oy) = antes
    }

    // MARK: pessoas

    /// Quem está no seu lugar, desenhado antes dos móveis da frente. O meio da pessoa é o x zero.
    private static func pessoa(_ q: Quadro, _ m: Morador, _ v: Vaga, _ t: Double) {
        let n = Int(t / 0.16), pisca = n % 23 == 0, pe = 31 - v.tipo.altura
        var pose: Pose = pisca ? .olhosFechados : .parado, sobe = 0, lado = 0
        func alterna(_ a: Pose, _ b: Pose, cada: Int) { pose = n / cada % 2 == 0 ? a : b }
        if m.ficha.situacao == .esperando || (!m.ocupado && t - Double(v.id) * 0.37 < m.festa) {
            alterna(.bracosAltos, .parado, cada: 2); sobe = n % 4 < 2 ? 1 : 0
        } else if m.ocupado { alterna(.digitaA, .digitaB, cada: 1) } else {
            switch v.tipo {
            case .mesa, .cadeira, .leitura, .vaso: break
            case .sofa, .telescopio, .banho: if n % 40 < 6 { pose = .acena }
            case .cama: pose = .olhosFechados
            case .churrasco, .fogao, .estante, .horta: alterna(.acena, .parado, cada: 5)
            case .almoco, .lanche, .geladeira: alterna(.acena, .parado, cada: 7)
            case .bateria: alterna(.digitaA, .digitaB, cada: 1); sobe = n % 4 < 2 ? 1 : 0
            case .guitarra: alterna(.digitaA, .parado, cada: 1); lado = n % 8 < 4 ? 0 : 1
            case .microfone: alterna(.acena, .parado, cada: 6); sobe = n % 4 < 2 ? 1 : 0
            case .teclado, .videogame, .fliperama: alterna(.digitaA, .digitaB, cada: 1 + n / 9 % 2)
            case .sinuca: pose = .digitaB
            case .pingue: pose = raquete(t - Double(v.id) * 0.37, esquerda: !v.espelho) ? .acena : .parado
            case .pia: alterna(.digitaB, .acena, cada: 2)
            case .esteira: pose = Int(t / 0.11) % 2 == 0 ? .passoA : .passoB; sobe = Int(t / 0.11) % 2
            case .peso: pose = levantado(t) ? .bracosAltos : .parado
            case .boxe: pose = soco(t) < 0.35 ? .acena : .parado; lado = soco(t) < 0.35 ? 2 : 0
            case .corda: sobe = pulo(t); pose = .parado
            }
        }
        q.boneco(m.ficha.fantasia, pose, lado, pe - sobe, espelho: v.espelho)
    }

    /// Objetos na mão e o que cobre a pessoa. Aqui `pe` é a linha dos pés.
    private static func porCima(_ q: Quadro, _ m: Morador, _ v: Vaga, _ t: Double, _ juntos: Int) {
        let n = Int(t / 0.16), pe = 31 - v.tipo.altura, real = t - Double(v.id) * 0.37
        if m.ocupado { if v.tipo != .mesa { notebook(q, pe) }; return }
        guard real >= m.festa else { return confete(q, n) }
        switch v.tipo {
        case .mesa: break
        case .telescopio: if n % 20 < 3 { q[-22, 8] = 0xffffff; q[-23, 8] = 0xffffff; q[-22, 7] = 0xffffff; q[-22, 9] = 0xffffff; q[-21, 8] = 0xffffff }
        case .cadeira: q.r(-2, pe - 4, 3, 3, 0xf08a5d); q[0, pe - 5] = 0x57bd6c
        case .churrasco:
            for i in 0..<15 { q[11 + i, 21] = [0xff7a3c, 0xffb347, 0xd8424f, 0x7a2a22][acaso(i, n / 2) % 4] }
            for i in 0..<3 { q.r(13 + i * 4, 20, 3, 1, 0xb5623d) }
            fumaca(q, 18, 17, t, 0x9aa2b5)
            q.r(8, pe - 8, 1, 5, 0xd9dde6); q.r(8, pe - 9, 3, 1, 0xd9dde6)
        case .horta:
            q.r(8, pe - 8, 5, 4, 0x5f8fd0); q.r(9, pe - 9, 3, 1, 0x8fb8ea); q[13, pe - 7] = 0x5f8fd0; q[14, pe - 8] = 0x5f8fd0; q[15, pe - 8] = 0x8fb8ea
            for i in 0..<6 { q[15 + i % 3 * 2, pe - 7 + (n + i * 3) % 9] = 0x7fd0f5 }
        case .leitura:
            q.r(-6, pe - 6, 12, 5, 0xc9414f); q.r(-5, pe - 6, 10, 4, 0xf4f0e6); q.r(0, pe - 6, 1, 4, 0xc9c2b2)
            for i in 0..<3 { q.r(-4, pe - 6 + i, 3, 1, 0xb9b2a2); q.r(2, pe - 6 + i, 2, 1, 0xb9b2a2) }
            if n % 24 < 3 { q.r(n % 24 - 1, pe - 8, 1, 6, 0xffffff) }
        case .estante: q.r(-11, pe - (n / 5 % 2 == 0 ? 9 : 7), 3, 4, 0xf2c14e); q[-10, pe - (n / 5 % 2 == 0 ? 8 : 6)] = 0x7a4526
        case .bateria:
            let a = n % 2 == 0
            q.r(-10, a ? 18 : 21, 1, 3, 0xe4dccd); q.r(9, a ? 21 : 18, 1, 3, 0xe4dccd)
            if n % 8 == 0 { q.r(-14, 16, 8, 1, 0xfff1c4) }; if n % 8 == 4 { q.r(8, 16, 8, 1, 0xfff1c4) }
            notas(q, -4, 10, t, 0xff8fa3)
        case .guitarra:
            let l = n % 8 < 4 ? 0 : 1
            q.r(-6 + l, pe - 6, 5, 5, 0xc2475a); q.r(-1 + l, pe - 5, 4, 3, 0xc2475a); q.r(-5 + l, pe - 6, 3, 1, 0xe8798a); q[-3 + l, pe - 4] = 0x14141b
            q.r(3 + l, pe - 6, 8, 1, 0x8a5b39); q.r(1 + l, pe - 5, 2, 1, 0x8a5b39); q.r(11 + l, pe - 7, 2, 2, 0x59301a)
            notas(q, 6, 11, t, 0x7fd8f5)
        case .microfone:
            if n % 6 < 4 { q.r(-1, pe - 5, 2, 2, 0x3a1410) }
            notas(q, 10, 11, t, 0xf6cf6b)
        case .teclado: notas(q, -8, 11, t, 0xb79bff); q[-10 + acaso(n, 3) % 20, 26] = 0xb79bff
        case .videogame: q.r(-3, pe - 4, 6, 2, 0xe6e8ee); q[-2, pe - 4] = 0x14141b; q[1, pe - 4] = n % 2 == 0 ? 0xff4f6d : 0x58c26d
        case .fliperama: break
        case .sinuca:
            // Taco: recua, bate e volta.
            let c = real.truncatingRemainder(dividingBy: 8), vez = v.espelho ? c >= 4 : c < 4, puxa = vez ? Int(leva(c.truncatingRemainder(dividingBy: 4), 0.2, 0.9, 0, 3)) - (c.truncatingRemainder(dividingBy: 4) > 1 ? 4 : 0) : 0
            for i in 0..<14 { q[(v.espelho ? -1 : 1) * (2 + i - (vez ? puxa : 6)), (vez ? 24 : 26) - i / 5] = i > 11 ? 0xf4f0e6 : 0xc08a5c }
        case .pingue:
            let alta = raquete(real, esquerda: !v.espelho), s = v.espelho ? -1 : 1
            q.r(s > 0 ? 7 : -9, pe - (alta ? 10 : 8), 3, 4, 0xd8424f); q[s > 0 ? 8 : -8, pe - (alta ? 6 : 4)] = 0xc08a5c
            if juntos < 2 { q.r(s * 8, pe - 11 - Int(arco(real.truncatingRemainder(dividingBy: 0.6), 0, 0.6, 7)), 1, 1, 0xffffff) }
        case .geladeira:
            // Porta aberta, luz acesa e a comida escolhida.
            q.r(-22, 17, 12, 12, 0xfff1c4); q.r(-22, 21, 12, 1, 0xc9b98a); q.r(-22, 25, 12, 1, 0xc9b98a); q.r(-21, 19, 2, 2, 0xd8424f); q.r(-17, 18, 3, 3, 0x58c26d); q.r(-20, 23, 4, 2, 0xf2c14e); q.r(-14, 22, 2, 3, 0x5fc7e8)
            q.r(-10, 16, 2, 14, 0xf6f8fa); q.r(-8, 16, 1, 14, 0xa4adbb)
            q.luz(-8, 14, 9, 16, 0xfff1c4, 0.18)
            if n / 7 % 2 == 0 { q.r(-7, pe - 9, 4, 2, 0xd98a5f) }
        case .fogao:
            for i in 0..<8 { q[13 + i, 24] = acaso(i, n) % 2 == 0 ? 0xff7a3c : 0x5f8fff }
            q.r(12, 22, 10, 2, 0x343849); q.r(12, 22, 10, 1, 0x6d7589); q.r(7, 22, 5, 1, 0x14151c)
            let voo = Int(arco(t.truncatingRemainder(dividingBy: 1.7), 0, 0.8, 9))
            q.r(14, 21 - voo, 6, 1, voo > 0 && voo < 8 && n % 2 == 0 ? 0xf6cf6b : 0xe0a04f)
            fumaca(q, 17, 16, t, 0xc8d4dc)
        case .almoco:
            let boca = n / 7 % 2 == 0, x = v.espelho ? -9 : 7
            q.r(x, pe - (boca ? 9 : 6), 3, 1, 0xe0a04f); q.r(x, pe - (boca ? 8 : 5), 3, 1, 0xf6cf6b); q[x + 1, pe - (boca ? 7 : 4)] = 0xd2403f
            if juntos > 1 { conversa(q, n, vez: v.id % 2 == n / 20 % 2) }
        case .cama: for i in 0..<2 { let u = (t * 0.45 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1); if u < 0.85 { q.letrinhas("Z", 7 + Int(u * 5), 14 - Int(u * 12), u < 0.5 ? 0xe4e9ff : 0x9fb0ea) } }
        case .pia:
            let s = n % 2
            q.r(1 + s, pe - 4, 7, 1, 0x5fc7e8); q.r(0, pe - 4, 2, 1, 0xffffff); q[-1, pe - 3] = 0xffffff; q[1, pe - 3] = 0xffffff
            q.r(15, 21 + n % 2, 1, 1, 0x9fdcf5)
        case .vaso:
            q.r(-6, 12, 13, 16, 0x86b9cb); q.r(-6, 12, 13, 1, 0xb5dbe8); q.r(-5, 14, 11, 5, 0x78aabd); q.r(-5, 21, 11, 5, 0x78aabd); q[4, 20] = 0xf2c14e
            notas(q, 8, 6, t * 0.6, 0xd9f0f8)
        case .banho:
            for i in 0..<9 { q.r(-5 + i % 5, 10 + (n * 2 + i * 5) % 12, 1, 2, 0xbfe9fb) }
            for i in 0..<9 { q.disco(-7 + i * 2, 22 - acaso(i, n / 8) % 2, 1 + acaso(i, 2) % 2, i % 3 == 0 ? 0xe3f4fb : 0xffffff) }
            q.r(5, 19, 3, 2, 0xf6cf6b); q[7, 18] = 0xf6cf6b; q[8, 18] = 0xe8794f
            for i in 0..<3 { let u = (t * 0.35 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1); q.r(-6 + i * 5 + Int(sin(u * 9) * 1.5), 18 - Int(u * 15), 2, 2, 0xd4f1fb) }
        case .sofa:
            if juntos > 1 { conversa(q, n, vez: v.id % 2 == n / 20 % 2) }
            else { q.r(-2, pe - 5, 4, 5, 0x14141b); q.r(-1, pe - 5, 2, 4, n % 9 < 6 ? 0x8fd8f5 : 0xf6cf6b) }
        case .lanche:
            q.r(-21, 26, 8, 3, 0x2a3348); if n % 14 < 7 { q.r(-19, 27, 3, 2, 0x5fc7e8) }
            q[-12, 19] = n % 4 < 2 ? 0x58e08a : 0x1f6b3c
        case .esteira:
            for i in 0..<7 { q[-12 + (i * 4 + 28 - n % 4) % 26, 28] = 0x6d7589 }
            q.r(11, 16, 3, 1, n % 4 < 2 ? 0x58e08a : 0xf2c14e)
            if n % 6 < 3 { q[-9, pe - 11] = 0x9fdcf5; q[-10, pe - 9] = 0x9fdcf5 }
        case .peso:
            let y = levantado(t) ? pe - 17 : pe - 6
            q.r(-15, y + 1, 30, 1, 0xd9dde6); q.r(-15, y - 2, 3, 7, 0xd8424f); q.r(-12, y - 1, 2, 5, 0x3a78d8); q.r(12, y - 2, 3, 7, 0xd8424f); q.r(10, y - 1, 2, 5, 0x3a78d8)
            if levantado(t) { q[-10, pe - 9] = 0x9fdcf5; q[9, pe - 8] = 0x9fdcf5 }
        case .boxe:
            let bate = soco(t) < 0.35
            q.r(bate ? 9 : 5, pe - (bate ? 8 : 6), 3, 3, 0xff4f5e); q.r(-9, pe - 6, 2, 3, 0xff4f5e)
            if soco(t) < 0.16 { q[13, pe - 9] = 0xffffff; q[13, pe - 5] = 0xffffff; q[12, pe - 10] = 0xf6cf6b }
        case .corda:
            let a = cos(t * 2 * .pi / 0.62), maos = pe - 6 - pulo(t)
            for i in 0...20 { let y = maos - Int((sin(Double(i) / 20 * .pi) * (a > 0 ? 13 : -7) * abs(a)).rounded()); q[-10 + i, min(y, 30)] = 0xf2c14e }
            q.r(-10, maos - 1, 1, 3, 0xe8794f); q.r(10, maos - 1, 1, 3, 0xe8794f)
        }
    }

    private static func passos(_ q: Quadro, _ m: Morador, _ t: Double) {
        let passo = Int(m.x / (m.ocupado ? 5 : 3)) % 2 == 0
        q.boneco(m.ficha.fantasia, passo ? .passoA : .passoB, 0, 31 - (passo ? 0 : 1), espelho: m.paraEsquerda)
        guard m.ocupado else { return }
        // Poeira de quem está correndo para a mesa.
        let s = m.paraEsquerda ? 1 : -1, n = Int(t / 0.1)
        for i in 0..<3 where (n + i) % 3 != 0 { q.r(s * (9 + i * 3), 29 - (n + i) % 3, 2, 1, 0x9aa2b5) }
    }
    private static func emPe(_ q: Quadro, _ m: Morador, _ t: Double) {
        let n = Int(t / 0.16)
        q.boneco(m.ficha.fantasia, m.ocupado ? (n % 2 == 0 ? .digitaA : .digitaB) : n % 19 == 0 ? .olhosFechados : .parado, 0, 31, espelho: m.paraEsquerda)
        if m.ocupado { notebook(q, 31) }
    }
    private static func notebook(_ q: Quadro, _ pe: Int) {
        q.r(-5, pe - 6, 10, 5, 0xb9bdc9); q.r(-5, pe - 6, 10, 1, 0xdfe2ea); q.r(-1, pe - 4, 2, 2, 0xe8794f); q.r(-6, pe - 1, 12, 1, 0x7b8194)
    }
    /// Sinal acima da cabeça: trabalhando, chamando você ou escolhido com o mouse.
    private static func aviso(_ q: Quadro, _ m: Morador, _ t: Double, _ escolhido: Bool) {
        let n = Int(t / 0.16), alto = m.vaga.map { m.parado ? $0.tipo.altura : 0 } ?? 0, topo = 31 - alto - 16
        if m.ficha.situacao == .esperando {
            let y = topo - 10 - (n % 4 < 2 ? 1 : 0)
            q.r(-5, y - 1, 10, 10, 0x14141b); q.r(-4, y, 8, 8, 0xf6cf6b); q.r(-1, y + 8, 2, 2, 0xf6cf6b); q.r(-1, y + 1, 2, 4, 0x14141b); q.r(-1, y + 6, 2, 1, 0x14141b)
        } else if m.ocupado, m.parado {
            for i in 0..<3 { q.r(-5 + i * 4, topo - 3, 2, 2, i <= n / 2 % 4 - 1 ? 0xe8794f : 0x4a4e5e) }
        }
        guard escolhido else { return }
        let y = topo - (m.ficha.situacao == .esperando ? 16 : m.ocupado ? 9 : 5) - (n / 2 % 2)
        q.r(-4, y - 1, 9, 2, 0x14141b); q.r(-3, y - 1, 7, 1, 0xf6cf6b); q.r(-2, y, 5, 1, 0xf6cf6b); q.r(-1, y + 1, 3, 1, 0xf6cf6b); q[0, y + 2] = 0xf6cf6b
    }

    // MARK: ritmos

    /// Vai de 0 a 1 a cada golpe no saco de pancada.
    private static func soco(_ t: Double) -> Double { (t / 0.75).truncatingRemainder(dividingBy: 1) }
    private static func levantado(_ t: Double) -> Bool { t.truncatingRemainder(dividingBy: 2.4) < 1.2 }
    private static func pulo(_ t: Double) -> Int { cos(t * 2 * .pi / 0.62) < -0.2 ? 3 : cos(t * 2 * .pi / 0.62) < 0.3 ? 1 : 0 }
    private static let ida = 0.75
    /// Verdadeiro perto da hora de rebater a bolinha.
    private static func raquete(_ t: Double, esquerda: Bool) -> Bool {
        let u = (t / (ida * 2)).truncatingRemainder(dividingBy: 1), d = abs(u - (esquerda ? 0 : 0.5))
        return min(d, 1 - d) < 0.09
    }

    // MARK: efeitos

    private static func notas(_ q: Quadro, _ x: Int, _ y: Int, _ t: Double, _ cor: Tinta) {
        for i in 0..<2 {
            let u = (t * 0.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1), px = x + i * 6 + Int((sin(u * 8) * 2).rounded()), py = y - Int(u * Double(y - 4))
            guard u < 0.9 else { continue }
            q.r(px + 1, py - 4, 1, 4, cor); q.r(px, py - 1, 2, 2, cor); q[px + 2, py - 4] = cor; q[px + 2, py - 3] = cor
        }
    }
    private static func fumaca(_ q: Quadro, _ x: Int, _ y: Int, _ t: Double, _ cor: Tinta) {
        for i in 0..<4 {
            let u = (t * 0.45 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1), l = 1 + Int(u * 3)
            if u < 0.9 { q.r(x + Int((sin(u * 6 + Double(i)) * 3).rounded()), y - Int(u * 13), l, l, brilho(cor, 1 - u * 0.55)) }
        }
    }
    private static func confete(_ q: Quadro, _ n: Int) {
        let cores: [Tinta] = [0xff4f6d, 0xf6cf6b, 0x58e08a, 0x5fc7e8, 0xb79bff]
        for i in 0..<12 { q.r(-13 + acaso(i, 5) % 26, 2 + (n + acaso(i, 9)) % 20, 1, 1 + i % 2, cores[i % 5]) }
    }
    private static func conversa(_ q: Quadro, _ n: Int, vez: Bool) {
        guard vez else { return }
        q.r(-6, 5, 12, 6, 0xf4f0e6); q.r(-5, 4, 10, 8, 0xf4f0e6); q.r(-1, 12, 2, 1, 0xf4f0e6)
        for i in 0..<3 where i <= n / 3 % 4 { q.r(-4 + i * 3, 7, 2, 2, 0x4a4e5e) }
    }

    // MARK: objetos

    private static func letreiro(_ q: Quadro, _ n: Int, _ festa: Festa?, _ dia: Date) {
        em(q, 0, terraco) {
            let aceso = n % 47 != 0 && n % 47 != 2
            // Numa festa, o letreiro reveza o nome da Trupe com o da festa.
            let nome = festa.map { n / 25 % 2 == 0 ? $0.letreiro(dia) : "TRUPE" } ?? "TRUPE"
            q.letras(nome, 153 - nome.count * 3, -7, 1, aceso ? nome == "TRUPE" ? 0xff9266 : festa?.cores[0] ?? 0xff9266 : 0x7a4030)
            let cores: [Tinta] = festa?.cores ?? [0xf6cf6b, 0xff7a8a, 0x7fd8f5, 0x8fe3a5]
            for (de, ate) in [(2, 140), (166, 304)] {
                for i in 0...((ate - de) / 3) {
                    let u = Double(i * 3) / Double(ate - de), y = 4 + Int((u * (1 - u) * 26).rounded())
                    q[de + i * 3, y] = 0x4d5263
                    if i % 4 == 2 { let c = cores[i / 4 % cores.count]; q.r(de + i * 3, y + 1, 2, 2, (n / 4 + i / 4) % 3 == 0 ? brilho(c, 0.45) : c) }
                }
            }
        }
    }
    private static func monitor(_ q: Quadro, _ t: Double, _ m: Morador?) {
        // A tela fica à direita de quem senta: 9 x 6 pixels.
        guard let m, m.ocupado else { q[15, 22] = 0x7a2a22; return }
        if m.ficha.situacao == .esperando {
            q.r(8, 17, 9, 6, Int(t / 0.32) % 2 == 0 ? 0xf6cf6b : 0x8a6a1c); q.r(12, 18, 1, 2, 0x14141b); q[12, 21] = 0x14141b
            return
        }
        q.r(8, 17, 9, 6, 0x101a2c)
        let linha = Int(t / 0.35)
        for j in 0..<3 {
            let s = acaso(linha + j, 11), x = 9 + s % 3
            q.r(x, 17 + j * 2, 2 + s / 3 % 3, 1, [0xe8794f, 0x63e08a, 0x7fd8f5, 0xb79bff][s / 7 % 4]); if s % 2 == 0 { q[min(x + 5, 16), 17 + j * 2] = 0xf4f0e6 }
        }
    }
    private static func fogo(_ q: Quadro, _ n: Int) {
        q.r(93, 27, 10, 3, 0x59301a); q.r(94, 26, 3, 1, 0x7a4526); q.r(99, 26, 3, 1, 0x7a4526)
        for i in 0..<10 {
            let h = 2 + acaso(i, n / 2) % 4 + (i > 2 && i < 7 ? 2 : 0)
            q.r(93 + i, 28 - h, 1, h, 0xe8553c); q.r(93 + i, 29 - h, 1, max(h - 2, 0), 0xff9a3c); if h > 4 { q.r(93 + i, 28 - h + 3, 1, h - 3, 0xffd97a) }
        }
        q.luz(80, 14, 36, 17, 0xff8a3c, 0.07 + Double(acaso(n / 2, 4) % 4) * 0.012)
    }
    private static func televisao(_ q: Quadro, _ t: Double, _ jogadores: Int) {
        guard jogadores > 0 else {
            // Descanso de tela: o quadradinho que bate nas bordas.
            let i = Int(t * 7), x = i % 38, y = i % 18
            q.r(5, 10, 24, 13, 0x0f1220); q.r(5 + (x < 19 ? x : 38 - x), 10 + (y < 9 ? y : 18 - y), 5, 4, [0xe8794f, 0x5fc7e8, 0x58c26d, 0xb79bff][i / 19 % 4])
            return
        }
        q.r(5, 10, 24, 13, 0x4aa3e0); q.r(5, 20, 24, 3, 0x57bd6c); q.r(5, 20, 24, 1, 0x8fe08a)
        let anda = Int(t * 14)
        for i in 0..<3 { let x = 5 + (i * 11 + 40 - anda / 4 % 33 + 33) % 33; if x < 26 { q.r(x, 12 + i % 2 * 2, 3, 1, 0xffffff) } }
        for i in 0..<6 { q[5 + (i * 4 + 24 - anda % 24) % 24, 21] = 0x3f9a55 }
        let cano = 28 - anda % 30
        if cano >= 5 { q.r(cano, 17, min(3, 29 - cano), 3, 0x2f8f57) }
        for j in 0..<jogadores {
            let x = 9 + j * 4, perto = Double(cano - x), alto = perto > -4 && perto < 7 ? Int(arco(7 - perto, 0, 11, 6)) : 0
            q.r(x, 17 - alto, 3, 3, j == 0 ? 0xe8794f : 0x3f3fd1); q[x + 2, 18 - alto] = 0x14141b
        }
        q.r(6, 11, 1 + anda / 30 % 9, 1, 0xf6cf6b)
        q.luz(3, 25, 40, 6, 0x4aa3e0, 0.12)
    }
    private static func fliperamas(_ q: Quadro, _ t: Double, _ ocupantes: [Int: Morador]) {
        let n = Int(t / 0.16)
        for (i, v) in vagas.filter({ $0.tipo == .fliperama }).enumerated() {
            let x = i == 0 ? 94 : 126, jogando = ocupantes[v.id].map { !$0.ocupado } ?? false
            guard jogando else {
                if n % 10 < 6 { q.letrinhas("GO", x + 1, 14, i == 0 ? 0xf6cf6b : 0x7fd8f5) }
                continue
            }
            if i == 0 {
                let d = n / 3 % 4, dx = d < 3 ? d : 1
                for a in 0..<3 { q.r(x + dx + a * 3, 14, 2, 1, 0x63e08a); q[x + dx + a * 3, 15] = 0x63e08a; q[x + dx + a * 3 + 1, 16] = 0xff7a8a }
                let nave = x + 1 + abs(n / 2 % 12 - 6); q.r(nave, 20, 3, 1, 0xf4f0e6); q[nave + 1, 19] = 0xf4f0e6; q[nave + 1, 18 - n % 3] = 0xf6cf6b
            } else {
                let c = n / 2 % 18, px = c < 9 ? c : 17 - c, y = c < 9 ? 15 : 18
                for k in 0..<5 { q[x + k * 2, 16] = 0x8a8fa5; q[x + k * 2, 19] = 0x8a8fa5 }
                q.r(x + px, y, 2, 3, 0xf6cf6b); if n % 2 == 0 { q[x + px + (c < 9 ? 1 : 0), y + 1] = 0x08080c }
                q.r(x + (px + 5) % 9, 13, 2, 2, 0xff7a8a)
            }
        }
    }
    private static func bolas(_ q: Quadro, _ t: Double, _ sinuca: Int, _ pingue: Int) {
        // Sinuca: a branca bate de um lado e depois do outro.
        for (x, y, c) in [(30, 22, 0xf2c14e), (42, 24, 0xc9414f), (46, 22, 0x3f6fd1), (35, 24, 0x14141b)] { q.r(x, y, 2, 1, Tinta(c)); q[x, y - 1] = brilho(Tinta(c), 1.3) }
        var branca = (24.0, 23.0)
        if sinuca > 0 {
            let c = t.truncatingRemainder(dividingBy: 8), caminho = [(24.0, 23.0), (50.0, 22.0), (48.0, 24.0), (22.0, 22.0), (24.0, 23.0)]
            let trecho = c < 1 ? (0, 0.0) : c < 1.7 ? (0, (c - 1) / 0.7) : c < 2.3 ? (1, (c - 1.7) / 0.6) : c < 5 ? (2, 0) : c < 5.7 ? (2, (c - 5) / 0.7) : c < 6.3 ? (3, (c - 5.7) / 0.6) : (4, 0)
            let a = caminho[trecho.0], b = caminho[min(trecho.0 + 1, 4)], u = 1 - (1 - trecho.1) * (1 - trecho.1)
            branca = (a.0 + (b.0 - a.0) * u, a.1 + (b.1 - a.1) * u)
        }
        q.r(Int(branca.0.rounded()), Int(branca.1.rounded()), 2, 1, 0xffffff); q[Int(branca.0.rounded()), Int(branca.1.rounded()) - 1] = 0xffffff
        guard pingue > 1 else { return }
        let u = (t / ida).truncatingRemainder(dividingBy: 2), s = u < 1 ? u : u - 1, x = u < 1 ? 90 + s * 27 : 117 - s * 27
        let y = s < 0.7 ? 19 + 3 * (s / 0.7) - 20 * (s / 0.7) * (1 - s / 0.7) : 22 - 4 * (s - 0.7) / 0.3
        q.r(Int(x.rounded()), Int(y.rounded()), 2, 2, 0xffffff)
    }
    private static func saco(_ q: Quadro, _ t: Double, _ apanha: Bool) {
        let t = t + Double(vagas.first { $0.tipo == .boxe }?.id ?? 0) * 0.37
        let d = apanha ? Int((max(0, 1 - soco(t) * 1.6) * 3 * cos(soco(t) * 9)).rounded()) : 0
        for j in 2..<9 { q[101 + d * j / 14, j] = 0x9aa2b5 }
        q.r(98 + d / 2, 9, 7, 1, 0x7a2a22); q.r(97 + d, 10, 9, 14, 0xc9414f); q.r(97 + d, 10, 2, 14, 0xe0697a); q.r(97 + d, 15, 9, 1, 0x7a2a22); q.r(98 + d, 24, 7, 1, 0x7a2a22)
    }
    private static func porta(_ q: Quadro, _ andar: Int, _ aberta: Double) {
        let l = Int((8 * (1 - aberta)).rounded())
        for (x, w) in [(-8, l), (8 - l, l)] where w > 0 { q.r(x, 13, w, 18, 0x6b7187); q.r(x, 13, w, 1, 0x9aa1b5); q.r(x, 30, w, 1, 0x565c70) }
        if l > 0 { q.r(-9 + l, 13, 1, 18, 0x4d5263); q.r(8 - l, 13, 1, 18, 0x4d5263) }
        guard andar < terraco else { return }
        q.letrinhas(andar == 0 ? "T" : String(andar), -1, 4, aberta > 0 ? 0xffb347 : 0x8a4a35)
    }
}
