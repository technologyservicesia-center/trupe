import SwiftUI

/// Uma historinha da abertura: cenário e atores desenhados a cada instante `t`, em segundos.
struct Historia: Identifiable, Sendable {
    let id: String
    let titulo: String
    let duracao: Double
    /// Instante em que cada legenda entra.
    let legendas: [(Double, String)]
    let cena: @Sendable (Palco, Double) -> Void

    func legenda(_ t: Double) -> String { legendas.last { $0.0 <= t }?.1 ?? "" }

    /// Sorteia sem repetir até todas passarem; ao recomeçar, nunca repete a que acabou de sair.
    static func proxima(restantes: [String], ultima: String?, todas: [String] = todas.map(\.id)) -> (id: String, restantes: [String]) {
        var fila = restantes.filter(todas.contains)
        if fila.isEmpty { fila = todas }
        let opcoes = fila.filter { $0 != ultima }
        let id = (opcoes.isEmpty ? fila : opcoes).randomElement() ?? todas[0]
        return (id, fila.filter { $0 != id })
    }
    static func sortear(_ d: UserDefaults = .standard) -> Historia {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["PAINEL_HISTORIA"], let h = todas.first(where: { $0.id == id }) { return h }
        #endif
        let r = proxima(restantes: d.stringArray(forKey: "historiasRestantes") ?? [], ultima: d.string(forKey: "historiaUltima"))
        d.set(r.restantes, forKey: "historiasRestantes"); d.set(r.id, forKey: "historiaUltima")
        return todas.first { $0.id == r.id } ?? todas[0]
    }

    static let todas: [Historia] = [tesouro, feitico, lua, ninja, duelo, biscoito, bolo, mar, coroa, danca, formula, patinhos]
}

/// Objetos de cena. Mesma paleta das fantasias.
enum Objeto {
    static let pato = ["...YY...", "..YYoY..", "..YYYYRR", "Y.YYYY..", "YYYYYYY.", ".YYYYYY.", "..YYYY.."]
    static let patinho = ["..YY.", "..YoR", "YYYY.", ".YYY."]
    static let bauFechado = [".MMMMMMMMMMMM.", "MMMMMMMMMMMMMM", "MMMMMMMMMMMMMM", "YYYYYYKKYYYYYY", "MMMMMMKKMMMMMM", "MMMMMMMMMMMMMM", "MMMMMMMMMMMMMM"]
    static let bauAberto = ["MMMMMMMMMMMMMM", "MooooooooooooM", "YYYYYYKKYYYYYY", "MMMMMMKKMMMMMM", "MMMMMMMMMMMMMM", "MMMMMMMMMMMMMM"]
    static let palmeira = ["...VVV...VVV...", ".VVVVVV.VVVVVV.", "VV...VVVVV...VV", "V...VVMMMVV...V", "...VV.MM..VV...", "...V..MM...V...", ".....MM........", ".....MM........", "....MM.........", "....MM.........", "....MM.........", "...MM..........", "...MM..........", "...MM.........."]
    static let pedra = ["....GGGG....", "..GGGGGGGG..", ".GGGGGGGKGG.", "GGGKGGGGGGGG", "GGGGGGGGGKKG", "GGKGGGGGGGGG"]
    static let galinha = ["..RR......", ".WWWW....W", ".WoWW...WW", "YWWWWWWWWW", ".RWWWWGGWW", "..WWWWWWW.", "...WWWWW..", "....Y.Y...", "...YY.YY.."]
    static let ovo = [".YY.", "YYWY", "YYYY", ".YY."]
    static let foguete = ["......R......", ".....RRR.....", "....WWWWW....", "...WWWWWWW...", "...WWCCCWW...", "...WWCCCWW...", "...WWWWWWW...", "...WWWWWWW...", "...WWWWWWW...", "..RWWWWWWWR..", ".RRWWWWWWWRR.", "RRRWWWWWWWRRR", "RR..KKKKK..RR"]
    static let alien = ["V......V", ".V....V.", ".VVVVVV.", "VVoVVoVV", "VVVVVVVV", ".VVooVV.", "..V..V.."]
    static let gatoDorme = ["..................", "..K..K............", "..KKKK...KKKKKK...", ".KKKKKK.KKKKKKKKK.", ".KGGKGGKKKKKKKKKKK", ".KKKSKKKKKKKKKKKKK", "..KKKKKKKKKKKKKKKK", "KKKKKKKKKKKKKKKKK."]
    static let gatoAcordado = ["..K..K............", "..KKKK...........K", ".KKKKKK...KKKKK..K", ".KYoKYo.KKKKKKKKKK", ".KKKSKKKKKKKKKKKK.", "..KKKKKKKKKKKKKK..", "...KK.KK...KK.KK..", "...KK.KK...KK.KK.."]
    static let cacto = ["....VVVV....", "....VVVV....", "VV..VVVV....", "VV..VVVV..VV", "VV..VVVV..VV", "VVVVVVVV..VV", ".VVVVVVVVVVV", "....VVVVVVV.", "....VVVV....", "....VVVV....", "....VVVV....", "....VVVV...."]
    static let flor = [".S.S.", "SSYSS", ".SSS."]
    static let biscoito = [".MMMM.", "MMKMMM", "MMMMKM", "MKMMMM", "MMMKMM", ".MMMM."]
    static let coracao = ["RR.RR", "RRRRR", ".RRR.", "..R.."]
    static let barco = ["M......................M", "MM....................MM", "MMMMMMMMMMMMMMMMMMMMMMMM", ".MMYMMMYMMMYMMMYMMMYMMM.", "..MMMMMMMMMMMMMMMMMMMM..", "...MMMMMMMMMMMMMMMMMM..."]
    static let monstro = ["...VVVVVVVV...", "..VVVVVVVVVV..", "..VWWVVVVWWV..", "..VWoVVVVoWV..", "..VVVVVVVVVV..", "..VVoVVVVoVV..", "..VVVooooVVV..", "...VVVVVVVV..."]
    static let arvore = ["....VVVVVVVV....", "..VVVVVVVVVVVV..", ".VVVVVVVVVVVVVV.", "VVVVVVVVVVVVVVVV", "VVVVVVVVVVVVVVVV", ".VVVVVVVVVVVVVV.", "...VVVVMMVVVV...", ".......MM.......", ".......MM.......", ".......MM.......", ".......MM.......", "......MMMM......"]
    static let passaro = ["..CCC.", ".CCoCY", "CCCCC.", ".CCC.."]
    static let ninho = ["M.MMMMMM.M", ".MMMMMMMM.", "..MMMMMM.."]
    static let frasco = ["..WW..", "..WW..", "..WW..", ".WccW.", "WccccW", "WccccW", "WWWWWW"]
    static let carro = ["......RRRRRRRR......", ".....RCCCRRCCCR.....", "....RCCCCRRCCCCR....", ".RRRRRRRRRRRRRRRRRR.", "RRRRRRRRRRRRRRRRRRYY", "RRRRRRRRRRRRRRRRRRRR", "..KKKK........KKKK..", "..KGGK........KGGK..", "...KK..........KK..."]
    static let quepe = ["..NNN.", ".NNYNN", "KKKKKK"]

