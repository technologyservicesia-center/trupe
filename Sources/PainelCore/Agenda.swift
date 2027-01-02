import Foundation

public enum Repeticao: String, Codable, Sendable, CaseIterable {
    case manual, hora, dia, uteis, semana
    public var nome: String { switch self { case .manual: "Manual"; case .hora: "De hora em hora"; case .dia: "Todo dia"; case .uteis: "Dias úteis"; case .semana: "Toda semana" } }
    /// Só estas usam o horário escolhido.
    public var temHora: Bool { self != .manual && self != .hora }
}

/// De quanto em quanto tempo uma tarefa roda. `diaSemana`: 1 é domingo, como no `Calendar`.
public struct Horario: Codable, Sendable, Equatable {
    public var repete: Repeticao, hora: Int, minuto: Int, diaSemana: Int
    public init(_ repete: Repeticao, hora: Int = 9, minuto: Int = 0, diaSemana: Int = 2) { self.repete = repete; self.hora = hora; self.minuto = minuto; self.diaSemana = diaSemana }
    public static let dias = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"]

    /// "às 9:00"; uma hora é "à 1:00".
    public static func asHoras(_ h: Int, _ m: Int) -> String { "\(h == 1 ? "à" : "às") \(h):\(m < 10 ? "0" : "")\(m)" }
    public var texto: String {
        let t = Self.asHoras(hora, minuto)
        switch repete {
        case .manual: return "Só quando você mandar"
        case .hora: return "De hora em hora"
        case .dia: return "Todo dia \(t)"
        case .uteis: return "Dias úteis \(t)"
        case .semana: return "\([1, 7].contains(diaSemana) ? "Todo" : "Toda") \(Self.dias.indices.contains(diaSemana - 1) ? Self.dias[diaSemana - 1] : "semana") \(t)"
        }
    }
    /// "9", "9:30", "9h30", "0930" e "9 h". Nulo quando não é uma hora do dia.
    public static func ler(_ t: String) -> (hora: Int, minuto: Int)? {
        let s = t.lowercased().filter { !$0.isWhitespace }
        guard let m = s.wholeMatch(of: /([0-9]{1,2})(?:[:h.]?([0-9]{2})|[:h])?(?:min|m)?/), let h = Int(m.1), let n = m.2.map({ Int($0) }) ?? 0, h < 24, n < 60 else { return nil }
        return (h, n)
    }
}

/// Uma vez em que a tarefa rodou, ou deveria ter rodado.
public struct Rodada: Codable, Sendable, Equatable, Identifiable {
    public enum Fim: String, Codable, Sendable { case certo, parou, pulou }
    public let id: UUID
    public var quando: Date
    /// O horário a que ela corresponde. Nulo quando a pessoa mandou rodar.
    public let marcada: Date?
    public let canal: UUID?
    /// Nulo enquanto está em andamento.
    public var fim: Fim?
    public var motivo: String?
    public init(quando: Date, marcada: Date? = nil, canal: UUID? = nil, fim: Fim? = nil, motivo: String? = nil) { id = UUID(); self.quando = quando; self.marcada = marcada; self.canal = canal; self.fim = fim; self.motivo = motivo }
}

/// Um pedido com horário. Só a pessoa cria, pela tela.
public struct TarefaAgendada: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var nome: String, pedido: String
    public var agente: String?
    public var pasta: String
    public var modo: ModoPermissao
    public var horario: Horario
    public var pausada = false
    /// A chave da última vez atendida (`Vez.chave`), e nunca a próxima vez: assim fuso, horário de verão e app reaberto não repetem nem perdem nada.
    public var feita: Int
    public let criada: Date
    /// A mais nova vem primeiro.
    public private(set) var rodadas: [Rodada] = []
    public init(id: UUID = UUID(), nome: String, pedido: String, agente: String?, pasta: String, modo: ModoPermissao, horario: Horario, feita: Int, criada: Date) {
        self.id = id; self.nome = nome; self.pedido = pedido; self.agente = agente; self.pasta = pasta; self.modo = modo; self.horario = horario; self.feita = feita; self.criada = criada
    }
    public var andamento: Rodada? { rodadas.first { $0.fim == nil } }
    /// Tem uma próxima vez.
    public var ativa: Bool { !pausada && horario.repete != .manual }
    public mutating func anotar(_ r: Rodada) { rodadas = Array(([r] + rodadas).prefix(50)) }
    public mutating func terminar(_ id: UUID, _ fim: Rodada.Fim, _ motivo: String? = nil) {
        guard let i = rodadas.firstIndex(where: { $0.id == id }) else { return }
        rodadas[i].fim = fim; rodadas[i].motivo = motivo ?? rodadas[i].motivo
    }
    public mutating func explicar(_ id: UUID, _ motivo: String) { if let i = rodadas.firstIndex(where: { $0.id == id }) { rodadas[i].motivo = motivo } }
    /// A vez anterior ainda não acabou. Várias seguidas viram uma linha só.
    public mutating func pular(_ v: Vez) {
        feita = v.chave
        if rodadas.first?.fim == .pulou { rodadas.removeFirst() }
        anotar(Rodada(quando: v.quando, marcada: v.quando, fim: .pulou, motivo: "A vez anterior ainda não tinha acabado."))
    }
}

