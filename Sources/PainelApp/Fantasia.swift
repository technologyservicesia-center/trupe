import SwiftUI

/// Roupas do bichinho. Cada desenho tem 16 colunas; o chapéu fica acima da cabeça e o rosto por cima do corpo.
enum Fantasia: String, CaseIterable {
    case pirata, mago, ninja, astronauta, cowboy, detetive, chef, viking, rei, robo, cientista, dj
    case policial      // reservado ao Cérebro
    case apresentador  // a logo
    case faxineira     // a da limpeza, fixa na Trupe
    case diretor       // o do Marketing, fixo na Trupe
    case programador   // o do Código, fixo na Trupe
    case despertador   // o das Tarefas agendadas, fixo na Trupe

    static let sorteaveis: [Fantasia] = allCases.filter { ![.policial, .apresentador, .faxineira, .diretor, .programador, .despertador].contains($0) }

    /// Sorteia evitando repetir personagens que já estão em cena.
    static func sortear(usadas: [String], menos atual: Fantasia? = nil) -> Fantasia {
        let livres = sorteaveis.filter { !usadas.contains($0.rawValue) }
        return (livres.isEmpty ? sorteaveis.filter { $0 != atual } : livres).randomElement() ?? .pirata
    }

    static func cor(_ c: Character) -> Color {
        switch c {
        case "o": .black
        case "K": Color(red: 0.27, green: 0.27, blue: 0.34)
        case "W": Tema.pano
        case "G": Color(red: 0.62, green: 0.65, blue: 0.70)
        case "R": Color(red: 0.88, green: 0.25, blue: 0.28)
        case "Y": Color(red: 0.98, green: 0.80, blue: 0.30)
        case "N": Color(red: 0.20, green: 0.36, blue: 0.75)
        case "P": Color(red: 0.55, green: 0.38, blue: 0.86)
        case "M": Color(red: 0.55, green: 0.34, blue: 0.20)
        case "C": Color(red: 0.40, green: 0.85, blue: 0.95)
        case "V": Color(red: 0.36, green: 0.72, blue: 0.40)
        case "S": Color(red: 0.96, green: 0.58, blue: 0.70)
        default: Tema.pele
        }
    }

