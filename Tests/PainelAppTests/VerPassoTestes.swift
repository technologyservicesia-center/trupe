import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O código que abre pelo clique na conversa, o botão do alto e a cena de entrada da sala Código.
extension RolagemTestes {
    private func respira(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    private func espera(_ c: () -> Bool) async throws { for _ in 0..<250 { if c() { return }; try await respira(20) }; Issue.record("demorou demais") }
    private func pediu(_ id: String, _ nome: String, _ e: [String: ValorJSON]) -> String {
        ValorJSON.objeto(["type": .texto("assistant"), "message": .objeto(["content": .lista([.objeto(["type": .texto("tool_use"), "id": .texto(id), "name": .texto(nome), "input": .objeto(e)])])])]).escrito()
    }
    private func voltou(_ id: String, _ pronto: [String: ValorJSON]) -> String {
        ValorJSON.objeto(["type": .texto("user"), "toolUseResult": .objeto(pronto), "message": .objeto(["content": .lista([.objeto(["type": .texto("tool_result"), "tool_use_id": .texto(id), "content": .texto("")])])])]).escrito()
    }
    private func gravar(_ u: URL, _ t: String) throws {
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(t.utf8).write(to: u)
    }
    /// Uma conversa com passos, feita na pasta pessoal, que trata do projeto "loja".
    private func conversa(pasta: String? = nil, cofre: CofreTeste = CofreTeste()) throws -> (ModeloPainel, UUID, URL) {
        let m = try modelo(canais: 2, cofre: cofre); m.logado = true; m.abertura = false; m.codigo.shell = ("/bin/zsh", ["-f"])
        let loja = m.casa.appending(path: "Projetos/loja"), arquivo = loja.appending(path: "src/total.ts")
        let depois = (1...60).map { $0 == 41 ? "export function total(itens: number[]) {" : $0 == 42 ? "  // Soma tudo e tira o desconto" : $0 == 43 ? "  return itens.reduce((a, b) => a + b, 0) - 10" : $0 == 44 ? "}" : "const linha\($0) = \"texto \($0)\"" }
        try gravar(arquivo, depois.joined(separator: "\n") + "\n"); try gravar(m.casa.appending(path: "Projetos/outro/leia.md"), "# Outro\n")
        let trecho = ValorJSON.objeto(["oldStart": .inteiro(40), "newStart": .inteiro(40), "lines": .lista(([" " + depois[39], " " + depois[40], "-  return soma(itens)", "+" + depois[41], "+" + depois[42], " }"]).map { .texto($0) })])
        try gravar(m.casa.appending(path: ".claude/projects/p/sessao-1.jsonl"), [
            pediu("t1", "Bash", ["command": .texto("cd ~/Projetos/loja && npm test -- --watch=false\necho \"pronto\""), "description": .texto("Rodar os testes da loja")]),
            voltou("t1", ["stdout": .texto("✓ total soma os itens (3 ms)\n✓ total tira o desconto\n\nTests: 2 passed\nentrou como Zebra-2024x agora"), "stderr": .texto("")]),
            pediu("t2", "Edit", ["file_path": .texto(arquivo.path), "old_string": .texto("a"), "new_string": .texto("b")]), voltou("t2", ["structuredPatch": .lista([trecho])]),
            pediu("t3", "Read", ["file_path": .texto(loja.appending(path: ".env").path)]), voltou("t3", ["file": .objeto(["content": .texto("SENHA=inventada-123")])]),
        ].joined(separator: "\n"))
        var c = Canal(titulo: "Loja", agente: nil, pasta: pasta ?? m.casa.path, acessos: ["ACESSO_LOJA"]); c.sessao = "sessao-1"; c.fantasia = "pirata"
        cofre.guardar("Zebra-2024x", nome: "ACESSO_LOJA")
        m.canais.append(c)
        m.estado(c.id).itens = [ItemConversa(.pessoa, "Conserta o total"), ItemConversa(.ferramenta, "Bash", detalhe: "Rodar os testes da loja", passo: "t1"), ItemConversa(.ferramenta, "Edit", detalhe: arquivo.path),
                                ItemConversa(.ferramenta, "Read", detalhe: loja.appending(path: ".env").path, passo: "t3"), ItemConversa(.ferramenta, "Bash", detalhe: "Sumiu\nNão deu certo: a pasta não existe", passo: "t99"), ItemConversa(.claude, "Pronto.")]
        return (m, c.id, arquivo)
    }

    @Test func passoMostraOCodigoSemASenha() async throws {
        let (m, id, _) = try conversa(); let itens = m.estado(id).itens
        m.verPasso(itens[1], em: id); #expect(m.passo?.estado == .lendo && m.algoPorCima); try await espera { m.passo?.estado != .lendo }
        guard case .pronto(let p)? = m.passo?.estado else { Issue.record("não abriu"); return }
        #expect(p.partes[0].texto.hasPrefix("cd ~/Projetos/loja") && p.partes[1].texto.contains("2 passed") && !p.partes[1].texto.contains("Zebra"))
        // Retirada da conversa e com o app reaberto, a senha continua escondida.
        m.passo = nil; m.alterar(id) { $0.acessos = [] }; m.estado(id).segredos = []; m.verPasso(itens[1], em: id); try await espera { m.passo?.estado != .lendo }
        guard case .pronto(let s)? = m.passo?.estado else { Issue.record("não abriu"); return }
        #expect(m.canal(id)?.jaLiberados == ["ACESSO_LOJA"] && s.partes[1].texto.contains("entrou como") && !s.partes[1].texto.contains("Zebra"))
        // Fechar no meio para a leitura.
        m.verPasso(itens[1], em: id); let leitura = m.lendoPasso; m.passo = nil; #expect(leitura?.isCancelled == true && m.lendoPasso == nil)
        // Um passo sem número, dos antigos, também abre.
        m.verPasso(itens[2], em: id); try await espera { m.passo?.estado != .lendo }
        guard case .pronto(let q)? = m.passo?.estado else { Issue.record("não abriu"); return }
        #expect(q.linha == 42 && q.partes[0].linhas.map(\.sinal) == [.igual, .igual, .saiu, .entrou, .entrou, .igual])
        // O arquivo de senhas não aparece, e o que o Claude não guarda mais é dito.
        m.verPasso(itens[3], em: id); try await espera { m.passo?.estado != .lendo }
        if case .pronto(let r)? = m.passo?.estado { #expect(r.partes.allSatisfy { $0.linhas.isEmpty }) } else { Issue.record("não abriu") }
        m.verPasso(itens[4], em: id); try await espera { m.passo?.estado != .lendo }
        if case .falta? = m.passo?.estado { #expect(m.passo?.falha == "Não deu certo: a pasta não existe") } else { Issue.record("deveria faltar") }
        // O código não vai para o histórico.
        #expect(m.estado(id).itens == itens)
    }
    @Test func abrirNoCodigoVaiParaALinhaDaMudanca() async throws {
        let (m, id, arquivo) = try conversa()
        m.verPasso(m.estado(id).itens[2], em: id); try await espera { m.passo?.estado != .lendo }
        guard case .pronto(let p)? = m.passo?.estado else { Issue.record("não abriu"); return }
        m.abrirNaSala(p); try await espera { m.codigo.aberto?.documento != nil }
        #expect(m.passo == nil && m.tela == .codigo && m.codigo.aberto?.projeto.nome == "loja" && m.codigo.aberto?.documento?.arquivo.lastPathComponent == arquivo.lastPathComponent)
        // Com a tela à mostra, o cursor cai na linha 42 e o editor recebe o teclado quando a cena acaba.
        let (w, _) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        m.visitas += 1; try await respira(500); #expect(m.codigo.vista != m.visitas); try await apertarPular(w)
        try await espera { w.firstResponder is NSTextView }
        let campo = try await cursor(w); #expect((campo.string as NSString).substring(to: campo.selectedRange().location).components(separatedBy: "\n").count == 42)
        await m.encerrar()
    }
    @Test func botaoDoAltoAchaOProjeto() async throws {
        let (m, id, _) = try conversa()
        #expect(await m.projetoDaConversa(id)?.pasta.lastPathComponent == "loja")
        m.tela = .canal(id); let antes = m.visitas; await m.abrirCodigoDaConversa(id)
        #expect(m.tela == .codigo && m.codigo.aberto?.projeto.nome == "loja" && m.visitas == antes + 1)
        // Numa pasta de dentro do projeto, vale o projeto inteiro.
        let c = try modelo(canais: 1); c.abertura = false
        try gravar(c.casa.appending(path: "Projetos/outro/dentro/a.md"), "x")
        let d = Canal(titulo: "x", agente: nil, pasta: c.casa.appending(path: "Projetos/outro/dentro").path); c.canais.append(d)
        #expect(await c.projetoDaConversa(d.id)?.pasta.lastPathComponent == "outro")
        // Sem nada que diga o projeto, a lista de todos.
        let v = c.canais[0].id; var solta = Canal(titulo: "x", agente: nil, pasta: c.casa.path); solta.sessao = "nao-existe"; c.canais.append(solta)
        #expect(await c.projetoDaConversa(solta.id) == nil); c.tela = .canal(solta.id); await c.abrirCodigoDaConversa(solta.id); #expect(c.tela == .codigo && c.codigo.aberto == nil)
        // Quem já foi para outra conversa não é levado embora.
        c.tela = .canal(v); await c.abrirCodigoDaConversa(solta.id); #expect(c.tela == .canal(v))
        await m.encerrar()
    }

    @Test(arguments: [960.0, 1900]) func cliqueNaConversaAbreOCodigo(_ l: Double) async throws {
        let (m, id, _) = try conversa(); m.tela = .canal(id); let s = "passo-\(Int(l))"
        let (w, h) = try await janela(Raiz().environment(m), l, l == 960 ? 640 : 1054); defer { w.close() }
        try await respira(500); try foto(h, "\(s)-1-conversa")
        // A primeira linha de passo: a conversa encosta embaixo, 251 pontos acima do fim da janela.
        try await clicar(w, 272 + 24 + 54 + 60, h.bounds.height - 283)
        try await espera { m.passo.map { $0.estado != .lendo } ?? false }
        try await respira(500); try foto(h, "\(s)-2-comando")
        m.passo = nil; m.verPasso(m.estado(id).itens[2], em: id); try await espera { m.passo?.estado != .lendo }; try await respira(500); try foto(h, "\(s)-3-mudanca")
        m.verPasso(m.estado(id).itens[4], em: id); try await espera { m.passo?.estado != .lendo }; try await respira(); try foto(h, "\(s)-4-falta")
        // O Esc fecha.
        w.makeKey(); let esc = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        _ = w.performKeyEquivalent(with: esc); try await espera { m.passo == nil }
    }

    @Test func salaCodigoAbreComACena() async throws {
        let (m, _, _) = try conversa()
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        #expect(m.codigo.vista == m.visitas); m.entrarNoCodigo(); #expect(m.codigo.vista != m.visitas)
        for i in 1...6 { try await respira(420); try foto(h, "cena-codigo-\(i)") }
        // Acaba sozinha e mostra a sala.
        try await espera { m.codigo.vista == m.visitas }; try await respira(500); try foto(h, "cena-codigo-7")
        // O Pular encurta.
        m.tela = .inicio; m.entrarNoCodigo(); try await respira(400); #expect(m.codigo.vista != m.visitas)
        try await apertarPular(w); try await respira(200); #expect(m.codigo.vista == m.visitas)
    }
}
