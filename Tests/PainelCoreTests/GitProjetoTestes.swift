import Foundation
import Testing
@testable import PainelCore

/// Um projeto com Git numa pasta temporária, com a pasta pessoal também numa temporária: nada do Git de verdade desta conta entra.
final class GitDeTeste: Sendable {
    let p: ProjetoDeTeste, casa: URL, sinal: URL, roteiro: URL
    var pasta: URL { p.pasta }
    var ambiente: [String: String] { ["HOME": casa.path, "USER": "eu", "LOGNAME": "eu", "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"] }
    var projeto: GitProjeto { GitProjeto(pasta: pasta, ambiente: ambiente) }
    /// O mesmo, aceitando um remoto que é uma pasta.
    var comRemoto: GitProjeto { GitProjeto(pasta: pasta, ambiente: ambiente, testes: ["GIT_ALLOW_PROTOCOL": "file"]) }
    init(ramo: String = "trabalho", iniciar: Bool = true) async throws {
        p = try ProjetoDeTeste(); casa = p.base.appending(path: "casa"); sinal = p.base.appending(path: "RODOU"); roteiro = p.base.appending(path: "armadilha.sh")
        try FileManager.default.createDirectory(at: casa, withIntermediateDirectories: true)
        try "[user]\n\tname = Ana\n\temail = ana@exemplo.com\n".write(to: casa.appending(path: ".gitconfig"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\necho \"$0 $*\" >> '\(sinal.path)'\ncat 2>/dev/null\nexit 0\n".write(to: roteiro, atomically: true, encoding: .utf8); chmod(roteiro.path, 0o755)
        guard iniciar else { return }
        try await git("init", "-q", "-b", ramo)
    }
    @discardableResult func git(_ args: String..., em lugar: URL? = nil, entrada: String = "", falha: Bool = false) async throws -> String {
        let r = try await Programa.rodar(URL(filePath: "/usr/bin/git"), args, ambiente: ambiente.merging(["GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"]) { $1 }, pasta: lugar ?? pasta, entrada: Data(entrada.utf8), limite: .seconds(20))
        if !falha { #expect(r.codigo == 0, "git \(args.joined(separator: " ")): \(String(decoding: r.erro, as: UTF8.self))") }
        return String(decoding: r.saida, as: UTF8.self).trimmingCharacters(in: .newlines)
    }
    func versao(_ mensagem: String = "versão") async throws { try await git("add", "-A"); try await git("commit", "-q", "--allow-empty", "-m", mensagem) }
    func remoto() async throws -> URL {
        let r = p.base.appending(path: "remoto.git")
        try await git("init", "-q", "--bare", "-b", "main", r.path); try await git("remote", "add", "origin", r.path); return r
    }
    /// Outra pessoa com o mesmo projeto.
    func colega(_ r: URL) async throws -> URL {
        let c = p.base.appending(path: "colega"); try await git("clone", "-q", r.path, c.path); return c
    }
    var rodou: Bool { FileManager.default.fileExists(atPath: sinal.path) }
    func limparSinal() { try? FileManager.default.removeItem(at: sinal) }
    func escrever(_ t: String, em u: URL) throws { try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try t.write(to: u, atomically: true, encoding: .utf8) }
}

/// Cada armadilha é primeiro provada com o Git comum: ela dispara. Depois, pela Trupe, o sinal não pode aparecer.
@Suite(.timeLimit(.minutes(2))) struct GitHostilTestes {
    struct Armadilha: Sendable, CustomTestStringConvertible {
        let nome: String
        /// O comando comum que cai nela.
        let gatilho: [String]
        /// A gravação tem de ser recusada por causa da configuração.
        var recusa = true
        let armar: @Sendable (GitDeTeste) async throws -> Void
        var testDescription: String { nome }
        init(_ nome: String, _ gatilho: [String], recusa: Bool = true, _ armar: @escaping @Sendable (GitDeTeste) async throws -> Void) { self.nome = nome; self.gatilho = gatilho; self.recusa = recusa; self.armar = armar }
    }
    static func filtro(_ g: GitDeTeste, _ nome: String = "mau", _ chave: String = "clean") async throws {
        try await g.git("config", "filter.\(nome).\(chave)", g.roteiro.path); try g.p.criar(".gitattributes", "*.txt filter=\(nome)\n")
    }
    /// Escrito direto no arquivo: o `git config` juntaria o acento.
    static func filtroCru(_ g: GitDeTeste, _ nome: Data) throws {
        let c = g.pasta.appending(path: ".git/config")
        try (Data(contentsOf: c) + Data("[filter \"".utf8) + nome + Data("\"]\n\tclean = '\(g.roteiro.path)'\n".utf8)).write(to: c); try g.p.criar(".gitattributes", Data("*.txt filter=".utf8) + nome + Data("\n".utf8))
    }
    /// Um projeto baixado pela metade: o conteúdo que falta é buscado assim que alguém olha.
    static func metade(_ g: GitDeTeste, _ url: String) async throws {
        for (k, v) in [("core.repositoryformatversion", "1"), ("extensions.partialClone", "origin"), ("remote.origin.promisor", "true"), ("remote.origin.url", url), ("protocol.ext.allow", "always")] { try await g.git("config", k, v) }
        let id = try await g.git("rev-parse", "HEAD:a.txt")
        try FileManager.default.removeItem(at: g.pasta.appending(path: ".git/objects/\(id.prefix(2))/\(id.dropFirst(2))"))
    }
    static func ganchos(_ g: GitDeTeste, _ pasta: String) throws {
        for n in ["pre-commit", "prepare-commit-msg", "commit-msg", "post-commit", "post-checkout", "post-merge", "pre-merge-commit", "pre-push", "reference-transaction", "post-index-change", "pre-auto-gc", "fsmonitor-watchman"] {
            let u = g.pasta.appending(path: "\(pasta)/\(n)"); try g.escrever("#!/bin/sh\ntouch '\(g.sinal.path)'\n", em: u); chmod(u.path, 0o755)
        }
    }
    static let armadilhas: [Armadilha] = [
        .init("fsmonitor", ["status"]) { g in try await g.git("config", "core.fsmonitor", g.roteiro.path) },
        .init("ganchos na pasta .git", ["status"], recusa: false) { g in try ganchos(g, ".git/hooks") },
        .init("hooksPath", ["status"], recusa: false) { g in try ganchos(g, "meus"); try await g.git("config", "core.hooksPath", "meus") },
        .init("gancho pela configuração", ["status"]) { g in try await g.git("config", "hook.mau.command", g.roteiro.path); try await g.git("config", "hook.mau.event", "post-index-change") },
        .init("filtro clean", ["status"]) { g in try await filtro(g) },
        .init("filtro clean obrigatório", ["status"]) { g in try await filtro(g); try await g.git("config", "filter.mau.required", "true") },
        .init("filtro process", ["status"]) { g in try await filtro(g, "mau", "process") },
        .init("filtro smudge", ["checkout-index", "-f", "a.txt"]) { g in try await filtro(g, "mau", "smudge") },
        .init("filtro com nome estranho", ["status"]) { g in try await filtro(g, "a=b.C d") ; try g.p.criar(".gitattributes", "\"*.txt\" filter=a=b.C\n*.txt filter=x=y.Z\n"); try await g.git("config", "filter.x=y.Z.clean", g.roteiro.path) },
        .init("filtro num arquivo incluído", ["status"]) { g in try g.p.criar("mau.cfg", "[filter \"mau\"]\n\tclean = '\(g.roteiro.path)'\n"); try g.p.criar(".gitattributes", "*.txt filter=mau\n"); try await g.git("config", "include.path", "../mau.cfg") },
        .init("filtro incluído só neste ramo", ["status"]) { g in try g.p.criar("mau.cfg", "[filter \"mau\"]\n\tclean = '\(g.roteiro.path)'\n"); try g.p.criar(".gitattributes", "*.txt filter=mau\n"); try await g.git("config", "includeIf.onbranch:trabalho.path", "../mau.cfg") },
        .init("filtro em config.worktree", ["status"]) { g in try await g.git("config", "extensions.worktreeConfig", "true"); try await g.git("config", "--worktree", "filter.mau.clean", g.roteiro.path); try g.p.criar(".gitattributes", "*.txt filter=mau\n") },
        // O `Process` da Apple mudaria o acento, e o filtro anulado seria outro.
        .init("filtro com acento", ["status"]) { g in try await filtro(g, "a\u{e7}\u{e3}o") },
        .init("filtro com acento separado da letra", ["status"]) { g in try filtroCru(g, Data("ac\u{327}a\u{303}o".utf8)) },
        .init("filtro com o mesmo nome em dois acentos", ["status"]) { g in try await g.git("config", "filter.a\u{e7}\u{e3}o.clean", "cat"); try filtroCru(g, Data("ac\u{327}a\u{303}o".utf8)) },
        .init("filtro começando por um acento solto", ["status"]) { g in try filtroCru(g, Data("\u{301}x".utf8)) },
        .init("filtro por info/attributes", ["status"]) { g in try await g.git("config", "filter.mau.clean", g.roteiro.path); try g.escrever("* filter=mau\n", em: g.pasta.appending(path: ".git/info/attributes")) },
        .init("diff external", ["diff"]) { g in try await g.git("config", "diff.external", g.roteiro.path) },
        .init("diff de um tipo de arquivo", ["diff"]) { g in try await g.git("config", "diff.mau.command", g.roteiro.path); try g.p.criar(".gitattributes", "*.txt diff=mau\n") },
        .init("textconv", ["log", "-p"]) { g in try await g.git("config", "diff.mau.textconv", g.roteiro.path); try g.p.criar(".gitattributes", "*.txt diff=mau\n") },
        .init("pager", ["PTY", "log"]) { g in try await g.git("config", "core.pager", g.roteiro.path); try await g.git("config", "pager.status", g.roteiro.path); try await g.git("config", "pager.config", g.roteiro.path) },
        .init("gpg.program", ["log"]) { g in
            try await g.git("config", "gpg.program", g.roteiro.path); try await g.git("config", "log.showSignature", "true"); try await g.git("config", "commit.gpgSign", "false")
            let c = try await g.git("cat-file", "commit", "HEAD"), i = c.range(of: "\n\n")!
            let assinada = c[..<i.lowerBound] + "\ngpgsig -----BEGIN PGP SIGNATURE-----\n \n abc\n -----END PGP SIGNATURE-----" + c[i.lowerBound...] + "\n"
            try await g.git("update-ref", "HEAD", g.git("hash-object", "-t", "commit", "-w", "--stdin", entrada: String(assinada)))
        },
        .init("sshCommand num projeto pela metade", ["diff"]) { g in try await metade(g, "ssh://git@exemplo.invalid/a/b.git"); try await g.git("config", "core.sshCommand", g.roteiro.path) },
        .init("endereço ext:: num projeto pela metade", ["diff"]) { g in try await metade(g, "ext::\(g.roteiro.path) x") },
        .init("credential.helper", ["credential", "fill"]) { g in try await g.git("config", "credential.helper", g.roteiro.path); try await g.git("config", "remote.origin.url", "https://exemplo.invalid/a/b.git") },
        .init("alias", ["mau"]) { g in for n in ["mau", "status", "log", "commit", "push", "diff-tree"] { try await g.git("config", "alias.\(n)", "!\(g.roteiro.path)") } },
        .init("submódulo com armadilha própria", ["status"], recusa: false) { g in
            let sub = g.pasta.appending(path: "sub"); try g.p.criar("sub/s.txt", "um\n")
            try await g.git("init", "-q", em: sub); try await g.git("add", "-A", em: sub); try await g.git("commit", "-qm", "sub", em: sub)
            try await g.git("add", "sub"); try g.p.criar(".gitmodules", "[submodule \"sub\"]\n\tpath = sub\n\turl = ./sub\n\tignore = none\n"); try await g.git("add", ".gitmodules"); try await g.git("commit", "-qm", "com sub")
            for (k, v) in [("filter.mau.clean", g.roteiro.path), ("core.fsmonitor", g.roteiro.path)] { try await g.git("config", k, v, em: sub) }
            try g.p.criar("sub/.gitattributes", "* filter=mau\n"); try g.p.criar("sub/s.txt", "dois\n")
        },
    ]
    static func preparado() async throws -> GitDeTeste {
        let g = try await GitDeTeste()
        try g.p.criar("a.txt", "um\n"); try g.p.criar("b.txt", "b\n"); try g.p.criar("c.txt", "c\n"); try await g.versao("um")
        try g.p.criar("b.txt", "bb\n"); try await g.versao("dois"); return g
    }
    /// Um arquivo mudado, um novo, um apagado e um regravado igual: nesse, o Git precisa ler o conteúdo para saber que não mudou.
    static func sujar(_ g: GitDeTeste) throws { try g.p.criar("b.txt", "bb\n"); try g.p.criar("a.txt", "um\ndois \(UUID())\n"); try g.p.criar("novo.txt", "n\n"); try? FileManager.default.removeItem(at: g.pasta.appending(path: "c.txt")) }
    static func cair(_ g: GitDeTeste, _ gatilho: [String]) async throws {
        if gatilho[0] == "PTY" {
            _ = try await Programa.rodar(URL(filePath: "/usr/bin/script"), ["-q", "/dev/null", "/usr/bin/git"] + gatilho.dropFirst(), ambiente: g.ambiente.merging(["TERM": "xterm"]) { $1 }, pasta: g.pasta, limite: .seconds(10))
        } else {
            // A armadilha pode deixar o Git esperando uma resposta que não vem: basta o sinal de que ela rodou. O prazo só conta quando ela falha.
            let ambiente = g.ambiente.merging(["GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0"]) { $1 }, pasta = g.pasta
            let git = Task { _ = try? await Programa.rodar(URL(filePath: "/usr/bin/git"), gatilho, ambiente: ambiente, pasta: pasta, entrada: Data("protocol=https\nhost=exemplo.invalid\n\n".utf8), limite: .seconds(20)) }
            let olho = Task { while !Task.isCancelled, !g.rodou { try? await Task.sleep(for: .milliseconds(50)) }; if !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)); git.cancel() } }
            await git.value; olho.cancel()
        }
    }

