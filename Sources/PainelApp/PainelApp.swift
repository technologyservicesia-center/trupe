import PainelCore
import SwiftUI

@MainActor final class Delegado: NSObject, NSApplicationDelegate {
    static var modelo: ModeloPainel?
    /// A pessoa já disse que quer fechar no meio da tarefa.
    private static var fechando = false
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool {
        // Com tarefa agendada, o app continua no Dock: fechado, nada rodaria na hora.
        guard let m = Self.modelo else { return true }
        return m.motivosDeFechar.isEmpty && !m.agendaAtiva
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { true }
    /// Uma janela fechada ou no Dock diz que não pode ser a principal: procura pelo tipo, e não por `canBecomeMain`.
    static func trazerJanela(_ janelas: [NSWindow]) {
        guard let j = janelas.first(where: { $0.styleMask.contains(.titled) && !($0 is NSPanel) }) else { return }
        if j.isMiniaturized { j.deminiaturize(nil) }
        j.makeKeyAndOrderFront(nil)
    }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard let m = Self.modelo else { return .terminateNow }
        let motivos = m.motivosDeFechar
        if !motivos.isEmpty, !Self.fechando {
            // A pergunta aparece dentro da janela, que pode estar fechada ou no Dock.
            s.activate(); Self.trazerJanela(s.windows)
            // Responder "cancelar" também desiste de desligar o Mac, e o macOS não tenta de novo sozinho.
            let desligando = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
            m.fechamento = Pergunta(titulo: "Fechar a Trupe?", texto: motivos.joined(separator: " ") + (desligando ? " Depois, peça de novo para desligar ou reiniciar o Mac." : ""), acao: "Fechar mesmo assim", perigo: true) {
                Self.fechando = true; s.terminate(nil)
            }
            return .terminateCancel
        }
        Task { await m.encerrar(); AreaDeTransferencia.esquecerTudo(); s.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

@main struct PainelClaudeApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    @State private var modelo: ModeloPainel?
    private let falha: String?
    @AppStorage("menuEncolhido") private var encolhida = false

    init() {
        // Duas cópias abertas regravariam a mesma lista de canais uma por cima da outra.
        if let id = Bundle.main.bundleIdentifier,
           let outra = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            outra.activate()
            exit(0)
        }
        AreaDeTransferencia.esquecerTudo()
        do { let m = try ModeloPainel(); Delegado.modelo = m; m.ligarAgenda(); m.ligarAvisos(); _modelo = State(initialValue: m); falha = nil }
        catch { _modelo = State(initialValue: nil); falha = error.localizedDescription }
    }

    private var ocupado: Bool { modelo?.algoPorCima ?? true }

    var body: some Scene {
        Window("Trupe", id: "principal") {
            Group {
                if let modelo { Raiz().environment(modelo) }
                else { Text("Não consegui abrir seus dados: \(falha ?? "")").padding(40) }
            }
            .frame(minWidth: 960, minHeight: 620)
            .tint(Tema.laranja)
        }
        .windowStyle(.hiddenTitleBar)
        // O macOS guardaria no disco o que está na tela, inclusive um arquivo de senha aberto.
        .restorationBehavior(.disabled)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Novo canal") { modelo?.novoCanal = true }.keyboardShortcut("n").disabled(ocupado)
            }
            // Na sala Código, ⌘W é da aba aberta; no resto, da janela, como em qualquer app.
            CommandGroup(replacing: .saveItem) {
                if modelo?.noProjeto == true { Button("Fechar aba") { modelo?.fecharAbaAberta() }.keyboardShortcut("w").disabled(ocupado || modelo?.novoCanal == true || modelo?.temAba != true) }
                else { Button("Fechar janela") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("w") }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Configurações…") { modelo?.configuracoes = true }.keyboardShortcut(",").disabled(ocupado || modelo?.novoCanal == true)
            }
            CommandGroup(after: .sidebar) {
                Button("Encolher ou abrir menu") { encolhida.toggle() }.keyboardShortcut("b")
            }
        }
    }
}

