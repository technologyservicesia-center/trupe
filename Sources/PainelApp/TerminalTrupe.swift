import AppKit
import PainelCore
import SwiftTerm
import SwiftUI
import Synchronization

/// Um terminal da sala Código: a tela é do SwiftTerm e o processo é do `Pseudoterminal`. Só este arquivo conhece o SwiftTerm.
/// Continua rodando quando a pessoa troca de tela; quem abre chama `encerrar()` ao fechar.
@MainActor @Observable final class TerminalAberto: Identifiable {
    let id = UUID()
    let pasta: URL
    let vista: NSView
    /// O programa em primeiro plano ou o nome do shell. Vem do processo, nunca do texto que ele escreve.
    private(set) var titulo: String
    /// Nulo quando o shell espera um comando.
    private(set) var rodando: String?
    /// Preenchido quando o shell termina.
    private(set) var codigo: Int32?
    /// Só recebe http e https, sem usuário nem senha no endereço.
    @ObservationIgnored var aoAbrirLink: (URL) -> Void = { _ in }
    /// Colar algo que rodaria sozinho pergunta antes. Sem ninguém para mostrar a pergunta, nada é colado.
    @ObservationIgnored var aoPerguntar: (Pergunta) -> Void = { _ in }
    @ObservationIgnored let tela = TelaTerminal()
    @ObservationIgnored private(set) var processo: Pseudoterminal!
    @ObservationIgnored private var relogio: Task<Void, Never>?
    private let porteiro = Porteiro(), shell: String

    /// Sem dizer o shell, vale o `SHELL` do ambiente.
    init(pasta: URL, ambiente: [String: String], shell: String? = nil, argumentos: [String] = ["-l"]) throws {
        let programa = shell ?? ambiente["SHELL"] ?? "/bin/zsh"
        self.pasta = pasta; self.shell = URL(filePath: programa).lastPathComponent; titulo = self.shell
        vista = MolduraTerminal(tela)
        let entrada = tela.feedSender, d = tela.terminalDimensions, filtro = Filtro()
        // Fora da thread principal, um pedaço por vez: quem escreve sem parar espera pela tela, e a tela não espera por ele.
        processo = try Pseudoterminal(shell: programa, argumentos: argumentos, ambiente: ambiente, pasta: pasta, colunas: d.cols, linhas: d.rows) { entrada.feed(byteArray: filtro.passar($0)[...]) } aoTerminar: { [weak self] codigo in
            entrada.feed(text: Self.fim(codigo))
            Task { @MainActor in self?.terminou(codigo) }
        }
        porteiro.dono = self; tela.terminalDelegate = porteiro
        tela.aoPerguntar = { [weak self] in self?.aoPerguntar($0) }
        tela.entendeColagem = { [weak self] in self.map { Self.entendem.contains($0.naFrente ?? $0.shell) } ?? false }
        relogio = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); self?.olhar() }
        }
    }

    /// Quem recebe um texto colado sem rodar as linhas. Nos outros, inclusive o `bash` do Mac, o `csh` e o `sqlite3`, a Trupe pergunta.
    private static let entendem: Set<String> = ["zsh", "fish", "claude", "codex", "vim", "nvim", "vi", "nano", "emacs", "micro", "hx", "tmux"]

    func focar() { (vista as? MolduraTerminal)?.focar() }
    /// O mesmo que `rodando`, mas perguntado agora: ele só é olhado uma vez por segundo.
    var naFrente: String? { codigo == nil ? processo.naFrente : nil }

    /// Fecha o shell e tudo o que foi aberto nele.
    func encerrar() async {
        relogio?.cancel()
        await processo.encerrar()
        tela.updateUiClosed()
    }

    private func olhar() {
        let agora = codigo == nil ? processo.naFrente : nil, nome = agora ?? shell
        if rodando != agora { rodando = agora }
        if titulo != nome { titulo = nome }
    }
    private func terminou(_ c: Int32) { codigo = c; relogio?.cancel(); olhar() }

    /// A linha discreta do fim. Antes dela, desfaz o que um programa morto no meio deixou: sequência pela metade, tela cheia, mouse e cursor.
    private nonisolated static func fim(_ codigo: Int32) -> String {
        "\u{18}\u{1B}[?1047l\u{1B}[?1003l\u{1B}[!p\u{1B}[?25l\r\n\u{1B}[90mTerminal encerrado\(codigo == 0 ? "" : " com o código \(codigo)").\u{1B}[0m"
    }
}