    static let todos = [pato, patinho, bauFechado, bauAberto, palmeira, pedra, galinha, ovo, foguete, alien, gatoDorme, gatoAcordado, cacto, flor,
                        biscoito, coracao, barco, monstro, arvore, passaro, ninho, frasco, carro, quepe]
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
private let areia = rgb(0.45, 0.36, 0.20), areiaClara = rgb(0.72, 0.58, 0.32)

extension Historia {
    static let tesouro = Historia(id: "tesouro", titulo: "O mapa do tesouro", duracao: 9, legendas: [
        (0.3, "O mapa marcava um X bem aqui."), (2.4, "Cava, cava, cava…"), (4.6, "Um baú! Será que é ouro?"), (6.2, "Era um pato de borracha. Melhor ainda.")
    ]) { p, t in
        p.ceu(rgb(0.03, 0.05, 0.12), t); p.disco(24, 10, 6, Fantasia.cor("W"))
        // Mar ao fundo.
        for i in 0..<Int(p.dir - p.esq) / 6 + 1 { p.r(p.esq + Double(i) * 6 + (t * 2).truncatingRemainder(dividingBy: 6) - 3, 41 + Double(i % 2) * 2, 4, 1, Fantasia.cor("N")) }
        p.terra(areia, areiaClara)
        p.mapa(Objeto.palmeira, 98, 32)
        if t < 3 { for i in 0..<4 { let d = Double(i); p.r(70 + d, 47 + d, 1, 1, "R"); p.r(73 - d, 47 + d, 1, 1, "R") } }
        let cavando = t > 2.4 && t < 4.4
        if t > 2.8 { p.r(66, 46, 12, leva(t, 2.8, 4.2, 1, 4), .black.opacity(0.7)) }
        if cavando {
            for i in 0..<5 { let u = (t * 1.6 + Double(i) * 0.2).truncatingRemainder(dividingBy: 1); p.r(68 - u * 9 - Double(i), 45 - arco(u, 0, 1, 9), 1, 1, areiaClara) }
        }
        if t > 4.4 {
            let y = leva(t, 4.4, 5.2, 48, 40)
            if t < 6 { p.mapa(Objeto.bauFechado, 65, y) } else {
                for i in 0..<6 { let a = Double(i) * 4 + 62; p.r(a, 24 - Double((Int(t * 5) + i) % 3) * 2, 1, 3, Fantasia.cor("Y").opacity(0.7)) }
                p.mapa(Objeto.pato, 68, leva(t, 6, 6.5, 40, 33.5) - arco(t, 6, 6.5, 5)); p.mapa(Objeto.bauAberto, 65, 40)
            }
        }
        let x = leva(t, 0.2, 2.3, p.esq - 10, 53)
        p.ator(.pirata, x, t < 2.3 ? .andando : cavando ? .pensando : t > 6 ? .feliz : .parado, t)
        if cavando { let s = Int(t * 5) % 2 == 0 ? 0.0 : 2.0; p.r(62, 36 + s, 1, 9, "M"); p.r(61, 44 + s, 3, 3, "G") }
        if t > 6.8 { p.fala("Quá!", 73, 31) }
    }

