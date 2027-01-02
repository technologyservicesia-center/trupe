import Foundation

/// O que a pessoa tirou da pasta para trazer depois (stash).
public struct GuardadoGit: Sendable, Equatable, Identifiable {
    /// `ramo`: onde ela estava ao guardar.
    public let id: String, nome: String, ramo: String?, data: Date
    public init(id: String, nome: String, ramo: String?, data: Date) { self.id = id; self.nome = nome; self.ramo = ramo; self.data = data }
}

/// Trocar de ramo, descartar, guardar de lado e desfazer. O Git apaga sem avisar o que está no caminho dele: aqui tudo é conferido antes.
extension GitProjeto {
    private static let situacao = ["status", "--porcelain=v2", "-z", "--branch", "--untracked-files=all", "--ignore-submodules=all", "--find-renames"]

    // MARK: trocar de ramo

    /// O que não foi gravado vai junto. Se bater de frente com o outro ramo, nada muda.
    public func trocarRamo(_ nome: String) async throws {
        let a = try await liberar(), r = try await rodar(a.olhar, ["check-ref-format", "--branch", nome])
        // Um projeto baixado pode trazer um ramo chamado "-f".
        guard r.codigo == 0, r.saida == Data("\(nome)\n".utf8) else { throw ErroGit.nomeDeRamo }
        guard try await ramos(a, nome).contains(where: { $0.nome == nome }) else { throw ErroGit.ramoSumiu }
        // `--no-overwrite-ignore`: sem isso, um arquivo ignorado, como o das senhas, seria trocado calado.
        do { try await ateOFim { try await mudar(a, ["switch", "--quiet", "--no-guess", "--no-overwrite-ignore", nome], limite: Self.demorada) } }
        catch ErroGit.mudancasNoCaminho { throw ErroGit.mudancasNoRamo }
    }

    // MARK: descartar