/// O `LimiteAcentos` de um terminal. A saída chega em ordem, mas fora da thread principal.
private final class Filtro: Sendable {
    private let limite = Mutex(LimiteAcentos())
    func passar(_ b: [UInt8]) -> [UInt8] { limite.withLock { $0.passar(b) } }
}

/// Tudo o que um programa pode pedir ao app pelo terminal passa por aqui, e a regra é recusar: texto na tela não mexe no Mac.
/// Ficam de fora, de propósito, os pedidos que o SwiftTerm já recusa quando ninguém responde: ler e escrever na área de transferência
/// (OSC 52 e 5522), receber arquivo (OSC 1337) e mostrar aviso. ⌘C e ⌘V são da pessoa e não passam por aqui.
@MainActor private final class Porteiro: TerminalViewDelegate {
    weak var dono: TerminalAberto?

    // O caminho normal: teclas e respostas vão para o processo, e ele sabe o tamanho da tela.
    func send(source: TerminalView, data: ArraySlice<UInt8>) { dono?.processo.escrever(data) }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) { dono?.processo.redimensionar(colunas: newCols, linhas: newRows) }

    // Link: só com ⌘ e clique, e só endereço da web. O dono mostra o endereço e pergunta antes de abrir.
    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) { if let u = Self.web(request.link) { dono?.aoAbrirLink(u) } }
    /// Com nome e senha no endereço, "https://banco.com@outro.com" engana quem lê; com caractere invisível ou "%2F" no nome do site, também.
    static func web(_ link: String) -> URL? {
        guard !ResumoFerramenta.visivel(link).1, !link.contains(where: \.isWhitespace), let u = URL(string: link), ["http", "https"].contains(u.scheme?.lowercased()),
              let site = u.host(percentEncoded: true), !site.isEmpty, !site.contains("%"), u.user() == nil, u.password() == nil else { return nil }
        return u
    }

    // Título, pasta e som: ignorados.
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func bell(source: TerminalView) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