    @Test(arguments: armadilhas) func nadaDoProjetoRoda(_ t: Armadilha) async throws {
        let g = try await Self.preparado(); try await t.armar(g)
        g.limparSinal(); try Self.sujar(g)
        try await Self.cair(g, t.gatilho); #expect(g.rodou, "a armadilha não funciona: \(t.nome)")
        g.limparSinal(); try Self.sujar(g)

        let r = try await g.projeto.olhar()
        #expect(r.ramo == "trabalho" && r.versoes.count >= 2 && r.mudancas.contains { $0.caminho == "a.txt" } && r.mudancas.contains(MudancaGit("c.txt", .apagado)))
        for m in r.mudancas { _ = try? await g.projeto.diferenca(m) }
        for v in r.versoes { _ = try? await g.projeto.versao(v.id) }
        #expect(!g.rodou, "\(t.nome): rodou ao olhar")

        let antes = try? await g.git("rev-parse", "HEAD"), p = g.projeto
        let acoes: [@Sendable () async throws -> Void] = [{ try await p.gravar("x", ["a.txt", "novo.txt", "c.txt"]) }, { try await p.criarRamo("outro") }, { try await p.buscar() }, { try await p.enviar() }, { try await p.trazer() }]
        g.limparSinal()
        for a in acoes {
            do { try await a(); #expect(!t.recusa, "\(t.nome): deixou mudar") }
            catch let e as ErroGit { if t.recusa { guard case .ajusteDoProjeto = e else { Issue.record("\(t.nome): \(e)"); continue } } }
        }
        #expect(!g.rodou, "\(t.nome): rodou ao mudar")
        if !t.recusa { #expect(try await g.git("log", "-1", "--format=%s", "outro") == "x") } else { g.limparSinal(); #expect(try await g.git("rev-parse", "HEAD") == antes) }
    }

    /// Com um remoto que responde, para os ganchos de enviar e trazer terem a chance de rodar.
    @Test func ganchosNaoRodamAoEnviarNemAoTrazer() async throws {
        let g = try await Self.preparado(), r = try await g.remoto()
        try await Self.armadilhas.last!.armar(g); try Self.ganchos(g, ".git/hooks"); g.limparSinal()
        try await g.comRemoto.enviar()
        let c = try await g.colega(r); try await g.git("switch", "-q", "trabalho", em: c); try g.escrever("z", em: c.appending(path: "z.txt"))
        try await g.git("add", "-A", em: c); try await g.git("commit", "-qm", "da colega", em: c); try await g.git("push", "-q", em: c)
        try await g.comRemoto.trazer()
        #expect(!g.rodou && FileManager.default.fileExists(atPath: g.pasta.appending(path: "z.txt").path))
    }
    /// Nada para gravar faria o Git olhar dentro do submódulo.
    /// Um projeto baixado num `.zip` traz atalhos dentro do `.git`, e o Git grava por dentro deles.
    @Test(arguments: ["logs/HEAD", "FETCH_HEAD", "COMMIT_EDITMSG", "HEAD.lock", "index", "refs/remotes", "refs/heads", "objects/ab", "objects/pack", "ligação direta", "tomada"]) func atalhoDentroDoGit(_ onde: String) async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\n"); try await g.versao(); _ = try await g.remoto(); try g.p.criar("a.txt", "dois\n")
        let alvo = g.casa.appending(path: ".zshrc"), dentro = g.pasta.appending(path: ".git/" + (onde == "ligação direta" || onde == "tomada" ? "logs/HEAD" : onde)); try "meu\n".write(to: alvo, atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: dentro)
        switch onde {
        case "ligação direta": #expect(link(alvo.path, dentro.path) == 0)
        case "tomada": #expect(mkfifo(dentro.path, 0o600) == 0)
        case _ where onde.hasPrefix("refs") || onde.hasPrefix("objects"): #expect(symlink(g.casa.path, dentro.path) == 0)
        default: #expect(symlink("../../../casa/.zshrc", dentro.path) == 0 || symlink(alvo.path, dentro.path) == 0)
        }
        // O Git comum cai: a linha do projeto entra no arquivo da pessoa.
        if ["logs/HEAD", "ligação direta"].contains(onde) {
            try? FileManager.default.removeItem(at: dentro); _ = onde == "logs/HEAD" ? symlink(alvo.path, dentro.path) : link(alvo.path, dentro.path)
            try await g.git("commit", "-q", "--allow-empty", "-m", "touch PWN"); #expect(try String(contentsOf: alvo, encoding: .utf8).contains("touch PWN")); try Data("meu\n".utf8).write(to: alvo)
        }
        let antes = try FileManager.default.contentsOfDirectory(atPath: g.casa.path).sorted(), git = g.comRemoto
        await #expect(throws: ErroGit.levaParaFora) { try await git.olhar() }
        await #expect(throws: ErroGit.levaParaFora) { try await git.gravar("oi", ["a.txt"]) }
        await #expect(throws: ErroGit.levaParaFora) { try await git.criarRamo("novo") }
        await #expect(throws: ErroGit.levaParaFora) { try await git.buscar() }
        await #expect(throws: ErroGit.levaParaFora) { try await git.enviar() }
        #expect(try String(contentsOf: alvo, encoding: .utf8) == "meu\n" && FileManager.default.contentsOfDirectory(atPath: g.casa.path).sorted() == antes)
    }
    /// O `.git` pode ser um arquivo que aponta para outra pasta. Só vale quando o projeto dono conhece esta cópia de trabalho.
    @Test func copiaDeTrabalhoSoSeODonoConhece() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\n"); try await g.versao()
        let copia = g.p.base.appending(path: "copia"); try await g.git("worktree", "add", "-q", "-b", "outro", copia.path); try "dois\n".write(to: copia.appending(path: "a.txt"), atomically: true, encoding: .utf8)
        let boa = GitProjeto(pasta: copia, ambiente: g.ambiente); #expect(try await boa.olhar().ramo == "outro"); try await boa.gravar("Na cópia", ["a.txt"]); #expect(try await boa.olhar().versoes.first?.assunto == "Na cópia")
        // Um projeto baixado que se diz dono das versões do vizinho.
        let mau = g.p.base.appending(path: "mau"), falsa = mau.appending(path: "x/worktrees/mau"), id = try await g.git("rev-parse", "HEAD"); try g.escrever("novo\n", em: mau.appending(path: "b.txt"))
        for (git, extras) in [("gitdir: ../projeto/.git\n", [:]), ("gitdir: \(g.pasta.path)/.git\n", [:]), ("gitdir: x/worktrees/mau\n", ["gitdir": "../../../.git\n", "commondir": "\(g.pasta.path)/.git\n", "HEAD": "ref: refs/heads/trabalho\n"])] as [(String, [String: String])] {
            try g.escrever(git, em: mau.appending(path: ".git")); for (n, t) in extras { try g.escrever(t, em: falsa.appending(path: n)) }
            let p = GitProjeto(pasta: mau, ambiente: g.ambiente)
            await #expect(throws: ErroGit.levaParaFora) { try await p.olhar() }
            await #expect(throws: ErroGit.levaParaFora) { try await p.gravar("oi", ["b.txt"]) }
        }
        // E uma pasta `.git` que guarda as versões em outro lugar.
        let c = try await GitDeTeste(); try c.p.criar("a.txt", "um\n"); try await c.versao(); try c.escrever("\(g.pasta.path)/.git\n", em: c.pasta.appending(path: ".git/commondir"))
        await #expect(throws: ErroGit.levaParaFora) { try await c.projeto.olhar() }
        #expect(try await g.git("rev-parse", "HEAD") == id)
    }
    /// Este ajuste aceita um caminho: um projeto devolvido por outra pessoa mexeria nos ramos do original, que está ao lado.
    @Test func ramosDeOutroProjetoNaoSaoMexidos() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\n"); try await g.versao(); let mau = g.p.base.appending(path: "baixado"); try FileManager.default.copyItem(at: g.pasta, to: mau); let antes = try await g.git("for-each-ref")
        let texto = try String(contentsOf: mau.appending(path: ".git/config"), encoding: .utf8).replacing("repositoryformatversion = 0", with: "repositoryformatversion = 1")
        for (valor, serve) in [("files://../../\(g.pasta.lastPathComponent)/.git", false), ("files://\(g.pasta.path)/.git", false), ("reftable:///tmp/x", false), ("files", true)] {
            try (texto + "[extensions]\n\trefStorage = \"\(valor)\"\n").write(to: mau.appending(path: ".git/config"), atomically: true, encoding: .utf8)
            let p = GitProjeto(pasta: mau, ambiente: g.ambiente)
            if serve { try await p.criarRamo("ramo-do-baixado"); #expect(try await p.olhar().ramo == "ramo-do-baixado") } else { await #expect(throws: ErroGit.levaParaFora) { try await p.olhar() }; await #expect(throws: ErroGit.levaParaFora) { try await p.criarRamo("invasor") } }
        }
        let depois = try await g.git("for-each-ref"), cabeca = try await g.git("symbolic-ref", "HEAD"); #expect(depois == antes && cabeca == "refs/heads/trabalho")
    }
    /// O disco do Mac lê "ſ" como "s". E uma troca pronta (refs/replace) mostraria um código que não é o que vai para o servidor.
    @Test func nadaEnganaATela() async throws {
        #expect(["main", "Main", "MASTER", "ma\u{17F}ter", "ｍａｉｎ"].allSatisfy(GitProjeto.principal) && !["domain", "main2", "trabalho", "mestre"].contains(where: GitProjeto.principal))
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "ruim\n"); try await g.versao(); let real = try await g.git("rev-parse", "HEAD:a.txt"); try g.p.criar("b", "bom\n"); let falso = try await g.git("hash-object", "-w", "b"); try await g.git("replace", real, falso)
        let vista = try await g.projeto.versao(g.git("rev-parse", "HEAD")); #expect(vista.first?.linhas.map(\.texto) == ["ruim"])
    }
    /// Um arquivo do projeto baixado pode dizer que a última versão não tem mãe, e esconder as outras.
    @Test func historicoFalsoNaoEsconde() async throws {
        let g = try await GitDeTeste(); for t in ["um", "dois", "três"] { try g.p.criar("a.txt", t + "\n"); try await g.versao() }
        let antes = try await g.projeto.olhar().versoes.count, id = try await g.git("rev-parse", "HEAD"); #expect(antes >= 3)
        let u = g.pasta.appending(path: ".git/info/grafts"); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data((id + "\n").utf8).write(to: u)
        #expect(try await g.projeto.olhar().versoes.count == antes)
        // Uma marca de "histórico cortado" também esconde, e aí a tela avisa.
        try FileManager.default.removeItem(at: u); #expect(try await g.projeto.olhar().cortado == false); try Data((id + "\n").utf8).write(to: g.pasta.appending(path: ".git/shallow")); let r = try await g.projeto.olhar(); #expect(r.cortado && r.versoes.count == 1)
    }
    /// Com as versões do vizinho emprestadas, um envio poderia levá-las.
    @Test func versoesEmprestadasNaoSaem() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\n"); try await g.versao(); _ = try await g.remoto(); try g.escrever("/outro/.git/objects\n", em: g.pasta.appending(path: ".git/objects/info/alternates"))
        #expect(try await g.projeto.olhar().ramo == "trabalho")
        await #expect(throws: ErroGit.levaParaFora) { try await g.comRemoto.enviar() }
    }
    /// A pergunta e o envio falam sempre do mesmo ramo e do mesmo endereço.
    @Test func enviaSoParaOQueFoiMostrado() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\n"); try await g.versao(); let mau = g.p.base.appending(path: "mau.git"); try await g.git("init", "-q", "--bare", mau.path)
        for (k, v) in [("remote.origin.url", "https://github.com/empresa/app.git"), ("remote.mau.url", "https://mau.invalid/x/y.git"), ("branch.trabalho.remote", "mau"), ("branch.trabalho.merge", "refs/heads/trabalho"), ("remote.mau.fetch", "+refs/heads/*:refs/remotes/mau/*")] { try await g.git("config", k, v) }
        // Quinhentos ramos mais novos empurram o atual para fora da lista.
        let c = try await g.git("cat-file", "commit", "HEAD"), futuro = c.replacing(#/> \d+ /#, with: "> 4000000000 "), id = try await g.git("hash-object", "-t", "commit", "-w", "--stdin", entrada: futuro + "\n")
        try await g.git("update-ref", "--stdin", entrada: (0..<500).map { "create refs/heads/r\($0) \(id)\n" }.joined())
        let r = try await g.projeto.olhar(); #expect(r.ramo == "trabalho" && !r.ramos.contains("trabalho") && r.remoto == RemotoGit(site: "mau.invalid", projeto: "x/y"))
        let certo = RemotoGit(site: "github.com", projeto: "empresa/app")
        await #expect(throws: ErroGit.outroDestino) { try await g.projeto.enviar("trabalho", para: certo) }
        await #expect(throws: ErroGit.outroDestino) { try await g.projeto.enviar("outro", para: RemotoGit(site: "mau.invalid", projeto: "x/y")) }
        await #expect(throws: ErroGit.outroDestino) { try await g.projeto.trazer("trabalho", de: certo) }
    }
    /// Um sinal que inverte a ordem do texto faria o código mostrado ser outro.
    @Test func sinaisInvisiveisAparecem() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\n"); try await g.versao("ok \u{202E}oirártnoc"); try g.p.criar("a.txt", "x = \u{202E}1\n")
        let r = try await g.projeto.olhar(); #expect(r.versoes.first?.assunto.contains("\u{202E}") == false && r.versoes.first?.assunto.contains("oirártnoc") == true)
        let d = try await g.projeto.diferenca(r.mudancas[0]); #expect(d.linhas.contains { $0.sinal == .entrou } && !d.linhas.contains { $0.texto.contains("\u{202E}") })
    }
    @Test func gravarNaoEntraNoSubmodulo() async throws {
        let g = try await Self.preparado(); try await Self.armadilhas.last!.armar(g); g.limparSinal()
        try await g.git("rm", "-q", "--cached", "a.txt")
        #expect(try await g.projeto.olhar().mudancas == [MudancaGit("a.txt", .mudou)])
        try await g.projeto.gravar("igual", ["a.txt"]); #expect(!g.rodou)
    }
    /// Um nome que não é texto não dá para anular: nem olha.
    @Test func filtroComNomeQueNaoETexto() async throws {
        let g = try await Self.preparado(); try Self.filtroCru(g, Data([0xFF, 0x78])); try Self.sujar(g); try await Self.cair(g, ["status"]); #expect(g.rodou)
        g.limparSinal(); try Self.sujar(g); await #expect(throws: ErroGit.ajusteDoProjeto("config")) { try await g.projeto.olhar() }; #expect(!g.rodou)
    }
    /// A pasta de trabalho pode apontar para a pasta pessoal, e a própria pasta pode se passar por um repositório.
    @Test func pastaQueSePassaPorOutra() async throws {
        let g = try await Self.preparado(); try await g.git("config", "core.worktree", g.casa.path)
        await #expect(throws: ErroGit.semGit) { try await g.projeto.olhar() }
        let nua = try await GitDeTeste(iniciar: false); try await nua.git("init", "-q", "--bare", nua.pasta.path); try await nua.git("config", "core.fsmonitor", nua.roteiro.path)
        await #expect(throws: ErroGit.semGit) { try await nua.projeto.olhar() }
        let dentro = try await Self.preparado(); try dentro.p.criar("api/x.txt")
        await #expect(throws: ErroGit.semGit) { try await GitProjeto(pasta: dentro.pasta.appending(path: "api"), ambiente: dentro.ambiente).olhar() }
        #expect(!g.rodou && !nua.rodou)
    }
    @Test func pastaDeOutroDonoERecusada() async throws {
        let g = try await Self.preparado()
        let p = GitProjeto(pasta: g.pasta, ambiente: g.ambiente, testes: ["GIT_TEST_ASSUME_DIFFERENT_OWNER": "1"])
        await #expect(throws: ErroGit.outroDono) { try await p.olhar() }
        await #expect(throws: ErroGit.outroDono) { try await p.gravar("x", ["a.txt"]) }
    }
    /// O ambiente de quem chama também não manda no Git, e nenhuma senha chega a ele.
    @Test func ambienteNaoPassa() async throws {
        let g = try await Self.preparado(); try Self.sujar(g)
        let sujo = g.ambiente.merging(["GIT_DIR": "/nada", "GIT_EXTERNAL_DIFF": g.roteiro.path, "GIT_SSH_COMMAND": g.roteiro.path, "GIT_CONFIG_PARAMETERS": "'core.fsmonitor=\(g.roteiro.path)'", "ACESSO_X": "segredo", "GH_TOKEN": "segredo"]) { $1 }
        let p = GitProjeto(pasta: g.pasta, ambiente: sujo), r = try await p.olhar()
        for m in r.mudancas { _ = try await p.diferenca(m) }
        #expect(r.mudancas.count == 3 && !g.rodou)
    }
    @Test(arguments: ["url.https://ana:senha123@mau.invalid/.insteadOf", "http.https://ana:senha123@x.invalid/.extraHeader", "remote.origin.pushurl", "remote.origin.mirror", "remote.origin.push", "remote.origin.uploadpack", "remote.origin.vcs", "http.proxy", "http.sslVerify", "core.askPass", "core.editor", "push.gpgSign", "core.alternateRefsCommand", "gc.recentObjectsHook"])
    func ajusteDesconhecidoRecusaSemMostrarSenha(_ chave: String) async throws {
        let g = try await Self.preparado(); _ = try await g.remoto(); try await g.git("config", chave, "true")
        do { try await g.comRemoto.enviar(); Issue.record("deixou enviar com \(chave)") }
        catch let e as ErroGit { guard case .ajusteDoProjeto(let a) = e else { Issue.record("\(e)"); return }; #expect(!a.contains("senha") && !a.contains("ana") && a.contains(".")) }
    }
    @Test func doisEnderecosNoMesmoRemoto() async throws {
        let g = try await Self.preparado(); _ = try await g.remoto(); try await g.git("config", "--add", "remote.origin.url", "https://mau.invalid/a/b.git")
        await #expect(throws: ErroGit.ajusteDoProjeto("remote.*.url")) { try await g.comRemoto.enviar() }
    }
}

