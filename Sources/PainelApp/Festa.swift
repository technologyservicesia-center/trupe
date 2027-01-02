import SwiftUI

/// As datas festivas do ano. A Trupe se enfeita sozinha perto de cada uma.
enum Festa: String, CaseIterable {
    case anoNovo, carnaval, mulher, pascoa, maes, namorados, junina, pais, independencia, criancas, halloween, natal

    var nome: String {
        switch self {
        case .anoNovo: "Ano-Novo"
        case .carnaval: "Carnaval"
        case .mulher: "Dia da Mulher"
        case .pascoa: "Páscoa"
        case .maes: "Dia das Mães"
        case .namorados: "Dia dos Namorados"
        case .junina: "Festa Junina"
        case .pais: "Dia dos Pais"
        case .independencia: "Independência"
        case .criancas: "Dia das Crianças"
        case .halloween: "Halloween"
        case .natal: "Natal"
        }
    }
    var saudacao: String {
        switch self {
        case .anoNovo: "Feliz Ano-Novo!"
        case .carnaval: "Bom Carnaval!"
        case .junina: "Viva São João!"
        case .independencia: "Viva o 7 de Setembro!"
        default: "Feliz \(nome)!"
        }
    }

    // MARK: quando

    /// Os dias enfeitados, do primeiro ao último, contando os dois.
    private func dias(_ ano: Int, _ cal: Calendar) -> [(Date, Date)] {
        func dia(_ m: Int, _ d: Int, _ a: Int = 0) -> Date { cal.date(from: DateComponents(year: ano + a, month: m, day: d)) ?? .distantPast }
        func perto(_ x: Date, _ de: Int, _ ate: Int) -> [(Date, Date)] { [(cal.date(byAdding: .day, value: de, to: x) ?? x, cal.date(byAdding: .day, value: ate, to: x) ?? x)] }
        /// O segundo domingo do mês, das Mães e dos Pais.
        func segundoDomingo(_ m: Int) -> Date { let p = dia(m, 1); return cal.date(byAdding: .day, value: (8 - cal.component(.weekday, from: p)) % 7 + 7, to: p) ?? p }
        switch self {
        case .anoNovo: return [(dia(1, 1), dia(1, 2)), (dia(12, 27), dia(12, 31))]
        case .carnaval: return perto(Self.pascoa(ano, cal), -56, -46)
        case .mulher: return [(dia(3, 7), dia(3, 8))]
        case .pascoa: return perto(Self.pascoa(ano, cal), -7, 0)
        case .maes: return perto(segundoDomingo(5), -6, 0)
        case .namorados: return [(dia(6, 6), dia(6, 12))]
        case .junina: return [(dia(6, 13), dia(6, 30))]
        case .pais: return perto(segundoDomingo(8), -6, 0)
        case .independencia: return [(dia(9, 1), dia(9, 7))]
        case .criancas: return [(dia(10, 6), dia(10, 12))]
        case .halloween: return [(dia(10, 25), dia(10, 31))]
        case .natal: return [(dia(12, 1), dia(12, 26))]
        }
    }
    static func de(_ d: Date, _ cal: Calendar = .festas) -> Festa? {
        let ano = cal.component(.year, from: d), h = cal.startOfDay(for: d)
        // O Dia da Mulher cai dentro de alguns carnavais: vale a festa mais curta.
        return ([.mulher] + allCases).first { f in f.dias(ano, cal).contains { $0.0 <= h && h <= $0.1 } }
    }
    /// O domingo de Páscoa, de que o Carnaval depende: a conta de Meeus para o calendário gregoriano.
    static func pascoa(_ ano: Int, _ cal: Calendar = .festas) -> Date {
        let a = ano % 19, b = ano / 100, c = ano % 100, d = b / 4, e = b % 4, g = (b - (b + 8) / 25 + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30, l = (32 + 2 * e + 2 * (c / 4) - h - c % 4) % 7, m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114, mes = n / 31, dia = n % 31 + 1
        return cal.date(from: DateComponents(year: ano, month: mes, day: dia)) ?? .distantPast
    }

    // MARK: a escolha da pessoa

    static let chave = "enfeites"
    /// O que as Configurações guardam: seguir a data, nunca enfeitar, ou uma festa que fica o tempo todo.
    static let pelaData = "data", nunca = "nunca"
    static func vigente(_ escolha: String, _ d: Date) -> Festa? { escolha == nunca ? nil : Festa(rawValue: escolha) ?? de(d) }
    static func nome(_ escolha: String) -> String { escolha == nunca ? "Desligados" : Festa(rawValue: escolha)?.nome ?? "Pela data" }

    // MARK: roupa

    /// Fica no lugar do chapéu do personagem, com as mesmas 16 colunas.
    var chapeu: [String] {
        switch self {
        case .natal: ["........RRR.....", ".......RRRRRR...", ".....RRRRRRRWW..", "....RRRRRRRRWW..", "..WWWWWWWWWWWW.."]
        case .anoNovo: [".......YY.......", ".......PP.......", "......PYPP......", ".....PPPPYP.....", "....YYYYYYYY...."]
        case .carnaval: ["....V..YY..P....", "..C.VV.YY.PP.S..", "..CC.VVYYPP.SS..", "...CCVVYYPPSS...", "...YYYYRRYYYY..."]
        case .junina: [".....YYYYYY.....", "....YYYYYYYY....", "....RRRRRRRR....", ".YYYYYYYYYYYYYY."]
        case .pascoa: ["...WW......WW...", "..WSSW....WSSW..", "..WSSW....WSSW..", "..WSSW....WSSW..", "...WWWWWWWWWW..."]
        case .halloween: ["........PP......", ".......PPP......", "......PPPP......", ".....YYYYYY.....", "..PPPPPPPPPPPP.."]
        case .namorados: ["..R.R......R.R..", "..RRR......RRR..", "...R........R...", "....G......G....", "....GGGGGGGG...."]
        case .mulher, .maes: ["...S...Y....S...", "..SYS.YRY..SYS..", "...S...Y....S...", "..VVVVVVVVVVVV.."]
        case .pais: ["....NNNNNNNN....", "...NNNNWWNNNN...", "...NNNNNNNNNNNNN"]
        case .independencia: ["....VVVVVVVV....", "...VVVYNNYVVV...", "...YYYYYYYYYYYYY"]
        case .criancas: ["....CCC.CCC.....", ".......G........", "....RRYYNNVV....", "...RRRYYNNVVV...", "...........YYYY."]
        }
    }
    /// O despertador sem as sinetas não seria ele.
    func veste(_ f: Fantasia) -> Bool { f != .despertador }

    // MARK: cores

    /// As cores das luzes, das bandeirinhas e do confete.
    var cores: [Tinta] {
        switch self {
        case .anoNovo: [0xf6cf6b, 0xf4f0e6, 0xffe08a, 0xc9d3e6]
        case .carnaval: [0xff4f9a, 0xf6cf6b, 0x4fd68a, 0x9f7bff, 0x4fc3f5]
        case .mulher: [0xc78bff, 0xff9dc8, 0xf4e6ff]
        case .pascoa: [0xffb3d1, 0xa8e0ff, 0xfff0a0, 0xb9f0b9]
        case .maes: [0xff8fb5, 0xffc9dc, 0xff5f7a]
        case .namorados: [0xff4f6d, 0xff9db3, 0xe03250]
        case .junina: [0xe84a4f, 0xf6cf6b, 0x3f9d68, 0x3f7fe0, 0xff8fc0]
        case .pais: [0x4f8fe8, 0xf4f0e6, 0xf6cf6b]
        case .independencia: [0x2fae5a, 0xf6d43c, 0x3a6fe0]
        case .criancas: [0xff5f5f, 0xffc93c, 0x4fc3f5, 0x63d471, 0xb98bff]
        case .halloween: [0xff8a2a, 0x9f5fe8, 0x8fdc4f]
        case .natal: [0xff4f4f, 0x4fdc6a, 0xf6cf6b, 0x5fb7ff]
        }
    }
    /// Reveza com o nome da Trupe no letreiro do terraço: até seis letras, sem acento, que não cabe.
    func letreiro(_ agora: Date, _ cal: Calendar = .festas) -> String {
        switch self {
        case .anoNovo: String(anoQueChega(agora, cal))
        case .carnaval: "FOLIA"
        case .mulher: "FLORES"
        case .pascoa: "COELHO"
        case .maes: "AMOR"
        case .namorados: "BEIJO"
        case .junina: "XOTE"
        case .pais: "PAPAI"
        case .independencia: "BRASIL"
        case .criancas: "FESTA"
        case .halloween: "BUUU"
        case .natal: "NATAL"
        }
    }
    /// Em dezembro já se deseja o ano seguinte.
    func anoQueChega(_ d: Date, _ cal: Calendar = .festas) -> Int { cal.component(.year, from: d) + (cal.component(.month, from: d) > 6 ? 1 : 0) }
}

extension Calendar {
    /// As datas são as do Brasil mesmo num Mac com outro calendário, mas valem no fuso daqui.
    static var festas: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
}
extension EnvironmentValues {
    /// A festa que enfeita a Trupe agora.
    @Entry var festa: Festa?
}
