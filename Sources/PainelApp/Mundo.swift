import Foundation

/// O que o World precisa saber de cada agente.
struct Ficha: Equatable, Identifiable {
    enum Situacao: Equatable { case folga, trabalhando, esperando }
    /// Nome do agente; vazio para o Claude geral.
    let id: String
    let nome: String
    let fantasia: Fantasia
    var situacao: Situacao = .folga
    /// A conversa em andamento ou, na folga, a mais recente.
    var conversa: UUID?
    var titulo: String?
    /// Quantas tarefas estão em andamento ao mesmo tempo.
    var tarefas = 0
}

enum Atividade: CaseIterable {
    case mesa, telescopio, cadeira, churrasco, horta, leitura, estante, bateria, guitarra, microfone, teclado
    case videogame, fliperama, sinuca, pingue, geladeira, fogao, almoco, cama, pia, vaso, banho
    case sofa, lanche, esteira, peso, boxe, corda

    var texto: String {
        switch self {
        case .mesa: "Trabalhando"
        case .telescopio: "Olhando as estrelas"
        case .cadeira: "Tomando um ar no terraço"
        case .churrasco: "Cuidando do churrasco"
        case .horta: "Regando as plantas"
        case .leitura: "Lendo perto da lareira"
        case .estante: "Escolhendo um livro"
        case .bateria: "Tocando bateria"
        case .guitarra: "Tocando guitarra"
        case .microfone: "Cantando"
        case .teclado: "Tocando teclado"
        case .videogame: "Jogando videogame"
        case .fliperama: "Jogando no fliperama"
        case .sinuca: "Jogando sinuca"
        case .pingue: "Jogando pingue-pongue"
        case .geladeira: "Atacando a geladeira"
        case .fogao: "Cozinhando"
        case .almoco: "Comendo pizza"
        case .cama: "Dormindo"
        case .pia: "Escovando os dentes"
        case .vaso: "No banheiro"
        case .banho: "Tomando banho"
        case .sofa: "Descansando na recepção"
        case .lanche: "Escolhendo um lanche"
        case .esteira: "Correndo na esteira"
        case .peso: "Levantando peso"
        case .boxe: "Treinando boxe"
        case .corda: "Pulando corda"
        }
    }
    var caminho: String {
        switch self {
        case .mesa: "Correndo para a mesa"
        case .telescopio, .cadeira, .churrasco, .horta: "Indo para o terraço"
        case .leitura, .estante: "Indo para a biblioteca"
        case .bateria, .guitarra, .microfone, .teclado: "Indo tocar um som"
        case .videogame, .fliperama: "Indo jogar videogame"
        case .sinuca, .pingue: "Indo para a sala de jogos"
        case .geladeira, .fogao, .almoco: "Indo para a cozinha"
        case .cama: "Indo dormir um pouco"
        case .pia, .vaso, .banho: "Indo ao banheiro"
        case .sofa, .lanche: "Indo para a recepção"
        case .esteira, .peso, .boxe, .corda: "Indo para a academia"
        }
    }
    /// Quanto tempo a pessoa fica, em segundos.
    var duracao: ClosedRange<Double> {
        switch self {
        case .cama: 35...70
        case .vaso, .pia, .geladeira, .lanche, .estante: 9...16
        case .mesa: 0...0
        default: 18...40
        }
    }
    var emDupla: Bool { [.sinuca, .pingue, .videogame, .almoco, .sofa, .cadeira, .leitura].contains(self) }
    /// Quantos pixels acima do chão ficam os pés.
    var altura: Int {
        switch self {
        case .sofa, .videogame, .bateria, .esteira: 3
        case .mesa, .cama, .cadeira, .leitura: 2
        case .almoco, .vaso: 1
        default: 0
        }
    }
    /// Lugares que viram mesa improvisada quando todas estão ocupadas.
    var aceitaNotebook: Bool { [.almoco, .leitura, .sofa, .cadeira].contains(self) }
}

struct Vaga: Equatable, Identifiable {
    let id: Int
    let tipo: Atividade
    let andar: Int
    let x: Int
    /// Olha para a esquerda.
    var espelho = false
}

