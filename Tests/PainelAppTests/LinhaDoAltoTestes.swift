import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// A linha do alto: o que acontece agora e quanto resta do Claude.
extension RolagemTestes {
    private func pausa(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    private func ate(_ c: () -> Bool) async throws { for _ in 0..<300 { if c() { return }; try await pausa(20) }; Issue.record("não aconteceu a tempo") }

    /// Quem espera a pessoa e a sessão nunca saem; a semana também fica quando está acabando.
    @Test func linhaDoAltoEscolheOQueCabe() {
        let agora = Date(), depois = agora.addingTimeInterval(3600), id = UUID()
        func uso(_ semana: Double?) -> UsoClaude { UsoClaude(sessao: .init(usado: 23, renova: depois), semana: semana.map { .init(usado: $0, renova: depois) }) }
        let r = Resumo(trabalhando: 2, espera: id, esperando: 1, tarefa: "Hoje às 18:00", hoje: 5)
        var i = BarraSessao.itens(r, uso(12), agora, so: false, comData: true)
        #expect(i.todos == [.data, .espera, .trabalho, .tarefa, .hoje, .semana, .renova, .sessao] && Set(i.todos).subtracting(i.saem) == [.espera, .sessao])
        i = BarraSessao.itens(Resumo(), uso(90), agora, so: false, comData: false); #expect(i.todos == [.trabalho, .tarefa, .hoje, .semana, .renova, .sessao] && !i.saem.contains(.semana))
        // Em cima de uma cena, só o Claude. Sem conta, só a Trupe.
        #expect(BarraSessao.itens(r, uso(12), agora, so: true, comData: true).todos == [.sessao] && BarraSessao.itens(r, uso(90), agora, so: true, comData: true).todos == [.semana, .sessao] && BarraSessao.itens(r, nil, agora, so: true, comData: true).todos.isEmpty)
        #expect(BarraSessao.itens(r, nil, agora, so: false, comData: false).todos == [.espera, .trabalho, .tarefa, .hoje])
        var c = Calendar(identifier: .gregorian); c.timeZone = .current; #expect(BarraSessao.data(c.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9, minute: 5))!) == "Ter, 29 dez · 09:05")
    }
    /// Os números são os de verdade, e cada botão leva ao lugar dele, mesmo dentro da faixa do título da janela.
    @Test func linhaDoAltoContaELeva() async throws {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false; try FileManager.default.createDirectory(at: m.pastaProjetos, withIntermediateDirectories: true)
        for i in m.canais.indices { m.canais[i].atualizado = i == 2 ? .distantPast : Date() }
        m.lidoUso = .distantPast; await m.lerUso(); let (w, h) = try await janela(Raiz().environment(m), 1240, 800); defer { w.close() }
        // Como a do app (`.hiddenTitleBar`): com a faixa do título opaca, ela ficaria com os cliques.
        w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
        #expect(m.resumo(.now) == Resumo(hoje: 2)); try foto(h, "alto-parado")
        #expect(m.guardarTarefa(RascunhoTarefa(nome: "Resumo", pedido: "Oi", repete: .dia)) == nil)
        let l = m.canais.map(\.id); m.enviar("lento", para: l[0]); m.enviar("peça permissao", para: l[1]); try await ate { m.resumo(.now).espera == l[1] && m.resumo(.now).trabalhando == 1 }
        let r = m.resumo(.now); #expect(r.esperando == 1 && r.tarefa?.contains("9:00") == true); try await pausa(); try foto(h, "alto-cheio")
        // O primeiro item à esquerda é quem espera a pessoa.
        try await clicar(w, 272 + 24 + 40, 15); #expect(m.tela == .canal(l[1])); try foto(h, "alto-conversa")
        let p = try #require(m.estado(l[1]).pedidos.first); m.responder(p, MensagemSaida.permitir(p.id, entrada: p.entrada), em: l[1]); try await ate { m.resumo(.now).espera == nil }; try await pausa()
        try await clicar(w, 272 + 24 + 40, 15); #expect(m.tela == .mundo); try await pausa(400); try foto(h, "alto-cena"); await m.fecharTudo()
    }
    /// Em toda largura, a linha começa e termina nas margens da tela.
    @Test(arguments: [960.0, 1240, 1900]) func linhaDoAltoVaiDePontaAPonta(_ l: Double) async throws {
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; m.lidoUso = .distantPast; await m.lerUso(); m.tela = .tarefas
        let (w, h) = try await janela(Raiz().environment(m), l, 700); defer { w.close() }; try foto(h, "alto-\(Int(l))-\(Self.temaDaRodada == .light ? "claro" : "escuro")")
        let i = try imagem(h), e = Double(i.pixelsWide) / l, faixa = Int(8 * e)..<Int(23 * e), fundo = try #require(i.colorAt(x: Int((l - 8) * e), y: Int(15 * e)))
        func pintado(_ de: Double, _ a: Double) -> Bool { (Int(de * e)..<Int(a * e)).contains { x in faixa.contains { y in guard let c = i.colorAt(x: x, y: y) else { return false }; return abs(c.brightnessComponent - fundo.brightnessComponent) > 0.15 } } }
        #expect(pintado(272 + 24, 272 + 24 + 30) && pintado(l - 24 - 30, l - 23) && !pintado(272 + 4, 272 + 22) && !pintado(l - 20, l - 4))
        // Nenhum buraco grande no meio.
        var buraco = 0.0, maior = 0.0; for x in stride(from: 272 + 24.0, to: l - 24, by: 4) { if pintado(x, x + 4) { maior = max(maior, buraco); buraco = 0 } else { buraco += 4 } }
        #expect(maior < (l - 272) / 4, "\(maior)"); await m.fecharTudo()
    }
}