/// Um horário marcado. A chave é a data local (20261229) ou, de hora em hora, o número da hora: ela só cresce e não depende do fuso.
public struct Vez: Sendable, Equatable { public let quando: Date, chave: Int; public init(quando: Date, chave: Int) { self.quando = quando; self.chave = chave } }

/// As contas de quando cada tarefa roda. O calendário vem de fora para os testes.
public struct Relogio: Sendable {
    private let c: Calendar
    public init(_ c: Calendar) { self.c = c }
    /// Lido a cada uso: a pessoa pode viajar com o app aberto.
    public static var doMac: Relogio { var c = Calendar(identifier: .gregorian); c.timeZone = .autoupdatingCurrent; return Relogio(c) }

    /// A vez do dia que fica `n` dias depois de `base`. Parte do meio-dia: a meia-noite não existe em todo dia.
    private func dia(_ base: Date, _ n: Int, _ h: Horario) -> Vez? {
        guard (0..<24).contains(h.hora), (0..<60).contains(h.minuto), let meio = c.date(bySettingHour: 12, minute: 0, second: 0, of: base), let d = c.date(byAdding: .day, value: n, to: meio) else { return nil }
        let p = c.dateComponents([.year, .month, .day, .weekday], from: d)
        guard let ano = p.year, let mes = p.month, let doMes = p.day, let semana = p.weekday else { return nil }
        if h.repete == .uteis, !(2...6).contains(semana) { return nil }
        if h.repete == .semana, semana != h.diaSemana { return nil }
        // Uma hora que não existe, no começo do horário de verão, vira a seguinte; uma que acontece duas vezes vale na primeira.
        guard let q = c.date(bySettingHour: h.hora, minute: h.minuto, second: 0, of: d, matchingPolicy: .nextTime, repeatedTimePolicy: .first) else { return nil }
        return Vez(quando: q, chave: ano * 10_000 + mes * 100 + doMes)
    }
    /// A hora cheia no relógio da pessoa: há fusos de meia hora.
    private func hora(_ t: Date) -> Vez {
        let f = TimeInterval(c.timeZone.secondsFromGMT(for: t)), q = floor((t.timeIntervalSince1970 + f) / 3600) * 3600 - f
        return Vez(quando: Date(timeIntervalSince1970: q), chave: Int(floor(q / 3600)))
    }
    public func ultima(_ h: Horario, ate: Date) -> Vez? {
        switch h.repete {
        case .manual: nil
        case .hora: hora(ate)
        case .dia, .uteis, .semana: (0...7).lazy.compactMap { dia(ate, -$0, h) }.first { $0.quando <= ate }
        }
    }
    public func proxima(_ h: Horario, depoisDe t: Date, feita: Int = .min) -> Vez? {
        switch h.repete {
        case .manual: return nil
        case .hora:
            let v = hora(t), n = feita > v.chave && feita - v.chave < 1000 ? feita - v.chave + 1 : 1
            return Vez(quando: v.quando.addingTimeInterval(3600 * Double(n)), chave: v.chave + n)
        case .dia, .uteis, .semana: return (0...16).lazy.compactMap { dia(t, $0, h) }.first { $0.quando > t && $0.chave > feita }
        }
    }
    /// A vez que já passou e ainda não foi atendida. Vários dias com o Mac desligado contam uma só.
    public func vencida(_ t: TarefaAgendada, em agora: Date) -> Vez? {
        guard t.ativa, let u = ultima(t.horario, ate: agora), u.chave > t.feita else { return nil }
        // Ligar o Mac às 8:55 não roda a de ontem para rodar a de hoje cinco minutos depois.
        if agora.timeIntervalSince(u.quando) > 600, let p = proxima(t.horario, depoisDe: agora), p.quando.timeIntervalSince(agora) < 1800 { return nil }
        return u
    }
    /// O relógio do Mac já esteve adiantado: sem voltar a marca, a tarefa ficaria calada até lá.
    public func acertada(_ t: TarefaAgendada, em agora: Date) -> Int {
        guard let p = proxima(t.horario, depoisDe: agora), t.feita > p.chave else { return t.feita }
        return ultima(t.horario, ate: agora)?.chave ?? 0
    }
    /// "Hoje às 15:00", "Amanhã às 9:00", "Segunda, 5 de janeiro, às 9:00".
    public func dizer(_ d: Date, agora: Date) -> String {
        let p = c.dateComponents([.month, .day, .weekday, .hour, .minute], from: d), h = Horario.asHoras(p.hour ?? 0, p.minute ?? 0)
        let n = c.dateComponents([.day], from: c.startOfDay(for: agora), to: c.startOfDay(for: d)).day ?? 99
        if let perto = [-1: "Ontem", 0: "Hoje", 1: "Amanhã"][n] { return "\(perto) \(h)" }
        let meses = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"], s = Horario.dias[(p.weekday ?? 1) - 1]
        return "\(s.prefix(1).uppercased())\(s.dropFirst()), \(p.day ?? 1)\(p.day == 1 ? "º" : "") de \(meses[(p.month ?? 1) - 1]), \(h)"
    }
}
