import Foundation

public enum ErroGit: Error, LocalizedError, Equatable {
    case semGit, outroDono, ramoPrincipal, semRamo, semRemoto, semRamoNoRemoto, semVersao, semNenhuma, semMensagem, nadaEscolhido, mudouAntes, outroProjeto, nomeDeRamo, ramoJaExiste
    case ajusteDoProjeto(String), levaParaFora, outroDestino, semNome, semAcesso, semInternet, endereco, temNovidade, recusou, separados, mudancasNoCaminho, noMeio, ocupado, demorou, falhou
    case ramoSumiu, ramoEmUso, mudancasNoRamo, lugarOcupado(String), semLixeira, ficouNaLixeira
    case nadaParaGuardar, semPrimeira, escondido(String), estragaria(String), soMaiuscula(String), gravarAntes(String), guardadoSumiu, pastaComMudancas, guardadoNaoEncaixa, guardadoFicou
    case outraVersao, primeiraVersao, versaoDeJuncao, versaoCompartilhada, faltaEnviar
    public var errorDescription: String? {
        switch self {
        case .semGit: "Este projeto ainda não guarda versões com o Git."
        case .outroDono: "Esta pasta é de outro usuário do Mac. Por segurança, o Git não abre o projeto."
        case .ramoPrincipal: "Este é o ramo principal, e a Trupe não grava nem envia direto nele. Crie um ramo para o seu trabalho."
        case .semRamo: "O projeto está numa versão solta, fora de um ramo. Crie um ramo antes de continuar."
        case .semRemoto: "Este projeto ainda não está ligado a um endereço na internet, como o GitHub."
        case .semRamoNoRemoto: "Este ramo ainda não existe no servidor. Envie primeiro."
        case .semVersao: "Não achei esta versão no projeto."
        case .semNenhuma: "Este ramo ainda não tem nenhuma versão. Grave a primeira antes de enviar."
        case .semMensagem: "Escreva em poucas palavras o que mudou."
        case .nadaEscolhido: "Escolha pelo menos um arquivo."
        case .mudouAntes: "Um dos arquivos escolhidos mudou de situação. Atualize a lista e escolha de novo."
        case .outroProjeto: "Uma das pastas escolhidas é outro projeto, com versões próprias. Grave por ele."
        case .nomeDeRamo: "Este nome não serve para um ramo. Use letras, números e hífen, sem espaços."
        case .ramoJaExiste: "Já existe um ramo com este nome ou com um nome parecido."
        case .ajusteDoProjeto(let a): "Este projeto traz um ajuste próprio do Git que a Trupe não usa, por segurança (\(a)). Faça isto pelo terminal, se você confia no projeto."
        case .levaParaFora: "A pasta do Git deste projeto leva a outro lugar do Mac. Por segurança, a Trupe não mexe nele."
        case .outroDestino: "O ramo ou o endereço mudou depois da pergunta. Confira e tente de novo."
        case .semNome: "O Git ainda não sabe seu nome e e-mail. Peça ao Claude para configurar e tente de novo."
        case .semAcesso: "O servidor não aceitou o acesso deste Mac, ou o projeto não existe mais lá. Confira se você está conectado ao GitHub."
        case .semInternet: "Não consegui falar com o servidor. Confira a internet e tente de novo."
        case .endereco: "O endereço deste projeto usa um tipo de conexão que a Trupe não aceita. Só valem https e ssh."
        case .temNovidade: "Há versões novas no servidor. Traga as novidades antes de enviar."
        case .recusou: "O servidor recusou o envio. O ramo pode estar protegido, ou sua conta pode não ter permissão."
        case .separados: "Este ramo e o do servidor seguiram caminhos diferentes. Peça ao Claude para juntar os dois."
        case .mudancasNoCaminho: "As novidades mexem em arquivos que você mudou e ainda não gravou. Grave uma versão antes de trazer."
        case .noMeio: "O projeto está no meio de uma junção de versões. Termine essa junção antes."
        case .ocupado: "Outro programa está usando o Git deste projeto agora. Tente de novo em instantes."
        case .demorou: "O Git demorou demais e foi interrompido."
        case .falhou: "O Git não conseguiu concluir. Se continuar assim, peça ao Claude para olhar."
        case .ramoSumiu: "Este ramo não existe mais neste Mac."
        case .ramoEmUso: "Este ramo já está aberto em outra pasta deste Mac. Trabalhe nele por lá."
        case .mudancasNoRamo: "O outro ramo mexe em arquivos que você mudou ou que só existem aqui. Grave uma versão ou guarde de lado antes de trocar."
        case .lugarOcupado(let n): "Na pasta já há outra coisa no lugar de “\(ResumoFerramenta.visivel(LinhaCodigo.curta(n, 120)).0)”. Tire-a dali antes e tente de novo. Nada foi mexido."
        case .semLixeira: "O macOS não deixou mandar o arquivo para a Lixeira. Nada foi mexido."
        case .ficouNaLixeira: "O Git não conseguiu trazer o arquivo da última versão. O que estava na pasta ficou na Lixeira do Mac."
        case .nadaParaGuardar: "Nada mudou desde a última versão. Não há o que guardar."
        case .semPrimeira: "Este projeto ainda não tem nenhuma versão. Grave a primeira antes de guardar algo de lado."
        case .escondido(let n): "O projeto manda o Git não olhar as mudanças de “\(ResumoFerramenta.visivel(LinhaCodigo.curta(n, 120)).0)”, e guardar de lado apagaria o que você mudou ali. Nada foi mexido. Peça ao Claude para guardar por você."
        case .soMaiuscula(let n): "O nome de “\(ResumoFerramenta.visivel(LinhaCodigo.curta(n, 120)).0)” só mudou nas maiúsculas, e no Mac o Git não sabe guardar isso de lado. Nada foi mexido. Grave uma versão antes."
        case .gravarAntes(let n): "“\(ResumoFerramenta.visivel(LinhaCodigo.curta(n, 120)).0)” saiu das versões, ou ainda não entrou nelas, e guardar de lado não daria conta dele. Nada foi mexido. Grave uma versão antes."
        case .estragaria(let n): "O projeto manda o Git mexer no conteúdo de “\(ResumoFerramenta.visivel(LinhaCodigo.curta(n, 120)).0)”, e ele voltaria diferente. Nada foi mexido. Grave uma versão ou mova o arquivo antes."
        case .guardadoSumiu: "Isto não está mais guardado. Alguém já trouxe de volta."
        case .pastaComMudancas: "Há mudanças que ainda não foram gravadas. Grave uma versão ou guarde de lado antes de trazer."
        case .guardadoNaoEncaixa: "O que você guardou mexe nos mesmos lugares que mudaram depois. Nada foi mexido, e continua guardado. Peça ao Claude para juntar os dois."
        case .guardadoFicou: "Tudo voltou para a pasta, mas o Git não conseguiu tirar da lista de guardados."
        case .outraVersao: "A última versão já não é a que você viu. Confira e tente de novo."
        case .primeiraVersao: "Esta é a primeira versão do projeto: não há uma anterior para voltar."
        case .versaoDeJuncao: "Esta versão juntou dois ramos, e a Trupe não desfaz junções. Peça ao Claude."
        case .versaoCompartilhada: "Esta versão já foi enviada ou faz parte de outro ramo. Para voltar atrás, grave uma versão nova com o conserto."
        case .faltaEnviar: "O site ainda não tem tudo deste ramo. Envie antes de criar o pull request."
        }
    }
    /// Só escolhe a frase: o texto do Git pode trazer o endereço com senha e nunca vai para a tela.
    static func entender(_ erro: Data) -> ErroGit {
        let t = String(decoding: erro, as: UTF8.self)
        for (pedacos, e) in pistas where pedacos.contains(where: t.contains) { return e }
        return .falhou
    }
    private static let pistas: [([String], ErroGit)] = [
        (["dubious ownership"], .outroDono), (["not a git repository", "cannot use bare repository", "must be run in a work tree"], .semGit),
        (["' not allowed"], .endereco), (["exists; cannot create", "a branch named"], .ramoJaExiste), (["already used by worktree", "already checked out at"], .ramoEmUso), (["the initial commit yet"], .semPrimeira),
        ([".lock': File exists", "cannot lock ref"], .ocupado),
        (["partial commit during", "have not concluded", "unmerged files", "not possible because you have", "cannot switch branch"], .noMeio),
        (["Not possible to fast-forward", "Diverging branches"], .separados), (["would be overwritten", "would be lost"], .mudancasNoCaminho),
        (["[remote rejected]"], .recusou), (["[rejected]"], .temNovidade), (["does not match any"], .semNenhuma), (["not something we can merge"], .semRamoNoRemoto),
        (["auto-detect email", "tell me who you are", "empty ident"], .semNome),
        (["Could not resolve host", "Failed to connect", "Couldn't connect", "Could not connect", "timed out", "unreachable", "Connection refused", "Connection reset"], .semInternet),
        (["Authentication failed", "could not read Username", "could not read Password", "Permission denied (", "Host key verification", "Repository not found", "not found", "error: 40", "Could not read from remote"], .semAcesso),
        (["bad object", "bad revision", "unknown revision", "Not a valid object", "ambiguous argument"], .semVersao),
    ]
}

