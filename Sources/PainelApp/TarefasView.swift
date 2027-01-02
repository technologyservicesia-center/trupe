import PainelCore
import SwiftUI

/// A sala das tarefas agendadas: a lista, uma tarefa aberta e o formulário, sem janelinha por cima.
struct TarefasView: View {
    @Environment(ModeloPainel.self) private var m
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    private var entrando: Bool { m.agenda.vista != m.visitas && !semMovimento }
    var body: some View {
        sala.disabled(entrando)
            .overlay { if entrando { DespertadorTocando { withAnimation(.easeOut(duration: 0.25)) { m.agenda.vista = m.visitas } }.id(m.visitas) } }
            .onChange(of: m.visitas, initial: true) { if semMovimento { m.agenda.vista = m.visitas } }
    }
    @ViewBuilder private var sala: some View {
        let k = m.agenda
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Bichinho(fantasia: .despertador, humor: m.avisoAgenda.cor == Tema.amarelo ? .chamando : m.avisoAgenda.cor != nil ? .pensando : .parado, ponto: 3)
                TituloPixel("Tarefas agendadas").frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 24).topoPixel()
            VStack(alignment: .leading, spacing: 16) {
                if m.logado == false { faixa("Entre na sua conta do Claude para as tarefas rodarem.", Tema.amarelo) }
                if let r = k.recado, k.rascunho == nil { faixa(r, Tema.amarelo) }
                if k.rascunho != nil { FormularioTarefa() }
                // Sem reler a hora, "Amanhã" ficaria velho depois da meia-noite.
                else { TimelineView(.periodic(from: .now, by: 30)) { t in VStack(alignment: .leading, spacing: 16) { if let x = k.tarefa(k.aberta) { TarefaAberta(tarefa: x, agora: t.date) } else { ListaDeTarefas(agora: t.date) } } } }
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    private func faixa(_ t: String, _ cor: Color) -> some View {
        Text(t).fixedSize(horizontal: false, vertical: true).padding(14).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(borda: cor)
    }
}

/// O que dizer de uma tarefa agora, e em que cor.
@MainActor private func dizer(_ t: TarefaAgendada, _ m: ModeloPainel, _ agora: Date) -> (texto: String, cor: Color) {
    let r = Relogio.doMac
    switch m.situacao(t, agora, r) {
    case .espera: return ("Precisa de você", Tema.amarelo)
    case .rodando: return ("Rodando…", Tema.laranja)
    case .comecando: return ("Vai começar", Tema.laranja)
    case .pausada: return ("Pausada", Tema.apagado)
    case .manual: return (t.horario.texto, Tema.apagado)
    case .parou, .ativa:
        let p = r.proxima(t.horario, depoisDe: agora, feita: t.feita).map { r.dizer($0.quando, agora: agora) } ?? t.horario.texto
        return m.situacao(t, agora, r) == .parou ? ("Parou. \(p)", Tema.vermelho) : (p, Tema.verde)
    }
}

/// Os mesmos botões na lista e na tarefa aberta.
private struct BotoesTarefa: View {
    let tarefa: TarefaAgendada
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let id = tarefa.id
        HStack(spacing: 2) {
            BotaoIcone(icone: .tocar, nome: tarefa.andamento == nil ? "Rodar agora" : "Já está rodando") { m.rodar(id) }.disabled(tarefa.andamento != nil)
            if tarefa.horario.repete != .manual {
                if tarefa.pausada { BotaoIcone(icone: .voltar, nome: "Retomar") { m.pausar(id, false) } } else { BotaoIcone(icone: .pausar, nome: "Pausar") { m.pausar(id, true) } }
            }
            BotaoIcone(icone: .lapis, nome: "Editar") { m.editarTarefa(id) }
            BotaoIcone(icone: .lixeira, nome: "Excluir") { m.pedirExclusao(id) }
        }.fixedSize()
    }
}

private struct ListaDeTarefas: View {
    let agora: Date
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let l = m.agenda.tarefas
        HStack(spacing: 14) {
            Text("Rodam com a Trupe aberta e o Mac acordado. O que passar nesse meio-tempo roda uma vez quando você voltar.").font(Tema.corpo(12)).foregroundStyle(Tema.apagado)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button("+ Nova tarefa") { m.novaTarefa() }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize()
        }
        ListaDeItens(itens: l, pesquisa: "Pesquisar tarefa", vazio: "Nenhuma tarefa ainda. Conte o que quer e de quanto em quanto tempo, e a Trupe abre a conversa na hora marcada.", alto: 56, sala: .despertador,
                     texto: { "\($0.nome) \($0.pedido) \($0.agente ?? "geral") \(m.nomePasta($0.pasta)) \($0.horario.texto)" }, conta: { $0 == 1 ? "1 tarefa" : "\($0) tarefas" }) { linha($0) }
    }
    private func linha(_ t: TarefaAgendada) -> some View {
        let d = dizer(t, m, agora), sobre = [t.horario.texto, t.agente ?? "geral", m.nomePasta(t.pasta)].joined(separator: " · ")
        return HStack(spacing: 12) {
            Button { m.agenda.aberta = t.id; m.agenda.recado = nil } label: {
                HStack(spacing: 12) {
                    Rectangle().fill(d.cor).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.nome).fontWeight(.semibold).lineLimit(1)
                        Text(sobre).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if t.horario.repete != .manual || t.andamento != nil { Text(d.texto).font(Tema.corpo(12)).foregroundStyle(d.cor == Tema.verde ? Tema.texto : d.cor).lineLimit(1).layoutPriority(1) }
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            BotoesTarefa(tarefa: t)
        }.padding(.leading, 14).padding(.trailing, 8).frame(maxHeight: .infinity).caixaPixel(Tema.painel, degrau: 3).help(t.nome)
    }
}

