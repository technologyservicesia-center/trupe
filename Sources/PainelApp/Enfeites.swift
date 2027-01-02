import SwiftUI

extension Quadro {
    /// Desenho em letras, com as cores das roupas dos personagens. `#` recebe a cor pedida.
    @MainActor func desenho(_ linhas: [String], _ x: Int, _ y: Int, _ cor: Tinta = 0xf4f0e6, espelho: Bool = false) {
        for (j, l) in linhas.enumerated() {
            let n = l.count
            for (i, c) in l.enumerated() where c != "." { self[x + (espelho ? n - 1 - i : i), y + j] = c == "#" ? cor : Enfeites.tinta(c) }
        }
    }
}

/// Os enfeites de cada festa: o que cai do céu, o que passa voando, a rua, as salas e o letreiro.
@MainActor enum Enfeites {
    private static var tintas: [Character: Tinta] = [:]
    static func tinta(_ c: Character) -> Tinta { if let t = tintas[c] { return t }; let t = c == "o" ? 0xFF14_141B : Fantasia.cor(c).tinta; tintas[c] = t; return t }

    // MARK: no ar

    private static let coracao = [".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."]
    private static let coracaozinho = ["#.#", "###", ".#."], florzinha = [".#.", "#Y#", ".#."]
    private static let morcego = [["#.......#", "##..#..##", ".#######.", "...###...", "....#...."], ["....#....", "..#####..", "####.####", "##.....##", "#.......#"]]
    private static let bexiga = [".###.", "#W###", "#####", "#####", ".###.", "..#.."]
    private static let gravata = [".###.", "..#..", ".###.", ".###.", "..#.."]
    private static let ovo = [".##.", "#WW#", "####", "WWWW", ".##."]

    /// O que cai ou sobe por toda a tela. `forca` vai de 0 (nada) a 1.
    static func ar(_ q: Quadro, _ f: Festa, _ t: Double, forca: Double = 1) {
        func quantos(_ area: Int) -> Int { Int(Double(q.l * q.a / area) * min(max(forca, 0), 1)) }
        /// Um lugar que anda sozinho: volta ao começo depois de atravessar a tela.
        func lugar(_ i: Int, _ v: Double, _ balanco: Double, sobe: Bool = false) -> (Int, Int) {
            let alto = Double(q.a + 16), anda = (t * v * (0.7 + Double(acaso(i, 3) % 60) / 100) + Double(acaso(i, 4) % 1000) / 1000 * alto).truncatingRemainder(dividingBy: alto)
            return (acaso(i, 5) % max(q.l, 1) + Int((sin(t * 1.3 + Double(i)) * balanco).rounded()), Int(sobe ? Double(q.a) - anda : anda - 8))
        }
        let cores = f.cores
        switch f {
        case .natal:
            for i in 0..<quantos(420) { let (x, y) = lugar(i, 13, 4); if i % 5 == 0 { q.r(x, y, 2, 2, 0xf4f8ff) } else { q[x, y] = i % 3 == 0 ? 0xf4f8ff : 0xb9c8e4 } }
        case .anoNovo, .carnaval, .independencia, .pais:
            // Papel picado, que gira enquanto cai.
            for i in 0..<quantos(f == .carnaval ? 420 : 700) { let (x, y) = lugar(i, 22, 3), vira = (Int(t * 6) + i) % 3; q.r(x, y, vira == 0 ? 1 : 2, vira == 1 ? 1 : 2, cores[i % cores.count]) }
            if f == .carnaval { for i in 0..<quantos(9000) { let (x, y) = lugar(i + 700, 16, 6); for k in 0..<14 { q[x + Int((sin(Double(k) * 0.9 + t * 3) * 2).rounded()), y + k] = cores[i % cores.count] } } }
            if f == .pais { for i in 0..<quantos(9000) { let (x, y) = lugar(i + 300, 15, 5); q.desenho(gravata, x, y, cores[0]) } }
        case .mulher, .maes:
            for i in 0..<quantos(1100) { let (x, y) = lugar(i, 11, 7), c = cores[i % cores.count]; q.r(x, y, 2, 1, c); q[x + (Int(t * 2) + i) % 2, y + 1] = brilho(c, 0.8) }
            for i in 0..<quantos(6500) { let (x, y) = lugar(i + 400, 9, 6); q.desenho(f == .maes && i % 2 == 0 ? coracaozinho : florzinha, x, y, cores[i % cores.count]) }
        case .namorados:
            for i in 0..<quantos(2600) { let (x, y) = lugar(i, 12, 5, sobe: true); q.desenho(i % 4 == 0 ? coracao : coracaozinho, x, y, cores[i % cores.count]) }
        case .pascoa:
            for i in 0..<quantos(1300) { let (x, y) = lugar(i, 11, 6); q.r(x, y, 2, 1, cores[i % cores.count]) }
            for i in 0..<quantos(6500) { let (x, y) = lugar(i + 90, 12, 4); q.desenho(ovo, x, y, cores[i % cores.count]) }
        case .junina:
            // Faíscas da fogueira.
            for i in 0..<quantos(900) { let (x, y) = lugar(i, 17, 5, sobe: true); if (Int(t * 7) + i) % 4 != 0 { q[x, y] = [0xff8a3c, 0xffd97a, 0xe8553c][i % 3] } }
        case .criancas:
            for i in 0..<quantos(5200) { let (x, y) = lugar(i, 14, 5, sobe: true); for k in 0..<7 { q[x + 2 + (k / 2 + Int(t * 3)) % 2, y + 6 + k] = 0x9aa2b5 }; q.desenho(bexiga, x, y, cores[i % cores.count]) }
        case .halloween:
            for i in 0..<max(quantos(7000), forca > 0.5 ? 3 : 0) {
                let v = 17.0 + Double(i * 5 % 14), x = Int((t * v + Double(acaso(i, 6))).truncatingRemainder(dividingBy: Double(q.l + 30))) - 15
                q.desenho(morcego[(Int(t * 7) + i) % 2], i % 2 == 0 ? x : q.l - x, Int(Double(acaso(i, 7) % max(q.a * 3 / 5, 1)) + sin(t * 2 + Double(i)) * 6), 0x7b5fb8)
            }
        }
    }

