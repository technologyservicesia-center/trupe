import Foundation
import PainelCore
import Testing
@testable import PainelApp

final class CofreTeste: Cofre, @unchecked Sendable {
    private let trava = NSLock(); private var v: [String: String] = [:]
    let atraso: TimeInterval
    init(atraso: TimeInterval = 0) { self.atraso = atraso }
    func guardar(_ valor: String, nome: String) { trava.withLock { v[nome] = valor } }
    func adicionar(_ valor: String, nome: String) -> Bool { trava.withLock { if v[nome] != nil { return false }; v[nome] = valor; return true } }
    func ler(_ nome: String) -> String? { Thread.sleep(forTimeInterval: atraso); return trava.withLock { v[nome] } }
    func apagar(_ nome: String) { trava.withLock { v[nome] = nil } }
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct ModeloTestes {
    let raiz = PastaDeTeste.nova("modelo")
    func modelo(cofre: CofreTeste = CofreTeste()) throws -> ModeloPainel {
        try FileManager.default.createDirectory(at: raiz.appending(path: "Cerebro"), withIntermediateDirectories: true)
        let falso = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "claude-falso.py")
        return try ModeloPainel(casa: raiz, raiz: raiz.appending(path: "dados"), base: raiz.appending(path: "Cerebro"),
                                pastaAgentes: raiz.appending(path: "agentes"), executavel: falso, cofre: cofre)
    }
    func esperar(_ c: () -> Bool) async throws {
        for _ in 0..<500 { if c() { return }; try await Task.sleep(for: .milliseconds(20)) }
        Issue.record("demorou demais")
    }
    func canal(_ m: ModeloPainel, _ texto: String, acessos: [String] = [], sessao: String? = nil) -> UUID {
        var c = Canal(titulo: texto, agente: nil, pasta: "/tmp", acessos: acessos); c.sessao = sessao
        m.abrir(c, mensagem: texto)
        return c.id
    }