    var chapeu: [String] {
        switch self {
        case .pirata: ["......KKKK......", "....KKWWWWKK....", "...KKKWKKWKKK...", "..KKKKKWWKKKKK..", ".YKKKKKKKKKKKKY."]
        case .mago: [".........PP.....", "........PPP.....", "......PPYPP.....", ".....PPPPPYP....", "..PPPPPPPPPPPP.."]
        case .ninja: []
        case .astronauta: [".......R........", ".......G........", "....WWWWWWWW....", "..WWWWWWWWWWWW.."]
        case .cowboy: [".....MM..MM.....", "....MMMMMMMM....", "M...YYYYYYYY...M", "MMMMMMMMMMMMMMMM"]
        case .detetive: [".....GGGGGG.....", "....GGGGGGGG....", "....KKKKKKKK....", "..GGGGGGGGGGGG.."]
        case .chef: ["....WWW.WWWW....", "...WWWWWWWWWW...", "...WWWWWWWWWW...", "....WWWWWWWW....", "....GGGGGGGG...."]
        case .viking: ["W..............W", "WW..GGGGGGGG..WW", ".WWGGGGGGGGGGWW.", "..GGGGYYYYGGGG.."]
        case .rei: ["...Y...YY...Y...", "...YY.YYYY.YY...", "...YYRYYYYNYY...", "...YYYYYYYYYY..."]
        case .robo: [".......RR.......", ".......GG.......", "....GGGGGGGG...."]
        case .cientista: [".W..WW.WW.WW..W.", "..WWWWWWWWWWWW.."]
        case .policial: ["....NNNNNNNN....", "...NNNNYYNNNN...", "...NNNNYYNNNN...", "..KKKKKKKKKKKK.."]
        case .apresentador: ["....KKKKKKKK....", "....KKKKKKKK....", "....RRRRRRRR....", "..KKKKKKKKKKKK.."]
        case .dj: ["....KKKKKKKK....", "...KK......KK..."]
        case .diretor: ["........SS......", "...SSSSSSSSSS...", "..SSSSSSSSSSSSS."]
        case .despertador: ["...YY......YY...", "..YYYY.KK.YYYY..", "...KKKKKKKKKK..."]
        case .programador: [".....VVVVVV.....", "...VVVVVVVVVV...", "..VVVVVVVVVVVV.."]
        case .faxineira: ["......CCCC......", "....CCCCCCCC....", "...CWCCWWCCWC...", "..CCCCCCCCCCCC.."]
        }
    }
    /// Linha do corpo (0 é o topo da cabeça) e o que pintar nela.
    var rosto: [(Int, String)] {
        switch self {
        case .pirata: [(1, "..KKKKKKKKKKKK.."), (2, "..........KKK..."), (3, "..........KKK...")]
        case .mago: [(5, "....WWWWWWWW...."), (6, "....WWWWWWWW...."), (7, "......WWWW......")]
        case .ninja: [(0, "..KKKKKKKKKKKK.."), (1, "..RRRRRRRRRRRRRR"), (4, "..KKKKKKKKKKKKR."), (5, "..KKKKKKKKKKKK.."), (6, "..KKKKKKKKKKKK.."), (7, "..KKKKKKKKKKKK..")]
        case .astronauta: [(0, ".WW..........WW."), (1, ".W............W."), (2, ".W............W."), (3, ".W............W."), (5, "..WWWWWWWWWWWW.."), (6, "..WWWRCYWWWWWW.."), (7, "..WWWWWWWWWWWW..")]
        case .cowboy: [(5, "..RRRRRRRRRRRR.."), (6, "....RRRRRRRR...."), (7, "......RRRR......")]
        case .detetive: [(1, "..........WWW..."), (2, "..........W.W..."), (3, "..........W.W..."), (4, "..........WWW..."), (5, "............Y..."), (6, "............Y...")]
        case .chef: [(5, "....KKK..KKK...."), (6, ".....KKKKKK....."), (7, "......RRRR......")]
        case .viking: [(5, "..MMMMMMMMMMMM.."), (6, "...MMMMMMMMMM..."), (7, ".....MMMMMM.....")]
        case .rei: [(5, "..RR........RR.."), (6, "..RRR..YY..RRR.."), (7, "..RRR......RRR..")]
        case .robo: [(1, "...KKKKKKKKKK..."), (2, "...KCCKKKKCCK..."), (3, "...KCCKKKKCCK..."), (6, "....GKGKGKGK....")]
        case .cientista: [(1, "...KKK....KKK..."), (2, "...K.KKKKKK.K..."), (3, "...K.K....K.K..."), (4, "...KKK....KKK..."), (6, "..WWWWWNNWWWWW.."), (7, "..WWWWWNNWWWWW..")]
        case .policial: [(5, "..NNNNNNNNNNNN.."), (6, "..NNNNNNNNYYNN.."), (7, "..NNNNNNNNYYNN..")]
        case .despertador: [(5, "....WWWWWWWW...."), (6, "....WWWKWWWW...."), (7, "....WWWKKKWW....")]
        case .apresentador: [(6, ".....RR..RR....."), (7, ".....RRRRRR.....")]
        case .dj: [(0, "..K..........K.."), (1, ".PP..........PP."), (2, ".PPP........PPP."), (3, ".PPP........PPP."), (4, ".PP..........PP."), (6, "......YYYY......"), (7, ".......YY.......")]
        // Óculos escuros e cachecol.
        case .diretor: [(1, "..KKKKKKKKKKKK.."), (2, "...KWKK..KWKK..."), (3, "...KKKK..KKKK..."), (6, "..CCCCCCCCCCCC.."), (7, "..........CCC...")]
        // O capuz e o computador aberto no colo.
        case .programador: [(0, "..VVVVVVVVVVVV.."), (1, "..VV........VV.."), (2, "..V..........V.."), (3, "..V..........V.."), (5, "..GGGGGGGGGGGG.."), (6, "..GKVVKVVVKKKG.."), (7, "..GKKKVVKKVVKG.."), (8, ".GGGGGGGGGGGGGG.")]
        // O avental e a vassoura.
        case .faxineira: [(0, "...............M"), (1, "...............M"), (2, "...............M"), (3, "...............M"), (4, "...............M"), (5, "..CCWWWWWWWWCC.M"), (6, "..CCWWWWWWWWCC.M"), (7, "..CCWSSWWSSWCCYY"), (8, "..............YY"), (9, "..............YY")]
        }
    }
}
