import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// A conversa ao lado de um vídeo em andamento, que recebe dezenas de passos.
extension RolagemTestes {
    private func peca(_ itens: [ItemConversa], _ l: Double = 1200, _ a: Double = 760) async throws -> (ModeloPainel, EstadoCanal, NSWindow, NSView) {
        let m = try modelo(canais: 1); m.logado = true; m.abertura = false
        let pasta = m.casa.appending(path: "Movies/Trupe/festa"); try FileManager.default.createDirectory(at: pasta.appending(path: "pronto"), withIntermediateDirectories: true)
        var c = Canal(titulo: "Festa da rua", agente: Videos.agente, pasta: pasta.path); c.video = PedidoVideo(referencia: "", arquivo: "", tipo: .video); c.fantasia = Fantasia.diretor.rawValue; m.canais.append(c)
        let e = m.estado(c.id); e.itens = itens; e.trabalhando = true; m.tela = .canal(c.id)
        // Sem medida fixa: a janela muda de tamanho num dos testes.
        let (w, _) = try await janela(Color.clear, l, a), h = NSHostingView(rootView: Raiz().environment(m).preferredColorScheme(Self.temaDaRodada)); w.contentView = h; w.setContentSize(NSSize(width: l, height: a))
        try await Task.sleep(for: .milliseconds(600)); return (m, e, w, h)
    }
    /// A rolagem mais à direita é a da conversa.
    private func lado(_ h: NSView) throws -> NSScrollView { try #require(rolagens(h).max { h.convert($0.bounds, from: $0).minX < h.convert($1.bounds, from: $1).minX }) }
    private func ateOFim(_ h: NSView) throws -> Double { let s = try lado(h); return Double((s.documentView?.frame.height ?? 0) - s.contentView.bounds.maxY) }
    /// Com o Mac ocupado, a janela demora a se acertar. O que não pode é ficar longe do fim.
    private func chegaAoFim(_ h: NSView) async throws -> Bool { for _ in 0..<30 { if try ateOFim(h) < 3 { return true }; try await respirar(100) }; print("LONGE", try ateOFim(h)); return false }
    private func respirar(_ ms: Int = 250) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    private func passo(_ e: EstadoCanal, _ n: Int) { e.itens.append(ItemConversa(.ferramenta, "Bash", detalhe: "Passo \(n)", passo: "n\(n)")) }
    private func rodar(_ h: NSView, _ px: Int32) throws { try lado(h).scrollWheel(with: try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: px, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))) }
    /// Com o Mac ocupado, uma volta da roda pode se perder antes de o macOS mexer na tela: insiste até subir `vezes` voltas ou chegar ao alto.
    private func subir(_ h: NSView, _ vezes: Int = 3) async throws {
        let s = try lado(h), alvo = max(s.contentView.bounds.minY - Double(vezes) * 300, 0)
        for _ in 0..<vezes + 20 where s.contentView.bounds.minY > alvo + 1 { try rodar(h, 300); try await respirar(80) }
        try await respirar()
    }

    /// Com mais de 60 passos, o pedido da pessoa saía da lista no meio da geração.
    @Test func muitosPassosNaoTiramOPedidoDaConversa() async throws {
        let (m, e, w, h) = try await peca([ItemConversa(.pessoa, "Faça um vídeo da festa da rua.")] + Self.conversaVariada(40).filter { $0.tipo != .pessoa }); defer { w.close() }
        var alto = try lado(h).documentView?.frame.height ?? 0
        for n in 0..<90 { passo(e, n); if n % 15 == 14 { try await respirar(); let agora = try lado(h).documentView?.frame.height ?? 0; #expect(agora > alto + 15 * 20, "perdeu mensagens no passo \(n)"); #expect(try ateOFim(h) < 3); alto = agora } }
        try foto(h, "video-muitos-passos"); await m.fecharTudo()
    }
    /// Ao voltar para a peça, o último pedido está entre as mensagens à mostra, mesmo longe do fim. Uma conversa enorme continua abrindo só no final.
    @Test func abreComOUltimoPedido() {
        let p = ItemConversa(.pessoa, "oi"), c = ItemConversa(.ferramenta, "Bash")
        func n(_ l: [ItemConversa]) -> Int { ConversaCorpo.comeco(l) }
        #expect(n([]) == 0 && n([p]) == 0 && n([p] + Array(repeating: c, count: 120)) == 0)
        #expect(n(Array(repeating: c, count: 30) + [p] + Array(repeating: c, count: 120)) == 30)
        #expect(n([p] + Array(repeating: c, count: 5000)) == 4941 && n(Array(repeating: p, count: 5000)) == 4940)
    }
    @Test(.telaAcesa) func quemSobeParaLerNaoETiradoDoLugar() async throws {
        let (m, e, w, h) = try await peca(Self.conversaVariada(50)); defer { w.close() }
        #expect(try await chegaAoFim(h)); try await subir(h); let onde = try lado(h).contentView.bounds.minY; #expect(try ateOFim(h) > 300)
        for n in 0..<8 { passo(e, n); try await respirar(60) }
        let t = "## Roteiro\n" + String(repeating: "- **Cena:** a rua enfeitada, com a banda no fundo.\n", count: 12); for k in stride(from: 40, to: t.count, by: 120) { e.parcial = String(t.prefix(k)); try await respirar(60) }
        e.parcial = ""; e.itens.append(ItemConversa(.claude, t)); try await respirar()
        #expect(abs(try lado(h).contentView.bounds.minY - onde) < 2, "a leitura saiu do lugar"); try foto(h, "video-lendo")
        // O botão leva ao fim, e a conversa volta a acompanhar.
        let f = h.convert(try lado(h).bounds, from: try lado(h)); try await clicar(w, f.midX, (h.isFlipped ? f.maxY : h.bounds.height - f.minY) - 28); try await respirar(400); #expect(try ateOFim(h) < 3)
        passo(e, 50); try await respirar(); #expect(try ateOFim(h) < 3); try foto(h, "video-no-fim"); await m.fecharTudo()
    }
    /// Quem volta ao fim rolando também passa a acompanhar.
    @Test(.telaAcesa) func voltarAoFimAcompanhaDeNovo() async throws {
        let (m, e, w, h) = try await peca(Self.conversaVariada(50)); defer { w.close() }
        try await subir(h, 2); passo(e, 0); try await respirar(); #expect(try ateOFim(h) > 200)
        let s = try lado(h); for _ in 0..<5 { s.scrollWheel(with: try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -400, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))); try await respirar(80) }
        try await respirar(); #expect(try ateOFim(h) < 3); for n in 1..<6 { passo(e, n); try await respirar(80) }; try await respirar(); #expect(try ateOFim(h) < 3); await m.fecharTudo()
    }
    /// Mudar o tamanho da janela quebra as linhas em outro lugar: o fim continua à vista.
    @Test func janelaQueMudaDeTamanhoFicaNoFim() async throws {
        let (m, _, w, h) = try await peca(Self.conversaVariada(50)); defer { w.close() }
        for l in [980.0, 1500, 1020, 1300] { w.setContentSize(NSSize(width: l, height: l * 0.62)); try await respirar(400); #expect(try ateOFim(h) < 3, "longe do fim com \(Int(l))") }
        await m.fecharTudo()
    }
    /// O botão traz as de antes sem tirar da tela a mensagem que estava no alto, e as novas que chegam não mexem na leitura.
    @Test(.telaAcesa) func mostrarAnterioresMantemOLugar() async throws {
        let (m, e, w, h) = try await peca((0..<150).map { ItemConversa(.claude, "Mensagem \($0)") }); defer { w.close() }
        let s = try lado(h), antes = s.documentView?.frame.height ?? 0; for _ in 0..<30 { try await subir(h, 1); if s.contentView.bounds.minY < 1 { break } }; #expect(s.contentView.bounds.minY < 1)
        let f = h.convert(s.bounds, from: s); try await clicar(w, f.midX, (h.isFlipped ? f.minY : h.bounds.height - f.maxY) + 32); try await respirar(500)
        let depois = s.documentView?.frame.height ?? 0, onde = s.contentView.bounds.minY; #expect(depois > antes * 1.8 && onde > 1000 && abs(onde - (depois - antes)) < 80, "\(antes) \(depois) \(onde)")
        for n in 0..<5 { passo(e, n); try await respirar(60) }; try await respirar(); #expect(abs(s.contentView.bounds.minY - onde) < 2); try foto(h, "video-anteriores"); await m.fecharTudo()
    }
    /// Subindo devagar enquanto a resposta chega: cada pedaço de texto trazia a conversa de volta ao fim antes de ela se afastar.
    @Test(.telaAcesa) func subirDevagarNaoETrazidoDeVolta() async throws {
        let (m, e, w, h) = try await peca(Self.conversaVariada(50)); defer { w.close() }
        #expect(try await chegaAoFim(h)); e.parcial = "Começo."; try await respirar(); let antes = try lado(h).contentView.bounds.minY
        for _ in 0..<30 { try rodar(h, 12); e.parcial += " Mais um pedaço."; try await respirar(30) }
        try await respirar(500); let onde = try lado(h).contentView.bounds.minY, falta = try ateOFim(h); #expect(onde < antes - 60 && falta > 60, "\(antes) \(onde) \(falta)"); await m.fecharTudo()
    }
    /// Mandou logo depois de subir: a mensagem aparece, mesmo com a rolagem ainda em movimento.
    @Test(.telaAcesa) func enviarLevaAoFim() async throws {
        let (m, e, w, h) = try await peca(Self.conversaVariada(50)); defer { w.close() }
        #expect(try await chegaAoFim(h)); try await subir(h); #expect(try ateOFim(h) > 300); e.rascunho = "Mais uma coisa"; e.trabalhando = false; try await respirar(); let n = e.itens.count
        try rodar(h, 300); try await respirar(20); try await clicar(w, h.bounds.width - 63, h.bounds.height - 46); try await respirar(); #expect(e.itens.count > n && e.itens[n].texto == "Mais uma coisa"); #expect(try await chegaAoFim(h)); await m.fecharTudo()
    }
    /// O preço de não cortar: com 400 mensagens à mostra, cada pedaço novo de texto ainda chega rápido.
    @Test func quatrocentasMensagensNaoTravam() async throws {
        let (m, e, w, h) = try await peca([ItemConversa(.pessoa, "Comece.")]); defer { w.close() }
        for (i, x) in Self.conversaVariada(390).enumerated() { e.itens.append(x); if i % 60 == 0 { try await respirar(30) } }; try await respirar(600)
        var t: [Double] = []; for k in 1...10 { let c = ContinuousClock.now; e.parcial = String(repeating: "Mais uma frase da resposta. ", count: k); await Task.yield(); h.layoutSubtreeIfNeeded(); t.append(Double((ContinuousClock.now - c).components.attoseconds) / 1e15); try await respirar(60) }
        let meio = t.sorted()[5]; print("PREÇO", Int(meio), "ms, pior", Int(t.max() ?? 0), "altura", Int(try lado(h).documentView?.frame.height ?? 0)); #expect(meio < 120)
        // Passou de 400: fica só o final, sem a pessoa sair do fim.
        let alto = try lado(h).documentView?.frame.height ?? 0; for n in 0..<12 { passo(e, n) }; try await respirar(600); let agora = try lado(h).documentView?.frame.height ?? 0
        #expect(agora < alto / 2 && agora > 1000); #expect(try await chegaAoFim(h)); await m.fecharTudo()
    }
}
