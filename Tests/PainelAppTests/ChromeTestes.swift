import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

extension RolagemTestes {
    private func umaVez(_ m: ModeloPainel, _ id: UUID, sim: Bool = true) { let p = m.estado(id).pedidos[0]; m.responder(p, sim ? MensagemSaida.permitir(p.id, entrada: p.entrada) : MensagemSaida.negar(p.id, motivo: "não"), em: id) }
    /// Um clique libera o site: o resto dele segue sozinho, e outro site ou um código na página voltam a perguntar.
    @Test func siteLiberadoNoChromeParaDePerguntar() async throws {
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; let id = m.canais[0].id, e = m.estado(id); m.tela = .canal(id)
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        func chegou(_ p: String) async throws { try await esperar { e.pedidos.first?.id == p }; try await Task.sleep(for: .milliseconds(1100)) }
        m.enviar("navega", para: id); try await chegou("n0"); try foto(h, "chrome-1-aba"); umaVez(m, id)
        try await chegou("n1"); try foto(h, "chrome-2-site"); #expect(e.sitesNoChrome.isEmpty); try await clicar(w, 420, 507)
        try await chegou("n4"); try foto(h, "chrome-3-outro-site"); #expect(e.sitesNoChrome == ["example.com"] && e.pedidos.count == 1); umaVez(m, id, sim: false)
        try await chegou("n5"); try foto(h, "chrome-4-codigo"); m.liberarSites(e.pedidos[0], em: id); #expect(e.pedidos.count == 1 && e.sitesNoChrome == ["example.com"]); umaVez(m, id, sim: false)
        let tem = ChromeClaude.temNavegador([URL(filePath: "/Applications"), m.casa.appending(path: "Applications")])
        try await esperar { !e.ocupado }; #expect(e.itens.last?.texto == (tem ? "Com" : "Sem") + " Chrome: sim sim sim sim não não"); try foto(h, "chrome-5-fim")
        // A lista do que está liberado fica à vista, com o jeito de desfazer.
        try await clicar(w, 855, 566); #expect(e.sitesNoChrome.isEmpty)
        #expect(e.itens.filter { $0.tipo == .ferramenta }.map { ResumoFerramenta.nome($0.texto) + " " + ($0.detalhe ?? "") }.prefix(3) == ["Chrome Cuidar das abas", "Chrome Abrir https://example.com", "Chrome Ler a página"])
        // Noutra conversa, o site volta a perguntar.
        let o = m.canais.first { $0.id != id }!.id; m.enviar("navega", para: o); try await esperar { !m.estado(o).pedidos.isEmpty }; umaVez(m, o); try await esperar { m.estado(o).pedidos.first?.id == "n1" }; await m.fecharTudo()
    }
    /// Em "Só planejar" nada foi combinado: o que estava liberado também pergunta, e o botão não aparece.
    @Test func planoPerguntaMesmoNoSiteLiberado() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id); m.canais[0].modo = .planejar; e.sitesNoChrome = ["example.com"]
        m.enviar("navega", para: id); for i in 0..<3 { try await esperar { e.pedidos.first?.id == "n\(i)" }; m.liberarSites(e.pedidos[0], em: id); #expect(e.pedidos.count == 1); umaVez(m, id) }
        await m.fecharTudo()
    }
    /// Parar, ou passar para "Só planejar", segura na hora o que já estava liberado.
    @Test(arguments: [true, false]) func pararSeguraOQueEstavaLiberado(_ parando: Bool) async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id); m.enviar("navega", para: id); try await esperar { e.pedidos.first?.id == "n0" }
        e.sitesNoChrome = ["example.com"]; if parando { e.pediuParar = true } else { m.canais[0].modo = .planejar }
        umaVez(m, id); try await esperar { e.pedidos.first?.id == "n1" }; try await Task.sleep(for: .milliseconds(200)); #expect(e.pedidos.map(\.id) == ["n1"])
        // O mesmo pedido passaria sozinho sem isso.
        e.pediuParar = false; m.canais[0].modo = .perguntar; umaVez(m, id); try await esperar { e.pedidos.first?.id == "n4" }; await m.fecharTudo()
    }
    /// Outro agente, ou uma conversa recomeçada, não herda o que foi liberado.
    @Test func trocarDeDonoEsqueceOsSites() async throws {
        let m = try modelo(canais: 2), id = m.canais[0].id, e = m.estado(id); e.sitesNoChrome = ["example.com"]; m.passar(id, para: "outro"); #expect(e.sitesNoChrome.isEmpty)
        e.sitesNoChrome = ["example.com"]; m.recomecar(id); #expect(e.sitesNoChrome.isEmpty); e.sitesNoChrome = ["example.com"]; await m.sair(); #expect(m.estado(id).sitesNoChrome.isEmpty); await m.fecharTudo()
    }
    /// Dois pedidos do mesmo site na fila: liberar o primeiro responde os dois.
    @Test func liberarRespondeAFila() throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id)
        func p(_ i: String, _ site: String) -> PedidoPermissao { PedidoPermissao(id: i, ferramenta: "mcp__claude-in-chrome__find", entrada: .objeto([:]), sempre: true, doChrome: true, site: site) }
        e.pedidos = [p("a", "example.com"), p("b", "example.org"), p("c", "example.com")]; m.liberarSites(e.pedidos[0], em: id); #expect(e.pedidos.map(\.id) == ["b"])
    }
}
