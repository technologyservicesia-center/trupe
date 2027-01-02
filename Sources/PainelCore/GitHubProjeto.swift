import Foundation

public enum ErroGitHub: Error, LocalizedError, Equatable {
    case semPrograma, semLogin, projeto, semInternet, demorou, falhou, jaPedido, semNovidade, ramoNaoEnviado, semTitulo
    public var errorDescription: String? {
        switch self {
        case .semPrograma: "Falta o programa do GitHub neste Mac (gh). Peça ao Claude para instalar."
        case .semLogin: "Este Mac não está conectado ao GitHub. Abra o terminal e rode: gh auth login"
        case .projeto: "Não achei este projeto no GitHub, ou sua conta não pode vê-lo."
        case .semInternet: "Não consegui falar com o GitHub. Confira a internet e tente de novo."
        case .demorou: "O GitHub demorou demais para responder."
        case .falhou: "O GitHub não respondeu como esperado. Tente de novo daqui a pouco."
        case .jaPedido: "Este ramo já tem um pull request aberto. O que você enviar agora entra nele."
        case .semNovidade: "Este ramo não tem nada que o principal já não tenha."
        case .ramoNaoEnviado: "O GitHub ainda não tem este ramo. Envie antes de criar o pull request."
        case .semTitulo: "Escreva um título para o pull request."
        }
    }
}

/// O que o GitHub diz de um projeto, pelo `gh` já conectado neste Mac. Só lê, menos `criarPedido`; nunca junta um pull request.
public struct GitHubProjeto: Sendable {
    private let projeto: String?, ambiente: [String: String], pasta: URL, programa: URL?