    static let feitico = Historia(id: "feitico", titulo: "O feitiço", duracao: 9.4, legendas: [
        (0.3, "Hoje eu transformo esta pedra em ouro."), (2.6, "Abracadabra!"), (4.4, "Deu galinha. De novo."), (6.8, "Opa… o ovo é de ouro!")
    ]) { p, t in
        p.ceu(rgb(0.07, 0.03, 0.12), t, estrelas: 90); p.disco(98, 9, 7, Fantasia.cor("P").opacity(0.6))
        p.terra(rgb(0.10, 0.07, 0.16), Fantasia.cor("P").opacity(0.7))
        p.ator(.mago, leva(t, 0.1, 1.6, p.esq - 10, 34), t < 1.6 ? .andando : t > 2.6 && t < 3.8 || t > 7 ? .feliz : .parado, t)
        if t > 1.6 { let y = t > 2.4 && t < 3.8 ? 31.0 : 38.0; p.r(44, y, 1, 7, "M"); p.r(43, y - 2, 3, 2, "Y") }
        if t > 2.6, t < 3.9 {
            for i in 0..<12 { let u = min(max((t - 2.6) - Double(i) * 0.05, 0), 1); if u > 0, u < 1 { p.r(45 + u * 34, 31 + u * 9 + sin(u * 9 + Double(i)) * 3, 1, 1, i % 3 == 0 ? "Y" : i % 3 == 1 ? "S" : "C") } }
        }
        if t < 3.8 { p.mapa(Objeto.pedra, 76 + (t > 3.3 ? Double(Int(t * 16) % 2) : 0), 40) }
        else if t < 4.3 { p.disco(82, 39, leva(t, 3.8, 4.3, 9, 5).rounded(), Fantasia.cor("W").opacity(leva(t, 3.8, 4.3, 0.9, 0.3))) }
        else {
            let x = leva(t, 5.4, 6.4, 77, 88)
            p.mapa(Objeto.galinha, x, 37 - arco(t, 4.3, 4.8, 4) - (t > 5.4 && t < 6.4 ? Double(Int(t * 8) % 2) : 0), espelho: t > 5.4 && t < 6.4)
            if t < 5.6 { p.fala("Có?", 81, 34) }
            if t > 6.4 { p.mapa(Objeto.ovo, 81, 42); for i in 0..<4 where (Int(t * 5) + i) % 2 == 0 { p.r([78, 86, 80, 84][i], [40, 39, 37, 36][i], 1, 1, "Y") } }
        }
    }

    static let lua = Historia(id: "lua", titulo: "Um pequeno passo", duracao: 9.4, legendas: [
        (0.3, "Três, dois, um… pousando na Lua!"), (3.1, "Um pequeno passo para um Claude…"), (5.4, "O primeiro a chegar aqui!"), (6.8, "Bom… quase o primeiro.")
    ]) { p, t in
        p.ceu(.black, t, estrelas: 140)
        p.disco(22, 11, 7, Fantasia.cor("N")); p.r(18, 8, 5, 3, "V"); p.r(22, 13, 4, 2, "V")
        p.terra(rgb(0.33, 0.34, 0.38), Fantasia.cor("G"))
        for (x, l) in [(12.0, 9.0), (58, 7), (98, 11)] { p.r(x, 50, l, 1, .black.opacity(0.35)); p.r(x + 1, 51, l - 2, 1, .black.opacity(0.2)) }
        let y = leva(t, 0, 2.5, p.topo - 16, 33)
        if t < 2.6 { for i in 0..<3 { p.r(29 + Double(i), y + 13, 5 - Double(i) * 2 + 2, Double(2 + (Int(t * 16) + i) % 4), i == 1 ? "Y" : "R") } }
        p.mapa(Objeto.foguete, 26, y)
        if t > 2.3, t < 3.2 { for i in 0..<5 { p.r(32 - leva(t, 2.3, 3.2, 3, 12) + Double(i) * leva(t, 2.3, 3.2, 1.5, 6), 45, 2, 1, .white.opacity(leva(t, 2.3, 3.2, 0.6, 0))) } }
        if t > 6.4 { p.mapa(Objeto.alien, 96, leva(t, 6.4, 7, 47, 39)); if t > 7.1 { p.fala("Oi!", 100, 37) } }
        if t > 6.3 { p.r(94, 46, 13, 7, rgb(0.33, 0.34, 0.38)); p.r(94, 46, 13, 1, "G") }
        if t > 3 {
            let u = (t - 3) / 0.75, pulo = t < 5.2 ? arco(u.truncatingRemainder(dividingBy: 1), 0, 1, 6) : 0
            p.ator(.astronauta, leva(t, 3, 5.2, 40, 70), t > 7.1 ? .chamando : t < 5.2 ? .andando : .parado, t, y: Palco.chao - pulo)
        }
        if t > 5.4 { let h = leva(t, 5.4, 5.9, 2, 16); p.r(82, 46 - h, 1, h, "W"); p.r(83, 46 - h, 9, 5, "#"); p.r(85, 47 - h, 1, 1, "o"); p.r(89, 47 - h, 1, 1, "o") }
    }