private struct TarefaAberta: View {
    let tarefa: TarefaAgendada, agora: Date
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let d = dizer(tarefa, m, agora)
        HStack(spacing: 12) {
            Button { m.agenda.aberta = nil; m.agenda.recado = nil } label: { SetaPixel().fill(Tema.laranja).frame(width: 10, height: 14).padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).help("Voltar").accessibilityLabel("Voltar para a lista")
            VStack(alignment: .leading, spacing: 4) {
                Text(tarefa.nome).font(Tema.corpo(16).weight(.semibold)).lineLimit(1).help(tarefa.nome)
                Text([tarefa.horario.texto, tarefa.agente ?? "geral", m.nomePasta(tarefa.pasta), tarefa.modo.nome].joined(separator: " · ")).font(Tema.corpo(12)).foregroundStyle(Tema.apagado).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            BotoesTarefa(tarefa: tarefa)
        }
        VStack(alignment: .leading, spacing: 10) {
            if tarefa.horario.repete != .manual || tarefa.andamento != nil {
                HStack(spacing: 10) { Rectangle().fill(d.cor).frame(width: 8, height: 8); Text(m.situacao(tarefa, agora) == .ativa ? "Próxima vez: \(d.texto.prefix(1).lowercased())\(d.texto.dropFirst())" : d.texto) }
            }
            ScrollView { Text(tarefa.pedido).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.rolagemLimpa(Tema.painel).frame(maxHeight: 130).fixedSize(horizontal: false, vertical: true)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).caixaPixel()
        Text("Histórico").font(Tema.corpo(11)).textCase(.uppercase).foregroundStyle(Tema.apagado)
        ListaDeItens(itens: tarefa.rodadas, pesquisa: "Pesquisar no histórico", vazio: "Ela ainda não rodou.", sala: .despertador, texto: { r in let x = contar(r); return "\(x.0) \(x.1)" }, conta: { $0 == 1 ? "1 vez" : "\($0) vezes" }) { linha($0) }
    }
    private func contar(_ r: Rodada) -> (String, String, Color) {
        let g = Relogio.doMac, q = g.dizer(r.quando, agora: agora), depois = r.marcada.map { r.quando.timeIntervalSince($0) > 600 ? ", no lugar de \(g.dizer($0, agora: agora).lowercased())" : "" } ?? ", a seu pedido"
        switch r.fim {
        case nil: return r.canal.flatMap(m.carregado)?.pedidos.isEmpty == false ? ("\(q)\(depois)", "Precisa de você", Tema.amarelo) : ("\(q)\(depois)", "Rodando…", Tema.laranja)
        case .certo: return ("\(q)\(depois)", r.motivo ?? "Terminou.", r.motivo == nil ? Tema.verde : Tema.amarelo)
        case .parou: return ("\(q)\(depois)", "Parou: \(r.motivo ?? "não terminou.")", Tema.vermelho)
        case .pulou: return (q, "Pulou: \(r.motivo ?? "")", Tema.apagado)
        }
    }
    private func linha(_ r: Rodada) -> some View {
        let (q, t, cor) = contar(r), c = r.canal.flatMap(m.canal)
        let miolo = HStack(spacing: 12) {
            Rectangle().fill(cor).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 3) { Text(q).lineLimit(1); Text(t).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading)
            if r.canal != nil { Text(c == nil ? "Conversa apagada" : "Ver a conversa").font(Tema.corpo(11).weight(.semibold)).foregroundStyle(c == nil ? Tema.apagado : Tema.laranja).fixedSize() }
        }.padding(.horizontal, 14).frame(maxHeight: .infinity).caixaPixel(Tema.painel, degrau: 3).contentShape(Rectangle()).help(t)
        return Group { if let c { Button { m.tela = .canal(c.id) } label: { miolo }.buttonStyle(.plain) } else { miolo } }.accessibilityElement(children: .combine)
    }
}

