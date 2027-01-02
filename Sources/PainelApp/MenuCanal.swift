import AppKit
import PainelCore
import SwiftUI

/// O menu aberto com o botão direito: de que conversa e em que ponto da janela.
struct MenuCanal: Equatable { let id: UUID; let ponto: CGPoint }
struct MenuModelo: Equatable { let modelo: ModeloVideo; let ponto: CGPoint }

extension View {
    /// Botão direito (ou Control e clique), com o ponto contado do alto da janela.
    func aoClicarComDireito(_ acao: @escaping (CGPoint) -> Void) -> some View { overlay { CliqueDireito(acao: acao).accessibilityHidden(true) } }
}

/// Só atende o botão direito; todo o resto passa para o que está embaixo.
struct CliqueDireito: NSViewRepresentable {
    let acao: (CGPoint) -> Void
    /// O evento sendo entregue agora; os testes põem o deles.
    @MainActor static var evento: () -> NSEvent? = { NSApp.currentEvent }
    final class Area: NSView {
        var acao: (CGPoint) -> Void = { _ in }
        private static func direito(_ e: NSEvent?) -> Bool { e?.type == .rightMouseDown || e?.type == .leftMouseDown && e?.modifierFlags.contains(.control) == true }
        override func hitTest(_ p: NSPoint) -> NSView? { Self.direito(CliqueDireito.evento()) ? super.hitTest(p) : nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func rightMouseDown(with e: NSEvent) { abrir(e) }
        override func mouseDown(with e: NSEvent) { if Self.direito(e) { abrir(e) } else { super.mouseDown(with: e) } }
        private func abrir(_ e: NSEvent) {
            guard let v = window?.contentView else { return }
            let p = v.convert(e.locationInWindow, from: nil)
            acao(CGPoint(x: p.x, y: v.isFlipped ? p.y : v.bounds.height - p.y))
        }
    }
    func makeNSView(context: Context) -> Area { let v = Area(); v.acao = acao; return v }
    func updateNSView(_ v: Area, context: Context) { v.acao = acao }
}

/// Tira o cursor do texto de trás: sem isso, Enter com o menu aberto mandaria a mensagem pela metade.
@MainActor func soltarTeclado() { for j in NSApp.windows where j.firstResponder is NSText || j.firstResponder is CampoDeTexto { CaixaNativa.lembrar(j.firstResponder); j.makeFirstResponder(nil) } }

/// A caixa do botão direito, no visual da Trupe: abre no ponto do clique e fecha no clique fora, no Esc ou ao trocar de app.
struct MenuPixel<Conteudo: View>: View {
    let ponto: CGPoint, nome: String
    var largura: CGFloat = 260
    /// Sem lugar embaixo, abre para cima a partir daqui, sem cobrir o botão.
    var acima: Double?
    let fechar: () -> Void
    @ViewBuilder let conteudo: () -> Conteudo
    @State private var tamanho = CGSize(width: 250, height: 250)
    private static var folga: Double { 8 }

    var body: some View {
        GeometryReader { g in
            let sobe = acima.map { ponto.y + tamanho.height + Self.folga > g.size.height && $0 - tamanho.height >= Self.folga } ?? false
            // Botão, e não gesto: vale já no primeiro clique, mesmo vindo de outro app.
            Button(action: fechar) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).aoClicarComDireito { _ in fechar() }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) { conteudo() }
                .padding(8).frame(width: largura).caixaPixel(Tema.painel, borda: Tema.laranja)
                .contentShape(Rectangle()).accessibilityElement(children: .contain).accessibilityLabel("Opções de \(nome)").accessibilityAddTraits(.isModal)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { tamanho = $0 }
                // Perto da borda, o menu recua para caber inteiro.
                .offset(x: max(min(ponto.x, g.size.width - tamanho.width - Self.folga), Self.folga),
                        y: sobe ? acima! - tamanho.height : max(min(ponto.y, g.size.height - tamanho.height - Self.folga), Self.folga))
        }
        .ignoresSafeArea().font(Tema.corpo()).foregroundStyle(Tema.texto).onAppear(perform: soltarTeclado)
        .background { Button("Fechar menu", action: fechar).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in fechar() }
    }
}