/// O Git de um projeto. A pasta pode ter vindo de um desconhecido, e a configuração dela sabe mandar o Git rodar
/// programas: para olhar, tudo isso é desligado; para mudar algo, o projeto só pode ter ajustes conhecidos.
public struct GitProjeto: Sendable {
    static let maximoLinhas = 3000, maximoArquivos = 100, maximoLinhasVersao = 10_000, versoes = 100
    private static let git = URL(filePath: "/usr/bin/git")
    let pasta: URL
    private let leitura: [String: String], escrita: [String: String]

    public init(pasta: URL, ambiente: [String: String]) { self.init(pasta: pasta, ambiente: ambiente, testes: [:]) }
    /// `testes` libera, só nos testes, um remoto que é uma pasta deste Mac.
    init(pasta: URL, ambiente: [String: String], testes: [String: String]) {
        self.pasta = pasta
        // Nada de senha: do ambiente só passa o que diz quem é a pessoa e onde ficam os programas.
        var v = ambiente.filter { ["HOME", "USER", "LOGNAME", "TMPDIR"].contains($0.key) }
        v["LC_ALL"] = "C"; v["GIT_OPTIONAL_LOCKS"] = "0"; v["GIT_TERMINAL_PROMPT"] = "0"; v["GIT_ATTR_NOSYSTEM"] = "1"; v["GIT_LITERAL_PATHSPECS"] = "1"
        v["GIT_PAGER"] = "cat"; v["GIT_EDITOR"] = ":"; v["GIT_ASKPASS"] = ""; v["SSH_ASKPASS_REQUIRE"] = "never"
        // Num projeto baixado pela metade, só olhar já buscaria o resto na internet, pelo endereço que o projeto manda.
        v["GIT_NO_LAZY_FETCH"] = "1"
        // Um projeto baixado pode trazer trocas prontas (refs/replace): a tela mostraria um código, e o que vai para o servidor seria outro.
        v["GIT_NO_REPLACE_OBJECTS"] = "1"
        // O mesmo truque por outro caminho: um histórico falso, que esconderia versões da lista.
        v["GIT_GRAFT_FILE"] = "/dev/null"
        leitura = v.merging(["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_ALLOW_PROTOCOL": "nenhum"].merging(testes.filter { $0.key != "GIT_ALLOW_PROTOCOL" }) { $1 }) { $1 }
        escrita = v.merging(ambiente.filter { ["PATH", "SSH_AUTH_SOCK"].contains($0.key) }) { $1 }.merging(["GIT_ALLOW_PROTOCOL": "https:ssh"].merging(testes) { $1 }) { $1 }
    }

    // MARK: olhar