    /// No fundo claro, o branco da neve e do papel sumiria: escurece só o que é quase branco.
    static func noClaro(_ q: Quadro) {
        for y in 0..<q.a { for x in 0..<q.l { let c = q[x, y]; if c != 0, (c >> 16 & 255) + (c >> 8 & 255) * 2 + (c & 255) > 760 { q[x, y] = mistura(c, 0x6f86b8, 0.5) } } }
    }

    // MARK: o céu do World

    private static let rena = [".......M.M.", "........MM.", ".......MMMR", "M.MMMMMMM..", ".MMMMMMMM..", "..M.M..M.M.", ".M...M..M.."]
    private static let treno = ["......RR........", ".....RRRRW......", ".....WWWWW......", "....WSSoS.......", "....WWWWW.......", "M..RRRRRRR....R.", "MM.RRRRRRR...RR.", "RRRRRRRRRRRRRRR.", ".RYYYYYYYYYYRR..", "..RRRRRRRRRRR...", ".Y...Y....Y...Y.", "YYYYYYYYYYYYYYY."]
    private static let bruxa = [".......PP.......", "......PPP.......", "....PPPPPPP.....", "......VVV.......", "......VVoV......", ".....PPPV.......", "....PPPPPP......", "Y...PPPPP.......", "YYYMMMMMMMMMMMMM", "YYY..PP.........", "Y...PP.........."]
    private static let aviao = ["#.....#....", "##....##...", "##########.", ".######CC##", "......##..."]

