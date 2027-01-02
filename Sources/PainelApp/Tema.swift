import AppKit
import SwiftUI

/// O tema que a pessoa escolheu em Configurações. Fica guardado nas preferências do app.
enum Aparencia: String, CaseIterable {
    case escuro, claro
    static let chave = "tema"
    var nome: String { self == .claro ? "Claro" : "Escuro" }
    var esquema: ColorScheme { self == .claro ? .light : .dark }
}

/// As cores do app. Cada uma tem a versão do tema escuro e a do claro; quem escolhe é a aparência da janela, e as telas não perguntam qual está valendo.
enum Tema {
    private static func par(_ escuro: (Double, Double, Double), _ claro: (Double, Double, Double), opaco: (Double, Double) = (1, 1)) -> Color {
        let e = NSColor(srgbRed: escuro.0, green: escuro.1, blue: escuro.2, alpha: opaco.0), c = NSColor(srgbRed: claro.0, green: claro.1, blue: claro.2, alpha: opaco.1)
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? c : e })
    }
    static let fundo = par((0.02, 0.02, 0.025), (0.965, 0.955, 0.93))
    static let painel = par((0.055, 0.055, 0.065), (0.995, 0.99, 0.98))
    static let elevado = par((0.10, 0.10, 0.115), (0.925, 0.91, 0.88))
    static let linha = par((0.20, 0.20, 0.225), (0.80, 0.78, 0.74))
    static let texto = par((0.93, 0.92, 0.89), (0.13, 0.12, 0.11))
    static let apagado = par((0.60, 0.59, 0.57), (0.40, 0.38, 0.35))
    // No claro, as cores de aviso e de botão escurecem para continuar legíveis como letra.
    static let laranja = par((0.85, 0.47, 0.34), (0.67, 0.27, 0.14))
    static let verde = par((0.44, 0.80, 0.50), (0.12, 0.46, 0.22))
    static let amarelo = par((0.95, 0.77, 0.35), (0.54, 0.37, 0.01))
    static let vermelho = par((0.93, 0.38, 0.38), (0.75, 0.17, 0.17))
    /// As 16 cores que os programas do terminal usam: preto, vermelho, verde, amarelo, azul, lilás, ciano e branco, e depois as mesmas mais vivas.
    /// Todas se leem no fundo do app, menos as que fazem papel de fundo: o preto no tema escuro e os dois brancos no claro.
    static let terminal = [
        par((0.10, 0.10, 0.115), (0.13, 0.12, 0.11)), vermelho, verde, amarelo, par((0.45, 0.59, 0.93), (0.15, 0.36, 0.72)), par((0.71, 0.57, 0.95), (0.49, 0.25, 0.68)), par((0.42, 0.79, 0.86), (0.04, 0.42, 0.50)), par((0.82, 0.81, 0.78), (0.87, 0.85, 0.81)),
        apagado, par((1, 0.56, 0.54), (0.80, 0.14, 0.10)), par((0.60, 0.90, 0.65), (0.08, 0.49, 0.20)), par((1, 0.86, 0.54), (0.58, 0.39, 0)), par((0.62, 0.73, 0.98), (0.18, 0.40, 0.82)), par((0.81, 0.71, 0.99), (0.56, 0.28, 0.78)), par((0.63, 0.91, 0.96), (0, 0.46, 0.55)), par((1, 1, 1), (1, 1, 1)),
    ]
    /// A letra e os sinais por cima de um botão ou etiqueta de cor.
    static let sobreCor = par((0, 0, 0), (1, 1, 1))
    /// O contorno dos botões.
    static let contorno = par((1, 1, 1), (0, 0, 0), opaco: (0.14, 0.14))
    /// O que escurece o app por trás de uma janelinha.
    static let veu = par((0, 0, 0), (0.13, 0.12, 0.11), opaco: (0.72, 0.45))
    /// O corpo dos bichinhos é o mesmo nos dois temas.
    static let pele = Color(red: 0.85, green: 0.47, blue: 0.34)
    /// O branco das roupas: no claro, um tom que não some no fundo.
    static let pano = par((0.95, 0.94, 0.90), (0.82, 0.80, 0.75))

    static func corpo(_ tamanho: CGFloat = 13) -> Font { .system(size: tamanho, design: .monospaced) }
}

