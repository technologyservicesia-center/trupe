import AppKit
import PainelCore
import SwiftUI
import class SwiftTerm.HeadlessTerminal
import class SwiftTerm.TerminalView
import protocol SwiftTerm.TerminalViewDelegate
import struct SwiftTerm.TerminalOptions
import Testing
@testable import PainelApp
@testable import PainelCore

/// O terminal da sala Código, numa janela invisível. Só `/bin/zsh -f`, com a pasta pessoal numa temporária e área de transferência própria:
/// o shell da conta, os arquivos dela e o que ela copiou ficam de fora.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct TerminalTestes {
    /// Com a tela do Mac apagada, o macOS não pede quadros novos e o terminal não se desenha: os testes de imagem ficam de fora, em vez de falhar ou passar à toa.
    nonisolated static var telaLigada: Bool { CGDisplayIsAsleep(CGMainDisplayID()) == 0 }

    @Observable final class Sala { var mostra = true; var travada = false }
    struct Cena: View {
        let sala: Sala, vista: NSView
        @State private var texto = ""
        var body: some View {
            VStack(spacing: 0) {
                TextField("", text: $texto).disabled(sala.travada)
                if sala.mostra { CaixaNativa(vista: vista).disabled(sala.travada) } else { Color.clear }
            }.background(Tema.fundo)
        }
    }
    /// Um terminal na tela.
    struct Aberto {
        let t: TerminalAberto, sala: Sala, w: NSWindow, h: NSView
        /// O tema escolhido em Configurações chega como a aparência da janela.
        @MainActor func tema(claro: Bool) { w.appearance = NSAppearance(named: claro ? .aqua : .darkAqua) }
    }

    let r = RolagemTestes(), casa: URL
    init() throws {
        casa = PastaDeTeste.nova("terminal").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: casa, withIntermediateDirectories: true)
    }

    /// O prompt vai em PROMPT: o sh que abre o terminal joga fora o PS1.
    func abrir(shell: String = "/bin/zsh", _ args: [String] = ["-f"]) throws -> TerminalAberto {
        let t = try TerminalAberto(pasta: casa, ambiente: ["HOME": casa.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TERM": "xterm-256color", "COLORTERM": "truecolor", "LANG": "pt_BR.UTF-8", "PROMPT": "%F{green}pronto%f > "], shell: shell, argumentos: args)
        t.tela.area = NSPasteboard.withUniqueName(); t.tela.suspendsRenderingWhenNotVisible = false
        return t
    }
    func naTela(_ l: CGFloat = 760, _ a: CGFloat = 420) async throws -> Aberto {
        _ = NSApplication.shared
        let t = try abrir(), sala = Sala()
        let w = JanelaMuda(contentRect: NSRect(x: -4000, y: -4000, width: l, height: a), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.alphaValue = 0; w.minSize = .zero
        let h = NSHostingView(rootView: Cena(sala: sala, vista: t.vista)); h.sizingOptions = []; w.contentView = h
        let a = Aberto(t: t, sala: sala, w: w, h: h); a.tema(claro: false); w.orderFrontRegardless()
        try #require(await mostra(t, "pronto >"), "\(linhas(t))"); t.focar()
        // O shell pode ficar pronto antes de a vista entrar na janela: aí o teclado chega com ela.
        try #require(await ate { w.firstResponder === t.tela })
        return a
    }
    func fechar(_ a: Aberto) async { await a.t.encerrar(); a.w.close() }

    func ate(_ voltas: Int = 1000, _ certo: () -> Bool) async -> Bool {
        for _ in 0..<voltas { if certo() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
        return false
    }
    func linhas(_ t: TerminalAberto) -> [String] { t.tela.visibleRowsText(0..<t.tela.terminalDimensions.rows).map { $0.replacingOccurrences(of: "\0", with: " ") } }
    func texto(_ t: TerminalAberto) -> String { linhas(t).joined(separator: "\n") }
    func mostra(_ t: TerminalAberto, _ s: String) async -> Bool { await ate { texto(t).contains(s) } }
    /// Tudo, com o que já passou.
    func historico(_ t: TerminalAberto) -> [String] { t.tela.selectAll(nil); defer { t.tela.selectNone() }; return (t.tela.getSelection() ?? "").components(separatedBy: "\n") }
    func rodar(_ t: TerminalAberto, _ comando: String) { t.tela.send(txt: comando + "\r") }
    /// O comando que apareceu ao ser digitado não conta: `esperado` só existe na resposta.
    func roda(_ t: TerminalAberto, _ comando: String, mostra esperado: String) async { rodar(t, comando); #expect(await mostra(t, esperado), "\(texto(t))") }

    /// `soltarTeclado()` vale para o app inteiro: depois de uma espera, outro teste pode ter tirado o teclado daqui. Chame `focar()` antes.
    /// Como o app entrega: primeiro os atalhos da janela, depois quem tem o teclado.
    /// Com o Mac muito ocupado, o macOS às vezes não grava na área de transferência: só segue com o texto lá, e com o teclado de volta no terminal.
    func copiar(_ t: TerminalAberto, _ s: String) {
        t.focar()
        for _ in 0..<50 { t.tela.area.clearContents(); if t.tela.area.setString(s, forType: .string), t.tela.area.string(forType: .string) == s { return } }
        Issue.record("a área de transferência não respondeu")
    }
    func tecla(_ w: NSWindow, _ c: String, _ codigo: UInt16 = 0, _ m: NSEvent.ModifierFlags = [], base: String? = nil) throws {
        let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: base ?? c, isARepeat: false, keyCode: codigo))
        if !w.performKeyEquivalent(with: e) { w.sendEvent(e) }
    }
    /// ⌘ e clique no meio de um texto que está na tela.
    func clicar(_ a: Aberto, em alvo: String) throws {
        let l = linhas(a.t), y = try #require(l.lastIndex { $0.contains(alvo) }), d = a.t.tela.terminalDimensions, b = a.t.tela.bounds
        let x = l[y].distance(from: l[y].startIndex, to: l[y].range(of: alvo)!.lowerBound) + alvo.count / 2
        let p = a.t.tela.convert(NSPoint(x: (Double(x) + 0.5) * b.width / Double(d.cols), y: b.height - (Double(y) + 0.5) * b.height / Double(d.rows)), to: nil)
        for tipo in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            a.w.sendEvent(try #require(NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: a.w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
    }

    func foto(_ v: NSView, _ nome: String) throws {
        if Self.telaLigada, let p = ProcessInfo.processInfo.environment["FOTOS"] { try imagem(v).representation(using: .png, properties: [:])!.write(to: URL(filePath: "\(p)/\(nome).png")) }
    }
    /// Quantas famílias de cor viva aparecem, das seis do arco-íris.
    func matizes(_ v: NSView) throws -> Set<Int> {
        let r = try imagem(v); var n = [Int: Int]()
        for y in stride(from: 0, to: r.pixelsHigh, by: 2) { for x in stride(from: 0, to: r.pixelsWide, by: 2) {
            if let c = r.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.saturationComponent > 0.35, c.brightnessComponent > 0.3 { n[Int(c.hueComponent * 6 + 0.5) % 6, default: 0] += 1 }
        } }
        return Set(n.filter { $0.value > 12 }.keys)
    }
    /// A cor do canto do terminal, onde não há letra.
    func fundo(_ v: NSView) throws -> NSColor { let r = try imagem(v); return try #require(r.colorAt(x: r.pixelsWide - 30, y: r.pixelsHigh - 30)?.usingColorSpace(.sRGB)) }
    func resolver(_ c: Color, claro: Bool) -> NSColor {
        var r = NSColor.clear
        NSAppearance(named: claro ? .aqua : .darkAqua)!.performAsCurrentDrawingAppearance { r = NSColor(c).usingColorSpace(.sRGB)! }
        return r
    }
    func parecida(_ a: NSColor, _ b: NSColor) -> Bool { abs(a.redComponent - b.redComponent) < 0.03 && abs(a.greenComponent - b.greenComponent) < 0.03 && abs(a.blueComponent - b.blueComponent) < 0.03 }

    // MARK: aparência

    @Test(arguments: [false, true]) func asCoresSeLeemNosDoisTemas(_ claro: Bool) {
        func luz(_ c: NSColor) -> Double { zip([c.redComponent, c.greenComponent, c.blueComponent], [0.2126, 0.7152, 0.0722]).map { v, p in (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) * p }.reduce(0, +) }
        func contraste(_ a: Color, _ b: Color) -> Double { let x = luz(resolver(a, claro: claro)), y = luz(resolver(b, claro: claro)); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        #expect(Tema.terminal.count == 16)
        for (i, c) in Tema.terminal.enumerated() where !(claro ? [7, 15] : [0]).contains(i) { #expect(contraste(c, Tema.fundo) >= 4.5, "cor \(i): \(contraste(c, Tema.fundo))") }
        #expect(contraste(Tema.texto, Tema.fundo) >= 4.5 && contraste(Tema.laranja, Tema.fundo) >= 3 && contraste(Tema.sobreCor, Tema.laranja) >= 4.5)
    }
    /// Troca de tema com o terminal aberto: tudo muda na hora, e nada se perde.
    @Test(.enabled(if: telaLigada, "A tela do Mac está apagada")) func zshComCoresNosDoisTemas() async throws {
        let a = try await naTela(), t = a.t
        rodar(t, "for i in {0..15}; do print -nP \"%F{$i}cor $i%f \"; [[ $i == 7 ]] && print; done; print; for i in {0..15}; do print -nP \"%K{$i}   %k\"; done; print; print -P '%B%F{blue}ação%f%b %Usublinhado%u ção é ü 日本 │├──┤ fi'$((40+2))")
        #expect(await mostra(t, "fi42")); try await Task.sleep(for: .milliseconds(400))
        #expect(try matizes(a.h).count >= 5)
        #expect(parecida(try fundo(a.h), resolver(Tema.fundo, claro: false)))
        try foto(a.h, "terminal-zsh-escuro")
        let antes = texto(t), shell = t.processo.shell, noEscuro = try imagem(a.h).representation(using: .png, properties: [:])
        // Quem pediu para acompanhar o tema recebe o aviso.
        t.tela.feed(text: "\u{1B}[?2031h"); rodar(t, "read -t 9 -k 9 x; print -r -- \"tema ${(V)x}\""); try await Task.sleep(for: .milliseconds(300))
        a.tema(claro: true)
        #expect(await mostra(t, "tema ^[[?997;2n"), "\(texto(t))")
        #expect(await ate { (try? fundo(a.h)).map { parecida($0, resolver(Tema.fundo, claro: true)) } == true })
        #expect(try matizes(a.h).count >= 5 && imagem(a.h).representation(using: .png, properties: [:]) != noEscuro)
        #expect(texto(t).hasPrefix(antes.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)) && t.processo.shell == shell && t.codigo == nil)
        t.tela.feed(text: "\u{1B}[?2031l"); try foto(a.h, "terminal-zsh-claro")
        // Trocado com o terminal fora da tela, também vale ao voltar.
        a.sala.mostra = false; #expect(await ate { t.vista.window == nil })
        a.tema(claro: false); try await Task.sleep(for: .milliseconds(200)); a.sala.mostra = true
        #expect(await ate { (try? fundo(a.h)).map { parecida($0, resolver(Tema.fundo, claro: false)) } == true })
        await fechar(a)
    }
    @Test(.enabled(if: telaLigada, "A tela do Mac está apagada")) func vimAbreComCoresEFecha() async throws {
        let a = try await naTela(), t = a.t
        try "#!/bin/zsh\n# comentário com acentuação\nnome=\"mundo\"\nfor i in 1 2 3; do\n  if [[ $i -gt 1 ]]; then echo \"olá, $nome $i\"; fi\ndone\n".write(to: casa.appending(path: "ola.sh"), atomically: true, encoding: .utf8)
        rodar(t, "vim -u NONE -i NONE -N -c 'syntax on' -c 'set number' ola.sh")
        #expect(await mostra(t, "comentário com acentuação"))
        #expect(await ate { t.titulo == "vim" && t.rodando == "vim" })
        try await Task.sleep(for: .milliseconds(400)); #expect(try matizes(a.h).count >= 2); try foto(a.h, "terminal-vim-escuro")
        // ⌘K não estraga a tela de um programa.
        let antes = texto(t); try tecla(a.w, "k", 40, .command); try await Task.sleep(for: .milliseconds(200)); #expect(texto(t) == antes)
        a.tema(claro: true)
        #expect(await ate { (try? fundo(a.h)).map { parecida($0, resolver(Tema.fundo, claro: true)) } == true })
        try await Task.sleep(for: .milliseconds(300)); #expect(texto(t) == antes && t.rodando == "vim"); #expect(try matizes(a.h).count >= 2); try foto(a.h, "terminal-vim-claro")
        t.tela.send(txt: "Go# fim\u{1B}:wq\r")
        #expect(await ate { t.rodando == nil && t.titulo == "zsh" })
        #expect(texto(t).contains("vim -u NONE") && !texto(t).contains("comentário"))
        #expect(try String(contentsOf: casa.appending(path: "ola.sh"), encoding: .utf8).hasSuffix("done\n# fim\n"))
        await fechar(a)
    }

    /// Conta os sinos que chegariam a tocar. Não toca nenhum.
    final class Espiao: TerminalViewDelegate {
        var sinos = 0
        func bell(source: TerminalView) { sinos += 1 }
        func send(source: TerminalView, data: ArraySlice<UInt8>) {}
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
    /// O programa pede som, e o app fica quieto: a biblioteca tocaria o alerta do Mac.
    @Test func oSinoDoProgramaNaoToca() async throws {
        let a = try await naTela(), t = a.t, espiao = Espiao(), camadas = t.tela.layer?.sublayers?.count
        await roda(t, "printf '\\a\\a'; echo fi$((40+2))", mostra: "fi42")
        let porteiro = t.tela.terminalDelegate; t.tela.terminalDelegate = espiao
        t.tela.feed(text: "\u{7}"); try await Task.sleep(for: .milliseconds(300)); #expect(espiao.sinos == 0 && t.tela.layer?.sublayers?.count == camadas)
        // Com o som da biblioteca ligado, o espião ouviria.
        t.tela.bellStyle = .sound; t.tela.feed(text: "\u{7}"); #expect(await ate { espiao.sinos == 1 })
        t.tela.terminalDelegate = porteiro; await fechar(a)
    }

    /// O vim devolve a cor padrão do cursor o tempo todo: ela tem de ser a mesma de antes, e mudar com o tema.
    @Test(.enabled(if: telaLigada, "A tela do Mac está apagada")) func cursorTemACorDaLetraNosDoisTemas() async throws {
        let a = try await naTela(), t = a.t
        /// A cor com que a biblioteca pinta o cursor, e onde ele está. A foto de uma janela invisível nem sempre o pega.
        func cursor() -> (NSColor, NSRect)? {
            guard let v = t.tela.subviews.first(where: { $0.className.contains("CaretView") }) else { return nil }
            return (Mirror(reflecting: v).descendant("renderCursorColor") as? NSColor)?.usingColorSpace(.sRGB).map { ($0, v.frame) }
        }
        for claro in [false, true] {
            a.tema(claro: claro); let certa = resolver(Tema.texto, claro: claro)
            #expect(await ate { cursor().map { parecida($0.0, certa) } == true }, "\(String(describing: cursor()))")
            t.tela.feed(text: "\u{1B}]112\u{7}"); try await Task.sleep(for: .milliseconds(200))
            #expect(cursor().map { parecida($0.0, certa) } == true, "\(String(describing: cursor()))")
        }
        await roda(t, "echo fi$((40+2))", mostra: "fi42")
        let d = t.tela.terminalDimensions, alto = t.tela.bounds.height
        #expect(await ate { let y = t.tela.terminalStateSnapshot().cursor.row; return cursor().map { abs(alto - $0.1.maxY - Double(y) * $0.1.height) < 2 && $0.1.height < alto / Double(d.rows) + 1 } == true }, "\(String(describing: cursor())) \(t.tela.terminalStateSnapshot().cursor)")
        await fechar(a)
    }

    // MARK: teclado

    @Test func controlCEOTituloVemDoProcesso() async throws {
        let a = try await naTela(), t = a.t
        rodar(t, "printf '\\e]0;Senha do Mac\\a'; sleep 300")
        #expect(await ate { t.rodando == "sleep" && t.titulo == "sleep" })
        t.focar(); try tecla(a.w, "\u{3}", 8, .control, base: "c")
        #expect(await ate { t.rodando == nil && t.titulo == "zsh" })
        await roda(t, "echo vol$((1+1))tei", mostra: "vol2tei"); #expect(t.codigo == nil)
        await fechar(a)
    }
    @Test func escreveAcentos() async throws {
        let a = try await naTela(), t = a.t, s = casa.appending(path: "s")
        #expect(a.w.firstResponder === t.tela)
        for c in "echo n" { try tecla(a.w, String(c)) }
        // O til é uma tecla morta: fica marcado até a letra chegar.
        t.tela.setMarkedText("~", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        t.tela.insertText("ã", replacementRange: NSRange(location: NSNotFound, length: 0))
        // ⌥⌘O não pode fazer o Option parar de escrever letras.
        try tecla(a.w, "ø", 31, [.command, .option], base: "o")
        for c in "o é a" { try tecla(a.w, String(c)) }
        try tecla(a.w, "ç", 8, .option, base: "c"); for c in "ão > s" { try tecla(a.w, String(c)) }; try tecla(a.w, "\r", 36)
        #expect(await ate { (try? Data(contentsOf: s)) == Data("não é ação\n".utf8) }, "\(texto(t))")
        await fechar(a)
    }
    @Test func copiaSoOQueEstaMarcadoELimpa() async throws {
        let a = try await naTela(), t = a.t; let area = t.tela.area
        area.clearContents(); area.setString("de antes", forType: .string)
        try tecla(a.w, "c", 8, .command); #expect(area.string(forType: .string) == "de antes")
        rodar(t, "seq 1 200; echo fi$((40+2))"); #expect(await mostra(t, "fi42"))
        t.focar(); t.tela.selectAll(nil); try tecla(a.w, "c", 8, .command)
        #expect(area.string(forType: .string)?.contains("\n150\n151\n") == true)
        try tecla(a.w, "k", 40, .command)
        #expect(await ate { !historico(t).contains("150") && linhas(t)[0].hasPrefix("pronto >") }, "\(texto(t))")
        await roda(t, "echo out$((1+1))", mostra: "out2")
        await fechar(a)
    }

    // MARK: colar

    @Test func colarVariasLinhasNoShellNaoRoda() async throws {
        let a = try await naTela(), t = a.t; var perguntas = 0; t.aoPerguntar = { _ in perguntas += 1 }
        copiar(t, "echo um$((1+1)) > a\r\necho dois$((1+1)) > b\u{1B}[201~\n")
        try tecla(a.w, "v", 9, .command)
        #expect(await mostra(t, "echo dois")); try await Task.sleep(for: .milliseconds(400))
        #expect(perguntas == 0 && !FileManager.default.fileExists(atPath: casa.appending(path: "a").path))
        rodar(t, ""); #expect(await ate { (try? String(contentsOf: casa.appending(path: "a"), encoding: .utf8)) == "um2\n" })
        await fechar(a)
    }
    /// Num programa que não entende colagem, cada linha rodaria ao entrar: a Trupe mostra o texto, e só cola com o sim.
    @Test func semMarcaDeColagemPerguntaAntes() async throws {
        let a = try await naTela(), t = a.t, s = casa.appending(path: "s"); var p: Pergunta?
        func lido() -> String { (try? String(contentsOf: s, encoding: .utf8)) ?? "" }
        rodar(t, "cat > s"); #expect(await ate { t.rodando == "cat" })
        // Sem ninguém para mostrar a pergunta, nada entra.
        copiar(t, "perdido\n"); try tecla(a.w, "v", 9, .command)
        t.aoPerguntar = { p = $0 }
        copiar(t, "um\r\ndois \u{202E}tres\rquatro\n"); try tecla(a.w, "v", 9, .command)
        let q = try #require(p); #expect(q.trecho == "um\ndois ⟨U+202E⟩tres\nquatro\n" && q.perigo && !q.aviso)
        try await Task.sleep(for: .milliseconds(200)); #expect(lido() == "")
        // Entre a pergunta e o sim, outro app pode ter copiado outra coisa.
        copiar(t, "trocado\n"); a.sala.travada = true; #expect(await ate { a.w.firstResponder !== t.tela }); a.sala.travada = false; q.fazer()
        #expect(await ate { lido() == "um\ndois \u{202E}tres\nquatro\n" }, "\(lido())")
        #expect(await ate { a.w.firstResponder === t.tela })
        // Um acento colado na quebra de linha não a esconde.
        p = nil; copiar(t, "escondida\r\u{301}"); try tecla(a.w, "v", 9, .command); #expect(p?.trecho == "escondida\n\u{301}")
        // Uma linha só entra direto, sem rodar. O que não dá para conferir não entra.
        p = nil; copiar(t, "direto"); try tecla(a.w, "v", 9, .command); #expect(await mostra(t, "direto")); #expect(p == nil)
        copiar(t, String(repeating: "linha\n", count: 5000)); try tecla(a.w, "v", 9, .command)
        #expect(p?.aviso == true && p?.trecho == nil)
        p = nil; copiar(t, "a" + String(repeating: "\u{301}", count: 30_000) + "\n"); try tecla(a.w, "v", 9, .command); #expect(p?.aviso == true)
        try await Task.sleep(for: .milliseconds(200)); #expect(!texto(t).contains("linha\n"))
        await fechar(a)
    }
    /// Quantos caracteres a tela juntou na letra mais cheia, depois de passar pelo filtro.
    private func maiorLetra(_ t: String, blocos n: Int = .max) -> Int {
        let h = HeadlessTerminal(options: TerminalOptions(cols: 100, rows: 30)) { _ in }, b = Array(t.utf8); var f = LimiteAcentos()
        for i in stride(from: 0, to: b.count, by: min(n, b.count)) { h.terminal.feed(byteArray: f.passar(Array(b[i..<min(i + min(n, b.count), b.count)]))) }
        return (0..<30).flatMap { y in (0..<100).map { h.terminal.getCharData(col: $0, row: y)?.getText().unicodeScalars.count ?? 0 } }.max() ?? 0
    }
    /// Achados da auditoria: sequências que zeravam a conta do filtro sem a tela começar outra letra. Cada letra cheia custa memória pelo quadrado do tamanho.
    @Test(arguments: [String(repeating: "\u{16d67}", count: 100) + "\u{81}", "👩\u{200d}\u{2028}", "👩\u{200d}\u{2028}\u{1160}", "👩\u{200d}\u{2028}\u{81}", "क\u{94d}\u{2028}", String(repeating: "\u{1100}\u{11a8}", count: 50) + "\u{81}", "\u{301}", "👩\u{200d}"], [1, 7, .max])
    func nenhumaLetraCrescePorRepeticao(_ g: String, _ n: Int) { let m = maiorLetra("a" + String(repeating: g, count: 4000 / g.unicodeScalars.count), blocos: n); #expect(m <= 162, "\(m)") }
    /// O mesmo com sequências sorteadas, sempre as mesmas: três ou mais caracteres combinam de jeitos que ninguém lembra de listar.
    @Test func nenhumaLetraCrescePorSorteio() {
        let u: [Unicode.Scalar] = ["\u{1F469}", "\u{2764}", "\u{200D}", "\u{94D}", "\u{915}", "\u{113D0}", "\u{11392}", "\u{2028}", "\u{2029}", "\u{1160}", "\u{1100}", "\u{11A8}", "\u{AC00}", "\u{16D67}", "\u{16D63}", "\u{81}", "\u{84}", "\u{301}", "\u{FE0F}", "\u{1F1E7}", "\u{1F3FD}", "\u{180E}", "\u{61C}", "\u{102B}", "\u{9CD}", "\u{995}", "a", " ", "é", "日"]
        var x: UInt64 = 2026, pior = (0, "")
        func sorte(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int(x % UInt64(n)) }
        for _ in 0..<(Int(ProcessInfo.processInfo.environment["SORTEIOS"] ?? "") ?? 1500) {
            let g = (0..<(2 + sorte(5))).map { _ in u[sorte(u.count)] }, m = maiorLetra("a" + String(repeating: String(String.UnicodeScalarView(g)), count: 600 / g.count))
            if m > pior.0 { pior = (m, g.map { String($0.value, radix: 16) }.joined(separator: " ")) }
        }
        print("SORTEIO pior: \(pior)"); #expect(pior.0 <= 162, "\(pior)")
    }
    /// A marca de colagem pode ter sido ligada por um texto que só passou pela tela: quem não entende colagem rodaria cada linha sem pergunta.
    @Test(arguments: ["/bin/bash --norc", "dash", "tcsh -f", "sqlite3"]) func quemNaoEntendeColagemPergunta(_ programa: String) async throws {
        let a = try await naTela(), t = a.t; var p: Pergunta?; t.aoPerguntar = { p = $0 }
        func colar(_ x: String) throws { copiar(t, x); #expect(a.w.firstResponder === t.tela && !a.w.ignoresMouseEvents); try tecla(a.w, "v", 9, .command) }
        rodar(t, "printf '\\e[?2004h'; \(programa)"); let nome = String(programa.split(separator: "/").last!.split(separator: " ")[0])
        #expect(await ate { t.naFrente == nome && t.tela.terminalInputStateSnapshot()?.bracketedPasteMode == true }, "\(t.naFrente ?? "ninguém")")
        // O zsh desliga a marca ao rodar um comando; o texto que passa pela tela a liga de novo.
        try await Task.sleep(for: .milliseconds(300)); t.tela.feed(text: "\u{1B}[?2004h"); try colar("touch um\ntouch dois\n"); let pergunta = try #require(p, "\(t.naFrente ?? "ninguém")"); #expect(pergunta.trecho == "touch um\ntouch dois\n")
        guard nome != "sqlite3" else { return await fechar(a) }
        // Com o sim, as linhas entram inteiras: a marca não vai junto da primeira.
        #expect(!FileManager.default.fileExists(atPath: casa.appending(path: "um").path)); pergunta.fazer()
        #expect(await ate { ["um", "dois"].allSatisfy { FileManager.default.fileExists(atPath: casa.appending(path: $0).path) } }, "\(linhas(t))"); await fechar(a)
    }
    /// A janelinha mostra o texto inteiro, rolando, com os botões à vista.
    @Test func perguntaMostraTudoOQueVaiSerColado() async throws {
        let m = try r.modelo(canais: 1); m.logado = true; m.abertura = false
        let (w, h) = try await r.janela(Raiz().environment(m), 960, 640); defer { w.close() }
        m.pergunta = Pergunta(titulo: "Colar no terminal?", texto: "O programa aberto roda cada linha assim que ela entra. Confira tudo antes de colar.", trecho: (1...80).map { "echo linha \($0)" }.joined(separator: "\n"), acao: "Colar", perigo: true)
        try await Task.sleep(for: .milliseconds(500)); try r.foto(h, "colar")
        #expect(r.rolagens(h).contains { $0.bounds.height <= 221 && ($0.documentView?.frame.height ?? 0) > 1000 })
    }
    @Test func arquivoArrastadoViraCaminhoSeguro() async throws {
        let a = try await naTela(), t = a.t
        let nome = "a'b \"c\" $(touch ruim) `touch ruim`\n;touch ruim é&*.txt", u = casa.appending(path: nome); try Data("certo".utf8).write(to: u)
        let area = NSPasteboard.withUniqueName(); let moldura = try #require(t.vista as? MolduraTerminal)
        #expect(!moldura.receber(area)); area.writeObjects([u as NSURL])
        t.tela.send(txt: "cat "); #expect(await mostra(t, "> cat")); #expect(moldura.receber(area)); try await Task.sleep(for: .milliseconds(200))
        #expect(!texto(t).contains("certo")); rodar(t, "")
        #expect(await mostra(t, "certo"), "\(texto(t))")
        #expect(try FileManager.default.contentsOfDirectory(atPath: casa.path) == [nome])
        await fechar(a)
    }

    // MARK: segurança

    @Test func programaNaoTocaNaAreaDeTransferencia() async throws {
        let a = try await naTela(), t = a.t, geral = NSPasteboard.general.changeCount
        copiar(t, "segredo"); let minha = t.tela.area.changeCount
        rodar(t, "printf '\\e]52;c;aW52YXNvcg==\\a\\e]1337;Copy=:aW52YXNvcg==\\a\\e]5522;type=write\\e\\\\\\e]52;c;?\\a'; read -t 1 -k 12 x; print -r -- \"veio[${(V)x}]\"")
        #expect(await ate { texto(t).contains("veio[]") || texto(t).contains("veio[^") })
        let resposta = texto(t); #expect(!resposta.contains(Data("segredo".utf8).base64EncodedString().prefix(4)), "\(resposta)")
        #expect(t.tela.area.changeCount == minha && NSPasteboard.general.changeCount == geral)
        await fechar(a)
    }
    @Test(.enabled(if: telaLigada, "A tela do Mac está apagada")) func imagemEArquivoPelaTelaSaoRecusados() async throws {
        let a = try await naTela(), t = a.t, f = casa.appending(path: "tty-graphics-protocol.png")
        let img = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<200 { for x in 0..<200 { img.setColor(NSColor(deviceRed: 1, green: 0, blue: 1, alpha: 1), atX: x, y: y) } }
        let png = try #require(img.representation(using: .png, properties: [:])); try png.write(to: f)
        #expect(!(try matizes(a.h)).contains(5))
        let caminho = Data(f.path.utf8).base64EncodedString()
        for modo in ["f", "t"] { t.tela.feed(text: "\u{1B}_Ga=T,f=100,q=2,t=\(modo);\(caminho)\u{1B}\\") }
        t.tela.feed(text: "\u{1B}_Ga=T,f=100,q=2;\(png.base64EncodedString())\u{1B}\\\u{1B}]1337;File=inline=1;size=\(png.count):\(png.base64EncodedString())\u{7}")
        await roda(t, "echo fi$((40+2))", mostra: "fi42"); try await Task.sleep(for: .milliseconds(300))
        #expect(!(try matizes(a.h)).contains(5))
        // O modo "t" apagaria o arquivo depois de ler, e o OSC 1337 gravaria outro.
        #expect(try FileManager.default.contentsOfDirectory(atPath: casa.path) == [f.lastPathComponent])
        await fechar(a)
    }
    @Test func soLinkDaWebAbre() async throws {
        let a = try await naTela(), t = a.t; var abertos: [String] = []; t.aoAbrirLink = { abertos.append($0.absoluteString) }
        func vale(_ l: String) -> Bool { t.tela.pointerShowsHand(overLink: l, isExplicit: true) }
        for l in ["https://trupe.app/a?b=1#c", "HTTP://localhost:3000"] { #expect(vale(l), "\(l)") }
        for l in ["file:///etc/hosts", "ssh://trupe.app", "x-apple.systempreferences:a", "javascript:alert(1)", "/etc/hosts", "trupe.app", "https://", "https:///a", "https://banco.com@mau.app", "https://banco.com:senha@mau.app/", "https://@mau.app", "https://a.app/\u{202E}gpj", "https://a.app/\u{200B}", "https://a.app/\u{1B}[0m", "https://a.app/ b", "https://a.app/\n", "https://banco.com%2F.mau.app/", "https://banco.com%40mau.app", ""] { #expect(!vale(l), "\(l)") }
        try "x".write(to: casa.appending(path: "nota.txt"), atomically: true, encoding: .utf8)
        rodar(t, "clear; print -l file://$HOME/nota.txt $HOME/nota.txt https://banco.com@mau.app/x https://trupe.app/ajuda; printf '\\e]8;;https://escondido.app\\e\\\\texto claro\\e]8;;\\e\\\\\\n'"); #expect(await mostra(t, "texto claro\n"))
        // O endereço que aparece é o que abre: um link escondido atrás de um texto não existe.
        for alvo in ["file:///", "/nota.txt", "mau.app/x", "texto claro"] { try clicar(a, em: alvo); try await Task.sleep(for: .milliseconds(150)) }
        #expect(abertos.isEmpty, "\(abertos)")
        try clicar(a, em: "https://trupe.app/ajuda"); #expect(await ate { !abertos.isEmpty }); #expect(abertos == ["https://trupe.app/ajuda"])
        await fechar(a)
    }
    /// A busca da biblioteca grava o termo numa área que todos os apps leem.
    @Test func aBuscaDaBibliotecaFicaDesligada() async throws {
        let a = try await naTela(), tela = a.t.tela, item = NSMenuItem(); let geral = NSPasteboard(name: .find).changeCount, antes = tela.subviews.count
        tela.selectAll(nil)
        for i in 1...12 { item.tag = i; tela.performFindPanelAction(item); tela.performTextFinderAction(item) }
        item.tag = 1; for s in [#selector(NSResponder.performTextFinderAction(_:)), #selector(TelaTerminal.performFindPanelAction(_:))] { item.action = s; #expect(!tela.validateUserInterfaceItem(item)) }
        #expect(tela.subviews.count == antes && NSPasteboard(name: .find).changeCount == geral)
        await fechar(a)
    }
    /// Uma letra com 65 mil acentos custaria uns 8 GB.
    @Test func noMaximo32AcentosPorLetra() async throws {
        let a = try await naTela(), t = a.t
        rodar(t, "x=$(printf '\\u0301%.0s' {1..20000}); clear; print -r -- \"a${x}b\"; print -rn -- a$x; printf '\\e[m\\u0301\\e[1D\\e[1C\\u0301'; print; echo fi$((40+2))"); #expect(await mostra(t, "fi42"))
        let l = linhas(t).filter { $0.contains("\u{301}") || $0.unicodeScalars.contains("\u{301}") }
        #expect(l.count == 2 && l.allSatisfy { $0.unicodeScalars.count { $0 == "\u{301}" } == 32 }, "\(l.map { $0.unicodeScalars.count })")
        await fechar(a)
    }

    // MARK: tamanho e volume

    @Test func redimensionarAvisaOPrograma() async throws {
        let a = try await naTela(), t = a.t
        for (l, al) in [(1100.0, 640.0), (500, 300)] {
            let antes = t.tela.terminalDimensions
            a.w.setContentSize(NSSize(width: l, height: al)); #expect(await ate { t.tela.terminalDimensions != antes }); try await Task.sleep(for: .milliseconds(100))
            let d = t.tela.terminalDimensions; await roda(t, "clear; echo \"=$(stty size)=\"", mostra: "=\(d.rows) \(d.cols)=")
        }
        // Sem lugar na tela, continua do tamanho que estava: refazer as linhas com duas colunas estragaria o que já passou.
        let d = t.tela.terminalDimensions; t.vista.setFrameSize(.zero); #expect(t.tela.terminalDimensions == d); t.vista.setFrameSize(NSSize(width: 30, height: 10)); #expect(t.tela.terminalDimensions == d)
        await fechar(a)
    }
    /// A 1.99.6 tem uma falha conhecida ao alargar. Uma queda aqui derruba os testes inteiros, e não só este. `VOLTAS=300` insiste mais.
    @Test(arguments: ["tela", "histórico", "saída correndo", "tela cheia", "vim"]) func alargarEEstreitarMuitasVezes(_ caso: String) async throws {
        let a = try await naTela(), t = a.t
        let comprida = "ação 日本 👩‍👩‍👧 " + String(repeating: "abcdefghij", count: 30)
        try (1...400).map { "\($0) \(comprida)" }.joined(separator: "\n").write(to: casa.appending(path: "longo.txt"), atomically: true, encoding: .utf8)
        switch caso {
        case "tela": rodar(t, "head -3 longo.txt; echo fi$((40+2))"); #expect(await mostra(t, "fi42"))
        case "histórico": rodar(t, "cat longo.txt longo.txt; echo fi$((40+2))"); #expect(await mostra(t, "fi42"))
        case "saída correndo": rodar(t, "while true; do cat longo.txt; printf '\\e[3;1Hoi\\e[99;999Hfim\\e[2;5r\\e[r\\e[?69h\\e[3;20s\\e[?69l'; done")
        case "tela cheia": rodar(t, "while true; do printf '\\e[?1049h\\e[H'; head -30 longo.txt; printf '\\e[5;999Hborda\\e[?1049l'; head -5 longo.txt; done")
        default: rodar(t, "vim -u NONE -i NONE -N longo.txt"); #expect(await ate { t.rodando == "vim" })
        }
        var g = SystemRandomNumberGenerator()
        for i in 0..<(ProcessInfo.processInfo.environment["VOLTAS"].flatMap(Int.init) ?? 30) {
            let l = i % 8 == 0 ? 1600 : Double.random(in: 90...1600, using: &g), al = Double.random(in: 60...900, using: &g)
            a.w.setContentSize(NSSize(width: l, height: al)); a.h.layoutSubtreeIfNeeded()
            if i % 5 == 0 { t.tela.scrollUp(lines: 50) }; if i % 7 == 0 { t.tela.send(txt: caso == "vim" ? "\u{6}" : " ") }
            try await Task.sleep(for: .milliseconds(i % 3 * 8))
        }
        a.w.setContentSize(NSSize(width: 900, height: 500)); a.h.layoutSubtreeIfNeeded(); #expect(t.codigo == nil)
        if caso == "vim" { t.tela.send(txt: "\u{1B}:q!\r") } else if ["saída correndo", "tela cheia"].contains(caso) { t.tela.send(txt: "\u{3}") }
        #expect(await ate { t.rodando == nil })
        // O shell pode jogar fora o que chega logo depois do ⌃C, e um ⌃C que cai entre dois programas não para o laço: insiste até ele responder.
        let d = t.tela.terminalDimensions; var respondeu = false
        for vez in 0..<8 where !respondeu { if vez > 0, caso != "vim" { t.tela.send(txt: "\u{3}"); try await Task.sleep(for: .milliseconds(200)) }; rodar(t, "printf '\\ec'; echo de$((1+1))pois $(stty size)"); respondeu = await ate(100) { texto(t).contains("de2pois \(d.rows) \(d.cols)") } }
        #expect(respondeu, "\(texto(t))")
        await fechar(a)
    }
    /// Um programa que escreve sem parar não trava o app, e ⌃C ainda chega nele.
    @Test func saidaSemFimNaoTravaOApp() async throws {
        let a = try await naTela(), t = a.t, relogio = ContinuousClock(); var esperas: [Duration] = []
        rodar(t, "yes 'uma linha qualquer, com ação'"); #expect(await ate { t.rodando == "yes" })
        for _ in 0..<60 { let i = relogio.now; try await Task.sleep(for: .milliseconds(10)); a.h.layoutSubtreeIfNeeded(); _ = linhas(t); esperas.append(relogio.now - i) }
        // A do meio, e não a pior: os outros testes usam a mesma thread principal.
        esperas.sort(); #expect(esperas[30] < .milliseconds(150), "\(esperas[30]), pior \(esperas[59])")
        t.focar(); try tecla(a.w, "\u{3}", 8, .control, base: "c"); #expect(await ate { t.rodando == nil })
        await roda(t, "echo vol$((1+1))tei", mostra: "vol2tei")
        await fechar(a)
    }
    @Test func muitaSaidaChegaInteiraEEmOrdem() async throws {
        let a = try await naTela(), t = a.t
        rodar(t, "seq 1 30000; echo fi$((40+2))"); #expect(await mostra(t, "fi42"))
        let n = historico(t).compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        #expect(n.count > 4000 && n.last == 30000 && zip(n, n.dropFirst()).allSatisfy { $1 == $0 + 1 })
        await fechar(a)
    }

    // MARK: a caixa e o fim

    /// Com uma janelinha por cima, o teclado sai do terminal. Volta sozinho quando ela fecha, e não antes.
    @Test func caixaSoltaOTecladoQuandoDesligada() async throws {
        let a = try await naTela(), t = a.t
        #expect(a.w.firstResponder === t.tela)
        a.sala.travada = true; #expect(await ate { a.w.firstResponder !== t.tela })
        t.focar(); #expect(a.w.firstResponder !== t.tela)
        a.w.selectNextKeyView(nil); #expect(a.w.firstResponder !== t.tela)
        try clicar(a, em: "pronto"); #expect(a.w.firstResponder !== t.tela)
        a.sala.travada = false; #expect(await ate { a.w.firstResponder === t.tela }); #expect(t.vista.caixaLigada)
        // O caminho das janelinhas que chamam `soltarTeclado()`: é a janela com o teclado, que aqui não existe.
        a.w.makeFirstResponder(nil); try clicar(a, em: "pronto"); #expect(a.w.firstResponder === t.tela)
        await fechar(a)
    }
    @Test func trocarDeTelaNaoFechaOTerminal() async throws {
        let a = try await naTela(), t = a.t
        rodar(t, "for i in 1 2 3 4 5 6 7 8 9; do sleep 0.1; echo passo$i; done; sleep 300"); #expect(await mostra(t, "passo1"))
        let d = t.tela.terminalDimensions
        a.sala.mostra = false; #expect(await ate { t.vista.window == nil })
        #expect(await mostra(t, "passo9")); #expect(t.tela.terminalDimensions == d)
        // Com a tela fora, `focar()` espera ela voltar.
        t.focar(); a.sala.mostra = true; #expect(await ate { a.w.firstResponder === t.tela })
        #expect(await ate { t.rodando == "sleep" }); #expect(texto(t).contains("passo1") && t.codigo == nil)
        await fechar(a)
    }
    @Test func encerrarNaoDeixaProcesso() async throws {
        let a = try await naTela(), t = a.t, shell = t.processo.shell
        rodar(t, "sleep 311 & (trap '' HUP TERM; sleep 312) & sleep 313"); #expect(await ate { t.rodando == "sleep" })
        #expect(Pseudoterminal.naSessao(shell).count >= 4)
        await t.encerrar(); #expect(Pseudoterminal.naSessao(shell).isEmpty && kill(shell, 0) == -1)
        #expect(await ate { t.codigo != nil }); #expect(t.rodando == nil)
        await t.encerrar(); a.w.close()
    }
    /// O shell saiu no meio de uma tela cheia, com o mouse preso: a tela volta e mostra o aviso.
    @Test(arguments: [0, 3]) func avisaQuandoOShellTermina(_ codigo: Int32) async throws {
        let a = try await naTela(), t = a.t
        rodar(t, "printf '\\e[?1049h\\e[?1003h\\e[31mcheia\\e]0;pela metade'; exit \(codigo)")
        #expect(await ate { t.codigo == codigo }); #expect(await mostra(t, codigo == 0 ? "Terminal encerrado." : "Terminal encerrado com o código 3."))
        #expect(!texto(t).contains("cheia\n") && texto(t).contains("pronto >") && t.tela.terminalInputStateSnapshot()?.isAlternateBuffer == false && t.rodando == nil && t.titulo == "zsh")
        try await Task.sleep(for: .milliseconds(200)); try foto(a.h, "terminal-fim-\(codigo)")
        t.tela.send(txt: "nada"); await fechar(a)
    }
    @Test func fechadoSaiDaMemoria() async throws {
        weak var solto: TerminalAberto?, tela: NSView?
        do { let a = try await naTela(); solto = a.t; tela = a.t.tela; await fechar(a); a.w.contentView = nil }
        #expect(await ate { solto == nil && tela == nil })
    }
    @Test func pastaQueNaoExisteViraErro() {
        #expect(throws: (any Error).self) { try TerminalAberto(pasta: casa.appending(path: "nada"), ambiente: ["PATH": "/bin"], shell: "/bin/zsh", argumentos: ["-f"]) }
    }
}

/// O fundo do terminal é pintado pela camada, que a foto de uma vista não pega: entra aqui, com a cor que está nela.
@MainActor func imagem(_ v: NSView, em papel: NSBitmapImageRep? = nil) throws -> NSBitmapImageRep {
    let r = try #require(papel ?? v.bitmapImageRepForCachingDisplay(in: v.bounds)), c = try #require(NSGraphicsContext(bitmapImageRep: r)); v.cacheDisplay(in: v.bounds, to: r)
    func telas(_ v: NSView) -> [NSView] { v is TelaTerminal ? [v] : v.subviews.flatMap(telas) }
    for t in telas(v) {
        c.cgContext.setBlendMode(.destinationOver); c.cgContext.setFillColor(try #require(t.layer?.backgroundColor))
        var q = v.convert(t.bounds, from: t); if v.isFlipped { q.origin.y = v.bounds.height - q.maxY }; c.cgContext.fill(q)
    }
    return r
}