    /// Atrás do prédio. `chao` é a linha da calçada; `alto`, quanto a câmera ainda está acima.
    static func ceu(_ q: Quadro, _ f: Festa, _ t: Double, chao: Int, topo: Int, alto: Int) {
        /// De um lado ao outro, de tempos em tempos. Nulo enquanto não passa.
        func passagem(_ cada: Double, _ v: Double, _ largo: Int) -> Int? { let x = Int(t.truncatingRemainder(dividingBy: max(cada, Double(q.l + largo * 2) / v + 2)) * v) - largo; return x > q.l + largo ? nil : x }
        let faixa = max(topo + Predio.piso(Predio.terraco) - 34, 12)
        switch f {
        case .anoNovo: fogos(q, t, chao: chao + alto, faixa: faixa, alto: alto, quantos: 5, f.cores + [0xff5f7a, 0x5fc7e8, 0x8fe3a5, 0xb79bff])
        case .junina: fogos(q, t, chao: chao + alto, faixa: faixa, alto: alto, quantos: 2, f.cores)
        case .independencia:
            fogos(q, t, chao: chao + alto, faixa: faixa, alto: alto, quantos: 1, f.cores)
            // A esquadrilha passa e a fumaça colorida fica um pouco para trás.
            if let x = passagem(9, 58, 110) {
                for i in 0..<4 {
                    let ax = x - abs(i - 1) * 12 - (i == 3 ? 6 : 0), y = faixa / 3 + 6 + i * 8 + alto, c: Tinta = [0x2fae5a, 0xf6d43c, 0x3a6fe0, 0xf4f0e6][i]
                    for k in 0..<90 where k < 50 || (k + i) % 3 != 0 { q.r(ax - k, y + 2 + (k > 40 ? acaso(k, i) % 3 - 1 : 0), 1, k > 20 ? 2 : 1, mistura(c, 0x1a2046, Double(k) / 110)) }
                    q.desenho(aviao, ax, y, 0xd9dde6)
                }
            }
        case .natal:
            if let x = passagem(16, 34, 70) {
                let base = Double(faixa) * 0.45 + Double(alto)
                func y(_ x: Int) -> Int { Int((base + sin(Double(x) / 26) * 6).rounded()) }
                for k in 0..<26 where (k + Int(t * 9)) % 3 != 0 { q[x - 3 - k * 2, y(x - k * 2) + 8 + acaso(k, Int(t * 6)) % 5] = mistura(0xffe08a, 0x1a2046, Double(k) / 30) }
                for i in stride(from: 0, to: 39, by: 2) { q[x + 14 + i, y(x + 14 + i) + 6] = 0x8a5b39 }
                for i in 0..<3 { let rx = x + 18 + i * 13; q.desenho(rena, rx, y(rx) + 2 - (Int(t * 6) + i) % 2) }
                q.desenho(treno, x, y(x))
            }
        case .halloween:
            if let x = passagem(13, 30, 24) { q.desenho(bruxa, x, Int(Double(faixa) * 0.4 + sin(t * 1.7) * 6) + alto) }
        case .criancas:
            // Pipas presas por uma linha a quem está lá embaixo.
            for i in 0..<4 {
                let x = q.l * (i * 2 + 1) / 8 + Int(sin(t * 0.9 + Double(i) * 1.7) * 9), y = faixa / 3 + acaso(i, 31) % max(faixa / 2, 1) + Int(cos(t * 1.2 + Double(i)) * 4) + alto, c = f.cores[i % f.cores.count]
                for k in 0..<40 { q[x + k / 3, y + 9 + k] = 0x565c73 }
                for j in -5...5 { let m = 5 - abs(j); q.r(x - m, y + j, m * 2 + 1, 1, j < 0 ? c : brilho(c, 0.72)) }; q.r(x, y - 5, 1, 11, 0xf4f0e6); q.r(x - 5, y, 11, 1, 0xf4f0e6)
                for k in 0..<6 { let s = Int((sin(t * 5 + Double(k)) * 2).rounded()); q.r(x - 6 - k * 2 + s, y + 6 + k * 2, 2, 1, f.cores[(i + k) % f.cores.count]) }
            }
        case .carnaval, .mulher, .maes, .namorados, .pascoa, .pais: break
        }
    }
    /// Foguetes que sobem, estouram e se apagam caindo.
    private static func fogos(_ q: Quadro, _ t: Double, chao: Int, faixa: Int, alto: Int, quantos: Int, _ cores: [Tinta]) {
        for k in 0..<quantos {
            let cada = 2.7 + Double(k) * 0.37, u = t + Double(k) * 1.13, n = Int(u / cada), s = u - Double(n) * cada
            let x = q.l / 12 + acaso(n, k + 40) % max(q.l * 5 / 6, 1), y = 8 + acaso(n, k + 50) % max(faixa, 1) + alto, cor = cores[acaso(n, k + 60) % cores.count], outra = cores[acaso(n, k + 70) % cores.count]
            if s < 0.8 {
                let sobe = 1 - (1 - s / 0.8) * (1 - s / 0.8), fy = chao - Int(Double(chao - y) * sobe)
                for r in 0..<7 where r < 3 || (r + Int(t * 20)) % 2 == 0 { q[x, fy + r] = mistura(0xffe9b0, 0x1a2046, Double(r) / 7) }
                continue
            }
            let v = (s - 0.8) / 1.5; guard v < 1 else { continue }
            let abre = 1 - pow(1 - v, 3), raio = 15.0 + Double(acaso(n, k) % 9)
            if v < 0.06 { q.disco(x, y, 4, 0xffffff) }
            for (anel, c) in [(1.0, cor), (0.55, outra)] {
                for a in 0..<20 {
                    let g = Double(a) / 20 * 2 * .pi + anel, r = raio * abre * anel
                    for rastro in 0..<3 {
                        let rr = r - Double(rastro) * 1.6; guard rr > 0, v < 0.7 || (a + Int(t * 16)) % 3 != 0 else { continue }
                        let px = x + Int((cos(g) * rr).rounded()), py = y + Int((sin(g) * rr + v * v * 7).rounded())
                        if q[px, py] != 0 { q[px, py] = mistura(c, q[px, py], min(v * v + Double(rastro) * 0.25, 1)) }
                    }
                }
            }
        }
    }

