import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

extension RolagemTestes {
    private func velho(_ m: ModeloPainel, _ i: Int, dias: Double) { m.canais[i].atualizado = Date().addingTimeInterval(-86400 * dias) }

    @Test func conversaParadaVaiParaArquivadasEVolta() async throws {
        let m = try modelo(canais: 5)
        _ = try RascunhoAgente(nome: "agente-0", descricao: "Teste", instrucoes: "Teste", podeEditar: false, completo: false).salvar(em: m.pastaAgentes); m.recarregar()
        #expect(m.fichas.contains { $0.id == "agente-0" })
        for (i, d) in [100.0, 100, 100, 100, 2].enumerated() { velho(m, i, dias: d) }
        // A que está aberta e a que tem mensagem escrita pela metade não entram.
        m.tela = .canal(m.canais[1].id); m.estado(m.canais[2].id).rascunho = "quase"
        await m.procurarLixo()
        #expect(m.faxina.achados.map(\.nome).sorted() == ["Canal 0", "Canal 3"] && m.fichaFaxineira.situacao == .esperando)
        // Depois da busca, a pessoa voltou a usar uma delas.
        m.canais[3].atualizado = Date()
        await m.limpar(m.faxina.marcados)
        #expect(m.ativos.map(\.titulo) == ["Canal 1", "Canal 2", "Canal 3", "Canal 4"] && m.canais.count == 5)
        #expect(!m.fichas.contains { $0.id == "agente-0" } && m.faxina.achados.map(\.nome) == ["Canal 3"])
        #expect(m.armazem.canais().first { $0.titulo == "Canal 0" }?.arquivado != nil)
        m.arquivar(try #require(m.canais.first { $0.titulo == "Canal 0" }).id, false)
        #expect(m.ativos.count == 5 && m.fichas.contains { $0.id == "agente-0" })
    }
    /// As opções vão até o fim da tela, todas à mesma distância. Numa janela baixa, a lista rola.
    @Test func ajustesOcupamATelaToda() async throws {
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; m.tela = .faxina; m.faxina.aba = .ajustes
        for (l, a) in [(1920.0, 1080.0), (960, 640)] {
            let (w, h) = try await janela(Raiz().environment(m), l, a); defer { w.close() }; try await Task.sleep(for: .milliseconds(1500)); try foto(h, "faxina-ajustes-\(Int(l))")
            func chaves(_ v: NSView) -> [NSView] { v is NSSwitch ? [v] : v.subviews.flatMap(chaves) }
            // Do alto para baixo, medidas pela janela.
            let ys = chaves(h).map { a - $0.convert($0.bounds, to: nil).midY }.sorted(); #expect(ys.count == TipoLixo.allCases.count + 1)
            // Na janela estreita, uma explicação de duas linhas afasta a chave seguinte.
            if a > 1000 { let vaos = zip(ys.dropFirst(2), ys.dropFirst()).map { $0 - $1 }; #expect((vaos.max() ?? 0) - (vaos.min() ?? 0) < 2, "\(vaos)"); #expect(ys.last! > a - 70 && ys.last! < a - 20, "\(ys)") } else { #expect(ys.last! > a) }
        }
    }
    @Test func escreverTrazAConversaDeVolta() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id
        m.arquivar(id, true); #expect(m.ativos.isEmpty)
        m.enviar("oi", para: id); #expect(m.ativos.map(\.id) == [id])
        await m.fecharTudo()
    }
    @Test func arquivosVaoParaALixeiraSoComOOk() async throws {
        let m = try modelo(canais: 0), pasta = m.casa.appending(path: "Library/Logs/App")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        let arquivo = pasta.appending(path: "x.log"); try Data(repeating: 1, count: 5000).write(to: arquivo)
        for u in [arquivo, pasta] { try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-90 * 86400)], ofItemAtPath: u.path) }
        await m.procurarLixo()
        #expect(m.faxina.achados.map(\.nome) == ["App"] && FileManager.default.fileExists(atPath: arquivo.path))
        m.faxina.fora = [m.faxina.achados[0].id]
        #expect(m.faxina.marcados.isEmpty)
        let lixo = m.casa.appending(path: "lixo")
        await m.limpar(m.faxina.achados) { try FileManager.default.moveItem(at: $0, to: lixo) }
        #expect(FileManager.default.fileExists(atPath: lixo.appending(path: "x.log").path) && m.faxina.achados.isEmpty && m.faxina.recado?.contains("Lixeira") == true)
    }
    /// Marcar tudo leva também o que está em outra página: a pergunta cita o que foi usado há pouco.
    @Test func perguntaCitaOQueFoiUsadoHaPouco() {
        func a(_ n: String, _ r: Bool) -> Achado { Achado(tipo: .caches, nome: n, alvo: .arquivo(URL(filePath: "/x/\(n)")), tamanho: 1000, usado: .now, recente: r) }
        func p(_ l: [Achado]) -> Pergunta { FaxinaView.pergunta(l) {} }
        #expect(p([a("um", false)]).trecho == nil && p([a("um", false)]).texto == "Nada é apagado de vez.")
        #expect(p([a("um", true)]).texto.hasSuffix("Você usou isto há pouco:") && p([a("um", true), a("dois", false)]).texto.contains("Um deles você usou") && p([a("um", true), a("dois", false)]).trecho == "um")
        #expect(p([a("um", true), a("dois", true)]).texto.contains("2 deles você usou") && p([a("um", true), a("dois", true)]).trecho == "um\ndois")
    }
    /// Num container, o projeto trabalha sem aparecer em nenhum programa do Mac. Parado ou de outra pasta, não segura nada.
    @Test func projetoNumContainerNaoEVarrido() async throws {
        let m = try modelo(canais: 0), fm = FileManager.default
        for n in ["ligada", "desligada"] {
            let p = m.casa.appending(path: "Projetos/\(n)"); try fm.createDirectory(at: p.appending(path: "node_modules/a"), withIntermediateDirectories: true)
            for x in ["package.json", "package-lock.json", "node_modules/a/i.js", "node_modules/a", "node_modules"] {
                let u = p.appending(path: x); if !fm.fileExists(atPath: u.path) { try Data(repeating: 7, count: 9000).write(to: u) }
                try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-90 * 86400)], ofItemAtPath: u.path)
            }
        }
        func c(_ id: String, _ e: String, _ s: String, _ pasta: String) -> String { #"{"ID":"\#(String(repeating: id, count: 64))","Names":"x","Image":"node","State":"\#(e)","Status":"\#(s)","Labels":"com.docker.compose.project.working_dir=\#(pasta)"}"# }
        try Data([c("a", "running", "Up 3 hours", m.casa.path + "/Projetos/ligada/api"), c("b", "exited", "Exited (0) 2 days ago", m.casa.path + "/Projetos/desligada"), c("c", "running", "Up 1 hour", "/outro/desligada")].joined(separator: "\n").utf8).write(to: m.casa.appending(path: "ps.json"))
        m.codigo.programas = (try programaDaLoja(m.casa, "docker", "cat '\(m.casa.path)/ps.json'\n"), nil)
        await m.procurarLixo(); #expect(m.faxina.achados.map(\.nome) == ["desligada · node_modules"])
        // Ligado depois da busca, com a lista aberta: fica também.
        try Data(c("b", "running", "Up 1 second", m.casa.path + "/Projetos/desligada").utf8).write(to: m.casa.appending(path: "ps.json"))
        await m.limpar(m.faxina.achados) { _ in Issue.record("tirou um projeto ligado") }; #expect(m.faxina.achados.count == 1)
    }
    @Test func mudarOsAjustesDescartaAListaAntiga() async throws {
        let m = try modelo(canais: 1); velho(m, 0, dias: 100)
        await m.procurarLixo(); #expect(m.faxina.achados.count == 1 && m.armazem.faxina().ultima != nil)
        m.ajustarFaxina { $0.cada = 15 }; #expect(m.faxina.achados.count == 1)
        m.ajustarFaxina { $0.diasConversas = 180 }; #expect(m.faxina.achados.isEmpty && m.armazem.faxina().diasConversas == 180)
        // Não se limpa sozinha: a busca automática só avisa.
        velho(m, 0, dias: 300); m.ajustarFaxina { $0.ultima = Date().addingTimeInterval(-90 * 86400) }
        await m.faxinaSozinha(); #expect(m.faxina.achados.count == 1 && m.ativos.count == 1)
    }
    /// A pessoa desmarcou um item e deixou a lista aberta: a busca automática não troca nem remarca nada.
    @Test func buscaSozinhaNaoMexeNaListaAberta() async throws {
        let m = try modelo(canais: 3); velho(m, 0, dias: 100); velho(m, 1, dias: 100)
        await m.procurarLixo()
        let guardar = try #require(m.faxina.achados.first { $0.nome == "Canal 0" }).id
        m.faxina.fora = [guardar]
        velho(m, 2, dias: 100); m.ajustarFaxina { $0.ultima = Date().addingTimeInterval(-90 * 86400) }
        await m.faxinaSozinha(); #expect(m.faxina.marcados.map(\.nome) == ["Canal 1"])
        // Quando é a pessoa que procura de novo, o que ela tirou continua de fora.
        await m.procurarLixo(); #expect(Set(m.faxina.marcados.map(\.nome)) == ["Canal 1", "Canal 2"])
    }

    @Test func tituloDoGrupoNaoMarcaOQuePedeConferencia() {
        let f = EstadoFaxina(AjustesFaxina())
        func a(_ n: String) -> Achado { Achado(tipo: .instaladores, nome: n, alvo: .arquivo(URL(filePath: "/x/\(n)")), tamanho: 1, usado: .now) }
        f.achados = [a("Backup.dmg"), a("App.pkg")]; f.fora = ["/x/Backup.dmg"]
        f.alternar(f.achados); #expect(f.marcados.isEmpty)
        f.alternar(f.achados); #expect(f.marcados.map(\.nome) == ["App.pkg"])
    }
    /// O que se refaz e foi usado há pouco vem desmarcado, com o total à vista; o título do grupo marca tudo de uma vez.
    @Test func usadoHaPoucoVemDesmarcado() async throws {
        let m = try modelo(canais: 0), pasta = m.casa.appending(path: "Library/Caches/Homebrew")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true); try Data(count: 6_000_000).write(to: pasta.appending(path: "a.tar"))
        await m.procurarLixo(); #expect(m.faxina.achados.map(\.nome) == ["Homebrew"] && m.faxina.marcados.isEmpty && m.faxina.recado?.hasPrefix("Achei 6 MB. ") == true && m.fichaFaxineira.situacao == .folga)
        m.faxina.alternar(m.faxina.achados); #expect(m.faxina.marcados.count == 1)
        let lixo = m.casa.appending(path: "lixo"); await m.limpar(m.faxina.marcados) { try FileManager.default.moveItem(at: $0, to: lixo) }
        #expect(m.faxina.naLixeira && m.faxina.achados.isEmpty && FileManager.default.fileExists(atPath: lixo.appending(path: "a.tar").path))
    }
    @Test func arquivadaQueRetomaSozinhaVoltaAoMenu() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id
        m.enviar("acorda", para: id)
        for _ in 0..<60 where m.estado(id).ocupado { try await Task.sleep(for: .milliseconds(50)) }
        m.arquivar(id, true); #expect(m.ativos.isEmpty)
        for _ in 0..<60 where m.estado(id).pedidos.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(m.estado(id).pedidos.count == 1 && m.ativos.map(\.id) == [id])
        await m.fecharTudo()
    }
    @Test func avisoApagaQuandoAPessoaDecideManter() async throws {
        let m = try modelo(canais: 2); velho(m, 0, dias: 100); velho(m, 1, dias: 100)
        await m.procurarLixo(); #expect(m.fichaFaxineira.situacao == .esperando)
        m.faxina.fora = Set(m.faxina.achados.map(\.id))
        #expect(m.fichaFaxineira.situacao == .folga)
        // E a busca automática segue funcionando, sem remarcar o que ela decidiu manter.
        m.ajustarFaxina { $0.ultima = Date().addingTimeInterval(-90 * 86400) }
        await m.faxinaSozinha()
        #expect(m.faxina.ajustes.ultima.map { Date().timeIntervalSince($0) < 60 } == true && m.faxina.marcados.isEmpty)
    }
    @Test func listaAcompanhaOQueEFeitoPeloMenu() async throws {
        let m = try modelo(canais: 3); for i in 0..<3 { velho(m, i, dias: 100) }
        let ids = m.canais.map(\.id)
        await m.procurarLixo(); let vista = m.faxina.marcados
        m.arquivar(ids[0], true); m.apagar(ids[1])
        #expect(m.faxina.achados.map(\.alvo) == [.canal(ids[2])])
        await m.limpar(vista)
        #expect(m.faxina.achados.isEmpty && m.faxina.recado == "1 conversa foi para Arquivadas.")
        // Trazida de volta, não é indicada de novo no dia seguinte.
        m.arquivar(ids[2], false); await m.procurarLixo(); #expect(m.faxina.achados.isEmpty)
    }
    @Test func entrarNaContaJaMostraABarrinha() async throws {
        let m = try modelo(canais: 0)
        await m.entrar()
        for _ in 0..<60 where m.uso == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(m.logado == true && m.uso != nil)
    }
    @Test func tituloAntigoPerdeOEmojiAoAbrir() throws {
        let m = try modelo(canais: 1); m.canais[0].titulo = "🧹 Antiga"; try m.armazem.salvar(m.canais)
        let de = try ModeloPainel(casa: m.casa, raiz: m.casa.appending(path: "dados"), base: m.casa.appending(path: "Cerebro"), pastaAgentes: m.pastaAgentes, executavel: nil, cofre: CofreTeste())
        #expect(de.canais.first?.titulo == "Antiga")
    }
    @Test func barraDaSessaoLeEPinta() async throws {
        let m = try modelo(canais: 0)
        await m.lerUso(); #expect(m.uso == nil)   // sem login, não pergunta
        m.logado = true
        await m.lerUso(); #expect(m.uso?.sessao.resta(.now) == 63)
        // Logo em seguida, não abre outro processo.
        m.uso = nil; await m.lerUso(); #expect(m.uso == nil)
        m.lidoUso = .distantPast; await m.lerUso(); #expect(m.uso != nil)
        #expect([100, 95, 50, 4, 0].map(BarraSessao.acesas) == [10, 10, 5, 1, 0])
        #expect(BarraSessao.explicacao(m.uso!, .now).hasPrefix("Resta 63% da sessão do Claude. Renova às"))
        await m.sair(); #expect(m.uso == nil)
    }
    /// A foto da pessoa fica à direita da mensagem dela; o personagem do agente, à esquerda da resposta.
    @Test func fotinhasDoLadoCerto() throws {
        let conta = ContaClaude(nome: "Ana", email: "a@exemplo.com", plano: "Max")
        func laranja(_ v: some View) throws -> (esquerda: Int, direita: Int) {
            let r = ImageRenderer(content: v.frame(width: 400).environment(\.colorScheme, .dark)); let i = try #require(r.cgImage), b = NSBitmapImageRep(cgImage: i)
            func conta(_ xs: Range<Int>) -> Int {
                xs.reduce(0) { n, x in n + (0..<b.pixelsHigh).filter { y in b.colorAt(x: x, y: y)?.usingColorSpace(.sRGB).map { $0.redComponent > 0.75 && $0.blueComponent < 0.45 } == true }.count }
            }
            return (conta(0..<44), conta((b.pixelsWide - 44)..<b.pixelsWide))
        }
        let minha = try laranja(Bolha(item: ItemConversa(.pessoa, "oi"), conta: conta, fantasia: .rei).environment(try modelo(canais: 0)))
        let dele = try laranja(Bolha(item: ItemConversa(.claude, "oi"), conta: conta, fantasia: .rei).environment(try modelo(canais: 0)))
        #expect(minha.direita > 500 && minha.esquerda == 0 && dele.esquerda > 200 && dele.direita == 0)
    }
    @Test func renomearIgnoraVazioETiraEmoji() throws {
        let m = try modelo(canais: 1), id = m.canais[0].id
        m.renomear(id, "   "); #expect(m.canal(id)?.titulo == "Canal 0")
        m.renomear(id, "🎧 Som  da casa"); #expect(m.canal(id)?.titulo == "Som da casa" && m.armazem.canais().first?.titulo == "Som da casa")
    }
    /// Do começo ao fim, em qualquer tamanho de janela, sem sair do quadro.
    @Test(arguments: [(250, 170), (90, 60), (520, 130), (1, 1)]) func cofrePintaEmQualquerTamanho(_ l: Int, _ a: Int) {
        for t in stride(from: 0.0, through: EntradaCofre.duracao, by: 0.25) {
            let q = Quadro(l, a); EntradaCofre.pintar(q, t); #expect(q.imagem() != nil && q[l - 1, a - 1] != 0)
        }
    }
    @Test func cofreAbreETerminaNaTela() async throws {
        let m = try modelo(canais: 0); m.tela = .cerebro
        var acabou = false
        let (w, _) = try await janela(CofreAbrindo { acabou = true }.environment(m), 700, 500); defer { w.close() }
        #expect(!acabou)
        try await Task.sleep(for: .seconds(EntradaCofre.duracao)); #expect(acabou)
    }
}