    static let ninja = Historia(id: "ninja", titulo: "Silêncio total", duracao: 9.4, legendas: [
        (0.3, "Um ninja nunca faz barulho."), (2.6, "Passo leve… respiração leve…"), (3.9, "Ops."), (6.4, "O guardião só queria carinho.")
    ]) { p, t in
        p.ceu(rgb(0.03, 0.03, 0.09), t); p.disco(60, 14, 11, Fantasia.cor("W").opacity(0.85))
        for x in stride(from: p.esq - 2, to: p.dir, by: 26) { p.r(x + 4, 28, 14, 18, rgb(0.07, 0.07, 0.13)); p.r(x, 26, 22, 2, rgb(0.12, 0.10, 0.18)); p.r(x + 3, 24, 16, 2, rgb(0.12, 0.10, 0.18)) }
        p.terra(rgb(0.08, 0.09, 0.14), rgb(0.22, 0.24, 0.34))
        let acordou = t > 4.6
        let gx = leva(t, 5.4, 6.3, 76, 56)
        p.mapa(acordou ? Objeto.gatoAcordado : Objeto.gatoDorme, gx, 38 - (t > 5.4 && t < 6.3 ? Double(Int(t * 9) % 2) : 0))
        if !acordou { p.letras(Int(t * 2) % 2 == 0 ? "z" : "Z", 84 + Double(Int(t * 2) % 3), 28) }
        // Anda de pouquinho em pouquinho.
        let passo = min((t / 0.55).rounded(.down) + min((t / 0.55).truncatingRemainder(dividingBy: 1) * 2, 1), 7)
        p.ator(.ninja, p.esq - 10 + passo / 7 * (43 - p.esq + 10), t < 3.8 ? .andando : t > 6.4 ? .feliz : .parado, t)
        if t < 3.9 { p.r(46, 45, 7, 1, "M") } else { p.r(44, 45, 3, 1, "M"); p.r(50, 44, 3, 1, "M") }
        if t > 3.9, t < 4.9 { p.fala("Crec!", 48, 31, cor: Fantasia.cor("R")) }
        if t > 4.8, t < 5.6 { p.fala("?", 80, 35) }
        if t > 6.4 { for i in 0..<3 { let u = ((t - 6.4) * 0.6 + Double(i) / 3).truncatingRemainder(dividingBy: 1); p.mapa(Objeto.coracao, 54 + Double(i) * 5, 34 - u * 14) } }
        if t > 7 { p.fala("Prrr", 70, 35) }
    }

    static let duelo = Historia(id: "duelo", titulo: "O duelo", duracao: 9.2, legendas: [
        (0.3, "Esta cidade é pequena demais para nós dois."), (3.2, "Três… dois… um…"), (4.6, "Fogo! Quer dizer… água!"), (6.6, "Ele só estava com sede.")
    ]) { p, t in
        p.ceu(rgb(0.20, 0.08, 0.10), t, estrelas: 20); p.disco(60, 40, 17, rgb(0.85, 0.42, 0.22)); p.disco(60, 41, 12, rgb(0.96, 0.66, 0.30))
        p.r(4, 24, 14, 22, rgb(0.28, 0.12, 0.12)); p.r(8, 19, 8, 5, rgb(0.28, 0.12, 0.12)); p.r(100, 28, 24, 18, rgb(0.28, 0.12, 0.12))
        p.terra(areia, areiaClara)
        p.mapa(Objeto.cacto, 85, 34)
        if t < 3.6 { let x = leva(t, 0.4, 3.4, p.dir + 6, p.esq - 10), y = 43 - abs(sin(t * 5)) * 5; p.disco(x, y, 3, Fantasia.cor("M")); p.r(x - 1, y - 1 + Double(Int(t * 8) % 2), 2, 1, areiaClara) }
        let mira = t > 4.4
        p.ator(.cowboy, leva(t, 0.2, 2, p.esq - 10, 34), t < 2 ? .andando : t > 6.8 ? .feliz : .parado, t)
        if mira, t < 6.8 { p.r(42, 40, 5, 2, "C"); p.r(42, 42, 2, 2, "C") }
        if t > 4.6, t < 6.4 { for i in 0..<12 { let u = (t * 1.5 + Double(i) / 12).truncatingRemainder(dividingBy: 1); p.r(47 + u * 39, 40 - arco(u, 0, 1, 8), 1, 1, i % 2 == 0 ? "C" : "N") } }
        if t > 6.2 { p.mapa(Objeto.flor, 88.5, leva(t, 6.2, 6.8, 34, 31)); p.r(89, 37, 1, 1, "o"); p.r(92, 37, 1, 1, "o"); p.r(90, 39, 2, 1, "o") }
        if t > 6.8 { p.mapa(Objeto.flor, 83.5, 33); p.fala("Ahhh!", 91, 29) }
    }