    /// O arquivo volta a ser o da última versão. O que estava na pasta vai antes para a Lixeira; se o Git falhar, volta dela.
    public func descartar(_ m: MudancaGit, lixeira: @escaping @Sendable (URL) throws -> Void) async throws {
        let a = try await liberar(); try await semJuncao(a)
        let e = Self.estado(try await ler(a, Self.situacao))
        guard let c = e.mudancas.first(where: { $0 == m }) else { throw ErroGit.mudouAntes }
        guard !c.caminho.hasSuffix("/") else { throw ErroGit.outroProjeto }
        guard c.estado != .conflito else { throw ErroGit.noMeio }
        try await ateOFim {
            let volta = c.estado == .apagado ? nil : try tirar(c.caminho, lixeira)
            do {
                let antigo = c.antes ?? c.caminho
                if c.estado != .novo, !Self.livre(antigo, em: pasta) { throw ErroGit.lugarOcupado(antigo) }
                // O nome novo sai primeiro, e só da lista do Git: quando muda só a maiúscula, os dois nomes são o mesmo arquivo no disco.
                if c.estado == .renomeado || c.estado == .novo && !e.desconhecidos.contains(c.caminho) { try await mudar(a, ["update-index", "--force-remove", "-z", "--stdin"], entrada: Data(c.caminho.utf8)) }
                guard c.estado != .novo else { return }
                try await mudar(a, ["restore", "--quiet", "--source=HEAD", "--staged", "--worktree", "--pathspec-from-file=-", "--pathspec-file-nul"], entrada: Data(antigo.utf8), limite: Self.demorada)
            } catch {
                if let volta, !volta() { throw ErroGit.ficouNaLixeira }
                throw error
            }
        }
    }
    /// Manda para a Lixeira e devolve como trazer de lá, sem nunca escrever por cima de outro arquivo.
    private func tirar(_ caminho: String, _ lixeira: (URL) throws -> Void) throws -> () -> Bool {
        let u = pasta.appending(path: caminho); var s = stat(), t = stat()
        guard Self.dentro(caminho, em: pasta), lstat(u.path, &s) == 0, [S_IFREG, S_IFLNK].contains(s.st_mode & S_IFMT) else { throw ErroGit.mudouAntes }
        // O descritor acompanha o arquivo e diz onde ele foi parar: na Lixeira, ele pode ganhar outro nome.
        let d = open(u.path, O_EVTONLY | O_SYMLINK | O_CLOEXEC); defer { if d >= 0 { close(d) } }
        do { try lixeira(u) } catch { throw ErroGit.semLixeira }
        guard lstat(u.path, &t) != 0 || t.st_ino != s.st_ino else { throw ErroGit.semLixeira }
        var l = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        let onde = d >= 0 && fcntl(d, F_GETPATH, &l) == 0 ? l : nil, numero = s.st_ino
        return { var x = stat(); return onde.map { lstat($0, &x) == 0 && x.st_ino == numero && renamex_np($0, u.path, UInt32(RENAME_EXCL)) == 0 } ?? false }
    }
    /// Todas as pastas até o arquivo são pastas de verdade, dentro do projeto.
    private static func dentro(_ caminho: String, em pasta: URL) -> Bool { olhar(caminho, em: pasta).pastas }
    /// Não há nada no lugar do arquivo, nem um arquivo ou atalho onde deveria haver uma pasta. O Git apagaria de vez o que estivesse ali.
    static func livre(_ caminho: String, em pasta: URL) -> Bool { let r = olhar(caminho, em: pasta); return r.pastas && !r.existe }
    private static func olhar(_ caminho: String, em pasta: URL) -> (pastas: Bool, existe: Bool) {
        // Byte a byte: para `String`, uma barra seguida de um acento solto é outra letra.
        let p = caminho.utf8.split(separator: 47, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        guard !p.contains(where: { ["", ".", ".."].contains($0) }) else { return (false, true) }
        var c = pasta.path, s = stat()
        for (i, n) in p.enumerated() {
            c += "/" + n
            if lstat(c, &s) != 0 { return (errno == ENOENT, false) }
            if i < p.count - 1, s.st_mode & S_IFMT != S_IFDIR { return (false, false) }
        }
        return (true, true)
    }

    // MARK: guardar de lado

    /// Tira da pasta tudo o que não foi gravado, inclusive os arquivos novos. O que o projeto ignora fica onde está.
    public func guardar(_ nome: String) async throws {
        let a = try await liberar(); try await semJuncao(a)
        let e = Self.estado(try await ler(a, Self.situacao))
        guard !e.novo else { throw ErroGit.semPrimeira }
        guard !e.mudancas.contains(where: { $0.estado == .conflito }) else { throw ErroGit.noMeio }
        // Um projeto dentro deste tem versões próprias, e o Git não o tira daqui.
        guard e.mudancas.contains(where: { !$0.caminho.hasSuffix("/") }) else { throw ErroGit.nadaParaGuardar }
        try await nadaSePerde(a)
        let limpo = String(nome.unicodeScalars.prefix(200).map { $0.properties.generalCategory == .control ? " " : Character($0) }).trimmingCharacters(in: .whitespaces)
        try await ateOFim { try await mudar(solto(a), ["stash", "push", "--quiet", "--include-untracked", "--message=\(limpo.isEmpty ? "Guardado pela Trupe" : limpo)"], limite: Self.demorada) }
    }
    /// Guardar termina com um `reset --hard`, que apaga calado o que estiver no lugar de um arquivo das versões e não tiver ido para o guardado:
    /// algo que o projeto ignora, uma pasta com Git próprio ou um arquivo que ele manda não olhar.
    private func nadaSePerde(_ a: Ajustes) async throws {
        // Letra minúscula: marcado para o Git não olhar.
        if let l = try await nomes(a, ["ls-files", "-v", "-z"]).first(where: { $0.first?.isLowercase == true }) { throw ErroGit.escondido(String(l.dropFirst(2))) }
        let noIndice = ["diff-index", "--cached", "-z", "--name-only", "--no-renames", "--ignore-submodules=all"]
        let sairam = Set(try await nomes(a, noIndice + ["--diff-filter=D", "HEAD"])), novos = Set(try await nomes(a, ["ls-files", "--others", "--exclude-standard", "-z"]))
        let tocados = Set(try await nomes(a, noIndice + ["HEAD"])).union(try await nomes(a, ["diff-files", "-z", "--name-only", "--no-renames", "--ignore-submodules=all"]))
        for n in tocados where !Self.livre(n, em: pasta) {
            var s = stat(); let c = pasta.path + "/" + n
            guard Self.dentro(n, em: pasta), lstat(c, &s) == 0, [S_IFREG, S_IFLNK].contains(s.st_mode & S_IFMT) else { throw ErroGit.lugarOcupado(n) }
            guard sairam.contains(n) else { continue }
            // O mesmo arquivo com outro nome, que só mudou nas maiúsculas: o Git guardaria os dois, e ele não voltaria.
            if let novo = tocados.first(where: { $0 != n && !sairam.contains($0) && Self.mesma(c, pasta.path + "/" + $0) }) { throw ErroGit.soMaiuscula(novo) }
            // Fora da lista do Git, mas ainda na pasta: ignorado, seria apagado; como novo, voltaria por cima da versão antiga, e `trazerGuardado` recusa.
            throw ErroGit.gravarAntes(n)
        }
        // Só anotado para entrar (`git add -N`): o Git se recusa a guardar.
        if let n = try await nomes(a, ["diff-files", "-z", "--name-only", "--no-renames", "--ignore-submodules=all", "--diff-filter=A"]).first { throw ErroGit.gravarAntes(n) }
        // Um projeto pode mandar tratar tudo como texto: o Git trocaria as quebras de linha também dentro de uma imagem.
        let vao = tocados.union(novos).filter { !$0.hasSuffix("/") && !Self.livre($0, em: pasta) }
        guard !vao.isEmpty else { return }
        let r = try await rodar(a.olhar, ["check-attr", "-z", "--stdin", "text", "eol", "crlf", "ident"], entrada: Data(vao.joined(separator: "\0").utf8), limite: Self.demorada, teto: Self.muitos)
        guard r.codigo == 0, !r.cortada else { throw ErroGit.entender(r.erro) }
        let c = r.saida.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }; var regras: [String: [String: String]] = [:]
        for i in stride(from: 0, to: c.count - 2, by: 3) { regras[c[i], default: [:]][c[i + 1]] = c[i + 2] }
        // Sem regra no projeto, valem os ajustes, inclusive os da pessoa.
        func ajuste(_ n: String) async throws -> String? { let r = try await rodar(a.mudar, ["config", "--includes", "--get", n]); return r.codigo == 0 ? String(decoding: r.saida, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() : nil }
        let automatico = try await ajuste("core.autocrlf").map { !["false", "no", "off", "0"].contains($0) ? $0 : nil } ?? nil, fim = try await ajuste("core.eol")
        for (n, x) in regras {
            let texto = x["text"] == "set" || x["text"] == "unspecified" && (["lf", "crlf"].contains(x["eol"]) || ["set", "input"].contains(x["crlf"])), ident = x["ident"] == "set"
            let decide = !texto && (x["text"] == "auto" || x["text"] == "unspecified" && x["crlf"] == "unspecified" && automatico != nil)
            // Um atalho não é convertido, e pode levar a algo sem fim.
            var s = stat(); guard texto || decide || ident, lstat(pasta.path + "/" + n, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { continue }
            guard let d = try? Data(contentsOf: pasta.appending(path: n), options: .mappedIfSafe) else { continue }
            // Letras de controle em qualquer lugar, e não só no começo: um PDF ou um banco pode começar como texto. As contas são feitas nos bytes, que são muitos.
            let binario = d.starts(with: Data("%PDF".utf8)) || d.withUnsafeBytes { $0.contains { $0 < 9 || (14..<27).contains($0) || (28..<32).contains($0) || $0 == 127 } }
            // Ao guardar sai o "\r"; ao voltar, em alguns projetos ele entra. Quando o Git decide sozinho, um byte zero já o faz não mexer.
            let entra = x["eol"] == "crlf" || x["eol"] != "lf" && (automatico != nil && automatico != "input" || automatico == nil && fim == "crlf")
            let mexe = binario && (texto || decide && !d.contains(0)) && (d.range(of: Data([13, 10])) != nil || entra && d.contains(10))
            if mexe || ident && d.range(of: Data("$Id:".utf8)) != nil { throw ErroGit.estragaria(n) }
        }
    }
    /// Listas de nomes de um projeto enorme passam do teto comum.
    private static let muitos = 64 * 1_048_576
    /// O mais novo vem primeiro. Vale para todos os ramos.
    public func guardados() async throws -> [GuardadoGit] { try await guardados(conferir()) }
    private func guardados(_ a: Ajustes) async throws -> [GuardadoGit] {
        let c = try await ler(a, ["stash", "list", "-z", "-100", "--no-show-signature", "--no-color", "--no-patch", "--encoding=UTF-8", "--format=%H%x00%ct%x00%gs"]).split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        return stride(from: 0, to: c.count - 2, by: 3).map { i in
            // "On ramo: nome", ou "WIP on ramo: versão" quando guardaram pelo terminal, sem dar nome.
            let m = c[i + 2].wholeMatch(of: /(On|WIP on) (.+?): (.*)/), ramo = m.map { String($0.2) }
            return GuardadoGit(id: c[i], nome: m?.1 == "WIP on" ? "Guardado sem nome" : ResumoFerramenta.visivel(Segredos.esconder(m.map { String($0.3) } ?? c[i + 2])).0,
                               ramo: ramo == "(no branch)" ? nil : ramo, data: Date(timeIntervalSince1970: Double(c[i + 1]) ?? 0))
        }
    }
    /// O que há dentro de um guardado: o que mudou e, à parte no Git, os arquivos novos.
    public func guardado(_ id: String) async throws -> [DiferencaArquivo] {
        let a = try await conferir()
        guard try await guardados(a).contains(where: { $0.id == id }) else { throw ErroGit.guardadoSumiu }
        let mudou = try await versao(id)
        guard let n = try await novos(a, id) else { return mudou }
        return try await mudou + versao(n)
    }
    /// A versão à parte em que o Git põe os arquivos novos de um guardado.
    private func novos(_ a: Ajustes, _ id: String) async throws -> String? {
        let r = try await rodar(a.olhar, ["rev-parse", "--verify", "--quiet", "\(id)^3"])
        return r.codigo == 0 ? String(decoding: r.saida.dropLast(), as: UTF8.self) : nil
    }
    /// Devolve para a pasta e tira da lista. Se algo não encaixar, nada muda e continua guardado.
    public func trazerGuardado(_ id: String) async throws {
        let a = try await liberar(); try await semJuncao(a)
        guard try await guardados(a).contains(where: { $0.id == id }) else { throw ErroGit.guardadoSumiu }
        guard try await !Self.estado(ler(a, Self.situacao)).mudancas.contains(where: { !$0.caminho.hasSuffix("/") }) else { throw ErroGit.pastaComMudancas }
        // Junta só na memória: o Git deixaria os arquivos com as marcas do conflito.
        let j = try await rodar(a.mudar, ["merge-tree", "--write-tree", "--no-messages", "--merge-base=\(id)^1", "HEAD", id], limite: Self.demorada)
        guard j.codigo != 1 else { throw ErroGit.guardadoNaoEncaixa }
        guard j.codigo == 0, let arvore = String(decoding: j.saida, as: UTF8.self).split(separator: "\n").first else { throw ErroGit.entender(j.erro) }
        // O que chega não pode cair em cima de um arquivo daqui. Um que o projeto ignora nem aparece como mudança, e o Git o trocaria calado.
        var chegam = try await nomes(a, ["diff-tree", "-r", "-z", "--name-only", "--no-renames", "--diff-filter=A", "HEAD", String(arvore)])
        if let n = try await novos(a, id) { chegam += try await nomes(a, ["ls-tree", "-r", "-z", "--name-only", n]) }
        if let n = chegam.first(where: { !Self.livre($0, em: pasta) }) { throw ErroGit.lugarOcupado(n) }
        try await ateOFim {
            try await mudar(solto(a), ["stash", "apply", "--quiet", id], limite: Self.demorada)
            // A posição pode ter mudado: outro programa também guarda.
            do {
                guard let i = try await guardados(a).firstIndex(where: { $0.id == id }) else { return }
                try await tirar(a, i, id)
            } catch { throw ErroGit.guardadoFicou }
        }
    }
    /// O Git só tira pela posição. Se outro programa guardou algo neste instante, a posição é de outro guardado: ele volta para a lista.
    func tirar(_ a: Ajustes, _ i: Int, _ id: String) async throws {
        let r = try await rodar(a.mudar, ["stash", "drop", "stash@{\(i)}"])
        guard r.codigo == 0 else { throw ErroGit.entender(r.erro) }
        guard let saiu = String(decoding: r.saida, as: UTF8.self).firstMatch(of: /\(([0-9a-f]{40,64})\)/)?.output.1, saiu != id else { return }
        let nome = String(decoding: try await ler(a, ["show", "--no-patch", "--no-show-signature", "--encoding=UTF-8", "--format=%s", String(saiu)]), as: UTF8.self).trimmingCharacters(in: .newlines)
        try await mudar(a, ["stash", "store", "--quiet", "--message=\(nome)", String(saiu)]); throw ErroGit.guardadoFicou
    }
    /// Só para o stash: ele passa ":/" ao próprio Git, e com caminhos ao pé da letra os arquivos novos ficariam na pasta.
    private func solto(_ a: Ajustes) -> Ajustes { var a = a; a.mudar["GIT_LITERAL_PATHSPECS"] = "0"; return a }
    /// Uma lista de nomes tem de vir inteira: o que faltasse seria apagado sem conferir.
    private func nomes(_ a: Ajustes, _ args: [String]) async throws -> [String] {
        let r = try await rodar(a.olhar, args, limite: Self.demorada, teto: Self.muitos)
        guard r.codigo == 0, !r.cortada else { throw ErroGit.entender(r.erro) }
        return r.saida.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: desfazer a última versão

    /// Tira a última versão do ramo, sem mexer em nenhum arquivo: o que ela tinha volta a ser mudança por gravar. Devolve a mensagem dela.
    public func desfazerUltima(_ id: String) async throws -> String {
        let a = try await liberar(), (ramo, anterior) = try await desfazivel(a, id)
        let m = String(decoding: try await ler(a, ["log", "-1", "--no-show-signature", "--no-color", "--no-notes", "--no-patch", "--encoding=UTF-8", "--format=%B", id, "--"]), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // O mesmo que `reset --soft`, mas só se a última ainda for esta: o Claude pode gravar outra bem agora.
        try await mudar(a, ["update-ref", "-m", "trupe: desfaz a última versão", "refs/heads/\(ramo)", anterior, id])
        return ResumoFerramenta.visivel(Segredos.esconder(m)).0
    }
    /// Dá erro com o motivo quando a última versão não pode ser desfeita.
    public func conferirDesfazer(_ id: String) async throws { _ = try await desfazivel(liberar(), id) }
    private func desfazivel(_ a: Ajustes, _ id: String) async throws -> (ramo: String, anterior: String) {
        try await semJuncao(a)
        let ramo = try await ramoAtual(a); guard !Self.principal(ramo) else { throw ErroGit.ramoPrincipal }
        let l = String(decoding: try await ler(a, ["rev-list", "--parents", "--max-count=1", "HEAD", "--"]), as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init)
        guard l.first == id else { throw ErroGit.outraVersao }
        guard l.count > 1 else { throw ErroGit.primeiraVersao }
        guard l.count == 2 else { throw ErroGit.versaoDeJuncao }
        let onde = try await ler(a, ["for-each-ref", "--contains=\(id)", "--format=%(refname)", "refs/heads", "refs/remotes", "refs/tags"]).split(separator: 10)
        guard onde.allSatisfy({ $0.elementsEqual("refs/heads/\(ramo)".utf8) }) else { throw ErroGit.versaoCompartilhada }
        return (ramo, l[1])
    }

    // MARK: antes do pull request

    /// O ramo que a pessoa viu é o de agora, e o site já tem tudo o que há nele.
    public func conferirEnviado(_ nome: String, para remoto: RemotoGit) async throws {
        let a = try await conferir()
        guard !Self.principal(nome) else { throw ErroGit.ramoPrincipal }
        guard try await ramoAtual(a) == nome, let r = Self.remoto(de: try await ramos(a, nome).first { $0.nome == nome }, try await enderecos(a)), Self.endereco(r.url) == remoto else { throw ErroGit.outroDestino }
        let aqui = "refs/heads/\(nome)", la = "refs/remotes/\(r.nome)/\(nome)"
        let l = try await ler(a, ["for-each-ref", "--format=%(refname) %(objectname)", aqui, la]).split(separator: 10).map { String(decoding: $0, as: UTF8.self).split(separator: " ") }
        guard let x = l.first(where: { $0[0] == aqui }), let y = l.first(where: { $0[0] == la }), x[1] == y[1] else { throw ErroGit.faltaEnviar }
    }

    // MARK: ajudas

    private static let demorada = Duration.seconds(300)
    /// No meio de uma junção, qualquer uma destas ações perderia o que já foi juntado.
    private func semJuncao(_ a: Ajustes) async throws {
        let p = String(decoding: try await ler(a, ["rev-parse", "--absolute-git-dir"]).dropLast(), as: UTF8.self)
        guard !["MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply"].contains(where: { access(p + "/" + $0, F_OK) == 0 }) else { throw ErroGit.noMeio }
    }
    /// Numa tarefa à parte: cancelar no meio deixaria os arquivos pela metade.
    private func ateOFim(_ f: @escaping @Sendable () async throws -> Void) async throws { try await Task(operation: f).value }
}
