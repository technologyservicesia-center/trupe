import Foundation

public enum ModoPermissao: String, Codable, Sendable, CaseIterable {
    /// `direto` é o modo automático do Claude: um verificador dele olha cada ação antes e barra as arriscadas. Não é o modo sem proteção.
    case perguntar = "manual", editar = "acceptEdits", direto = "auto", planejar = "plan"
    public var nome: String {
        switch self {
        case .perguntar: "Perguntar antes"
        case .editar: "Editar sem perguntar"
        case .direto: "Aprovar direto"
        case .planejar: "Só planejar"
        }
    }
}

public enum AmbienteClaude {
    public static func localizar(casa: URL) -> URL? {
        [casa.appending(path: ".local/bin/claude"), URL(filePath: "/opt/homebrew/bin/claude"), URL(filePath: "/usr/local/bin/claude")]
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Montado do zero: nada do ambiente do app vaza para o Claude, só os acessos liberados.
    public static func variaveis(casa: URL, usuario: String, acessos: [String: String] = [:]) -> [String: String] {
        var v = acessos.filter { NomeAcesso.valido($0.key) }
        let c = casa.path
        v["HOME"] = c; v["USER"] = usuario; v["LOGNAME"] = usuario; v["SHELL"] = "/bin/zsh"
        v["TMPDIR"] = NSTemporaryDirectory(); v["LANG"] = "pt_BR.UTF-8"
        v["PATH"] = "\(c)/.local/bin:\(c)/.local/node/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:\(c)/.editor-video/bin:\(c)/.editor-video/node/bin"
        // Aqui dentro quem avisa é a própria Trupe: sem isto, o aviso do Claude Code apareceria junto.
        v["CLAUDE_CODE_DISABLE_CRON"] = "1"; v[GanchoAviso.marca] = "1"; v["CLAUDE_CODE_DISABLE_PERMISSION_PROMPT_NOTIFY_HOOKS"] = "1"
        return v
    }

    /// Para o terminal da sala Código: o mesmo ponto de partida, sem nenhuma senha do cofre, e com o shell da conta.
    public static func terminal(casa: URL, usuario: String) -> [String: String] {
        var v = variaveis(casa: casa, usuario: usuario)
        // No terminal, o Claude Code é da pessoa, e o aviso dele chega como os de fora.
        v["CLAUDE_CODE_DISABLE_CRON"] = nil; v[GanchoAviso.marca] = nil; v["CLAUDE_CODE_DISABLE_PERMISSION_PROMPT_NOTIFY_HOOKS"] = nil
        v["TERM"] = "xterm-256color"; v["COLORTERM"] = "truecolor"; v["TERM_PROGRAM"] = "Trupe"
        v["SHELL"] = getpwuid(getuid())?.pointee.pw_shell.map { String(cString: $0) }.flatMap { access($0, X_OK) == 0 ? $0 : nil } ?? "/bin/zsh"
        // A chave do git fica com o agente do macOS: aqui vai só o endereço dele.
        if let s = ProcessInfo.processInfo.environment["SSH_AUTH_SOCK"], !s.isEmpty { v["SSH_AUTH_SOCK"] = s }
        return v
    }

    public static func argumentosCanal(sessao: String, retomar: Bool, copiar: String? = nil, agente: String?, modo: ModoPermissao, regras: URL, anexos: URL? = nil, dados: URL? = nil, protegidos: Protegidos? = nil, criacao: Bool = false, chrome: Bool = false) -> [String] {
        var a = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                 "--include-partial-messages", "--replay-user-messages", "--permission-prompt-tool", "stdio", "--permission-mode", modo.rawValue,
                 "--append-system-prompt-file", regras.path, "--system-prompt-snapshot", "off",
                 // Sem isto, ganchos, MCP e regras "allow" de uma pasta baixada rodariam sozinhos, com as senhas do canal.
                 "--setting-sources", "user"]
        // Cada ação no Chrome pergunta, pela regra dos conectores em `ajustes`. No Marketing essa regra é outra: lá ele fica desligado, mesmo que a pessoa o ligue por padrão no Claude Code.
        a.append(chrome && !criacao ? "--chrome" : "--no-chrome")
        // Os arquivos anexados ao canal. A opção aceita vários valores: precisa vir outra logo depois.
        if let anexos { a += ["--add-dir", anexos.path] }
        a += ["--settings", ajustes(anexos, dados: dados, protegidos: protegidos, criacao: criacao)]
        // Conversa vinda de fora: a memória é copiada para uma sessão nova e a original não muda.
        a += retomar ? ["--resume", sessao] : copiar.map { ["--resume", $0, "--fork-session"] } ?? ["--session-id", sessao]
        if let agente { a += ["--agent", agente] }
        return a
    }

