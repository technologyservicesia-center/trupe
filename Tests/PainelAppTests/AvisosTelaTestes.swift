import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Os avisos da Trupe. A janela de verdade nunca aparece aqui: só o conteúdo dela, numa janela invisível.
extension RolagemTestes {
    private func pausa(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    private func ate(_ onde: SourceLocation = #_sourceLocation, _ c: () -> Bool) async throws { for _ in 0..<250 { if c() { return }; try await pausa(20) }; Issue.record("não aconteceu a tempo", sourceLocation: onde) }
    private func fora(_ tipo: String, _ pasta: String = "/Users/ana/Projetos/loja", _ programa: String = "com.apple.nada") -> Data { Data("\(programa)\n{\"cwd\":\"\(pasta)\",\"notification_type\":\"\(tipo)\"}".utf8) }
    private func parado(_ n: Int = 3) throws -> ModeloPainel { let m = try modelo(canais: n); m.logado = true; m.abertura = false; m.agenda.olhando = { false }; m.avisos.presente = { false }; return m }

    @Test func terminouPedidoEPergunta() async throws {
        let m = try parado(4), l = m.canais.map(\.id); func a(_ i: Int) -> Aviso? { m.avisos.lista.first { $0.conversa == l[i] } }
        m.enviar("Oi", para: l[0]); m.enviar("peça permissao", para: l[1]); m.enviar("uma pergunta", para: l[2]); m.enviar("morre", para: l[3])
        try await ate { m.avisos.lista.count == 4 }
        #expect(a(0)?.texto == "Terminou." && a(0)?.espera == false && a(1)?.texto.contains("permissão") == true && a(1)?.espera == true && a(2)?.texto.contains("pergunta") == true && a(3)?.texto.contains("Parou") == true && a(0)?.titulo == "Canal 0")
        // Os que terminaram passam; o que espera resposta fica até ela vir, venha de onde vier.
        m.avisos.presente = { true }; try await ate { m.avisos.lista.count == 4 }; for _ in 0..<20 { m.passarAvisos(0.5) }; #expect(Set(m.avisos.lista.compactMap(\.conversa)) == [l[1], l[2]])
        m.parar(l[2]); try await ate { !m.estado(l[2]).ocupado }; m.passarAvisos(0.5); #expect(a(2) == nil && a(1) != nil)
        let p = try #require(m.estado(l[1]).pedidos.first); m.responder(p, MensagemSaida.permitir(p.id, entrada: p.entrada), em: l[1]); m.passarAvisos(0.5)
        try await ate { a(1)?.texto == "Terminou." }; #expect(m.avisos.lista.count == 1); await m.fecharTudo()
    }
    /// Quem está olhando para a conversa não precisa de aviso. Quem parou a tarefa também sabe.
    @Test func semAvisoParaQuemJaSabe() async throws {
        let m = try parado(), l = m.canais.map(\.id); m.agenda.olhando = { true }; m.avisos.presente = { true }; m.tela = .canal(l[0])
        m.enviar("Oi", para: l[0]); m.enviar("espera", para: l[1]); try await ate { !m.estado(l[0]).ocupado && m.estado(l[1]).iniciou }; m.parar(l[1]); try await ate { !m.estado(l[1]).ocupado }; #expect(m.avisos.lista.isEmpty)
        // Em outra tela, avisa; ao abrir a conversa, o aviso some.
        m.enviar("Oi", para: l[2]); try await ate { m.avisos.lista.count == 1 }; m.tela = .canal(l[2]); m.passarAvisos(0.5); #expect(m.avisos.lista.isEmpty)
        // A conversa está aberta, mas ninguém mexe no Mac há um minuto, ou algo a cobre: avisa.
        m.avisos.presente = { false }; m.avisarNaTela(l[2], .permissao); #expect(m.avisos.lista.count == 1); m.avisos.lista = []; m.avisos.presente = { true }; m.configuracoes = true; m.avisarNaTela(l[2], .terminou); #expect(m.avisos.lista.count == 1)
        m.abrirAviso(m.avisos.lista[0]); #expect(!m.configuracoes && m.avisos.lista.isEmpty)
        // Desligados, nada aparece.
        m.avisos.ajustes.ligados = false; m.tela = .inicio; m.enviar("Oi", para: l[2]); try await ate { !m.estado(l[2]).ocupado && m.estado(l[2]).enviando == 0 }; m.avisarDeFora(fora("idle_prompt")); #expect(m.avisos.lista.isEmpty); await m.fecharTudo()
    }
    @Test func umPorConversaEQuatroNoMaximo() async throws {
        let m = try parado(2), c = m.canais[0].id; m.avisarNaTela(c, .terminou); m.avisarNaTela(c, .parou); #expect(m.avisos.lista.map(\.texto) == ["Parou antes de terminar."])
        for p in ["a", "b", "c"] { m.avisarDeFora(fora("permission_prompt", "/x/\(p)")) }; m.avisarDeFora(fora("idle_prompt", "/x/a")); #expect(m.avisos.lista.map(\.titulo) == ["a", "c", "b", "Canal 0"])
        // Quatro à vista; o quinto espera a vez dele, sem gastar o tempo.
        m.avisarDeFora(fora("permission_prompt", "/x/d")); #expect(m.avisos.aVista.map(\.titulo) == ["d", "a", "c", "b"] && m.avisos.lista.count == 5)
        // Longe do Mac, eles esperam a pessoa voltar.
        for _ in 0..<100 { m.passarAvisos(0.5) }; #expect(m.avisos.lista.count == 5); m.avisos.presente = { true }; for _ in 0..<24 { m.passarAvisos(0.5) }; #expect(m.avisos.lista.map(\.titulo) == ["Canal 0"])
        // Conversa apagada leva o aviso junto.
        m.apagar(c); m.passarAvisos(0.5); #expect(m.avisos.lista.isEmpty); await m.fecharTudo()
    }
    @Test func cliqueAbreEFechaNoX() async throws {
        let m = try parado(2), l = m.canais.map(\.id); var abertos: [String] = []; m.avisos.abrirPrograma = { abertos.append($0) }
        m.canais[0].titulo = "Sistema de agenda da clínica com um nome comprido"
        m.avisarNaTela(l[0], .terminou); m.avisarNaTela(l[1], .permissao); m.estado(l[1]).pedidos = [PedidoPermissao(id: "p", ferramenta: "Bash", entrada: .objeto([:]))]; m.avisarDeFora(fora("permission_prompt")); m.avisarDeFora(fora("idle_prompt", "/x/site", "Trupe"))
        // Como no Mac: uma janela sem barra, que não é a da frente, e o primeiro clique já vale.
        let t = PilhaAvisos.tamanho(4), w = JanelaMuda(contentRect: NSRect(x: -4000, y: -4000, width: t.width, height: t.height), styleMask: .borderless, backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.alphaValue = 0; w.backgroundColor = .clear
        let h = PrimeiroClique(rootView: AnyView(PilhaAvisos().environment(m).preferredColorScheme(Self.temaDaRodada))); w.contentView = h; w.orderFrontRegardless(); defer { w.close() }; try await pausa(700); #expect(w.contentView?.bounds.size == t); try foto(h, "avisos")
        #expect(m.avisos.lista.map(\.origem) == ["Terminal da Trupe", "Claude Code", "Trupe", "Trupe"])
        // De cima para baixo: o terminal da Trupe, o de fora, a que pede e a que terminou.
        try await clicar(w, 381, 19); #expect(m.avisos.lista.count == 3 && m.tela == .inicio)
        try await clicar(w, 180, 46); #expect(abertos == ["com.apple.nada"] && m.avisos.lista.count == 2 && m.tela == .inicio)
        try await clicar(w, 180, 46); #expect(m.tela == .canal(l[1]) && m.avisos.lista.count == 1); try await clicar(w, 180, 46); #expect(m.tela == .canal(l[0]) && m.avisos.lista.isEmpty)
        m.avisarDeFora(fora("idle_prompt", "/x/site", "Trupe")); m.abrirAviso(m.avisos.lista[0]); #expect(m.tela == .codigo); await m.fecharTudo()
    }
    /// O arquivo que o Claude Code de fora deixa vira aviso e some; o que não é aviso some sem aparecer.
    @Test func recebePelaPasta() async throws {
        let m = try parado(0); try ArquivoPrivado.pasta(m.pastaAvisos); let velho = m.pastaAvisos.appending(path: "velho.aviso"); try fora("idle_prompt").write(to: velho)
        m.receberAvisos(); #expect(m.avisos.lista.isEmpty && !FileManager.default.fileExists(atPath: velho.path))
        func deixar(_ n: String, _ d: Data) throws { let p = m.pastaAvisos.appending(path: "\(n).parte"); try d.write(to: p); try FileManager.default.moveItem(at: p, to: m.pastaAvisos.appending(path: "\(n).aviso")) }
        try deixar("a", fora("permission_prompt")); try await ate { m.avisos.lista.count == 1 }; #expect(m.avisos.lista[0].titulo == "loja" && m.avisos.lista[0].texto == "Precisa da sua permissão.")
        try deixar("b", Data("lixo".utf8)); try deixar("c", Data(count: 90000)); try FileManager.default.createSymbolicLink(at: m.pastaAvisos.appending(path: "d.aviso"), withDestinationURL: m.casa.appending(path: "nada"))
        try await ate { (try? FileManager.default.contentsOfDirectory(atPath: m.pastaAvisos.path))?.isEmpty == true }; #expect(m.avisos.lista.count == 1); m.avisos.pasta?.cancel(); await m.fecharTudo()
    }
    /// Sem poder mostrar, a Trupe não pega o arquivo: o roteiro mostra o aviso comum do macOS.
    @Test func desligadaNaoEngoleOAviso() async throws {
        let m = try parado(0); try ArquivoPrivado.pasta(m.pastaAvisos); let u = m.pastaAvisos.appending(path: "x.aviso"); m.avisos.ajustes.ligados = false; try fora("permission_prompt").write(to: u); m.lerAvisos(); #expect(FileManager.default.fileExists(atPath: u.path))
        m.avisos.ajustes.ligados = true; m.lerAvisos(); #expect(!FileManager.default.fileExists(atPath: u.path) && m.avisos.lista.count == 1); await m.fecharTudo()
    }
    /// A chave das Configurações troca o aviso do Claude Code e devolve o que estava lá, na ordem dos cliques.
    @Test func chaveLigaEDesliga() async throws {
        let m = try parado(0), u = m.casa.appending(path: ".claude/settings.json"); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let antes = #"{"hooks": {"Notification": [{"hooks": [{"type": "command", "command": "osascript -e 'display notification \"x\"'"}]}]}, "theme": "dark"}"#; try Data(antes.utf8).write(to: u); func ler() -> String { (try? String(contentsOf: u, encoding: .utf8)) ?? "" }
        m.ligarAvisos(true); await m.avisos.mexendo?.value; #expect(ler().contains("trupe/avisar") && !ler().contains("display notification") && m.armazem.avisos().antigos?.contains("display notification") == true)
        for v in [false, true, false] { m.ligarAvisos(v) }; await m.avisos.mexendo?.value; #expect(!ler().contains("trupe/avisar") && ler().contains("display notification") && ler().contains("\"theme\": \"dark\"") && !m.armazem.avisos().ligados)
        m.ligarSomDosAvisos(false); #expect(!m.armazem.avisos().som && m.aviso == nil)
        // O que ele não entende fica como está, e a pessoa fica sabendo.
        try Data("{ torto".utf8).write(to: u); m.ligarAvisos(true); await m.avisos.mexendo?.value; #expect(ler() == "{ torto" && m.aviso?.contains("não mudaram") == true && m.avisos.ajustes.ligados); await m.fecharTudo()
    }
    @Test func chavesNasConfiguracoes() async throws {
        let m = try parado(1); m.configuracoes = true; let (w, h) = try await janela(Raiz().environment(m), 960, 1054); defer { w.close() }; try foto(h, "configuracoes-avisos"); await m.fecharTudo()
    }
}