    @Test func conversaESessaoSobrevivemAoReabrir() async throws {
        let m = try modelo(), id = canal(m, "oi")
        try await esperar { !m.estado(id).trabalhando }
        await m.fecharTudo()
        let outro = try modelo()
        #expect(outro.canal(id)?.sessao == m.canal(id)?.sessao && outro.canal(id)?.sessao != nil)
        #expect(outro.estado(id).itens == m.estado(id).itens && outro.estado(id).itens.count == 2)
    }
    @Test func conversaPerdidaOfereceRecomeco() async throws {
        let m = try modelo(), id = canal(m, "oi", sessao: "sumiu")
        try await esperar { m.estado(id).sumiu }
        #expect(m.canal(id)?.sessao == "sumiu" && !m.estado(id).trabalhando)
        m.recomecar(id); m.enviar("oi", para: id)
        try await esperar { !m.estado(id).trabalhando }
        #expect(m.estado(id).itens.last?.tipo == .claude)
        await m.fecharTudo()
    }
    @Test func quedaNoPrimeiroTurnoGuardaSessao() async throws {
        let m = try modelo(), id = canal(m, "morre")
        try await esperar { !m.estado(id).trabalhando }
        #expect(m.canal(id)?.sessao != nil)
        #expect(m.estado(id).itens.last?.texto.contains("código 3") == true)
    }
    @Test func fecharNoMeioSalvaOAndamento() async throws {
        let m = try modelo(), id = canal(m, "lento")
        try await esperar { m.estado(id).itens.contains { $0.texto == "comecei" } }
        await m.fecharTudo()
        #expect(try modelo().estado(id).itens.contains { $0.texto == "comecei" })
    }
    @Test func pararAntesDeAbrirNaoEnvia() async throws {
        let cofre = CofreTeste(atraso: 0.4); cofre.guardar("segredo-forte", nome: "ACESSO_XY")
        let m = try modelo(cofre: cofre)
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "") == nil)
        let id = canal(m, "oi", acessos: ["ACESSO_XY"])
        m.parar(id)
        try await esperar { !m.estado(id).trabalhando }
        #expect(!m.estado(id).itens.contains { $0.tipo == .claude })
        await m.fecharTudo()
    }
    @Test func senhaColadaNaoVaiParaODisco() async throws {
        let cofre = CofreTeste(), m = try modelo(cofre: cofre)
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "segredo-forte") == nil)
        let id = canal(m, "use segredo-forte e mostre o ambiente", acessos: ["ACESSO_XY"])
        try await esperar { !m.estado(id).trabalhando }
        #expect(m.estado(id).itens.last?.texto.contains("ACESSO_XY") == true, "\(m.estado(id).itens.map(\.texto))")
        // Retirar o acesso fecha o processo que ainda tinha a senha.
        m.alterar(id) { $0.acessos = [] }
        #expect(m.estado(id).sessao == nil)
        await m.fecharTudo()
        let arquivos = FileManager.default.enumerator(at: raiz, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for u in arquivos { if let t = try? String(contentsOf: u, encoding: .utf8) { #expect(!t.contains("segredo-forte"), "\(u.lastPathComponent)") } }
    }
    @Test func falhaNoStatusNaoViraSemLogin() async throws {
        let m = try ModeloPainel(casa: raiz, raiz: raiz.appending(path: "d"), base: raiz, pastaAgentes: raiz, executavel: URL(filePath: "/usr/bin/false"), cofre: CofreTeste())
        await m.verificarLogin()
        #expect(m.logado == nil)
    }
    @Test func sairEEntrarDeNovo() async throws {
        let m = try modelo(), id = canal(m, "oi")
        // No meio de uma tarefa, só avisa.
        m.pedirSaida()
        #expect(!m.confirmarSaida && m.aviso != nil)
        try await esperar { !m.estado(id).trabalhando }
        await m.verificarLogin()
        #expect(m.logado == true && m.conta?.nome == "ana" && m.conta?.plano == "Claude Max")
        m.pedirSaida()
        #expect(m.confirmarSaida)
        await m.sair()
        #expect(m.logado == false && m.conta == nil && !m.saindo && m.estado(id).sessao == nil && m.canais.count == 1)
        await m.entrar()
        #expect(m.logado == true && m.conta != nil)
        await m.fecharTudo()
    }
    @Test func saidaComFalhaNaoMente() async throws {
        let m = try modelo(), vazia = raiz.appending(path: "dados/vazia"), fm = FileManager.default
        await m.verificarLogin()
        // O logout falhou: continua conectado e avisa.
        fm.createFile(atPath: vazia.appending(path: "quebra-logout").path, contents: nil)
        await m.sair()
        #expect(m.logado == true && m.conta != nil && m.aviso?.contains("Não consegui sair") == true)
        // Saiu, mas o status não respondeu: não mostra a conta antiga como conectada.
        try fm.removeItem(at: vazia.appending(path: "quebra-logout"))
        fm.createFile(atPath: vazia.appending(path: "quebra-status").path, contents: nil)
        await m.sair()
        #expect(m.logado == nil && m.conta == nil && m.aviso?.contains("confirmar") == true)
        // Uma tarefa que começou com a confirmação aberta impede a saída, com aviso.
        try fm.removeItem(at: vazia.appending(path: "quebra-status"))
        await m.entrar()
        m.aviso = nil
        let id = canal(m, "oi")
        await m.sair()
        #expect(m.logado == true && m.aviso?.contains("trabalhando") == true)
        try await esperar { !m.estado(id).trabalhando }
        await m.fecharTudo()
    }
    func agentes(_ nomes: String...) throws {
        let p = raiz.appending(path: "agentes")
        try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        for n in nomes { try Data("---\nname: \(n)\ndescription: d\n---\noi".utf8).write(to: p.appending(path: "\(n).md")) }
    }
    func situacao(_ m: ModeloPainel, _ id: String) -> Ficha.Situacao? { m.fichas.first { $0.id == id }?.situacao }

    @Test func ajudanteSegueTrabalhandoDepoisDaResposta() async throws {
        try agentes("arquiteto", "testador", "revisor")
        let m = try modelo(), id = canal(m, "delega"), e = m.estado(id)
        try await esperar { situacao(m, "arquiteto") == .trabalhando }
        #expect(situacao(m, "") == .trabalhando)
        // Ter o arquivo não basta: o revisor não tem conversa nem foi chamado.
        #expect(m.agentes.contains { $0.nome == "revisor" } && situacao(m, "revisor") == nil)
        // A conversa respondeu, mas o testador continua e o pedido dele não some.
        try await esperar { !e.trabalhando }
        #expect(e.esperados.isEmpty && e.sozinhos.count == 1 && e.pedidos.map(\.ajudante) == ["a2"])
        #expect(situacao(m, "arquiteto") == nil && situacao(m, "") == .folga && situacao(m, "testador") == .esperando)
        #expect(m.fichas.first { $0.id == "testador" }?.conversa == id)
        #expect(m.haTrabalho && e.ocupado && e.humor == .chamando)
        // Mudar as senhas do canal agora não pode derrubar quem está trabalhando.
        m.alterar(id) { $0.acessos = ["ACESSO_XY"] }
        #expect(e.sessao != nil)
        let p = try #require(e.pedidos.first)
        m.responder(p, MensagemSaida.permitir(p.id, entrada: p.entrada), em: id)
        try await esperar { !e.ocupado && e.itens.last?.texto.contains("terminou") == true }
        #expect(m.fichas.allSatisfy { $0.situacao == .folga } && !m.haTrabalho)
        // Com tudo parado, a sessão antiga fecha para a mudança valer.
        try await esperar { e.sessao == nil }
        await m.fecharTudo()
    }
    /// O diretor pede um vídeo, deixa um comando esperando e responde: ele ainda não acabou, e a conversa retoma sozinha.
    @Test func esperarUmComandoContaComoTrabalho() async throws {
        let m = try modelo(), id = canal(m, "cronometra"), e = m.estado(id)
        try await esperar { !e.trabalhando && !e.comandos.isEmpty }
        #expect(e.ocupado && m.haTrabalho && e.humor == .pensando && e.esperando == "Esperando terminar para continuar" && !e.digitando && situacao(m, "") == .trabalhando && m.avisos.lista.isEmpty)
        // Mudar as senhas agora não pode derrubar o que está sendo feito.
        let s = e.sessao; m.alterar(id) { $0.acessos = ["ACESSO_XY"] }; #expect(e.sessao === s && s != nil)
        try await esperar { !e.ocupado && e.itens.last?.texto == "As cenas chegaram." }
        #expect(e.esperando == nil && e.humor == .andando && m.avisos.lista.map(\.texto) == ["Terminou."]); await m.fecharTudo()
    }
    @Test func servidorLigadoNaoSeguraAConversa() async throws {
        let m = try modelo(), id = canal(m, "hospeda"), e = m.estado(id)
        try await esperar { !e.trabalhando && e.itens.last?.texto == "Estou esperando as cenas." }
        #expect(!e.ocupado && e.comandos.isEmpty && e.esperando == nil && e.sessao != nil)
        // O prazo da espera foi solto junto: vencido, avisaria de novo uma hora depois.
        #expect(e.prazo?.isCancelled == true && m.avisos.lista.count == 1); m.desistirDaEspera(id, e); #expect(m.avisos.lista.count == 1); await m.fecharTudo()
    }
    /// Parar no meio do turno para também o que segue em segundo plano: senão, a conversa continuaria sozinha logo depois.
    @Test func pararNoMeioParaTudo() async throws {
        let m = try modelo(), id = canal(m, "cronometra devagar"), e = m.estado(id)
        try await esperar { e.trabalhando && !e.comandos.isEmpty && e.itens.last?.texto == "Estou esperando as cenas." }
        m.parar(id); try await esperar { !e.trabalhando }
        #expect(!e.ocupado && e.esperando == nil && e.sessao == nil && e.itens.last?.texto == "Você parou a tarefa." && m.avisos.lista.isEmpty)
        m.enviar("oi", para: id); try await esperar { !e.trabalhando && e.itens.last?.texto.contains("demonstração") == true }; await m.fecharTudo()
    }
    /// Entre o comando acabar e o Claude retomar, a conversa segue contando como trabalho. Se ele não retomar, o aviso sai mesmo assim.
    @Test func seNaoRetomarAvisaQueTerminou() async throws {
        let m = try modelo(), id = canal(m, "cronometra calado"), e = m.estado(id)
        try await esperar { !e.trabalhando && !e.comandos.isEmpty }; try await esperar { e.comandos.isEmpty }
        #expect(e.ocupado && e.retomando && e.esperando != nil && m.avisos.lista.isEmpty)
        try await esperar { !e.ocupado }; #expect(m.avisos.lista.map(\.texto) == ["Terminou."] && e.sessao != nil); await m.fecharTudo()
    }
    @Test func pararEDesistirDaEspera() async throws {
        let m = try modelo(), id = canal(m, "cronometra sem fim"), e = m.estado(id)
        try await esperar { !e.trabalhando && !e.comandos.isEmpty }
        m.parar(id); #expect(!e.ocupado && e.itens.last?.texto == "Você parou o que ainda estava rodando.")
        // O que passa de uma hora é algo que ficou ligado: a conversa conta como terminada, e o aviso chega.
        m.enviar("cronometra sem fim", para: id); try await esperar { !e.trabalhando && !e.comandos.isEmpty }
        m.desistirDaEspera(id, e); #expect(!e.ocupado && e.sessao != nil && m.avisos.lista.map(\.texto) == ["Terminou."]); await m.fecharTudo()
    }
    @Test func pararAjudantesDepoisDaResposta() async throws {
        try agentes("testador")
        let m = try modelo(), id = canal(m, "delega"), e = m.estado(id)
        try await esperar { !e.trabalhando && e.ocupado }
        m.pedirSaida()
        #expect(!m.confirmarSaida && m.aviso != nil)
        m.parar(id)
        #expect(!e.ocupado && e.pedidos.isEmpty && situacao(m, "testador") == nil)
        #expect(e.itens.last?.texto == "Você parou os ajudantes.")
        // Com tudo parado, parar de novo não faz nada, dá para sair da conta e a conversa continua.
        let antes = e.itens.count; m.parar(id); m.pedirSaida()
        #expect(e.itens.count == antes && m.confirmarSaida)
        m.enviar("oi", para: id)
        try await esperar { !e.trabalhando && e.itens.last?.texto.contains("demonstração") == true }
        await m.fecharTudo()
    }
    /// O processo de um ajudante parado pode demorar a sair: nem outra conversa nem o fim do app passam na frente.
    @Test func ajudanteParadoNaoFicaEscondido() async throws {
        func vivos(_ sessao: String) async throws -> Int {
            let d = try? await Executor.rodar(URL(filePath: "/usr/bin/pgrep"), ["-f", sessao], ambiente: [:], pasta: raiz, limite: .seconds(5))
            return d.map { String(decoding: $0, as: UTF8.self).split(separator: "\n").count } ?? 0
        }
        let m = try modelo(), id = canal(m, "aninha teima"), e = m.estado(id)
        try await esperar { !e.trabalhando && e.ocupado }
        let sessao = try #require(m.canal(id)?.sessao)
        // Dá tempo de o processo parar de ler a entrada.
        try await Task.sleep(for: .seconds(1))
        #expect(try await vivos(sessao) == 1)
        m.parar(id); m.enviar("aninha teima", para: id)
        try await esperar { !e.trabalhando && e.ocupado }
        #expect(try await vivos(sessao) == 1)
        try await Task.sleep(for: .seconds(1))
        m.parar(id)
        await m.fecharTudo()
        #expect(try await vivos(sessao) == 0)
    }
    @Test func mudarRegrasAvisaQueParouOsAjudantes() async throws {
        let m = try modelo(), id = canal(m, "delega"), e = m.estado(id)
        try await esperar { !e.trabalhando && e.ocupado }
        let lida = try m.notas.lerRegras()
        _ = try m.notas.salvarRegras(lida.texto + "\n- Regra nova.", lida: lida)
        m.enviar("oi", para: id)
        try await esperar { !e.trabalhando && e.itens.last?.texto.contains("demonstração") == true }
        #expect(!e.ocupado && e.itens.filter { $0.tipo == .aviso && $0.texto.contains("foram parados") }.count == 1)
        await m.fecharTudo()
    }
    @Test func quedaComAjudanteTrabalhandoAvisa() async throws {
        let m = try modelo(), id = canal(m, "derruba"), e = m.estado(id)
        try await esperar { !e.trabalhando && e.ocupado }
        try await esperar { e.sessao == nil }
        #expect(!e.ocupado && e.itens.last?.tipo == .aviso && e.itens.last?.texto.contains("caiu com ajudante") == true)
        await m.fecharTudo()
    }
    @Test func pedidoDeAjudanteDoAjudanteEsperaResposta() async throws {
        let m = try modelo(), id = canal(m, "aninha"), e = m.estado(id)
        try await esperar { !e.trabalhando && e.ocupado }
        let p = try #require(e.pedidos.first)
        #expect(p.ajudante == "a9" && situacao(m, "") == .esperando)
        m.responder(p, MensagemSaida.permitir(p.id, entrada: p.entrada), em: id)
        try await esperar { !e.ocupado && e.itens.last?.texto.contains("terminou") == true }
        // Se todos terminam sem a resposta, o cartão some.
        let outro = canal(m, "aninha desiste"), o = m.estado(outro)
        try await esperar { !o.trabalhando && !o.pedidos.isEmpty }
        try await esperar { !o.ocupado }
        #expect(o.pedidos.isEmpty)
        await m.fecharTudo()
    }
    @Test func fecharLimpaAjudantesEPedidos() async throws {
        try agentes("testador")
        let m = try modelo(), id = canal(m, "delega"), e = m.estado(id)
        try await esperar { !e.trabalhando && e.ocupado }
        await m.fecharTudo()
        #expect(e.ajudantes.isEmpty && e.pedidos.isEmpty && !m.haTrabalho)
        #expect(e.itens.last?.texto.contains("fechado no meio") == true)
    }
    @Test func agenteEscolhidoNoWorldFicaComOCanal() async throws {
        try agentes("revisor", "testador")
        let m = try modelo()
        #expect(await m.rotear("revisor, revise isto").destino != .agente("testador"))
        m.preferido = "testador"
        let r = await m.rotear("revisor, revise isto")
        #expect(r.destino == .agente("testador") && !r.titulo.isEmpty)
        // Se o arquivo do agente sumiu, volta a valer a indicação.
        m.preferido = "apagado"
        #expect(await m.rotear("oi").destino != .agente("apagado"))
    }
    @Test func fichasJuntamConversasDoMesmoAgente() async throws {
        try agentes("revisor", "testador")
        let m = try modelo()
        func abrir(_ agente: String?, _ texto: String) -> UUID { let c = Canal(titulo: texto, agente: agente, pasta: "/tmp"); m.abrir(c, mensagem: texto); return c.id }
        // Sem nenhuma conversa, só o Claude espera no prédio, e é ele quem atende a primeira.
        #expect(m.fichas.map(\.id) == ["", ModeloPainel.faxineira])
        let noMundo = m.fichas.first?.fantasia, geral = abrir(nil, "oi")
        #expect(m.fantasia(geral) == noMundo)
        let parada = abrir("revisor", "oi")
        try await esperar { !m.estado(parada).trabalhando }
        #expect(situacao(m, "revisor") == .folga && m.fichas.first { $0.id == "revisor" }?.conversa == parada)
        let ativa = abrir("revisor", "espera"); _ = abrir("apagado", "espera")
        try await esperar { m.estado(ativa).enviado }
        let f = try #require(m.fichas.first { $0.id == "revisor" })
        #expect(f.situacao == .trabalhando && f.conversa == ativa && f.tarefas == 1)
        // Sem repetir ninguém, com o Claude na frente e o agente sem arquivo só enquanto trabalha.
        #expect(m.fichas.map(\.id) == ["", "revisor", "apagado", ModeloPainel.faxineira] && Set(m.fichas.map(\.fantasia)).count == 4)
        // Ajudante desconhecido conta para o dono da conversa.
        m.estado(ativa).sozinhos = ["x": Ajudante(agente: "Explore")]
        #expect(m.fichas.first { $0.id == "revisor" }?.tarefas == 2 && !m.fichas.contains { $0.id == "Explore" })
        await m.fecharTudo()
        #expect(!m.fichas.contains { $0.id == "apagado" })
    }
    @Test func desenhosTemAMedidaCerta() {
        for i in IconePixel.allCases { #expect(i.mapa.count == 11 && i.mapa.allSatisfy { $0.count == 11 }, "\(i)") }
        for f in Fantasia.allCases {
            #expect((f.chapeu + f.rosto.map(\.1)).allSatisfy { $0.count == 16 } && f.chapeu.count <= 5, "\(f)")
        }
    }
    @Test func personagensNaoRepetemEFicamSalvos() async throws {
        let m = try modelo()
        let ids = (0..<Fantasia.sorteaveis.count).map { canal(m, "oi \($0)") }
        #expect(Set(ids.map(m.fantasia)).count == ids.count && !ids.map(m.fantasia).contains(.policial))
        let antes = m.fantasia(ids[0])
        #expect(try modelo().fantasia(ids[0]) == antes)
        await m.fecharTudo()
    }
    @Test func trocarFantasiaMudaMesmoComTodasEmUso() async throws {
        let m = try modelo()
        let ids = (0...Fantasia.sorteaveis.count).map { canal(m, "oi \($0)") }
        for _ in 0..<20 {
            let antes = m.fantasia(ids[0]); m.trocarFantasia(ids[0])
            #expect(m.fantasia(ids[0]) != antes)
        }
        await m.fecharTudo()
    }
    @Test func tituloSemDesenhoUsaFonteComum() {
        #expect(FontePixel.desenha("Ação no Financeiro, 2ª".replacingOccurrences(of: "ª", with: "")))
        #expect(!FontePixel.desenha("Vendas — 1º lote") && !FontePixel.desenha("🟧"))
    }
    @Test func adicionarNuncaTrocaSenhaQueJaEstaNoCofre() async throws {
        let cofre = CofreTeste(); cofre.guardar("antiga", nome: "ACESSO_XY")
        let m = try modelo(cofre: cofre), a = Acesso(nome: "ACESSO_XY", descricao: "d")
        #expect(await m.guardarAcesso(a, valor: "nova", substituir: false) == ModeloPainel.jaNoCofre)
        #expect(cofre.ler("ACESSO_XY") == "antiga" && m.acessos.isEmpty && m.armazem.acessos().isEmpty)
        #expect(await m.guardarAcesso(a, valor: "nova") == nil)
        #expect(cofre.ler("ACESSO_XY") == "nova" && m.acessos == [a])
    }
    @Test func falhaNoDiscoNaoMexeNaSenha() async throws {
        let cofre = CofreTeste(); cofre.guardar("antiga", nome: "ACESSO_XY")
        let m = try modelo(cofre: cofre)
        // Uma pasta no lugar do arquivo faz a gravação falhar.
        try FileManager.default.createDirectory(at: m.armazem.raiz.appending(path: "acessos.json/x"), withIntermediateDirectories: true)
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "nova") != nil)
        #expect(cofre.ler("ACESSO_XY") == "antiga" && m.acessos.isEmpty)
    }
    @Test func falhaNoObsidianAindaGuardaEAvisa() async throws {
        let cofre = CofreTeste(), m = try modelo(cofre: cofre)
        try FileManager.default.createDirectory(at: m.notas.acessos.appending(path: "x"), withIntermediateDirectories: true)
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_XY", descricao: "d"), valor: "nova") == nil)
        #expect(cofre.ler("ACESSO_XY") == "nova" && m.acessos.count == 1 && m.aviso != nil)
    }
    @Test func indicadoVemPrimeiroSemRepetirNinguem() {
        let ags = ["arquiteto", "depurador"].map { Agente(nome: $0, descricao: "Linha um\nLinha dois", soLeitura: $0 == "arquiteto") }
        let c = Canal(titulo: "T", agente: nil, pasta: "/tmp")
        func ids(_ i: String) -> [String] { OpcaoCuidador.lista(indicado: i, agentes: ags, canais: [c]).map(\.id) }
        let todos = ["geral", "agente:arquiteto", "agente:depurador", "canal:\(c.id)"]
        #expect(ids("geral") == todos && ids("sumiu") == todos)
        for i in todos { #expect(ids(i).first == i && Set(ids(i)) == Set(todos) && ids(i).count == todos.count) }
        // O agente novo só entra na lista quando foi a indicação; fora dela, tem o próprio botão.
        #expect(ids("criar") == ["criar"] + todos)
        #expect(OpcaoCuidador.lista(indicado: "", agentes: ags, canais: [])[1].detalhe == "Só lê. Linha um")
    }
}