    /// Sem o primeiro ajuste, "Só planejar" deixa um classificador aprovar comandos sem mostrar o pedido. O `deny` impede que
    /// "Editar sem perguntar" troque ou apague os arquivos anexados. O `ask` vai em todo modo: a conversa pode passar para
    /// "Aprovar direto" sem reabrir o processo, e a lista só entra na abertura.
    /// Os arquivos da própria Trupe também ficam de fora, com a pasta inteira: trocada por outra, ela traria tarefas e permissões prontas.
    /// As regras fixas valem para todas as conversas, então mudar uma sempre pergunta.
    static func ajustes(_ anexos: URL?, dados: URL? = nil, protegidos: Protegidos? = nil, criacao: Bool) -> String {
        let pergunta = semprePerguntar.map { "Bash(\($0))" } + (criacao ? conectoresQueEnviam : ["mcp__*"]) + (protegidos.map { ["Edit(/\($0.regras.path)/**)"] } ?? [])
        let fora = agendadores + (anexos.map { ["Edit(/\($0.path)/**)"] } ?? []) + ([dados, protegidos?.roteiros].compactMap(\.self).flatMap { ["Edit(/\($0.path))", "Edit(/\($0.path)/**)"] })
            + (dados.map { ["Read(/\($0.path)/\(copiasBanco)/**)"] } ?? [])
        let regras: [String: ValorJSON] = ["ask": .lista(pergunta.map { .texto($0) }), "deny": .lista(fora.map { .texto($0) })]
        return ValorJSON.objeto(["useAutoModeDuringPlan": .logico(false), "permissions": .objeto(regras)]).escrito()
    }
    /// Publicar, apagar, descartar e enviar mostram o cartão até em "Aprovar direto". São os comandos comuns; um disfarçado (`bash -c "rm x"`) fica com o verificador do Claude.
    /// A pasta das cópias dos bancos: cada uma tem os dados inteiros, senhas e pacientes também. Conversa nenhuma lê.
    public static let copiasBanco = "copias-banco"
    /// O Claude Code tem um agendador próprio, que volta a trabalhar sozinho sem mostrar pedido. Aqui, quem agenda é a pessoa, na tela Tarefas agendadas.
    static let agendadores = ["CronCreate", "ScheduleWakeup", "RemoteTrigger"]
    /// O que uma conversa não muda sozinha: a pasta das regras fixas (pergunta) e a dos roteiros que a Trupe manda rodar (nunca).
    public struct Protegidos: Sendable {
        public let regras: URL, roteiros: URL
        public init(casa: URL, notas: NotasObsidian) { regras = notas.pasta; roteiros = LinkVideo.pasta(casa: casa) }
    }
    static let semprePerguntar = ["git push *", "git * push *", "git * push", "gh pr create *", "gh pr merge *", "gh release *", "gh workflow run *", "npm publish *", "ssh *", "scp *", "sftp *", "rsync *",
                                  "rm *", "rmdir *", "unlink *", "trash *", "find * -delete *", "find * -delete",
                                  "git clean *", "git restore *", "git reset --hard", "git reset --hard *", "git checkout -- *", "git checkout .",
                                  "curl *-d *", "curl *--data*", "curl *-F *", "curl *-T *", "curl *-X P*", "curl *-X DELETE*", "expect *", "osascript *", "security *"]
        // Por um programa, os arquivos da Trupe escapariam do `deny`. Só os que mandam em algo: os anexos ficam na mesma pasta, e o Claude os usa o tempo todo.
        + ["canais", "tarefas", "permissoes", "salas", "acessos", "avisos", "rotas"].map { "*Painel*Claude/\($0).json*" } + ["*Painel*Claude/regras*", "*Painel*Claude/\(copiasBanco)*"]
        // Os projetos daqui publicam por um roteiro próprio, que chama o ssh por dentro. Só ler o roteiro (`cat deploy/publicar.sh`) não pergunta.
        + ["publicar", "deploy"].flatMap { n in ["bash", "sh", "zsh", "source", "."].map { "\($0) *\(n)*" } + ["./*\(n)*", "/*\(n)*.sh*", "~/*\(n)*.sh*", "\(n)*", "scripts/\(n)*", "npm run *\(n)*", "npx *\(n)*", "node *\(n)*", "make \(n)*"] }
    /// Nas conversas, todo conector da conta pergunta. No Marketing, que gera cenas no Canva o tempo todo, só o que publica, envia, muda ou apaga.
    static let conectoresQueEnviam = ["write", "send", "enviar", "publish", "publicar", "comment", "reply", "share", "delete", "apagar", "excluir", "remove", "update", "atualizar", "pause", "ads"].map { "mcp__*\($0)*" }

    public static func argumentosRoteador(esquema: String, modelo: String = "haiku") -> [String] {
        ["-p", "--model", modelo, "--safe-mode", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
         "--output-format", "json", "--json-schema", esquema]
    }
}

public enum NomeAcesso {
    /// O prefixo próprio impede trocar variáveis que mudam o comportamento de programas (PATH, NODE_OPTIONS…).
    public static let prefixo = "ACESSO_"
    public static func valido(_ n: String) -> Bool { n.wholeMatch(of: /ACESSO_[A-Z0-9][A-Z0-9_]{1,50}/) != nil }
    /// "Senha do e-mail" vira "ACESSO_SENHA_DO_E_MAIL".
    public static func sugerir(_ t: String) -> String {
        let s = t.folding(options: .diacriticInsensitive, locale: Locale(identifier: "pt_BR")).uppercased()
        let u = s.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "_" }.joined()
        let limpo = u.split(separator: "_").joined(separator: "_")
        return prefixo + (limpo.hasPrefix(prefixo) ? String(limpo.dropFirst(prefixo.count)) : limpo).prefix(50)
    }
}