/// Sorteio com semente: a mesma semente repete a mesma história, o que permite testar.
struct Sorteio: RandomNumberGenerator {
    private var estado: UInt64
    init(_ semente: UInt64) { estado = semente }
    mutating func next() -> UInt64 {
        estado &+= 0x9E37_79B9_7F4A_7C15
        var z = estado
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct Morador: Identifiable {
    enum Fase: Equatable {
        case andando
        case elevador(desde: Double, ate: Double, destino: Int)
        case fazendo(desde: Double, ate: Double)
    }
    var ficha: Ficha
    var andar = 0
    var x = 0.0
    var paraEsquerda = false
    var fase = Fase.andando
    /// Lugar reservado; sem ele, a pessoa só passeia.
    var vaga: Vaga?
    var destino = (andar: 0, x: 0.0)
    var indoEmbora = false
    var ultima: Atividade?
    /// Comemora o fim do trabalho até este instante.
    var festa = 0.0
    var id: String { ficha.id }

    var parado: Bool { if case .fazendo = fase { true } else { false } }
    var ocupado: Bool { ficha.situacao != .folga }

    func fazendo(_ agora: Double) -> String {
        if indoEmbora { return "Indo embora" }
        if parado {
            switch ficha.situacao {
            case .trabalhando: return ficha.tarefas > 1 ? "Trabalhando em \(ficha.tarefas) tarefas" : "Trabalhando"
            case .esperando: return "Esperando sua resposta"
            case .folga: return agora < festa ? "Terminou o trabalho!" : vaga?.tipo.texto ?? "Passeando pelo prédio"
            }
        }
        return ocupado ? Atividade.mesa.caminho : vaga?.tipo.caminho ?? "Passeando pelo prédio"
    }
}

/// A vida no prédio: quem está em qual lugar e para onde vai. Não desenha nada.
@MainActor final class Mundo {
    private(set) var moradores: [Morador] = []
    private(set) var agora = 0.0
    private var sorteio: Sorteio
    private var recebidas: [Ficha]?

    static let passo = 1.0 / 20, andando = 20.0, correndo = 52.0
    /// Tempo para a porta do elevador abrir ou fechar.
    static let porta = 0.4

    init(semente: UInt64 = .random(in: .min ... .max)) { sorteio = Sorteio(semente) }

    // MARK: quem mora aqui

    /// Recebe a situação atual dos agentes. Na primeira vez todos já aparecem em seus lugares.
    func atualizar(_ fichas: [Ficha]) {
        guard fichas != recebidas else { return }
        for i in moradores.indices where !fichas.contains(where: { $0.id == moradores[i].id }) && !moradores[i].indoEmbora {
            moradores[i].indoEmbora = true; moradores[i].ficha.situacao = .folga; moradores[i].vaga = nil
            partir(i, para: (0, Double(Predio.rua)))
        }
        for f in fichas {
            guard let i = moradores.firstIndex(where: { $0.id == f.id }) else { chegar(f); continue }
            let antes = moradores[i].ficha.situacao, voltou = moradores[i].indoEmbora
            moradores[i].ficha = f; moradores[i].indoEmbora = false
            let ocupado = f.situacao != .folga
            guard ocupado != (antes != .folga) || voltou else { continue }
            if !ocupado, !voltou, moradores[i].parado {
                // Comemora na mesa antes de sair para a folga.
                moradores[i].festa = agora + 1.8; moradores[i].fase = .fazendo(desde: agora, ate: agora + 1.8)
            } else { decidir(i) }
        }
        recebidas = fichas
    }
    /// Sem animação: leva cada um direto para o seu lugar.
    func assentar() {
        moradores.removeAll(where: \.indoEmbora)
        for i in moradores.indices {
            // O tempo não passa, então a comemoração não acabaria sozinha.
            if !moradores[i].ocupado, moradores[i].festa > agora { moradores[i].festa = 0; decidir(i) }
            guard !moradores[i].parado else { continue }
            moradores[i].andar = moradores[i].destino.andar; moradores[i].x = moradores[i].destino.x
            assumir(i)
        }
    }

    private func chegar(_ f: Ficha) {
        var m = Morador(ficha: f)
        m.x = Double(Predio.rua)
        moradores.append(m)
        let i = moradores.count - 1
        decidir(i)
        guard recebidas == nil else { return }
        moradores[i].andar = moradores[i].destino.andar; moradores[i].x = moradores[i].destino.x
        assumir(i)
        // Cada um está num ponto diferente do que faz, para não saírem todos juntos.
        if case .fazendo(_, let ate) = moradores[i].fase, !moradores[i].ocupado {
            moradores[i].fase = .fazendo(desde: agora - 5, ate: agora + 2 + (ate - agora) * Double.random(in: 0...1, using: &sorteio))
        }
    }

    // MARK: escolhas

    private func livre(_ v: Vaga, menos i: Int) -> Bool { !moradores.indices.contains { $0 != i && moradores[$0].vaga == v } }

    private func decidir(_ i: Int) {
        let vaga = moradores[i].ocupado ? mesa(i) : folga(i)
        if let v = moradores[i].vaga { moradores[i].ultima = v.tipo }
        moradores[i].vaga = vaga
        if let vaga { return partir(i, para: (vaga.andar, Double(vaga.x))) }
        if moradores[i].ocupado {
            // Todas as mesas cheias: trabalha de pé, cada um no seu canto do escritório.
            let ordem = moradores.indices.filter { moradores[$0].ocupado && moradores[$0].vaga == nil }.firstIndex(of: i) ?? 0
            return partir(i, para: (Predio.escritorio, Double(14 + ordem % 17 * 17)))
        }
        // Sem lugar livre, passeia por um andar qualquer.
        partir(i, para: (Int.random(in: 0..<Predio.terraco, using: &sorteio), Double(Int.random(in: 14...(Predio.largura - 14), using: &sorteio))))
    }
    private func mesa(_ i: Int) -> Vaga? {
        // Cada um tem a sua mesa de costume; se já houver alguém nela, usa a primeira livre.
        let mesas = Predio.vagas.filter { $0.tipo == .mesa }
        let ordem = moradores.map(\.id).sorted().firstIndex(of: moradores[i].id) ?? 0
        let minha = mesas[ordem % mesas.count]
        if livre(minha, menos: i) { return minha }
        return mesas.first { livre($0, menos: i) } ?? Predio.vagas.first { $0.tipo.aceitaNotebook && livre($0, menos: i) }
    }
    private func folga(_ i: Int) -> Vaga? {
        let livres = Predio.vagas.filter { $0.tipo != .mesa && $0.tipo != moradores[i].ultima && $0.tipo != moradores[i].vaga?.tipo && livre($0, menos: i) }
        let pesos = livres.map { v in
            // Quem está sozinho num jogo de dois costuma ganhar companhia.
            v.tipo.emDupla && moradores.contains { $0.id != moradores[i].id && $0.vaga?.tipo == v.tipo && !$0.ocupado } ? 5.0 : 1.0
        }
        var alvo = Double.random(in: 0..<max(pesos.reduce(0, +), 1), using: &sorteio)
        for (v, p) in zip(livres, pesos) { alvo -= p; if alvo < 0 { return v } }
        return livres.last
    }

    private func partir(_ i: Int, para d: (Int, Double)) {
        moradores[i].destino = (d.0, d.1)
        // Dentro do elevador só muda o andar pedido, se ainda der tempo.
        if case .elevador(let desde, let ate, _) = moradores[i].fase {
            if agora < ate - Self.porta { moradores[i].fase = .elevador(desde: desde, ate: ate, destino: d.0) }
            return
        }
        moradores[i].fase = .andando
    }
    private func assumir(_ i: Int) {
        let v = moradores[i].vaga
        moradores[i].paraEsquerda = v?.espelho ?? moradores[i].paraEsquerda
        // De pé, olha de vez em quando se já há mesa livre.
        let tempo = moradores[i].ocupado ? (v == nil ? 4 : .infinity) : Double.random(in: v?.tipo.duracao ?? 3...8, using: &sorteio)
        moradores[i].fase = .fazendo(desde: agora, ate: agora + tempo)
    }

    // MARK: o tempo passa

    /// Avança em passos curtos. Depois de uma pausa longa continua de onde parou, sem correr atrás do tempo perdido.
    func avancar(_ segundos: Double) {
        var falta = min(max(segundos, 0), 0.5)
        while falta > 0.0001 { let d = min(falta, Self.passo); passar(d); falta -= d }
    }

    private func passar(_ dt: Double) {
        agora += dt
        for i in moradores.indices {
            switch moradores[i].fase {
            case .fazendo(_, let ate): if agora >= ate { decidir(i) }
            case .elevador(_, let ate, let andar):
                if agora >= ate { moradores[i].andar = andar; moradores[i].fase = .andando }
            case .andando: andar(i, dt)
            }
        }
        moradores.removeAll { $0.indoEmbora && $0.andar == 0 && $0.parado }
    }
    private func andar(_ i: Int, _ dt: Double) {
        let m = moradores[i], muda = m.andar != m.destino.andar
        let alvo = muda ? Double(Predio.elevador) : m.destino.x
        let anda = (m.ocupado ? Self.correndo : Self.andando) * dt
        if abs(alvo - m.x) > anda {
            moradores[i].paraEsquerda = alvo < m.x
            moradores[i].x += alvo < m.x ? -anda : anda
            return
        }
        moradores[i].x = alvo
        if muda {
            let viagem = Self.porta * 2 + 0.25 + Double(abs(m.andar - m.destino.andar)) * 0.3
            moradores[i].fase = .elevador(desde: agora, ate: agora + viagem, destino: m.destino.andar)
        } else { assumir(i) }
    }

    // MARK: para quem desenha

    /// Quanto a porta do elevador está aberta neste andar, de 0 a 1.
    func portaDoElevador(_ andar: Int) -> Double {
        moradores.reduce(0) { maior, m in
            switch m.fase {
            case .elevador(let desde, let ate, let destino):
                let fechando = m.andar == andar ? 1 - (agora - desde) / Self.porta : 0
                let abrindo = destino == andar ? 1 - (ate - agora) / Self.porta : 0
                return max(maior, min(max(fechando, abrindo, 0), 1))
            case .andando:
                let d = abs(m.x - Double(Predio.elevador))
                // Abre para quem chega e fica aberta enquanto a pessoa sai.
                return m.andar == andar && (m.andar != m.destino.andar || d < 14) ? max(maior, min(max(1.6 - d / 12, 0), 1)) : maior
            case .fazendo: return maior
            }
        }
    }
    /// Falso só enquanto a porta do elevador está fechada com a pessoa dentro.
    func aparece(_ m: Morador) -> Bool {
        guard case .elevador(let desde, let ate, _) = m.fase else { return true }
        return agora < desde + Self.porta || agora > ate - Self.porta
    }
    /// Andar em que a pessoa aparece, contando a chegada do elevador.
    func andarVisivel(_ m: Morador) -> Int {
        if case .elevador(_, let ate, let destino) = m.fase, agora > ate - Self.porta { destino } else { m.andar }
    }
}
