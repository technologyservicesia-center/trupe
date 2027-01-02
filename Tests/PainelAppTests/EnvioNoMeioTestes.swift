import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Mandar mensagem enquanto o Claude trabalha.
extension ModeloTestes {
    private func textos(_ e: EstadoCanal) -> [String] { e.itens.map(\.texto) }

    /// Ele lê no fim do passo, no mesmo turno, e na ordem em que foram escritas.
    @Test func lidaNoMeioDoTrabalho() async throws {
        let m = try modelo(), id = canal(m, "espera"), e = m.estado(id); try await esperar { e.iniciou }
        m.enviar("primeira, e depois", para: id); m.enviar("segunda", para: id)
        #expect(e.trabalhando && e.naFila.map(\.texto) == ["primeira, e depois", "segunda"] && e.aviso == "Vai ler sua mensagem quando acabar este passo")
        try await esperar { !e.ocupado }; #expect(textos(e) == ["espera", "primeira, e depois", "segunda", "Também li: primeira, e depois", "Também li: segunda"] && e.naFila.isEmpty && e.aviso == nil)
        await m.fecharTudo(); #expect(m.armazem.historico(id).map(\.texto) == textos(e))
    }
    /// Escrita antes de o Claude abrir: espera a primeira chegar.
    @Test func logoDepoisDaPrimeira() async throws {
        let cofre = CofreTeste(atraso: 0.4); cofre.guardar("segredo-forte", nome: "ACESSO_XY"); let m = try modelo(cofre: cofre)
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "") == nil)
        let id = canal(m, "espera", acessos: ["ACESSO_XY"]), e = m.estado(id); m.enviar("use segredo-forte aqui", para: id); #expect(e.sessao == nil && e.naFila.count == 1)
        try await esperar { !e.ocupado }; #expect(e.itens.filter { $0.tipo == .pessoa }.count == 2 && e.itens.count == 3 && !textos(e).joined().contains("segredo-forte")); await m.fecharTudo()
        let gravado = m.armazem.historico(id).map(\.texto).joined(); #expect(gravado.contains("use ") && !gravado.contains("segredo-forte"))
    }
    /// O Claude nem abriu: a segunda volta ao campo, com o motivo na conversa.
    @Test func semAbrirASegundaVoltaAoCampo() async throws {
        let m = try modelo(), c = Canal(titulo: "x", agente: nil, pasta: "/nao/existe"); m.abrir(c, mensagem: "um"); let e = m.estado(c.id); m.enviar("dois", para: c.id)
        try await esperar { e.enviando == 0 }; #expect(e.itens.map(\.tipo) == [.pessoa, .aviso] && e.rascunho == "dois" && e.naFila.isEmpty && !e.ocupado); await m.fecharTudo()
    }
    /// Chegou quando a resposta já acabava: ele lê em seguida, e a conversa não parece pronta entre uma coisa e outra.
    @Test func chegaNoFimDaResposta() async throws {
        let m = try modelo(), id = canal(m, "lento"), e = m.estado(id); try await esperar { e.itens.contains { $0.texto == "comecei" } }
        m.enviar("mais uma", para: id); var parou = false, vao = false; try await esperar { if !e.ocupado, e.itens.last?.texto != "Também li: mais uma" { parou = true }; if !e.trabalhando, e.ocupado { vao = true; if !m.avisos.lista.isEmpty { parou = true } }; return e.itens.last?.texto == "Também li: mais uma" && !e.ocupado }
        #expect(vao, "o teste não viu o intervalo entre as duas respostas")
        #expect(!parou && textos(e) == ["lento", "mais uma", "comecei", "Também li: mais uma"] || !parou && textos(e) == ["lento", "comecei", "mais uma", "Também li: mais uma"]); await m.fecharTudo()
    }
    /// O Claude não leu, por qualquer motivo: depois do prazo, a mensagem volta ao campo, em vez de ficar esperando para sempre.
    @Test func oQueNuncaFoiLidoVoltaAoCampo() async throws {
        let m = try modelo(), id = canal(m, "lento"), e = m.estado(id); try await esperar { e.iniciou }; m.enviar("ignora esta", para: id); try await esperar { e.naFila.first?.entregue == true }
        try await esperar { !e.ocupado }; #expect(e.rascunho == "ignora esta" && textos(e) == ["lento", "comecei"]); await m.fecharTudo()
    }
    /// O arquivo demora e a resposta acaba no meio da cópia: as duas mensagens vão, na ordem, e a conversa não parece pronta.
    @Test func arquivoDemoradoNaoPerdeNemTrocaAOrdem() async throws {
        let m = try modelo(), id = canal(m, "lento"), e = m.estado(id), u = m.casa.appending(path: "nota.pdf"); try Data("x".utf8).write(to: u); try await esperar { e.iniciou }
        m.copiarAnexos = { Thread.sleep(forTimeInterval: 1.8); return try Anexos.guardar($0, em: $1) }
        m.enviar("A", anexos: [u], para: id); m.enviar("B", para: id); var parou = false; try await esperar { if !e.ocupado, !textos(e).contains("Também li: B") { parou = true }; return !e.ocupado }
        #expect(!parou && e.rascunho.isEmpty && m.avisos.lista.count < 2); let t = textos(e); #expect(t.filter { ["lento", "A", "B"].contains($0) } == ["lento", "A", "B"] && t.contains { $0.hasPrefix("Li nota") } && t.last == "Também li: B", "\(t)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: m.armazem.anexos(id).path).count == 1); await m.fecharTudo()
    }
    /// Um turno que o Claude começou sozinho acaba no meio da cópia: a mensagem com arquivo não some quando vem outra.
    @Test func turnoSozinhoNaoPerdeAMensagemComArquivo() async throws {
        let m = try modelo(), id = canal(m, "cronometra"), e = m.estado(id), u = m.casa.appending(path: "nota.pdf"); try Data("x".utf8).write(to: u); try await esperar { !e.trabalhando && !e.comandos.isEmpty }
        m.copiarAnexos = { Thread.sleep(forTimeInterval: 2.5); return try Anexos.guardar($0, em: $1) }
        m.enviar("A", anexos: [u], para: id); try await esperar { textos(e).contains("As cenas chegaram.") && !e.trabalhando }; m.enviar("B", para: id)
        try await esperar { !e.ocupado && e.enviando == 0 }; let t = textos(e); #expect(t.contains { $0.hasPrefix("Li nota") } && t.last == "Também li: B" && e.rascunho.isEmpty, "\(t)"); await m.fecharTudo()
    }
    /// A senha trocada no meio da tarefa já fica escondida no que a pessoa escrever.
    @Test func senhaTrocadaNoMeioFicaEscondida() async throws {
        let cofre = CofreTeste(), m = try modelo(cofre: cofre); #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "senha-antiga") == nil)
        let id = canal(m, "espera", acessos: ["ACESSO_XY"]), e = m.estado(id); try await esperar { e.iniciou }
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "senha-nova-77") == nil); m.enviar("agora é senha-nova-77", para: id); try await esperar { !e.ocupado }; await m.fecharTudo()
        let g = m.armazem.historico(id).map(\.texto).joined(); #expect(g.contains("agora é") && !g.contains("senha-nova-77"))
    }
    /// Fechar o app com a mensagem na fila: o que a pessoa escreveu fica na conversa.
    @Test func fecharGuardaAFila() async throws {
        let m = try modelo(), id = canal(m, "espera que demora"), e = m.estado(id); try await esperar { e.iniciou }; m.enviar("na fila", para: id); try await esperar { e.naFila.first?.entregue == true }
        await m.fecharTudo(); #expect(textos(e).contains("na fila") && m.armazem.historico(id).contains { $0.texto == "na fila" })
    }
    /// Parar é parar tudo: o que ele não leu sai da fila e volta ao campo. O que a pessoa escrever depois de parar, vai.
    @Test func pararDevolveOQueNaoFoiLido() async throws {
        let m = try modelo(), id = canal(m, "espera que demora"), e = m.estado(id), u = m.casa.appending(path: "nota.pdf").standardizedFileURL; try Data("x".utf8).write(to: u); try await esperar { e.iniciou }
        m.enviar("um", para: id); m.enviar("dois", anexos: [u], para: id); try await esperar { e.naFila.allSatisfy(\.entregue) && e.enviando == 0 }; let pasta = m.armazem.anexos(id).path
        let guardados = try FileManager.default.contentsOfDirectory(atPath: pasta).count; #expect(e.itens.last?.anexos?.map(\.nome) == ["nota.pdf"] && guardados == 1)
        e.rascunho = "três"; m.parar(id); #expect(e.rascunho == "um\ndois\ntrês" && e.anexos == [u] && textos(e) == ["espera que demora"])
        try await esperar { !e.ocupado }; try await Task.sleep(for: .milliseconds(400)); #expect(textos(e) == ["espera que demora", "Você parou a tarefa."] && !e.ocupado)
        #expect(try FileManager.default.contentsOfDirectory(atPath: pasta).isEmpty)
        m.enviar("espera que demora de novo", para: id); try await esperar { e.enviado && e.sessao != nil && e.enviando == 0 }; try await Task.sleep(for: .milliseconds(200))
        m.parar(id); m.enviar("outra coisa", para: id); try await esperar { e.itens.last?.texto.hasSuffix("outra coisa") == true && e.itens.last?.tipo == .claude && !e.ocupado }; #expect(e.naFila.isEmpty); await m.fecharTudo()
    }
    /// O Claude fechou com a mensagem na fila, ou a tarefa foi derrubada: nada do que a pessoa escreveu se perde.
    @Test func quedaDevolveOQueNaoFoiLido() async throws {
        let m = try modelo(), id = canal(m, "espera"), e = m.estado(id); try await esperar { e.iniciou }
        m.enviar("cai agora", para: id); try await esperar { !e.ocupado }; #expect(e.rascunho == "cai agora" && e.itens.last?.texto.contains("código 3") == true && e.itens.count == 2)
        e.rascunho = ""; m.enviar("espera que demora", para: id); try await esperar { e.iniciou && e.sessao != nil && e.enviando == 0 }; m.enviar("na fila", para: id); try await esperar { e.naFila.first?.entregue == true }
        m.derrubar(id, "Passou do tempo."); #expect(e.rascunho == "na fila" && e.naFila.isEmpty && !e.ocupado); await m.fecharTudo()
    }
    /// Os arquivos também vão no meio do trabalho, e apagar o canal leva a cópia junto.
    @Test func arquivosNoMeioDoTrabalho() async throws {
        let m = try modelo(), id = canal(m, "espera"), e = m.estado(id), u = m.casa.appending(path: "nota.pdf"); try Data("x".utf8).write(to: u); try await esperar { e.iniciou }
        m.enviar("veja", anexos: [u], para: id); try await esperar { !e.ocupado }; let l = try #require(e.itens.first { $0.texto == "veja" }?.anexos)
        #expect(l.allSatisfy { FileManager.default.fileExists(atPath: m.armazem.anexos(id).appending(path: $0.arquivo).path) } && e.itens.last?.texto.contains("nota.pdf") == true && e.itens.last?.texto.hasPrefix("Também li: veja") == true)
        m.enviar("espera que demora", para: id); m.enviar("veja de novo", anexos: [u], para: id); m.apagar(id); try await esperar { e.enviando == 0 && !FileManager.default.fileExists(atPath: m.armazem.anexos(id).path) }; await m.fecharTudo()
    }
}