    public func olhar() async throws -> RetratoGit {
        let a = try await conferir()
        async let estado = ler(a, ["status", "--porcelain=v2", "-z", "--branch", "--ahead-behind", "--untracked-files=all", "--ignore-submodules=all", "--find-renames"])
        async let ramos = ramos(a)
        async let versoes = rodar(a.olhar, ["log", "-\(Self.versoes)", "-z", "--no-show-signature", "--no-color", "--no-decorate", "--no-notes", "--no-patch", "--encoding=UTF-8", "--format=%H%x00%at%x00%an%x00%s", "HEAD", "--"])
        async let enderecos = enderecos(a)
        let e = Self.estado(try await estado), r = try await ramos, v = try await versoes
        // Projeto novo: ainda não há versão nenhuma, e o Git trata isso como erro.
        guard v.codigo == 0 || e.novo else { throw ErroGit.entender(v.erro) }
        let remoto = Self.remoto(de: try await atual(a, r, e.ramo), try await enderecos)
        return RetratoGit(ramo: e.ramo, paraEnviar: e.enviar, paraTrazer: e.trazer, remoto: remoto.flatMap { Self.endereco($0.url) }, mudancas: e.mudancas, ramos: r.map(\.nome), versoes: v.codigo == 0 ? Self.versoes(v.saida) : [], cortado: Self.cortado(a.guarda))
    }

    /// Quem baixa só o fim do histórico deixa esta marca. Um projeto também pode trazê-la pronta, para esconder versões.
    private static func cortado(_ guarda: String) -> Bool { var s = stat(); return lstat(guarda + "/shallow", &s) == 0 && s.st_size > 0 }

    /// Contra a última versão gravada.
    public func diferenca(_ m: MudancaGit) async throws -> DiferencaArquivo {
        func so(_ recado: String) -> DiferencaArquivo { DiferencaArquivo(caminho: m.caminho, linhas: [], recado: recado) }
        if let r = Self.sensivel(m.caminho, m.antes) { return so(r) }
        if m.caminho.hasSuffix("/") { return so("É outro projeto, com versões próprias.") }
        if m.estado == .conflito { return so("Duas versões mudaram o mesmo trecho. Abra o arquivo e escolha como ele fica.") }
        let arquivo = pasta.appending(path: m.caminho)
        var s = stat()
        if m.estado != .apagado, lstat(arquivo.path, &s) == 0 {
            if s.st_mode & S_IFMT == S_IFLNK, m.estado == .novo { return so("É um atalho para outro lugar.") }
            if s.st_size > ArquivoTexto.limite { return so(Self.grande) }
        }
        if m.estado == .novo {
            do {
                var t = try ArquivoTexto.abrir(arquivo, dentroDe: pasta).texto.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                if t.last == "" { t.removeLast() }
                guard !t.isEmpty else { return so(Self.vazio) }
                return DiferencaArquivo(caminho: m.caminho, linhas: Self.proteger(t.prefix(Self.maximoLinhas + 1).enumerated().map { LinhaCodigo($1, .entrou, depois: $0 + 1) }))
            } catch ErroArquivo.grande { return so(Self.grande) } catch ErroArquivo.binario { return so(Self.naoTexto) } catch let e as ErroArquivo { return so(e.errorDescription ?? Self.naoTexto) }
        }
        let d = try await ler(conferir(), Self.exato + ["diff-index"] + Self.formato + ["HEAD", "--"] + [m.antes, m.caminho].compactMap { $0 })
        return Self.diferenca(m.caminho, m.antes, Self.secoes(d), maximo: Self.maximoLinhas, semSecao: "Este arquivo já não tem diferença para mostrar.")
    }

    /// O que mudou numa versão. Numa junção de ramos, o que ela trouxe para o ramo que recebeu.
    public func versao(_ id: String) async throws -> [DiferencaArquivo] {
        guard id.wholeMatch(of: /[0-9a-fA-F]{7,64}/) != nil else { throw ErroGit.semVersao }
        let a = try await conferir(), comum = ["-r", "--root", "--no-commit-id", "--diff-merges=first-parent"], alvo = ["\(id)^{commit}", "--"]
        let arquivos = Self.arquivos(try await ler(a, ["diff-tree", "--raw", "-z", "-M", "--ignore-submodules=all"] + comum + alvo))
        // O que não vai aparecer nem chega a ser pedido ao Git.
        let visiveis = arquivos.filter { Self.sensivel($0.caminho, $0.antes) == nil }.prefix(Self.maximoArquivos)
        let s = visiveis.isEmpty ? [:] : Self.secoes(try await ler(a, Self.exato + ["diff-tree"] + Self.formato + comum + alvo + visiveis.flatMap { [$0.antes, $0.caminho].compactMap { $0 } }))
        let mostrar = Set(visiveis.map(\.caminho))
        var resta = Self.maximoLinhasVersao
        return arquivos.map { f in
            if let r = Self.sensivel(f.caminho, f.antes) { return DiferencaArquivo(caminho: f.caminho, linhas: [], recado: r) }
            guard mostrar.contains(f.caminho), resta > 0 else { return DiferencaArquivo(caminho: f.caminho, linhas: [], recado: "Esta versão mexe em muita coisa, e este arquivo ficou de fora.") }
            let d = Self.diferenca(f.caminho, f.antes, s, maximo: min(Self.maximoLinhas, resta), semSecao: Self.grande)
            resta -= d.linhas.count
            return d
        }
    }

    // MARK: mudar