private struct FormularioTarefa: View {
    @Environment(ModeloPainel.self) private var m
    @State private var erro: String?
    @FocusState private var noNome: Bool
    var body: some View {
        let r = Binding(get: { m.agenda.rascunho ?? RascunhoTarefa() }, set: { if m.agenda.rascunho != nil { m.agenda.rascunho = $0; erro = nil } }), v = r.wrappedValue
        VStack(alignment: .leading, spacing: 6) {
            nome("Nome")
            TextField("Nome", text: r.nome, prompt: Text("Ex.: Resumo do dia").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).focused($noNome).padding(10).caixaPixel(Tema.painel)
        }.onAppear { if v.nome.isEmpty { noNome = true } }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) { nome("O que ela deve fazer"); Spacer(minLength: 0); Text("Não ponha senhas nem dados de paciente.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }
            TextEditor(text: r.pedido).rolagemLimpa(Tema.painel, editor: true).scrollContentBackground(.hidden).font(Tema.corpo(13)).padding(8).frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity).caixaPixel(Tema.painel).accessibilityLabel("O que ela deve fazer")
        }
        HStack(alignment: .top, spacing: 14) {
            campo("Quem cuida", v.agente ?? "Claude geral") { fechar in
                OpcoesRolando(quantas: m.agentesDeConversa.count + 1) {
                    ItemMenu("Claude geral", marcado: v.agente == nil) { r.wrappedValue.agente = nil; fechar() }
                    ForEach(m.agentesDeConversa) { a in ItemMenu(a.nome, marcado: v.agente == a.nome) { r.wrappedValue.agente = a.nome; fechar() } }
                }
            }
            campo("Projeto", v.projeto.isEmpty ? "Nenhum em especial" : m.nomePasta(v.projeto)) { fechar in
                OpcoesRolando(quantas: m.projetos.count + 1) {
                    ItemMenu("Nenhum em especial", marcado: v.projeto.isEmpty) { r.wrappedValue.projeto = ""; fechar() }
                    ForEach(m.projetos) { p in ItemMenu(p.nome, marcado: v.projeto == p.pasta) { r.wrappedValue.projeto = p.pasta; fechar() } }
                }
            }
            // "Só planejar" pararia sempre no plano, sem ninguém para aprovar.
            campo("Permissões", v.modo.nome) { fechar in ForEach(ModoPermissao.allCases.filter { $0 != .planejar }, id: \.self) { x in ItemMenu(x.nome, marcado: x == v.modo) { r.wrappedValue.modo = x; fechar() } } }
        }
        HStack(alignment: .bottom, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) { nome("Quando"); Spacer(minLength: 0); Text(proxima(v)).font(Tema.corpo(11)).foregroundStyle(v.horario == nil ? Tema.vermelho : Tema.apagado).lineLimit(1) }
                HStack(spacing: 8) { ForEach(Repeticao.allCases, id: \.self) { x in opcao(x.nome, v.repete == x) { r.wrappedValue.repete = x } } }
            }
            // O campo fica no lugar mesmo quando não vale, para as opções não pularem debaixo do mouse.
            VStack(alignment: .leading, spacing: 6) {
                nome("Horário")
                TextField("Horário", text: v.repete.temHora ? r.hora : .constant("—"), prompt: Text("9:00").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).multilineTextAlignment(.center).padding(.horizontal, 6).frame(height: Self.altura).caixaPixel(Tema.painel, borda: v.horario == nil ? Tema.vermelho : Tema.linha, degrau: 3)
                    .disabled(!v.repete.temHora).help(v.repete.temHora ? "" : "Só vale para todo dia, dias úteis e toda semana")
            }.frame(width: 78).opacity(v.repete.temHora ? 1 : 0.5)
        }
        if v.repete == .semana { VStack(alignment: .leading, spacing: 6) {
            nome("Dia da semana")
            HStack(spacing: 8) { ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in opcao(String(Horario.dias[d - 1].prefix(3)).capitalized, v.diaSemana == d, nome: Horario.dias[d - 1]) { r.wrappedValue.diaSemana = d } } }
        } }
        HStack(spacing: 12) {
            Button("Cancelar") { m.largarRascunho() }.buttonStyle(BotaoPixel())
            Text(erro ?? "").foregroundStyle(Tema.vermelho).lineLimit(2).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
            Button(v.id == nil ? "Criar tarefa" : "Guardar") { erro = m.guardarTarefa(v) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(v.horario == nil)
        }
    }
    /// A mesma do `BotaoPixel` ao lado.
    private static let altura = 31.0
    private func proxima(_ v: RascunhoTarefa) -> String {
        guard let h = v.horario else { return "Escreva a hora assim: 9:00" }
        let agora = Date(), r = Relogio.doMac
        guard let p = r.proxima(h, depoisDe: agora) else { return "Só roda quando você mandar." }
        let t = r.dizer(p.quando, agora: agora); return "Próxima vez: \(t.prefix(1).lowercased())\(t.dropFirst())."
    }
    private func nome(_ t: String) -> some View { Text(t).font(Tema.corpo(12)).foregroundStyle(Tema.apagado) }
    private func campo(_ t: String, _ valor: String, @ViewBuilder _ itens: @escaping (@escaping () -> Void) -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) { nome(t); SeletorPixel(rotulo: t, valor: valor, itens: itens) }.frame(maxWidth: .infinity)
    }
    private func opcao(_ t: String, _ escolhida: Bool, nome: String? = nil, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) { Text(t).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }.buttonStyle(escolhida ? BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor) : BotaoPixel()).accessibilityLabel(nome ?? t).accessibilityAddTraits(escolhida ? .isSelected : [])
    }
}