/// O botão Enviar continua à vista com o Claude trabalhando, nos canais e no Marketing.
extension RolagemTestes {
    @Test func enviaComOClaudeTrabalhando() async throws {
        for marketing in [false, true] {
            let m = try modelo(canais: 1); m.logado = true; m.abertura = false
            if marketing {
                let pasta = m.casa.appending(path: "Movies/Trupe/festa"); try FileManager.default.createDirectory(at: pasta.appending(path: "pronto"), withIntermediateDirectories: true)
                var c = Canal(titulo: "Festa da rua", agente: Videos.agente, pasta: pasta.path); c.video = PedidoVideo(referencia: "", arquivo: "", tipo: .video); m.canais.insert(c, at: 0)
            }
            let id = m.canais[0].id, e = m.estado(id); m.enviar("espera", para: id); for _ in 0..<250 where !e.iniciou { try await Task.sleep(for: .milliseconds(20)) }
            m.tela = .canal(id); let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }; try await Task.sleep(for: .milliseconds(400))
            // Pelo botão, que fica no canto, ao lado do Parar.
            let campo = try await cursor(w); campo.insertText("troque a cor", replacementRange: campo.selectedRange()); try await Task.sleep(for: .milliseconds(300)); try foto(h, "envio-no-meio-\(marketing ? "marketing" : "canal")")
            try await clicar(w, marketing ? 1037 : 1030, h.bounds.height - 46); for _ in 0..<250 where e.ocupado { try await Task.sleep(for: .milliseconds(20)) }
            #expect(e.itens.map(\.texto) == ["espera", "troque a cor", "Também li: troque a cor"] && e.rascunho.isEmpty, "\(marketing) \(e.itens.map(\.texto)) \(e.rascunho)"); await m.fecharTudo()
        }
    }
}