    static let biscoito = Historia(id: "biscoito", titulo: "O caso do biscoito", duracao: 9.4, legendas: [
        (0.3, "Alguém comeu o último biscoito."), (2.2, "Hmm… uma trilha de migalhas."), (5.2, "Te peguei!"), (7.0, "Caso encerrado. E dividido.")
    ]) { p, t in
        p.ceu(rgb(0.07, 0.06, 0.05), t, estrelas: 0)
        for x in stride(from: p.esq, to: p.dir, by: 8) { p.r(x, p.topo, 4, 46 - p.topo, .white.opacity(0.025)) }
        p.r(20, 16, 16, 13, "M"); p.r(21, 17, 14, 11, rgb(0.08, 0.12, 0.24)); p.r(27.5, 17, 1, 11, "M"); p.disco(32, 20, 2, Fantasia.cor("W"))
        p.terra(rgb(0.24, 0.15, 0.10), Fantasia.cor("M"))
        let x = leva(t, 0.2, 4.8, p.esq - 10, 66)
        for i in 0..<14 { let mx = 14 + Double(i) * 5.0; if mx > x + 4 { p.r(mx, 45, 1, 1, "M"); p.r(mx + 1.5, 45.5, 0.5, 0.5, "Y") } }
        // Cortina que esconde o culpado.
        let abre = leva(t, 5, 5.5, 0, 9)
        if t > 5 { p.ator(.chef, 95, t > 7 ? .feliz : .parado, t, espelho: true) }
        p.r(82, 24, 26, 2, "Y")
        p.r(83, 26, 12 - abre, 20, "R"); p.r(95 + abre, 26, 12 - abre, 20, "R")
        for i in 0..<3 where abre < 2 { p.r(85 + Double(i) * 8, 26, 1, 20, .black.opacity(0.25)) }
        if t < 5 { p.r(93, 45, 1, 1, "o"); p.r(96, 45, 1, 1, "o") }
        p.ator(.detetive, x, t < 4.8 ? .andando : t > 7 ? .feliz : .parado, t)
        if t > 2.2, t < 3.6 { p.fala("Hmm…", x, 30) }
        if t > 5.4, t < 7 { p.fala("Eu ia dividir!", 92, 29); p.mapa(Objeto.biscoito, 81, 39) }
        if t >= 7 { p.mapa(Objeto.biscoito.map { String($0.prefix(3)) }, 75, 38); p.mapa(Objeto.biscoito.map { String($0.suffix(3)) }, 83, 38) }
    }

    static let bolo = Historia(id: "bolo", titulo: "O bolo gigante", duracao: 9.4, legendas: [
        (0.3, "A receita dizia: uma camada."), (1.8, "Mas quem segue receita?"), (4.9, "Só falta a cereja…"), (6.4, "Surpresa! Tinha gente no recheio.")
    ]) { p, t in
        p.ceu(rgb(0.09, 0.05, 0.08), t, estrelas: 0)
        for x in stride(from: p.esq, to: p.dir, by: 10) { p.r(x, 12, 9, 1, .white.opacity(0.05)); p.r(x + 5, 22, 9, 1, .white.opacity(0.05)); p.r(x, 32, 9, 1, .white.opacity(0.05)) }
        p.terra(rgb(0.16, 0.12, 0.15), Fantasia.cor("G"))
        p.r(62, 43, 40, 1, "W"); p.r(66, 44, 2, 2, "G"); p.r(96, 44, 2, 2, "G")
        let camadas: [(Double, Character, Character)] = [(1.0, "M", "S"), (2.0, "S", "W"), (3.0, "M", "Y"), (4.0, "S", "W")]
        let abriu = t > 6.3
        if abriu { p.ator(.ninja, 82, .feliz, t, y: leva(t, 6.3, 6.7, 34, 24) - arco(t, 6.3, 6.9, 5)) }
        for (i, c) in camadas.enumerated() where t > c.0 {
            let l = 32 - Double(i) * 6, casa = 38 - Double(i) * 5, y = leva(t, c.0, c.0 + 0.35, p.topo - 6, casa)
            let treme = t > 5.6 && !abriu ? Double(Int(t * 14 + Double(i)) % 2) * 0.5 : 0
            p.r(82 - l / 2 + treme, y, l, 5, c.1); p.r(82 - l / 2 + treme, y, l, 2, c.2)
            for g in 0..<Int(l / 4) where g % 2 == 0 { p.r(82 - l / 2 + Double(g) * 4 + 1 + treme, y + 2, 2, 1, c.2) }
        }
        if t > 5, !abriu { let y = leva(t, 5, 5.4, p.topo, 20); p.r(80.5, y, 3, 3, "R"); p.r(82, y - 2, 1, 2, "V") }
        if abriu {
            p.r(leva(t, 6.3, 7, 81, 60), 20 + leva(t, 6.3, 7, 0, 22) - arco(t, 6.3, 7, 14), 3, 3, "R")
            for i in 0..<18 { let u = min((t - 6.3) / 1.8, 1), a = Double(i) * 0.35; p.r(82 + cos(a) * u * 34, 18 - sin(a) * u * 16 + u * u * 16, 1, 1, ["Y", "C", "S", "V"][i % 4]) }
            p.fala("Surpresa!", 82, 9)
        }
        p.ator(.chef, leva(t, 0, 0.9, p.esq - 10, 36), t < 0.9 ? .andando : t > 6.4 || (t > 1 && t < 4.6) ? .feliz : .parado, t)
    }

