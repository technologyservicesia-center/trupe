import AppKit
import Foundation
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

extension RolagemTestes {
    private func respondeu(_ e: EstadoCanal, _ t: String) async throws { try await esperar { !e.ocupado && e.itens.last { $0.tipo == .claude }?.texto == t } }

    /// O botão do cartão permite o pedido e a conversa para de perguntar, sem reabrir o processo.
    @Test func cartaoPassaParaAprovarDireto() async throws {
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; let id = m.canais[0].id, e = m.estado(id); m.tela = .canal(id)
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        m.enviar("peça permissão", para: id); try await esperar { !e.pedidos.isEmpty }; try await Task.sleep(for: .milliseconds(1100)); try foto(h, "permissao-cartao")
        let s = e.sessao; #expect(s != nil); try await clicar(w, 434, 547)
        try await respondeu(e, "Pronto, verifiquei as alterações."); #expect(m.canal(id)?.modo == .direto && m.canais[1].modo == .perguntar && m.modoPadrao == .perguntar)
        m.enviar("peça permissão", para: id); try await respondeu(e, "Fiz direto."); #expect(e.sessao === s && e.pedidos.isEmpty)
        // O que sempre pergunta continua mostrando o cartão, já sem o botão.
        m.enviar("peça permissão e apaga", para: id); try await esperar { !e.pedidos.isEmpty }; try await Task.sleep(for: .milliseconds(1100)); try foto(h, "permissao-direto")
        m.responder(e.pedidos[0], MensagemSaida.negar(e.pedidos[0].id, motivo: "não"), em: id); try await esperar { !e.ocupado }
        // De volta a perguntar, também na mesma conversa.
        m.mudarModo(id, .perguntar); m.enviar("peça permissão", para: id); try await esperar { !e.pedidos.isEmpty }; #expect(e.sessao === s); await m.fecharTudo()
    }
    /// Nas Configurações vale para todas, para as novas e depois de fechar o app. "Só planejar" fica como está.
    @Test func configuracoesValeParaTodas() async throws {
        let m = try modelo(canais: 4); m.logado = true; m.abertura = false; m.canais[1].modo = .planejar; m.canais[2].modo = .editar; let plano = m.canais[1].id
        // A tela muda a ordem da lista.
        func todas(_ x: ModoPermissao) -> Bool { m.modoPadrao == x && m.canais.count == 4 && m.canais.allSatisfy { $0.modo == ($0.id == plano ? .planejar : x) } }
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        m.configuracoes = true; try await Task.sleep(for: .milliseconds(400)); try foto(h, "permissao-configuracoes"); try await clicar(w, 670, 374)
        #expect(todas(.direto)); try foto(h, "permissao-configuracoes-direto")
        #expect(m.armazem.permissoes() == .direto && m.armazem.canais().map(\.modo) == m.canais.map(\.modo))
        let outro = try ModeloPainel(casa: m.casa, raiz: m.armazem.raiz, base: m.casa.appending(path: "Cerebro"), pastaAgentes: m.pastaAgentes, executavel: m.executavel, cofre: m.cofre); #expect(outro.modoPadrao == .direto)
        m.mudarModoDeTodas(.perguntar); #expect(todas(.perguntar) && m.armazem.permissoes() == .perguntar); await m.fecharTudo()
    }
    /// A lista do que sempre pergunta vai em todo modo: ir e voltar não a perde, e nada reabre. Um ajudante que ainda trabalha segue vivo.
    @Test(arguments: [ModoPermissao.perguntar, .editar]) func passarParaDiretoNaoPerdeAsRegras(_ inicio: ModoPermissao) async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id); m.logado = true; m.mudarModo(id, inicio)
        m.enviar("aninha teima", para: id); try await esperar { !e.trabalhando && !e.sozinhos.isEmpty }; let s = e.sessao; #expect(s != nil)
        m.mudarModoDeTodas(.direto); m.mudarModoDeTodas(.perguntar); m.mudarModoDeTodas(.direto)
        let p = e.pedidos; for x in p { m.responder(x, MensagemSaida.negar(x.id, motivo: "não"), em: id) }
        #expect(e.sessao === s && !e.sozinhos.isEmpty && e.itens.allSatisfy { $0.tipo != .aviso }); await m.fecharTudo()
    }
    @Test(arguments: [ModoPermissao.perguntar, .editar, .planejar]) func diretoAindaPerguntaOQueApaga(_ inicio: ModoPermissao) async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id); m.logado = true; m.mudarModo(id, inicio)
        m.enviar("oi", para: id); try await esperar { !e.ocupado && e.sessao != nil }
        m.mudarModo(id, .perguntar); m.mudarModo(id, .direto); m.enviar("peça permissão", para: id); try await respondeu(e, "Fiz direto.")
        m.enviar("peça permissão e apaga", para: id); try await esperar { !e.pedidos.isEmpty }; #expect(m.aviso == nil); await m.fecharTudo()
    }
    /// Quem escolhe "Só planejar" não pode ficar com um processo em Aprovar direto vivo por trás. A conversa segue na próxima mensagem.
    @Test func soPlanejarFechaOProcessoLiberado() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id); m.logado = true; m.mudarModo(id, .direto)
        m.enviar("oi", para: id); try await esperar { !e.ocupado && e.sessao != nil }; let s = e.sessao
        m.mudarModo(id, .planejar); #expect(e.sessao == nil)
        m.enviar("oi de novo", para: id); try await esperar { !e.ocupado && e.sessao != nil }; #expect(e.sessao !== s && m.aviso == nil); await m.fecharTudo()
    }
    /// O cofre pode segurar a abertura por muito tempo: vale o modo que a pessoa vê na hora em que o processo abre.
    @Test func trocaDuranteAAberturaVale() async throws {
        let cofre = CofreTeste(atraso: 1); cofre.guardar("segredo-forte", nome: "ACESSO_XY")
        let m = try modelo(canais: 1, cofre: cofre), id = m.canais[0].id, e = m.estado(id); m.logado = true
        _ = await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: ""); m.alterar(id) { $0.acessos = ["ACESSO_XY"]; $0.modo = .direto }
        m.enviar("peça permissão", para: id); try await Task.sleep(for: .milliseconds(300)); m.mudarModoDeTodas(.perguntar); #expect(e.sessao == nil)
        try await esperar { !e.pedidos.isEmpty }; #expect(m.canal(id)?.modo == .perguntar); await m.fecharTudo()
    }
    /// Quando o Claude não libera o modo automático, a tela não pode dizer que ele vale: na troca e na abertura.
    @Test(arguments: [true, false]) func recusaVoltaParaPerguntar(_ naAbertura: Bool) async throws {
        let m = try modelo(canais: 0); m.logado = true
        // Pasta só deste teste: o sinal para o Claude de mentira não pode chegar aos outros.
        let pasta = m.casa.appending(path: "conta-sem-direto"); try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true); try Data().write(to: pasta.appending(path: "sem-direto")); m.canais = [Canal(titulo: "Sem direto", agente: nil, pasta: pasta.path)]; let id = m.canais[0].id, e = m.estado(id)
        if !naAbertura { m.enviar("oi", para: id); try await esperar { !e.ocupado && e.sessao != nil } }
        m.mudarModo(id, .direto); if naAbertura { m.enviar("oi", para: id) }
        try await esperar { m.canal(id)?.modo == .perguntar }; #expect(m.aviso?.contains("não liberou") == true)
        try await esperar { !e.ocupado }; m.enviar("peça permissão", para: id); try await esperar { !e.pedidos.isEmpty }; await m.fecharTudo()
    }
    /// Com senha liberada, um clique nas Configurações não muda tudo sem a pessoa saber.
    @Test func senhaLiberadaPedeConfirmacao() async throws {
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; m.canais[0].acessos = ["ACESSO_XY"]; m.pedirModoDeTodas(.direto)
        #expect(m.pergunta?.texto.hasPrefix("Uma conversa tem senhas") == true && m.canais.allSatisfy { $0.modo == .perguntar } && m.modoPadrao == .perguntar)
        m.pergunta?.fazer(); #expect(m.canais.allSatisfy { $0.modo == .direto } && m.modoPadrao == .direto)
        m.pergunta = nil; m.pedirModoDeTodas(.perguntar); #expect(m.pergunta == nil && m.modoPadrao == .perguntar); await m.fecharTudo()
    }
    /// Uma tarefa em "Aprovar direto" age sem ninguém olhando: a troca de todas avisa antes, mesmo sem senha liberada.
    @Test func tarefaAgendadaPedeConfirmacao() async throws {
        let m = try modelo(canais: 1); #expect(m.guardarTarefa(RascunhoTarefa(nome: "Resumo", pedido: "Oi")) == nil); m.pedirModoDeTodas(.direto)
        #expect(m.pergunta?.texto.contains("tarefa agendada") == true && m.agenda.tarefas[0].modo == .perguntar && m.pergunta?.texto.contains("senha") == false)
        m.pergunta?.fazer(); #expect(m.agenda.tarefas[0].modo == .direto); m.pergunta = nil; m.pedirModoDeTodas(.perguntar); #expect(m.pergunta == nil && m.agenda.tarefas[0].modo == .perguntar); await m.fecharTudo()
    }
    /// O botão também permite o pedido da tela: no que apaga, publica ou envia, ele não aparece.
    @Test func cartaoDoQueSemprePerguntaNaoTemOBotao() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id); m.logado = true; m.abertura = false; m.tela = .canal(id); e.trabalhando = true
        func pedido(_ i: String, _ c: String, _ s: Bool) -> PedidoPermissao { PedidoPermissao(id: i, ferramenta: "Bash", entrada: .objeto(["command": .texto(c)]), sempre: s) }
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        e.pedidos = [pedido("a", "git status", false), pedido("b", "git diff", false)]; try await Task.sleep(for: .milliseconds(1000)); try foto(h, "permissao-dois"); let com = try alturaDoCartao(h)
        e.pedidos = [pedido("c", "git push", true)]; try await Task.sleep(for: .milliseconds(1000)); try foto(h, "permissao-sempre"); let sem = try alturaDoCartao(h)
        #expect(com - sem > 25, "\(com) \(sem)"); e.pedidos = []; e.trabalhando = false; await m.fecharTudo()
    }
    /// Do alto do cartão até o fim dele, pela borda amarela na foto.
    private func alturaDoCartao(_ h: NSView) throws -> Int {
        let r = try #require(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r)
        // A cor muda com o tema: vale a da janela.
        var amarelo: NSColor?; h.effectiveAppearance.performAsCurrentDrawingAppearance { amarelo = NSColor(Tema.amarelo).usingColorSpace(.sRGB) }
        let alvo = try #require(amarelo), k = CGFloat(r.pixelsWide) / h.bounds.width
        let l = (100..<Int(h.bounds.height)).filter { y in
            guard let c = r.colorAt(x: Int(600 * k), y: Int(CGFloat(y) * k))?.usingColorSpace(.sRGB) else { return false }
            return abs(c.redComponent - alvo.redComponent) < 0.12 && abs(c.greenComponent - alvo.greenComponent) < 0.12 && abs(c.blueComponent - alvo.blueComponent) < 0.12
        }
        return try #require(l.last) - #require(l.first)
    }
}