    // MARK: a rua, dos dois lados do prédio

    private static let boneco = ["...oooo....", "...oooo....", "..oooooo...", "...WWWW....", "...oWoW....", "...WWYYY...", "..RRRRRR...", ".M.WWRW.M..", "..MWWRWM...", "..WWoWWW...", ".WWWWWWWW..", ".WWWoWWWW..", ".WWWWWWWW..", "..WWWWWW..."]
    private static let coelho = ["..WW.WW..", "..WS.WS..", "..WW.WW..", "..WWWWW..", "..WoWoW..", "..WWSWW..", ".WWWWWWW.", "WWWWWWWW.", ".WWWWWWW.", ".WW...WW."]
    private static let abobora = ["......V......", ".....VV......", "..#########..", ".#Y#######Y#.", "##YY#####YY##", "##YYY###YYY##", "######Y######", "#Y#########Y#", "##YYYYYYYYY##", ".##Y#YYY#Y##.", "..#########.."]

    static func rua(_ q: Quadro, _ f: Festa, _ t: Double, esquerda: Int, direita: Int, chao: Int) {
        for (lado, x) in [(0, esquerda - 15), (1, direita + 14)] {
            switch f {
            case .natal: q.desenho(boneco, x - 5, chao - 14, espelho: lado == 1); presente(q, x + (lado == 0 ? -13 : 8), chao, 6, 0x3f7fe0, 0xf4f0e6)
            case .junina: fogueira(q, x, chao, t + Double(lado))
            case .halloween: q.desenho(abobora, x - 6, chao - 11, Int(t * 6) % 9 == 0 ? 0xd9701c : 0xff8a2a)
            case .pascoa:
                let pulo = abs(sin(t * 4 + Double(lado))), vai = Int(sin(t * 0.8 + Double(lado) * 2) * 9)
                q.desenho(coelho, x - 4 + vai, chao - 10 - Int(pulo * 5), espelho: cos(t * 0.8 + Double(lado) * 2) < 0)
                for i in 0..<3 { q.desenho(ovo, x - 12 + i * 10, chao - 5, f.cores[(i + lado) % 4]) }
            default:
                for i in 0..<3 {
                    let bx = x - 7 + i * 6 + Int((sin(t * 1.6 + Double(i + lado)) * 1.4).rounded()), by = chao - 27 - (i == 1 ? 5 : 0)
                    for k in 0..<(chao - by - 6) { q[bx + 2 + (x - bx) * k / max(chao - by - 6, 1), by + 6 + k] = 0x9aa2b5 }
                    q.desenho([.namorados, .maes].contains(f) ? coracao : bexiga, bx, by, f.cores[i % f.cores.count])
                }
            }
        }
    }
    private static func fogueira(_ q: Quadro, _ x: Int, _ chao: Int, _ t: Double) {
        for i in 0..<4 { q.r(x - 7 + (i % 2) * 2, chao - 2 - i * 2, 14 - (i % 2) * 4, 2, i % 2 == 0 ? 0x7a4526 : 0x59301a) }
        for i in 0..<11 { let h = 5 + acaso(i, Int(t * 9)) % 6 + (i > 2 && i < 8 ? 5 : 0), px = x - 5 + i; q.r(px, chao - 7 - h, 1, h, 0xe8553c); q.r(px, chao - 6 - h, 1, max(h - 4, 0), 0xff9a3c); if h > 8 { q.r(px, chao - 3 - h, 1, h - 6, 0xffd97a) } }
        for d in stride(from: 14, to: 4, by: -3) { q.luz(x - d, chao - 16, d * 2, 16, 0xff8a3c, 0.05) }
    }
    private static func presente(_ q: Quadro, _ x: Int, _ chao: Int, _ l: Int, _ cor: Tinta, _ fita: Tinta) {
        q.r(x, chao - l + 1, l, l - 1, cor); q.r(x, chao - l + 1, l, 1, brilho(cor, 1.3)); q.r(x + l / 2 - 1, chao - l + 1, 1, l - 1, fita); q[x + l / 2 - 2, chao - l] = fita; q[x + l / 2, chao - l] = fita
    }

