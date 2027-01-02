import AppKit
import PainelCore
import SwiftUI

/// As cores do editor. As que o `Tema` não tem ganham aqui a versão escura e a clara.
enum CoresEditor {
    static let fundo = NSColor(Tema.fundo), letra = NSColor(Tema.texto), numeros = NSColor(Tema.apagado), cursor = NSColor(Tema.laranja)
    /// Discreta, para as oito cores do código continuarem legíveis por cima.
    static let selecao = par((0.17, 0.19, 0.28), (0.86, 0.83, 0.70))
    private static let palavra = par((0.96, 0.60, 0.44), (0.60, 0.21, 0.09)), textos = par((0.55, 0.83, 0.58), (0.08, 0.36, 0.16)), comentario = par((0.64, 0.63, 0.60), (0.35, 0.33, 0.30))
    private static let numero = par((0.95, 0.77, 0.35), (0.46, 0.30, 0.00)), tipo = par((0.45, 0.80, 0.86), (0.02, 0.34, 0.42)), funcao = par((0.58, 0.74, 0.98), (0.10, 0.28, 0.63))
    private static let marca = par((0.85, 0.67, 0.95), (0.46, 0.18, 0.57)), titulo = par((0.97, 0.63, 0.74), (0.63, 0.09, 0.30))

    private static func par(_ escuro: (Double, Double, Double), _ claro: (Double, Double, Double)) -> NSColor {
        let e = NSColor(srgbRed: escuro.0, green: escuro.1, blue: escuro.2, alpha: 1), c = NSColor(srgbRed: claro.0, green: claro.1, blue: claro.2, alpha: 1)
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? c : e }
    }
    static func de(_ t: Trecho.Tipo) -> NSColor {
        switch t { case .palavra: palavra; case .texto: textos; case .comentario: comentario; case .numero: numero; case .tipo: tipo; case .funcao: funcao; case .marca: marca; case .titulo: titulo }
    }
}

/// Onde cada linha começa. Só o pedaço editado é relido: um arquivo grande não pesa a cada tecla.
struct LinhasTexto {
    private(set) var comecos: [Int]
    init(_ t: NSString) { comecos = [0] + Self.depoisDasQuebras(t, NSRange(location: 0, length: t.length)) }
    /// `novo` é a faixa já trocada, e `delta`, quanto o texto cresceu.
    mutating func mudou(_ t: NSString, _ novo: NSRange, _ delta: Int) {
        let a = depois(novo.location), b = depois(novo.upperBound - delta), novas = Self.depoisDasQuebras(t, novo)
        comecos.replaceSubrange(a..<b, with: novas)
        if delta != 0 { for k in (a + novas.count)..<comecos.count { comecos[k] += delta } }
    }
    /// A linha que tem a posição, a partir de zero.
    func linha(_ p: Int) -> Int { depois(p) - 1 }
    /// Quantos espaços o arquivo usa em cada nível: 2 ou 4. Nulo quando as linhas recuadas usam mais a tabulação. As linhas em branco não contam.
    func recuo(_ t: NSString) -> Int? {
        var tabulacoes = 0, espacos = 0, menor = 4
        for c in comecos where c < t.length {
            let x = t.character(at: c); guard x == 32 || x == 9 else { continue }
            var f = c + 1; while f < t.length, f - c < 64, t.character(at: f) == 32 || t.character(at: f) == 9 { f += 1 }
            if f >= t.length || t.character(at: f) == 10 { continue }
            if x == 9 { tabulacoes += 1 } else { espacos += 1; if f - c == 2, t.character(at: c + 1) == 32 { menor = 2 } }
        }
        return tabulacoes > espacos ? nil : menor
    }
    /// Quantas linhas começam até `p`.
    private func depois(_ p: Int) -> Int {
        var a = 0, b = comecos.count
        while a < b { let m = (a + b) / 2; if comecos[m] <= p { a = m + 1 } else { b = m } }
        return a
    }
    private static func depoisDasQuebras(_ t: NSString, _ r: NSRange) -> [Int] {
        guard r.length > 0 else { return [] }
        let u = [UInt16](unsafeUninitializedCapacity: r.length) { b, n in t.getCharacters(b.baseAddress!, range: r); n = r.length }
        var achadas: [Int] = []
        for k in 0..<u.count where u[k] == 10 { achadas.append(r.location + k + 1) }
        return achadas
    }
}