/// As opções de uma conversa.
struct MenuCanalPixel: View {
    let menu: MenuCanal
    @Environment(ModeloPainel.self) private var m
    @State private var agentes = false
    var body: some View {
        if let c = m.canal(menu.id) { MenuPixel(ponto: menu.ponto, nome: c.titulo, fechar: fechar) { itens(c) } } else { Color.clear.onAppear(perform: fechar) }
    }
    @ViewBuilder private func itens(_ c: Canal) -> some View {
        let ocupado = m.carregado(c.id)?.ocupado == true
        let outros = ([nil] + m.agentesDeConversa.map { Optional($0.nome) }).filter { $0 != c.agente }
        HStack(spacing: 10) {
            Bichinho(fantasia: m.fantasia(c.id), ponto: 1.5, animado: false)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.titulo).font(Tema.corpo(12).weight(.semibold)).textCase(.uppercase).lineLimit(1)
                Text(ocupado ? "Trabalhando agora" : c.video != nil ? "Marketing" : c.agente ?? "geral").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
            }
        }.padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 6)
        Divisoria().padding(.bottom, 4)
        if let v = c.video {
            if let pronta = m.marketing.versoes[c.id]?.last { ItemMenu("Ver \(v.tipo.nome)") { fechar(); Task { await m.ver(c.titulo, pronta) } }; ItemMenu("Baixar") { fechar(); Task { await m.baixar(c.titulo, pronta) } } }
            ItemMenu("Renomear") { fechar(); m.renomeando = c }
            ItemMenu("Apagar \(v.tipo.nome)", cor: Tema.vermelho) { fechar(); m.apagando = c }
        } else if agentes {
            ItemMenu("Voltar", antes: true) { agentes = false }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(outros, id: \.self) { nome in
                        ItemMenu(nome ?? "Claude geral") { fechar(); m.passar(c.id, para: nome) }
                    }
                }
            }.rolagemLimpa(Tema.painel).frame(height: min(CGFloat(outros.count) * 32, 256))
        } else {
            ItemMenu("Passar para outro agente", depois: true) { agentes = true }.disabled(ocupado)
            ItemMenu("Renomear") { fechar(); m.renomeando = c }
            ItemMenu("Trocar fantasia") { fechar(); m.trocarFantasia(c.id) }
            if c.arquivado != nil { ItemMenu("Trazer de volta") { fechar(); m.arquivar(c.id, false) } }
            else { ItemMenu("Arquivar") { fechar(); if m.tela == .canal(c.id) { m.tela = .inicio }; m.arquivar(c.id, true) }.disabled(ocupado) }
            Divisoria().padding(.vertical, 4)
            ItemMenu("Apagar canal", cor: Tema.vermelho) { fechar(); m.apagando = c }
        }
    }
    private func fechar() { m.menuCanal = nil }
}

/// As opções de um modelo do Marketing.
struct MenuModeloPixel: View {
    let menu: MenuModelo
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let x = menu.modelo
        MenuPixel(ponto: menu.ponto, nome: x.nome, fechar: fechar) {
            HStack(spacing: 10) {
                Bichinho(fantasia: .diretor, ponto: 1.5, animado: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(x.nome).font(Tema.corpo(12).weight(.semibold)).textCase(.uppercase).lineLimit(1)
                    Text("Marketing").font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                }
            }.padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 6)
            Divisoria().padding(.bottom, 4)
            ItemMenu("Ver \(x.tipo.nome)") { fechar(); Task { await m.ver(x.nome, x.versao) } }
            ItemMenu("Baixar") { fechar(); Task { await m.baixar(x.nome, x.versao) } }
            ItemMenu("Excluir", cor: Tema.vermelho) { fechar(); Task { await m.perguntarExcluir(x) } }
        }
    }
    private func fechar() { m.marketing.menu = nil }
}