    // MARK: dentro do prédio

    private static var casas: [Festa: Quadro] = [:]
    /// O prédio já com o que fica parado, pintado uma vez só.
    static func casa(_ f: Festa) -> Quadro {
        if let q = casas[f] { return q }
        let q = Quadro(Predio.largura, Predio.altura), fundo = Predio.desenhos.fundo; q.cobrir(fundo)
        for andar in 0..<Predio.terraco {
            let y = Predio.piso(andar) - 31
            for (x, l) in salas(andar) { cordao(q, f, x, y, l) { x, l in (x..<(x + l)).allSatisfy { x in (3...6).allSatisfy { ![0xFF14_141B, 0xFFE8_794F, 0xFF0B_0B10, 0xFF1C_2B26].contains(fundo[x, y + $0]) } } } }
        }
        q.ox = Predio.esq + 76; q.oy = Predio.piso(0) - 31; centro(q, f); q.ox = 0; q.oy = 0
        if f == .natal {
            // Neve no terraço, no letreiro e na casa do elevador.
            let y = Predio.piso(Predio.terraco)
            for i in 0..<Predio.largura where i < Predio.elevador - 11 || i > Predio.elevador + 11 { q.r(i, y - acaso(i / 3, 2) % 2, 1, 1 + acaso(i / 3, 2) % 2, 0xf4f8ff) }
            for i in 0..<38 { q.r(134 + i, y - 42 + (acaso(i / 2, 9) % 2), 1, 2, 0xf4f8ff) }; q.r(141, y - 25, 24, 1, 0xf4f8ff)
            // Meias na lareira.
            for (i, c) in [0xd8424f, 0x3f9d68, 0xd8424f].enumerated() { let x = Predio.esq + 90 + i * 6, my = Predio.piso(4) - 31 + 12; q.r(x, my, 3, 1, 0xf4f0e6); q.r(x, my + 1, 2, 3, Tinta(c)); q.r(x, my + 4, 3, 1, Tinta(c)) }
        }
        casas[f] = q; return q
    }
    private static func salas(_ andar: Int) -> [(Int, Int)] { andar == 1 ? [(Predio.esq, 139), (Predio.dir, 72), (Predio.dir + 75, 64)] : [(Predio.esq, 139), (Predio.dir, 139)] }

