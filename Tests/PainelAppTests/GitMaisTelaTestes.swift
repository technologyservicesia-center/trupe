import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Trocar de ramo, descartar, guardar de lado, desfazer e pedir a revisão, pela tela do Git.
extension RolagemTestes {
    private func aberta(_ l: Double = 960, _ a: Double = 640, claro: Bool = temaDaRodada == .light) async throws -> (ModeloPainel, EspacoProjeto, NSWindow, NSView) {
        let r = try await abrirLoja(l, a, claro: claro), f = r.1.ferramentas
        f.atual = .git; try await esperarLoja("o git") { f.git != nil && f.mudanca != nil }; return r
    }
    private func git(_ e: EspacoProjeto, _ a: String...) throws -> String { try rodarNaLoja("/usr/bin/git", a, e.pasta).trimmingCharacters(in: .newlines) }
    private func ler(_ e: EspacoProjeto, _ n: String) -> String? { try? String(contentsOf: e.pasta.appending(path: n), encoding: .utf8) }
    private func mudancas(_ e: EspacoProjeto) -> Set<String> { Set((e.ferramentas.git?.mudancas ?? []).map(\.caminho)) }
    /// O botão da pergunta, como a janelinha faz.
    private func sim(_ m: ModeloPainel, _ acao: String) async throws {
        try await esperarLoja("a pergunta \(acao)") { m.pergunta != nil }; let p = try #require(m.pergunta); #expect(p.acao == acao); m.fecharPergunta(); p.fazer()
    }
    private func parado(_ e: EspacoProjeto) async throws { try await pausarLoja(100); try await esperarLoja("o git terminar") { e.ferramentas.fazendo == nil }; await e.ferramentas.olharGit(); await e.gitMais.olhar() }
    /// Grava o que a loja tem de mudado, para a pasta ficar limpa.
    private func limpar(_ e: EspacoProjeto) async throws { _ = try git(e, "add", "-A"); _ = try git(e, "commit", "-qm", "Desconto no total"); await e.ferramentas.olharGit() }
    /// O `gh` de mentira, que também cria: anota cada chamada numa linha.
    private func ghQueCria(_ m: ModeloPainel, falha: String? = nil) throws {
        let cria = falha.map { "echo '\($0)' >&2; exit 1" } ?? "cat > '\(m.casa.path)/corpo'; echo https://github.com/exemplo/loja/pull/8"
        _ = try programaDaLoja(m.casa, "gh", "echo \"$*\" >> '\(m.casa.path)/gh.log'\ncase \"$1 $2\" in\n'repo view') echo '{\"defaultBranchRef\":{\"name\":\"main\"}}';;\n'pr create') \(cria);;\n'pr list') cat '\(m.casa.path)/pr.json';;\n'run list') cat '\(m.casa.path)/run.json';;\nesac\n")
    }
    private func chamadas(_ m: ModeloPainel) -> [String] { ((try? String(contentsOf: m.casa.appending(path: "gh.log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

    @Test func fotosGitMaisEscuro960() async throws { try await fotosGitMais(false, 960) }
    @Test func fotosGitMaisEscuro1900() async throws { try await fotosGitMais(false, 1900) }
    @Test func fotosGitMaisClaro960() async throws { try await fotosGitMais(true, 960) }
    @Test func fotosGitMaisClaro1900() async throws { try await fotosGitMais(true, 1900) }
    private func fotosGitMais(_ claro: Bool, _ l: Double) async throws {
        guard ProcessInfo.processInfo.environment["FOTOS"] != nil else { return }
        let s = "git-\(Int(l))-\(claro ? "claro" : "escuro")", (m, e, w, h) = try await aberta(l, l == 960 ? 640 : 1054, claro: claro), f = e.ferramentas, k = e.gitMais; try ghQueCria(m)
        try await esperarLoja("a diferença") { f.diferencas != nil }; try await pausarLoja(500); try foto(h, "\(s)-1-mudou")
        for n in ["ajuste-do-menu", "feat/relatorio-de-vendas-por-mes", "conserto-do-frete"] { _ = try git(e, "branch", n, "main") }; await f.olharGit(); try await pausarLoja(300)
        // O nome do ramo, no alto à esquerda.
        try await clicar(w, l == 960 ? 380 : 420, l == 960 ? 146 : 147); try await pausarLoja(300); #expect(m.listaAberta); try foto(h, "\(s)-2-ramos"); try await clicar(w, l - 40, 400); try await pausarLoja(300)
        m.descartar(try #require(f.git?.mudancas.first), em: e); try await pausarLoja(300); try foto(h, "\(s)-3-descartar"); m.fecharPergunta()
        f.mensagem = "Desconto no total, ainda pela metade"; m.guardarDeLado(em: e); try await pausarLoja(300); try foto(h, "\(s)-4-guardar"); try await sim(m, "Guardar"); try await parado(e)
        for (n, t) in [("README.md", "# Loja\n\nVende de tudo, até aos domingos.\n"), ("src/frete.ts", "export const frete = 12\n")] { try porNaLoja(e.pasta, n, t); await f.olharGit(); m.guardarDeLado(em: e); try await sim(m, "Guardar"); try await parado(e) }
        try await pausarLoja(300); try foto(h, "\(s)-5-nada-mudou")
        k.vendoGuardados = true; k.guardado = k.guardados.last?.id; try await esperarLoja("o guardado") { k.dentro?.count == 5 }; try await pausarLoja(500); try foto(h, "\(s)-6-guardados")
        f.abaGit = .versoes; try await pausarLoja(900); try foto(h, "\(s)-7-versoes"); m.desfazerUltima(em: e); try await esperarLoja("a pergunta") { m.pergunta != nil }; try await pausarLoja(300); try foto(h, "\(s)-8-desfazer"); m.fecharPergunta()
        f.abaGit = .github; try await esperarLoja("o github") { f.pedidos != nil }; k.abrirPedido(f.git!); try await esperarLoja("o destino") { k.destino != nil }; try await pausarLoja(500); try foto(h, "\(s)-9-falta-enviar")
        _ = try git(e, "update-ref", "refs/remotes/origin/ajuste-do-total", "HEAD"); _ = try git(e, "branch", "-q", "--set-upstream-to=origin/ajuste-do-total"); await f.olharGit()
        k.pedido?.texto = "O total aceita um desconto e nunca fica negativo.\n\nPara conferir: abrir um pedido e aplicar 10 de desconto."; try await pausarLoja(400); try foto(h, "\(s)-10-pull-request"); m.criarPedido(em: e); try await pausarLoja(300); try foto(h, "\(s)-11-criar")
        await fecharLoja(m, w)
    }

    @Test func trocaDeRamoPelaLista() async throws {
        let (m, e, w, _) = try await aberta(), f = e.ferramentas
        // Pelo nome do ramo, a lista; pela lista, a pergunta, porque há mudanças por gravar.
        try await clicar(w, 380, 146); try await pausarLoja(); #expect(m.listaAberta); try await clicar(w, 420, 146 + 9 + 6 + 8 + 32 + 15); try await pausarLoja(); #expect(!m.listaAberta)
        #expect(m.pergunta?.destinos.first?.para == "main" && m.pergunta?.texto.contains("5 arquivos mudados") == true)
        // "Cancelar" não troca.
        m.fecharPergunta(); try await parado(e); #expect(try git(e, "branch", "--show-current") == "ajuste-do-total")
        m.trocarRamo("main", em: e); try await sim(m, "Trocar"); try await parado(e); #expect(f.git?.ramo == "main" && f.recadoGit == nil && f.noPrincipal && mudancas(e).contains("src/total.ts") && ler(e, "README.md") == "# Loja\n")
        // Se bate de frente, fica como está e a pessoa sabe por quê.
        try porNaLoja(e.pasta, "README.md", "# Minha loja\n"); await f.olharGit(); m.trocarRamo("ajuste-do-total", em: e); try await sim(m, "Trocar"); try await parado(e); #expect(f.git?.ramo == "main" && f.recadoGit == ErroGit.mudancasNoRamo.localizedDescription && ler(e, "README.md") == "# Minha loja\n")
        // Sem nada por gravar, troca direto.
        _ = try git(e, "stash", "push", "-qu"); await f.olharGit(); m.trocarRamo("ajuste-do-total", em: e); #expect(m.pergunta == nil); try await parado(e); #expect(f.git?.ramo == "ajuste-do-total")
        await fecharLoja(m, w)
    }
    @Test func descartaSoComOSimEPelaLixeira() async throws {
        let (m, e, w, _) = try await aberta(), f = e.ferramentas, fm = FileManager.default, marca = "// \(UUID())\n"
        try porNaLoja(e.pasta, "src/total.ts", marca); await f.olharGit(); f.mudanca = "src/total.ts"; try await pausarLoja()
        // O botão fica ao lado de "Abrir no editor".
        try await clicar(w, 760, 88 + 40 + 53 + 12 + 32 + 14 + 18); #expect(m.pergunta?.acao == "Descartar" && m.pergunta?.perigo == true && m.pergunta?.destinos.first?.para == "Lixeira"); m.fecharPergunta(); try await parado(e); #expect(ler(e, "src/total.ts") == marca)
        m.descartar(try #require(f.git?.mudancas.first { $0.caminho == "src/total.ts" }), em: e); try await sim(m, "Descartar"); try await parado(e)
        #expect(ler(e, "src/total.ts")?.contains("itens.reduce((a, b) => a + b, 0)") == true && f.recadoGit == nil && !mudancas(e).contains("src/total.ts"))
        // Foi para a Lixeira de mentira dos testes, inteiro.
        let lixo = try #require(try fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("trupe-lixeira-") && (try? String(contentsOf: $0, encoding: .utf8)) == marca }); try fm.removeItem(at: lixo)
        // O apagado volta sem falar em Lixeira.
        m.descartar(try #require(f.git?.mudancas.first { $0.caminho == "velho.txt" }), em: e); #expect(m.pergunta?.perigo == false); try await sim(m, "Recuperar"); try await parado(e); #expect(ler(e, "velho.txt") == "sai\n" && !mudancas(e).contains("velho.txt"))
        await fecharLoja(m, w)
    }
    @Test func guardaDeLadoETrazDeVolta() async throws {
        let (m, e, w, _) = try await aberta(), f = e.ferramentas, k = e.gitMais, antes = ler(e, "src/total.ts")
        #expect(k.guardados.isEmpty); try await clicar(w, 960 - 14 - 50, 88 + 40 + 53 + 12 + 16); #expect(m.pergunta?.acao == "Guardar" && m.pergunta?.destinos.first?.o == "total.ts e mais 4" && m.pergunta?.texto.contains("“.env”") == true); m.fecharPergunta(); try await parado(e); #expect(mudancas(e).count == 5)
        f.mensagem = "Pela metade"; m.guardarDeLado(em: e); try await sim(m, "Guardar"); try await parado(e)
        #expect(mudancas(e).isEmpty && k.guardados.map(\.nome) == ["Pela metade"] && f.mensagem.isEmpty && ler(e, "src/desconto.ts") == nil && f.recadoGit == nil)
        k.vendoGuardados = true; try await esperarLoja("o guardado") { k.dentro != nil }; #expect(Set(k.dentro!.map(\.caminho)) == [".env", "dados/loja.db", "src/desconto.ts", "src/total.ts", "velho.txt"] && !"\(k.dentro!)".contains("inventada-123"))
        // Com algo por gravar, nem pergunta.
        try porNaLoja(e.pasta, "solto.txt", "x"); await f.olharGit(); m.trazerDeVolta(k.guardados[0], em: e); #expect(m.pergunta == nil && f.recadoGit == ErroGit.pastaComMudancas.localizedDescription); try FileManager.default.removeItem(at: e.pasta.appending(path: "solto.txt")); await f.olharGit()
        m.trazerDeVolta(k.guardados[0], em: e); try await sim(m, "Trazer de volta"); try await parado(e); #expect(mudancas(e).count == 5 && k.guardados.isEmpty && !k.vendoGuardados && f.abaGit == .mudancas && ler(e, "src/total.ts") == antes && ler(e, ".env") == "SENHA=inventada-123\n")
        await fecharLoja(m, w)
    }
    @Test func desfazAUltimaEDevolveAMensagem() async throws {
        let (m, e, w, _) = try await aberta(), f = e.ferramentas; try await limpar(e); f.abaGit = .versoes; try await pausarLoja()
        try await clicar(w, 960 - 14 - 50, 88 + 40 + 53 + 12 + 16); try await esperarLoja("a pergunta") { m.pergunta != nil }; #expect(m.pergunta?.destinos.first?.o == "Desconto no total"); try await sim(m, "Desfazer"); try await parado(e)
        #expect(f.git?.versoes.map(\.assunto) == ["Conta o que a loja faz", "Primeira versão da loja"] && f.mensagem == "Desconto no total" && f.abaGit == .mudancas && mudancas(e).count == 5 && ler(e, "src/desconto.ts") == "export const desconto = 10\n")
        // O que a pessoa já escreveu não é trocado.
        f.mensagem = "Outra coisa"; m.desfazerUltima(em: e); try await sim(m, "Desfazer"); try await parado(e); #expect(f.git?.versoes.count == 1 && f.mensagem == "Outra coisa")
        // A que sobrou é a mesma do principal: explica, sem perguntar.
        m.desfazerUltima(em: e); try await esperarLoja("o motivo") { f.recadoGit != nil }; #expect(m.pergunta == nil && f.recadoGit == ErroGit.primeiraVersao.localizedDescription && f.git?.versoes.count == 1)
        await fecharLoja(m, w)
    }
    @Test func criaPullRequestSoDoQueJaFoiEnviado() async throws {
        let (m, e, w, _) = try await aberta(), f = e.ferramentas, k = e.gitMais; try ghQueCria(m); f.abaGit = .github; try await esperarLoja("o github") { f.pedidos != nil }; try await pausarLoja()
        try await clicar(w, 960 - 14 - 50, 88 + 40 + 53 + 12 + 16); #expect(k.pedindo && k.pedido?.titulo == "Conta o que a loja faz"); try await esperarLoja("o destino") { k.destino == "main" }
        // O que foi escrito continua ali ao olhar outro item.
        k.pedido?.texto = "Linha 1\n\"aspas\""; k.pedindo = false; k.abrirPedido(try #require(f.git)); #expect(k.pedido?.texto == "Linha 1\n\"aspas\"")
        // Falta enviar: nem com o sim o GitHub é chamado.
        m.criarPedido(em: e); try await sim(m, "Criar"); try await parado(e); #expect(f.recadoGit == ErroGit.faltaEnviar.localizedDescription && !chamadas(m).contains { $0.hasPrefix("pr create") } && k.pedido != nil)
        _ = try git(e, "update-ref", "refs/remotes/origin/ajuste-do-total", "HEAD")
        m.criarPedido(em: e); #expect(m.pergunta?.trecho == "Conta o que a loja faz\n\nLinha 1\n\"aspas\"" && m.pergunta?.destinos.first?.o == "ajuste-do-total" && m.pergunta?.destinos.first?.para == "main"); m.fecharPergunta(); try await parado(e); #expect(!chamadas(m).contains { $0.hasPrefix("pr create") })
        // Já existe um: o texto continua no formulário.
        try ghQueCria(m, falha: "a pull request for branch \"x\" into branch \"main\" already exists:"); m.criarPedido(em: e); try await sim(m, "Criar"); try await parado(e); #expect(f.recadoGit == ErroGitHub.jaPedido.localizedDescription && k.pedido != nil)
        try ghQueCria(m); m.criarPedido(em: e); try await sim(m, "Criar"); try await esperarLoja("criar") { k.pedido == nil }; try await parado(e)
        #expect(f.recadoGit == nil && !k.pedindo && f.itemGitHub == "8" && chamadas(m).filter { $0.hasPrefix("pr create") }.last == "pr create -R exemplo/loja --head=ajuste-do-total --base=main --title=Conta o que a loja faz --body-file=-")
        #expect(try String(contentsOf: m.casa.appending(path: "corpo"), encoding: .utf8) == "Linha 1\n\"aspas\"" && !chamadas(m).contains { $0.contains("merge") })
        await fecharLoja(m, w)
    }
    /// O que está só no editor vai antes para o disco, e quem divide a pasta com o Claude fica sabendo.
    @Test func salvaAntesEAvisaDoClaude() async throws {
        let (m, e, w, _) = try await aberta(), f = e.ferramentas
        m.abrirArquivo(e.pasta.appending(path: "README.md"), em: e); try await esperarLoja("o arquivo") { e.documento?.caixa != nil }; let d = try #require(e.documento)
        func digitar(_ t: String) throws { let c = try #require(d.caixa?.campo); c.insertText(t, replacementRange: NSRange(location: 0, length: (c.string as NSString).length)) }
        try digitar("# Loja nova\n"); #expect(d.sujo); f.atual = .git; try await pausarLoja()
        let c = try #require(f.git?.mudancas.first { $0.caminho == "src/total.ts" })
        for f in [{ m.trocarRamo("main", em: e) }, { m.descartar(c, em: e) }, { m.guardarDeLado(em: e) }, { m.desfazerUltima(em: e) }] as [@MainActor () -> Void] { f(); #expect(m.pergunta?.acao == "Salvar e continuar"); m.fecharPergunta() }
        #expect(d.sujo && ler(e, "README.md") == "# Loja\n\nVende de tudo.\n")
        // O Claude numa pasta de dentro deste projeto conta; um que está parado, ou em Projetos, não.
        let geral = Canal(titulo: "Geral", agente: nil, pasta: m.pastaProjetos.path), daqui = Canal(titulo: "Da loja", agente: nil, pasta: e.pasta.appending(path: "src").path); m.canais += [geral, daqui]; m.estado(geral.id).trabalhando = true
        m.guardarDeLado(em: e); try await sim(m, "Salvar e continuar"); try await esperarLoja("a segunda pergunta") { m.pergunta != nil }; #expect(!d.sujo && ler(e, "README.md") == "# Loja nova\n" && m.pergunta?.texto.contains("O Claude está") == false); m.fecharPergunta()
        m.estado(daqui.id).trabalhando = true; m.guardarDeLado(em: e); #expect(m.pergunta?.texto.contains("O Claude está trabalhando nesta pasta agora, em “Da loja”") == true); try await sim(m, "Guardar"); try await parado(e)
        // O editor acompanha o que voltou ao disco, e com o Claude aqui até a troca sem mudanças pergunta.
        #expect(mudancas(e).isEmpty); try await esperarLoja("o editor") { d.caixa?.texto == "# Loja\n\nVende de tudo.\n" }; m.trocarRamo("main", em: e); #expect(m.pergunta?.acao == "Trocar"); m.fecharPergunta()
        // Um arquivo que também mudou no disco pede a escolha da pessoa, e nada anda.
        try digitar("# Meu\n"); try porNaLoja(e.pasta, "README.md", "# De fora\n"); m.guardarDeLado(em: e); try await sim(m, "Salvar e continuar"); try await esperarLoja("o recado") { f.recadoGit != nil }; #expect(m.pergunta == nil && ler(e, "README.md") == "# De fora\n" && d.sujo)
        for c in [geral, daqui] { m.estado(c.id).trabalhando = false }
        await fecharLoja(m, w)
    }
}