/// Retângulo com os cantos recortados em degrau, a "borda arredondada" do pixel art.
struct FormaPixel: Shape {
    var degrau: CGFloat = 4
    func path(in r: CGRect) -> Path {
        let d = min(degrau, r.width / 2, r.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + d, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - d, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - d, y: r.minY + d))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + d))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - d))
        p.addLine(to: CGPoint(x: r.maxX - d, y: r.maxY - d))
        p.addLine(to: CGPoint(x: r.maxX - d, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + d, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + d, y: r.maxY - d))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - d))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + d))
        p.addLine(to: CGPoint(x: r.minX + d, y: r.minY + d))
        p.closeSubpath()
        return p
    }
}

/// Título em letra de pixel que se encurta para caber.
struct TituloPixel: View {
    let texto: String
    init(_ texto: String) { self.texto = texto }
    var body: some View {
        if FontePixel.desenha(texto) { pixel }
        else { Text(texto).font(Tema.corpo(17).weight(.semibold)).lineLimit(1) }
    }
    private var pixel: some View {
        ViewThatFits(in: .horizontal) {
            TextoPixel(texto, ponto: 2)
            ForEach([42, 34, 27, 20, 14, 8], id: \.self) { n in
                if n < texto.count { TextoPixel(texto.prefix(n).trimmingCharacters(in: .whitespaces) + "…", ponto: 2) }
            }
        }.accessibilityElement().accessibilityLabel(texto)
    }
}

extension View {
    /// As cenas animadas são desenhos de noite: continuam escuras nos dois temas, com os botões e letras delas.
    func cenaNoturna(_ sim: Bool = true) -> some View { transformEnvironment(\.colorScheme) { if sim { $0 = .dark } } }
    /// Topo com a mesma altura e a mesma linha em todas as telas.
    func topoPixel() -> some View {
        padding(.top, 24).frame(maxWidth: .infinity, alignment: .leading).frame(height: 88)
            .background(Tema.painel)
            .overlay(alignment: .bottom) { Rectangle().fill(Tema.linha).frame(height: 2) }
    }
    func caixaPixel(_ fundo: Color = Tema.painel, borda: Color = Tema.linha, degrau: CGFloat = 4) -> some View {
        background(FormaPixel(degrau: degrau).fill(fundo))
            .overlay(FormaPixel(degrau: degrau).stroke(borda, lineWidth: 2))
    }
}

struct BotaoPixel: ButtonStyle {
    var cor: Color = Tema.elevado
    var letra: Color = Tema.texto
    @Environment(\.isEnabled) private var ativo
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Tema.corpo(12).weight(.semibold))
            .foregroundStyle(letra)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(FormaPixel(degrau: 3).fill(cor))
            .overlay(FormaPixel(degrau: 3).stroke(Tema.contorno, lineWidth: 2))
            .offset(y: configuration.isPressed ? 2 : 0)
            .opacity(ativo ? 1 : 0.4)
            .contentShape(Rectangle())
    }
}

/// Há uma cena cobrindo o topo da tela: o que fica por cima dela usa as cores da noite.
struct CenaNoTopo: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = nextValue() || value }
}

extension View {
    /// O botão Pular de todas as cenas: sempre no canto de baixo, à direita, e também na tecla Esc.
    func botaoPular(_ mostrar: Bool = true, acao: @escaping () -> Void) -> some View {
        overlay(alignment: .bottomTrailing) {
            if mostrar { Button("Pular", action: acao).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction).padding(24).cenaNoturna() }
        }.preference(key: CenaNoTopo.self, value: mostrar)
    }
}

/// De que lados ainda há conteúdo fora da vista.
struct SobraRolagem: Equatable {
    var acima = false, abaixo = false
    init() {}
    /// A folga evita um esfumaçado por causa de frações de ponto.
    init(visivel: CGRect, altura: CGFloat) {
        guard visivel.height > 0 else { return }
        acima = visivel.minY > 4
        abaixo = visivel.maxY < altura - 4
    }
}