struct Raiz: View {
    @Environment(ModeloPainel.self) private var m
    @AppStorage("menuEncolhido") private var encolhida = false
    @AppStorage(Aparencia.chave) private var tema = Aparencia.escuro
    @AppStorage(Festa.chave) private var enfeites = Festa.pelaData
    @State private var hoje = Date()
    var body: some View {
        @Bindable var m = m
        HStack(spacing: 0) {
            BarraCanais(encolhida: $encolhida).frame(width: encolhida ? 78 : 270)
            Rectangle().fill(Tema.linha).frame(width: 2)
            Group {
                switch m.tela {
                case .inicio: InicioView()
                case .mundo: MundoView().id(m.viagens)
                case .cerebro: CerebroView()
                case .faxina: FaxinaView()
                case .marketing: MarketingView()
                case .codigo: CodigoView()
                case .tarefas: TarefasView()
                case .canal(let id): if let c = m.canal(id) { if c.video != nil { VideoView(id: id).id(id) } else { ConversaView(id: id).id(id) } } else { InicioView() }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlayPreferenceValue(CenaNoTopo.self, alignment: .topTrailing) { BarraSessao(so: $0, comData: encolhida).padding(.top, 7).padding(.horizontal, 24).cenaNoturna($0) }
        }
        .background(Tema.fundo)
        .foregroundStyle(Tema.texto)
        .font(Tema.corpo())
        .ignoresSafeArea()
        .disabled(m.novoCanal || m.abertura || m.formularioAcesso != nil || m.verChaves || m.perguntando || m.configuracoes || m.saindo || m.mostraImportacao)
        .mostraListas()
        .overlay { if let menu = m.menuCanal { MenuCanalPixel(menu: menu) } else if let menu = m.marketing.menu { MenuModeloPixel(menu: menu) } else if let ponto = m.codigo.menu { MenuProjetosPixel(ponto: ponto) } else if let menu = m.codigo.menuArvore { MenuArvorePixel(menu: menu) } }
        .overlay { if let c = m.renomeando { RenomearCanal(canal: c) } else if let n = m.codigo.nomeando { NomearNaArvore(alvo: n) } else if m.marketing.colando { ColarLink() } else if let p = m.marketing.vendo { VerPeca(peca: p) } else if let p = m.passo { VerPasso(aberto: p).id(p.id) } }
        .overlay { if m.novoCanal { NovoCanalModal().disabled(m.saindo) } }
        .overlay { if let alvo = m.formularioAcesso { FormularioAcesso(alvo: alvo) } }
        .overlay { if m.verChaves { ImportarChavesModal() } }
        .overlay { if m.configuracoes { ConfiguracoesModal() } }
        .overlay { if m.mostraImportacao { ImportacaoModal() } }
        .overlay { if m.abertura { Abertura { m.abertura = false }.ignoresSafeArea() } }
        // Por cima de tudo, inclusive das outras janelinhas, que ficam paradas até a resposta.
        .disabled(m.perguntaAberta != nil)
        .overlay { if let p = m.perguntaAberta { PerguntaView(p: p).ignoresSafeArea() } }
        .preferredColorScheme(tema.esquema)
        .environment(\.festa, Festa.vigente(enfeites, hoje))
        // Com o app aberto à meia-noite, o Ano-Novo começa na hora.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in hoje = Date() }
        // Em tarefa própria: fechar a janela não pode interromper a vinda das conversas.
        .task { Task { await m.conectar() } }
        // O uso também anda por fora: no terminal, no VS Code e no app do Claude.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                await m.faxinaSozinha()
                if NSApp.isActive { await m.lerUso() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in hoje = Date(); Task { await m.lerUso() } }
    }
}

extension ModeloPainel {
    /// Pelo nome da conversa, do agente ou do projeto, da mais recente para a mais antiga. As arquivadas vêm à parte, e as criações ficam no Marketing.
    func pesquisarConversas(_ t: String) -> (menu: [Canal], guardadas: [Canal]) {
        guard !t.isEmpty else { return ([], []) }
        let l = canais.filter { c in c.video == nil && [c.titulo, c.agente ?? "geral", nomePasta(c.pasta)].contains { $0.localizedStandardContains(t) } }.sorted { $0.atualizado > $1.atualizado }
        return (l.filter { $0.arquivado == nil }, l.filter { $0.arquivado != nil })
    }
    /// O projeto, como aparece embaixo do nome da conversa.
    func nomePasta(_ pasta: String) -> String { let p = URL(filePath: pasta).lastPathComponent; return projetos.first { $0.pasta == p }?.nome ?? p }
}

struct BarraCanais: View {
    @Binding var encolhida: Bool
    @Environment(ModeloPainel.self) private var m
    /// Agentes com as conversas antigas à mostra.
    @State private var abertos: Set<String> = []
    @State private var busca = ""
    @FocusState private var pesquisando: Bool
    /// Numa janela baixa, os botões de cima ficam menores para sobrar lugar para os canais.
    @State private var baixa = false
    @Environment(\.festa) private var festa

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if encolhida { LogoAbreMenu { alternar() } }
                else {
                    Bichinho(fantasia: .apresentador, ponto: 2.5, animado: false, chapeu: festa?.chapeu)
                    TextoPixel("Trupe", ponto: 2)
                    Spacer()
                    botaoEncolher
                }
            }.padding(.horizontal, encolhida ? 18 : 14).topoPixel()
                // Na mesma linha da sessão, ao lado dos botões da janela.
                .overlay(alignment: .topTrailing) { if !encolhida { TimelineView(.periodic(from: .now, by: 30)) { Text(BarraSessao.data($0.date)).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).frame(height: 16) }.padding(.top, 7).padding(.trailing, 14) } }
            VStack(alignment: .leading, spacing: 12) {
                Button { m.novoCanal = true } label: { Text(encolhida ? "+" : "+ Novo canal").frame(maxWidth: .infinity) }
                    .buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).help("Novo canal").accessibilityLabel("Novo canal")
                VStack(spacing: baixa ? 2 : 6) {
                sala("World", detalhe: "Escritório da Trupe", ativa: m.tela == .mundo, fantasia: nil, sinal: nil) { m.viagens += 1; m.tela = .mundo }
                sala("Cérebro e acessos", detalhe: "Regras fixas e senhas", ativa: m.tela == .cerebro, fantasia: .policial, sinal: nil) { m.visitas += 1; m.tela = .cerebro }
                sala("Faxina", detalhe: detalheFaxina, ativa: m.tela == .faxina, fantasia: .faxineira,
                      sinal: m.faxina.etapa != nil ? Tema.laranja : m.faxina.marcados.isEmpty ? nil : Tema.amarelo) { m.visitas += 1; m.tela = .faxina }
                if m.salas.marketing { sala("Marketing", detalhe: m.avisoMarketing.texto, ativa: m.noMarketing, fantasia: .diretor, sinal: m.avisoMarketing.cor) { m.visitas += 1; m.tela = .marketing } }
                if m.salas.codigo { sala("Código", detalhe: "Projetos, Git e terminal", ativa: m.tela == .codigo, fantasia: .programador, sinal: nil) { m.entrarNoCodigo() } }
                sala("Tarefas agendadas", detalhe: m.avisoAgenda.texto, ativa: m.tela == .tarefas, fantasia: .despertador, sinal: m.avisoAgenda.cor) { m.entrarNasTarefas() }
                }
                Divisoria()
                if encolhida { BotaoIcone(icone: .lupa, nome: "Pesquisar conversa") { alternar(); Task { try? await Task.sleep(for: .milliseconds(250)); pesquisando = true } }.frame(maxWidth: .infinity) }
                else {
                    VStack(alignment: .leading, spacing: 8) {
                        if !baixa { Text("Canais").font(Tema.corpo(11)).textCase(.uppercase).foregroundStyle(Tema.apagado) }
                        CampoDeBusca(nome: "Pesquisar conversa", texto: $busca, foco: $pesquisando) { if let c = achadas.menu.first ?? achadas.guardadas.first { m.tela = .canal(c.id) } }
                    }
                }
                ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if termo.isEmpty { ForEach(GrupoCanais.agrupar(m.conversas)) { grupo($0) } } else { encontradas }
                        if termo.isEmpty, m.conversas.isEmpty, !encolhida {
                            Text("Seus canais aparecem aqui.").font(Tema.corpo(12)).foregroundStyle(Tema.apagado)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        }
                    }
                }.rolagemLimpa(Tema.painel)
                // Aberta pelo World ou recém-criada, a conversa pode estar fora da vista.
                .onChange(of: m.tela) {
                    guard case .canal(let id) = m.tela else { return }
                    Task { try? await Task.sleep(for: .milliseconds(50)); withAnimation(.easeOut(duration: 0.15)) { rolagem.scrollTo(id) } }
                }
                }
                if let e = m.importacao, e.andando, !m.verImportacao { andamento(e) }
                Divisoria()
                if m.executavel == nil {
                    if encolhida { Button("!") { alternar() }.buttonStyle(BotaoPixel(cor: Tema.amarelo, letra: Tema.sobreCor)).frame(maxWidth: .infinity).help("Falta o Claude Code").accessibilityLabel("Falta o Claude Code: abrir o menu") } else { CartaoClaude() }
                } else if m.logado == false, encolhida {
                    Button("!") { Task { await m.entrar() } }.buttonStyle(BotaoPixel(cor: Tema.amarelo, letra: Tema.sobreCor)).disabled(m.entrando)
                        .frame(maxWidth: .infinity).help("Entre na sua conta").accessibilityLabel("Entrar na conta")
                } else if m.logado == false {
                    HStack(spacing: 10) {
                        Text(m.entrando ? "Conclua no navegador" : "Entre na sua conta").font(Tema.corpo(12))
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        Button(m.entrando ? "Espere…" : "Entrar") { Task { await m.entrar() } }
                            .buttonStyle(BotaoPixel(cor: Tema.amarelo, letra: Tema.sobreCor)).disabled(m.entrando)
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(Tema.elevado, borda: Tema.amarelo)
                } else { RodapePerfil(encolhida: encolhida) }
            }.padding(encolhida ? 10 : 14)
        }
        .background(Tema.painel)
        .onGeometryChange(for: Bool.self) { $0.size.height < 840 } action: { baixa = $0 }
        // Sem o campo à vista, a lista não pode continuar filtrada.
        .onChange(of: encolhida) { if encolhida { busca = "" } }
        .onChange(of: m.tela, initial: true) {
            // Abrir uma conversa antiga por outro caminho também a mostra no menu.
            guard case .canal(let id) = m.tela,
                  let g = GrupoCanais.agrupar(m.conversas).first(where: { $0.antigas.contains { $0.id == id } }) else { return }
            abertos.insert(g.id)
        }
    }
    private var termo: String { busca.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var achadas: (menu: [Canal], guardadas: [Canal]) { m.pesquisarConversas(termo) }
    @ViewBuilder private var encontradas: some View {
        let l = achadas
        ForEach(l.menu) { conversa($0) }
        if !l.guardadas.isEmpty {
            Text("Arquivadas").font(Tema.corpo(11)).textCase(.uppercase).foregroundStyle(Tema.apagado).frame(maxWidth: .infinity, alignment: .leading).padding(.top, l.menu.isEmpty ? 0 : 8)
            ForEach(l.guardadas) { conversa($0) }
        }
        if l.menu.isEmpty, l.guardadas.isEmpty { Text("Nenhuma conversa com esse nome.").font(Tema.corpo(12)).foregroundStyle(Tema.apagado).frame(maxWidth: .infinity, alignment: .leading).padding(8) }
    }
    /// As conversas continuam chegando com a janela fechada; o clique a reabre.
    private func andamento(_ e: EtapaImportacao) -> some View {
        Button { m.verImportacao = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                if !encolhida { Text(e.texto).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }
                BarraPixel(parte: nil)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(e.texto).accessibilityLabel(e.texto)
    }
    @ViewBuilder private func grupo(_ g: GrupoCanais) -> some View {
        let aberto = abertos.contains(g.id)
        if g.antigas.isEmpty { conversa(g.recente) }
        else {
            // Com a setinha fechada, a conversa aberta pode estar escondida: o agente dela fica marcado.
            let dentro = !aberto && g.antigas.contains { m.tela == .canal($0.id) }
            let seta = setaAntigas(g, aberto: aberto)
            if encolhida { VStack(spacing: 0) { conversa(g.recente, dentro: dentro); seta } }
            else { conversa(g.recente, dentro: dentro, folga: 30).overlay(alignment: .trailing) { seta } }
            if aberto {
                ForEach(g.antigas) { c in
                    conversa(c, antiga: true).padding(.leading, encolhida ? 0 : 12)
                        .overlay(alignment: .leading) { if !encolhida { Rectangle().fill(Tema.linha).frame(width: 2) } }
                }
            }
        }
    }
    private func setaAntigas(_ g: GrupoCanais, aberto: Bool) -> some View {
        // Fechada, a setinha avisa se alguma conversa escondida está trabalhando ou esperando resposta.
        let sinais = aberto ? [] : g.antigas.compactMap { sinal($0.id) }
        let cor = sinais.contains(Tema.amarelo) ? Tema.amarelo : sinais.first ?? Tema.apagado
        let nome = "\(aberto ? "Esconder" : "Mostrar") \(g.antigas.count) \(g.antigas.count == 1 ? "conversa antiga" : "conversas antigas")"
        return Button { withAnimation(.easeOut(duration: 0.15)) { if aberto { abertos.remove(g.id) } else { abertos.insert(g.id) } } } label: {
            SetaPixel().fill(cor).frame(width: 9, height: 13).rotationEffect(.degrees(aberto ? 90 : -90))
                .frame(width: 32, height: encolhida ? 18 : 36).contentShape(Rectangle())
        }.buttonStyle(.plain).help(nome).accessibilityLabel("\(nome) de \(g.id.isEmpty ? "Claude geral" : g.id)")
    }
    private func sinal(_ id: UUID) -> Color? {
        let e = m.carregado(id)
        return e?.pedidos.isEmpty == false ? Tema.amarelo : e?.ocupado == true ? Tema.laranja : nil
    }
    private func conversa(_ c: Canal, antiga: Bool = false, dentro: Bool = false, folga: CGFloat = 0) -> some View {
        let dia = c.atualizado.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "pt_BR")))
        return linha(c.titulo, detalhe: antiga ? "\(dia) · \(m.nomePasta(c.pasta))" : "\(c.agente ?? "geral") · \(m.nomePasta(c.pasta))",
                     ativa: m.tela == .canal(c.id), dentro: dentro, fantasia: m.fantasia(c.id), sinal: sinal(c.id), folga: folga) { m.tela = .canal(c.id) }
            .id(c.id)
            .aoClicarComDireito { m.menuCanal = MenuCanal(id: c.id, ponto: $0) }
            .accessibilityAction(named: "Opções") { m.menuCanal = MenuCanal(id: c.id, ponto: CGPoint(x: 60, y: 200)) }
    }
    private var detalheFaxina: String {
        let f = m.faxina
        return f.etapa == .procurando ? "Procurando…" : f.etapa == .limpando ? "Limpando…" : f.marcados.isEmpty ? "Limpeza do Mac" : "Achei \(EstadoFaxina.itens(f.marcados.count))"
    }
    private func alternar() { withAnimation(.easeOut(duration: 0.18)) { encolhida.toggle() } }
    private var botaoEncolher: some View {
        Button(action: alternar) {
            SetaPixel().fill(Tema.laranja).frame(width: 10, height: 14).padding(8).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Encolher menu (⌘B)").accessibilityLabel("Encolher menu")
    }
    private func sala(_ t: String, detalhe: String, ativa: Bool, fantasia: Fantasia?, sinal: Color?, _ acao: @escaping () -> Void) -> some View { linha(t, detalhe: detalhe, ativa: ativa, fantasia: fantasia, sinal: sinal, curta: baixa, acao) }
    private func linha(_ t: String, detalhe: String, ativa: Bool, dentro: Bool = false, fantasia: Fantasia?, sinal: Color?, folga: CGFloat = 0, curta: Bool = false, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(spacing: 10) {
                if let fantasia {
                    Bichinho(fantasia: fantasia, humor: sinal == Tema.amarelo ? .chamando : sinal != nil ? .pensando : .parado, ponto: curta ? 1.5 : 2, animado: sinal != nil)
                        .overlay(alignment: .topTrailing) { if encolhida, let sinal { Rectangle().fill(sinal).frame(width: 8, height: 8) } }
                } else { GloboPixel(ponto: curta ? 1.5 : 2) }
                if !encolhida {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t).font(Tema.corpo(13)).textCase(.uppercase).lineLimit(1)
                        if !curta { Text(detalhe).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if let sinal { Rectangle().fill(sinal).frame(width: 8, height: 8) }
                }
            }
            .padding(.trailing, encolhida ? 0 : folga)
            .frame(maxWidth: .infinity).padding(.horizontal, encolhida ? 0 : 8).frame(height: curta ? 26 : nil).padding(.vertical, curta ? 2 : 6)
            .background(FormaPixel(degrau: 3).fill(ativa ? Tema.laranja.opacity(0.18) : .clear))
            .overlay(FormaPixel(degrau: 3).stroke(ativa ? Tema.laranja : dentro ? Tema.laranja.opacity(0.45) : .clear, lineWidth: 2).padding(1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(encolhida ? t : curta ? detalhe : "").accessibilityLabel("\(t), \(detalhe)")
            .accessibilityAddTraits(ativa ? .isSelected : []).accessibilityValue(dentro ? "Conversa aberta neste grupo" : "")
    }
}

/// Separa as áreas do menu.
struct Divisoria: View {
    var body: some View { Rectangle().fill(Tema.linha).frame(height: 2).accessibilityHidden(true) }
}

/// Com o menu encolhido, o ícone da Trupe reabre; com o mouse em cima, ele se anima.
private struct LogoAbreMenu: View {
    let acao: () -> Void
    @State private var emCima = false
    @Environment(\.festa) private var festa
    var body: some View {
        Button(action: acao) {
            Bichinho(fantasia: .apresentador, humor: emCima ? .feliz : .parado, ponto: 2.5, animado: emCima, chapeu: festa?.chapeu).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { emCima = $0 }.help("Abrir menu (⌘B)").accessibilityLabel("Abrir menu")
    }
}

/// Seta em degraus apontando para a esquerda.
struct SetaPixel: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let u = r.height / 7
        for i in 0..<7 { p.addRect(CGRect(x: r.minX + CGFloat(abs(3 - i)) * u, y: r.minY + CGFloat(i) * u, width: u * 1.6, height: u)) }
        return p
    }
}

struct InicioView: View {
    @Environment(ModeloPainel.self) private var m
    @Environment(\.festa) private var festa
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Bichinho(fantasia: .apresentador, humor: .feliz, ponto: 9, chapeu: festa?.chapeu)
            TextoPixel("O que vamos fazer?", ponto: 4)
            Text("Conte o que você precisa e eu indico quem cuida disso.").foregroundStyle(Tema.apagado)
            Button("+ Novo canal") { m.novoCanal = true }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
            Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background { EnfeitesNoAr() }
    }
}