/// A tela do SwiftTerm com a cara e as regras da Trupe.
final class TelaTerminal: TerminalView, CampoDeTexto {
    /// De onde ⌘V lê e onde ⌘C escreve. Os testes usam uma própria.
    var area = NSPasteboard.general
    var aoPerguntar: (Pergunta) -> Void = { _ in }
    /// Quem espera o texto sabe que ele foi colado.
    var entendeColagem: () -> Bool = { false }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 300), font: .monospacedSystemFont(ofSize: 12, weight: .regular), options: TerminalOptions(
            cursorStyle: .steadyBlock, scrollback: 5000,
            // Nenhuma imagem: por esses pedidos um programa mandaria o app ler arquivos do disco ou gastar memória à vontade.
            enableSixelReported: false, kittyGraphics: KittyGraphicsConfiguration(storageLimitBytesPerScreen: 0, localMediaPolicy: []),
            inlineImages: InlineImageConfiguration(maximumPixelDimension: 0, maximumDecodedBytes: 0, maximumDisplayDimension: 0, maximumDisplayRows: 0, maximumExplicitColumns: 0),
            maximumOscBytes: 1_048_576, kittyClipboardPolicy: [],
            // Sem link escondido atrás de um texto: o endereço que abre é o que está escrito na tela.
            enableOsc8Hyperlinks: false,
            // Nenhum programa lê de volta o que outro escreveu na tela.
            enableRectangularAreaChecksum: false))
        // Cor que o programa escolheu para outro fundo muda só o bastante para dar para ler.
        minimumContrastRatio = 3
        pintar()
        // Option escreve ç, ~ e os acentos. Nas teclas sem letra, continua valendo: ⌥⌫ apaga a palavra.
        optionAsMetaKey = false; optionAsMetaKeyForFunctionalKeys = true
        bellStyle = .none
        // Sem barra, como no resto do app: a rodinha e o trackpad continuam rolando.
        for v in subviews where v is NSScroller || v.identifier?.rawValue == "SwiftTermOverlayScrollerIndicator" { v.removeFromSuperview() }
    }
    required init?(coder: NSCoder) { nil }

    /// As cores do tema em que a janela está. O SwiftTerm guarda os números, e não a cor que muda sozinha: ao trocar, faz de novo.
    private func pintar() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            func cor(_ c: SwiftUI.Color) -> NSColor { NSColor(c).usingColorSpace(.sRGB) ?? .white }
            nativeBackgroundColor = cor(Tema.fundo); nativeForegroundColor = cor(Tema.texto)
            installColors(Tema.terminal.map { let c = cor($0); return .init(red: UInt16(c.redComponent * 65535), green: UInt16(c.greenComponent * 65535), blue: UInt16(c.blueComponent * 65535)) })
            // O cursor fica com a cor da letra: é a ela que ele volta quando um programa devolve a cor padrão, como o vim faz.
            selectedTextBackgroundColor = cor(Tema.laranja); selectedTextForegroundColor = cor(Tema.sobreCor)
            linkColor = cor(Tema.laranja); progressBarColor = cor(Tema.laranja)
        }
        // O programa que acompanha o tema fica sabendo da troca.
        updateColorScheme(effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? .light : .dark)
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); pintar() }

    /// O Tab de uma janelinha por cima não pode trazer o teclado para cá: entra só com o clique ou `focar()`.
    override var canBecomeKeyView: Bool { false }
    /// O menu cinza do macOS não aparece no app.
    override func menu(for event: NSEvent) -> NSMenu? { nil }
    override func pointerShowsHand(overLink link: String, isExplicit: Bool) -> Bool { Porteiro.web(link) != nil }

    override func copy(_ sender: Any) {
        guard let t = getSelection(), !t.isEmpty else { return }
        area.clearContents(); area.setString(t, forType: .string)
    }
    /// O programa que entende colagem recebe tudo marcado, e nada roda sozinho. Nos outros, cada linha rodaria ao entrar: mostra o texto e pergunta.
    override func paste(_ sender: Any) {
        // Por regex, que olha caractere por caractere: um acento logo depois esconderia a quebra de linha da busca comum.
        // Com o Mac muito ocupado, a primeira leitura às vezes volta vazia, e a segunda, certa.
        guard let t = (area.string(forType: .string) ?? area.string(forType: .string))?.replacingOccurrences(of: "\r\n?", with: "\n", options: .regularExpression), !t.isEmpty else { return }
        unmarkText()
        // A marca de colagem não basta: um texto que só passou pela tela pode tê-la ligado.
        if !t.unicodeScalars.contains("\n") || terminalInputStateSnapshot()?.bracketedPasteMode == true && entendeColagem() { return pasteText(t) }
        if t.unicodeScalars.count > Self.maiorColagem {
            return aoPerguntar(Pergunta(titulo: "Texto grande demais", texto: "O programa aberto rodaria cada linha assim que ela entrasse, e o texto é comprido demais para conferir aqui. Guarde num arquivo e rode o arquivo.", acao: "Entendi", aviso: true))
        }
        aoPerguntar(Pergunta(titulo: "Colar no terminal?", texto: "O programa aberto pode rodar cada linha assim que ela entra. Confira tudo antes de colar.", trecho: ResumoFerramenta.visivel(t).0, acao: "Colar", perigo: true) { [weak self] in
            // A marca iria junto do texto e estragaria a primeira linha: sem um "cd", o resto rodaria na pasta errada.
            if let self, !entendeColagem() { feed(text: "\u{1B}[?2004l") }
            self?.pasteText(t)
        })
    }
    static let maiorColagem = 20_000

    /// A busca do SwiftTerm guardaria o que a pessoa procura numa área que todos os apps leem.
    override func performFindPanelAction(_ sender: Any?) {}
    override func performTextFinderAction(_ sender: Any?) {}
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        ![#selector(performFindPanelAction(_:)), #selector(performTextFinderAction(_:))].contains(item.action) && super.validateUserInterfaceItem(item)
    }

    /// ⌘K: some o que passou, e a linha do cursor sobe para o alto. Num programa de tela cheia, a tela é dele.
    func limpar() {
        guard terminalInputStateSnapshot()?.isAlternateBuffer == false else { return }
        let linha = terminalStateSnapshot().cursor.row
        if linha > 0 { feed(text: "\u{1B}[\(linha)S\u{1B}[\(linha)A") }
        clearScrollback()
    }
}