    /// O enfeite pendurado no teto de cada sala. `livre` diz se ali não há uma placa, o letreiro, o relógio nem o placar.
    private static func cordao(_ q: Quadro, _ f: Festa, _ x: Int, _ y: Int, _ l: Int, livre: (Int, Int) -> Bool) {
        let c = f.cores
        func pendurar(_ passo: Int, _ largo: Int, _ d: (Int, Int, Tinta) -> Void) { for (n, i) in stride(from: 2, to: l - largo - 1, by: passo).enumerated() where livre(x + i, largo) { d(x + i, n, c[n % c.count]) } }
        switch f {
        case .natal:
            for i in 0..<l { let d = i % 16, cai = d < 3 ? d : d > 12 ? 15 - d : 2; q.r(x + i, y + cai / 2, 1, 2, acaso(i, y) % 3 == 0 ? 0x3fa85f : 0x23713e) }
            pendurar(16, 7) { px, n, _ in q.r(px + 5, y + 3, 2, 2, n % 2 == 0 ? 0xe03a45 : 0xf6cf6b); q[px + 5, y + 3] = 0xffffff }
        case .junina, .independencia:
            q.r(x, y, l, 1, 0xc9b98a)
            pendurar(7, 5) { px, _, cor in q.r(px, y + 1, 5, 4, cor); q.r(px, y + 5, 1, 1, cor); q.r(px + 4, y + 5, 1, 1, cor); q.r(px + 1, y + 5, 1, 1, brilho(cor, 0.6)); q.r(px + 3, y + 5, 1, 1, brilho(cor, 0.6)) }
        case .pais, .criancas:
            q.r(x, y, l, 1, 0xf4f0e6)
            pendurar(7, 5) { px, _, cor in q.r(px, y + 1, 5, 1, cor); q.r(px, y + 2, 5, 1, cor); q.r(px + 1, y + 3, 3, 1, cor); q.r(px + 2, y + 4, 1, 1, cor) }
        case .carnaval:
            for (k, cor) in c.prefix(3).enumerated() { for i in 0..<l where livre(x + i, 1) || k == 0 { q[x + i, y + 1 + Int((sin(Double(i) * 0.33 + Double(k) * 2.1) * 1.4).rounded())] = cor } }
            pendurar(18, 3) { px, n, cor in for k in 0..<8 { q[px + [0, 1, 2, 1][(k + n) % 4], y + 2 + k] = cor } }
        case .anoNovo:
            for i in 0..<l { q[x + i, y] = i % 4 == 0 ? 0xfff6d0 : 0xb98a2e }
            pendurar(9, 3) { px, n, cor in let h = 2 + n % 3 * 2; q.r(px + 1, y + 1, 1, h, 0x8a8fa5); q[px + 1, y + h + 1] = cor; q.r(px, y + h + 2, 3, 1, cor); q[px + 1, y + h + 3] = cor }
        case .pascoa: q.r(x, y, l, 1, 0x8fcf8f); pendurar(10, 4) { px, n, cor in q.r(px + 1, y + 1, 1, 1 + n % 2, 0x8fcf8f); q.desenho(ovo, px, y + 2 + n % 2, cor) }
        case .namorados, .maes: q.r(x, y, l, 1, 0xffc9dc); pendurar(10, 3) { px, n, cor in q.r(px + 1, y + 1, 1, 1 + n % 2 * 2, 0xffc9dc); q.desenho(coracaozinho, px, y + 2 + n % 2 * 2, cor) }
        case .mulher: for i in 0..<l { q.r(x + i, y + (i / 4) % 2, 1, 1, i % 5 == 0 ? 0x57bd6c : 0x3f9a55) }; pendurar(9, 3) { px, n, cor in q.desenho(florzinha, px, y + 1 + n % 2, cor) }
        case .halloween:
            q.r(x, y, l, 1, 0x59301a)
            pendurar(12, 5) { px, n, _ in q.r(px + 2, y + 1, 1, 1, 0x57bd6c); q.r(px, y + 2, 5, 3, n % 2 == 0 ? 0xff8a2a : 0x9f5fe8); q[px + 1, y + 3] = 0x14141c; q[px + 3, y + 3] = 0x14141c }
            // Teia no canto.
            for k in 0..<9 { q[x + k, y + 9 - k] = 0x8a8fa5; q[x + k / 2, y + k] = 0x6d7589; if k < 6 { q[x + k, y + 5 - k] = 0x8a8fa5 } }
        }
    }