/// Editor de código com números de linha. Guarda o próprio texto, cursor e desfazer, e por isso pode sair da tela e voltar.
@MainActor final class CaixaEditor: NSView, NSTextViewDelegate, NSTextStorageDelegate {
    let campo: CampoCodigo, rolagem = NSScrollView(), numeros = NumerosDeLinha()
    /// Um por arquivo: o da janela misturaria os textos de duas abas.
    let historico = UndoManager()
    var aoMudar: () -> Void = {}
    var texto: String { deposito.string }

    private let deposito = NSTextStorage(), desenho = DesenhoCodigo(), linguagem: Linguagem?, soLeitura: Bool
    private(set) var linhas: LinhasTexto
    /// As cores do texto como ele estava na última leitura. `velhas`: o texto já mudou depois dela.
    private(set) var trechos: [Trecho] = []
    private(set) var velhas = false
    private var pintado: NSRange?, leitura: Task<Void, Never>?
    private var achados: (termo: String, onde: [NSRange])?
    private var trocando = false, querTeclado = false

    /// Quantas letras ocupa uma tabulação.
    private static let tabulacao = 4
    private static let fonte = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private static let atributos: [NSAttributedString.Key: Any] = {
        let p = NSMutableParagraphStyle(); p.tabStops = []; p.defaultTabInterval = CGFloat(tabulacao) * ("0" as NSString).size(withAttributes: [.font: fonte]).width
        return [.font: fonte, .foregroundColor: CoresEditor.letra, .paragraphStyle: p]
    }()

