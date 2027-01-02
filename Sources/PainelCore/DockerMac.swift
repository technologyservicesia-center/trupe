import Foundation
import Security
import Synchronization

public enum ErroDocker: Error, LocalizedError, Equatable {
    case semDocker, containerDesconhecido, demorou, naoFez(AcaoContainer), semRegistros
    case naoRemoveu, semCompose, projetoDesconhecido, naoParouTudo, naoDerrubou, composeMudou, nomeDeOutro(String)
    public var errorDescription: String? {
        switch self {
        case .semDocker: "O Docker não está instalado neste Mac."
        case .containerDesconhecido: "Este container não existe mais. Atualize a lista."
        case .demorou: "O Docker demorou demais para responder. Tente de novo."
        case .naoFez(.ligar): "O Docker não conseguiu ligar este container."
        case .naoFez(.parar): "O Docker não conseguiu parar este container."
        case .naoFez(.reiniciar): "O Docker não conseguiu reiniciar este container."
        case .semRegistros: "O Docker não entregou os registros deste container. Veja se ele está ligado."
        case .naoRemoveu: "O Docker não conseguiu remover este container. Pare o container antes e tente de novo."
        case .semCompose: "Não encontrei neste Mac o Docker Desktop com a parte que cuida de projetos inteiros (Compose). Instale ou atualize o Docker."
        case .projetoDesconhecido: "Não deu para saber o nome deste projeto no Docker. Use os botões de cada container."
        case .naoParouTudo: "O Docker não conseguiu parar tudo. Veja na lista quais ainda estão no ar."
        case .naoDerrubou: "O Docker não conseguiu derrubar o projeto inteiro. Veja na lista o que sobrou."
        case .composeMudou: "O arquivo do projeto mudou depois da pergunta, e nada foi feito. Confira de novo."
        case .nomeDeOutro(let p): "Outro projeto deste Mac usa o mesmo nome no Docker, e um mexeria nos containers do outro. Ele fica em \(p)."
        }
    }
}

/// Um comando do Docker pronto para rodar à vista, num terminal da Trupe.
public struct ComandoDocker: Sendable, Equatable { public let programa: URL, argumentos: [String], ambiente: [String: String], pasta: URL }

/// Os containers deste Mac. Nunca usa `docker inspect`, que mostra as variáveis de ambiente, nem fala com um Docker de outro lugar.
public struct DockerMac: Sendable {
    static let tetoDosRegistros = 512 * 1024
    let ambiente: [String: String], pasta: URL
    private let programa: URL?

