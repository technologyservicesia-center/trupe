import Foundation
import Testing
@testable import PainelCore

/// A Lixeira de mentira: uma pasta ao lado do projeto. Pode recusar, ou fazer algo logo depois de receber o arquivo.
struct LixeiraFalsa: Sendable {
    let pasta: URL
    private var recusa = false, depois: @Sendable () -> Void = {}
    init(_ g: GitDeTeste) throws { pasta = g.p.base.appending(path: "Lixeira"); try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true) }
    func recusando() -> Self { var l = self; l.recusa = true; return l }
    func depois(_ f: @escaping @Sendable () -> Void) -> Self { var l = self; l.depois = f; return l }
    var receber: @Sendable (URL) throws -> Void {
        { [pasta, recusa, depois] u in
            if recusa { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.moveItem(at: u, to: pasta.appending(path: "\(UUID()) \(u.lastPathComponent)")); depois()
        }
    }
    /// O que chegou, pelo nome que tinha.
    var itens: [String: String] { Dictionary(((try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []).map { (String($0.dropFirst(37)), (try? String(contentsOf: pasta.appending(path: $0), encoding: .utf8)) ?? "?") }) { a, _ in a } }
}
extension GitDeTeste {
    func ler(_ n: String) -> String? { try? String(contentsOf: pasta.appending(path: n), encoding: .utf8) }
    func existe(_ n: String) -> Bool { var s = stat(); return lstat(pasta.appending(path: n).path, &s) == 0 }
    /// Tudo o que importa para dizer que nada mudou: a pasta, a lista do Git, as versões e os guardados.
    func retrato() async throws -> [String] {
        let a = (FileManager.default.enumerator(atPath: pasta.path)?.compactMap { $0 as? String } ?? []).filter { !$0.hasPrefix(".git/") }.sorted().map { "\($0)=\(ler($0) ?? "-")" }
        return try await a + [git("status", "--porcelain=v2", "--branch", "--untracked-files=all"), git("for-each-ref"), git("stash", "list")]
    }
}

extension GitHostilTestes {
    /// As mesmas armadilhas, nas ações que trocam arquivos: são as que mais fariam o Git rodar o que o projeto manda. Que cada uma dispara com o Git comum, `nadaDoProjetoRoda` já provou.
    @Test(arguments: armadilhas) func nadaRodaNasAcoesNovas(_ t: Armadilha) async throws {
        let g = try await Self.preparado(); try await g.git("branch", "lado", "HEAD~1"); try await g.git("tag", "antes", "HEAD~1"); try await t.armar(g)
        let lixo = try LixeiraFalsa(g), p = g.projeto
        try Self.sujar(g); g.limparSinal()
        let m = try await p.olhar().mudancas.first { $0.caminho == "a.txt" }!
        let acoes: [@Sendable () async throws -> Void] = [
            { try await p.descartar(m, lixeira: lixo.receber) }, { try await p.guardar("lado") }, { try await p.trazerGuardado(p.guardados().first?.id ?? "") }, { try await p.guardar("outra vez") }, { try await p.trocarRamo("lado") }, { try await p.trocarRamo("trabalho") },
            { try await p.trazerGuardado(p.guardados().first?.id ?? "") }, { try await p.gravar("nova", ["novo.txt"]) }, { _ = try await p.desfazerUltima(p.olhar().versoes[0].id) },
        ]
        for (i, a) in acoes.enumerated() {
            do { try await a(); #expect(!t.recusa, "\(t.nome): deixou a ação \(i)") }
            catch let e as ErroGit { if t.recusa { guard case .ajusteDoProjeto = e else { Issue.record("\(t.nome), ação \(i): \(e)"); continue } } else { Issue.record("\(t.nome), ação \(i): \(e)") } }
        }
        for x in try await p.guardados() { _ = try await p.guardado(x.id) }
        #expect(!g.rodou, "\(t.nome): rodou ao mudar")
        if t.recusa { #expect(lixo.itens.isEmpty && g.existe("novo.txt")) } else { #expect(try await p.olhar().ramo == "trabalho"); #expect(lixo.itens.keys.contains("a.txt") && g.ler("novo.txt") == "n\n" && !g.existe("c.txt")) }
    }
    /// O nome do ramo vem do projeto, e um arquivo no disco pode dar a ele um nome que o Git não deixaria criar.
    @Test func ramoComNomeDeOpcao() async throws {
        let g = try await Self.preparado(), id = try await g.git("rev-parse", "HEAD")
        for n in ["-f", "--force", "--detach", "HEAD"] { try g.escrever(id + "\n", em: g.pasta.appending(path: ".git/refs/heads/\(n)")) }
        try g.p.criar("a.txt", "meu\n"); let antes = try await g.retrato()
        #expect(try await g.projeto.olhar().ramos.contains("-f"))
        for n in ["-f", "--force", "--detach", "HEAD", "@{-1}", "-", "", id, "antes", "origin/x"] { await #expect(throws: ErroGit.self, "\(n)") { try await g.projeto.trocarRamo(n) } }
        #expect(try await g.retrato() == antes)
    }
    /// Um atalho dentro do `.git` barra tudo, como nas outras ações.
    @Test func atalhoBarraAsAcoesNovas() async throws {
        let g = try await Self.preparado(), lixo = try LixeiraFalsa(g); try g.p.criar("a.txt", "meu\n")
        let logs = g.pasta.appending(path: ".git/logs/HEAD"); try FileManager.default.removeItem(at: logs); #expect(symlink(g.casa.appending(path: ".zshrc").path, logs.path) == 0)
        let id = try await g.git("rev-parse", "HEAD"), p = g.projeto
        for f in [{ try await p.trocarRamo("trabalho") }, { try await p.descartar(MudancaGit("a.txt", .mudou), lixeira: lixo.receber) }, { try await p.guardar("x") }, { try await p.trazerGuardado(id) }, { _ = try await p.desfazerUltima(id) }] as [@Sendable () async throws -> Void] { await #expect(throws: ErroGit.levaParaFora) { try await f() } }
        #expect(g.ler("a.txt") == "meu\n" && lixo.itens.isEmpty && !FileManager.default.fileExists(atPath: g.casa.appending(path: ".zshrc").path))
    }
}

@Suite(.timeLimit(.minutes(2))) struct GitMudarTestes {
    /// Três versões no ramo "trabalho" e um ramo "lado" parado na primeira.
    func pronto() async throws -> GitDeTeste {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\n"); try g.p.criar("b.txt", "b\n"); try g.p.criar("dir/c.txt", "c\n"); try await g.versao("um"); try await g.git("branch", "lado")
        try g.p.criar("a.txt", "um\ndois\n"); try await g.versao("dois"); try g.p.criar("d.txt", "d\n"); try await g.versao("três\n\nCom explicação"); return g
    }
    func mudanca(_ g: GitDeTeste, _ n: String) async throws -> MudancaGit { try #require(try await g.projeto.olhar().mudancas.first { $0.caminho == n }) }

    // MARK: trocar de ramo

    @Test func trocaDeRamoELevaOQueNaoFoiGravado() async throws {
        let g = try await pronto(), p = g.projeto; try g.p.criar("b.txt", "meu\n"); try g.p.criar("novo.txt", "n\n")
        try await p.trocarRamo("lado"); let r = try await p.olhar()
        #expect(r.ramo == "lado" && r.versoes.count == 1 && g.ler("a.txt") == "um\n" && !g.existe("d.txt") && g.ler("b.txt") == "meu\n" && Set(r.mudancas.map(\.caminho)) == ["b.txt", "novo.txt"])
        try await p.trocarRamo("trabalho"); #expect(try await p.olhar().ramo == "trabalho"); #expect(g.ler("a.txt") == "um\ndois\n" && g.ler("b.txt") == "meu\n")
        await #expect(throws: ErroGit.ramoSumiu) { try await p.trocarRamo("nada") }; await #expect(throws: ErroGit.ramoSumiu) { try await p.trocarRamo("lad") }
        // Uma etiqueta com o mesmo nome não confunde.
        try await g.git("tag", "lado"); try await p.trocarRamo("lado"); #expect(try await p.olhar().ramo == "lado")
    }
    @Test func trocarNaoPassaPorCimaDeNada() async throws {
        let g = try await pronto(), p = g.projeto
        // Mudado aqui e diferente lá.
        try g.p.criar("a.txt", "meu\n"); var antes = try await g.retrato(); await #expect(throws: ErroGit.mudancasNoRamo) { try await p.trocarRamo("lado") }; #expect(try await g.retrato() == antes)
        // Ignorado aqui e gravado lá, sozinho e dentro de uma pasta que lá é um arquivo.
        try await g.git("checkout", "-q", "a.txt"); try await g.git("switch", "-qc", "comenv"); try g.p.criar(".env", "de lá"); try g.p.criar("cache", "de lá"); try await g.versao(); try await g.git("switch", "-q", "trabalho")
        try g.p.criar(".git/info/exclude", ".env\ncache/\n"); try g.p.criar(".env", "SENHA=inventada"); antes = try await g.retrato()
        await #expect(throws: ErroGit.mudancasNoRamo) { try await p.trocarRamo("comenv") }; #expect(try await g.retrato() == antes && g.ler(".env") == "SENHA=inventada")
        try FileManager.default.removeItem(at: g.pasta.appending(path: ".env")); try g.p.criar("cache/meu.txt", "meu"); antes = try await g.retrato()
        await #expect(throws: ErroGit.self) { try await p.trocarRamo("comenv") }; #expect(try await g.retrato() == antes && g.ler("cache/meu.txt") == "meu")
        // Aberto em outra pasta de trabalho.
        try await g.git("worktree", "add", "-q", g.p.base.appending(path: "copia").path, "lado"); await #expect(throws: ErroGit.ramoEmUso) { try await p.trocarRamo("lado") }
    }

    // MARK: descartar

    @Test func descartaCadaTipoDeMudanca() async throws {
        let g = try await pronto(), p = g.projeto, lixo = try LixeiraFalsa(g)
        for n in ["ação/é.txt", "-opção.txt", ":(glob)*.txt", "linha\nnova.txt", "Nome.txt", "sai.txt"] { try g.p.criar(n, "gravado\n") }; try await g.versao("nomes")
        // Mudados, inclusive os de nome difícil e o que já estava separado para gravar.
        for n in ["a.txt", "ação/é.txt", "-opção.txt", ":(glob)*.txt", "linha\nnova.txt"] { try g.p.criar(n, "meu \(n)") }; try await g.git("add", "a.txt"); try g.p.criar("a.txt", "meu a.txt"); try g.p.criar("b.txt", "fica\n")
        for n in ["a.txt", "ação/é.txt", "-opção.txt", ":(glob)*.txt", "linha\nnova.txt"] { try await p.descartar(mudanca(g, n), lixeira: lixo.receber); #expect(lixo.itens[(n as NSString).lastPathComponent] == "meu \(n)" && g.ler(n) == (n == "a.txt" ? "um\ndois\n" : "gravado\n"), "\(n)") }
        #expect(try await p.olhar().mudancas == [MudancaGit("b.txt", .mudou)] && g.ler("b.txt") == "fica\n")
        // Apagado volta, sem nada na Lixeira.
        var n = lixo.itens.count; try FileManager.default.removeItem(at: g.pasta.appending(path: "dir")); try await p.descartar(mudanca(g, "dir/c.txt"), lixeira: lixo.receber); #expect(g.ler("dir/c.txt") == "c\n" && lixo.itens.count == n)
        // Novo, solto e já separado para gravar.
        try g.p.criar("n1.txt", "n1"); try g.p.criar("n2.txt", "n2"); try await g.git("add", "n2.txt")
        for x in ["n1.txt", "n2.txt"] { try await p.descartar(mudanca(g, x), lixeira: lixo.receber); #expect(!g.existe(x) && lixo.itens[x] == String(x.prefix(2))) }
        #expect(try await g.git("ls-files", "n2.txt").isEmpty)
        // Mudou de nome: o antigo volta. Quando muda só a maiúscula, os dois são o mesmo arquivo no disco.
        try await g.git("mv", "d.txt", "e.txt"); try await g.git("mv", "Nome.txt", "nome.txt"); n = lixo.itens.count
        for (x, antes) in [("e.txt", "d.txt"), ("nome.txt", "Nome.txt")] { let m = try await mudanca(g, x); #expect(m.antes == antes); try await p.descartar(m, lixeira: lixo.receber) }
        #expect(try g.ler("d.txt") == "d\n" && !g.existe("e.txt") && FileManager.default.contentsOfDirectory(atPath: g.pasta.path).contains("Nome.txt") && lixo.itens.count == n + 2)
        // Tirado do Git, mas ainda na pasta, e um atalho: vai o atalho, e não o que ele mostra.
        try await g.git("rm", "-q", "--cached", "sai.txt"); try await p.descartar(mudanca(g, "sai.txt"), lixeira: lixo.receber); #expect(g.ler("sai.txt") == "gravado\n")
        try g.escrever("de fora", em: g.p.fora.appending(path: "x.txt")); _ = try g.p.atalho("atalho", para: g.p.fora.appending(path: "x.txt")); try await p.descartar(mudanca(g, "atalho"), lixeira: lixo.receber)
        #expect(try !g.existe("atalho") && String(contentsOf: g.p.fora.appending(path: "x.txt"), encoding: .utf8) == "de fora")
        #expect(try await p.olhar().mudancas == [MudancaGit("b.txt", .mudou)])
        // Num projeto sem nenhuma versão.
        let v = try await GitDeTeste(), l = try LixeiraFalsa(v); try v.p.criar("x.txt", "x"); try await v.git("add", "x.txt"); try await v.projeto.descartar(MudancaGit("x.txt", .novo), lixeira: l.receber); #expect(try await v.projeto.olhar().mudancas.isEmpty && l.itens == ["x.txt": "x"])
    }
    /// O Git apagaria de vez a pasta ou o atalho que estivesse no lugar do arquivo.
    @Test func descartarNaoApagaOQueEstaNoLugar() async throws {
        let g = try await pronto(), p = g.projeto, lixo = try LixeiraFalsa(g), fm = FileManager.default
        try fm.removeItem(at: g.pasta.appending(path: "b.txt")); try g.p.criar("b.txt/meu.txt", "só aqui")
        try fm.removeItem(at: g.pasta.appending(path: "dir")); try g.escrever("de fora", em: g.p.fora.appending(path: "x.txt")); _ = try g.p.atalho("dir", para: g.p.fora)
        try await g.git("mv", "d.txt", "e.txt"); try g.p.criar("d.txt", "outro meu"); let antes = try await g.retrato()
        for (n, onde) in [("b.txt", "b.txt"), ("dir/c.txt", "dir/c.txt"), ("e.txt", "d.txt")] { let m = try await mudanca(g, n); await #expect(throws: ErroGit.lugarOcupado(onde), "\(n)") { try await p.descartar(m, lixeira: lixo.receber) } }
        #expect(g.ler("b.txt/meu.txt") == "só aqui" && g.ler("d.txt") == "outro meu" && g.ler("dir/x.txt") == "de fora" && g.ler("e.txt") == "d\n" && lixo.itens.isEmpty)
        // O que chegou a ir à Lixeira voltou, e a lista do Git é a mesma.
        #expect(try await g.retrato() == antes)
    }
    @Test func seNaoDerParaDescartarOArquivoVolta() async throws {
        let g = try await pronto(), p = g.projeto; let lixo = try LixeiraFalsa(g); try g.p.criar("a.txt", "meu"); let m = try await mudanca(g, "a.txt")
        let recusa = lixo.recusando().receber; await #expect(throws: ErroGit.semLixeira) { try await p.descartar(m, lixeira: recusa) }; #expect(g.ler("a.txt") == "meu")
        // Outro programa segura o Git bem na hora: o arquivo sai da Lixeira.
        let trava = g.pasta.appending(path: ".git/index.lock"); let trancando = lixo.depois { FileManager.default.createFile(atPath: trava.path, contents: nil) }.receber
        await #expect(throws: ErroGit.ocupado) { try await p.descartar(m, lixeira: trancando) }; #expect(g.ler("a.txt") == "meu" && lixo.itens.isEmpty); try FileManager.default.removeItem(at: trava)
        // E se alguém escreveu no lugar enquanto isso, nada passa por cima: o da pessoa fica na Lixeira.
        let lugar = g.pasta.appending(path: "a.txt"); let escrevendo = lixo.depois { FileManager.default.createFile(atPath: lugar.path, contents: Data("do Claude".utf8)) }.receber
        await #expect(throws: ErroGit.ficouNaLixeira) { try await p.descartar(m, lixeira: escrevendo) }; #expect(g.ler("a.txt") == "do Claude" && lixo.itens["a.txt"] == "meu")
        // Só o que a pessoa viu na lista.
        for x in [MudancaGit("a.txt", .novo), MudancaGit("b.txt", .mudou), MudancaGit("../fora/x", .novo), MudancaGit("dir", .mudou), MudancaGit("*", .mudou)] { await #expect(throws: ErroGit.mudouAntes) { try await p.descartar(x, lixeira: lixo.receber) } }
        try await g.git("init", "-q", g.pasta.appending(path: "vizinho").path); try g.p.criar("vizinho/x"); await #expect(throws: ErroGit.outroProjeto) { try await p.descartar(MudancaGit("vizinho/", .novo), lixeira: lixo.receber) }
        #expect(g.existe("vizinho/x"))
    }

    // MARK: guardar de lado

    /// O `stash` do Git apaga calado o que está no lugar de um arquivo das versões. Em todos estes casos, nada pode sair da pasta.
    @Test(arguments: ["pasta com ignorado", "atalho que virou pasta", "arquivo no lugar da pasta", "outro projeto", "fora da lista e ignorado", "fora da lista", "só anotado", "marcado para não olhar", "só a maiúscula", "imagem como texto"])
    func guardarNaoPerdeNada(_ caso: String) async throws {
        let g = try await pronto(), p = g.projeto, f = FileManager.default; func u(_ n: String) -> URL { g.pasta.appending(path: n) }
        try g.p.criar("config", "velho\n"); try g.p.criar("a/x.txt", "x\n"); try f.createSymbolicLink(at: u("elo"), withDestinationURL: URL(filePath: "a.txt")); try await g.versao(); try g.p.criar("b.txt", "mudei\n")
        try g.p.criar(".git/info/exclude", "*.env\n/a\n/lib2\n")
        let erro: ErroGit
        switch caso {
        case "pasta com ignorado": try f.removeItem(at: u("config")); try g.p.criar("config/prod.env", "unico"); erro = .lugarOcupado("config")
        case "atalho que virou pasta": try f.removeItem(at: u("elo")); try g.p.criar("elo/prod.env", "unico"); erro = .lugarOcupado("elo")
        case "arquivo no lugar da pasta": try f.removeItem(at: u("a")); try g.p.criar("a", "unico"); erro = .lugarOcupado("a/x.txt")
        case "outro projeto": try f.removeItem(at: u("config")); try await g.git("init", "-q", u("config").path); try g.p.criar("config/trabalho.txt", "unico"); erro = .lugarOcupado("config")
        case "fora da lista e ignorado": try await g.git("rm", "-q", "--cached", "config"); try g.p.criar("config", "unico"); try g.p.criar(".git/info/exclude", "config\n"); erro = .gravarAntes("config")
        case "fora da lista": try await g.git("rm", "-q", "--cached", "config"); try g.p.criar("config", "novo"); erro = .gravarAntes("config")
        case "só anotado": try g.p.criar("nota.txt", "nova"); try await g.git("add", "-N", "nota.txt"); erro = .gravarAntes("nota.txt")
        case "marcado para não olhar": try await g.git("update-index", "--assume-unchanged", "config"); try g.p.criar("config", "unico"); erro = .escondido("config")
        case "só a maiúscula": try await g.git("mv", "config", "Config"); erro = .soMaiuscula("Config")
        default: try g.p.criar(".gitattributes", "* text\n"); try Data([0x89, 0x50, 0, 13, 10, 7]).write(to: u("foto.png")); erro = .estragaria("foto.png")
        }
        let antes = try await g.retrato(); await #expect(throws: erro) { try await p.guardar("x") }; #expect(try await g.retrato() == antes); #expect(try await p.guardados().isEmpty)
    }
    /// O Git tiraria ou poria bytes, e o arquivo voltaria estragado: um PDF que começa como texto, uma letra de controle só no fim, e a marca `$Id$`.
    @Test func guardarNaoEstragaOQueNaoETexto() async throws {
        let comum = Data(repeating: 97, count: 9000)
        for (regra, dados) in [("* text eol=lf", comum + [13, 10, 0]), ("* text eol=lf", Data("%PDF-1.4\r\n".utf8) + comum), ("* text eol=crlf", comum + [10, 1]), ("* ident", Data("a $Id: meu $ b\n".utf8)), ("* text=auto", Data("%PDF-1.4\r\n".utf8) + comum), ("* text=auto eol=crlf", Data("%PDF-1.4\n".utf8) + comum)] as [(String, Data)] {
            let g = try await pronto(), u = g.pasta.appending(path: "x.bin"); try g.p.criar(".gitattributes", regra + "\n"); try dados.write(to: u)
            await #expect(throws: ErroGit.estragaria("x.bin"), "\(regra)") { try await g.projeto.guardar("x") }; #expect(try Data(contentsOf: u) == dados)
        }
        // Sem regra escrita, vale o ajuste do projeto. E um atalho, que o Git não converte, pode levar a algo sem fim.
        let h = try await pronto(); try await h.git("config", "core.autocrlf", "input"); try (Data("%PDF-1.4\r\n".utf8) + comum).write(to: h.pasta.appending(path: "x.bin")); await #expect(throws: ErroGit.estragaria("x.bin")) { try await h.projeto.guardar("x") }
        let l = try await pronto(); try l.p.criar(".gitattributes", "* text\n"); try FileManager.default.createSymbolicLink(atPath: l.pasta.appending(path: "foto").path, withDestinationPath: "/dev/zero"); try await l.projeto.guardar("x"); #expect(try await l.projeto.guardados().count == 1)
        let g = try await pronto(); try g.p.criar(".gitattributes", "* text eol=lf ident\n"); try g.p.criar("b.txt", "ação comum\n"); try await g.projeto.guardar("x"); try await g.projeto.trazerGuardado(g.projeto.guardados()[0].id); #expect(g.ler("b.txt") == "ação comum\n")
    }
    /// Ajustes que muitos projetos têm e que aqui não mudam nada: husky, Git LFS, `git pull` com rebase e a extensão do GitHub no VS Code.
    @Test func ajustesComunsNaoImpedem() async throws {
        let g = try await pronto(), p = g.projeto
        for (c, v) in [("core.hooksPath", ".husky/_"), ("pull.rebase", "true"), ("pull.ff", "only"), ("lfs.repositoryformatversion", "0"), ("branch.trabalho.github-pr-owner-number", "x#y#1")] { try await g.git("config", c, v) }
        try g.p.criar("b.txt", "mudei\n"); try await p.guardar("x"); try await p.trazerGuardado(p.guardados()[0].id); #expect(g.ler("b.txt") == "mudei\n"); try await p.gravar("nova", ["b.txt"]); #expect(try await p.olhar().mudancas.isEmpty)
    }
    /// O que é comum continua dando certo: trocar o nome, apagar e imagem num projeto que decide sozinho o que é texto.
    @Test func guardarOQueEComum() async throws {
        let g = try await pronto(), p = g.projeto; try await g.git("mv", "a.txt", "outro.txt"); try FileManager.default.removeItem(at: g.pasta.appending(path: "b.txt")); try g.p.criar(".gitattributes", "* text=auto eol=lf\n"); let png = Data([0x89, 0x50, 0, 13, 10, 7]); try png.write(to: g.pasta.appending(path: "foto.png"))
        try await p.guardar("x"); #expect(try await p.olhar().mudancas.isEmpty && !g.existe("foto.png")); try await p.trazerGuardado(p.guardados()[0].id)
        let resta = try await p.guardados(); #expect(try Data(contentsOf: g.pasta.appending(path: "foto.png")) == png && !g.existe("b.txt") && g.existe("outro.txt") && !g.existe("a.txt") && resta.isEmpty)
    }
    @Test func guardaTudoETrazDeVolta() async throws {
        let g = try await pronto(), p = g.projeto; try g.p.criar(".git/info/exclude", ".env\n"); try g.p.criar(".env", "SENHA=inventada")
        #expect(try await p.guardados().isEmpty); await #expect(throws: ErroGit.nadaParaGuardar) { try await p.guardar("x") }
        try g.p.criar("a.txt", "meu\n"); try g.p.criar("pasta nova/ação.txt", "n\n"); try FileManager.default.removeItem(at: g.pasta.appending(path: "b.txt")); try g.p.criar("separado.txt", "s\n"); try await g.git("add", "separado.txt")
        // Um projeto dentro do projeto fica onde está, e não impede nada.
        try await g.git("init", "-q", g.pasta.appending(path: "vizinho").path); try g.p.criar("vizinho/x", "x")
        try await p.guardar("--all\nDesconto: metade"); var r = try await p.olhar()
        #expect(r.mudancas == [MudancaGit("vizinho/", .novo)] && g.ler("a.txt") == "um\ndois\n" && g.existe("b.txt") && !g.existe("pasta nova") && !g.existe("separado.txt") && g.ler(".env") == "SENHA=inventada" && g.existe("vizinho/x"))
        let l = try await p.guardados(); #expect(l.map(\.nome) == ["--all Desconto: metade"] && l[0].ramo == "trabalho" && abs(l[0].data.timeIntervalSinceNow) < 60)
        let d = try await p.guardado(l[0].id); #expect(Set(d.map(\.caminho)) == ["a.txt", "b.txt", "separado.txt", "pasta nova/ação.txt"] && d.first { $0.caminho == "pasta nova/ação.txt" }?.linhas.map(\.texto) == ["n"])
        // Em outro ramo também dá, e o mais antigo não leva o mais novo junto.
        try g.p.criar("z.txt", "z"); try await p.guardar(" "); #expect(try await p.guardados().map(\.nome) == ["Guardado pela Trupe", "--all Desconto: metade"])
        try await p.trazerGuardado(l[0].id); r = try await p.olhar()
        #expect(g.ler("a.txt") == "meu\n" && g.ler("pasta nova/ação.txt") == "n\n" && !g.existe("b.txt") && g.ler("separado.txt") == "s\n" && !g.existe("z.txt") && Set(r.mudancas.map(\.caminho)) == ["a.txt", "b.txt", "separado.txt", "pasta nova/ação.txt", "vizinho/"])
        #expect(try await p.guardados().map(\.nome) == ["Guardado pela Trupe"])
        await #expect(throws: ErroGit.guardadoSumiu) { try await p.trazerGuardado(l[0].id) }; await #expect(throws: ErroGit.guardadoSumiu) { try await p.guardado(l[0].id) }
        // Pelo terminal, sem nome, e com uma senha no nome.
        try await g.git("stash"); try g.p.criar("a.txt", "x"); try await p.guardar("senha: Abc12345!"); let n = try await p.guardados().map(\.nome); #expect(n[1] == "Guardado sem nome" && !n[0].contains("Abc12345"))
        let novo = try await GitDeTeste(); try novo.p.criar("x.txt", "x"); await #expect(throws: ErroGit.semPrimeira) { try await novo.projeto.guardar("x") }; #expect(novo.ler("x.txt") == "x")
    }
    /// Outro programa guardou bem na hora de tirar: o guardado dele não some junto.
    @Test func guardadoDeOutroNaoSome() async throws {
        let g = try await pronto(), p = g.projeto; try g.p.criar("a.txt", "meu\n"); try await p.guardar("o meu"); let id = try await p.guardados()[0].id
        try g.p.criar("a.txt", "do outro\n"); try await p.guardar("do outro"); let a = try await p.liberar(), antes = Set(try await p.guardados().map(\.nome)), outro = try await p.guardados()[0].id
        await #expect(throws: ErroGit.guardadoFicou) { try await p.tirar(a, 0, id) }
        #expect(Set(try await p.guardados().map(\.nome)) == antes && antes == ["o meu", "do outro"]); #expect(Set(try await p.guardados().map(\.id)) == [id, outro])
        try await p.tirar(a, 1, id); #expect(try await p.guardados().map(\.id) == [outro])
    }
    @Test func seNaoEncaixarNadaMuda() async throws {
        let g = try await pronto(), p = g.projeto; try g.p.criar("a.txt", "um\nmeu\n"); try g.p.criar("n.txt", "guardado\n"); try g.p.criar("p/q.txt", "guardado\n"); try g.p.criar("s.txt", "guardado\n"); try await g.git("add", "s.txt"); try await p.guardar("x"); let id = try await p.guardados()[0].id
        // Com algo por gravar, nem tenta.
        try g.p.criar("b.txt", "bb\n"); var antes = try await g.retrato(); await #expect(throws: ErroGit.pastaComMudancas) { try await p.trazerGuardado(id) }; #expect(try await g.retrato() == antes); try await g.git("checkout", "-q", "b.txt")
        // Um arquivo ignorado no lugar de um novo, de um já separado e de uma pasta: o Git trocaria calado ou pararia no meio.
        try g.p.criar(".git/info/exclude", "n.txt\ns.txt\np\n")
        for n in ["n.txt", "s.txt", "p"] {
            try g.p.criar(n, "só aqui"); antes = try await g.retrato(); #expect(try await p.olhar().mudancas.isEmpty)
            await #expect(throws: ErroGit.lugarOcupado(n == "p" ? "p/q.txt" : n), "\(n)") { try await p.trazerGuardado(id) }; #expect(try await g.retrato() == antes && g.ler(n) == "só aqui"); try FileManager.default.removeItem(at: g.pasta.appending(path: n))
        }
        // Os mesmos trechos mudaram depois.
        try g.p.criar("a.txt", "um\noutra coisa\n"); try await g.versao("depois"); antes = try await g.retrato()
        await #expect(throws: ErroGit.guardadoNaoEncaixa) { try await p.trazerGuardado(id) }; #expect(try await g.retrato() == antes); #expect(try await p.guardados().map(\.id) == [id])
        // De volta a onde encaixa, vem tudo.
        try await g.git("switch", "-qc", "encaixa", "HEAD~1"); try await p.trazerGuardado(id); #expect(g.ler("a.txt") == "um\nmeu\n" && ["n.txt", "p/q.txt", "s.txt"].allSatisfy { g.ler($0) == "guardado\n" }); #expect(try await p.guardados().isEmpty)
    }

    // MARK: desfazer

    @Test func desfazAUltimaSemMexerNosArquivos() async throws {
        let g = try await pronto(), p = g.projeto; _ = try await g.remoto(); try await g.git("push", "-q", "origin", "trabalho~1:refs/heads/trabalho"); try await g.git("fetch", "-q"); try g.p.criar("b.txt", "por gravar\n")
        let id = try await p.olhar().versoes[0].id; try await p.conferirDesfazer(id); #expect(try await p.desfazerUltima(id) == "três\n\nCom explicação")
        var r = try await p.olhar(); #expect(r.versoes.map(\.assunto) == ["dois", "um"] && g.ler("d.txt") == "d\n" && r.mudancas.sorted { $0.caminho < $1.caminho } == [MudancaGit("b.txt", .mudou), MudancaGit("d.txt", .novo)])
        // E dá para gravar de novo.
        try await p.gravar("três de novo", ["d.txt"]); r = try await p.olhar(); #expect(r.versoes[0].assunto == "três de novo" && r.mudancas == [MudancaGit("b.txt", .mudou)])
        // Um guardado feito em cima dela não impede; uma etiqueta, sim.
        try await p.guardar("x"); try await p.conferirDesfazer(r.versoes[0].id); try await g.git("tag", "v1"); await #expect(throws: ErroGit.versaoCompartilhada) { try await p.desfazerUltima(r.versoes[0].id) }
    }
    @Test func desfazerRecusado() async throws {
        let g = try await pronto(), p = g.comRemoto; var v = try await p.olhar().versoes
        func recusa(_ e: ErroGit, _ id: String, _ onde: String) async throws { let antes = try await g.retrato(); await #expect(throws: e, "\(onde)") { try await p.desfazerUltima(id) }; await #expect(throws: e, "\(onde)") { try await p.conferirDesfazer(id) }; #expect(try await g.retrato() == antes) }
        // Só a que a pessoa viu, e só a última.
        for id in [v[1].id, String(v[0].id.prefix(8)), "HEAD", "--all", ""] { try await recusa(.outraVersao, id, id) }
        // Também está em outro ramo daqui.
        try await g.git("branch", "copia"); try await recusa(.versaoCompartilhada, v[0].id, "outro ramo"); try await g.git("branch", "-D", "copia")
        // Enviada.
        _ = try await g.remoto(); try await p.enviar(); try await recusa(.versaoCompartilhada, v[0].id, "enviada")
        // Junção.
        try await g.git("switch", "-q", "lado"); try g.p.criar("l.txt"); try await g.versao("lado"); try await g.git("switch", "-q", "trabalho"); try await g.git("merge", "-q", "lado", "-m", "junta"); v = try await p.olhar().versoes; try await recusa(.versaoDeJuncao, v[0].id, "junção")
        // Numa versão solta, no principal e na primeira.
        try await g.git("checkout", "-q", "--detach"); try await recusa(.semRamo, v[0].id, "solta")
        for n in ["main", "master", "Main"] { let m = try await GitDeTeste(ramo: n); try await m.versao("um"); try await m.versao("dois"); let id = try await m.git("rev-parse", "HEAD"); await #expect(throws: ErroGit.ramoPrincipal) { try await m.projeto.desfazerUltima(id) }; #expect(try await m.git("rev-parse", "HEAD") == id) }
        let u = try await GitDeTeste(); try await u.versao("única"); let id = try await u.git("rev-parse", "HEAD"); await #expect(throws: ErroGit.primeiraVersao) { try await u.projeto.desfazerUltima(id) }
    }
    /// No meio de uma junção, qualquer uma delas perderia o que já foi juntado.
    @Test func nadaNoMeioDeUmaJuncao() async throws {
        let g = try await pronto(), p = g.projeto, lixo = try LixeiraFalsa(g); try g.p.criar("n.txt", "n"); try await p.guardar("x"); let s = try await p.guardados()[0].id, id = try await g.git("rev-parse", "HEAD")
        try await g.git("switch", "-q", "lado"); try g.p.criar("a.txt", "lado\n"); try g.p.criar("so-lado.txt"); try await g.versao("lado"); try await g.git("switch", "-q", "trabalho"); try await g.git("merge", "-q", "lado", falha: true)
        let antes = try await g.retrato()
        for f in [{ try await p.trocarRamo("lado") }, { try await p.descartar(MudancaGit("a.txt", .conflito), lixeira: lixo.receber) }, { try await p.descartar(MudancaGit("so-lado.txt", .novo), lixeira: lixo.receber) }, { try await p.guardar("x") }, { try await p.trazerGuardado(s) }, { _ = try await p.desfazerUltima(id) }] as [@Sendable () async throws -> Void] { await #expect(throws: ErroGit.noMeio) { try await f() } }
        #expect(try await g.retrato() == antes && lixo.itens.isEmpty)
    }

    // MARK: antes do pull request

    @Test func soPedeRevisaoDoQueJaFoiEnviado() async throws {
        let g = try await pronto(); try await g.git("remote", "add", "origin", "https://ana:segredo9@github.com/dona/app.git"); let r = RemotoGit(site: "github.com", projeto: "dona/app"), p = g.projeto
        await #expect(throws: ErroGit.faltaEnviar) { try await p.conferirEnviado("trabalho", para: r) }
        // Um ramo novo que acompanha o principal parece em dia, mas o site não o conhece.
        try await g.git("update-ref", "refs/remotes/origin/main", "HEAD"); try await g.git("branch", "-q", "--set-upstream-to=origin/main"); #expect(try await p.olhar().paraEnviar == 0); await #expect(throws: ErroGit.faltaEnviar) { try await p.conferirEnviado("trabalho", para: r) }
        try await g.git("update-ref", "refs/remotes/origin/trabalho", "HEAD~1"); await #expect(throws: ErroGit.faltaEnviar) { try await p.conferirEnviado("trabalho", para: r) }
        try await g.git("update-ref", "refs/remotes/origin/trabalho", "HEAD"); try await p.conferirEnviado("trabalho", para: r)
        await #expect(throws: ErroGit.outroDestino) { try await p.conferirEnviado("lado", para: r) }; await #expect(throws: ErroGit.outroDestino) { try await p.conferirEnviado("trabalho", para: RemotoGit(site: "github.com", projeto: "outra/app")) }; await #expect(throws: ErroGit.ramoPrincipal) { try await p.conferirEnviado("main", para: r) }
    }
}

extension GitHubProjetoTestes {
    /// Um `gh` de mentira que anota cada argumento numa linha e guarda a entrada.
    func anota(_ saida: String, erro: String = "", codigo: Int = 0) throws -> GitHubProjeto {
        let u = pasta.appending(path: "gh"); try "#!/bin/sh\nfor a in \"$@\"; do echo \"$a\"; done > '\(pasta.path)/args'; env > '\(pasta.path)/env'; pwd > '\(pasta.path)/pwd'; cat > '\(pasta.path)/entrada'\ncat <<'FIM'\n\(saida)\nFIM\ncat >&2 <<'FIM'\n\(erro)\nFIM\nexit \(codigo)\n".write(to: u, atomically: true, encoding: .utf8); chmod(u.path, 0o755)
        return GitHubProjeto(remoto: RemotoGit(site: "github.com", projeto: "dona/app"), ambiente: ["HOME": pasta.path, "GH_TOKEN": "segredo"], pasta: pasta, programa: u)
    }
    func lido(_ n: String) throws -> String { try String(contentsOf: pasta.appending(path: n), encoding: .utf8) }
    @Test func criaPullRequestComOsArgumentosCertos() async throws {
        let g = try anota("https://github.com/dona/app/pull/12"), u = try await g.criarPedido(titulo: " --web\nDesconto ", texto: "Linha 1\n\"aspas\" $(x)\n", de: "ajuste", para: "main")
        #expect(u.absoluteString == "https://github.com/dona/app/pull/12")
        #expect(try lido("args").split(separator: "\n").map(String.init) == ["pr", "create", "-R", "dona/app", "--head=ajuste", "--base=main", "--title=--web Desconto", "--body-file=-"])
        #expect(try lido("entrada") == "Linha 1\n\"aspas\" $(x)\n" && !lido("env").contains("segredo") && lido("pwd").contains(pasta.lastPathComponent))
        for x in ["", "criado", "https://mau.invalid/dona/app/pull/1", "https://github.com@mau.invalid/dona/app/pull/1", "https://github.com/outra/app/pull/1", "https://github.com/dona/app/pull/x", "http://github.com/dona/app/pull/1"] { #expect(try await anota(x).criarPedido(titulo: "T", texto: "", de: "a", para: "main").absoluteString == "https://github.com/dona/app/pulls", "\(x)") }
        try FileManager.default.removeItem(at: pasta.appending(path: "args")); await #expect(throws: ErroGitHub.semTitulo) { try await g.criarPedido(titulo: " \n", texto: "x", de: "a", para: "main") }; #expect(!FileManager.default.fileExists(atPath: pasta.appending(path: "args").path))
    }
    @Test func ramoPadraoEErrosDoPullRequest() async throws {
        #expect(try await anota(#"{"defaultBranchRef":{"name":"producao"}}"#).ramoPadrao() == "producao"); #expect(try lido("args").split(separator: "\n").map(String.init) == ["repo", "view", "dona/app", "--json", "defaultBranchRef"])
        for x in [#"{"defaultBranchRef":null}"#, #"{"defaultBranchRef":{"name":""}}"#, "x"] { await #expect(throws: ErroGitHub.falhou) { try await anota(x).ramoPadrao() } }
        for (erro, certo) in [("a pull request for branch \"a\" into branch \"main\" already exists:\nhttps://github.com/dona/app/pull/7", ErroGitHub.jaPedido), ("pull request create failed: GraphQL: No commits between main and a (createPullRequest)", .semNovidade), ("pull request create failed: GraphQL: Head sha can't be blank, Base sha can't be blank, Head ref must be a branch (createPullRequest)", .ramoNaoEnviado), ("HTTP 401: Bad credentials", .semLogin)] {
            await #expect(throws: certo) { try await anota("", erro: erro, codigo: 1).criarPedido(titulo: "T", texto: "", de: "a", para: "main") }
        }
    }
}