struct ItemMenu: View {
    let nome: String, cor: Color, antes: Bool, depois: Bool, marcado: Bool?, acao: () -> Void
    /// `marcado`: numa lista de escolher uma, se é a que vale agora.
    init(_ nome: String, cor: Color = Tema.texto, antes: Bool = false, depois: Bool = false, marcado: Bool? = nil, acao: @escaping () -> Void) {
        self.nome = nome; self.cor = cor; self.antes = antes; self.depois = depois; self.marcado = marcado; self.acao = acao
    }
    @State private var emCima = false
    @Environment(\.isEnabled) private var ativo
    var body: some View {
        let aceso = emCima && ativo
        Button(action: acao) {
            HStack(spacing: 8) {
                if let marcado { Rectangle().fill(marcado ? (aceso ? Tema.sobreCor : Tema.laranja) : .clear).frame(width: 8, height: 8) }
                if antes { SetaPixel().fill(aceso ? Tema.sobreCor : Tema.laranja).frame(width: 7, height: 10) }
                Text(nome).font(Tema.corpo(12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if depois { SetaPixel().fill(aceso ? Tema.sobreCor : Tema.laranja).frame(width: 7, height: 10).rotationEffect(.degrees(180)) }
            }
            .foregroundStyle(aceso ? Tema.sobreCor : cor)
            .padding(.horizontal, 10).frame(height: 30)
            .background(FormaPixel(degrau: 3).fill(aceso ? (cor == Tema.texto ? Tema.laranja : cor) : .clear))
            .opacity(ativo ? 1 : 0.4).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { emCima = $0 }.accessibilityAddTraits(marcado == true ? .isSelected : [])
    }
}

/// Janelinha de uma pergunta só, no lugar da cinza do macOS.
struct PerguntaPixel<Conteudo: View>: View {
    let titulo: String
    /// Quem pergunta. O conteúdo fica ao lado.
    var fantasia: Fantasia?
    /// O clique fora da caixa também fecha.
    var fora = true
    let fechar: () -> Void
    @ViewBuilder let conteudo: () -> Conteudo
    var body: some View {
        ZStack {
            Tema.veu.ignoresSafeArea()
            // Botão, e não gesto: vale já no primeiro clique, mesmo vindo de outro app.
            Button { if fora { fechar() } } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).ignoresSafeArea().accessibilityHidden(true)
            HStack(alignment: .top, spacing: 20) {
                if let fantasia { Bichinho(fantasia: fantasia, humor: .chamando, ponto: 4) }
                VStack(alignment: .leading, spacing: 16) { TituloPixel(titulo); conteudo() }
            }
                .padding(24).frame(maxWidth: fantasia == nil ? 460 : 540).caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
                .font(Tema.corpo()).foregroundStyle(Tema.texto).padding(40)
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        }
    }
}

struct RenomearCanal: View {
    let canal: Canal
    @Environment(ModeloPainel.self) private var m
    @State private var nome = ""
    @FocusState private var escrevendo: Bool
    private var vazio: Bool { nome.trimmingCharacters(in: .whitespaces).isEmpty }
    var body: some View {
        PerguntaPixel(titulo: "Novo nome", fechar: fechar) {
            TextField(canal.video.map { "Nome do \($0.tipo.nome)" } ?? "Nome da conversa", text: $nome).textFieldStyle(.plain).focused($escrevendo).onSubmit(guardar).padding(10).caixaPixel(Tema.fundo)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancelar", action: fechar).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction)
                Button("Guardar", action: guardar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(vazio)
            }
        }.onAppear { nome = canal.titulo; escrevendo = true }
    }
    private func fechar() { m.renomeando = nil }
    private func guardar() { if !vazio { m.renomear(canal.id, nome); fechar() } }
}