    /// `pasta` deve ser uma pasta vazia, nunca a do projeto. `programa` só é dado nos testes.
    public init(ambiente: [String: String], pasta: URL, programa: URL? = nil) {
        let casa = ambiente["HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? NSHomeDirectory()
        var v = ["HOME", "USER", "LOGNAME", "TMPDIR"].reduce(into: [String: String]()) { $0[$1] = ambiente[$1] }
        v["HOME"] = casa; v["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"; v["LANG"] = "en_US.UTF-8"
        // Sem isto, valeria o "contexto" escolhido na configuração da pessoa, que pode ser um servidor.
        v["DOCKER_HOST"] = "unix://" + Self.soquete(casa)
        v["DOCKER_CONFIG"] = pasta.path; v["DOCKER_CLI_HINTS"] = "false"
        self.ambiente = v; self.pasta = pasta
        self.programa = programa ?? Self.localizar(casa)
    }
    /// Lugares fixos: um `docker` que venha dentro do projeto nunca é chamado.
    static func localizar(_ casa: String) -> URL? {
        [casa + "/.docker/bin", "/usr/local/bin", "/opt/homebrew/bin", "/Applications/Docker.app/Contents/Resources/bin"].map { URL(filePath: $0 + "/docker") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
    /// O aplicativo do Docker, só de onde ele se instala e com a assinatura da empresa: um projeto baixado pode trazer outro com o mesmo nome.
    public static func aplicativo(em lugares: [String] = ["/Applications/Docker.app"]) -> URL? {
        var regra: SecRequirement?
        guard SecRequirementCreateWithString("anchor apple generic and identifier \"com.docker.docker\" and certificate leaf[subject.OU] = \"9BNSXJN65R\"" as CFString, [], &regra) == errSecSuccess, let regra else { return nil }
        return lugares.map { URL(filePath: $0) }.first { u in
            var codigo: SecStaticCode?
            guard SecStaticCodeCreateWithPath(u as CFURL, [], &codigo) == errSecSuccess, let codigo else { return false }
            // Sem conferir cada arquivo de dentro: são gigabytes.
            return SecStaticCodeCheckValidity(codigo, SecCSFlags(rawValue: kSecCSDoNotValidateResources), regra) == errSecSuccess
        }
    }
    private static func soquete(_ casa: String) -> String {
        let lugares = [casa + "/.docker/run/docker.sock", "/var/run/docker.sock", casa + "/.orbstack/run/docker.sock", casa + "/.colima/default/docker.sock"]
        return lugares.first { var s = stat(); return stat($0, &s) == 0 && s.st_mode & S_IFMT == S_IFSOCK } ?? lugares[0]
    }

    // MARK: ver

    public func olhar() async -> EstadoDocker {
        guard let programa else { return .semDocker }
        guard let r = try? await ProcessoCurto.rodar(programa, ["ps", "-a", "--no-trunc", "--format", "{{json .}}"], ambiente: ambiente, pasta: pasta, limite: .seconds(10), teto: 2 * 1024 * 1024), r.codigo == 0 else { return .desligado }
        return .ligado(Self.containers(r.dados))
    }
    static func containers(_ d: Data) -> [ContainerDocker] {
        // Só os campos usados: `Command` pode ter uma senha escrita.
        struct Linha: Decodable { let ID: String, Names: String?, Image: String?, State: String?, Status: String?, Ports: String?, Labels: String? }
        var vistos: Set<String> = []
        return d.split(separator: 10).prefix(500).compactMap { l in
            guard let c = try? JSONDecoder().decode(Linha.self, from: Data(l)), idValido(c.ID), vistos.insert(c.ID).inserted else { return nil }
            let (estado, situacao) = situacao(c.State ?? "", c.Status ?? ""), etiquetas = etiquetas(c.Labels ?? "")
            let imagem = LeitorCompose.limpar(c.Image ?? "")
            // Uma imagem pode trazer uma etiqueta que imita a do Compose. Escrita duas vezes, não dá para saber qual vale.
            func uma(_ marca: String) -> String? { let l = (c.Labels ?? "").split(separator: ",").filter { $0.hasPrefix(marca) }; return l.count == 1 ? String(l[0].dropFirst(marca.count)) : nil }
            return ContainerDocker(id: c.ID, nome: LeitorCompose.limpar(c.Names?.split(separator: ",").first.map(String.init) ?? String(c.ID.prefix(12))), imagem: imagem.hasPrefix("sha256:") ? String(imagem.prefix(19)) : imagem,
                                   estado: estado, situacao: situacao, portas: portas(c.Ports ?? ""), servico: etiquetas["com.docker.compose.service"], pasta: uma("com.docker.compose.project.working_dir=") == nil ? nil : etiquetas["com.docker.compose.project.working_dir"], projeto: uma("com.docker.compose.project=").flatMap { ComposeMac.nomeValido($0) ? $0 : nil })
        }
    }
    static func idValido(_ id: String) -> Bool { (12...64).contains(id.utf8.count) && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }

    /// "0.0.0.0:8080->80/tcp, [::]:8080->80/tcp" vira "8080:80", como se escreve no Compose. Porta que só os outros containers alcançam fica de fora.
    static func portas(_ t: String) -> [String] {
        var r: [String] = []
        for p in t.split(separator: ",").prefix(200) {
            let lados = p.trimmingCharacters(in: .whitespaces).components(separatedBy: "->")
            guard lados.count == 2 else { continue }
            var fora = lados[0], dentro = lados[1]
            for todos in ["0.0.0.0:", "[::]:", ":::"] where fora.hasPrefix(todos) { fora.removeFirst(todos.count); break }
            if dentro.hasSuffix("/tcp") { dentro.removeLast(4) }
            let x = LeitorCompose.limpar("\(fora):\(dentro)")
            if !r.contains(x) { r.append(x) }
        }
        return r
    }
    /// "a=1,b=2". O valor pode ter vírgula: o pedaço sem "=" é a continuação do anterior.
    static func etiquetas(_ t: String) -> [String: String] {
        var r: [String: String] = [:], ultima: String?
        for p in t.split(separator: ",", omittingEmptySubsequences: false).prefix(1000) {
            if let i = p.firstIndex(of: "=") {
                let n = String(p[..<i]); ultima = r[n] == nil ? n : nil
                if ultima != nil { r[n] = String(p[p.index(after: i)...]) }
            } else if let u = ultima { r[u]! += "," + p }
        }
        // Uma pasta com um caractere invisível no nome não pode passar por outra, que não tem.
        return r.filter { $0.key.hasPrefix("com.docker.compose.") && !$0.value.isEmpty && ($0.key != "com.docker.compose.project.working_dir" || LeitorCompose.limpar($0.value) == $0.value) }.mapValues(LeitorCompose.limpar)
    }

    /// O Docker só fala inglês: "Exited (1) 2 days ago" vira "parou há 2 dias, com erro 1".
    static func situacao(_ estado: String, _ texto: String) -> (ContainerDocker.Estado, String) {
        let t = texto.prefix(200), codigo = t.firstMatch(of: /^\w{1,20} \((\d{1,3})\)/).flatMap { Int($0.1) } ?? 0
        let ha = tempo(String(t)).map { " há \($0)" } ?? ""
        // 130 e 143 são o jeito normal de parar quando alguém pede; 137 é quando não obedeceu ou faltou memória.
        let erro = [0, 130, 143].contains(codigo) ? "" : codigo == 137 ? ", encerrado à força" : ", com erro \(codigo)"
        switch estado.isEmpty ? (t.hasPrefix("Up") ? "running" : t.hasPrefix("Restarting") ? "restarting" : t.hasPrefix("Created") ? "created" : "exited") : estado.lowercased() {
        case "running":
            if t.contains("(Paused)") { return (.parado, "pausado") }
            if t.contains("(unhealthy)") { return (.comProblema, "no ar\(ha), mas não responde bem") }
            return (.rodando, "no ar\(ha)" + (t.contains("(health: starting)") ? ", ainda começando" : ""))
        case "paused": return (.parado, "pausado")
        case "restarting": return (.reiniciando, "reiniciando\(erro)")
        case "created": return (.parado, "criado, ainda não foi ligado")
        case "dead": return (.comProblema, "parou e o Docker não conseguiu remover")
        case "removing": return (.parado, "sendo removido")
        default: return (.parado, "parou\(ha)\(erro)")
        }
    }
    /// "About an hour", "3 weeks"… do jeito que o Docker escreve.
    static func tempo(_ t: String) -> String? {
        if t.contains("Less than a second") { return "menos de um segundo" }
        if t.contains("About a minute") { return "cerca de um minuto" }
        if t.contains("About an hour") { return "cerca de uma hora" }
        guard let m = t.firstMatch(of: /(\d{1,6}) (second|minute|hour|day|week|month|year)s?/), let n = Int(m.1) else { return nil }
        let nomes = ["second": ("segundo", "segundos"), "minute": ("minuto", "minutos"), "hour": ("hora", "horas"), "day": ("dia", "dias"), "week": ("semana", "semanas"), "month": ("mês", "meses"), "year": ("ano", "anos")]
        return nomes[String(m.2)].map { "\(n) \(n == 1 ? $0.0 : $0.1)" }
    }

    // MARK: registros

    /// As últimas 300 linhas, com o que tem cara de senha escondido. É um filtro, não uma garantia: só mostre a pedido e não guarde.
    public func registros(_ id: String) async throws -> String {
        let r = try await rodar(["logs", "--tail", "300", id], id, .seconds(15), teto: Self.tetoDosRegistros, comErro: true)
        guard r.codigo == 0 || r.passou else { throw ErroDocker.semRegistros }
        return Self.limpar(r.dados, cortado: r.passou)
    }
    static func limpar(_ d: Data, cortado: Bool) -> String {
        var d = d[...]
        // O corte pode cair no meio de uma senha, e a metade que sobra não seria reconhecida.
        if cortado { d = d.firstIndex(of: 10).map { d[($0 + 1)...] } ?? d.firstIndex(of: 32).map { d[($0 + 1)...] } ?? Data()[...] }
        var t = semCores(String(decoding: d, as: UTF8.self))
        // Uma chave cujo começo ficou para trás: sem a primeira linha, o filtro não a reconhece.
        if let f = t.firstMatch(of: /-----END [A-Z ]{0,30}PRIVATE KEY-----/), !(t[..<f.range.lowerBound].contains("-----BEGIN ")) { t = Segredos.marca + t[f.range.upperBound...] }
        t = Segredos.esconder(t)
        if t.utf8.count > tetoDosRegistros { t = String(decoding: Array(t.utf8.suffix(tetoDosRegistros)).drop { $0 != 10 }.dropFirst(), as: UTF8.self) }
        return t
    }
    /// Tira cores, comandos de tela e caracteres invisíveis. Vem antes de esconder: uma cor no meio de uma senha a disfarçaria.
    static func semCores(_ t: String) -> String {
        enum Lugar { case texto, escape, codigo, mensagem }
        var s = String.UnicodeScalarView(), l = Lugar.texto, antes: Unicode.Scalar = " ", acentos = 0
        for c in t.unicodeScalars {
            // Um comando que não termina na mesma linha não leva o resto junto.
            if c == "\n" || c == "\r" { l = .texto; if !(c == "\n" && antes == "\r") { s.append("\n") }; antes = c; acentos = 0; continue }
            defer { antes = c }
            switch l {
            case .escape: l = c == "[" ? .codigo : "]PX^_".unicodeScalars.contains(c) ? .mensagem : (0x20...0x2F).contains(c.value) ? .escape : .texto
            case .codigo: if (0x40...0x7E).contains(c.value) { l = .texto }
            case .mensagem: if c.value == 7 || c.value == 0x9C || c == "\\" && antes.value == 27 { l = .texto }
            case .texto:
                switch c.value {
                case 27: l = .escape
                case 0x9B: l = .codigo
                case 9: s.append(c)
                // Emendas de emoji ficam; as marcas que invertem o texto, não.
                case 0..<32, 127..<0xA0, 0x200B, 0x200E, 0x200F, 0x2028...0x202E, 0x2060...0x206F, 0xFEFF: break
                default:
                    // Uma letra com milhares de acentos travaria a tela.
                    if c.properties.isGraphemeExtend { acentos += 1; if acentos > LimiteAcentos.maximo { break } } else { acentos = 0 }
                    s.append(c)
                }
            }
        }
        return String(s)
    }

    // MARK: ligar, parar, reiniciar

    /// Quem chama já perguntou à pessoa.
    public func fazer(_ a: AcaoContainer, _ id: String) async throws {
        // Parar espera o programa terminar sozinho antes de forçar.
        guard try await rodar([a.rawValue, id], id, .seconds(60), teto: 64 * 1024).codigo == 0 else { throw ErroDocker.naoFez(a) }
    }
    /// Só o que está parado: sem `-f`, o Docker recusa um que está no ar. Sem `-v`, os volumes ficam. Quem chama já perguntou à pessoa.
    public func remover(_ id: String) async throws {
        guard try await rodar(["rm", id], id, .seconds(60), teto: 64 * 1024).codigo == 0 else { throw ErroDocker.naoRemoveu }
    }
    /// Um terminal dentro do container: o `bash` quando existe, ou o `sh`.
    public func entrar(_ id: String) throws -> ComandoDocker {
        guard Self.idValido(id) else { throw ErroDocker.containerDesconhecido }
        return try comando(["exec", "-it", id, "sh", "-c", "command -v bash >/dev/null 2>&1 && exec bash || exec sh"], ambiente)
    }
    /// Um roteiro da própria Trupe dentro do container. O que a pessoa escreveu vai só pela entrada, nunca no roteiro.
    func executar(_ id: String, _ roteiro: String, entrada: Data, limite: Duration, teto: Int) async throws -> SaidaPrograma {
        guard Self.idValido(id) else { throw ErroDocker.containerDesconhecido }
        guard let programa else { throw ErroDocker.semDocker }
        do { return try await Programa.rodar(programa, ["exec", "-i", id, "sh", "-c", roteiro], ambiente: ambiente, pasta: pasta, entrada: entrada, limite: limite, teto: teto) }
        catch let e as ErroProcesso { throw e } catch let e as CancellationError { throw e } catch { throw ErroDocker.semDocker }
    }
    func comando(_ args: [String], _ ambiente: [String: String]) throws -> ComandoDocker {
        guard let programa else { throw ErroDocker.semDocker }
        return ComandoDocker(programa: programa, argumentos: args, ambiente: ambiente.merging(["TERM": "xterm-256color", "COLORTERM": "truecolor"]) { $1 }, pasta: pasta)
    }
    private func rodar(_ args: [String], _ id: String, _ limite: Duration, teto: Int, comErro: Bool = false) async throws -> ProcessoCurto.Saida {
        guard Self.idValido(id) else { throw ErroDocker.containerDesconhecido }
        return try await rodar(args, ambiente, limite, teto: teto, comErro: comErro)
    }
    func rodar(_ args: [String], _ ambiente: [String: String], _ limite: Duration, teto: Int, comErro: Bool = false) async throws -> ProcessoCurto.Saida {
        guard let programa else { throw ErroDocker.semDocker }
        do { return try await ProcessoCurto.rodar(programa, args, ambiente: ambiente, pasta: pasta, limite: limite, teto: teto, comErro: comErro, guardarFim: comErro) }
        catch ErroProcesso.demorou { throw ErroDocker.demorou } catch let e as CancellationError { throw e } catch { throw ErroDocker.semDocker }
    }
}

/// Como o `Executor`, com um teto para o que o programa escreve e, a pedido, também a saída de erro, na ordem em que saiu.
enum ProcessoCurto {
    struct Saida: Sendable { let codigo: Int32, dados: Data, passou: Bool }
    /// Mesmo guardando só o fim, ninguém fica lendo para sempre.
    private static let maximoLido = 64 * 1024 * 1024

    /// Passou do teto: com `guardarFim`, ficam os últimos bytes; sem ele, o programa é encerrado.
    static func rodar(_ exe: URL, _ args: [String], ambiente: [String: String], pasta: URL, entrada: String = "", limite: Duration, teto: Int, comErro: Bool = false, guardarFim: Bool = false) async throws -> Saida {
        try Task.checkCancellation()
        let p = Process(), e = Pipe(), s = Pipe(), saiu = DispatchSemaphore(value: 0)
        p.executableURL = exe; p.arguments = args; p.environment = ambiente; p.currentDirectoryURL = pasta
        p.standardInput = e; p.standardOutput = s; p.standardError = comErro ? s : FileHandle.nullDevice
        p.terminationHandler = { _ in saiu.signal() }
        try p.run()
        let pid = p.processIdentifier, dono = getpgid(pid), grupo = dono == pid || dono < 0
        let parar: @Sendable () -> Void = { if grupo { kill(-pid, SIGKILL) } else if p.isRunning { kill(pid, SIGKILL) } }
        let escrita = e.fileHandleForWriting, texto = Data(entrada.utf8)
        _ = fcntl(escrita.fileDescriptor, F_SETNOSIGPIPE, 1)
        DispatchQueue.global().async { try? escrita.write(contentsOf: texto); try? escrita.close() }
        let cancelado = Atomic<Bool>(false), fim = ContinuousClock.now + limite
        return try await withTaskCancellationHandler {
            // Numa thread própria: a leitura fica presa até o fim, e ocuparia uma das que servem ao resto do app.
            try await withCheckedThrowingContinuation { r in
                Thread.detachNewThread {
                    let d = s.fileHandleForReading.fileDescriptor
                    var dados = Data(), lidos = 0, passou = false, demorou = false, bloco = [UInt8](repeating: 0, count: 65_536)
                    while true {
                        // Quem o programa deixou para trás pode segurar a saída aberta: por isso o prazo é conferido aqui, e não só no processo.
                        if cancelado.load(ordering: .relaxed) { break }
                        if ContinuousClock.now >= fim { demorou = true; break }
                        var o = pollfd(fd: d, events: Int16(POLLIN), revents: 0)
                        let n = poll(&o, 1, 100)
                        if n == 0 || n < 0 && errno == EINTR { continue }
                        let k = n < 0 ? -1 : read(d, &bloco, bloco.count)
                        if k < 0 && errno == EINTR { continue }
                        if k <= 0 { break }
                        dados.append(contentsOf: bloco[..<k]); lidos += k
                        if guardarFim ? lidos > maximoLido : lidos > teto { passou = true; break }
                        if dados.count > teto * 2 { dados = Data(dados.suffix(teto)); passou = true }
                    }
                    // Fechou a saída, mas pode continuar rodando.
                    if passou && lidos > (guardarFim ? maximoLido : teto) || demorou || cancelado.load(ordering: .relaxed) { parar() }
                    else if saiu.wait(timeout: .now() + max(0.1, (fim - .now) / .seconds(1))) == .timedOut { demorou = true; parar() } else { saiu.signal() }
                    let acabou = saiu.wait(timeout: .now() + 5) == .success
                    if dados.count > teto { dados = Data(dados.suffix(teto)); passou = true }
                    if cancelado.load(ordering: .relaxed) { r.resume(throwing: CancellationError()) }
                    else if demorou || !acabou { r.resume(throwing: ErroProcesso.demorou) }
                    else { r.resume(returning: Saida(codigo: p.terminationStatus, dados: dados, passou: passou)) }
                }
            }
        } onCancel: { cancelado.store(true, ordering: .relaxed); parar() }
    }
}
