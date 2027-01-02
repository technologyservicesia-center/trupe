import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Os pedidos de 29/12 para o Novo canal: criar um agente ali mesmo e mandar arquivos junto.
extension RolagemTestes {
    private func pausa(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    private func ate(_ c: () -> Bool) async throws { for _ in 0..<250 { if c() { return }; try await pausa(20) }; Issue.record("não aconteceu a tempo") }
    private func escrever(_ w: NSWindow, _ t: String) async throws { let e = try await cursor(w); e.selectAll(nil); e.insertText(t, replacementRange: e.selectedRange()); try await pausa() }
    private func arquivo(_ m: ModeloPainel, _ n: String) throws -> URL { let u = m.casa.appending(path: n).standardizedFileURL; try Data("conteúdo".utf8).write(to: u); return u }
    private func aberto(_ quebra: Bool = false) async throws -> (ModeloPainel, NSWindow, NSView) {
        let m = try modelo(canais: 1); m.logado = true; m.abertura = false
        for n in ["loja", "agenda-clinica"] { try FileManager.default.createDirectory(at: m.pastaProjetos.appending(path: n), withIntermediateDirectories: true) }
        if quebra { try Data().write(to: m.armazem.raiz.appending(path: "vazia/quebra-agente")) }
        for i in 0..<18 { try RascunhoAgente(nome: "agente-\(i)", descricao: "Use para \(i)", instrucoes: "x", podeEditar: false).salvar(em: m.pastaAgentes) }
        m.recarregar(); m.novoCanal = true; let (w, h) = try await janela(Raiz().environment(m), 1100, 700); return (m, w, h)
    }

    /// O botão fica à vista, o formulário já vem preenchido e o canal abre com o agente criado.
    @Test func criaOAgenteNoNovoCanal() async throws {
        let (m, w, h) = try await aberto(); defer { w.close() }
        try await escrever(w, "Criar um sistema de agenda"); try await clicar(w, 773, 652); try await pausa(1200); try foto(h, "novo-canal-quem")
        try await clicar(w, 773, 281); try await pausa(200); try foto(h, "novo-canal-agente-1"); try await pausa(1300); try foto(h, "novo-canal-agente-2")
        #expect(m.canais.count == 1)
        try await clicar(w, 780, 652); try await ate { m.canais.count == 2 }; let c = m.canais[0]; #expect(c.agente == "cuidador-da-agenda" && !m.novoCanal)
        let t = try String(contentsOf: m.pastaAgentes.appending(path: "cuidador-da-agenda.md"), encoding: .utf8); #expect(t.contains("Você cuida da agenda.") && !t.contains("tools:")); await m.fecharTudo()
    }
    /// Sem internet, vale o rascunho feito com o que a pessoa escreveu. O projeto escolhido vai para as instruções.
    @Test func semOClaudeOAgenteTambemNasce() async throws {
        let (m, w, h) = try await aberto(true); defer { w.close() }
        try await escrever(w, "Criar um sistema de agenda"); try await clicar(w, 773, 652); try await pausa(1200)
        try await clicar(w, 600, 607); #expect(m.menuAberto); try foto(h, "novo-canal-projeto"); try await clicar(w, 480, 561); #expect(!m.menuAberto)
        try await clicar(w, 773, 281); try await pausa(900); try foto(h, "novo-canal-agente-3"); try await clicar(w, 780, 652); try await ate { m.canais.count == 2 }
        let c = m.canais[0], n = try #require(c.agente), t = try String(contentsOf: m.pastaAgentes.appending(path: "\(n).md"), encoding: .utf8), p = URL(filePath: c.pasta).lastPathComponent
        #expect(["loja", "agenda-clinica"].contains(p) && n == p && t.contains("Criar um sistema de agenda") && t.contains("A pasta do projeto é \(p)")); await m.fecharTudo()
    }
    /// Os arquivos vão com a primeira mensagem, e a conversa guarda a cópia dela.
    @Test func arquivosVaoComAPrimeiraMensagem() async throws {
        let (m, w, h) = try await aberto(); defer { w.close() }
        func alvo(_ v: NSView) -> [AlvoDeArquivos.Alvo] { ((v as? AlvoDeArquivos.Alvo).map { [$0] } ?? []) + v.subviews.flatMap(alvo) }
        let p = NSPasteboard(name: .init("trupe-novo-\(UUID())")); defer { p.releaseGlobally() }
        let us = try (["contrato.pdf", "logo.png"] + (0..<8).map { "foto-\($0).jpg" }).map { try arquivo(m, $0) }; p.clearContents(); p.writeObjects(us.map { $0 as NSURL })
        let a = try #require(alvo(h).last { $0.pode }); #expect(a.largar(p)); try await pausa(); try foto(h, "novo-canal-anexos")
        try await escrever(w, "Leia"); try await clicar(w, 773, 652); try await pausa(1200); try foto(h, "novo-canal-anexos-2")
        // Na segunda tela também dá para juntar um que faltou, e os repetidos não entram de novo.
        #expect(a.pode && a.largar(p)); try await pausa(); #expect(m.canais.count == 1); try await clicar(w, 780, 652); try await ate { m.canais.count == 2 }; let id = m.canais[0].id
        try await ate { !m.estado(id).ocupado && m.estado(id).enviando == 0 }; let e = m.estado(id)
        #expect(e.itens.first?.texto == "Leia" && e.itens.first?.anexos?.count == 10 && e.itens.last?.texto.contains("contrato.pdf") == true && e.itens.last?.texto.contains("na pasta liberada") == true); await m.fecharTudo()
    }
    /// ⌘V com um print anexa. Fechar sem enviar apaga só a imagem colada, nunca o arquivo da pessoa.
    @Test func colarNoNovoCanalEFechar() async throws {
        let (m, w, h) = try await aberto(); defer { w.close() }
        func vigias(_ v: NSView) -> [VigiaCola.Vigia] { ((v as? VigiaCola.Vigia).map { [$0] } ?? []) + v.subviews.flatMap(vigias) }
        let p = NSPasteboard(name: .init("trupe-novo-\(UUID())")); defer { p.releaseGlobally() }
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        p.clearContents(); p.setData(r.tiffRepresentation, forType: .tiff); let v = try #require(vigias(h).last { $0.ligado }); v.area = p
        let pasta = FileManager.default.temporaryDirectory.appending(path: "trupe-colados"); func coladas() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []) }
        let antes = coladas(), t = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9))
        #expect(v.colou(t)); try await pausa(); let nova = coladas().subtracting(antes); #expect(nova.count == 1); let u = try arquivo(m, "meu.pdf"); v.anexar([u]); try await pausa(); try foto(h, "novo-canal-colado")
        // Um clique fora não joga fora o que já foi escolhido; o botão Fechar, sim.
        try await clicar(w, 1050, 400); #expect(m.novoCanal); try await clicar(w, 798, 115); #expect(!m.novoCanal && coladas().isDisjoint(with: nova) && FileManager.default.fileExists(atPath: u.path)); await m.fecharTudo()
    }
    /// Voltar para mudar o pedido não apaga o agente escrito à mão, e fechar pergunta antes.
    @Test func voltarNaoApagaOAgenteEscrito() async throws {
        let (m, w, h) = try await aberto(); defer { w.close() }
        try await escrever(w, "Criar um sistema de agenda"); try await clicar(w, 773, 652); try await pausa(1200); try await clicar(w, 773, 281); try await pausa(1300)
        try await clicar(w, 600, 210); try await escrever(w, "Meu Agente"); try await clicar(w, 297, 652); try await pausa(); try foto(h, "novo-canal-voltou")
        try await clicar(w, 773, 652); try await pausa(1200); try await clicar(w, 773, 281); try await pausa(1200); try foto(h, "novo-canal-de-novo")
        try await clicar(w, 798, 115); #expect(m.novoCanal && m.pergunta?.titulo.contains("Descartar") == true); try foto(h, "novo-canal-descartar"); m.pergunta = nil; try await pausa()
        try await clicar(w, 780, 652); try await ate { m.canais.count == 2 }; #expect(m.canais[0].agente == "meu-agente"); await m.fecharTudo()
    }
}
