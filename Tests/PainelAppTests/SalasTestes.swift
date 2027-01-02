import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Os pedidos de 29/12: menus no visual da Trupe, pesquisa nos canais, salas que desligam e instalação ao abrir.
extension RolagemTestes {
    private func pausa(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    private func ate(_ c: () -> Bool) async throws { for _ in 0..<250 { if c() { return }; try await pausa(20) }; Issue.record("não aconteceu a tempo") }
    private func escrever(_ w: NSWindow, _ t: String) async throws {
        let e = try await cursor(w); e.selectAll(nil); e.insertText(t, replacementRange: e.selectedRange()); try await pausa()
    }
    // MARK: menus

    @Test func permissoesAbremAListaDaTrupe() async throws {
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; let id = m.canais[0].id; m.tela = .canal(id)
        let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }
        #expect(!m.menuAberto); try await clicar(w, 970, 56); #expect(m.menuAberto && m.algoPorCima); try foto(h, "permissoes")
        // Escolher muda e fecha.
        try await clicar(w, 940, 198); #expect(m.canal(id)?.modo == .planejar && !m.menuAberto)
        // Clicar fora fecha sem mudar nada.
        try await clicar(w, 970, 56); #expect(m.menuAberto); try await clicar(w, 700, 350); #expect(!m.menuAberto && m.canal(id)?.modo == .planejar)
        // Trocar de conversa com a lista aberta não deixa o app travado, achando que há algo por cima.
        try await clicar(w, 970, 56); #expect(m.menuAberto); m.tela = .inicio; try await pausa(); #expect(!m.menuAberto)
    }
    @Test func senhasAbremNaListaDaTrupe() async throws {
        let m = try modelo(canais: 1); m.logado = true; m.abertura = false; let id = m.canais[0].id; m.tela = .canal(id)
        for i in 0..<3 { m.acessos.append(Acesso(nome: "ACESSO_CHAVE_\(i)", descricao: "Teste \(i)")) }
        let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }
        try await clicar(w, 760, 56); #expect(m.menuAberto); try foto(h, "senhas")
        // Marcar não fecha: dá para escolher várias.
        try await clicar(w, 722, 190); #expect(m.menuAberto && m.canal(id)?.acessos.count == 1)
        try await clicar(w, 700, 660); #expect(!m.menuAberto && m.canal(id)?.acessos.count == 1)
    }
    private func comProjetos() throws -> ModeloPainel {
        let m = try modelo(canais: 1); m.logado = true; m.abertura = false
        for i in 0..<14 { try FileManager.default.createDirectory(at: m.pastaProjetos.appending(path: "projeto-\(i)"), withIntermediateDirectories: true) }
        m.recarregar(); return m
    }
    /// Sem lugar embaixo, a lista abre para cima, sem cobrir o botão. Com muitas opções, rola.
    @Test func listaSemLugarAbreParaCima() async throws {
        let m = try comProjetos(); m.tela = .tarefas; m.novaTarefa()
        let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }
        try await clicar(w, 680, 575); #expect(m.menuAberto); try foto(h, "projetos-lista")
        // A segunda linha é o primeiro projeto.
        try await clicar(w, 680, 280); #expect(!m.menuAberto && m.agenda.rascunho?.projeto.hasPrefix("projeto-") == true)
    }
    /// A janelinha do canal novo está por cima do app, e a lista dela, por cima da janelinha.
    @Test func listaAbreDentroDaJanelinha() async throws {
        let m = try comProjetos(); m.novoCanal = true
        let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }
        try await escrever(w, "Arrume o relatório"); try await clicar(w, 773, 652); try await pausa(1500); try foto(h, "novo-canal")
        try await clicar(w, 600, 607); #expect(m.menuAberto); try foto(h, "novo-canal-lista")
        // Com a lista aberta, o Enter não cria o canal, e o Esc fecha só a lista.
        func tecla(_ c: String, _ n: UInt16) async throws { let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: n)); if !w.performKeyEquivalent(with: e) { w.sendEvent(e) }; try await pausa() }
        try await tecla("\r", 36); #expect(m.canais.count == 1 && m.novoCanal && m.menuAberto)
        try await tecla("\u{1b}", 53); #expect(!m.menuAberto && m.novoCanal && m.canais.count == 1)
        // Sem a lista, os dois voltam a valer.
        try await tecla("\r", 36); #expect(!m.novoCanal && m.canais.count == 2); m.novoCanal = true; try await pausa(); try await tecla("\u{1b}", 53); #expect(!m.novoCanal); await m.fecharTudo()
    }
    /// Um `Menu`, `Picker` ou `.popover` abre uma janelinha do macOS por cima da Trupe.
    @Test func nenhumaTelaUsaMenuDoSistema() throws {
        let raiz = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/PainelApp")
        for u in try FileManager.default.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil) where u.pathExtension == "swift" {
            for (i, l) in try String(contentsOf: u, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !l.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                #expect(!l.contains(/\bMenu ?[({]|\bPicker\(|\.popover\(|\.contextMenu|\.confirmationDialog\(|\.alert\(|\.sheet\(|NSAlert\(/), "\(u.lastPathComponent):\(i + 1)")
            }
        }
    }

    // MARK: pesquisa

    @Test func pesquisaEmCimaDosCanais() async throws {
        let m = try modelo(canais: 4); m.logado = true; m.abertura = false
        m.canais[0].titulo = "Notas da clínica"; m.canais[1] = Canal(titulo: "Relatório", agente: "testador", pasta: "/tmp/clinica-sul"); m.canais[2].titulo = "Clínica antiga"; m.canais[2].arquivado = Date()
        m.canais[3].titulo = "Outro assunto"
        var v = Canal(titulo: "Clínica em vídeo", agente: Videos.agente, pasta: "/tmp"); v.video = PedidoVideo(referencia: "r", arquivo: "/x.mp4"); m.canais.append(v)
        // Sem acento serve, pelo nome, pelo agente ou pelo projeto. A arquivada vem à parte; a criação do Marketing, não.
        let a = m.pesquisarConversas("clinica"); #expect(Set(a.menu.map(\.titulo)) == ["Notas da clínica", "Relatório"] && a.guardadas.map(\.titulo) == ["Clínica antiga"])
        #expect(m.pesquisarConversas("TESTADOR").menu.map(\.titulo) == ["Relatório"] && m.pesquisarConversas("").menu.isEmpty && m.pesquisarConversas("zzz") == ([], []))
        let (w, h) = try await janela(Raiz().environment(m), 1100, 860); defer { w.close() }
        try await clicar(w, 120, 503); try await escrever(w, "clinica"); try foto(h, "canais-pesquisa")
        // O Enter abre a primeira, mesmo arquivada, sem tirá-la de lá.
        try await escrever(w, " antiga"); w.sendEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))); try await pausa()
        let guardada = try #require(m.canais.first { $0.titulo == "Clínica antiga" }); #expect(m.tela == .canal(guardada.id) && guardada.arquivado != nil)
        // O x limpa e a lista inteira volta: a primeira linha volta a ser a conversa mais recente.
        try await clicar(w, 243, 503); try await clicar(w, 120, 553); #expect(m.tela == .canal(try #require(m.conversas.sorted { $0.atualizado > $1.atualizado }.first).id))
        try await clicar(w, 120, 503); try await escrever(w, "zzz"); try foto(h, "canais-nada")
    }

    // MARK: salas

    @Test func salaDesligadaSomeDoMenuEFicaGuardada() async throws {
        let m = try modelo(canais: 1); m.logado = true; m.abertura = false; m.configuracoes = true; m.tela = .marketing
        let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }
        try foto(h, "ajustes-700")
        // Desligar a sala em que a pessoa está volta para o começo.
        m.ligarMarketing(false); #expect(m.tela == .inicio && m.aviso == nil); m.ligarCodigo(false); m.configuracoes = false; try await pausa(); try foto(h, "sem-salas")
        #expect(m.armazem.salas() == SalasLigadas(marketing: false, codigo: false))
        // No lugar do Marketing, a quarta linha passa a ser a das tarefas.
        try await clicar(w, 120, 256); #expect(m.tela == .tarefas)
        // Sem a sala, a conversa perde o botão que levava a ela.
        let id = m.canais[0].id; m.tela = .canal(id); try await pausa(); try foto(h, "conversa-sem-codigo"); try await clicar(w, 837, 56); try await pausa(); #expect(m.tela == .canal(id)); m.listaAberta = false
        m.ligarCodigo(true); m.ligarMarketing(true); m.tela = .inicio; try await pausa(); try await clicar(w, 120, 256); #expect(m.tela == .marketing && m.armazem.salas() == SalasLigadas())
    }
    /// Nada some com trabalho no meio.
    @Test func salaOcupadaNaoDesliga() async throws {
        let m = try modelo(canais: 0); let p = m.pastaProjetos.appending(path: "loja"); try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        try Data("oi".utf8).write(to: p.appending(path: "a.txt")); m.tela = .codigo; m.abrirProjeto(ProjetoCodigo(nome: "loja", pasta: p))
        let e = try #require(m.codigo.aberto); #expect(await e.abrir(p.appending(path: "a.txt"), linha: nil, aceito: true))
        let d = try #require(e.documento); try await ate { d.caixa != nil }; try #require(d.caixa).campo.insertText("novo ", replacementRange: NSRange(location: NSNotFound, length: 0)); try await ate { d.sujo }
        m.ligarCodigo(false); #expect(m.salas.codigo && m.tela == .codigo && m.aviso?.contains("a.txt") == true && !m.codigo.espacos.isEmpty); m.aviso = nil
        _ = await m.salvar(d, em: e); m.ligarCodigo(false)
        #expect(!m.salas.codigo && m.tela == .inicio && m.codigo.espacos.isEmpty && m.codigo.aberto == nil && m.aviso == nil)
        m.marketing.criando = true; m.ligarMarketing(false); #expect(m.salas.marketing && m.aviso?.contains("criação em andamento") == true)
        m.aviso = nil; m.marketing.criando = false; m.ligarMarketing(false); #expect(!m.salas.marketing && m.aviso == nil)
    }

    // MARK: instalação ao abrir

    private func novo(_ p: Pecas, claude: Bool = true) throws -> ModeloPainel {
        let b = try modelo(canais: 0)
        return try ModeloPainel(casa: b.casa, raiz: b.casa.appending(path: "dados"), base: b.casa.appending(path: "Cerebro"), pastaAgentes: b.pastaAgentes, executavel: claude ? b.executavel : nil, cofre: CofreTeste(), preparador: p.preparador)
    }
    /// Antes, a pessoa precisava entrar no Marketing para a instalação começar.
    @Test func aoAbrirInstalaSozinhoSemEntrarNoMarketing() async throws {
        let p = Pecas(prontas: [.claude, .uv], quebra: []), m = try novo(p); m.abertura = false
        let (w, _) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        try await ate { m.marketing.conferido && !m.marketing.preparando }
        // O editor é da pasta da pessoa e continua esperando o clique dela.
        #expect(m.tela == .inicio && p.feitas == [.node, .ffmpeg, .links, .navegador, .hyperframes, .agentes] && m.marketing.erros.isEmpty)
        await m.fecharTudo()
    }
    @Test func marketingDesligadoSoTrazOClaude() async throws {
        let p = Pecas(prontas: [], quebra: []), m = try novo(p); m.ligarMarketing(false); await m.conectar()
        try await ate { m.marketing.conferido && !m.marketing.preparando }
        #expect(p.feitas == [.claude]); m.ligarMarketing(true)
        try await ate { !m.marketing.preparando && p.feitas.count > 1 }; #expect(p.feitas.dropFirst().first == .uv && !p.feitas.contains(.editor)); await m.fecharTudo()
    }
    /// Num Mac novo, o menu diz o que está acontecendo em vez de oferecer um "Entrar" que não funciona.
    @Test func macSemOClaudeExplicaETentaDeNovo() async throws {
        let p = Pecas(prontas: [.uv, .node, .ffmpeg, .links, .navegador, .hyperframes, .agentes, .editor], quebra: [.claude]), m = try novo(p, claude: false); m.abertura = false
        let (w, h) = try await janela(Raiz().environment(m), 960, 860); defer { w.close() }
        try await ate { !m.marketing.erros.isEmpty && !m.marketing.preparando }; try await pausa()
        #expect(m.executavel == nil && m.aviso == nil); try foto(h, "sem-claude")
        p.consertar(); try await clicar(w, 90, 850); try await ate { p.feitas.count == 2 && !m.marketing.preparando }; #expect(m.marketing.erros.isEmpty)
        await m.fecharTudo()
    }
    /// O Claude Code falhou e o resto continua chegando: o motivo e o botão aparecem já, e o clique vale.
    @Test func claudeQueFalhouApareceEnquantoORestoChega() async throws {
        let b = try modelo(canais: 0), v = Vagar(); v.quebra = [.claude]
        let m = try ModeloPainel(casa: b.casa, raiz: b.casa.appending(path: "dados"), base: b.casa.appending(path: "Cerebro"), pastaAgentes: b.pastaAgentes, executavel: nil, cofre: CofreTeste(), preparador: v.preparador); m.abertura = false
        let (w, h) = try await janela(Raiz().environment(m), 960, 860); defer { w.close() }
        try await ate { m.marketing.instalando == .uv }; try await pausa(); try foto(h, "sem-claude-chegando"); #expect(m.marketing.preparando && m.marketing.erros[.claude] != nil)
        v.quebra = []; try await clicar(w, 90, 850); #expect(m.marketing.denovo); v.soltar = true; try await ate { !m.marketing.preparando }
        #expect(v.feitas.filter { $0 == .claude }.count == 2 && m.marketing.erros.isEmpty && m.marketing.faltam == [.editor]); await m.fecharTudo()
    }
    @Test func desligarEReligarNoMeioDaInstalacao() async throws {
        let v = Vagar(), b = try modelo(canais: 0), m = try ModeloPainel(casa: b.casa, raiz: b.casa.appending(path: "dados"), base: b.casa.appending(path: "Cerebro"), pastaAgentes: b.pastaAgentes, executavel: b.executavel, cofre: CofreTeste(), preparador: v.preparador)
        Task { await m.prepararMac() }; try await ate { m.marketing.instalando == .uv && m.marketing.tarefa != nil }
        m.ligarMarketing(false); m.ligarMarketing(true); v.soltar = true; try await ate { m.marketing.faltam == [.editor] && !m.marketing.preparando }; #expect(m.salas.marketing && m.marketing.erros.isEmpty); await m.fecharTudo()
    }
    /// O programa chegou por fora, pelo Terminal: o botão o encontra.
    @Test func claudeInstaladoPorForaEEncontrado() async throws {
        let m = try novo(Pecas(prontas: Set(PecaPreparo.allCases), quebra: []), claude: false); await m.prepararMac()
        let fixo = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"].contains { FileManager.default.isExecutableFile(atPath: $0) }; #expect(fixo || m.executavel == nil)
        let u = m.casa.appending(path: ".local/bin/claude"); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("#!/bin/sh\nexit 1\n".utf8).write(to: u); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        await m.prepararMac(denovo: true); #expect(m.executavel != nil); await m.fecharTudo()
    }
    /// Reabrir a janela não baixa de novo o que falhou.
    @Test func reabrirAJanelaNaoRepeteADescarga() async throws {
        let p = Pecas(prontas: Set(PecaPreparo.allCases).subtracting([.hyperframes]), quebra: [.hyperframes]), m = try novo(p)
        for _ in 0..<3 { await m.conectar(); try await ate { m.marketing.conferido && !m.marketing.preparando } }; #expect(p.feitas == [.hyperframes]); await m.fecharTudo()
    }
    @Test func marketingDesligadoSomeDoWorldEComMensagemOCodigoFica() async throws {
        let m = try modelo(canais: 1); var v = Canal(titulo: "Vídeo", agente: Videos.agente, pasta: "/tmp"); v.video = PedidoVideo(referencia: "r", arquivo: "/x.mp4"); m.canais.append(v); await m.prepararMac()
        #expect(m.fichas.contains { $0.id == Videos.agente }); m.ligarMarketing(false); #expect(!m.fichas.contains { $0.id == Videos.agente } && !m.salas.marketing)
        let p = m.pastaProjetos.appending(path: "loja"); try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true); m.abrirProjeto(ProjetoCodigo(nome: "loja", pasta: p)); let e = try #require(m.codigo.aberto)
        e.ferramentas.mensagem = "Arruma o total"; m.ligarCodigo(false); #expect(m.salas.codigo && m.aviso?.contains("“loja”") == true); m.aviso = nil; e.ferramentas.mensagem = " "; m.ligarCodigo(false); #expect(!m.salas.codigo); await m.fecharTudo()
    }

    // MARK: três pontinhos

    /// Do envio até o texto aparecer. Com um pedido na tela, quem precisa agir é a pessoa.
    @Test func tresPontinhosAteOTextoChegar() async throws {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false; let l = m.canais.map(\.id); m.tela = .canal(l[0]); #expect(!m.estado(l[0]).digitando)
        let (w, h) = try await janela(Raiz().environment(m), 1100, 700); defer { w.close() }
        m.enviar("espera um pouco", para: l[0]); #expect(m.estado(l[0]).digitando); try await pausa(600); #expect(m.estado(l[0]).digitando); try foto(h, "digitando")
        // Eles se mexem: em um segundo aparecem pelo menos três desenhos diferentes.
        var vistos = Set<Data>(); for _ in 0..<12 { vistos.insert(try pontinhos(h)); try await pausa(80) }; #expect(vistos.count >= 3, "\(vistos.count)")
        m.parar(l[0]); try await ate { !m.estado(l[0]).ocupado }; #expect(!m.estado(l[0]).digitando); try await pausa(); let parado = try pontinhos(h); try await pausa(200); #expect(try pontinhos(h) == parado)
        m.enviar("permissao", para: l[1]); #expect(m.estado(l[1]).digitando); try await ate { !m.estado(l[1]).pedidos.isEmpty }; #expect(!m.estado(l[1]).digitando && m.estado(l[1]).trabalhando)
        m.enviar("Oi", para: l[2]); var antes = true; try await ate { let e = m.estado(l[2]); if e.digitando && !e.parcial.isEmpty { antes = false }; return !e.ocupado }; #expect(antes && !m.estado(l[2]).digitando && m.estado(l[2]).itens.last?.tipo == .claude)
        #expect((0..<10).map { BolhaDigitando.alto(Double($0) * 0.18 + 0.01) } == [0, 1, 2, 3, 4, 0, 1, 2, 3, 4]); await m.fecharTudo()
    }
    /// O pedaço da conversa em que a resposta vai aparecer.
    private func pontinhos(_ h: NSView) throws -> Data {
        let r = NSRect(x: 270, y: 88, width: 400, height: 540), b = try #require(h.bitmapImageRepForCachingDisplay(in: r)); h.cacheDisplay(in: r, to: b); return try #require(b.tiffRepresentation)
    }
}
/// Instala devagar, até o teste soltar.
private final class Vagar: @unchecked Sendable {
    private let trava = NSLock(); private var prontas: Set<PecaPreparo> = [], chamadas: [PecaPreparo] = [], livre = false, ruins: Set<PecaPreparo> = []
    var feitas: [PecaPreparo] { trava.withLock { chamadas } }
    var soltar: Bool { get { trava.withLock { livre } } set { trava.withLock { livre = newValue } } }
    var quebra: Set<PecaPreparo> { get { trava.withLock { ruins } } set { trava.withLock { ruins = newValue } } }
    var preparador: Preparador {
        Preparador(faltando: { PecaPreparo.allCases.filter { p in !self.trava.withLock { self.prontas.contains(p) } } }, instalar: { p in
            self.trava.withLock { self.chamadas.append(p) }; if self.quebra.contains(p) { throw ErroPreparo.internet }
            while p != .claude, !self.soltar { try await Task.sleep(for: .milliseconds(10)) }
            _ = self.trava.withLock { self.prontas.insert(p) }
        })
    }
}