/// O TextEditor não avisa o SwiftUI quando rola; este vigia mede a rolagem direto no AppKit.
private struct VigiaEditor: NSViewRepresentable {
    /// Com uma janelinha por cima, o Tab ainda levaria o cursor ao editor de trás, que aceita texto mesmo desligado.
    let ligado: Bool
    let mudou: (SobraRolagem) -> Void
    final class Vigia: NSView {
        var mudou: (SobraRolagem) -> Void = { _ in }
        var ligado = true { didSet { if ligado != oldValue { ligar() } } }
        private func ligar() { if let t = editor?.documentView as? NSTextView, t.isEditable != ligado { t.isEditable = ligado; t.isSelectable = ligado } }
        private weak var editor: NSScrollView?
        private var ultima = SobraRolagem()
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); procurar() }
        override func layout() { super.layout(); procurar() }
        func procurar() {
            // Depois do desenho: na hora da chamada, o editor pode ainda não estar na janela.
            DispatchQueue.main.async { [weak self] in
                guard let self, let raiz = window?.contentView else { return }
                let aqui = convert(bounds, to: nil)
                if editor?.window == nil, let e = Self.maisParecido(Self.editores(raiz), aqui) {
                    NotificationCenter.default.removeObserver(self)
                    editor = e
                    e.contentView.postsBoundsChangedNotifications = true; e.documentView?.postsFrameChangedNotifications = true
                    NotificationCenter.default.addObserver(self, selector: #selector(medir), name: NSView.boundsDidChangeNotification, object: e.contentView)
                    NotificationCenter.default.addObserver(self, selector: #selector(medir), name: NSView.frameDidChangeNotification, object: e.documentView)
                }
                // O macOS trocaria "---" por travessão e as aspas retas por curvas, e a nota do Obsidian perderia o cabeçalho.
                if let t = editor?.documentView as? NSTextView { t.isAutomaticDashSubstitutionEnabled = false; t.isAutomaticQuoteSubstitutionEnabled = false }
                ligar()
                medir()
            }
        }
        @objc private func medir() {
            guard let e = editor, let d = e.documentView else { return }
            let s = SobraRolagem(visivel: e.contentView.bounds, altura: d.frame.height)
            if s != ultima { ultima = s; mudou(s) }
        }
        /// Com uma janelinha por cima, dois editores se cruzam: vale o que ocupa a mesma área.
        private static func maisParecido(_ todos: [NSScrollView], _ aqui: NSRect) -> NSScrollView? {
            func sobra(_ e: NSScrollView) -> CGFloat {
                let r = e.convert(e.bounds, to: nil), i = r.intersection(aqui)
                return r.width * r.height + aqui.width * aqui.height - 2 * i.width * i.height
            }
            return todos.filter { $0.convert($0.bounds, to: nil).intersects(aqui) }.min { sobra($0) < sobra($1) }
        }
        private static func editores(_ v: NSView) -> [NSScrollView] {
            if let s = v as? NSScrollView, s.documentView is NSTextView { return [s] }
            return v.subviews.flatMap(editores)
        }
    }
    func makeNSView(context: Context) -> Vigia { let v = Vigia(); v.mudou = mudou; return v }
    func updateNSView(_ v: Vigia, context: Context) { v.mudou = mudou; v.ligado = ligado; v.procurar() }
}

/// Rola com o mouse ou o trackpad, sem barra; a borda esfumaçada avisa que há mais.
private struct RolagemLimpa: ViewModifier {
    let fundo: Color
    let editor: Bool
    @Environment(\.isEnabled) private var ligado
    @State private var sobra = SobraRolagem()
    func body(content: Content) -> some View {
        content
            // `.hidden` não basta: com um mouse ligado, o macOS mostra a barra mesmo assim.
            // Só a vertical: o bloco de código, dentro da conversa, precisa da barra de lado.
            .scrollIndicators(.never, axes: .vertical)
            .onScrollGeometryChange(for: SobraRolagem.self) { SobraRolagem(visivel: $0.visibleRect, altura: $0.contentSize.height) } action: { _, s in if !editor { sobra = s } }
            .background { if editor { VigiaEditor(ligado: ligado) { sobra = $0 } } }
            .overlay(alignment: .top) { faixa(.top, .bottom, sobra.acima) }
            .overlay(alignment: .bottom) { faixa(.bottom, .top, sobra.abaixo) }
    }
    private func faixa(_ de: UnitPoint, _ ate: UnitPoint, _ visivel: Bool) -> some View {
        LinearGradient(colors: [fundo, fundo.opacity(0)], startPoint: de, endPoint: ate).frame(height: 28)
            .opacity(visivel ? 1 : 0).animation(.easeOut(duration: 0.15), value: visivel)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension View {
    /// `fundo` é a cor que está atrás da área que rola.
    func rolagemLimpa(_ fundo: Color = Tema.fundo, editor: Bool = false) -> some View { modifier(RolagemLimpa(fundo: fundo, editor: editor)) }
}