    init(_ texto: String, linguagem: Linguagem?, soLeitura: Bool) {
        self.linguagem = linguagem == .nenhuma ? nil : linguagem; self.soLeitura = soLeitura; linhas = LinhasTexto(texto as NSString)
        let tamanho = NSRect(x: 0, y: 0, width: 600, height: 400), caixa = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        caixa.widthTracksTextView = true; caixa.lineFragmentPadding = 6
        // TextKit 1: com 2 MB, abre e digita dezenas de vezes mais rápido que o 2.
        desenho.allowsNonContiguousLayout = true; desenho.addTextContainer(caixa); deposito.addLayoutManager(desenho)
        campo = CampoCodigo(frame: tamanho, textContainer: caixa)
        super.init(frame: tamanho)
        deposito.setAttributedString(NSAttributedString(string: texto, attributes: Self.atributos)); deposito.delegate = self
        campo.preparar(soLeitura: soLeitura); campo.typingAttributes = Self.atributos; campo.defaultParagraphStyle = Self.atributos[.paragraphStyle] as? NSParagraphStyle
        // O macOS deixaria o cursor no fim do arquivo.
        campo.setSelectedRange(NSRange(location: 0, length: 0)); campo.delegate = self
        rolagem.documentView = campo; rolagem.drawsBackground = true; rolagem.backgroundColor = CoresEditor.fundo; rolagem.automaticallyAdjustsContentInsets = false
        // Sem barra, como nas outras telas; as linhas sempre quebram, e não há o que rolar de lado.
        rolagem.hasVerticalScroller = false; rolagem.hasHorizontalScroller = false; rolagem.horizontalScrollElasticity = .none
        rolagem.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(rolou), name: NSView.boundsDidChangeNotification, object: rolagem.contentView)
        numeros.caixa = self; clipsToBounds = true
        addSubview(rolagem); addSubview(numeros); arrumar(); vestir(); realcar(espera: .zero)
    }
    required init?(coder: NSCoder) { nil }

    // MARK: contrato

    /// Troca só o pedaço diferente: o resto do texto, o cursor e a rolagem ficam onde estavam.
    func trocar(_ texto: String) {
        if campo.hasMarkedText() { campo.unmarkText() }
        let (r, meio) = Self.diferenca(self.texto as NSString, texto as NSString)
        guard r.length > 0 || !meio.isEmpty else { return }
        let antes = linhas, cursor = campo.selectedRange(), topo = ancora(), novo = NSRange(location: r.location, length: (meio as NSString).length)
        trocando = true; defer { trocando = false }
        if soLeitura { deposito.replaceCharacters(in: r, with: NSAttributedString(string: meio, attributes: Self.atributos)) } else {
            // Atrás de uma janelinha o campo fica desligado, e o arquivo pode mudar no disco assim mesmo.
            let ligado = campo.isEditable; campo.isEditable = true; defer { campo.isEditable = ligado }
            substituir(r, meio)
        }
        func levar(_ p: Int) -> Int {
            if p <= r.location { return p }
            if p >= r.upperBound { return p + novo.length - r.length }
            // Dentro do pedaço trocado, a mesma linha e a mesma coluna.
            let l = antes.linha(p), k = min(l, linhas.comecos.count - 1), fim = k + 1 < linhas.comecos.count ? linhas.comecos[k + 1] - 1 : deposito.length
            return min(max(min(linhas.comecos[k] + p - antes.comecos[l], fim), novo.location), novo.upperBound)
        }
        let a = levar(cursor.location), b = cursor.length == 0 ? a : max(a, levar(cursor.upperBound))
        campo.setSelectedRange(deposito.mutableString.rangeOfComposedCharacterSequences(for: NSRange(location: a, length: b - a)))
        voltar(levar(topo.posicao), topo.y); arrumar()
    }
    /// Sem diferença de acento nem de maiúscula, como a busca do projeto. O achado fica selecionado e à vista; o teclado continua onde estava.
    func procurar(_ termo: String, passo: Int) -> (atual: Int, total: Int) {
        if achados?.termo != termo { achados = (termo, Self.todos(termo, texto as NSString)) }
        guard let onde = achados?.onde, !onde.isEmpty else { return (0, 0) }
        let s = campo.selectedRange()
        // O primeiro a partir do cursor é o atual, se já estiver selecionado; senão, é o próximo.
        let i = onde.firstIndex { $0.location >= s.location } ?? onde.count
        let nele = i < onde.count && onde[i].location == s.location && s.length > 0
        let k = passo > 0 && !nele ? i + passo - 1 : i + passo, n = (k % onde.count + onde.count) % onde.count
        campo.setSelectedRange(onde[n]); mostrar(onde[n].location)
        return (n + 1, onde.count)
    }
    /// A partir de 1. Fora do arquivo, vai à linha mais próxima.
    func ir(linha: Int) {
        let p = linhas.comecos[min(max(linha, 1), linhas.comecos.count) - 1]
        campo.setSelectedRange(NSRange(location: p, length: 0)); mostrar(p)
    }
    /// Fora de uma janela, espera entrar nela.
    func focar() { querTeclado = window?.makeFirstResponder(campo) == nil }
    /// Outro campo vai receber o cursor: ao voltar para a tela, o editor não o toma.
    func largarTeclado() { querTeclado = false }

    /// O menor pedaço de `a` que, trocado, dá `b`.
    static func diferenca(_ a: NSString, _ b: NSString) -> (NSRange, String) {
        func letras(_ s: NSString) -> [UInt16] { s.length == 0 ? [] : [UInt16](unsafeUninitializedCapacity: s.length) { p, n in s.getCharacters(p.baseAddress!); n = s.length } }
        let x = letras(a), y = letras(b), menor = min(x.count, y.count)
        var i = 0; while i < menor, x[i] == y[i] { i += 1 }
        // Um emoji ocupa duas posições e não pode ser cortado ao meio.
        if i > 0, UTF16.isLeadSurrogate(x[i - 1]) { i -= 1 }
        var f = 0; while f < menor - i, x[x.count - 1 - f] == y[y.count - 1 - f] { f += 1 }
        if f > 0, UTF16.isTrailSurrogate(x[x.count - f]) { f -= 1 }
        return (NSRange(location: i, length: x.count - f - i), b.substring(with: NSRange(location: i, length: y.count - f - i)))
    }
    private static func todos(_ termo: String, _ t: NSString) -> [NSRange] {
        var r: [NSRange] = [], de = 0
        while !termo.isEmpty, de < t.length {
            let x = t.range(of: termo, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: de, length: t.length - de))
            if x.location == NSNotFound { break }
            r.append(x); de = max(x.upperBound, x.location + 1)
        }
        return r
    }

    // MARK: o texto mudou

    func undoManager(for view: NSTextView) -> UndoManager? { historico }
    func textDidChange(_ n: Notification) { arrumar(); if !trocando { aoMudar() } }
    nonisolated func textStorage(_ s: NSTextStorage, didProcessEditing m: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
        guard m.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated { linhas.mudou(deposito.mutableString, range, delta); achados = nil; numeros.needsDisplay = true; realcar() }
    }

    /// Uma edição só, que o ⌘Z desfaz separada do que veio antes e depois.
    private func substituir(_ r: NSRange, _ novo: String) {
        campo.breakUndoCoalescing()
        if campo.shouldChangeText(in: r, replacementString: novo) { deposito.replaceCharacters(in: r, with: NSAttributedString(string: novo, attributes: Self.atributos)); campo.didChangeText() }
        campo.breakUndoCoalescing()
    }

    // MARK: recuo

    func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
        // No meio de um acento, a tecla ainda é do teclado do macOS.
        guard campo.isEditable, !campo.hasMarkedText() else { return false }
        switch s {
        case #selector(NSResponder.insertNewline(_:)): quebrarLinha()
        case #selector(NSResponder.insertTab(_:)): recuar()
        case #selector(NSResponder.insertBacktab(_:)): mudarNivel(tirar: true)
        default: return false
        }
        return true
    }
    /// A linha nova repete o recuo da atual, só até o cursor.
    private func quebrarLinha() {
        let t = deposito.mutableString, p = campo.selectedRange().location, c = linhas.comecos[linhas.linha(p)]
        var f = c; while f < p, t.character(at: f) == 32 || t.character(at: f) == 9 { f += 1 }
        inserir("\n" + t.substring(with: NSRange(location: c, length: f - c)))
    }
    private func recuar() {
        let t = deposito.mutableString, s = campo.selectedRange(), l = linhas.linha(s.location)
        guard l == linhas.linha(s.upperBound) else { return mudarNivel(tirar: false) }
        guard let n = linhas.recuo(t) else { return inserir("\t") }
        var coluna = 0
        for c in t.substring(with: NSRange(location: linhas.comecos[l], length: s.location - linhas.comecos[l])) { coluna += c == "\t" ? Self.tabulacao - coluna % Self.tabulacao : 1 }
        inserir(String(repeating: " ", count: n - coluna % n))
    }
    private func inserir(_ s: String) { campo.breakUndoCoalescing(); campo.insertText(s, replacementRange: campo.selectedRange()); campo.breakUndoCoalescing() }
    /// Põe ou tira um nível em cada linha da seleção, numa troca só. As linhas vazias ficam como estão.
    private func mudarNivel(tirar: Bool) {
        let t = deposito.mutableString, s = campo.selectedRange(), n = linhas.recuo(t), nivel = n.map { String(repeating: " ", count: $0) } ?? "\t", largura = n ?? Self.tabulacao
        let a = linhas.linha(s.location), u = linhas.linha(s.upperBound)
        // Uma seleção que acaba no começo de uma linha não chegou a ela.
        let b = u > a && linhas.comecos[u] == s.upperBound ? u - 1 : u, ate = b + 1 < linhas.comecos.count ? linhas.comecos[b + 1] - 1 : t.length
        let novo = NSMutableString(); var mudancas: [(onde: Int, delta: Int)] = []
        for l in a...b {
            let c = linhas.comecos[l], fim = l < b ? linhas.comecos[l + 1] : ate; var k = 0
            if tirar {
                while k < largura, c + k < fim, t.character(at: c + k) == 32 { k += 1 }
                if k < largura, c + k < fim, t.character(at: c + k) == 9 { k += 1 }
                if k > 0 { mudancas.append((c, -k)) }
            } else if c < fim, t.character(at: c) != 10 { novo.append(nivel); mudancas.append((c, (nivel as NSString).length)) }
            novo.append(t.substring(with: NSRange(location: c + k, length: fim - c - k)))
        }
        guard !mudancas.isEmpty else { return }
        func levar(_ p: Int) -> Int { mudancas.reduce(p) { $1.onde < p ? $0 + max($1.delta, $1.onde - p) : $0 } }
        let topo = ancora()
        substituir(NSRange(location: linhas.comecos[a], length: ate - linhas.comecos[a]), novo as String)
        campo.setSelectedRange(NSRange(location: levar(s.location), length: levar(s.upperBound) - levar(s.location)))
        voltar(levar(topo.posicao), topo.y); realcarJa()
    }

    // MARK: cores

    /// Lê o texto fora da thread principal, um instante depois da última tecla.
    private func realcar(espera: Duration = .milliseconds(150)) {
        leitura?.cancel(); guard let linguagem else { return }
        velhas = true
        leitura = Task { [weak self] in
            if espera > .zero { try? await Task.sleep(for: espera) }
            guard !Task.isCancelled, let t = self?.texto else { return }
            let novas = await Self.ler(t, linguagem)
            guard !Task.isCancelled, let self else { return }
            trechos = novas; velhas = false; pintado = nil; pintar()
        }
    }
    /// Um pedaço trocado fica sem cor até a próxima leitura e piscaria: num arquivo comum, ela é feita na hora.
    private func realcarJa() {
        guard let linguagem, deposito.length < 100_000 else { return realcar(espera: .zero) }
        leitura?.cancel(); trechos = Realce.colorir(texto, linguagem); velhas = false; pintado = nil; pintar()
    }
    @concurrent private static func ler(_ t: String, _ l: Linguagem) async -> [Trecho] { Realce.colorir(t, l) }
    /// Só o que está à vista, com uma tela de folga. A cor vai por cima do texto, sem entrar nele nem no desfazer.
    private func pintar() {
        guard linguagem != nil, !velhas else { return }
        let vista = rolagem.documentVisibleRect, agora = letras(vista)
        if let p = pintado, p.location <= agora.location, p.upperBound >= agora.upperBound { return }
        let r = letras(vista.insetBy(dx: 0, dy: -vista.height))
        desenho.removeTemporaryAttribute(.foregroundColor, forCharacterRange: r)
        var a = 0, b = trechos.count
        while a < b { let m = (a + b) / 2; if trechos[m].fim <= r.location { a = m + 1 } else { b = m } }
        while a < trechos.count, trechos[a].inicio < r.upperBound { desenho.addTemporaryAttribute(.foregroundColor, value: CoresEditor.de(trechos[a].tipo), forCharacterRange: trechos[a].faixa); a += 1 }
        pintado = r
    }
    private func letras(_ r: NSRect) -> NSRange {
        let o = campo.textContainerOrigin
        return desenho.characterRange(forGlyphRange: desenho.glyphRange(forBoundingRect: r.offsetBy(dx: -o.x, dy: -o.y), in: campo.textContainer!), actualGlyphRange: nil)
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); vestir() }
    /// O cursor é uma camada e guardaria a cor do tema anterior; o resto escolhe a cor ao desenhar.
    private func vestir() {
        effectiveAppearance.performAsCurrentDrawingAppearance { if let c = CoresEditor.cursor.usingColorSpace(.sRGB) { campo.insertionPointColor = c } }
        for v in [campo, numeros, rolagem, rolagem.contentView] { v.needsDisplay = true }
    }

    // MARK: lugar

    override var isFlipped: Bool { true }
    override func layout() { super.layout(); arrumar() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if querTeclado, window != nil { focar() } }
    @objc private func rolou() { numeros.needsDisplay = true; pintar() }

    /// Põe os números ao lado do texto. Se a largura muda, as linhas quebram em outro lugar: a primeira à vista continua a mesma, e o cursor não some.
    private func arrumar() {
        let l = NumerosDeLinha.largura(linhas.comecos.count), novo = NSRect(x: l, y: 0, width: bounds.width - l, height: bounds.height)
        // Ao trocar de aba, a vista passa por um tamanho zero: apertar o texto ali perderia a rolagem.
        guard novo.width > 60, novo.height > 20, rolagem.frame != novo || numeros.frame.width != l else { return }
        let topo = ancora(), cursor = campo.selectedRange().location, via = aVista(cursor)
        numeros.frame = NSRect(x: 0, y: 0, width: l, height: bounds.height); rolagem.frame = novo
        // O campo ocupa a altura toda: um clique abaixo da última linha também põe o cursor.
        campo.minSize = NSSize(width: 0, height: novo.height); campo.sizeToFit()
        voltar(topo.posicao, topo.y); if via { mostrar(cursor) }
        numeros.needsDisplay = true; pintar()
    }
    /// A linha da tela que tem a posição, nas medidas do campo.
    private func lugar(_ p: Int) -> NSRect {
        let n = deposito.length, o = campo.textContainerOrigin
        if n == 0 || p >= n && deposito.mutableString.character(at: n - 1) == 10 {
            if n > 0 { desenho.ensureLayout(forCharacterRange: NSRange(location: n - 1, length: 1)) } else { desenho.ensureLayout(for: campo.textContainer!) }
            return desenho.extraLineFragmentRect.offsetBy(dx: o.x, dy: o.y)
        }
        return desenho.lineFragmentRect(forGlyphAt: desenho.glyphIndexForCharacter(at: min(p, n - 1)), effectiveRange: nil).offsetBy(dx: o.x, dy: o.y)
    }
    private func aVista(_ p: Int) -> Bool { let r = lugar(p), v = rolagem.documentVisibleRect; return r.minY >= v.minY && r.maxY <= v.maxY }
    /// A primeira posição à vista e a distância dela até o alto da tela.
    private func ancora() -> (posicao: Int, y: CGFloat) {
        let v = rolagem.documentVisibleRect, p = letras(NSRect(x: 0, y: v.minY, width: v.width, height: 1)).location
        return (p, lugar(p).minY - v.minY)
    }
    private func voltar(_ p: Int, _ y: CGFloat) { rolar(lugar(p).minY - y) }
    private func rolar(_ y: CGFloat) {
        let c = rolagem.contentView; c.scroll(to: NSPoint(x: 0, y: min(max(0, y), max(0, campo.frame.height - c.bounds.height)))); rolagem.reflectScrolledClipView(c)
    }
    /// Fora da vista, a linha vai para o meio da tela.
    private func mostrar(_ p: Int) {
        guard !aVista(p) else { return }
        campo.scrollRangeToVisible(NSRange(location: p, length: 0)); rolar(lugar(p).midY - rolagem.contentView.bounds.height / 2)
    }
    /// Os números à vista e o alto de cada um, nas medidas da coluna deles.
    func numerosAVista() -> [(numero: Int, y: CGFloat)] {
        let v = rolagem.documentVisibleRect, r = letras(v)
        var k = linhas.linha(r.location), saida: [(Int, CGFloat)] = []
        while k < linhas.comecos.count, linhas.comecos[k] <= r.upperBound {
            let y = lugar(linhas.comecos[k])
            if y.maxY > v.minY, y.minY < v.maxY { saida.append((k + 1, y.minY - v.minY)) }
            k += 1
        }
        return saida
    }
}