    /// Grava uma versão só com os arquivos escolhidos. O resto fica como está, até o que já estava separado para gravar.
    public func gravar(_ mensagem: String, _ caminhos: [String]) async throws {
        let mensagem = mensagem.trimmingCharacters(in: .whitespacesAndNewlines), escolhidos = Set(caminhos)
        guard !mensagem.isEmpty else { throw ErroGit.semMensagem }
        guard !escolhidos.isEmpty else { throw ErroGit.nadaEscolhido }
        let a = try await liberar()
        guard !Self.principal(try await ramoAtual(a)) else { throw ErroGit.ramoPrincipal }
        let e = Self.estado(try await ler(a, ["status", "--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=all", "--find-renames"]))
        let m = e.mudancas.filter { escolhidos.contains($0.caminho) }
        guard m.count == escolhidos.count else { throw ErroGit.mudouAntes }
        guard !m.contains(where: { $0.caminho.hasSuffix("/") }) else { throw ErroGit.outroProjeto }
        guard !m.contains(where: { $0.estado == .conflito }) else { throw ErroGit.noMeio }
        func lista(_ c: [String]) -> Data { Data(c.joined(separator: "\0").utf8) }

        // A entrada padrão já leva a mensagem: os caminhos vão por um arquivo que só esta conta lê.
        let temporario = FileManager.default.temporaryDirectory.appending(path: "trupe-gravar-\(UUID())")
        guard FileManager.default.createFile(atPath: temporario.path, contents: lista(m.flatMap { [$0.antes, $0.caminho].compactMap { $0 } }), attributes: [.posixPermissions: 0o600]) else { throw ErroGit.falhou }
        defer { try? FileManager.default.removeItem(at: temporario) }
        // O Git só grava por nome o que ele já conhece. Aqui o arquivo novo é apresentado, sem o conteúdo.
        let novos = m.map(\.caminho).filter(e.desconhecidos.contains)
        do {
            if !novos.isEmpty { try await mudar(a, ["add", "--intent-to-add", "--pathspec-from-file=-", "--pathspec-file-nul"], entrada: lista(novos)) }
            // `--allow-empty`: sem nada para gravar, o Git olharia dentro dos submódulos, que têm configuração própria. Já sabemos que há mudança.
            try await mudar(a, ["commit", "--quiet", "--only", "--allow-empty", "--file=-", "--pathspec-from-file=\(temporario.path)", "--pathspec-file-nul"], entrada: Data(mensagem.utf8))
        } catch {
            // Numa tarefa à parte: cancelar a gravação não pode deixar os arquivos novos pela metade.
            if !novos.isEmpty { await Task { _ = try? await rodar(a.mudar, ["update-index", "--force-remove", "-z", "--stdin"], entrada: lista(novos)) }.value }
            throw error
        }
    }

    /// Cria um ramo a partir de onde o projeto está e passa a trabalhar nele. As mudanças não gravadas vão junto.
    public func criarRamo(_ nome: String) async throws {
        let a = try await liberar()
        // "@{-1}" é um atalho para o ramo anterior: vale só o nome que volta igual.
        let r = try await rodar(a.olhar, ["check-ref-format", "--branch", nome])
        guard r.codigo == 0, r.saida == Data("\(nome)\n".utf8) else { throw ErroGit.nomeDeRamo }
        try await mudar(a, ["switch", "--quiet", "--no-track", "--create", nome])
    }

    /// Só olha o que há de novo no servidor. Nenhum arquivo nem ramo daqui muda.
    public func buscar() async throws {
        let a = try await liberar()
        guard let r = Self.remoto(de: try await atual(a, ramos(a), try? await ramoAtual(a)), try await enderecos(a)) else { throw ErroGit.semRemoto }
        try await buscar(a, r.nome)
    }
    private func buscar(_ a: Ajustes, _ remoto: String) async throws {
        // O destino vai escrito aqui: o do projeto poderia apontar para os ramos daqui e trocar o trabalho da pessoa.
        try await mudar(a, ["fetch", "--quiet", "--no-recurse-submodules", "--refmap=", "--", remoto, "+refs/heads/*:refs/remotes/\(remoto)/*"], limite: .seconds(120))
    }

    /// O que a pessoa viu na pergunta. O Claude, ou outro programa, pode ter trocado o ramo ou o endereço enquanto ela lia.
    typealias Confirmado = (ramo: String, remoto: RemotoGit)
    public func enviar(_ ramo: String, para remoto: RemotoGit) async throws { try await enviar((ramo, remoto)) }
    public func trazer(_ ramo: String, de remoto: RemotoGit) async throws { try await trazer((ramo, remoto)) }
    private static func confere(_ c: Confirmado?, _ ramo: String, _ url: String) throws {
        if let c { guard c.ramo == ramo, endereco(url) == c.remoto else { throw ErroGit.outroDestino } }
    }

    /// Envia o ramo atual para um ramo de mesmo nome. Nunca força.
    func enviar(_ confirmado: Confirmado? = nil) async throws {
        let a = try await liberar(), nome = try await ramoAtual(a)
        guard !Self.principal(nome) else { throw ErroGit.ramoPrincipal }
        guard let ramo = try await ramos(a, nome).first else { throw ErroGit.semNenhuma }
        guard let r = Self.remoto(de: ramo, try await enderecos(a)) else { throw ErroGit.semRemoto }
        try Self.confere(confirmado, nome, r.url)
        // Um ramo criado a partir do principal pode acompanhar o principal: aqui ele ganha o dele.
        let novo = ramo.remoto != r.nome || ramo.la != "refs/heads/\(nome)"
        try await mudar(a, ["push", "--quiet", "--no-recurse-submodules"] + (novo ? ["--set-upstream"] : []) + ["--", r.nome, "refs/heads/\(nome):refs/heads/\(nome)"], limite: .seconds(120))
    }

    /// Busca e avança o ramo atual, se ele não tiver nada que o servidor não conheça.
    func trazer(_ confirmado: Confirmado? = nil) async throws {
        let a = try await liberar(), nome = try await ramoAtual(a)
        guard let ramo = try await ramos(a, nome).first else { throw ErroGit.semRamoNoRemoto }
        guard let r = Self.remoto(de: ramo, try await enderecos(a)) else { throw ErroGit.semRemoto }
        try Self.confere(confirmado, nome, r.url)
        guard ramo.remoto == r.nome, ramo.la.hasPrefix("refs/heads/") else { throw ErroGit.semRamoNoRemoto }
        try await buscar(a, r.nome)
        // Um arquivo ignorado, como o das senhas, também não é trocado sem avisar.
        try await mudar(a, ["merge", "--ff-only", "--quiet", "--no-stat", "--no-autostash", "--no-overwrite-ignore", "refs/remotes/\(r.nome)/\(ramo.la.dropFirst(11))"])
    }

    // MARK: segurança