/// A margem em volta da tela, os atalhos com ⌘ e os arquivos arrastados.
final class MolduraTerminal: NSView {
    private let tela: TelaTerminal
    /// `focar()` chamado antes de a vista entrar numa janela.
    private var querFoco = false

    init(_ tela: TelaTerminal) {
        self.tela = tela
        super.init(frame: tela.frame.insetBy(dx: -12, dy: -10))
        addSubview(tela); ajustar(); registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ r: NSRect) { NSColor(Tema.fundo).setFill(); bounds.fill() }
    override func resizeSubviews(withOldSize _: NSSize) { ajustar() }
    /// Pequena demais para mostrar texto, a tela fica como estava: refazer as linhas com duas colunas estragaria o que já passou.
    private func ajustar() { let r = bounds.insetBy(dx: 12, dy: 10); if r.width > 60, r.height > 20 { tela.frame = r } }

    func focar() {
        guard let window else { querFoco = true; return }
        if caixaLigada { window.makeFirstResponder(tela) }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, querFoco { querFoco = false; focar() }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func mouseDown(with e: NSEvent) { focar() }

    /// Só com ⌘: tudo o que leva Control é do programa.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.type == .keyDown, window?.firstResponder === tela else { return super.performKeyEquivalent(with: e) }
        switch (e.charactersIgnoringModifiers?.lowercased(), e.modifierFlags.intersection([.command, .option, .control, .shift])) {
        case ("c", .command): tela.copy(self)
        case ("v", .command): tela.paste(self)
        case ("k", .command): tela.limpar()
        // No SwiftTerm, ⌥⌘O faria o Option deixar de escrever acentos.
        case ("o", [.command, .option]): break
        default: return super.performKeyEquivalent(with: e)
        }
        return true
    }

    override func draggingEntered(_ s: any NSDraggingInfo) -> NSDragOperation { caixaLigada && !Self.arquivos(s.draggingPasteboard).isEmpty ? .copy : [] }
    override func performDragOperation(_ s: any NSDraggingInfo) -> Bool { caixaLigada && receber(s.draggingPasteboard) }
    /// Escreve o caminho de cada arquivo, sem rodar nada.
    func receber(_ area: NSPasteboard) -> Bool {
        let a = Self.arquivos(area)
        guard !a.isEmpty else { return false }
        tela.pasteText(a.map { Self.paraShell($0.path) + " " }.joined()); focar()
        return true
    }
    private static func arquivos(_ a: NSPasteboard) -> [URL] { a.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }

    /// Como o Terminal do macOS, com uma barra antes de cada caractere especial. Um nome de arquivo pode ter até quebra de linha,
    /// que rodaria o que vem depois: os caracteres de controle viram código.
    static func paraShell(_ caminho: String) -> String {
        caminho.unicodeScalars.map { c in
            if c.properties.generalCategory == .control { return "$'" + String(c).utf8.map { String(format: "\\x%02x", $0) }.joined() + "'" }
            return !c.isASCII || c.properties.isAlphabetic || c.properties.numericType != nil || "/._-+,:@%".unicodeScalars.contains(c) ? String(c) : "\\\(c)"
        }.joined()
    }
}
