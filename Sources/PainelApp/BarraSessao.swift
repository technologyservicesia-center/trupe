import PainelCore
import SwiftUI

extension ModeloPainel {
    /// Pergunta ao Claude Code quanto do plano ainda resta. Sem resposta, fica o último valor.
    func lerUso() async {
        guard let executavel, logado == true, !lendoUso, Date().timeIntervalSince(lidoUso) > 60 else { return }
        // Cada leitura abre um processo: alternar de janela não pode abrir um atrás do outro.
        lendoUso = true; lidoUso = Date(); defer { lendoUso = false }
        let d = try? await Executor.rodar(executavel, UsoClaude.argumentos, ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario),
                                          pasta: armazem.raiz.appending(path: "vazia"), entrada: UsoClaude.pedido, limite: .seconds(20))
        // A pessoa pode ter saído da conta enquanto a resposta vinha.
        if logado == true, let u = d.flatMap(UsoClaude.ler) { uso = u }
    }
}

/// O que a linha do alto conta agora.
struct Resumo: Equatable {
    var trabalhando = 0, espera: UUID?, esperando = 0, tarefa: String?, hoje = 0
}

extension ModeloPainel {
    func resumo(_ agora: Date) -> Resumo {
        var r = Resumo()
        for c in ativos {
            // `carregado`, e não `estado`: aqui não se lê histórico do disco.
            let e = carregado(c.id)
            if e?.pedidos.isEmpty == false { r.esperando += 1; r.espera = r.espera ?? c.id } else if e?.ocupado == true { r.trabalhando += 1 }
            if Calendar.current.isDate(c.atualizado, inSameDayAs: agora) { r.hoje += 1 }
        }
        let g = Relogio.doMac
        r.tarefa = agenda.tarefas.filter(\.ativa).compactMap { g.proxima($0.horario, depoisDe: agora, feita: $0.feita)?.quando }.min().map { g.dizer($0, agora: agora) }
        return r
    }
}

/// A linha do alto, a mesma em todas as telas: o que acontece agora na Trupe e quanto resta do Claude, com a mesma distância entre os itens.
struct BarraSessao: View {
    /// Com uma cena cobrindo a tela, só a sessão: o resto taparia o desenho.
    var so = false
    /// A data já está em cima do nome da Trupe, com o menu aberto.
    var comData = false
    @Environment(ModeloPainel.self) private var m
    @Environment(\.festa) private var festa
    private static let partes = 10
    enum Item: Hashable { case data, festa, trabalho, espera, tarefa, hoje, semana, renova, sessao }

    static func cor(_ resta: Int) -> Color { resta > 30 ? Tema.verde : resta > 10 ? Tema.amarelo : Tema.vermelho }
    /// Só fica vazia de verdade quando acabou.
    static func acesas(_ resta: Int) -> Int { resta <= 0 ? 0 : max(1, Int((Double(min(resta, 100)) / 100 * Double(partes)).rounded())) }
    static func explicacao(_ u: UsoClaude, _ agora: Date) -> String {
        let br = Locale(identifier: "pt_BR")
        var t = "Resta \(u.sessao.resta(agora))% da sessão do Claude."
        if let r = u.sessao.renova, r > agora { t += " Renova às \(r.formatted(.dateTime.hour().minute().locale(br)))." }
        if let s = u.semana {
            t += "\nNa semana, resta \(s.resta(agora))%."
            if let r = s.renova, r > agora { t += " Renova \(r.formatted(.dateTime.weekday(.wide).hour().minute().locale(br)))." }
        }
        return t
    }
    /// "Ter, 29 dez · 14:32"
    static func data(_ d: Date) -> String {
        let br = Locale(identifier: "pt_BR"), c = Calendar.current.dateComponents([.weekday, .day, .hour, .minute], from: d)
        let mes = d.formatted(.dateTime.month(.abbreviated).locale(br)).replacing(".", with: "")
        return "\(Horario.dias[(c.weekday ?? 1) - 1].prefix(3).capitalized), \(c.day ?? 1) \(mes) · " + String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    /// O que mostrar, da esquerda para a direita, e o que sai primeiro quando não cabe. Quem espera a pessoa e a sessão nunca saem.
    static func itens(_ r: Resumo, _ u: UsoClaude?, _ agora: Date, so: Bool, comData: Bool, festa: Bool = false) -> (todos: [Item], saem: [Item]) {
        let acabando = (u?.semana?.resta(agora) ?? 100) <= 20
        let doClaude: [Item] = (u?.semana != nil && (!so || acabando) ? [.semana] : []) + (!so && (u?.sessao.renova).map { $0 > agora } == true ? [.renova] : []) + (u != nil ? [.sessao] : [])
        if so { return (doClaude, []) }
        let todos: [Item] = (comData ? [.data] : []) + (festa ? [.festa] : []) + (r.espera != nil ? [.espera] : []) + [.trabalho, .tarefa, .hoje] + doClaude
        return (todos, ([.hoje, .renova, .festa, .data] + (acabando ? [] : [.semana]) + [.tarefa, .trabalho]).filter(todos.contains))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { linha in
            let r = m.resumo(linha.date), u = m.logado == true ? m.uso : nil, (todos, saem) = Self.itens(r, u, linha.date, so: so, comData: comData, festa: festa != nil)
            ViewThatFits(in: .horizontal) {
                ForEach(0...saem.count, id: \.self) { n in
                    let ficam = todos.filter { !saem.prefix(n).contains($0) }
                    HStack(spacing: 0) {
                        if ficam.count == 1 || so { Spacer(minLength: 0) }
                        ForEach(ficam, id: \.self) { i in
                            if i != ficam.first { if so { Color.clear.frame(width: 16, height: 1) } else { Spacer(minLength: 22) } }
                            item(i, r, u, linha.date)
                        }
                    }
                }
            }.font(Tema.corpo(11)).lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing).frame(height: 16)
        }
    }