    /// `guarda`: a pasta onde ficam as versões.
    struct Ajustes: Sendable { var chaves: [String], guarda: String, olhar: [String: String], mudar: [String: String] }
    /// Valem acima de qualquer configuração. Os ganchos do projeto não rodam pela Trupe nem para gravar.
    private static let sempre = [("core.fsmonitor", "false"), ("core.hooksPath", "/dev/null"), ("core.pager", "cat"), ("core.quotePath", "false"), ("diff.external", ""), ("diff.ignoreSubmodules", "all"),
                                 ("log.showSignature", "false"), ("submodule.recurse", "false"), ("core.commitGraph", "false"), ("advice.graftFileDeprecated", "false"), ("safe.bareRepository", "explicit"), ("gc.auto", "0"), ("maintenance.auto", "false")]
    /// Tudo o que um projeto comum tem. Qualquer outra chave pode rodar um programa, trocar o endereço ou desligar uma proteção.
    private static let conhecidas: Set<String> = ["core.repositoryformatversion", "core.filemode", "core.bare", "core.logallrefupdates", "core.ignorecase", "core.precomposeunicode", "core.symlinks", "core.autocrlf", "core.eol",
                                                  "remote.*.url", "remote.*.fetch", "remote.*.gh-resolved", "branch.*.remote", "branch.*.merge", "branch.*.rebase", "branch.*.description", "branch.*.vscode-merge-base", "branch.*.gh-merge-base",
                                                  "user.name", "user.email", "extensions.objectformat", "extensions.refstorage",
                                                  // Sem efeito aqui: os ganchos já estão anulados, a Trupe nunca roda `git pull`, e os outros são só anotações.
                                                  "core.hookspath", "pull.rebase", "pull.ff", "lfs.repositoryformatversion", "branch.*.github-pr-owner-number"]

    private static func comAjustes(_ v: [String: String], _ pares: [(String, String)]) -> [String: String] {
        // Pelo ambiente, e não por `-c`: o nome de um filtro pode ter "=". E o nome vai como veio, byte a byte: outro acento seria outro filtro.
        var v = v; v["GIT_CONFIG_COUNT"] = "\(pares.count)"
        for (i, p) in pares.enumerated() { v["GIT_CONFIG_KEY_\(i)"] = p.0; v["GIT_CONFIG_VALUE_\(i)"] = p.1 }
        return v
    }
    /// O começo de tudo: confere a pasta e desliga o que a configuração dela mandaria rodar.
    func conferir() async throws -> Ajustes {
        let v = Self.comAjustes(leitura, Self.sempre)
        let guarda = try await Self.semSaida(pasta)
        async let raiz = ler(v, ["rev-parse", "--show-toplevel"])
        async let nomes = ler(v, ["config", "--list", "--includes", "--name-only", "--show-scope", "-z"])
        // Um projeto pode dizer que a pasta de trabalho é outra, como a pasta pessoal. E o Git sobe até achar um projeto em volta.
        guard let r = String(data: try await raiz.dropLast(), encoding: .utf8), Self.mesma(r, pasta.path) else { throw ErroGit.semGit }
        // Um nome que não é texto mudaria na conversão, e o filtro anulado seria outro.
        guard let lista = String(data: try await nomes, encoding: .utf8) else { throw ErroGit.ajusteDoProjeto("config") }
        let l = lista.utf8.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        let chaves = stride(from: 0, to: l.count - 1, by: 2).filter { l[$0] != "command" }.map { l[$0 + 1] }
        // Este ajuste aceita um caminho: com ele, os ramos do projeto baixado seriam os do projeto do lado.
        if chaves.contains("extensions.refstorage") {
            let onde = String(decoding: try await ler(v, ["config", "--includes", "--get-all", "-z", "extensions.refstorage"]), as: UTF8.self).split(separator: "\0", omittingEmptySubsequences: false).dropLast()
            guard !onde.isEmpty, onde.allSatisfy({ ["files", "reftable"].contains($0) }) else { throw ErroGit.levaParaFora }
        }
        // Byte a byte: para `String`, um acento logo depois do ponto faz parte dele, e "ç" é igual a "c" mais cedilha. Para o Git são outros nomes.
        func nomeados(_ secao: String) -> [String] {
            Set(chaves.map { Array($0.utf8) }.filter { $0.starts(with: (secao + ".").utf8) }.map { Array($0[..<$0.lastIndex(of: 46)!]) }).filter { $0.count > secao.utf8.count }.map { String(decoding: $0, as: UTF8.self) }
        }
        let filtros = nomeados("filter").flatMap { [("\($0).clean", ""), ("\($0).smudge", ""), ("\($0).process", ""), ("\($0).required", "false")] }
        // Desde o Git 2.54 um gancho também pode vir na configuração, e `core.hooksPath` não o desliga.
        let ganchos = nomeados("hook").map { ("\($0).enabled", "false") }
        // Arquivo enorme conta como binário: compará-lo tomaria a memória toda.
        return Ajustes(chaves: chaves, guarda: guarda, olhar: Self.comAjustes(leitura, Self.sempre + filtros + ganchos + [("core.bigFileThreshold", "2m")]), mudar: Self.comAjustes(escrita, Self.sempre))
    }
    /// O Git grava por dentro de um atalho: um `.git/logs/HEAD` que leva ao `.zshrc` poria nele o que o projeto quisesse. Nada ali pode levar para fora, nem para olhar.
    @concurrent private static func semSaida(_ pasta: URL) async throws -> String {
        let ponto = pasta.appending(path: ".git").path
        func lerLinha(_ c: String) -> String? { (try? String(contentsOfFile: c, encoding: .utf8))?.trimmingCharacters(in: .newlines) }
        func apartir(_ base: String, _ c: String) -> String { c.hasPrefix("/") ? c : base + "/" + c }
        var s = stat(); guard lstat(ponto, &s) == 0 else { throw ErroGit.semGit }
        var raizes = [ponto]
        switch s.st_mode & S_IFMT {
        case S_IFDIR: guard access(ponto + "/commondir", F_OK) != 0 else { throw ErroGit.levaParaFora }
        case S_IFREG:
            // Uma cópia de trabalho (`git worktree`): só vale se o projeto dono também a conhece. Senão, gravaria no projeto de outro.
            guard let t = lerLinha(ponto), t.hasPrefix("gitdir: ") else { throw ErroGit.semGit }
            let dela = apartir(pasta.path, String(t.dropFirst(8)))
            guard let volta = lerLinha(dela + "/gitdir"), mesma(apartir(dela, volta), ponto), let c = lerLinha(dela + "/commondir"), !c.isEmpty else { throw ErroGit.levaParaFora }
            let comum = apartir(dela, c), nome = (dela as NSString).lastPathComponent
            guard ![".", ".."].contains(nome), mesma(comum + "/worktrees/" + nome, dela) else { throw ErroGit.levaParaFora }
            raizes = [dela, comum]
        default: throw ErroGit.levaParaFora
        }
        for r in raizes {
            guard let e = FileManager.default.enumerator(atPath: r) else { throw ErroGit.falhou }
            while let n = e.nextObject() as? String {
                try Task.checkCancellation()
                let a = e.fileAttributes, tipo = a?[.type] as? FileAttributeType, partes = n.split(separator: "/")
                // O conteúdo das versões tem nome próprio e nunca é regravado. Só ele pode ter mais de um nome no disco: é o que um `git clone` local faz.
                let versoes = partes.dropLast().contains("objects")
                if tipo == .typeDirectory { if versoes, partes.count > 1, partes[partes.count - 2] == "objects", partes.last!.utf8.count == 2 { e.skipDescendants() } }
                else if tipo != .typeRegular || !versoes && (a?[.referenceCount] as? NSNumber)?.intValue ?? 1 > 1 { throw ErroGit.levaParaFora }
            }
        }
        return raizes.last!
    }
    /// Para mudar algo, a configuração da pessoa volta (nome e acesso ao GitHub). Por isso a do projeto precisa ser toda conhecida.
    func liberar() async throws -> Ajustes {
        let a = try await conferir()
        // As versões de outro projeto, emprestadas, iriam junto no envio.
        guard access(a.guarda + "/objects/info/alternates", F_OK) != 0 else { throw ErroGit.levaParaFora }
        var enderecos: Set<String> = []
        for c in a.chaves {
            let p = c.utf8.split(separator: 46, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }, resumo = p.count < 3 ? c : "\(p[0]).*.\(p[p.count - 1])"
            // Com dois endereços no mesmo remoto, o envio iria também para o que não aparece na tela.
            guard Self.conhecidas.contains(resumo), !resumo.hasSuffix(".url") || enderecos.insert(c).inserted else {
                // O nome do meio pode ser um endereço com senha.
                throw ErroGit.ajusteDoProjeto(String(resumo.unicodeScalars.filter { $0.isASCII && $0.value > 32 }.prefix(60).map(Character.init)))
            }
        }
        return a
    }
    static func mesma(_ a: String, _ b: String) -> Bool {
        var x = stat(), y = stat()
        return stat(a, &x) == 0 && stat(b, &y) == 0 && x.st_dev == y.st_dev && x.st_ino == y.st_ino
    }
    /// O disco do Mac não diferencia maiúsculas nem letras antigas: "Main" e "maſter" gravariam nos mesmos arquivos de "main" e "master".
    static func principal(_ ramo: String) -> Bool {
        ["main", "master"].contains(ramo.precomposedStringWithCompatibilityMapping.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased())
    }

