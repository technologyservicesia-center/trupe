import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Git, containers, banco e rotas na sala Código. Um projeto inventado, com um Git de verdade numa pasta temporária e programas de mentira no lugar do `docker` e do `gh`.
extension RolagemTestes {
    private func pausa(_ ms: Int = 300) async throws { try await pausarLoja(ms) }
    private func aguardar(_ o: String, _ c: () -> Bool) async throws { try await esperarLoja(o, c) }
    @discardableResult private func rodar(_ exe: String, _ args: [String], _ pasta: URL, _ entrada: String = "") throws -> String { try rodarNaLoja(exe, args, pasta, entrada) }
    private func por(_ p: URL, _ n: String, _ t: String) throws { try porNaLoja(p, n, t) }
    private func programa(_ casa: URL, _ nome: String, _ t: String) throws -> URL { try programaDaLoja(casa, nome, t) }
    private func loja(_ m: ModeloPainel, git: Bool = true) throws -> URL { try criarLoja(m, git: git) }
    private func abrir(_ l: Double = 960, _ a: Double = 640, claro: Bool = temaDaRodada == .light, git: Bool = true, ligado: Bool = true) async throws -> (ModeloPainel, EspacoProjeto, NSWindow, NSView) { try await abrirLoja(l, a, claro: claro, git: git, ligado: ligado) }
    private func fim(_ m: ModeloPainel, _ w: NSWindow) async { await fecharLoja(m, w) }

    /// Uma largura e um tema por nome, para as quatro rodarem ao mesmo tempo.
    @Test func fotosFerramentasEscuro960() async throws { try await fotos(false, 960) }
    @Test func fotosFerramentasEscuro1900() async throws { try await fotos(false, 1900) }
    @Test func fotosFerramentasClaro960() async throws { try await fotos(true, 960) }
    @Test func fotosFerramentasClaro1900() async throws { try await fotos(true, 1900) }
    private func fotos(_ claro: Bool, _ l: Double) async throws {
        guard ProcessInfo.processInfo.environment["FOTOS"] != nil else { return }
        let s = "ferr-\(Int(l))-\(claro ? "claro" : "escuro")", (m, e, w, h) = try await abrir(l, l == 960 ? 640 : 1054, claro: claro), f = e.ferramentas
        try foto(h, "\(s)-1-codigo")
        f.atual = .git; try await aguardar("o git") { f.git != nil && f.diferencas != nil }; try await pausa(500); try foto(h, "\(s)-2-git")
        f.abaGit = .versoes; try await pausa(900); try foto(h, "\(s)-3-versoes"); f.abaGit = .github; try await aguardar("o github") { f.pedidos != nil }; try await pausa(500); try foto(h, "\(s)-4-github"); f.abaGit = .mudancas
        f.atual = .containers; try await aguardar("o docker") { f.registros != nil }; try await pausa(500); try foto(h, "\(s)-5-containers")
        f.atual = .banco; try await pausa(500); try foto(h, "\(s)-6-banco")
        let u = try #require(f.retrato.arquivosBanco.first); await f.abrirBanco(u); f.tabela = "d \(u.path) pedidos"; try await aguardar("os dados") { f.dados != nil }; try await pausa(500); try foto(h, "\(s)-7-dados")
        f.tabela = f.retrato.tabelas.first.map { "t \($0.id)" }; try await pausa(500); try foto(h, "\(s)-8-tabela")
        f.atual = .rotas; try await aguardar("as rotas") { f.rotas != nil }; try await pausa(700); try foto(h, "\(s)-9-rotas")
        await fim(m, w)
    }

