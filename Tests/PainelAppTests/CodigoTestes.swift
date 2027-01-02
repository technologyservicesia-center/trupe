import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O terminal para de desenhar quando a janela está tapada, para poupar o Mac. Esta fica fora da tela e diz que está à vista.
final class JanelaAVista: NSWindow { override func noResponder(for s: Selector) {}; override var occlusionState: NSWindow.OcclusionState { .visible } }

/// A sala Código, com cliques e teclas de verdade. Só pastas temporárias, segredos inventados e `/bin/zsh -f`.
extension RolagemTestes {
    private func respirar(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }

    /// Um projeto pequeno, com o que costuma haver num de verdade.
    private func projeto(_ m: ModeloPainel, _ nome: String = "loja") throws -> URL {
        let p = m.casa.appending(path: "Projetos/\(nome)")
        for (n, t) in ["src/index.ts": "import { soma } from './soma'\n\n// O total do pedido\nexport function total(itens: number[]) {\n  return soma(itens)\n}\n",
                       "src/soma.ts": "export const soma = (l: number[]) => l.reduce((a, b) => a + b, 0)\n", "src/telas/inicio.html": "<h1>Loja</h1>\n",
                       "node_modules/pacote/index.js": "total\n", "README.md": "# Loja\n\nO total aparece no fim.\n", "package.json": "{ \"name\": \"loja\" }\n", ".env": "SENHA=inventada-123\n", "leia.txt": "uma linha\n"] {
            _ = try arquivo(m, "Projetos/\(nome)/\(n)", t)
        }
        return p
    }
    /// O app na sala Código, como a pessoa vê.
    private func sala(_ l: Double = 960, _ a: Double = 640, claro: Bool = temaDaRodada == .light, abrir: Bool = true) async throws -> (ModeloPainel, EspacoProjeto?, NSWindow, NSView) {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false; m.codigo.shell = ("/bin/zsh", ["-f"])
        let p = try projeto(m); m.tela = .codigo
        if abrir { m.abrirProjeto(ProjetoCodigo(nome: "loja", pasta: p)) }
        _ = NSApplication.shared
        let w = JanelaAVista(contentRect: NSRect(x: -4000, y: -4000, width: l, height: a), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.alphaValue = 0
        let h = NSHostingView(rootView: Raiz().environment(m).frame(width: l, height: a).preferredColorScheme(claro ? .light : .dark)); w.contentView = h
        w.orderFrontRegardless(); try await respirar(700)
        return (m, m.codigo.aberto, w, h)
    }
    private func fechar(_ m: ModeloPainel, _ w: NSWindow) async { await m.encerrar(); w.close() }

    @Test(arguments: [false, true], [960.0, 1900]) func fotosDaSala(_ claro: Bool, _ l: Double) async throws {
        guard ProcessInfo.processInfo.environment["FOTOS"] != nil else { return }
        let a = l == 960 ? 640.0 : 1054
        do {
            let s = "\(Int(l))-\(claro ? "claro" : "escuro")"
            let (m, _, w, h) = try await sala(l, a, claro: claro, abrir: false)
            for i in 0..<19 { _ = try projeto(m, "projeto-\(i)") }
            await m.lerProjetosDoCodigo(); try await respirar(); try foto(h, "\(s)-1-projetos")
            m.abrirProjeto(m.codigo.projetos[0]); m.codigo.voltar(); try await respirar(); try foto(h, "\(s)-2-continuar")
            m.abrirProjeto(m.codigo.projetos[0]); let e = try #require(m.codigo.aberto); try await respirar(600); try foto(h, "\(s)-3-vazia")
            let i = try #require(e.linhas.lazy.compactMap { if case .item(let i, _) = $0.tipo, i.nome == "src" { i } else { nil } }.first); e.alternar(i); try await respirar()
            m.abrirArquivo(e.pasta.appending(path: "src/index.ts"), em: e); try await respirar(400); try foto(h, "\(s)-4-arquivo")
            m.abrirArquivo(e.pasta.appending(path: "README.md"), em: e); try await respirar(400)
            for x in "ola" { try await teclar(w, String(x), 0) }
            m.alternarTerminal(e); try await respirar(600); m.novoTerminal(em: e)
            // Um comando de verdade na tela, para a foto mostrar o terminal em uso.
            let t = try #require(e.terminalAtual); t.tela.send(txt: "clear; ls -la; echo pro$((1+1))to\r"); try await ate { t.tela.visibleRowsText(0..<t.tela.terminalDimensions.rows).contains { $0.contains("pro2to") } }; try await respirar(600); try foto(h, "\(s)-5-terminal")
            e.abrirBusca(); e.termo = "total"; try await respirar(900); e.abrirProcurar(); e.procurado = "total"; try await respirar(); try foto(h, "\(s)-6-buscas")
            try Data("# De fora\n".utf8).write(to: e.pasta.appending(path: "README.md")); try await respirar(1500); try foto(h, "\(s)-7-conflito")
            if let d = e.documento { m.fecharAba(d, de: e) }; try await respirar(); try foto(h, "\(s)-8-pergunta"); m.fecharPergunta()
            m.codigo.menu = CGPoint(x: 370, y: 74); try await respirar(400); try foto(h, "\(s)-9-trocar"); m.codigo.menu = nil
            // Nomes compridos e muitas abas.
            let longo = try projeto(m, "projeto-com-um-nome-bem-comprido-de-verdade-para-ver-o-corte"), x = ProjetoCodigo(nome: longo.lastPathComponent, pasta: longo); m.abrirProjeto(x); let y = try #require(m.codigo.aberto)
            for n in ["src/telas/componentes/formulario-de-cadastro-de-clientes-com-endereco.component.tsx"] + (0..<11).map({ "arquivo-\($0).ts" }) { _ = try arquivo(m, "Projetos/\(longo.lastPathComponent)/\(n)"); m.abrirArquivo(longo.appending(path: n), em: y); try await ate { y.documento?.lugar == n } }
            y.mostrar(y.documentos[0]); for _ in 0..<4 { m.novoTerminal(em: y) }; try await respirar(700); try foto(h, "\(s)-10-comprido")
            y.mostrar(y.documentos[5]); y.mostraTerminal = false; try await respirar(700); try foto(h, "\(s)-11-abas")
            await fechar(m, w)
        }
    }

    // MARK: apoio

    /// Linhas da árvore na janela de 960 por 640: a primeira está em 176, e as outras vêm de 24 em 24.
    private enum Onde { static let arvore = 350.0; static func linha(_ i: Int) -> Double { 176 + 24 * Double(i) } }
    private func digitar(_ w: NSWindow, _ t: String) async throws {
        for c in t.map(String.init) {
            for tipo in [NSEvent.EventType.keyDown, .keyUp] {
                w.sendEvent(try #require(NSEvent.keyEvent(with: tipo, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                                          characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: c == "\r" ? 36 : c == "\u{1b}" ? 53 : 0)))
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        try await respirar(200)
    }
    /// Uma tecla com ⌘. Devolve se alguém da janela a atendeu.
    @discardableResult private func comando(_ w: NSWindow, _ letra: String, _ mais: NSEvent.ModifierFlags = [], sem: Bool = false) async throws -> Bool {
        let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: sem ? [] : mais.union(.command), timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                              characters: letra.lowercased(), charactersIgnoringModifiers: letra, isARepeat: false, keyCode: ["\u{1b}": 53, "s": 1, "f": 3, "F": 3, "t": 17, "j": 38][letra] ?? 0))
        let r = w.performKeyEquivalent(with: e); try await respirar(); return r
    }
    private func ate(em onde: SourceLocation = #_sourceLocation, _ c: () -> Bool) async throws {
        for _ in 0..<400 { if c() { return }; try await Task.sleep(for: .milliseconds(20)) }
        Issue.record("demorou demais", sourceLocation: onde)
    }
    private func ler(_ e: EspacoProjeto, _ n: String) -> String? { try? String(contentsOf: e.pasta.appending(path: n), encoding: .utf8) }
    private func gravar(_ e: EspacoProjeto, _ n: String, _ t: String) throws { try Data(t.utf8).write(to: e.pasta.appending(path: n)) }
    private func abrirArquivo(_ m: ModeloPainel, _ e: EspacoProjeto, _ n: String) async throws -> Documento {
        m.abrirArquivo(e.pasta.appending(path: n), em: e); try await ate { e.documento?.lugar == n }; try await respirar(); return try #require(e.documento)
    }
    private func texto(_ d: Documento) -> String { d.caixa?.texto ?? "?" }

    // MARK: menu e projetos

    @Test func menuAbreASalaCodigo() async throws {
        #expect(!Fantasia.sorteaveis.contains(.programador) && Fantasia.programador.rosto.allSatisfy { $0.1.count == 16 } && Fantasia.programador.chapeu.allSatisfy { $0.count == 16 })
        let (m, _, w, _) = try await sala(abrir: false); defer { w.close() }
        // As linhas fixas têm a mesma distância entre si; numa janela baixa, mais perto uma da outra.
        let alta = w.contentView!.bounds.height >= 840
        for (i, t) in [Tela.mundo, .cerebro, .faxina, .marketing, .codigo, .tarefas].enumerated() { m.tela = .inicio; try await clicar(w, 120, alta ? 167 + 50 * Double(i) : 160 + 32 * Double(i)); #expect(m.tela == t) }
        #expect(m.codigo.aberto == nil); await fechar(m, w)
    }
    @Test func listaDeProjetosNaoRepete() throws {
        let m = try modelo(canais: 0), a = try projeto(m, "b-loja"), b = try projeto(m, "a-site"), casa = m.casa, atalho = casa.appending(path: "atalho")
        try FileManager.default.createSymbolicLink(at: atalho, withDestinationURL: a)
        let todas = [a, b, atalho, URL(filePath: a.path + "/"), URL(filePath: a.path + "/../b-loja"), casa, URL(filePath: "/"), casa.appending(path: "nao-existe"), a.appending(path: "leia.txt")]
        #expect(ProjetoCodigo.juntar(todas.map { ProjetoCodigo(nome: $0.lastPathComponent, pasta: $0) }, casa: casa).map(\.pasta) == [b, a])
    }
    @Test func escolheProjetoComPesquisaEPaginas() async throws {
        let (m, _, w, h) = try await sala(abrir: false); defer { w.close() }
        for i in 0..<9 { _ = try projeto(m, "projeto-\(i)") }
        // As três conversas são da mesma pasta, que entra uma vez.
        m.canais = m.canais.map { var c = Canal(titulo: $0.titulo, agente: $0.agente, pasta: m.casa.appending(path: "Cerebro").path); c.fantasia = $0.fantasia; return c }
        await m.lerProjetosDoCodigo(); try await respirar()
        #expect(m.codigo.projetos.map(\.nome) == ["Cerebro", "loja"] + (0..<9).map { "projeto-\($0)" })
        // A página cabe inteira: nem corte embaixo, nem faixa vazia antes do rodapé.
        let r = try #require(rolagens(h).max { $0.frame.width < $1.frame.width }), sobra = r.contentView.bounds.height - (r.documentView?.frame.height ?? 0); #expect(sobra >= 0 && sobra < 3, "sobra de \(sobra)")
        try await clicar(w, 896, 632); try await clicar(w, 600, 255); #expect(m.codigo.aberto?.projeto.nome == "projeto-4")
        m.codigo.voltar(); try await respirar()
        let campo = try #require(campoDaSala(h)); w.makeFirstResponder(campo)
        let e = try await cursor(w); e.insertText("LOJ", replacementRange: e.selectedRange()); try await respirar(); try await clicar(w, 600, 255)
        #expect(m.codigo.aberto?.projeto.nome == "loja" && m.armazem.codigo().ultimo == m.codigo.aberto?.id)
        // O nome no alto abre a lista para ir direto a outro. O que estava aberto continua.
        let loja = try #require(m.codigo.aberto); let d = try await abrirArquivo(m, loja, "leia.txt")
        try await clicar(w, 410, 57); #expect(m.codigo.menu != nil && m.algoPorCima); let p = try #require(m.codigo.menu)
        try await clicar(w, p.x + 60, p.y + 76); #expect(m.codigo.menu == nil && m.codigo.aberto?.projeto.nome == "projeto-4")
        m.abrirProjeto(loja.projeto); #expect(m.codigo.aberto === loja && loja.documento === d)
        await fechar(m, w)
    }

    // MARK: arquivos

    @Test func abreEditaESalva() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        // A pasta abre um nível por vez, e a de pacotes não é lida sozinha.
        try await clicar(w, Onde.arvore, Onde.linha(1)); try await ate { e.linhas.count == 9 }; try await clicar(w, Onde.arvore, Onde.linha(1)); #expect(e.linhas.count == 6)
        try await clicar(w, Onde.arvore, Onde.linha(3)); try await ate { e.documento != nil }; try await respirar()
        let d = try #require(e.documento); #expect(d.lugar == "leia.txt" && texto(d) == "uma linha\n" && !d.sujo)
        #expect(try await !comando(w, "s") && ler(e, "leia.txt") == "uma linha\n")
        // Abrir já põe o cursor no arquivo.
        try await ate { w.firstResponder is NSText || w.firstResponder is CampoDeTexto }
        try await digitar(w, "ação "); #expect(d.sujo && m.codigo.semSalvar.count == 1 && ler(e, "leia.txt") == "uma linha\n")
        try await comando(w, "s"); try await ate { !d.sujo }; #expect(ler(e, "leia.txt") == texto(d) && texto(d).contains("ação "))
        // Desfazer tudo volta a ser o que está salvo só quando o texto é o mesmo.
        try await digitar(w, "x"); #expect(d.sujo); try await clicar(w, 900, 57); try await ate { !d.sujo }; #expect(ler(e, "leia.txt")?.contains("x") == true)
        // Nem conteúdo nem nome de arquivo vão para os ajustes.
        let json = try String(contentsOf: m.armazem.raiz.appending(path: "codigo.json"), encoding: .utf8); #expect(!json.contains("leia") && !json.contains("ação") && json.contains("loja"))
        await fechar(m, w)
    }
    /// O texto colado segue as quebras de linha do arquivo, e a aba não fica "não salva" para sempre.
    @Test func salvarMantemAsQuebrasDoArquivo() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        try gravar(e, "windows.txt", "um\r\ndois\r\n"); let d = try await abrirArquivo(m, e, "windows.txt"); #expect(texto(d) == "um\ndois\n"); try await ate { w.firstResponder is NSTextView }
        let campo = try await cursor(w); campo.insertText("a\r\nb", replacementRange: NSRange(location: 0, length: 0)); #expect(d.sujo)
        await m.salvar(d, em: e); #expect(!d.sujo && m.aviso == nil && ler(e, "windows.txt") == "a\r\nbum\r\ndois\r\n" && texto(d) == "a\nbum\ndois\n"); await fechar(m, w)
    }
    @Test func arquivoLimpoRecarregaSozinho() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        let d = try await abrirArquivo(m, e, "leia.txt")
        try gravar(e, "leia.txt", "o Claude mudou\n"); try gravar(e, "novo.txt", "x"); try await ate { texto(d) == "o Claude mudou\n" }
        #expect(!d.sujo && d.conflito == nil); try await ate { e.linhas.contains { $0.id.hasSuffix("/novo.txt") } }
        // ⌘Z traz de volta o que havia.
        #expect(try await { w.firstResponder?.tryToPerform(Selector(("undo:")), with: nil); try await respirar(); return texto(d) == "uma linha\n" && d.sujo }())
        await fechar(m, w)
    }
    @Test(arguments: [true, false]) func conflitoTemDuasSaidas(_ disco: Bool) async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        let d = try await abrirArquivo(m, e, "leia.txt"); try await digitar(w, "minha "); let minha = texto(d)
        try gravar(e, "leia.txt", "a do disco\n"); try await ate { d.conflito != nil }; try await respirar()
        // Com o conflito à mostra, ⌘S não passa por cima de ninguém.
        try await comando(w, "s"); #expect(ler(e, "leia.txt") == "a do disco\n" && texto(d) == minha); try foto(h, "codigo-conflito")
        try await clicar(w, disco ? 588 : 747, 210); try await ate { d.conflito == nil && !d.sujo }
        #expect(texto(d) == (disco ? "a do disco\n" : minha) && ler(e, "leia.txt") == texto(d)); await fechar(m, w)
    }
    @Test func arquivoApagadoDeForaPodeVoltar() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        let u = e.pasta.appending(path: "leia.txt"), d = try await abrirArquivo(m, e, "leia.txt"); try await digitar(w, "minha "); let minha = texto(d)
        _ = chmod(u.path, 0o600); try await respirar(1300); try FileManager.default.removeItem(at: u); try await ate { d.conflito == .sumiu }; try await respirar(); try foto(h, "codigo-apagado")
        // Outro programa cria um arquivo com o mesmo nome antes do clique: vira conflito, e nada se perde.
        try gravar(e, "leia.txt", "de outro\n"); await m.salvar(d, em: e); #expect(ler(e, "leia.txt") == "de outro\n" && texto(d) == minha && d.conflito != nil && d.conflito != .sumiu)
        try FileManager.default.removeItem(at: u); try await ate { d.conflito == .sumiu }; try await respirar()
        try await clicar(w, 584, 208); try await ate { d.conflito == nil }; #expect(ler(e, "leia.txt") == minha && !d.sujo && (Assinatura(u)?.modo ?? 0) & 0o777 == 0o600)
        try FileManager.default.removeItem(at: u); try await ate { d.conflito == .sumiu }; try await respirar(); try await clicar(w, 698, 208); #expect(e.documentos.isEmpty && m.pergunta == nil && !FileManager.default.fileExists(atPath: u.path))
        await fechar(m, w)
    }
    /// O "Fechar" da faixa não joga fora o que ainda não foi salvo, e a aba de um arquivo apagado não some calada.
    @Test func fecharNaFaixaNaoPerdeTexto() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        let u = e.pasta.appending(path: "leia.txt"), d = try await abrirArquivo(m, e, "leia.txt")
        // Já salvo e apagado de fora: a aba é a última cópia, e ⌘W pergunta.
        try FileManager.default.removeItem(at: u); try await ate { d.conflito == .sumiu }; #expect(!d.sujo && m.motivosDeFechar.contains { $0.contains("única cópia") })
        m.fecharAbaAberta(); #expect(m.pergunta?.texto.contains("única cópia") == true && e.documentos.count == 1); m.fecharPergunta(); try await respirar(); try await ate { w.firstResponder is NSTextView }
        try await digitar(w, "minha "); let minha = texto(d); #expect(d.sujo && minha.hasPrefix("minha "))
        try await clicar(w, 698, 208); #expect(m.pergunta?.titulo == "Salvar antes de fechar?" && e.documentos.count == 1 && texto(d) == minha)
        m.fecharPergunta(); try await respirar(); try await clicar(w, 698, 208); m.pergunta?.fazer(); m.fecharPergunta(); try await ate { e.documentos.isEmpty }; #expect(ler(e, "leia.txt") == minha)
        // O que ficou no disco não é texto: não há como salvar por cima, e a pergunta diz que se perde.
        let b = try await abrirArquivo(m, e, "leia.txt"); try await digitar(w, "nova "); try Data([0, 1, 2, 0, 255]).write(to: u); try await ate { if case .naoAbre = b.conflito { true } else { false } }
        m.fecharAbaAberta(); #expect(m.pergunta?.perigo == true && m.pergunta?.outra == nil && m.pergunta?.texto.contains("se perde") == true && e.documentos.count == 1); m.fecharPergunta(); #expect(e.documentos.count == 1)
        m.fecharAbaAberta(); m.pergunta?.fazer(); m.fecharPergunta(); #expect(e.documentos.isEmpty); await fechar(m, w)
    }
    /// Um projeto com texto não salvo ou terminal aberto continua na lista quando a pasta muda de nome.
    @Test func projetoAbertoNaoSomeDaLista() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        await m.lerProjetosDoCodigo(); let antes = m.codigo.lista; #expect(antes.contains { $0.id == e.id } && antes == m.codigo.projetos)
        _ = try await abrirArquivo(m, e, "leia.txt"); try await digitar(w, "x")
        try FileManager.default.moveItem(at: e.pasta, to: e.pasta.deletingLastPathComponent().appending(path: "outro-nome")); m.codigo.voltar(); await m.lerProjetosDoCodigo()
        #expect(!m.codigo.projetos.contains { $0.id == e.id } && m.codigo.lista.first?.id == e.id && m.codigo.lista.count == m.codigo.projetos.count + 1)
        for d in e.documentos { e.tirar(d) }; #expect(m.codigo.lista == m.codigo.projetos); await fechar(m, w)
    }
    /// Depois de qualquer janelinha, quem estava escrevendo continua escrevendo.
    @Test func tecladoVoltaDepoisDaJanelinha() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        let d = try await abrirArquivo(m, e, "leia.txt"); try await digitar(w, "a"); m.fecharAbaAberta(); try await ate { m.pergunta != nil && w.firstResponder === w }
        m.fecharPergunta(); try await ate { w.firstResponder === d.caixa?.campo }; try await digitar(w, "b"); #expect(texto(d).hasPrefix("ab"))
        m.alternarTerminal(e); let t = try #require(e.terminalAtual); try await ate { w.firstResponder === t.tela }
        m.link = URL(string: "https://exemplo.com/"); try await ate { w.firstResponder === w }; m.fecharPergunta(); try await ate { w.firstResponder === t.tela }
        // Quem escolheu outro lugar enquanto isso fica com o teclado.
        m.configuracoes = true; try await ate { w.firstResponder === w }; d.caixa?.focar(); m.configuracoes = false; try await respirar(); #expect(w.firstResponder !== t.tela)
        await fechar(m, w)
    }
    /// O nome do programa só é olhado uma vez por segundo, mas fechar pergunta na hora.
    @Test func fecharTerminalLogoDepoisDoEnter() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        m.alternarTerminal(e); let t = try #require(e.terminalAtual); try await ate { w.firstResponder === t.tela }; try await respirar(500)
        try await digitar(w, "sleep 300\r"); try await ate { t.naFrente == "sleep" }; m.fecharTerminal(t, de: e); #expect(m.pergunta?.texto.contains("sleep") == true && e.terminais.count == 1 && !m.motivosDeFechar.isEmpty)
        m.pergunta?.fazer(); m.fecharPergunta(); await fechar(m, w)
    }
    @Test func arquivoSoltoNoCodigoNaoViraTexto() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        let c = try #require(try await abrirArquivo(m, e, "leia.txt").caixa?.campo), p = NSPasteboard(name: .init("trupe-solto-\(UUID())")); defer { p.releaseGlobally() }
        p.clearContents(); p.writeObjects([e.pasta.appending(path: "README.md") as NSURL]); #expect(CampoCodigo.temArquivo(p) && c.acceptableDragTypes == [.string] && !c.registeredDraggedTypes.contains(.fileURL))
        p.clearContents(); p.setString("texto", forType: .string); #expect(!CampoCodigo.temArquivo(p)); await fechar(m, w)
    }
    /// Cada destino aparece uma vez só na pergunta.
    @Test func destinosAparecemUmaVez() throws {
        let m = try modelo(canais: 0)
        func altura(_ n: Int) -> CGFloat { NSHostingView(rootView: PerguntaView(p: Pergunta(titulo: "Oi?", texto: "Um texto.", destinos: (0..<n).map { ("Item \($0)", "Lixeira") }, acao: "Sim")).environment(m).frame(width: 700)).fittingSize.height }
        let linha = altura(3) - altura(2); #expect(linha > 20 && linha < 50, "\(linha)")
    }
    /// Sem a pasta não há onde gravar: a tela avisa e o texto continua na aba.
    @Test func pastaApagadaAvisaEGuardaOTexto() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        let d = try await abrirArquivo(m, e, "src/soma.ts"); try await digitar(w, "minha "); let minha = texto(d)
        try FileManager.default.removeItem(at: e.pasta.appending(path: "src")); try await ate { d.conflito == .sumiu }
        await m.salvar(d, em: e); #expect(m.aviso?.contains("a pasta dele também foi apagada") == true && texto(d) == minha && d.sujo && e.documentos.count == 1); m.aviso = nil
        #expect(!FileManager.default.fileExists(atPath: e.pasta.appending(path: "src").path)); await fechar(m, w)
    }
    @Test func arquivoDeSenhaPerguntaAntes() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        try await clicar(w, Onde.arvore, Onde.linha(2)); #expect(m.pergunta?.texto.contains("“.env” costuma guardar as senhas") == true && e.documentos.isEmpty); try foto(h, "codigo-senha")
        try await responder(w, h, false); #expect(e.documentos.isEmpty && m.pergunta == nil)
        try await clicar(w, Onde.arvore, Onde.linha(2)); try await responder(w, h, true); try await ate { e.documento?.nome == ".env" }
        // A busca nunca mostra o que está num arquivo desses.
        e.termo = "inventada"; try await ate { !e.procurando }; #expect(e.achados.isEmpty)
        await fechar(m, w)
    }
    /// Um atalho inofensivo que passa a levar a um arquivo de senha: aberto antes ou depois da troca, a senha não aparece sem o clique.
    @Test func atalhoTrocadoNaoMostraASenha() async throws {
        let (m, aberto, w, _) = try await sala(), e = try #require(aberto); try gravar(e, ".env", "CHAVE=segredo-do-teste\n"); let u = e.pasta.appending(path: "notas.txt")
        try FileManager.default.createSymbolicLink(at: u, withDestinationURL: e.pasta.appending(path: "leia.txt")); let d = try await abrirArquivo(m, e, "notas.txt"); #expect(d.caixa != nil)
        try FileManager.default.removeItem(at: u); try FileManager.default.createSymbolicLink(at: u, withDestinationURL: e.pasta.appending(path: ".env"))
        func escondido(_ d: Documento) -> Bool { if case .cartao(let t) = d.conteudo { t.contains("guardar senhas") } else { false } }
        // Salvar antes da próxima olhada no disco também não mostra nem troca o arquivo de senha.
        await #expect(throws: (any Error).self) { try await d.salvar(dentroDe: e.pasta) }; #expect(d.conflito == nil && ler(e, ".env") == "CHAVE=segredo-do-teste\n")
        await e.olharDisco(); #expect(escondido(d) && d.caixa == nil); e.tirar(d)
        m.abrirArquivo(u, em: e); try await ate { e.documento?.arquivo == u }; let de = try #require(e.documento); #expect(escondido(de)); e.tirar(de)
        // Com o clique, abre e continua aberto.
        m.abrirArquivo(u, em: e, sensivel: "Costuma guardar senhas."); m.pergunta?.fazer(); m.fecharPergunta(); try await ate { e.documento?.caixa != nil }; let c = try #require(e.documento)
        try gravar(e, ".env", "CHAVE=outro\n"); await e.olharDisco(); #expect(texto(c) == "CHAVE=outro\n"); await fechar(m, w)
    }
    @Test func grandeBinarioEImagem() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        try Data(repeating: 97, count: ArquivoTexto.limite + 1).write(to: e.pasta.appending(path: "grande.txt")); try Data([0, 1, 2, 0]).write(to: e.pasta.appending(path: "dado.bin"))
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try r.representation(using: .png, properties: [:])!.write(to: e.pasta.appending(path: "figura.png"))
        for (n, t) in [("grande.txt", ErroArquivo.grande), ("dado.bin", .binario)] {
            let d = try await abrirArquivo(m, e, n); if case .cartao(let motivo) = d.conteudo { #expect(motivo == t.localizedDescription) } else { Issue.record("\(n) deveria ser um cartão") }; try foto(h, "codigo-\(n)")
        }
        let d = try await abrirArquivo(m, e, "figura.png"); if case .imagem = d.conteudo {} else { Issue.record("deveria ser imagem") }; try foto(h, "codigo-figura")
        try gravar(e, "tela.tsx", "x"); let tsx = try await abrirArquivo(m, e, "tela.tsx"); #expect(tsx.nomeDaLinguagem == "TypeScript"); e.tirar(tsx)
        m.abrirArquivo(e.pasta.appending(path: "sumiu.txt"), em: e); try await ate { m.aviso != nil }; #expect(e.documentos.count == 3); await fechar(m, w)
    }

    // MARK: fechar

    @Test func fecharAbaSujaPergunta() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        let limpa = try await abrirArquivo(m, e, "README.md"), d = try await abrirArquivo(m, e, "leia.txt"); try await digitar(w, "minha "); let minha = texto(d)
        m.fecharAbaAberta(); try await respirar(); #expect(m.pergunta?.outra?.nome == "Fechar sem salvar" && e.documentos.count == 2); try foto(h, "codigo-fechar-aba")
        // Cancelar, no botão ou no Esc, deixa tudo como está.
        try await clicar(w, 362, 380); #expect(m.pergunta == nil && e.documentos.count == 2 && d.sujo)
        try await clicar(w, 945, 107); #expect(m.pergunta != nil); try await atalho(w, "\u{1b}", 53); #expect(m.pergunta == nil && e.documentos.count == 2)
        m.fecharAbaAberta(); try await respirar(); try await responder(w, h, true); try await ate { e.documentos.count == 1 }; #expect(ler(e, "leia.txt") == minha && e.documento === limpa)
        let de = try await abrirArquivo(m, e, "leia.txt"); try await digitar(w, "outra "); #expect(de.sujo); m.fecharAbaAberta(); try await respirar(); try await clicar(w, 496, 380)
        #expect(e.documentos.count == 1 && ler(e, "leia.txt") == minha)
        // Limpa, fecha direto. Sem aba, ⌘W não fecha mais nada aqui.
        #expect(m.temAba); m.fecharAbaAberta(); #expect(e.documentos.isEmpty && m.pergunta == nil && !m.temAba && m.noProjeto); m.codigo.voltar(); #expect(!m.noProjeto)
        await fechar(m, w)
    }
    @Test func fecharOAppComArquivoNaoSalvoPergunta() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        let delegado = Delegado(), antes = Delegado.modelo; Delegado.modelo = m; defer { Delegado.modelo = antes }
        let d = try await abrirArquivo(m, e, "leia.txt"); #expect(m.motivosDeFechar.isEmpty && delegado.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
        try await digitar(w, "minha "); m.tela = .inicio
        #expect(!m.haTrabalho && !delegado.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
        #expect(delegado.applicationShouldTerminate(NSApplication.shared) == .terminateCancel && m.perguntaAberta?.perigo == true && m.perguntaAberta?.texto.contains("“leia.txt”") == true); m.fecharPergunta()
        // Sair da conta não depende disso.
        m.pedirSaida(); #expect(m.confirmarSaida && m.aviso == nil); m.confirmarSaida = false
        await m.salvar(d, em: e); #expect(m.motivosDeFechar.isEmpty); await fechar(m, w)
    }

    // MARK: terminal

    @Test func terminalContinuaAoTrocarDeTela() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        #expect(e.terminais.isEmpty); try await comando(w, "j"); let t = try #require(e.terminalAtual); try await respirar(500)
        try await digitar(w, "x=7\r"); m.tela = .inicio; try await respirar(); m.tela = .codigo; try await respirar()
        m.codigo.voltar(); try await respirar(); m.abrirProjeto(e.projeto); try await respirar(500); #expect(e.terminalAtual === t && t.codigo == nil)
        t.focar(); try await digitar(w, "echo $x > valor\r"); try await ate { ler(e, "valor") == "7\n" }; try foto(h, "codigo-terminal")
        // Sair da conta do Claude fecha as conversas, e não os terminais.
        await m.fecharTudo(); try await digitar(w, "echo $x$x > valor\r"); try await ate { ler(e, "valor") == "77\n" }
        // ⌘T abre outro, ⌘J esconde sem fechar e ⌘W, com o cursor nele, fecha só o terminal.
        try await comando(w, "t"); #expect(e.terminais.count == 2 && e.terminalAtual !== t); try await comando(w, "j"); #expect(!e.mostraTerminal && e.terminais.count == 2); try await comando(w, "j"); #expect(e.mostraTerminal)
        m.fecharAbaAberta(); #expect(e.terminais.count == 1 && e.terminalAtual === t && e.mostraTerminal)
        // O shell que terminou avisa e dá lugar a outro.
        try await respirar(); try await digitar(w, "exit\r"); try await ate { t.codigo != nil }; try await respirar(); try foto(h, "codigo-terminou"); await fechar(m, w)
    }
    @Test func programaRodandoPerguntaAntesDeFechar() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        let delegado = Delegado(), antes = Delegado.modelo; Delegado.modelo = m; defer { Delegado.modelo = antes }
        m.alternarTerminal(e); let t = try #require(e.terminalAtual); try await respirar(500); #expect(m.motivosDeFechar.isEmpty)
        try await digitar(w, "sleep 300\r"); try await ate { t.rodando == "sleep" }
        #expect(delegado.applicationShouldTerminate(NSApplication.shared) == .terminateCancel && m.perguntaAberta?.texto.contains("“sleep”") == true); m.fecharPergunta()
        m.fecharTerminal(t, de: e); try await respirar(); #expect(m.pergunta?.perigo == true && e.terminais.count == 1); try foto(h, "codigo-fechar-terminal")
        try await responder(w, h, false); #expect(e.terminais.count == 1 && t.codigo == nil)
        m.fecharTerminal(t, de: e); try await respirar(); try await responder(w, h, true); #expect(e.terminais.isEmpty && !e.mostraTerminal); try await ate { t.codigo != nil }
        // Fechar o app espera os terminais acabarem.
        m.alternarTerminal(e); let outro = try #require(e.terminalAtual); await m.encerrar(); try await ate { outro.codigo != nil }; m.novoTerminal(em: e); #expect(e.terminais.count == 1)
        w.close()
    }
    /// Com qualquer janelinha por cima, o Enter rodaria um comando que a pessoa não vê.
    @Test func tecladoNaoAtravessaAsJanelinhas() async throws {
        let (m, sala, w, _) = try await sala(); let e = try #require(sala); defer { w.close() }
        let d = try await abrirArquivo(m, e, "leia.txt"), antes = texto(d); m.alternarTerminal(e); let t = try #require(e.terminalAtual); try await respirar(500)
        let janelinhas: [(String, () -> Void, () -> Void)] = [
            ("pergunta", { m.pergunta = Pergunta(titulo: "Oi?", texto: "", acao: "Sim", perigo: true) }, { m.pergunta = nil }), ("aviso", { m.aviso = "Oi" }, { m.aviso = nil }),
            ("menu", { m.menuCanal = MenuCanal(id: m.canais[0].id, ponto: CGPoint(x: 300, y: 200)) }, { m.menuCanal = nil }), ("projetos", { m.codigo.menu = CGPoint(x: 380, y: 80) }, { m.codigo.menu = nil }),
            ("configuracoes", { m.configuracoes = true }, { m.configuracoes = false }), ("novo canal", { m.novoCanal = true }, { m.novoCanal = false }), ("senha", { m.formularioAcesso = .novo }, { m.formularioAcesso = nil }),
        ]
        for (nome, abrir, fechar) in janelinhas {
            for noTerminal in [true, false] {
                if noTerminal { t.focar() } else { d.caixa?.focar() }
                abrir(); try await respirar(250); try await digitar(w, "touch vazou"); if m.aviso == nil { try await digitar(w, "\r") }
                #expect(!FileManager.default.fileExists(atPath: e.pasta.appending(path: "vazou").path) && texto(d) == antes, "\(nome)"); fechar(); try await respirar(150)
            }
        }
        // Um arquivo que termina de abrir com a janelinha na tela não puxa o cursor para trás dela.
        m.configuracoes = true; m.abrirArquivo(e.pasta.appending(path: "README.md"), em: e); try await respirar(400); let novo = try #require(e.documento); try await digitar(w, "abc"); #expect(!novo.sujo && novo.nome == "README.md"); m.configuracoes = false
        // Sem nada por cima, o terminal recebe, e o Esc é só dele.
        try await respirar(200); #expect(try await !comando(w, "\u{1b}", sem: true)); t.focar(); try await digitar(w, "touch chegou\r"); try await ate { FileManager.default.fileExists(atPath: e.pasta.appending(path: "chegou").path) }
        await fechar(m, w)
    }
    @Test func divisoriaMudaAAlturaDoTerminal() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        m.alternarTerminal(e); try await respirar(500); let alto = h.bounds.height, y = alto - m.codigo.ajustes.alturaTerminal - 1
        func mouse(_ t: NSEvent.EventType, _ y: Double) async throws {
            w.sendEvent(try #require(NSEvent.mouseEvent(with: t, location: NSPoint(x: 600, y: alto - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))); try await respirar(50)
        }
        try await mouse(.leftMouseDown, y); for d in [10.0, 30, 60] { try await mouse(.leftMouseDragged, y - d) }; try await mouse(.leftMouseUp, y - 60); try await respirar()
        #expect(abs(m.codigo.ajustes.alturaTerminal - 300) < 3 && m.armazem.codigo().alturaTerminal == m.codigo.ajustes.alturaTerminal); try foto(h, "codigo-divisoria"); await fechar(m, w)
    }

    /// Arquivos e Buscar não levam a linha laranja em cima; as abas dos arquivos abertos levam.
    @Test func arquivosEBuscarSemLinhaLaranja() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        func laranjas(_ xs: Range<Int>) throws -> Int {
            let r = try imagem(h), k = r.pixelsWide / 960
            return xs.reduce(0) { n, x in n + (86 * k..<126 * k).filter { y in r.colorAt(x: x * k, y: y)?.usingColorSpace(.sRGB).map { $0.redComponent > 0.6 && $0.blueComponent < 0.45 && $0.greenComponent < 0.55 } == true }.count }
        }
        m.abrirArquivo(e.pasta.appending(path: "README.md"), em: e); try await ate { e.documento != nil }; try await respirar(400)
        for l in EspacoProjeto.Lado.allCases { e.lado = l; try await respirar(400); #expect(try laranjas(274..<492) == 0, "\(l.rawValue)"); #expect(try laranjas(500..<950) > 400) }
        await fechar(m, w)
    }

    // MARK: buscas

    @Test func buscaNoProjetoLevaALinha() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        try await comando(w, "F", .shift); #expect(e.lado == .buscar && w.firstResponder is NSTextView); try await digitar(w, "total"); #expect(e.procurando); try await ate { !e.procurando }; try await respirar()
        #expect(e.achados.map(\.id) == ["src/index.ts:3", "src/index.ts:4", "README.md:3"]); try foto(h, "codigo-busca")
        try await clicar(w, Onde.arvore, 268); try await ate { e.documento?.lugar == "src/index.ts" }; try await respirar(400)
        // O cursor foi para a linha do resultado.
        try await digitar(w, "@"); let d = try #require(e.documento); #expect(texto(d).components(separatedBy: "\n")[3].hasPrefix("@export")); e.tirar(d)
        // Limpar o campo cancela a busca que estava andando.
        e.termo = "loja"; e.termo = ""; try await respirar(700); #expect(e.achados.isEmpty && !e.procurando); await fechar(m, w)
    }
    @Test func procuraNoArquivoComEnterEEsc() async throws {
        let (m, sala, w, h) = try await sala(); let e = try #require(sala); defer { w.close() }
        try await comando(w, "f"); #expect(!e.procurarAberto && e.lado == .arquivos); try gravar(e, "tres.txt", "um dois um\ntrês Um\n"); let d = try await abrirArquivo(m, e, "tres.txt")
        try await comando(w, "f"); try await digitar(w, "um"); #expect(e.ocorrencia == (1, 3) && w.firstResponder is NSText); try foto(h, "codigo-procurar")
        try await digitar(w, "\r"); #expect(e.ocorrencia == (2, 3)); e.procurar(-1); #expect(e.ocorrencia == (1, 3)); e.procurar(-1); #expect(e.ocorrencia == (3, 3) && !d.sujo)
        try await digitar(w, "\u{1b}"); #expect(!e.procurarAberto && !d.sujo); await fechar(m, w)
    }
}