    // MARK: rodar

    func rodar(_ ambiente: [String: String], _ args: [String], entrada: Data = Data(), limite: Duration = .seconds(20), teto: Int = 4 * 1_048_576) async throws -> SaidaPrograma {
        do { return try await Programa.rodar(Self.git, ["--no-pager"] + args, ambiente: ambiente, pasta: pasta, entrada: entrada, limite: limite, teto: teto) }
        catch ErroProcesso.demorou { throw ErroGit.demorou } catch let e as CancellationError { throw e } catch { throw ErroGit.falhou }
    }
    /// Uma saída cortada no teto ainda serve: quem lê despreza o último pedaço.
    func ler(_ ambiente: [String: String], _ args: [String]) async throws -> Data {
        let r = try await rodar(ambiente, args)
        // A lista de configurações tem de vir inteira: o filtro que faltasse rodaria.
        guard r.codigo == 0 && !r.cortada || r.cortada && args[0] != "config" else { throw ErroGit.entender(r.erro) }
        return r.saida
    }
    func ler(_ a: Ajustes, _ args: [String]) async throws -> Data { try await ler(a.olhar, args) }
    func mudar(_ a: Ajustes, _ args: [String], entrada: Data = Data(), limite: Duration = .seconds(60)) async throws {
        let r = try await rodar(a.mudar, args, entrada: entrada, limite: limite)
        guard r.codigo == 0 else { throw ErroGit.entender(r.erro) }
    }

    // MARK: ramos e remoto