    @Test func faixaSoMostraOQueOProjetoTem() async throws {
        let (m, e, w, h) = try await abrir(); let f = e.ferramentas
        #expect(f.retrato.ferramentas == [.codigo, .git, .containers, .banco, .rotas])
        // Um clique na faixa troca de tela, e abrir um arquivo volta para o editor.
        try await clicar(w, 428, 88 + 20); #expect(f.atual == .git); try await clicar(w, 960 - 16, 88 + 20); #expect(f.atual == .rotas); _ = h
        m.abrirArquivo(e.pasta.appending(path: "README.md"), em: e); try await aguardar("o arquivo") { e.documento != nil }; #expect(f.atual == .codigo && m.temAba)
        // Com outra ferramenta à mostra, ⌘W não fecha um arquivo que não se vê.
        f.atual = .rotas; #expect(!m.temAba); m.fecharAbaAberta(); #expect(e.documentos.count == 1)
        // O que some do projeto some da faixa.
        for n in ["src", "docker-compose.yml", ".git", "dados", "package.json"] { try FileManager.default.removeItem(at: e.pasta.appending(path: n)) }
        await f.olharProjeto(); #expect(f.retrato.ferramentas == [.codigo] && f.atual == .codigo)
        await fim(m, w)
    }
    @Test func gravaUmaVersaoSemASenha() async throws {
        let (m, e, w, _) = try await abrir(); let f = e.ferramentas
        f.atual = .git; try await aguardar("o git") { f.git != nil }
        let g = try #require(f.git); #expect(g.ramo == "ajuste-do-total" && g.versoes.map(\.assunto) == ["Conta o que a loja faz", "Primeira versão da loja"] && g.remoto?.pagina?.absoluteString == "https://github.com/exemplo/loja")
        #expect(Set(g.mudancas.map(\.caminho)) == [".env", "dados/loja.db", "src/desconto.ts", "src/total.ts", "velho.txt"])
        // O arquivo de senhas aparece na lista, mas não entra sozinho nem mostra o conteúdo.
        #expect(!f.marcadas.contains { $0.caminho == ".env" }); f.mudanca = ".env"; await f.lerDiferenca(); #expect(f.diferencas?.first?.linhas.isEmpty == true && f.diferencas?.first?.recado != nil)
        for c in g.mudancas where c.caminho == "dados/loja.db" { f.marcar(c, false) }
        f.mensagem = "  "; await f.gravarVersao(); #expect(f.git?.versoes.count == 2)
        f.mensagem = "Desconto no total"; await f.gravarVersao(); #expect(f.recadoGit == nil && f.mensagem.isEmpty)
        #expect(f.git?.versoes.first?.assunto == "Desconto no total" && Set((f.git?.mudancas ?? []).map(\.caminho)) == [".env", "dados/loja.db"])
        #expect(try rodar("/usr/bin/git", ["show", "--name-only", "--format=%an", "HEAD"], e.pasta).split(separator: "\n").map(String.init) == ["Ana", "src/desconto.ts", "src/total.ts", "velho.txt"])
        // O que a pessoa desmarcou continua fora na versão seguinte.
        #expect(f.marcadas.isEmpty); f.mensagem = "Outra"; await f.gravarVersao(); #expect(f.git?.versoes.count == 3 && f.mensagem == "Outra")
        // Um projeto dentro do projeto não entra, e não impede de gravar o resto.
        try por(e.pasta, "vizinho/a.txt", "a\n"); try rodar("/usr/bin/git", ["init", "-q"], e.pasta.appending(path: "vizinho")); try por(e.pasta, "vai.txt", "vai\n"); await f.olharGit()
        #expect(f.git?.mudancas.contains { $0.caminho == "vizinho/" } == true && f.marcadas.map(\.caminho) == ["vai.txt"]); await f.gravarVersao(); #expect(f.recadoGit == nil && f.git?.versoes.first?.assunto == "Outra")
        // Trocar de item nunca mostra o código do anterior.
        f.mudanca = ".env"; await f.lerDiferenca(); f.abaGit = .versoes; f.versao = f.git?.versoes.last?.id; let outra = Task { await f.lerDiferenca() }; await Task.yield(); #expect(f.diferencas == nil); await outra.value; #expect(f.diferencas?.isEmpty == false); f.abaGit = .mudancas
        // No ramo principal, nada é gravado; num ramo novo, sim.
        try rodar("/usr/bin/git", ["checkout", "-q", "main"], e.pasta); await f.olharGit(); #expect(f.noPrincipal)
        f.mensagem = "direto"; for c in f.git?.mudancas ?? [] where c.caminho == "dados/loja.db" { f.marcar(c, true) }; await f.gravarVersao(); #expect(f.recadoGit != nil && f.git?.versoes.count == 1)
        await f.fazerNoGit("Criando…") { try await $0.criarRamo("outro-ajuste") }; #expect(f.git?.ramo == "outro-ajuste" && f.recadoGit == nil)
        await fim(m, w)
    }
    @Test func dockerSoAgeComOSim() async throws {
        let (m, e, w, h) = try await abrir(); let f = e.ferramentas, log = m.casa.appending(path: "docker.log")
        f.atual = .containers; try await aguardar("o docker") { f.registros?.contains("pedido 60") == true }
        guard case .ligado(let l)? = f.docker else { Issue.record("deveria estar ligado"); return }
        #expect(l.map(\.estado) == [.rodando, .parado, .comProblema] && f.registros?.contains("Qwerty") == false)
        try await pausa(); let antes = try String(contentsOf: log, encoding: .utf8); #expect(!antes.contains("inspect") && !antes.contains("stop") && !antes.contains("restart"))
        // O botão pergunta, e o "Cancelar" não faz nada.
        try await clicar(w, 960 - 14 - 30, 88 + 40 + 53 + 14 + 18); #expect(m.pergunta?.acao == "Parar"); try await pausa(); _ = h; m.fecharPergunta(); try await pausa()
        #expect(try !String(contentsOf: log, encoding: .utf8).contains("stop"))
        // Só o "Parar" da pergunta para o container.
        try await clicar(w, 960 - 14 - 30, 88 + 40 + 53 + 14 + 18); try #require(m.pergunta?.acao == "Parar"); let sim = m.pergunta; m.fecharPergunta(); sim?.fazer(); try await aguardar("parar") { f.ocupado == nil && ((try? String(contentsOf: log, encoding: .utf8)) ?? "").contains("stop") }; #expect(try String(contentsOf: log, encoding: .utf8).contains("stop") && f.recadoDocker == nil)
        await fim(m, w)
        let (n, d, x, _) = try await abrir(ligado: false); d.ferramentas.atual = .containers; try await aguardar("o docker") { d.ferramentas.docker != nil }
        #expect(d.ferramentas.docker == .desligado && d.ferramentas.retrato.servicos.map(\.nome) == ["app", "db", "cache"])
        // A senha escrita no Compose não aparece no trecho.
        let c = await d.ferramentas.trecho("docker-compose.yml", 1, esconder: true); #expect(c.texto.contains("SENHA") && !c.texto.contains("inventada-123")); await fim(n, x)
    }
    @Test func dadosDoBancoSoPorCliqueESomem() async throws {
        let (m, e, w, _) = try await abrir(); let f = e.ferramentas
        f.atual = .banco; try await pausa(); #expect(f.dentro.isEmpty && f.dados == nil && f.retrato.tabelas.map(\.nome).sorted() == ["clientes", "pedidos"])
        let u = try #require(f.retrato.arquivosBanco.first); await f.abrirBanco(u); #expect(f.dentro[u]?.map(\.nome).sorted() == ["clientes", "pedidos"])
        await f.lerDados(u, "pedidos", 2); #expect(f.dados?.total == 120 && f.dados?.linhas.count == 20 && f.dados?.linhas.first == ["101", "Cliente 101", "1010"])
        await f.lerDados(u, "clientes", 0); #expect(f.dados?.linhas == [["1", "Bia", "•••"], ["2", nil, "•••"]])
        f.atual = .codigo; try await pausa(500); #expect(f.dados == nil && f.dentro.isEmpty)
        await fim(m, w)
    }
    @Test func rotaAbreNoEditorNaLinha() async throws {
        let (m, e, w, _) = try await abrir(); let f = e.ferramentas
        f.atual = .rotas; try await aguardar("as rotas") { f.rotas != nil }
        let lidas = f.rotas?.map { "\($0.metodo ?? "") \($0.caminho)" } ?? []
        #expect(lidas == ["GET /api/clientes", "GET /api/pedidos", "POST /api/pedidos", "DELETE /api/pedidos/:id", "GET /api/pedidos/:id", "PUT /api/pedidos/:id", "GET /saude"])
        try await pausa(500); try await clicar(w, 960 - 14 - 50, 88 + 40 + 14 + 18); try await aguardar("o editor") { e.documento != nil }
        #expect(f.atual == .codigo && e.documento?.nome == "servidor.js")
        try await aguardar("o cursor") { w.firstResponder is NSTextView }; let campo = try await cursor(w)
        #expect((campo.string as NSString).substring(to: campo.selectedRange().location).components(separatedBy: "\n").count == 12); await fim(m, w)
    }
}
