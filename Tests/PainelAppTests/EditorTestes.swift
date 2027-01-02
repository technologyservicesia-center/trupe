import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O editor de código numa janela invisível.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct EditorTestes {
    static let escuro = NSAppearance(named: .darkAqua)!, claro = NSAppearance(named: .aqua)!
    static let exemplo = """
    import Foundation

    /// Soma os itens do pedido, já com o desconto.
    @MainActor final class Pedido: Base {
        let itens = [1, 2.5, 0xFF], nome = "Olá, \\(cliente) 😀"
        func total(_ desconto: Double) -> Double {
            /* fim */ return itens.reduce(0) { $0 + $1 } * (1 - desconto) // esta linha é comprida de propósito, para quebrar em mais de uma e ter um número só
        }
    }

    """
    func janela(_ v: NSView, _ l: CGFloat = 700, _ a: CGFloat = 400, tema: NSAppearance = escuro) -> NSWindow {
        _ = NSApplication.shared
        let w = JanelaMuda(contentRect: NSRect(x: -4000, y: -4000, width: l, height: a), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.alphaValue = 0; w.appearance = tema
        v.frame = NSRect(x: 0, y: 0, width: l, height: a); v.autoresizingMask = [.width, .height]
        let fora = NSView(frame: v.frame); fora.addSubview(v); w.contentView = fora
        w.orderFrontRegardless(); w.layoutIfNeeded(); return w
    }
    func editor(_ t: String, _ l: Linguagem? = .swift, soLeitura: Bool = false, _ largura: CGFloat = 700, _ altura: CGFloat = 400) -> (CaixaEditor, NSWindow) {
        let e = CaixaEditor(t, linguagem: l, soLeitura: soLeitura); return (e, janela(e, largura, altura))
    }
    func respirar(_ ms: Int = 50) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    func colorido(_ e: CaixaEditor) async throws { for _ in 0..<300 where e.velhas { try await respirar(10) }; #expect(!e.velhas) }
    func digitar(_ e: CaixaEditor, _ s: String) { e.campo.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    func topo(_ e: CaixaEditor) -> CGFloat { e.rolagem.documentVisibleRect.minY }
    func cor(_ e: CaixaEditor, _ s: String) -> NSColor? {
        let r = (e.texto as NSString).range(of: s); return e.campo.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: r.location, effectiveRange: nil) as? NSColor
    }
    func linhas(_ n: Int) -> String { (1...n).map { "let linha\($0) = \($0)" }.joined(separator: "\n") }
    /// Em sRGB e com dois pontos por ponto: o monitor deste Mac tem cores próprias, e a letra fina mistura com o fundo.
    func papel(_ v: NSView, _ escala: Int = 2) throws -> NSBitmapImageRep {
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * escala, pixelsHigh: Int(v.bounds.height) * escala, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB))
        r.size = v.bounds.size; return r
    }
    func imagem(_ v: NSView) throws -> NSBitmapImageRep { let r = try papel(v); v.cacheDisplay(in: v.bounds, to: r); return r }
    /// Quantos pontos há de cada cor.
    @MainActor struct Pontos {
        var total = 0, cores: [UInt32: Int] = [:]
        init(_ r: NSBitmapImageRep) throws {
            let d = try #require(r.bitmapData), n = r.samplesPerPixel
            for y in 0..<r.pixelsHigh { var p = d + y * r.bytesPerRow; for _ in 0..<r.pixelsWide { cores[UInt32(p[0]) << 16 | UInt32(p[1]) << 8 | UInt32(p[2]), default: 0] += 1; total += 1; p += n } }
        }
        func de(_ c: NSColor, _ t: NSAppearance) -> Int {
            let a = EditorTestes.rgb(c, t).map { $0 * 255 }
            return cores.reduce(0) { n, x in abs(Double(x.key >> 16 & 255) - a[0]) < 5 && abs(Double(x.key >> 8 & 255) - a[1]) < 5 && abs(Double(x.key & 255) - a[2]) < 5 ? n + x.value : n }
        }
    }
    func foto(_ v: NSView, _ n: String) throws {
        guard let p = ProcessInfo.processInfo.environment["FOTOS"] else { return }
        try imagem(v).representation(using: .png, properties: [:])!.write(to: URL(filePath: "\(p)/\(n).png"))
    }

    // MARK: cores

    static func rgb(_ c: NSColor, _ a: NSAppearance) -> [Double] {
        var r: [Double] = []
        a.performAsCurrentDrawingAppearance { if let s = c.usingColorSpace(.sRGB) { r = [s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent].map(Double.init) } }
        return r
    }
    /// A conta do WCAG: 1 é a mesma cor, 21 é preto no branco.
    static func contraste(_ a: NSColor, _ b: NSColor, _ t: NSAppearance) -> Double {
        func luz(_ c: NSColor) -> Double { zip(rgb(c, t), [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + ($1.0 <= 0.04045 ? $1.0 / 12.92 : pow(($1.0 + 0.055) / 1.055, 2.4)) * $1.1 } }
        let x = luz(a), y = luz(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    @Test(arguments: Aparencia.allCases) func coresLegiveisNosDoisTemas(_ tema: Aparencia) {
        let t = tema == .claro ? Self.claro : Self.escuro
        #expect(abs(Self.contraste(.black, .white, t) - 21) < 0.01)
        let letras = [("letra", CoresEditor.letra)] + Trecho.Tipo.allCases.map { ($0.rawValue, CoresEditor.de($0)) }
        for (n, c) in letras + [("números", CoresEditor.numeros), ("cursor", CoresEditor.cursor)] {
            let x = Self.contraste(c, CoresEditor.fundo, t); #expect(x >= 4.5, "\(n) sobre o fundo: \(x)")
        }
        // O texto selecionado também se lê, e a seleção se distingue do fundo.
        for (n, c) in letras { let x = Self.contraste(c, CoresEditor.selecao, t); #expect(x >= 4.5, "\(n) sobre a seleção: \(x)") }
        let s = Self.contraste(CoresEditor.selecao, CoresEditor.fundo, t); #expect(s > 1.3, "seleção: \(s)")
        #expect(Set(letras.map { Self.rgb($0.1, t) }).count == 9)
        #expect((letras.map(\.1) + [CoresEditor.numeros, CoresEditor.cursor, CoresEditor.fundo, CoresEditor.selecao]).allSatisfy { Self.rgb($0, t)[3] == 1 })
    }
    @Test func cadaCorMudaComOTema() {
        for c in Trecho.Tipo.allCases.map(CoresEditor.de) + [CoresEditor.letra, CoresEditor.fundo, CoresEditor.numeros, CoresEditor.cursor, CoresEditor.selecao] { #expect(Self.rgb(c, Self.escuro) != Self.rgb(c, Self.claro)) }
        #expect(Self.rgb(CoresEditor.fundo, Self.claro) == Self.rgb(NSColor(Tema.fundo), Self.claro))
    }

    /// As camadas como estão na tela: mostraria uma cor congelada, que o desenho de novo esconde.
    func camadas(_ v: NSView) throws -> NSBitmapImageRep {
        let r = try papel(v, 1), c = try #require(NSGraphicsContext(bitmapImageRep: r)); try #require(v.layer).render(in: c.cgContext); return r
    }
    @Test func trocarOTemaMudaTudoNaHoraSemPerderNada() async throws {
        let t = Self.exemplo + linhas(200), (e, w) = editor(t); defer { w.close() }
        w.contentView?.wantsLayer = true; w.makeFirstResponder(e.campo)
        digitar(e, "// oi\n"); try await colorido(e)
        e.campo.scroll(NSPoint(x: 0, y: 40)); e.campo.setSelectedRange((e.texto as NSString).range(of: "func total")); try await respirar(100)
        // Outro teste, ao abrir uma pergunta, solta o teclado de todas as janelas. Daqui em diante não há espera.
        w.makeFirstResponder(e.campo)
        let selecao = e.campo.selectedRange(), y = topo(e), texto = e.texto, trechos = e.trechos
        for (i, (novo, velho, nome)) in [(Self.claro, Self.escuro, "claro"), (Self.escuro, Self.claro, "escuro")].enumerated() {
            w.appearance = novo; w.displayIfNeeded()
            let r = try Pontos(imagem(e)), fundo = r.de(CoresEditor.fundo, novo)
            #expect(fundo > r.total * 7 / 10, "\(nome): fundo em \(fundo) de \(r.total)")
            #expect(r.de(CoresEditor.fundo, velho) < r.total / 200)
            #expect(r.de(CoresEditor.selecao, novo) > 2000)
            for x in [Trecho.Tipo.palavra, .texto, .comentario, .numero, .tipo, .funcao, .marca] { #expect(r.de(CoresEditor.de(x), novo) > 10, "\(nome): \(x)") }
            let n = try Pontos(imagem(e.numeros)); #expect(n.de(CoresEditor.numeros, novo) > 20 && r.de(CoresEditor.letra, novo) > 100)
            // E o que já está na tela, sem pedir outro desenho.
            CATransaction.flush(); let c = try Pontos(camadas(try #require(w.contentView))), naTela = c.de(CoresEditor.fundo, novo)
            #expect(naTela > c.total * 7 / 10 && c.de(CoresEditor.fundo, velho) < c.total / 200, "\(nome): nas camadas, \(naTela) de \(c.total)")
            #expect(Self.rgb(e.campo.insertionPointColor, velho) == Self.rgb(CoresEditor.cursor, novo))
            #expect(e.campo.selectedRange() == selecao && e.texto == texto && e.historico.canUndo, "volta \(i)"); #expect(topo(e) == y, "volta \(i)"); #expect(e.trechos == trechos, "volta \(i)"); #expect(w.firstResponder === e.campo, "volta \(i)")
            try foto(e, "editor-\(nome)")
        }
        e.historico.undo(); #expect(e.texto == t)
    }
    /// Como a sala faz: o tema vem do SwiftUI.
    @Test func temaVindoDoSwiftUI() async throws {
        let e = CaixaEditor(Self.exemplo, linguagem: .swift, soLeitura: false), s = Estado(), w = janela(NSView(), 500, 300); defer { w.close() }
        w.contentView = NSHostingView(rootView: Sala(s: s, v: e)); try await colorido(e); try await respirar(200)
        for (claro, t) in [(false, Self.escuro), (true, Self.claro), (false, Self.escuro)] {
            s.claro = claro; try await respirar(300)
            let r = try Pontos(imagem(e)); #expect(r.de(CoresEditor.fundo, t) > r.total / 2 && r.de(CoresEditor.de(.comentario), t) > 10, "claro: \(claro)")
        }
    }
    /// Com o cursor na pesquisa, o achado continua com a cor de seleção do editor, e não com o cinza do macOS.
    @Test(arguments: Aparencia.allCases) func selecaoSemOTeclado(_ tema: Aparencia) async throws {
        let t = tema == .claro ? Self.claro : Self.escuro, (e, w) = editor(Self.exemplo); defer { w.close() }
        w.appearance = t; w.makeFirstResponder(nil); _ = e.procurar("itens do pedido", passo: 0); try await colorido(e); w.displayIfNeeded()
        let r = try Pontos(imagem(e)); #expect(w.firstResponder !== e.campo && r.de(CoresEditor.selecao, t) > 2000)
        try foto(e, "editor-achado-\(tema)")
    }

    // MARK: realce

    @Test func pintaSemSujarODocumento() async throws {
        var mudou = 0; let (e, w) = editor(Self.exemplo); defer { w.close() }
        e.aoMudar = { mudou += 1 }; try await colorido(e)
        #expect(cor(e, "import") == CoresEditor.de(.palavra) && cor(e, "/// Soma") == CoresEditor.de(.comentario) && cor(e, "Pedido:") == CoresEditor.de(.tipo) && cor(e, "\"Olá") == CoresEditor.de(.texto) && cor(e, "nome") == nil)
        #expect(e.texto == Self.exemplo && mudou == 0 && !e.historico.canUndo)
        let s = try #require(e.campo.textStorage); s.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: s.length)) { c, _, _ in #expect(c as? NSColor == CoresEditor.letra) }
    }
    /// A cor nova vem depois da última tecla, e a do resto do texto não some enquanto isso.
    @Test func pintaDeNovoDepoisDeDigitar() async throws {
        let (e, w) = editor(Self.exemplo); defer { w.close() }
        try await colorido(e)
        e.campo.setSelectedRange(NSRange(location: 0, length: 0)); digitar(e, "x"); #expect(e.velhas && cor(e, "/// Soma") == CoresEditor.de(.comentario))
        try await respirar(60); #expect(e.velhas); digitar(e, " ; let y = 1\n"); try await respirar(60); #expect(e.velhas)
        try await colorido(e)
        #expect(cor(e, "let y") == CoresEditor.de(.palavra) && cor(e, "1\n") == CoresEditor.de(.numero) && cor(e, "import") == CoresEditor.de(.palavra))
        // Um comentário aberto pinta o que vem depois, e fechar o texto devolve as cores.
        e.campo.setSelectedRange(NSRange(location: 0, length: 0)); digitar(e, "/*"); try await colorido(e); #expect(cor(e, "import") == CoresEditor.de(.comentario))
        e.campo.deleteBackward(nil); e.campo.deleteBackward(nil); try await colorido(e); #expect(cor(e, "import") == CoresEditor.de(.palavra) && cor(e, "nome") == nil)
    }
    @Test func pintaOQueAparecerAoRolar() async throws {
        let (e, w) = editor(linhas(3000)); defer { w.close() }
        try await colorido(e); #expect(cor(e, "let linha2500 ") == nil)
        e.ir(linha: 2500); try await respirar(); #expect(cor(e, "let linha2500 ") == CoresEditor.de(.palavra) && cor(e, "2501\n") == CoresEditor.de(.numero))
    }
    @Test(arguments: [Linguagem?.none, .nenhuma]) func semLinguagemNaoPinta(_ l: Linguagem?) async throws {
        let (e, w) = editor(Self.exemplo, l); defer { w.close() }
        try await respirar(); #expect(!e.velhas && e.trechos.isEmpty && cor(e, "import") == nil)
    }

    // MARK: linhas

    @Test func linhasAcompanhamCadaMudanca() {
        var semente: UInt64 = 3; func sorte(_ n: Int) -> Int { semente = semente &* 6364136223846793005 &+ 1442695040888963407; return Int((semente >> 33) % UInt64(n)) }
        let t = NSMutableString(string: "a\nb\n\nc"); var l = LinhasTexto(t); #expect(l.comecos == [0, 2, 4, 5] && l.linha(0) == 0 && l.linha(3) == 1 && l.linha(4) == 2 && l.linha(6) == 3)
        for _ in 0..<3000 {
            let a = sorte(t.length + 1), r = NSRange(location: a, length: sorte(min(6, t.length - a + 1))), novo = ["", "\n", "x", "ab\ncd\n", "\n\n", "é😀\n"][sorte(6)] as NSString
            t.replaceCharacters(in: r, with: novo as String); l.mudou(t, NSRange(location: a, length: novo.length), novo.length - r.length)
            if l.comecos != LinhasTexto(t).comecos { Issue.record("\(r) \(novo)"); return }
        }
        #expect(LinhasTexto("").comecos == [0])
    }
    @Test func numerosCertosComQuebra() async throws {
        let comprida = String(repeating: "palavra ", count: 60), (e, w) = editor("a\n" + comprida + "\nb\n\n"); defer { w.close() }
        let n = e.numerosAVista(); #expect(n.map(\.numero) == [1, 2, 3, 4, 5])
        let alto = n[1].y - n[0].y; #expect(alto > 10 && n[2].y - n[1].y >= alto * 5 && n[3].y - n[2].y == alto && n[4].y - n[3].y == alto, "\(n)")
        // Mais estreito, a linha comprida quebra mais.
        w.setContentSize(NSSize(width: 350, height: 400)); w.layoutIfNeeded(); let m = e.numerosAVista(); #expect(m[2].y - m[1].y > n[2].y - n[1].y)
        try foto(e, "editor-quebra")
        // Só `\n` conta, como na busca do projeto, mesmo onde o macOS também quebra.
        let (u, w1) = editor("a\u{2028}b\nc"); defer { w1.close() }; #expect(u.numerosAVista().map(\.numero) == [1, 2])
        let (v, w2) = editor(""); defer { w2.close() }; #expect(v.numerosAVista().map(\.numero) == [1])
        digitar(v, "\n"); #expect(v.numerosAVista().map(\.numero) == [1, 2])
    }
    /// A rodinha em cima dos números também rola o texto.
    @Test(.telaAcesa) func rodinhaNosNumerosRola() async throws {
        let (e, w) = editor(linhas(2000)); defer { w.close() }
        let ev = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -300, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))
        // Uma rodinha de verdade manda vários giros seguidos: com o Mac cheio, o primeiro pode se perder.
        for i in 0..<150 where topo(e) == 0 { if i % 10 == 0 { e.numeros.scrollWheel(with: ev) }; try await respirar(20) }; #expect(topo(e) > 0)
    }
    @Test func numerosAcompanhamARolagemEATela() async throws {
        let (e, w) = editor(linhas(2000)); defer { w.close() }
        let antes = e.numeros.frame.width
        e.rolagem.contentView.scroll(to: NSPoint(x: 0, y: 300)); e.rolagem.reflectScrolledClipView(e.rolagem.contentView); w.layoutIfNeeded(); try await respirar(100)
        let n = e.numerosAVista(); #expect(topo(e) > 0 && n.first!.numero > 1 && n.map(\.numero) == Array(n.first!.numero...n.last!.numero) && n.count > 15, "\(topo(e)) \(n.map(\.numero))")
        // De 9.999 para 10 mil linhas, a coluna alarga e o texto anda para o lado.
        e.trocar(linhas(10_000)); w.layoutIfNeeded(); #expect(e.numeros.frame.width > antes && e.rolagem.frame.minX == e.numeros.frame.maxX && e.rolagem.frame.maxX == e.bounds.maxX)
    }

    // MARK: escrever, trocar e desfazer

    @Test func digitarAvisaETrocarNao() async throws {
        var mudou = 0; let (e, w) = editor("um\ndois\n"); defer { w.close() }
        e.aoMudar = { mudou += 1 }; w.makeFirstResponder(e.campo)
        e.trocar("um\ndois e meio\n"); #expect(e.texto == "um\ndois e meio\n" && mudou == 0)
        e.trocar("um\ndois e meio\n"); #expect(mudou == 0)
        // Desfazer a troca é uma mudança da pessoa.
        e.historico.undo(); #expect(e.texto == "um\ndois\n" && mudou == 1); e.historico.redo(); #expect(e.texto == "um\ndois e meio\n" && mudou == 2)
        e.campo.setSelectedRange(NSRange(location: 2, length: 0)); digitar(e, "!"); #expect(e.texto.hasPrefix("um!\n") && mudou == 3)
    }
    /// O ⌘Z desfaz a troca sozinha, e depois dela o que a pessoa tinha escrito.
    @Test func trocarEUmPassoDoDesfazer() async throws {
        let (e, w) = editor("a\nb\nc"); defer { w.close() }
        digitar(e, "x"); try await respirar(); e.trocar("xa\nB\nc!"); try await respirar(); e.campo.setSelectedRange(NSRange(location: 0, length: 0)); digitar(e, "y"); try await respirar()
        #expect(e.texto == "yxa\nB\nc!")
        e.historico.undo(); #expect(e.texto == "xa\nB\nc!"); e.historico.undo(); #expect(e.texto == "xa\nb\nc"); e.historico.undo(); #expect(e.texto == "a\nb\nc" && !e.historico.canUndo)
    }
    @Test func trocarMantemCursorERolagem() async throws {
        let t = linhas(1000), n = t as NSString, (e, w) = editor(t); defer { w.close() }
        e.ir(linha: 500); let cursor = n.range(of: "linha500 "); e.campo.setSelectedRange(cursor); let y = topo(e), primeira = e.numerosAVista()[0]
        // Mudou depois: nada se mexe.
        e.trocar(t + "\nfim"); #expect(e.campo.selectedRange() == cursor && topo(e) == y)
        // Mudou antes: a mesma linha continua no mesmo lugar da tela, com outro número.
        e.trocar("// um\n// dois\n" + t + "\nfim"); let agora = e.numerosAVista()[0]
        #expect((e.texto as NSString).substring(with: e.campo.selectedRange()) == "linha500 " && agora.numero == primeira.numero + 2 && abs(agora.y - primeira.y) < 1, "\(primeira) \(agora)")
        // Mudou dos dois lados: fica na mesma linha e coluna.
        let l = LinhasTexto(e.texto as NSString), p = e.campo.selectedRange().location, k = l.linha(p)
        e.trocar("/* um\n// dois\n" + t + "\nfim!"); #expect(LinhasTexto(e.texto as NSString).linha(e.campo.selectedRange().location) == k && e.campo.selectedRange().location == p)
        // O texto encolheu até antes do cursor.
        e.trocar("só isto"); #expect(e.campo.selectedRange().upperBound <= 7 && topo(e) == 0); e.trocar(""); #expect(e.texto.isEmpty && e.campo.selectedRange() == NSRange(location: 0, length: 0))
        e.trocar("de novo"); #expect(e.campo.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == .monospacedSystemFont(ofSize: 13, weight: .regular))
    }
    @Test(arguments: [("abc", "abc", 3, 0, ""), ("abc", "abXc", 2, 0, "X"), ("aaa", "aa", 2, 1, ""), ("", "x", 0, 0, "x"), ("x", "", 0, 1, ""), ("a😀b", "a😁b", 1, 2, "😁"), ("a😀", "a😀😀", 3, 0, "😀"), ("\u{1F600}", "\u{1FA00}", 0, 2, "\u{1FA00}"), ("e\u{301}", "é", 0, 2, "é")])
    func diferencaMinima(_ a: String, _ b: String, _ de: Int, _ tam: Int, _ meio: String) {
        let (r, m) = CaixaEditor.diferenca(a as NSString, b as NSString)
        #expect(r == NSRange(location: de, length: tam) && (m as NSString).isEqual(to: meio) && ((a as NSString).replacingCharacters(in: r, with: m) as NSString).isEqual(to: b), "\(r) \(m)")
    }
    @Test func cadaArquivoTemOProprioDesfazer() async throws {
        let (a, w) = editor("a"), b = CaixaEditor("b", linguagem: nil, soLeitura: false); defer { w.close() }
        b.frame = a.frame; w.contentView?.addSubview(b); w.makeFirstResponder(a.campo); digitar(a, "1"); w.makeFirstResponder(b.campo); digitar(b, "2"); try await respirar()
        #expect(w.undoManager?.canUndo != true); w.makeFirstResponder(a.campo); #expect(a.campo.tryToPerform(Selector(("undo:")), with: nil)); #expect(a.texto == "a" && b.texto == "2b")
    }
    @Test func soLeituraNaoEscreveMasTroca() async throws {
        var mudou = 0; let (e, w) = editor("um\ndois", soLeitura: true); defer { w.close() }
        e.aoMudar = { mudou += 1 }; w.makeFirstResponder(e.campo)
        let ev = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7))
        w.sendEvent(ev); #expect(e.texto == "um\ndois" && e.campo.isSelectable)
        e.trocar("um\ntrês\nquatro"); #expect(e.texto == "um\ntrês\nquatro" && mudou == 0 && !e.historico.canUndo && e.numerosAVista().count == 3)
        // `rolagemLimpa` liga o campo quando a tela volta: este continua só para ler.
        e.campo.isEditable = true; #expect(!e.campo.isEditable)
    }
    /// Atrás de uma janelinha o campo fica desligado; o arquivo que mudou no disco entra mesmo assim, e ele continua desligado.
    @Test func trocarComOCampoDesligado() {
        let (e, w) = editor("a"); defer { w.close() }
        e.campo.isEditable = false; e.trocar("b"); #expect(e.texto == "b" && !e.campo.isEditable && e.historico.canUndo)
    }
    @Test func oMacOSNaoMexeNoTexto() async throws {
        let (e, w) = editor(""); defer { w.close() }; w.makeFirstResponder(e.campo)
        for c in "\"a\" -- (c) teh ... http://a.com \n" { digitar(e, String(c)) }; try await respirar(300)
        #expect(e.texto == "\"a\" -- (c) teh ... http://a.com \n")
        let c = e.campo; #expect(!c.isRichText && !c.isContinuousSpellCheckingEnabled && c.writingToolsBehavior == .none && c.inlinePredictionType == .no && c.textLayoutManager == nil)
        let ev = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 200, y: 200), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)); #expect(c.menu(for: ev) == nil)
        // Colar traz só a letra, sem fonte nem cor de fora.
        let p = NSPasteboard(name: .init("editor-\(UUID())")); defer { p.releaseGlobally() }
        p.clearContents(); p.writeObjects([NSAttributedString(string: "colado", attributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.red])])
        #expect(c.readSelection(from: p)); let s = try #require(c.textStorage), i = s.length - 1
        #expect(e.texto.hasSuffix("colado") && s.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor == CoresEditor.letra && (s.attribute(.font, at: i, effectiveRange: nil) as? NSFont)?.pointSize == 13)
    }

    /// O acento por tecla morta aparece antes da letra e é trocado por ela.
    @Test func acentoPorTeclaMorta() async throws {
        let (e, w) = editor("a\nb"); defer { w.close() }; w.makeFirstResponder(e.campo)
        e.campo.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)); digitar(e, "é"); #expect(e.texto == "éa\nb" && !e.campo.hasMarkedText())
        // O arquivo mudou no disco no meio do acento.
        e.campo.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)); e.trocar("novo\n\n"); #expect(e.texto == "novo\n\n" && !e.campo.hasMarkedText() && e.numerosAVista().count == 3)
    }
    /// A lista de palavras do macOS é uma janela própria, com esse nome.
    @Test func escNaoAbreAListaDePalavras() async throws {
        let (e, w) = editor("impor"); defer { w.close() }; w.makeFirstResponder(e.campo); e.campo.setSelectedRange(NSRange(location: 5, length: 0)); func lista() -> Bool { NSApp.windows.contains { $0.className.contains("Completion") } }
        w.sendEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)))
        try await respirar(300); e.campo.complete(nil); try await respirar(300); #expect(e.texto == "impor" && !lista())
    }
    /// Fechar a aba solta tudo: um arquivo grande não fica na memória.
    @Test func fecharSolta() async throws {
        weak var solto: CaixaEditor?
        try await { let (e, w) = editor(linhas(500)); solto = e; w.makeFirstResponder(e.campo); digitar(e, "x"); e.trocar("y"); _ = e.procurar("y", passo: 1); try await colorido(e); e.removeFromSuperview(); w.close() }()
        for _ in 0..<50 where solto != nil { try await respirar(20) }
        #expect(solto == nil)
    }

    // MARK: recuo

    enum Tecla { case enter, tab, voltaTab }
    /// Pelo caminho do teclado: o evento chega à janela.
    func apertar(_ e: CaixaEditor, _ t: Tecla) throws {
        let w = try #require(e.window), (c, k): (String, UInt16) = switch t { case .enter: ("\r", 36); case .tab: ("\t", 48); case .voltaTab: ("\u{19}", 48) }
        if w.firstResponder !== e.campo { w.makeFirstResponder(e.campo) }
        w.sendEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: t == .voltaTab ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: k)))
    }
    /// O texto com o cursor ou a seleção marcados: "a|b" ou "a[bc]d".
    static func separar(_ s: String) -> (String, NSRange) {
        let n = s as NSString, a = n.range(of: "["), b = n.range(of: "]"), c = n.range(of: "|")
        if a.location == NSNotFound { return (s.replacingOccurrences(of: "|", with: ""), NSRange(location: c.location, length: 0)) }
        return (s.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: ""), NSRange(location: a.location, length: b.location - a.location - 1))
    }
    static func marcado(_ e: CaixaEditor) -> String {
        let s = e.campo.selectedRange(), t = NSMutableString(string: e.texto)
        if s.length == 0 { t.insert("|", at: s.location) } else { t.insert("]", at: s.upperBound); t.insert("[", at: s.location) }
        return t as String
    }
    /// Uma tecla: o resultado, um aviso só, e o ⌘Z e o ⇧⌘Z num passo cada.
    func conferir(_ antes: String, _ t: Tecla, _ depois: String) async throws {
        let (texto, s) = Self.separar(antes), (e, w) = editor(texto, nil); defer { w.close() }
        var mudou = 0; e.campo.setSelectedRange(s); e.aoMudar = { mudou += 1 }
        try apertar(e, t); try await respirar(5)
        #expect(Self.marcado(e) == depois, "\(t) em \(antes.debugDescription): \(Self.marcado(e).debugDescription)")
        guard e.texto != texto else { #expect(mudou == 0 && !e.historico.canUndo, "sem mudança: \(antes.debugDescription)"); return }
        let novo = e.texto; #expect(mudou == 1, "\(mudou) avisos em \(antes.debugDescription)")
        #expect(e.linhas.comecos == LinhasTexto(novo as NSString).comecos)
        e.historico.undo(); #expect(e.texto == texto && !e.historico.canUndo && mudou == 2); e.historico.redo(); #expect(e.texto == novo && mudou == 3)
    }

    @Test func enterRepeteORecuo() async throws {
        for (a, d) in [("    a|", "    a\n    |"), ("\t\tif x {|}\nb", "\t\tif x {\n\t\t|}\nb"), ("  \t a|", "  \t a\n  \t |"), ("a|", "a\n|"), ("|", "\n|"), ("a\n|", "a\n\n|"),
                       // Só o que fica antes do cursor.
                       ("  |  a", "  \n  |  a"), ("|    a", "\n|    a"), ("    |", "    \n    |"),
                       // A seleção sai, e vale a linha onde ela começa.
                       ("    a[b\n  c]d\n", "    a\n    |d\n"), ("  [    a\nb]", "  \n  |"), ("[    a]", "\n|"),
                       ("x\n    última|", "x\n    última\n    |"), ("    \"😀 é\"|", "    \"😀 é\"\n    |")] { try await conferir(a, .enter, d) }
    }
    @Test func tabSegueOArquivo() async throws {
        for (a, d) in [("|", "    |"), ("a|", "a   |"), ("abcd|", "abcd    |"), ("a\n|", "a\n    |"), ("  |", "    |"),
                       ("x {\n  a\n|", "x {\n  a\n  |"), ("x\n  a\n    b\n   |", "x\n  a\n    b\n    |"), ("x\n    a\n        b\n  |", "x\n    a\n        b\n    |"),
                       ("x\n\ta\n|", "x\n\ta\n\t|"), ("x\n\ta\nab|c", "x\n\ta\nab\t|c"),
                       // Vale o que a maioria das linhas usa; o ` *` dos comentários e as linhas em branco não contam.
                       ("\ta\n\tb\n  c\n|", "\ta\n\tb\n  c\n\t|"), ("\ta\n    b\n    c\n|", "\ta\n    b\n    c\n    |"), ("/**\n * a\n */\n|", "/**\n * a\n */\n    |"), ("  \n\t\n    a\n|", "  \n\t\n    a\n    |"),
                       // Um acento ou um emoji conta uma letra, e a tabulação vai até a parada dela.
                       ("é😀|", "é😀  |"), ("    x\n    y\n\tz|", "    x\n    y\n\tz   |"),
                       // Um pedaço de uma linha só é trocado, como por qualquer letra.
                       ("    a\nb[cd]e", "    a\nb   |e")] { try await conferir(a, .tab, d) }
    }
    @Test func tabRecuaAsLinhasSelecionadas() async throws {
        for (a, d) in [("[a\nb]", "[    a\n    b]"), ("a[b\n\nc]d\ne", "    a[b\n\n    c]d\ne"), ("x\n  a[\n  b]\n", "x\n    a[\n    b]\n"),
                       ("\tx\n[a\nb\n]c", "\tx\n[\ta\n\tb\n]c"), ("[abc\n]", "[    abc\n]"), ("a\n[    b\nfim]", "a\n[        b\n    fim]"), ("[é\n😀]", "[    é\n    😀]")] { try await conferir(a, .tab, d) }
    }
    @Test func voltaTabTiraUmNivel() async throws {
        for (a, d) in [("    a|b", "a|b"), ("        a|", "    a|"), ("  |  a", "|a"), ("|    a", "|a"), ("   a|", "a|"), ("a|", "a|"), ("|", "|"), ("x\n    |", "x\n|"), ("x\n    última|", "x\núltima|"),
                       ("\t\ta|", "\ta|"), ("  a\n    b|", "  a\n  b|"), ("  \ta|", "a|"), ("    a[b]c", "a[b]c"),
                       ("[    a\n  b\nc\n\n        d]\n", "[  a\nb\nc\n\n      d]\n"), ("  [  a\n    b]", "[a\nb]"), ("\ta[b\n\tc\n]\td", "a[b\nc\n]\td"), ("[a\nb]", "[a\nb]")] { try await conferir(a, .voltaTab, d) }
    }
    @Test func recuarEVoltarVariasVezes() async throws {
        let (t, s) = Self.separar("x\n[    a\n\n        é😀\n    b]\ny"), (e, w) = editor(t); defer { w.close() }
        e.campo.setSelectedRange(s); let antes = Self.marcado(e)
        for _ in 0..<3 { try apertar(e, .tab); try await respirar(5) }; #expect(e.texto.contains("                a\n\n                    é😀\n"))
        for _ in 0..<3 { try apertar(e, .voltaTab); try await respirar(5) }; #expect(Self.marcado(e) == antes)
        // Seis ações, seis passos.
        for _ in 0..<6 { #expect(e.historico.canUndo); e.historico.undo() }; #expect(e.texto == t && !e.historico.canUndo)
    }
    /// O ⌘Z tira o Enter sem levar o que foi escrito antes ou depois.
    @Test func recuoSeparadoDoQueSeEscreve() async throws {
        let (e, w) = editor("    a"); defer { w.close() }; e.campo.setSelectedRange(NSRange(location: 5, length: 0))
        digitar(e, "b"); try await respirar(); try apertar(e, .enter); try await respirar(); digitar(e, "c"); try await respirar(); #expect(e.texto == "    ab\n    c")
        e.historico.undo(); #expect(e.texto == "    ab\n    "); e.historico.undo(); #expect(e.texto == "    ab"); e.historico.undo(); #expect(e.texto == "    a")
    }
    @Test func recuoNaoMexeNoSoLeituraNemNoAcento() async throws {
        let (e, w) = editor("    a\n    b", soLeitura: true); defer { w.close() }; var mudou = 0; e.aoMudar = { mudou += 1 }; e.campo.setSelectedRange(NSRange(location: 0, length: 11))
        for t in [Tecla.enter, .tab, .voltaTab] { try apertar(e, t) }; #expect(e.texto == "    a\n    b" && mudou == 0 && !e.historico.canUndo)
        #expect(!e.textView(e.campo, doCommandBy: #selector(NSResponder.insertTab(_:))))
        // Atrás de uma janelinha, também não.
        let (d, w2) = editor("    a"); defer { w2.close() }; d.campo.isEditable = false; for t in [Tecla.enter, .tab, .voltaTab] { try apertar(d, t) }; #expect(d.texto == "    a")
        let (x, w3) = editor("    a"); defer { w3.close() }; w3.makeFirstResponder(x.campo); x.campo.setSelectedRange(NSRange(location: 5, length: 0)); try apertar(x, .enter)
        x.campo.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)); #expect(!x.textView(x.campo, doCommandBy: #selector(NSResponder.insertTab(_:))) && x.campo.hasMarkedText())
        digitar(x, "é"); try apertar(x, .enter); #expect(x.texto == "    a\n    é\n    ")
    }
    /// As cores das linhas recuadas não somem nem por um instante, e a tela não anda.
    @Test func recuarNaoPiscaNemRola() async throws {
        let (e, w) = editor(linhas(3000)); defer { w.close() }
        try await colorido(e); e.ir(linha: 1500); let primeira = e.numerosAVista()[0]; e.campo.selectAll(nil); try apertar(e, .tab)
        let agora = e.numerosAVista()[0]; #expect(agora.numero == primeira.numero && abs(agora.y - primeira.y) < 1, "\(primeira) \(agora)")
        #expect(!e.velhas && cor(e, "let linha1500 ") == CoresEditor.de(.palavra) && e.campo.selectedRange() == NSRange(location: 0, length: (e.texto as NSString).length))
        w.appearance = Self.claro; w.displayIfNeeded(); #expect(try Pontos(imagem(e)).de(CoresEditor.de(.palavra), Self.claro) > 10)
    }
    @Test func recuoEmArquivoGrande() async throws {
        let linha = "    const resultado = await buscar(`/api/itens/${id}`, { method: \"GET\" }); // comentário\n", n = 2_097_152 / linha.utf8.count, t = String(repeating: linha, count: n), (e, w) = editor(t, .javascript), r = ContinuousClock(); defer { w.close() }
        e.ir(linha: n / 2); e.campo.setSelectedRange(NSRange(location: e.campo.selectedRange().location + 4, length: 0))
        let enter = try r.measure { try apertar(e, .enter); w.displayIfNeeded() }, tab = try r.measure { try apertar(e, .tab); w.displayIfNeeded() }; try await respirar()
        #expect(e.linhas.comecos.count == n + 2 && e.texto.contains("\n    \n        const"))
        e.campo.selectAll(nil); let tudo = try r.measure { try apertar(e, .tab); w.displayIfNeeded() }; try await respirar()
        #expect(e.texto.hasPrefix("        const") && e.linhas.comecos == LinhasTexto(e.texto as NSString).comecos)
        let volta = try r.measure { try apertar(e, .voltaTab); w.displayIfNeeded() }; try await respirar(); let desfaz = r.measure { e.historico.undo(); e.historico.undo(); w.displayIfNeeded() }
        #expect(e.texto.hasPrefix("    const") && enter < .seconds(1) && tab < .seconds(1) && tudo < .seconds(5) && volta < .seconds(5) && desfaz < .seconds(5), "enter \(enter), tab \(tab), tudo \(tudo), volta \(volta), desfazer \(desfaz)")
        if ProcessInfo.processInfo.environment["FOTOS"] != nil { print("2 MB, recuo: enter \(enter), tab \(tab), tab em tudo \(tudo), volta \(volta), desfazer os dois \(desfaz)") }
    }

    // MARK: procurar e ir

    @Test func procurarAndaEDaAVolta() async throws {
        let (e, w) = editor("ação um\nACAO dois\nx acao\n"); defer { w.close() }
        func achado() -> String { (e.texto as NSString).substring(with: e.campo.selectedRange()) }
        #expect(e.procurar("acao", passo: 0) == (1, 3) && achado() == "ação"); #expect(e.procurar("acao", passo: 0) == (1, 3))
        #expect(e.procurar("acao", passo: 1) == (2, 3) && achado() == "ACAO"); #expect(e.procurar("acao", passo: 1) == (3, 3)); #expect(e.procurar("acao", passo: 1) == (1, 3)); #expect(e.procurar("acao", passo: -1) == (3, 3) && e.procurar("acao", passo: -1) == (2, 3))
        // Escrever mais uma letra continua no mesmo achado; sem achado, o cursor não sai do lugar.
        #expect(e.procurar("acao d", passo: 0) == (1, 1)); let s = e.campo.selectedRange(); #expect(e.procurar("nada", passo: 1) == (0, 0) && e.procurar("", passo: 0) == (0, 0) && e.campo.selectedRange() == s)
        // A partir do cursor, para os dois lados.
        e.campo.setSelectedRange(NSRange(location: 6, length: 0)); #expect(e.procurar("acao", passo: 1) == (2, 3)); e.campo.setSelectedRange(NSRange(location: 6, length: 0)); #expect(e.procurar("acao", passo: -1) == (1, 3))
        e.campo.setSelectedRange(NSRange(location: 0, length: 0)); #expect(e.procurar("acao", passo: 1) == (1, 3)); e.campo.setSelectedRange(NSRange(location: 25, length: 0)); #expect(e.procurar("acao", passo: 0) == (1, 3))
        // O texto mudou: a conta é refeita.
        e.trocar("acao"); #expect(e.procurar("acao", passo: 0) == (1, 1)); #expect(CaixaEditor("", linguagem: nil, soLeitura: false).procurar("a", passo: 1) == (0, 0))
    }
    /// As alturas do que ainda não foi medido são uma estimativa: a linha pedida tem de ficar à vista mesmo depois de o macOS medir o resto.
    @Test func irMostraALinhaNoMeioDoArquivo() async throws {
        let t = (1...20_000).map { $0 % 7 == 0 ? "// \($0) " + String(repeating: "quebra ", count: 40) : "let a\($0) = \($0)" }.joined(separator: "\n"), (e, w) = editor(t); defer { w.close() }
        for l in [15_000, 3, 20_000, 9_999] {
            e.ir(linha: l); #expect(e.numerosAVista().map(\.numero).contains(l), "linha \(l): \(e.numerosAVista().map(\.numero))")
            #expect(LinhasTexto(t as NSString).linha(e.campo.selectedRange().location) == l - 1)
        }
        for _ in 0..<10 { try await respirar(100); #expect(e.numerosAVista().map(\.numero).contains(9_999)) }
        #expect(e.procurar("let a12345 ", passo: 0) == (1, 1) && e.numerosAVista().map(\.numero).contains(12_345))
        e.ir(linha: 0); #expect(e.campo.selectedRange().location == 0 && topo(e) == 0); e.ir(linha: 99_999); #expect(e.numerosAVista().last?.numero == 20_000)
    }

    // MARK: na tela

    /// Ao trocar de aba, a vista sai da janela, passa por um tamanho zero e volta.
    @Test func sairEVoltarMantemARolagem() async throws {
        let (e, w) = editor((1...3000).map { "let a\($0) = \"" + String(repeating: "x ", count: $0 % 60) + "\"" }.joined(separator: "\n")); defer { w.close() }
        e.ir(linha: 1500); let antes = e.numerosAVista().map(\.numero), y = topo(e), fora = try #require(e.superview)
        e.removeFromSuperview(); e.frame = .zero; e.layoutSubtreeIfNeeded(); #expect(topo(e) == y)
        fora.addSubview(e); e.frame = fora.bounds; w.layoutIfNeeded(); #expect(e.numerosAVista().map(\.numero) == antes)
        // Mais estreita, as linhas quebram em outros lugares: a do cursor continua à vista.
        for l in [420.0, 300, 900] { w.setContentSize(NSSize(width: l, height: 400)); w.layoutIfNeeded(); #expect(e.numerosAVista().map(\.numero).contains(1500), "\(l)") }
        // Com o cursor longe, a primeira linha à vista é que continua a mesma.
        e.campo.setSelectedRange(NSRange(location: 0, length: 0))
        for l in [500.0, 330, 800, 330] { let primeira = e.numerosAVista()[0]; w.setContentSize(NSSize(width: l, height: 400)); w.layoutIfNeeded(); let agora = e.numerosAVista()[0]; #expect(agora.numero == primeira.numero && abs(agora.y - primeira.y) < 1, "\(l): \(primeira) \(agora)") }
    }
    @Test func irAntesDeAparecer() async throws {
        let e = CaixaEditor(linhas(5000), linguagem: .swift, soLeitura: false); e.ir(linha: 4000); e.focar()
        let w = janela(e, 420, 200); defer { w.close() }
        #expect(e.numerosAVista().map(\.numero).contains(4000) && w.firstResponder === e.campo)
        soltarTeclado(); #expect(w.firstResponder !== e.campo)
    }
    @Test func cliqueAbaixoDoTextoPoeOCursor() async throws {
        let (e, w) = editor("a"); defer { w.close() }
        #expect(w.contentView?.hitTest(NSPoint(x: 300, y: 30)) === e.campo); #expect(e.campo.frame.height >= e.rolagem.contentView.bounds.height)
    }
    /// 2 MB, o maior arquivo que a sala edita. Os limites são folgados, para um Mac ocupado.
    @Test func arquivoGrandeNaoTrava() async throws {
        let linha = "    const resultado = await buscar(`/api/itens/${id}`, { method: \"GET\" }); // comentário\n", t = String(repeating: linha, count: 2_097_152 / linha.utf8.count), r = ContinuousClock()
        var e: CaixaEditor!, w: NSWindow!
        let abrir = r.measure { (e, w) = editor(t, .javascript); w.displayIfNeeded() }; defer { w.close() }
        let ir = r.measure { e.ir(linha: 12_000); w.displayIfNeeded() }, digitar = r.measure { for _ in 0..<20 { self.digitar(e, "x"); w.displayIfNeeded() } }
        let achar = r.measure { #expect(e.procurar("RESULTADO", passo: 1).total == t.utf8.count / linha.utf8.count) }, largura = r.measure { w.setContentSize(NSSize(width: 500, height: 400)); w.layoutIfNeeded() }
        let trocar = r.measure { e.trocar("// novo\n" + e.texto) }
        #expect(abrir < .seconds(3) && ir < .seconds(2) && digitar < .seconds(2) && achar < .seconds(3) && largura < .seconds(2) && trocar < .seconds(3), "abrir \(abrir), ir \(ir), 20 letras \(digitar), achar \(achar), largura \(largura), trocar \(trocar)")
        if ProcessInfo.processInfo.environment["FOTOS"] != nil { print("2 MB: abrir \(abrir), ir \(ir), 20 letras \(digitar), achar \(achar), largura \(largura), trocar \(trocar)") }
    }
}

@Observable private final class Estado { var claro = false }
private struct Caixa: NSViewRepresentable { let v: NSView; func makeNSView(context: Context) -> NSView { v }; func updateNSView(_ v: NSView, context: Context) {} }
private struct Sala: View {
    let s: Estado, v: NSView
    var body: some View { Caixa(v: v).rolagemLimpa(editor: true).frame(width: 500, height: 300).preferredColorScheme(s.claro ? .light : .dark) }
}