    /// `pasta` é uma pasta vazia da Trupe, nunca a do projeto: o `gh` leria a configuração do Git que estivesse nela.
    public init(remoto: RemotoGit, ambiente: [String: String], pasta: URL, programa: URL? = nil) {
        projeto = remoto.noGitHub && remoto.projeto.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9\-]{0,38}\/[A-Za-z0-9_.\-]{1,100}/) != nil && !remoto.projeto.hasSuffix("/.") && !remoto.projeto.hasSuffix("/..") ? remoto.projeto : nil
        self.pasta = pasta
        self.programa = programa ?? Self.localizar(ambiente["HOME"])
        // O acesso fica com o próprio `gh`. Uma chave que estivesse no ambiente não passa para ele.
        self.ambiente = ambiente.filter { ["HOME", "USER", "LOGNAME", "TMPDIR"].contains($0.key) }.merging([
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C", "GH_HOST": "github.com", "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GH_NO_EXTENSION_UPDATE_NOTIFIER": "1", "GH_PAGER": "cat", "NO_COLOR": "1",
        ]) { $1 }
    }
    static func localizar(_ casa: String?) -> URL? {
        ((casa.map { ["\($0)/.local/bin/gh"] } ?? []) + ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]).first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(filePath: $0) }
    }

    /// Os pull requests abertos.
    public func pedidos() async throws -> [ItemGitHub] {
        struct Pedido: Decodable {
            struct Autor: Decodable { let login: String? }
            /// Uma verificação do Actions tem `status` e `conclusion`; a de outro serviço, só `state`.
            struct Verificacao: Decodable { let status: String?, conclusion: String?, state: String? }
            let number: Int, title: String, headRefName: String?, author: Autor?, isDraft: Bool?, updatedAt: Date?, url: String, statusCheckRollup: [Verificacao]?
        }
        return try await ler([Pedido].self, ["pr", "list", "--state", "open", "--limit", "50", "--json", "number,title,headRefName,author,isDraft,updatedAt,url,statusCheckRollup"]).map { p in
            let v = (p.statusCheckRollup ?? []).map { Self.estado($0.state ?? ($0.status == "COMPLETED" ? $0.conclusion : "PENDING")) }
            let estado: ItemGitHub.Estado = v.contains(.falhou) ? .falhou : v.contains(.rodando) ? .rodando : v.contains(.passou) ? .passou : .parado
            let detalhe = ["#\(p.number)", p.isDraft == true ? "rascunho" : nil, p.headRefName, p.author?.login].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            return ItemGitHub(id: "\(p.number)", titulo: p.title, detalhe: detalhe, estado: estado, pagina: pagina(p.url, "pull/\(p.number)"), data: p.updatedAt)
        }
    }
    /// As últimas 20 execuções do Actions.
    public func execucoes() async throws -> [ItemGitHub] {
        struct Execucao: Decodable { let databaseId: Int, displayTitle: String?, workflowName: String?, headBranch: String?, status: String?, conclusion: String?, createdAt: Date?, url: String }
        return try await ler([Execucao].self, ["run", "list", "--limit", "20", "--json", "databaseId,displayTitle,workflowName,headBranch,status,conclusion,createdAt,url"]).map { e in
            ItemGitHub(id: "\(e.databaseId)", titulo: e.displayTitle ?? "", detalhe: [e.workflowName, e.headBranch].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                       estado: Self.estado(e.status == "completed" ? e.conclusion : "pending"), pagina: pagina(e.url, "actions/runs/\(e.databaseId)"), data: e.createdAt)
        }
    }

    /// O ramo principal do projeto no GitHub, para onde vai um pull request.
    public func ramoPadrao() async throws -> String {
        struct Projeto: Decodable { struct Ramo: Decodable { let name: String }; let defaultBranchRef: Ramo? }
        guard let projeto else { throw ErroGitHub.projeto }
        guard let r = try Self.decodificar(Projeto.self, await rodar(["repo", "view", projeto, "--json", "defaultBranchRef"])).defaultBranchRef?.name, !r.isEmpty else { throw ErroGitHub.falhou }
        return r
    }
    /// Pede a revisão de um ramo que já está no GitHub. Devolve a página dela.
    public func criarPedido(titulo: String, texto: String, de: String, para: String) async throws -> URL {
        guard let projeto else { throw ErroGitHub.projeto }
        let titulo = titulo.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !titulo.isEmpty else { throw ErroGitHub.semTitulo }
        // Com "=", um título ou um ramo começado por "-" nunca vira outra opção.
        let d = try await rodar(["pr", "create", "-R", projeto, "--head=\(de)", "--base=\(para)", "--title=\(titulo)", "--body-file=-"], entrada: Data(texto.utf8), limite: .seconds(60))
        // Criou, mas o endereço não é o esperado: a lista de pull requests do projeto serve.
        let u = String(decoding: d, as: UTF8.self).split(whereSeparator: \.isWhitespace).last.flatMap { URL(string: String($0)) }
        guard let u, u.scheme == "https", u.host() == "github.com", u.user() == nil, u.port == nil, u.query() == nil, u.path().lowercased().hasPrefix("/\(projeto.lowercased())/pull/"), Int(u.lastPathComponent) != nil else { return URL(string: "https://github.com/\(projeto)/pulls")! }
        return u
    }

    static func estado(_ t: String?) -> ItemGitHub.Estado {
        switch t?.lowercased() {
        case "success": .passou
        case "failure", "error", "timed_out", "startup_failure": .falhou
        case "pending", "expected": .rodando
        // Cancelada, pulada ou à espera de alguém.
        default: .parado
        }
    }
    /// O botão da tela abre este endereço: só vale uma página do GitHub.
    private func pagina(_ t: String, _ resto: String) -> URL {
        if let u = URL(string: t), u.scheme == "https", u.host() == "github.com", u.user() == nil { return u }
        return URL(string: "https://github.com/\(projeto ?? "")/\(resto)")!
    }
    private func ler<T: Decodable>(_ tipo: T.Type, _ args: [String]) async throws -> T {
        guard let projeto else { throw ErroGitHub.projeto }
        return try Self.decodificar(tipo, await rodar(args + ["-R", projeto]))
    }
    private static func decodificar<T: Decodable>(_ tipo: T.Type, _ dados: Data) throws -> T {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        do { return try d.decode(tipo, from: dados) } catch { throw ErroGitHub.falhou }
    }
    private func rodar(_ args: [String], entrada: Data = Data(), limite: Duration = .seconds(20)) async throws -> Data {
        guard let programa else { throw ErroGitHub.semPrograma }
        let r: SaidaPrograma
        do { r = try await Programa.rodar(programa, args, ambiente: ambiente, pasta: pasta, entrada: entrada, limite: limite) }
        catch ErroProcesso.demorou { throw ErroGitHub.demorou } catch let e as CancellationError { throw e } catch { throw ErroGitHub.falhou }
        guard r.codigo == 0 else { throw Self.entender(r) }
        return r.saida
    }
    /// Só escolhe a frase: o texto do `gh` não vai para a tela.
    private static func entender(_ r: SaidaPrograma) -> ErroGitHub {
        let t = String(decoding: r.erro, as: UTF8.self)
        // 4 é o código do `gh` para "falta entrar na conta".
        if r.codigo == 4 || ["gh auth login", "HTTP 401", "Bad credentials"].contains(where: t.contains) { return .semLogin }
        if t.contains("already exists") { return .jaPedido }
        if t.contains("No commits between") { return .semNovidade }
        if ["Head sha can't be blank", "Head ref must be a branch", "head ref"].contains(where: t.contains) { return .ramoNaoEnviado }
        if ["Could not resolve to a Repository", "HTTP 404", "HTTP 403"].contains(where: t.contains) { return .projeto }
        if ["error connecting", "dial tcp", "no such host", "timeout", "network is unreachable"].contains(where: t.contains) { return .semInternet }
        return .falhou
    }
}