    static let mar = Historia(id: "mar", titulo: "Mar bravo", duracao: 9.6, legendas: [
        (0.3, "O viking não tem medo de nada."), (2.9, "Quase nada."), (5.0, "O monstro só achou o capacete bonito."), (6.8, "Trocaram: um capacete por uma carona.")
    ]) { p, t in
        p.ceu(rgb(0.03, 0.06, 0.11), t); p.disco(98, 10, 6, Fantasia.cor("Y").opacity(0.8))
        let anda = leva(t, 6.8, 9.6, 0, 28), onda = sin(t * 2.4) * 1.5
        let bx = leva(t, 0, 2.6, p.esq - 26, 26) + anda
        let trocou = t > 5.6
        if t > 2.7 {
            let my = leva(t, 2.7, 3.5, 48, 21) - sin(t * 2) , mx = 76 + anda
            p.r(mx + 4, my + 7, 6, 40, "V"); for i in 0..<5 { p.r(mx + 10, my + 9 + Double(i) * 5, 2, 2, "Y") }
            p.mapa(Objeto.monstro, mx, my)
            if trocou { p.mapa(Fantasia.viking.chapeu, mx - 1, my - 4) }
            if t > 3.4, t < 4.8 { p.fala("Bu!", mx + 7, my - 2) }
            if t > 6.8 { p.r(bx + 24, 41 + onda, mx + 4 - bx - 24, 1, "M") }
        }
        if t > 5, t <= 5.6 { p.mapa(Fantasia.viking.chapeu, leva(t, 5, 5.6, bx + 4, 75), leva(t, 5, 5.6, 25, 17) - arco(t, 5, 5.6, 8)) }
        p.ator(.viking, bx + 12, t > 3.2 && t < 5 ? .pensando : trocou ? .feliz : .parado, t, y: 39 + onda + (t > 3.4 && t < 4.6 ? Double(Int(t * 16) % 2) * 0.5 : 0), chapeu: t < 5)
        p.r(bx + 2, 20 + onda, 1, 18, "M"); p.r(bx - 7, 21 + onda, 9, 8, "W"); p.r(bx - 7, 23 + onda, 9, 2, "R")
        p.mapa(Objeto.barco, bx, 37 + onda)
        p.r(p.esq, 43, p.dir - p.esq, p.base - 43, rgb(0.07, 0.16, 0.36))
        for l in 0..<3 {
            for i in 0..<Int((p.dir - p.esq) / 10) + 2 {
                let x = p.esq - 10 + Double(i) * 10 + (t * (4 + Double(l) * 2)).truncatingRemainder(dividingBy: 10)
                p.r(x, 42 + Double(l) * 4, 5, 1, l == 0 ? "C" : "N"); if l == 0 { p.r(x + 1, 41, 3, 1, "C") }
            }
        }
    }

    static let coroa = Historia(id: "coroa", titulo: "A coroa voadora", duracao: 9.4, legendas: [
        (0.3, "Que dia lindo para ser rei."), (1.9, "Ei! Minha coroa!"), (4.6, "Volte aqui, majestade… quer dizer, coroa!"), (6.6, "Pronto. Agora quem manda é o passarinho.")
    ]) { p, t in
        p.ceu(rgb(0.05, 0.09, 0.14), t, estrelas: 25)
        p.r(6, 22, 5, 24, "K"); p.r(27, 22, 5, 24, "K"); p.r(11, 30, 16, 16, "K"); p.r(16, 37, 6, 9, .black)
        for x in [6.0, 10, 27, 31] { p.r(x, 20, 1, 2, "K") }
        for x in stride(from: 11.0, to: 27, by: 4) { p.r(x, 28, 2, 2, "K") }
        p.r(8, 15, 1, 5, "G"); p.r(9, 15 + Double(Int(t * 5) % 2), 5, 3, "R")
        p.terra(rgb(0.10, 0.20, 0.11), Fantasia.cor("V"))
        p.mapa(Objeto.arvore, 88, 28); p.mapa(Objeto.arvore, 88, 34); p.mapa(Objeto.ninho, 91, 26)
        if t > 1.4, t < 4.4 { for i in 0..<6 { let u = (t * 0.9 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1); p.r(p.esq + u * (p.dir - p.esq), 14 + Double(i * 5 % 23), 9, 0.5, .white.opacity(0.4)) } }
        let pousou = t > 4.4
        p.mapa(Objeto.passaro, 93, 22)
        let voo = min(max((t - 1.7) / 2.7, 0), 1)
        if t > 1.7 { p.mapa(Fantasia.rei.chapeu, 38 + voo * 50, 32 - voo * 14 - (pousou ? 0 : abs(sin(voo * 9)) * 6)) }
        let x = t < 1.3 ? leva(t, 0, 1.3, 20, 46) : leva(t, 2.4, 5.4, 46, 74)
        let corre = t < 1.3 || (t > 2.4 && t < 5.4)
        p.ator(.rei, x, corre ? .andando : t > 6.8 ? .feliz : .parado, t, chapeu: t < 1.7)
        if t > 1.9, t < 3 { p.fala("Ei!", x, 33) }
        if t > 5.6 { p.fala(t < 7.6 ? "Piu!" : "Curvem-se!", 96, 16) }
    }