    @ViewBuilder private func item(_ i: Item, _ r: Resumo, _ u: UsoClaude?, _ agora: Date) -> some View {
        switch i {
        case .data: Text(Self.data(agora)).foregroundStyle(Tema.apagado).fixedSize()
        case .festa: botao(festa?.saudacao ?? "", Tema.amarelo, "Ver a Trupe enfeitada") { m.viagens += 1; m.tela = .mundo }
        case .espera: botao(r.esperando == 1 ? "1 precisa de você" : "\(r.esperando) precisam de você", Tema.amarelo, "Abrir a conversa que espera você") { if let c = r.espera { m.tela = .canal(c) } }
        case .trabalho: botao(r.trabalhando == 0 ? "Ninguém trabalhando" : "\(r.trabalhando) trabalhando", r.trabalhando == 0 ? nil : Tema.laranja, "Ver o escritório da Trupe") { m.viagens += 1; m.tela = .mundo }
        case .tarefa: botao(r.tarefa.map { "Próxima tarefa: \($0.prefix(1).lowercased())\($0.dropFirst())" } ?? "Nenhuma tarefa marcada", nil, "Abrir as tarefas agendadas") { m.entrarNasTarefas() }
        case .hoje: Text(r.hoje == 1 ? "1 conversa hoje" : "\(r.hoje) conversas hoje").foregroundStyle(Tema.apagado).fixedSize()
        case .semana: let s = u?.semana?.resta(agora) ?? 100; doClaude(u, agora) { Text("Semana").foregroundStyle(Tema.apagado); Text("\(s)%").foregroundStyle(s <= 20 ? Self.cor(min(s, 30)) : Self.cor(s)) }
        case .renova: doClaude(u, agora) { Text("Renova às \(u?.sessao.renova?.formatted(.dateTime.hour().minute().locale(Locale(identifier: "pt_BR"))) ?? "")").foregroundStyle(Tema.apagado) }
        case .sessao:
            let resta = u?.sessao.resta(agora) ?? 0
            doClaude(u, agora) {
                Text("Sessão").foregroundStyle(Tema.apagado)
                HStack(spacing: 2) { ForEach(0..<Self.partes, id: \.self) { k in Rectangle().fill(k < Self.acesas(resta) ? Self.cor(resta) : Tema.linha).frame(width: 8, height: 8) } }
                Text("\(resta)%").foregroundStyle(Self.cor(resta)).frame(minWidth: 32, alignment: .trailing)
            }
        }
    }
    private func doClaude(_ u: UsoClaude?, _ agora: Date, @ViewBuilder _ miolo: () -> some View) -> some View {
        let t = u.map { Self.explicacao($0, agora) } ?? ""
        return HStack(spacing: 8, content: miolo).fixedSize().contentShape(Rectangle()).help(t).accessibilityElement(children: .ignore).accessibilityLabel(t)
    }
    /// Com cor, um quadradinho na frente chama a atenção.
    private func botao(_ t: String, _ cor: Color?, _ ajuda: String, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(spacing: 6) { if let cor { Rectangle().fill(cor).frame(width: 7, height: 7) }; Text(t).foregroundStyle(cor ?? Tema.apagado) }.fixedSize().frame(height: 16).contentShape(Rectangle())
        }.buttonStyle(.plain).pointerStyle(.link).help(ajuda)
    }
}