    struct Ramo: Sendable { let nome: String, atual: Bool, remoto: String, la: String }
    /// O usado por último vem primeiro.
    func ramos(_ a: Ajustes, _ so: String? = nil) async throws -> [Ramo] {
        try await ler(a, ["for-each-ref", "--count=500", "--sort=-committerdate", "--format=%(HEAD)%00%(refname:lstrip=2)%00%(upstream:remotename)%00%(upstream:remoteref)", "refs/heads" + (so.map { "/\($0)" } ?? "")]).split(separator: 10).compactMap {
            let c = $0.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
            return c.count == 4 ? Ramo(nome: c[1], atual: c[0] == "*", remoto: c[2], la: c[3]) : nil
        }
    }
    /// A lista tem teto, e o ramo em que se está pode ter ficado fora dela.
    private func atual(_ a: Ajustes, _ todos: [Ramo], _ nome: String?) async throws -> Ramo? {
        if let r = todos.first(where: \.atual) { return r }
        guard let nome else { return nil }
        return try await ramos(a, nome).first
    }
    func ramoAtual(_ a: Ajustes) async throws -> String {
        let r = try await rodar(a.olhar, ["symbolic-ref", "--quiet", "HEAD"]), t = String(decoding: r.saida, as: UTF8.self)
        guard r.codigo == 0, t.hasPrefix("refs/heads/"), t.hasSuffix("\n") else { throw ErroGit.semRamo }
        return String(t.dropFirst(11).dropLast())
    }
    /// O endereço pode ter senha dentro: fica só na memória e nunca vai para a tela.
    func enderecos(_ a: Ajustes) async throws -> [(nome: String, url: String)] {
        guard a.chaves.contains(where: { $0.hasPrefix("remote.") && $0.hasSuffix(".url") }) else { return [] }
        return try await ler(a, ["config", "-z", "--get-regexp", #"^remote\..*\.url$"#]).split(separator: 0).compactMap {
            let p = $0.split(separator: 10, maxSplits: 1).map { String(decoding: $0, as: UTF8.self) }
            guard p.count == 2 else { return nil }
            let nome = String(p[0].dropFirst(7).dropLast(4))
            // Um nome começando por "-" viraria uma opção do Git.
            return nome.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9_.\/\-]*/) != nil && !nome.contains("..") ? (nome, p[1]) : nil
        }
    }
    static func remoto(de ramo: Ramo?, _ todos: [(nome: String, url: String)]) -> (nome: String, url: String)? {
        todos.first { $0.nome == ramo?.remoto } ?? todos.first { $0.nome == "origin" } ?? todos.first
    }
    /// Só o site e o projeto: usuário, senha e o resto do endereço ficam para trás.
    static func endereco(_ url: String) -> RemotoGit? {
        let site: String?, caminho: String
        if url.contains("://") {
            guard let c = URLComponents(string: url), ["https", "http", "ssh", "git"].contains(c.scheme?.lowercased()) else { return nil }
            site = c.host; caminho = c.path
        } else if let m = url.wholeMatch(of: /(?:[^@\/:\s]+@)?([^@\/:\s]+):(.+)/) { site = String(m.1); caminho = String(m.2) } else { return nil }
        var p = caminho.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if p.hasSuffix(".git") { p.removeLast(4) }
        guard let site = site?.lowercased(), site.wholeMatch(of: /[a-z0-9][a-z0-9.\-]*/) != nil, p.wholeMatch(of: /[A-Za-z0-9_.~\/\-]{1,200}/) != nil else { return nil }
        return RemotoGit(site: site, projeto: p)
    }

    // MARK: entender o Git

    struct Estado { var ramo: String?, novo = false, enviar: Int?, trazer: Int?, mudancas: [MudancaGit] = [], desconhecidos: Set<String> = [] }
    static func estado(_ d: Data) -> Estado {
        var e = Estado(), lugar: [String: Int] = [:]
        func por(_ m: MudancaGit) {
            // Tirado do Git, mas ainda na pasta: vem duas vezes, como apagado e como novo. Vale o nome que o Git guardou, que pode ter o acento separado.
            if let i = lugar[m.caminho] { e.mudancas[i] = MudancaGit(e.mudancas[i].caminho, .mudou) } else { lugar[m.caminho] = e.mudancas.count; e.mudancas.append(m) }
        }
        // O último pedaço é vazio, ou um registro cortado no meio.
        var r = d.split(separator: 0, omittingEmptySubsequences: false).dropLast().makeIterator()
        while let l = r.next() {
            func campos(_ n: Int) -> [String]? { let c = l.split(separator: 32, maxSplits: n, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }; return c.count == n + 1 ? c : nil }
            switch l.first {
            case UInt8(ascii: "#"):
                guard let c = campos(2) else { continue }
                if c[1] == "branch.oid" { e.novo = c[2] == "(initial)" }
                if c[1] == "branch.head", c[2] != "(detached)" { e.ramo = c[2] }
                if c[1] == "branch.ab" { let n = c[2].split(separator: " ").compactMap { Int($0) }; if n.count == 2 { e.enviar = n[0]; e.trazer = abs(n[1]) } }
            case UInt8(ascii: "?"):
                guard let c = campos(1) else { continue }
                if lugar[c[1]] == nil { e.desconhecidos.insert(c[1]) }
                por(MudancaGit(c[1], .novo))
            case UInt8(ascii: "u"): if let c = campos(10) { por(MudancaGit(c[10], .conflito)) }
            case UInt8(ascii: "1"):
                guard let c = campos(8) else { continue }
                // Novo e apagado antes de gravar: nunca existiu numa versão.
                if c[1] == "AD" { continue }
                por(MudancaGit(c[8], c[1].contains("A") ? .novo : c[1].contains("D") ? .apagado : .mudou))
            case UInt8(ascii: "2"):
                guard let antes = r.next(), let c = campos(9) else { continue }
                let a = String(decoding: antes, as: UTF8.self)
                por(c[1].hasSuffix("D") ? MudancaGit(a, .apagado) : MudancaGit(c[9], c[1].contains("C") ? .novo : .renomeado, antes: c[1].contains("C") ? nil : a))
            default: continue
            }
        }
        return e
    }
    static func versoes(_ d: Data) -> [VersaoGit] {
        let c = d.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        return stride(from: 0, to: c.count - 3, by: 4).map { VersaoGit(id: c[$0], assunto: ResumoFerramenta.visivel(Segredos.esconder(c[$0 + 3])).0, autor: ResumoFerramenta.visivel(c[$0 + 2]).0, data: Date(timeIntervalSince1970: Double(c[$0 + 1]) ?? 0)) }
    }
    static func arquivos(_ d: Data) -> [(caminho: String, antes: String?)] {
        var r: [(String, String?)] = [], c = d.split(separator: 0, omittingEmptySubsequences: false).dropLast().map { String(decoding: $0, as: UTF8.self) }.makeIterator()
        while let m = c.next() {
            guard let um = c.next() else { break }
            let letra = m.split(separator: " ").last?.first
            if letra == "R" || letra == "C" { if let dois = c.next() { r.append((dois, letra == "R" ? um : nil)) } } else { r.append((um, nil)) }
        }
        return r
    }

    // MARK: diferenças

    static let grande = "É grande demais para mostrar aqui.", naoTexto = "É uma imagem ou outro arquivo que não é texto.", vazio = "O arquivo está vazio."
    /// O Git juntaria letra e acento no caminho pedido, e um arquivo guardado com os dois separados não seria achado.
    private static let exato = ["-c", "core.precomposeunicode=false"]
    private static let formato = ["--patch", "-M", "--no-ext-diff", "--no-textconv", "--ignore-submodules=all", "--submodule=short", "--no-color", "--no-relative", "--src-prefix=a/", "--dst-prefix=b/", "--unified=3", "--inter-hunk-context=0"]
    /// O nome antigo também conta: um ".env" que virou "config.txt" mostraria a senha.
    private static func sensivel(_ caminho: String, _ antes: String?) -> String? { [caminho, antes].compactMap { $0 }.lazy.compactMap { ArquivoSensivel.motivo(($0 as NSString).lastPathComponent) }.first }

    /// Cada arquivo com o próprio cabeçalho. Uma linha de código nunca se passa por cabeçalho: ela começa sempre por espaço, "+" ou "-".
    static func secoes(_ d: Data) -> [String: [Data]] {
        var r: [String: [Data]] = [:], atual: String?
        for l in d.split(separator: 10, omittingEmptySubsequences: false) {
            if l.starts(with: Data("diff --git ".utf8)) { atual = String(decoding: l, as: UTF8.self); r[atual!, default: []] += [] } else if let atual { r[atual]!.append(l) }
        }
        return r
    }
    /// O nome como o Git escreve no cabeçalho: entre aspas quando tem aspas, barra invertida ou quebra de linha.
    static func cabecalho(_ caminho: String, _ antes: String?) -> String {
        func nome(_ t: String) -> String {
            var r = "", aspas = false
            for u in t.unicodeScalars {
                guard u.value < 32 || u.value == 127 || u == "\"" || u == "\\" else { r.unicodeScalars.append(u); continue }
                aspas = true
                let letras: [UInt32: String] = [7: "a", 8: "b", 9: "t", 10: "n", 11: "v", 12: "f", 13: "r", 34: "\"", 92: "\\"], octal = String(u.value, radix: 8)
                r += "\\" + (letras[u.value] ?? String(repeating: "0", count: 3 - octal.count) + octal)
            }
            return aspas ? "\"\(r)\"" : r
        }
        return "diff --git \(nome("a/" + (antes ?? caminho))) \(nome("b/" + caminho))"
    }
    static func diferenca(_ caminho: String, _ antes: String?, _ secoes: [String: [Data]], maximo: Int, semSecao: String) -> DiferencaArquivo {
        func so(_ recado: String) -> DiferencaArquivo { DiferencaArquivo(caminho: caminho, linhas: [], recado: recado) }
        // O arquivo mudou depois que a lista foi feita, ou o teto cortou antes dele.
        guard let s = secoes[cabecalho(caminho, antes)] else { return so(semSecao) }
        var linhas: [LinhaCodigo] = [], a = 0, b = 0, dentro = false
        for (i, l) in s.enumerated() {
            if l.starts(with: Data("@@ ".utf8)) {
                guard let m = String(decoding: l, as: UTF8.self).prefixMatch(of: /@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@/), let x = Int(m.1), let y = Int(m.2) else { continue }
                let pulou = x - max(a, 1)
                if pulou > 0 { linhas.append(LinhaCodigo(pulou == 1 ? "1 linha igual" : "\(pulou) linhas iguais", .salto)) }
                a = x; b = y; dentro = true; continue
            }
            guard dentro else {
                if l.starts(with: Data("Binary files ".utf8)) { return so("Não é texto ou é grande demais para mostrar aqui.") }
                // Um arquivo que virou atalho vem em duas partes, e a segunda recomeça a contagem.
                continue
            }
            if l.contains(0) { return so(naoTexto) }
            // Sobra depois da última quebra de linha.
            if l.isEmpty, i == s.count - 1 { continue }
            let t = texto(l.dropFirst())
            switch l.first {
            case UInt8(ascii: "+"): linhas.append(LinhaCodigo(t, .entrou, depois: b)); b += 1
            case UInt8(ascii: "-"): linhas.append(LinhaCodigo(t, .saiu, antes: a)); a += 1
            case UInt8(ascii: " "), nil: linhas.append(LinhaCodigo(t, .igual, antes: a, depois: b)); a += 1; b += 1
            // "\ No newline at end of file"
            default: if l.first != UInt8(ascii: "\\") { dentro = false; a = 0; b = 0 }
            }
            if linhas.count > maximo { break }
        }
        guard linhas.isEmpty else { return DiferencaArquivo(caminho: caminho, linhas: proteger(linhas, maximo: maximo)) }
        return so(antes != nil ? "Só mudou de nome ou de lugar." : s.contains { $0.starts(with: Data("old mode ".utf8)) } ? "Só mudou a permissão do arquivo." : vazio)
    }
    private static func texto(_ d: Data) -> String {
        let d = d.last == 13 ? d.dropLast() : d
        return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) ?? String(decoding: d, as: UTF8.self)
    }

    /// Esconde os segredos e corta o que é longo demais, sem mudar o número de linhas.
    static func proteger(_ linhas: [LinhaCodigo], maximo: Int = maximoLinhas) -> [LinhaCodigo] {
        var chave = false
        // Folga além do que aparece: um segredo cortado ao meio não seria reconhecido.
        let t = linhas.prefix(maximo).map { l -> String in
            if l.sinal == .salto { return l.texto }
            if l.texto.contains("-----BEGIN "), l.texto.contains("PRIVATE KEY") { chave = true }
            defer { if l.texto.contains("-----END ") { chave = false } }
            // O pedaço de uma chave pode vir sem o começo, que não mudou e ficou de fora.
            let miolo = l.texto.utf8.drop { $0 == 32 || $0 == 9 }
            if chave || miolo.count >= 40 && miolo.allSatisfy({ $0 >= 48 && $0 <= 57 || $0 >= 65 && $0 <= 90 || $0 >= 97 && $0 <= 122 || $0 == 43 || $0 == 47 || $0 == 61 }) { return Segredos.marca }
            return LinhaCodigo.curta(l.texto, 6000)
        }
        var limpo = Segredos.esconder(t.joined(separator: "\n")).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if limpo.count != t.count { limpo = t.map(Segredos.esconder) }
        var r = zip(linhas, limpo).map { LinhaCodigo(LinhaCodigo.curta(ResumoFerramenta.visivel($1).0, 2000), $0.sinal, antes: $0.antes, depois: $0.depois) }
        if linhas.count > maximo { r.append(LinhaCodigo("O resto não aparece aqui: a mudança é grande demais.", .salto)) }
        return r
    }
}