    /// O enfeite grande da recepção: cabe em 24 por 21, com o chão na linha 31.
    private static func centro(_ q: Quadro, _ f: Festa) {
        switch f {
        case .natal:
            q.r(10, 27, 3, 4, 0x7a4526)
            for k in 0..<3 { for r in 0..<6 { let m = 1 + k * 2 + r; q.r(11 - m, 11 + k * 5 + r, m * 2 + 1, 1, r == 5 ? 0x1c5a33 : r % 2 == 0 ? 0x2f8f4e : 0x277a42) } }
            q.r(11, 8, 1, 3, 0xffe08a); q.r(10, 9, 3, 1, 0xffe08a)
            presente(q, 0, 31, 7, 0xd8424f, 0xf6cf6b); presente(q, 17, 31, 6, 0x3f7fe0, 0xf4f0e6)
        case .anoNovo:
            // Balões com o ano e o balde com a garrafa.
            for (i, h) in [(0, 8), (1, 6)] { for k in 0..<h { q[5 + i * 10 + k / 4, 22 + k] = 0x8a8fa5 } }
            q.r(14, 24, 9, 7, 0xc9d3e6); q.r(14, 24, 9, 1, 0xffffff); q.r(17, 18, 3, 6, 0x2f7f4c); q.r(17, 17, 3, 2, 0xf6cf6b)
        case .carnaval:
            q.r(3, 18, 18, 12, 0xd8424f); q.r(3, 18, 18, 2, 0xf4f0e6); q.r(3, 28, 18, 2, 0xf4f0e6); for i in 0..<18 { q[3 + i, 21 + abs(i % 6 - 3)] = 0xf6cf6b; q[3 + i, 26 - abs(i % 6 - 3)] = 0xf6cf6b }; q.r(5, 30, 2, 1, 0x14141c); q.r(17, 30, 2, 1, 0x14141c)
            q.r(8, 15, 1, 3, 0xc08a5c); q.r(15, 14, 1, 4, 0xc08a5c); q.r(7, 14, 3, 2, 0xf4f0e6); q.r(14, 13, 3, 2, 0xf4f0e6)
        case .mulher, .maes:
            q.r(8, 24, 8, 7, 0x5f8fd0); q.r(7, 23, 10, 1, 0x8fb8ea)
            for (i, x, y) in [(0, 5, 14), (1, 11, 11), (2, 17, 14), (1, 8, 17), (0, 15, 18)] { for k in 0..<(23 - y) { q[x + (11 - x) * k / max(23 - y, 1), y + k] = 0x3f9a55 }; let c = f.cores[i]; q.r(x - 1, y - 2, 3, 5, c); q.r(x - 2, y - 1, 5, 3, c); q.r(x, y, 1, 1, 0xf6cf6b) }
        case .pascoa:
            for j in 0..<20 { let u = (Double(j) - 11.5) / (j < 12 ? 12.5 : 8.5), m = Int(((1 - u * u).squareRoot() * 8).rounded()); q.r(11 - m, 11 + j, m * 2 + 1, 1, f.cores[j / 4 % 4]); if j % 4 == 1 { for i in stride(from: 12 - m, to: 11 + m, by: 3) { q[i, 11 + j] = 0xffffff } } }
            q.r(8, 13, 3, 2, 0xe03a5f); q.r(13, 13, 3, 2, 0xe03a5f); q.r(11, 13, 2, 3, 0xff6f8f)
        case .namorados:
            for (j, l) in coracao.enumerated() { for (i, c) in l.enumerated() where c == "#" { q.r(1 + i * 3, 9 + j * 2, 3, 2, j == 0 ? 0xff5f7a : 0xe03250) } }
            q.r(5, 11, 3, 2, 0xffb3c4); q.r(4, 25, 16, 6, 0x7a2a3a); q.r(4, 25, 16, 1, 0xf6cf6b); for i in 0..<5 { q.r(5 + i * 3, 23, 2, 2, i % 2 == 0 ? 0x59301a : 0xf4f0e6) }
        case .junina:
            for i in 0..<6 { q.r(i * 4, 10, 4, 5, i % 2 == 0 ? 0xe84a4f : 0xf4f0e6); q.r(i * 4 + 1, 15, 2, 1, i % 2 == 0 ? 0xe84a4f : 0xf4f0e6) }
            q.r(1, 15, 1, 16, 0x8a5b39); q.r(22, 15, 1, 16, 0x8a5b39); q.r(1, 24, 22, 2, 0xc08a5c); q.r(2, 26, 20, 5, 0x7a4526)
            for i in 0..<3 { q.r(4 + i * 3, 19, 2, 5, 0xf6cf6b); q.r(4 + i * 3, 22, 1, 2, 0x57bd6c) }; q.r(15, 20, 5, 4, 0xe84a4f); for i in 0..<5 { q[15 + i, 19 - i % 2] = 0xffffff }
        case .pais:
            q.r(6, 12, 11, 7, 0xf6cf6b); q.r(8, 19, 7, 2, 0xf6cf6b); q.r(10, 21, 3, 3, 0xb98a2e); q.r(7, 24, 9, 2, 0xb98a2e); q.r(4, 13, 2, 4, 0xb98a2e); q.r(17, 13, 2, 4, 0xb98a2e); q.letrinhas("1", 10, 13, 0x7a4526)
            q.r(5, 26, 13, 5, 0x7a4526); q.r(5, 26, 13, 1, 0xa5663a)
        case .independencia:
            q.r(2, 9, 1, 22, 0xd9dde6); q.r(1, 8, 3, 1, 0xf6cf6b); q.r(3, 10, 20, 14, 0x2fae5a)
            for j in -5...5 { let m = (5 - abs(j)) * 8 / 5; q.r(13 - m, 17 + j, m * 2 + 1, 1, 0xf6d43c) }; q.disco(13, 17, 3, 0x2a4fb0); q.r(10, 16, 6, 1, 0xf4f0e6)
        case .criancas:
            for (x, y, c) in [(1, 25, 0xff5f5f), (8, 25, 0x4fc3f5), (4, 19, 0xffc93c)] { q.r(x, y, 6, 6, Tinta(c)); q.r(x, y, 6, 1, brilho(Tinta(c), 1.3)); q.r(x + 2, y + 2, 2, 2, 0xffffff) }
            q.disco(19, 26, 5, 0x63d471); q.r(14, 25, 10, 2, 0xf4f0e6); q.r(18, 21, 2, 10, 0xb98bff)
        case .halloween: q.desenho(abobora, 0, 20, 0xff8a2a); q.desenho(Array(abobora.prefix(2)) + ["..#######....", ".#Y##Y###....", ".#######.....", "..#YYY#......"], 11, 25, 0xe0701c)
        }
    }