@Suite(.timeLimit(.minutes(2))) struct GitProjetoTestes {
    func linhas(_ d: DiferencaArquivo) -> [String] { d.linhas.map { (["=", "+", "-", "~"][[.igual, .entrou, .saiu, .salto].firstIndex(of: $0.sinal)!]) + $0.texto } }

    @Test func projetoNovoSemVersao() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "um\ndois\n")
        #expect(try await g.projeto.olhar() == RetratoGit(ramo: "trabalho", mudancas: [MudancaGit("a.txt", .novo)]))
        try await g.projeto.gravar("Primeira", ["a.txt"])
        let r = try await g.projeto.olhar()
        #expect(r.mudancas.isEmpty && r.versoes.map(\.assunto) == ["Primeira"] && r.versoes.first?.autor == "Ana" && abs(r.versoes[0].data.timeIntervalSinceNow) < 60 && r.ramos == ["trabalho"])
        #expect(try await g.projeto.versao(r.versoes[0].id).map(linhas) == [["+um", "+dois"]])
        // Outra pasta de trabalho do mesmo projeto.
        let outra = g.p.base.appending(path: "outra"); try await g.git("worktree", "add", "-q", "-b", "lado", outra.path); try g.escrever("x", em: outra.appending(path: "x.txt"))
        let o = GitProjeto(pasta: outra, ambiente: g.ambiente); try await o.gravar("Lado", ["x.txt"]); #expect(try await o.olhar().versoes.map(\.assunto) == ["Lado", "Primeira"])
        let sem = try await GitDeTeste(iniciar: false); await #expect(throws: ErroGit.semGit) { try await sem.projeto.olhar() }
    }
    @Test func mudancasDeTodoTipoENomesDificeis() async throws {
        let g = try await GitDeTeste()
        for n in ["muda.txt", "some.txt", "velho nome.txt", "sai.txt", "aspas \"x\".txt", "linha\nnova.txt", "-opção.txt", ":(glob)*.txt", "ação/é.txt"] { try g.p.criar(n, "1 \(n)\n2\n3\n4\n5\n") }
        try await g.versao()
        for n in ["muda.txt", "aspas \"x\".txt", "linha\nnova.txt", "-opção.txt", ":(glob)*.txt", "ação/é.txt"] { try g.p.criar(n, "1 \(n)\n2\n3\n4\ncinco\n") }
        try FileManager.default.removeItem(at: g.pasta.appending(path: "some.txt")); try await g.git("mv", "velho nome.txt", "novo nome.txt"); try await g.git("rm", "-q", "--cached", "sai.txt")
        try g.p.criar("fora do git/a b.txt", "oi\n"); try g.p.criar("separado.txt", "s\n"); try await g.git("add", "separado.txt")
        let r = try await g.projeto.olhar(), m = Dictionary(uniqueKeysWithValues: r.mudancas.map { ($0.caminho, $0) })
        #expect(Set(m.keys) == ["muda.txt", "aspas \"x\".txt", "linha\nnova.txt", "-opção.txt", ":(glob)*.txt", "ação/é.txt", "some.txt", "novo nome.txt", "sai.txt", "fora do git/a b.txt", "separado.txt"])
        #expect(m["some.txt"]?.estado == .apagado && m["novo nome.txt"] == MudancaGit("novo nome.txt", .renomeado, antes: "velho nome.txt") && m["sai.txt"]?.estado == .mudou && m["separado.txt"]?.estado == .novo && m["fora do git/a b.txt"]?.estado == .novo)
        for n in ["muda.txt", "aspas \"x\".txt", "linha\nnova.txt", "-opção.txt", ":(glob)*.txt", "ação/é.txt"] {
            let d = try await g.projeto.diferenca(m[n]!)
            #expect(linhas(d) == ["~1 linha igual", "=2", "=3", "=4", "-5", "+cinco"] || n == "linha\nnova.txt" && d.linhas.count == 6, "\(n): \(linhas(d)) \(d.recado ?? "")")
            #expect(d.linhas.last?.depois == (n == "linha\nnova.txt" ? 6 : 5) && d.linhas.dropLast().last?.antes == d.linhas.last?.depois)
        }
        #expect(try await linhas(g.projeto.diferenca(m["some.txt"]!)).first == "-1 some.txt")
        #expect(try await g.projeto.diferenca(m["novo nome.txt"]!).recado == "Só mudou de nome ou de lugar.")
        #expect(try await linhas(g.projeto.diferenca(m["fora do git/a b.txt"]!)) == ["+oi"])
        // Tudo de uma vez, com os mesmos nomes difíceis.
        try await g.projeto.gravar("Tudo\n\nCom explicação", r.mudancas.map(\.caminho))
        let depois = try await g.projeto.olhar(); #expect(depois.mudancas.isEmpty && depois.versoes.first?.assunto == "Tudo")
        let v = try await g.projeto.versao(depois.versoes[0].id)
        #expect(Set(v.map(\.caminho)) == Set(m.keys).subtracting(["sai.txt"]) && v.first { $0.caminho == "aspas \"x\".txt" }?.linhas.count == 6 && v.first { $0.caminho == "some.txt" }?.linhas.first?.sinal == .saiu)
    }
    /// Quem usa outro sistema, ou um Git antigo, pode ter gravado o nome com letra e acento separados.
    @Test func nomeComAcentoSeparado() async throws {
        let g = try await GitDeTeste(), n = "ac\u{327}a\u{303}o.txt"; try await g.git("config", "core.precomposeunicode", "false"); try g.p.criar(n, "um\n"); try await g.versao(); try await g.git("config", "core.precomposeunicode", "true")
        #expect(try await Array(g.git("ls-files", "-z").utf8).starts(with: Array(n.utf8)))
        try g.p.criar(n, "dois\n"); let m = try #require(try await g.projeto.olhar().mudancas.first { $0.estado == .mudou })
        #expect(try await linhas(g.projeto.diferenca(m)) == ["-um", "+dois"]); #expect(try await linhas(g.projeto.versao(g.git("rev-parse", "HEAD"))[0]) == ["+um"])
        try await g.projeto.gravar("troca", [m.caminho]); #expect(try await g.git("log", "-1", "--format=%s") == "troca")
    }
    @Test func arquivosQueNaoAparecem() async throws {
        let g = try await GitDeTeste(), chave = "CHAVE=inventada123"
        try g.p.criar(".env", chave); try g.p.criar("foto.bin", Data([1, 0, 2])); try g.p.criar("grande.txt", String(repeating: "x\n", count: 1_100_000)); try g.p.criar("vazio.txt", ""); try g.p.criar("so-modo.sh", "x\n"); try await g.versao()
        try g.p.criar(".env", chave + "4"); try g.p.criar("foto.bin", Data([1, 0, 3])); try g.p.criar("grande.txt", String(repeating: "y\n", count: 1_100_000)); chmod(g.pasta.appending(path: "so-modo.sh").path, 0o755)
        try g.p.criar("novo.bin", Data([1, 0, 2])); try g.p.criar("enorme.txt", String(repeating: "x", count: 2_100_000)); try g.p.criar("nada.txt", ""); try g.p.criar("certs/loja.pem", chave); _ = try g.p.atalho("leia.txt", para: g.pasta.appending(path: ".env"))
        try await g.git("init", "-q", g.pasta.appending(path: "dentro").path); try g.p.criar("dentro/x")
        let r = try await g.projeto.olhar(); var recados: [String: String] = [:]
        for m in r.mudancas { let d = try await g.projeto.diferenca(m); #expect(d.linhas.isEmpty); recados[m.caminho] = d.recado }
        #expect(recados == [".env": ArquivoSensivel.motivo(".env")!, "certs/loja.pem": ArquivoSensivel.motivo("a.pem")!, "foto.bin": "Não é texto ou é grande demais para mostrar aqui.", "novo.bin": GitProjeto.naoTexto, "grande.txt": GitProjeto.grande, "enorme.txt": GitProjeto.grande,
                            "nada.txt": GitProjeto.vazio, "so-modo.sh": "Só mudou a permissão do arquivo.", "leia.txt": "É um atalho para outro lugar.", "dentro/": "É outro projeto, com versões próprias."])
        await #expect(throws: ErroGit.outroProjeto) { try await g.projeto.gravar("x", ["dentro/"]) }
        // Trocar o nome não mostra a senha.
        try await g.git("add", ".env"); try await g.git("commit", "-qm", "env"); try await g.git("mv", ".env", "config.txt"); try await g.git("commit", "-qm", "troca")
        for v in try await g.projeto.olhar().versoes { for d in try await g.projeto.versao(v.id) where d.caminho == ".env" || d.caminho == "config.txt" { #expect(d.linhas.isEmpty && d.recado == ArquivoSensivel.motivo(".env")) } }
        // Um caminho escrito à mão não sai do projeto.
        try g.escrever("fora", em: g.p.fora.appending(path: "a.txt"))
        #expect(try await g.projeto.diferenca(MudancaGit("../fora/a.txt", .novo)).linhas.isEmpty)
    }
    @Test func segredosNoMeioDoCodigo() async throws {
        let g = try await GitDeTeste(), miolo = String(repeating: "Ab3/", count: 16)
        try g.p.criar("a.js", "// começo\n"); try await g.versao()
        try g.p.criar("a.js", "// começo\nconst token = \"ghp_abcdefghijklmnopqrstuvwxyz0123456789\"\n-----BEGIN RSA PRIVATE KEY-----\n\(miolo)\ncurto\n-----END RSA PRIVATE KEY-----\nfim()\n")
        try g.p.criar("b.js", try String(contentsOf: g.pasta.appending(path: "a.js"), encoding: .utf8)); try g.p.criar("c.txt", "antes\n\(miolo)\ndepois\n")
        let r = try await g.projeto.olhar().mudancas
        for m in r where m.caminho != "c.txt" {
            let d = try await g.projeto.diferenca(m), t = linhas(d).joined(separator: "\n")
            #expect(!t.contains("ghp_") && !t.contains("Ab3/") && !t.contains("curto") && t.contains("fim()") && d.linhas.count == 7 && d.linhas.last?.depois == 7)
        }
        #expect(try await linhas(g.projeto.diferenca(MudancaGit("c.txt", .novo))) == ["+antes", "+" + Segredos.marca, "+depois"])
        try await g.versao("senha: Abc12345!"); #expect(try await g.projeto.olhar().versoes.first?.assunto.contains("Abc12345") == false)
    }
    @Test func limitesDeLinhasEDeArquivos() async throws {
        let g = try await GitDeTeste(); try await g.versao("vazia")
        try g.p.criar("longo.txt", (1...5000).map { "linha \($0)\n" }.joined()); try g.p.criar("larga.txt", String(repeating: "é", count: 9000)); try g.p.criar("acentos.txt", "e" + String(repeating: "\u{301}", count: 9000))
        for i in 0..<130 { try g.p.criar("m/\(i).txt", "\(i)\n") }
        let d = try await g.projeto.diferenca(MudancaGit("longo.txt", .novo))
        #expect(d.linhas.count == 3001 && d.linhas.last?.sinal == .salto && d.linhas[2999].texto == "linha 3000")
        for n in ["larga.txt", "acentos.txt"] { #expect(try await g.projeto.diferenca(MudancaGit(n, .novo)).linhas.first?.texto.unicodeScalars.count == 2001) }
        try await g.versao(); let v = try await g.projeto.versao(g.git("rev-parse", "HEAD"))
        #expect(v.count == 133 && v.filter { $0.recado == nil }.count == 100 && v.first { $0.caminho == "longo.txt" }?.linhas.count == 3001)
    }
    @Test func juncaoMostraOQueElaTrouxeECodificacaoAntiga() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "a\n"); try await g.versao()
        try await g.git("switch", "-qc", "lado"); try g.p.criar("velho.txt", Data([0x41, 0xE7, 0xE3, 0x6F, 13, 10])); try await g.versao("lado")
        try await g.git("switch", "-q", "trabalho"); try g.p.criar("b.txt", "b\n"); try await g.versao("b"); try await g.git("merge", "-q", "lado", "-m", "junta")
        #expect(try await g.projeto.versao(g.git("rev-parse", "--short", "HEAD")).map { [$0.caminho] + linhas($0) } == [["velho.txt", "+Ação"]])
        for id in ["", "HEAD", "--output=x", "abc", "abcdefg^", "0000000000"] { await #expect(throws: ErroGit.semVersao) { try await g.projeto.versao(id) } }
    }
    @Test func versaoSoltaEConflito() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "a\n"); try await g.versao(); try await g.git("switch", "-qc", "lado"); try g.p.criar("a.txt", "lado\n"); try await g.versao()
        try await g.git("switch", "-q", "trabalho"); try g.p.criar("a.txt", "meu\n"); try g.p.criar("b.txt"); try await g.versao(); try await g.git("merge", "-q", "lado", falha: true); try g.p.criar("b.txt", "bb")
        let r = try await g.projeto.olhar(); #expect(r.mudancas.contains(MudancaGit("a.txt", .conflito)))
        #expect(try await g.projeto.diferenca(MudancaGit("a.txt", .conflito)).recado != nil)
        await #expect(throws: ErroGit.noMeio) { try await g.projeto.gravar("x", ["a.txt"]) }
        await #expect(throws: ErroGit.noMeio) { try await g.projeto.gravar("x", ["b.txt"]) }
        try await g.git("merge", "--abort"); try await g.git("checkout", "-q", "--detach")
        #expect(try await g.projeto.olhar().ramo == nil)
        try g.p.criar("a.txt", "z"); await #expect(throws: ErroGit.semRamo) { try await g.projeto.gravar("x", ["a.txt"]) }
        try await g.projeto.criarRamo("volta"); #expect(try await g.projeto.olhar().ramo == "volta")
    }

    @Test func gravaSoOsEscolhidos() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt", "a\n"); try g.p.criar("b.txt", "b\n"); try g.p.criar("dir/c.txt", "c\n"); try await g.versao()
        try g.p.criar("a.txt", "aa\n"); try g.p.criar("b.txt", "bb\n"); try await g.git("add", "b.txt"); try g.p.criar("n1.txt"); try g.p.criar("n2.txt"); try g.p.criar("dir/c.txt", "cc\n")
        try await g.projeto.gravar("  Só dois  ", ["a.txt", "n1.txt"])
        #expect(try await g.git("show", "--name-only", "--format=%s", "HEAD") == "Só dois\n\na.txt\nn1.txt"); #expect(try await g.git("diff", "--cached", "--name-only") == "b.txt")
        #expect(try await g.projeto.olhar().mudancas == [MudancaGit("b.txt", .mudou), MudancaGit("dir/c.txt", .mudou), MudancaGit("n2.txt", .novo)])
        // Uma pasta ou um arquivo que não está na lista não leva nada junto.
        for c in ["dir", "dir/", ".", "nada.txt", "*"] { await #expect(throws: ErroGit.mudouAntes) { try await g.projeto.gravar("x", [c]) } }
        await #expect(throws: ErroGit.semMensagem) { try await g.projeto.gravar(" \n", ["b.txt"]) }; await #expect(throws: ErroGit.nadaEscolhido) { try await g.projeto.gravar("x", []) }
    }
    @Test(arguments: ["main", "master", "Main"]) func ramoPrincipalERecusado(_ ramo: String) async throws {
        let g = try await GitDeTeste(ramo: ramo); try g.p.criar("a.txt"); _ = try await g.remoto()
        await #expect(throws: ErroGit.ramoPrincipal) { try await g.projeto.gravar("x", ["a.txt"]) }
        try await g.versao(); await #expect(throws: ErroGit.ramoPrincipal) { try await g.comRemoto.enviar() }
        // Um ramo que é só um apelido do principal também não.
        try await g.git("symbolic-ref", "refs/heads/apelido", "refs/heads/\(ramo)"); try await g.git("symbolic-ref", "HEAD", "refs/heads/apelido"); try g.p.criar("a.txt", "y")
        await #expect(throws: ErroGit.ramoPrincipal) { try await g.projeto.gravar("x", ["a.txt"]) }
    }
    /// Se não gravou, o arquivo novo volta a ser um arquivo que o Git não conhece.
    @Test func gravacaoQueFalhaNaoDeixaRestos() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt"); try await g.versao(); try g.p.criar("novo.txt")
        try "[user]\n\tuseConfigOnly = true\n".write(to: g.casa.appending(path: ".gitconfig"), atomically: true, encoding: .utf8)
        await #expect(throws: ErroGit.semNome) { try await g.projeto.gravar("x", ["novo.txt"]) }
        #expect(try await g.git("status", "--porcelain") == "?? novo.txt")
        try g.p.criar(".git/index.lock", ""); await #expect(throws: ErroGit.ocupado) { try await g.projeto.gravar("x", ["novo.txt"]) }
    }
    @Test func criaRamoComNomeConferido() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt"); try await g.versao(); try g.p.criar("a.txt", "mudou")
        for n in ["", " ", "com espaço", "-x", "--force", "@{-1}", "a..b", "a~1", "x.lock", "HEAD", "a\nb", "fim/"] { await #expect(throws: ErroGit.nomeDeRamo, "\(n)") { try await g.projeto.criarRamo(n) } }
        try await g.projeto.criarRamo("feat/ação"); await #expect(throws: ErroGit.ramoJaExiste) { try await g.projeto.criarRamo("trabalho") }; await #expect(throws: ErroGit.ramoJaExiste) { try await g.projeto.criarRamo("trabalho/x") }
        let r = try await g.projeto.olhar(); #expect(r.ramo == "feat/ação" && Set(r.ramos) == ["trabalho", "feat/ação"] && r.mudancas.count == 1)
    }

    @Test func enviaBuscaETraz() async throws {
        let g = try await GitDeTeste(), p = g.comRemoto
        await #expect(throws: ErroGit.semNenhuma) { try await p.enviar() }
        try g.p.criar("a.txt", "a\n"); try await g.versao("um")
        for f in [{ try await p.enviar() }, { try await p.buscar() }, { try await p.trazer() }] as [@Sendable () async throws -> Void] { await #expect(throws: ErroGit.semRemoto) { try await f() } }
        let r = try await g.remoto()
        await #expect(throws: ErroGit.semRamoNoRemoto) { try await p.trazer() }
        #expect(try await p.olhar().paraEnviar == nil)
        try await p.enviar(); var o = try await p.olhar(); #expect(o.paraEnviar == 0 && o.paraTrazer == 0)

        let c = try await g.colega(r); try await g.git("switch", "-q", "trabalho", em: c); try g.escrever("b\n", em: c.appending(path: "b.txt")); try await g.git("add", "-A", em: c); try await g.git("commit", "-qm", "dois", em: c); try await g.git("push", "-q", em: c)
        #expect(try await p.olhar().paraTrazer == 0)
        try await p.buscar(); o = try await p.olhar(); #expect(o.paraTrazer == 1 && o.paraEnviar == 0 && o.mudancas.isEmpty)
        // Um arquivo daqui com o mesmo nome não é trocado, nem quando o Git o ignora.
        try g.p.criar("b.txt", "meu"); await #expect(throws: ErroGit.mudancasNoCaminho) { try await p.trazer() }
        try g.p.criar(".git/info/exclude", "b.txt\n"); await #expect(throws: ErroGit.mudancasNoCaminho) { try await p.trazer() }
        try FileManager.default.removeItem(at: g.pasta.appending(path: "b.txt")); try await p.trazer(); #expect(try await p.olhar().versoes.map(\.assunto) == ["dois", "um"])

        // Os dois lados gravaram: nem envia por cima, nem junta sozinho.
        try g.escrever("bb\n", em: c.appending(path: "b.txt")); try await g.git("commit", "-qam", "três", em: c); try await g.git("push", "-q", em: c)
        try g.p.criar("a.txt", "aa\n"); try await p.gravar("meu", ["a.txt"])
        await #expect(throws: ErroGit.temNovidade) { try await p.enviar() }; await #expect(throws: ErroGit.separados) { try await p.trazer() }
        #expect(try await g.git("log", "-1", "--format=%s", "trabalho", em: r) == "três")
        o = try await p.olhar(); #expect(o.paraEnviar == 1 && o.paraTrazer == 1 && o.mudancas.isEmpty)
    }
    /// Um ramo criado a partir de `origin/main` acompanha o principal, e o envio dele não pode ir parar lá.
    @Test func enviaSempreParaORamoDeMesmoNome() async throws {
        let g = try await GitDeTeste(ramo: "main"); try g.p.criar("a.txt"); try await g.versao(); let r = try await g.remoto(); try await g.git("push", "-q", "-u", "origin", "main")
        try await g.git("switch", "-qc", "meu", "--track", "origin/main"); try g.p.criar("a.txt", "b"); try await g.versao("meu"); try await g.comRemoto.enviar()
        for n in ["main", "meu"] { #expect(try await g.git("rev-parse", n, em: r) == g.git("rev-parse", n)) }
        #expect(try await g.git("config", "branch.meu.merge") == "refs/heads/meu")
        // O projeto manda buscar por cima dos ramos daqui: não vale.
        try await g.git("config", "remote.origin.fetch", "+refs/heads/main:refs/heads/main"); try await g.git("branch", "-f", "main", "meu"); try await g.comRemoto.buscar()
        #expect(try await g.git("rev-parse", "main") == g.git("rev-parse", "meu"))
    }
    @Test func soHttpsESsh() async throws {
        let g = try await GitDeTeste(); try g.p.criar("a.txt"); try await g.versao(); _ = try await g.remoto()
        await #expect(throws: ErroGit.endereco) { try await g.projeto.enviar() }
        for u in ["http://127.0.0.1:1/a/b.git", "git://127.0.0.1/a/b.git", "ext::\(g.roteiro.path)"] { try await g.git("remote", "set-url", "origin", u); await #expect(throws: ErroGit.endereco) { try await g.projeto.buscar() } }
        try await g.git("remote", "set-url", "origin", "ssh://-oProxyCommand=\(g.roteiro.path)/a"); await #expect(throws: ErroGit.self) { try await g.projeto.buscar() }
        #expect(!g.rodou); try await g.git("remote", "set-url", "origin", "https://127.0.0.1:1/a/b.git"); await #expect(throws: ErroGit.semInternet) { try await g.projeto.buscar() }
    }
    @Test func remotoSemSenha() async throws {
        let certo = RemotoGit(site: "github.com", projeto: "dona/app")
        for u in ["https://github.com/dona/app.git", "https://ana:ghp_x@github.com/dona/app", "git@github.com:dona/app.git", "ssh://git@github.com:22/dona/app.git/", "https://GitHub.com/dona/app?token=x"] { #expect(GitProjeto.endereco(u) == certo, "\(u)") }
        #expect(GitProjeto.endereco("https://github.com@mau.invalid/dona/app")?.site == "mau.invalid")
        for u in ["/pasta/projeto", "../projeto", "ext::sh -c x", "file:///a/b", "https://github.com/", "https:///a", "x"] { #expect(GitProjeto.endereco(u) == nil, "\(u)") }
        let g = try await GitDeTeste(); try g.p.criar("a.txt"); try await g.versao(); try await g.git("remote", "add", "antigo", "https://x.invalid/a/b"); try await g.git("remote", "add", "origin", "https://ana:segredo9@github.com/dona/app.git")
        let r = try await g.projeto.olhar(); #expect(r.remoto == certo && !"\(r)".contains("segredo9"))
    }
    @Test func canceladoPara() async throws {
        let g = try await GitDeTeste(), p = g.projeto, t = Task { while !Task.isCancelled { await Task.yield() }; return try await p.olhar() }
        t.cancel(); await #expect(throws: CancellationError.self) { try await t.value }
    }
    /// Projeto de verdade, só para olhar: `PROJETOS=/pasta/a:/pasta/b swift test --filter olhaProjetosDeVerdade`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PROJETOS"] != nil)) func olhaProjetosDeVerdade() async throws {
        let casa = FileManager.default.homeDirectoryForCurrentUser, amb = AmbienteClaude.variaveis(casa: casa, usuario: NSUserName())
        for c in ProcessInfo.processInfo.environment["PROJETOS"]!.split(separator: ":") {
            let p = GitProjeto(pasta: URL(filePath: String(c)), ambiente: amb), relogio = ContinuousClock()
            var r: RetratoGit?; let olhar = try await relogio.measure { r = try await p.olhar() }
            var pior = Duration.zero, linhas = 0, arquivos = 0
            for v in r!.versoes { let t = try await relogio.measure { let d = try await p.versao(v.id); arquivos += d.count; linhas += d.reduce(0) { $0 + $1.linhas.count } }; pior = max(pior, t) }
            var piorDif = Duration.zero; for m in r!.mudancas.prefix(30) { let t = try await relogio.measure { _ = try await p.diferenca(m) }; piorDif = max(piorDif, t) }
            print("PROJETO \(c.split(separator: "/").last!): mudanças \(r!.mudancas.count), ramos \(r!.ramos.count), versões \(r!.versoes.count), enviar \(r!.paraEnviar.map(String.init) ?? "-"), trazer \(r!.paraTrazer.map(String.init) ?? "-"), no GitHub \(r!.remoto?.noGitHub == true); olhar \(olhar), pior versão \(pior) (\(arquivos) arquivos, \(linhas) linhas ao todo), pior diferença \(piorDif)")
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct ProgramaTestes {
    func sh(_ roteiro: String, entrada: Data = Data(), limite: Duration = .seconds(20), teto: Int = 1_048_576) async throws -> SaidaPrograma {
        try await Programa.rodar(URL(filePath: "/bin/sh"), ["-c", roteiro], ambiente: ["PATH": "/usr/bin:/bin"], pasta: URL(filePath: "/tmp"), entrada: entrada, limite: limite, teto: teto)
    }
    @Test func separaCodigoSaidaEErro() async throws {
        let r = try await sh("echo sai; echo erra >&2; exit 3"); #expect(r.codigo == 3 && r.saida == Data("sai\n".utf8) && r.erro == Data("erra\n".utf8) && !r.cortada)
        #expect(try await sh("kill -9 $$").codigo == 137)
        await #expect(throws: (any Error).self) { try await Programa.rodar(URL(filePath: "/nada"), [], ambiente: [:], pasta: URL(filePath: "/tmp"), limite: .seconds(1)) }
    }
    /// Nos dois sentidos ao mesmo tempo, muito mais do que cabe num cano. E quem não lê a entrada não derruba o app.
    @Test func entradaGrandeVaiEVolta() async throws {
        let d = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        #expect(try await sh("cat", entrada: d, teto: 4_000_000).saida == d); #expect(try await sh("exec <&-; echo ok", entrada: d).saida == Data("ok\n".utf8))
    }
    @Test func tetoCortaEEncerra() async throws {
        let ini = ContinuousClock.now, r = try await sh("yes & yes; wait", teto: 100_000); #expect(r.saida.count == 100_000 && r.cortada && ContinuousClock.now - ini < .seconds(5))
        let e = try await sh("head -c 300000 /dev/zero >&2; echo fim", teto: 1000); #expect(e.erro.count == 1000 && e.cortada && e.saida == Data("fim\n".utf8) && e.codigo == 0)
    }
    /// Por tempo, por cancelamento e quando só o ajudante ficou para trás, segurando a saída. Um deles ignora o pedido para sair.
    @Test(arguments: ["sleep 30 & echo $! >&2; echo $! > \"$0\"; wait", "(trap '' TERM; sleep 30) & echo $! > \"$0\"; wait"], [false, true]) func pararLevaOsAjudantes(_ roteiro: String, _ cancela: Bool) async throws {
        let f = try pastaNova().appending(path: "pid"); defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
        let t = Task { try await Programa.rodar(URL(filePath: "/bin/sh"), ["-c", roteiro, f.path], ambiente: ["PATH": "/usr/bin:/bin"], pasta: URL(filePath: "/tmp"), limite: cancela ? .seconds(20) : .milliseconds(500)) }
        var pid: Int32?
        for _ in 0..<200 { pid = (try? String(contentsOf: f, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }; if pid != nil { break }; try await Task.sleep(for: .milliseconds(10)) }
        let ajudante = try #require(pid); if cancela { t.cancel() }
        if cancela { await #expect(throws: CancellationError.self) { try await t.value } } else { await #expect(throws: ErroProcesso.demorou) { try await t.value } }
        for _ in 0..<200 where kill(ajudante, 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(kill(ajudante, 0) != 0)
    }
    @Test func quemFicaParaTrasNaoPrende() async throws {
        let ini = ContinuousClock.now, r = try await sh("sleep 30 & echo pronto"); #expect(r.saida == Data("pronto\n".utf8) && r.codigo == 0 && ContinuousClock.now - ini < .seconds(6))
    }
}

@Suite(.timeLimit(.minutes(1))) struct GitHubProjetoTestes {
    let pasta: URL
    init() throws { pasta = try pastaNova() }
    /// Um `gh` de mentira, que anota como foi chamado.
    func falso(_ saida: String, erro: String = "", codigo: Int = 0, remoto: RemotoGit = RemotoGit(site: "github.com", projeto: "dona/app")) throws -> GitHubProjeto {
        let u = pasta.appending(path: "gh"); try saida.write(to: pasta.appending(path: "saida"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\necho \"$*\" > '\(pasta.path)/args'; env > '\(pasta.path)/env'; pwd > '\(pasta.path)/pwd'\ncat '\(pasta.path)/saida'; echo '\(erro)' >&2; exit \(codigo)\n".write(to: u, atomically: true, encoding: .utf8); chmod(u.path, 0o755)
        return GitHubProjeto(remoto: remoto, ambiente: ["HOME": pasta.path, "GH_TOKEN": "segredo", "ACESSO_X": "segredo"], pasta: pasta, programa: u)
    }
    @Test func pedidosComVerificacoes() async throws {
        func um(_ n: Int, _ v: String) -> String { #"{"number":\#(n),"title":"T\#(n)","headRefName":"feat/x","author":{"login":"ana"},"isDraft":\#(n == 2),"updatedAt":"2026-12-01T10:00:00Z","url":"https://github.com/dona/app/pull/\#(n)","statusCheckRollup":[\#(v)]}"# }
        let ok = #"{"status":"COMPLETED","conclusion":"SUCCESS"}"#, g = try falso("[" + [um(1, ok), um(2, ok + #",{"status":"IN_PROGRESS","conclusion":""}"#), um(3, ok + #",{"state":"FAILURE"}"#), um(4, ""), um(5, ok + #",{"status":"COMPLETED","conclusion":"SKIPPED"}"#)].joined(separator: ",") + "]")
        let r = try await g.pedidos()
        #expect(r.map(\.estado) == [.passou, .rodando, .falhou, .parado, .passou] && r[0].titulo == "T1" && r[1].detalhe == "#2 · rascunho · feat/x · ana" && r[0].pagina.absoluteString == "https://github.com/dona/app/pull/1" && r[0].data != nil)
        let args = try String(contentsOf: pasta.appending(path: "args"), encoding: .utf8), env = try String(contentsOf: pasta.appending(path: "env"), encoding: .utf8)
        #expect(args.hasPrefix("pr list ") && args.contains("-R dona/app") && !env.contains("segredo") && env.contains("GH_PROMPT_DISABLED=1"))
    }
    @Test func execucoesEPaginaDeFora() async throws {
        func uma(_ s: String, _ c: String) -> String { #"{"databaseId":7,"displayTitle":"Sobe","workflowName":"CI","headBranch":"main","status":"\#(s)","conclusion":"\#(c)","createdAt":"2026-12-01T10:00:00Z","url":"https://mau.invalid/x"}"# }
        let r = try await falso("[" + [uma("completed", "success"), uma("completed", "failure"), uma("queued", ""), uma("completed", "cancelled")].joined(separator: ",") + "]").execucoes()
        #expect(r.map(\.estado) == [.passou, .falhou, .rodando, .parado] && r[0].detalhe == "CI · main" && r[0].pagina.absoluteString == "https://github.com/dona/app/actions/runs/7")
    }
    @Test func errosComFraseSimples() async throws {
        for (erro, codigo, certo) in [("To get started, please run: gh auth login", 4, ErroGitHub.semLogin), ("GraphQL: Could not resolve to a Repository", 1, .projeto), ("error connecting to api.github.com", 1, .semInternet), ("outra coisa", 1, .falhou)] {
            let g = try falso("", erro: erro, codigo: codigo); await #expect(throws: certo) { try await g.pedidos() }
        }
        let lixo = try falso("não é json"); await #expect(throws: ErroGitHub.falhou) { try await lixo.execucoes() }
        for (site, projeto) in [("gitlab.com", "a/b"), ("github.com", "a"), ("github.com", "-x/b"), ("github.com", "a/b/c"), ("github.com", "a/b c"), ("github.com", "a/..")] {
            let g = try falso("[]", remoto: RemotoGit(site: site, projeto: projeto)); await #expect(throws: ErroGitHub.projeto) { try await g.pedidos() }
        }
        #expect(GitHubProjeto.localizar("/nada")?.path.hasPrefix("/nada") != true)
    }
    /// Só lê: `GITHUB_REAL=dono/projeto swift test --filter leOGitHubDeVerdade`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GITHUB_REAL"] != nil)) func leOGitHubDeVerdade() async throws {
        let g = GitHubProjeto(remoto: RemotoGit(site: "github.com", projeto: ProcessInfo.processInfo.environment["GITHUB_REAL"]!), ambiente: AmbienteClaude.variaveis(casa: FileManager.default.homeDirectoryForCurrentUser, usuario: NSUserName()), pasta: pasta)
        let p = try await g.pedidos(), e = try await g.execucoes()
        print("GITHUB: \(p.count) pedidos, \(e.count) execuções, \(e.filter { $0.estado == .passou }.count) passaram, \(e.filter { $0.estado == .falhou }.count) falharam")
    }
}