/// O campo do código: letra pura, sem os ajudantes de escrita do macOS nem o menu cinza.
final class CampoCodigo: NSTextView {
    private var soLeitura = false
    func preparar(soLeitura: Bool) {
        self.soLeitura = soLeitura
        isRichText = false; importsGraphics = false; allowsUndo = true; usesFontPanel = false; usesFindPanel = false; isEditable = !soLeitura; isSelectable = true
        isAutomaticQuoteSubstitutionEnabled = false; isAutomaticDashSubstitutionEnabled = false; isAutomaticTextReplacementEnabled = false; isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false; isAutomaticDataDetectionEnabled = false; isAutomaticTextCompletionEnabled = false; smartInsertDeleteEnabled = false
        isContinuousSpellCheckingEnabled = false; isGrammarCheckingEnabled = false; inlinePredictionType = .no; mathExpressionCompletionType = .no; writingToolsBehavior = .none
        drawsBackground = true; backgroundColor = CoresEditor.fundo; selectedTextAttributes = [.backgroundColor: CoresEditor.selecao]
        textContainerInset = NSSize(width: 0, height: 8); autoresizingMask = .width; isVerticallyResizable = true; isHorizontallyResizable = false
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        setAccessibilityLabel("Código")
    }
    /// `rolagemLimpa` liga e desliga o campo com a tela; o que é só para ler continua assim.
    override var isEditable: Bool { get { super.isEditable } set { super.isEditable = newValue && !soLeitura } }
    override func menu(for event: NSEvent) -> NSMenu? { nil }
    /// Um arquivo solto aqui viraria um caminho no meio do código. Texto arrastado continua valendo.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [.string] }
    override func draggingEntered(_ s: any NSDraggingInfo) -> NSDragOperation { Self.temArquivo(s.draggingPasteboard) ? [] : super.draggingEntered(s) }
    override func draggingUpdated(_ s: any NSDraggingInfo) -> NSDragOperation { Self.temArquivo(s.draggingPasteboard) ? [] : super.draggingUpdated(s) }
    override func prepareForDragOperation(_ s: any NSDraggingInfo) -> Bool { !Self.temArquivo(s.draggingPasteboard) && super.prepareForDragOperation(s) }
    static func temArquivo(_ a: NSPasteboard) -> Bool { a.availableType(from: [.fileURL]) != nil }
    /// O Esc abriria a lista de palavras do macOS.
    override func complete(_ sender: Any?) {}
}