    /// O que pisca e se mexe dentro do prédio.
    static func vivos(_ q: Quadro, _ f: Festa, _ t: Double, ano: Int) {
        let n = Int(t / 0.4), c = f.cores
        func recepcao(_ d: () -> Void) { let antes = (q.ox, q.oy); q.ox += Predio.esq + 76; q.oy += Predio.piso(0) - 31; d(); (q.ox, q.oy) = antes }
        switch f {
        case .natal:
            for andar in 0..<Predio.terraco { for (x, l) in salas(andar) { for i in stride(from: 1, to: l - 1, by: 4) where (i / 4 + n) % 3 != 0 { let d = i % 16; q[x + i, Predio.piso(andar) - 31 + (d < 3 ? d : d > 12 ? 15 - d : 2) / 2] = c[(i / 4) % c.count] } } }
            recepcao {
                for (i, p) in [(9, 14), (13, 15), (8, 19), (12, 20), (15, 21), (6, 25), (10, 25), (14, 26), (17, 25)].enumerated() { q.r(p.0, p.1, 1, 1, (i + n) % 3 == 0 ? 0xffffff : c[(i + n / 2) % c.count]) }
                if n % 3 == 0 { q[11, 7] = 0xffffff; q[9, 9] = 0xffffff; q[13, 9] = 0xffffff }
            }
        case .anoNovo:
            recepcao {
                for (i, d) in String(ano % 100).enumerated() { let x = i * 10, y = 10 + (Int(t * 1.6) + i) % 2; for (j, bits) in (Quadro.letras[d] ?? []).enumerated() { for k in 0..<3 where bits & (4 >> k) != 0 { q.r(x + k * 3, y + j * 2, 3, 2, j == 0 ? 0xfff0b8 : 0xf6cf6b); q.r(x + k * 3, y + j * 2 + 1, 3, 1, 0xe0a83a) } } }
                for i in 0..<4 { let u = (t * 0.8 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1); q[17 + i % 3, 17 - Int(u * 9)] = 0xffffff }
            }
        case .halloween: if n % 7 < 5 { recepcao { q.luz(-6, 14, 26, 17, 0xff8a2a, 0.10) } }
            // Um fantasma passeia pelo terraço.
            let x = Int(150 + sin(t * 0.35) * 118), y = Predio.piso(Predio.terraco) - 26 + Int(sin(t * 2) * 2)
            q.desenho(["..WWWWW..", ".WWWWWWW.", ".WoWWWoW.", ".WWWoWWW.", "WWWWWWWWW", ".WWWWWWW.", ".WWWWWWW.", ".WW.W.WW."], x, y)
        case .mulher, .maes, .namorados: if n % 5 == 0 { recepcao { q[4 + n % 17, 10 + n % 9] = 0xffffff } }
        default: break
        }
    }
}

/// Os enfeites por cima de uma tela, sem atrapalhar o clique.
struct EnfeitesNoAr: View {
    var ponto = 3.0
    @Environment(\.festa) private var festa
    @Environment(\.colorScheme) private var esquema
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    @Environment(\.controlActiveState) private var janela
    var body: some View {
        if let festa {
            GeometryReader { g in
                Compasso(cada: 1 / 15, parado: semMovimento || janela == .inactive) { agora in
                    let q = Quadro(Int((g.size.width / ponto).rounded(.up)), Int((g.size.height / ponto).rounded(.up)))
                    let _ = Enfeites.ar(q, festa, agora.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 36000), forca: 0.5)
                    let _ = esquema == .light ? Enfeites.noClaro(q) : ()
                    if let i = q.imagem() { Image(decorative: i, scale: 1).interpolation(.none).resizable().frame(width: Double(i.width) * ponto, height: Double(i.height) * ponto) }
                }
            }.clipped().allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