    static let danca = Historia(id: "danca", titulo: "O robô dançarino", duracao: 9.6, legendas: [
        (0.3, "Função dançar() ativada."), (2.4, "Passo para cá, passo para lá…"), (4.9, "Bateria fraca. Bip… bop…"), (6.9, "Nada que uma tomada não resolva!")
    ]) { p, t in
        let ligado = t < 4.9 || t > 6.9
        let cores: [Character] = ["S", "C", "Y", "P", "V", "R"]
        p.ceu(rgb(0.06, 0.03, 0.09), t, estrelas: 0)
        let batida = Int(t * 2.5)
        if ligado { for i in 0..<5 { for h in 0..<17 { p.r(60 + (Double(i) - 2) * (3 + Double(h) * 1.4), 14 + Double(h) * 1.9, 1.5, 1.9, Fantasia.cor(cores[(i + batida) % 6]).opacity(0.28)) } } }
        p.r(59.5, p.topo, 1, 4 - p.topo, "G"); p.disco(60, 8, 5, Fantasia.cor("G"))
        for i in 0..<9 { p.r(56 + Double(i % 3) * 3, 5 + Double(i / 3) * 3, 1, 1, ligado && (i + batida) % 2 == 0 ? .white : Fantasia.cor("K")) }
        p.terra(rgb(0.08, 0.06, 0.12), rgb(0.3, 0.25, 0.4))
        for i in 0..<Int((p.dir - p.esq) / 10) + 1 { p.r(p.esq + Double(i) * 10, 47, 9, 4, Fantasia.cor(cores[(i * 5 + batida) % 6]).opacity(ligado ? 0.55 : 0.12)) }
        let baila = ligado && t > 1
        let x = t < 1 ? leva(t, 0, 1, p.esq - 10, 60) : t < 4.9 ? 60 + sin((t - 1) * 3) * 14 : leva(t, 6.9, 7.4, 60 + sin(3.9 * 3) * 14, 60)
        p.ator(.robo, x, t < 1 ? .andando : baila ? .feliz : .dormindo, t, y: Palco.chao - (baila ? abs(sin(t * 5)) * 3 : 0), espelho: baila && batida % 2 == 0)
        if !ligado {
            p.r(x - 5, 25, 9, 5, "W"); p.r(x + 4, 26.5, 1, 2, "W"); p.r(x - 4, 26, 7, 3, .black); if Int(t * 4) % 2 == 0 { p.r(x - 4, 26, 1.5, 3, "R") }
            let c = leva(t, 5.4, 6.7, p.dir + 12, x + 18)
            p.ator(.cientista, c, t < 6.7 ? .andando : .parado, t, espelho: true); p.r(c - 11, 41, 3, 2, "Y"); p.r(c - 8, 42, p.dir - c + 8, 0.5, "Y")
        }
        if t > 6.9 {
            p.ator(.cientista, leva(t, 6.9, 7.4, 60 + sin(3.9 * 3) * 14 + 18, 88), .feliz, t, espelho: true); p.ator(.cowboy, leva(t, 6.9, 7.4, p.esq - 10, 32), .feliz, t + 0.28)
            for i in 0..<4 { let u = (t * 0.5 + Double(i) / 4).truncatingRemainder(dividingBy: 1), nx = 22 + Double(i) * 25; p.r(nx, 34 - u * 16, 2, 2, cores[i]); p.r(nx + 1.5, 30 - u * 16, 0.5, 5, cores[i]) }
        }
    }