/// Sem o teclado, o macOS pintaria a seleção de cinza, e o achado da busca ficaria difícil de ver.
private final class DesenhoCodigo: NSLayoutManager {
    override func fillBackgroundRectArray(_ r: UnsafePointer<NSRect>, count: Int, forCharacterRange f: NSRange, color: NSColor) {
        CoresEditor.selecao.set(); super.fillBackgroundRectArray(r, count: count, forCharacterRange: f, color: CoresEditor.selecao)
    }
}

/// A coluna dos números. Uma linha que quebra em várias tem um número só.
final class NumerosDeLinha: NSView {
    weak var caixa: CaixaEditor?
    private static let fonte = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static let algarismo = ("0" as NSString).size(withAttributes: [.font: fonte]).width
    static func largura(_ linhas: Int) -> CGFloat { (CGFloat(max(3, String(linhas).count)) * algarismo + 22).rounded(.up) }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    override func draw(_ r: NSRect) {
        CoresEditor.fundo.setFill(); bounds.intersection(r).fill()
        for (n, y) in caixa?.numerosAVista() ?? [] {
            let s = String(n) as NSString, a: [NSAttributedString.Key: Any] = [.font: Self.fonte, .foregroundColor: CoresEditor.numeros]
            // Dois pontos abaixo, a base fica na altura da base do código.
            s.draw(at: NSPoint(x: bounds.width - 10 - s.size(withAttributes: a).width, y: y + 2), withAttributes: a)
        }
    }
    override func scrollWheel(with e: NSEvent) { caixa?.rolagem.scrollWheel(with: e) }
}