    static let formula = Historia(id: "formula", titulo: "A fórmula secreta", duracao: 9.4, legendas: [
        (0.3, "Uma gota de azul, duas de verde…"), (2.8, "Está borbulhando. Isso é bom?"), (4.4, "Bum!"), (5.6, "Funcionou! Agora somos quatro.")
    ]) { p, t in
        p.ceu(rgb(0.04, 0.07, 0.08), t, estrelas: 0)
        p.r(74, 14, 34, 1, "M"); for i in 0..<5 { p.r(77 + Double(i) * 6, 10, 3, 4, ["C", "S", "Y", "V", "P"][i]); p.r(78 + Double(i) * 6, 9, 1, 1, "W") }
        p.r(12, 11, 26, 14, rgb(0.10, 0.25, 0.17)); p.r(12, 25, 26, 1, "M"); p.letras("E=MC?", 15, 14)
        p.terra(rgb(0.10, 0.13, 0.14), rgb(0.28, 0.36, 0.38))
        let bum = t > 4.4
        p.r(54, 38, 26, 2, "M"); p.r(56, 40, 2, 6, "M"); p.r(76, 40, 2, 6, "M")
        let liquido: Character = t < 1.6 ? "C" : t < 2.8 ? "V" : Int(t * 8) % 2 == 0 ? "R" : "Y"
        if !bum {
            let treme = t > 3 ? Double(Int(t * 16) % 2) * 0.5 : 0
            p.mapa(Objeto.frasco.map { $0.replacingOccurrences(of: "c", with: String(liquido)) }, 64 + treme, 31)
            for (i, g) in [1.0, 1.9, 2.3].enumerated() where t > g && t < g + 0.4 { p.r(66.5, leva(t, g, g + 0.4, 22, 31), 1, 1, i == 0 ? "C" : "V") }
            if t > 2.6 { for i in 0..<6 { let u = (t * 1.3 + Double(i) / 6).truncatingRemainder(dividingBy: 1); p.r(65 + Double(i * 7 % 5), 30 - u * 12, 1, 1, liquido) } }
        }
        let humor: Humor = bum && t > 5.6 ? .feliz : t < 1 ? .andando : .parado
        if t > 5 { p.ator(nil, 66, .feliz, t + 0.1, y: 38); p.ator(nil, 90, .feliz, t + 0.3); p.ator(nil, 22, .feliz, t + 0.45) }
        p.ator(.cientista, leva(t, 0, 1, p.esq - 10, 43), humor, t)
        if bum, t < 5.9 {
            let u = (t - 4.4) / 1.5
            for i in 0..<14 { let a = Double(i) * .pi / 7; p.disco(67 + cos(a) * u * 34, 32 - sin(a) * u * 18, max(1, (7 - u * 6).rounded()), Fantasia.cor(i % 2 == 0 ? "G" : "W").opacity(0.85 * (1 - u))) }
            if t < 5.4 { p.fala("Bum!", 67, 20, cor: Fantasia.cor("R")) }
        }
    }

    static let patinhos = Historia(id: "patinhos", titulo: "Trânsito parado", duracao: 9.6, legendas: [
        (0.3, "Família passeando na pista."), (2.0, "Pare! Os pequenos têm preferência."), (4.6, "Ninguém buzina. Todos no ritmo deles."), (7.0, "Um patinho até ganhou uma promoção.")
    ]) { p, t in
        p.ceu(rgb(0.04, 0.05, 0.10), t, estrelas: 40)
        for (i, x) in stride(from: p.esq, to: p.dir, by: 15).enumerated() {
            let h = [18.0, 26, 14, 22][i % 4]; p.r(x, 46 - h, 13, h, rgb(0.09, 0.10, 0.17))
            for j in 0..<Int(h / 5) { for k in 0..<3 where (i + j * 2 + k) % 3 != 0 { p.r(x + 2 + Double(k) * 3.5, 48 - h + Double(j) * 5, 2, 2, Fantasia.cor("Y").opacity(0.35)) } }
        }
        p.terra(rgb(0.13, 0.13, 0.16), Fantasia.cor("G"))
        for x in stride(from: p.esq, to: p.dir, by: 14) { p.r(x, 52, 8, 1, .white.opacity(0.35)) }
        // A fila anda para a direita; o carro chega, para e depois segue devagarinho atrás.
        let fila = 58 + t * 5
        let ginga = { (i: Int) in (Int(t * 5) + i) % 2 == 0 ? 0.0 : 0.5 }
        p.mapa(Objeto.pato, fila, 39 - ginga(0))
        for i in 0..<4 {
            let x = fila - 7 - Double(i) * 6.5
            p.mapa(Objeto.patinho, x, 42 - ginga(i + 1))
            if i == 3, t > 6.8 { p.mapa(Objeto.quepe, x, leva(t, 6.8, 7.2, 30, 39.5) - ginga(i + 1)) }
        }
        let cx = leva(t, 1.1, 2.2, p.esq - 24, 2) + leva(t, 4.8, 9.6, 0, 16)
        p.mapa(Objeto.carro, cx, 37)
        if t > 1.5, t < 2.4 { p.fala("Bi bi!", cx + 14, 35) }
        // Fica na calçada, atrás da fila.
        p.ator(.policial, 34, t > 2 && t < 4.6 || t > 7.2 ? .feliz : .parado, t, y: 36, espelho: t < 4.6)
        p.r(24, 36, 20, 1, "G"); p.r(26, 37, 1, 9, "G"); p.r(41, 37, 1, 9, "G")
        if t > 2, t < 3.6 { p.fala("Piii!", 34, 20) }
    }
}
