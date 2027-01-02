import Foundation
import Testing
@testable import PainelCore

/// Os argumentos exatos de cada ação. Um roteiro imita o `docker` e anota como foi chamado; o de verdade nunca roda.
@Suite(.timeLimit(.minutes(1))) struct ComposeMacTestes {
    let casa: URL, vazia: URL, app: URL
    let id = String(repeating: "ab12", count: 16)
    init() throws {
        casa = try pastaNova(); vazia = casa.appending(path: "vazia"); app = casa.appending(path: "Docker.app")
        try FileManager.default.createDirectory(at: vazia, withIntermediateDirectories: true)
        let p = app.appending(path: "Contents/Resources/cli-plugins"); try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: p.appending(path: "docker-compose")); chmod(p.appending(path: "docker-compose").path, 0o755)
    }
    var nota: URL { casa.appending(path: "nota") }
    var configuracao: URL { casa.appending(path: "compose") }
    func docker(_ roteiro: String = "exit 0", _ ambiente: [String: String] = [:]) throws -> DockerMac {
        let u = casa.appending(path: "docker")
        try "#!/bin/sh\n{ for a in \"$@\"; do echo \"$a\"; done; echo '--'; pwd; /usr/bin/env; } > '\(nota.path)'\n\(roteiro)\n".write(to: u, atomically: true, encoding: .utf8); chmod(u.path, 0o755)
        return DockerMac(ambiente: ["HOME": casa.path].merging(ambiente) { $1 }, pasta: vazia, programa: u)
    }
    func compose(_ roteiro: String = "exit 0", _ ambiente: [String: String] = [:]) throws -> ComposeMac { ComposeMac(try docker(roteiro, ambiente), configuracao: configuracao, aplicativo: app) }
    func anotado() -> (args: [String], resto: [String]) { let l = ((try? String(contentsOf: nota, encoding: .utf8)) ?? "").components(separatedBy: "\n"); return (Array(l.prefix { $0 != "--" }), Array(l.drop { $0 != "--" }.dropFirst())) }

    let visto = ComposeConfiavel.ler("services: { a: { image: x } }", arquivo: URL(filePath: "/x/compose.yml"), projeto: URL(filePath: "/x"))
    @Test func subirEConstruirComArquivoENomeEscritos() throws {
        let c = try compose(), u = URL(filePath: "/Users/x/minha loja/compose.yml"), copia = configuracao.appending(path: "loja.yml"), base = ["compose", "-p", "loja", "-f", copia.path, "--project-directory", "/Users/x/minha loja", "up", "-d"]
        let s = try c.subir(u, visto: visto, projeto: "loja", construir: false)
        // O Docker lê o texto que foi conferido, e não o do projeto, que alguém poderia trocar no meio.
        #expect(try String(contentsOf: copia, encoding: .utf8) == visto.texto && !visto.texto.isEmpty && (FileManager.default.attributesOfItem(atPath: copia.path)[.posixPermissions] as? Int) == 0o600)
        ComposeMac.esquecer("../loja", em: configuracao); #expect(FileManager.default.fileExists(atPath: copia.path)); ComposeMac.esquecer("loja", em: configuracao); #expect(!FileManager.default.fileExists(atPath: copia.path))
        let ruim = ComposeConfiavel.ler("services: { a: { image: x, privileged: true } }", arquivo: u, projeto: URL(filePath: "/Users/x/minha loja"))
        #expect(throws: ErroDocker.projetoDesconhecido) { try c.subir(u, visto: ruim, projeto: "loja", construir: false) }
        #expect(s.argumentos == base && s.programa.lastPathComponent == "docker" && s.pasta == vazia)
        #expect(try c.subir(u, visto: visto, projeto: "loja", construir: true).argumentos == base + ["--build"])
        // Montar o comando não roda nada.
        #expect(!FileManager.default.fileExists(atPath: nota.path))
        #expect(s.ambiente["DOCKER_CONFIG"] == configuracao.path && s.ambiente["DOCKER_HOST"] == "unix://\(casa.path)/.docker/run/docker.sock" && s.ambiente["COMPOSE_REMOVE_ORPHANS"] == "false" && s.ambiente["TERM"] == "xterm-256color")
    }
    @Test func pararEDerrubarSoPeloNome() async throws {
        let c = try compose("exit 0", ["DOCKER_HOST": "ssh://root@fora", "COMPOSE_FILE": "/tmp/x.yml", "COMPOSE_PROJECT_NAME": "outro", "ACESSO_X": "inventada", "SSH_AUTH_SOCK": "/tmp/agente"])
        try await c.parar("loja"); #expect(anotado().args == ["compose", "-p", "loja", "stop"])
        try await c.derrubar("loja"); let n = anotado(); #expect(n.args == ["compose", "-p", "loja", "down"])
        #expect(n.resto[0].hasSuffix(vazia.path) && n.resto.contains("DOCKER_HOST=unix://\(casa.path)/.docker/run/docker.sock") && n.resto.contains("DOCKER_CONFIG=\(configuracao.path)"))
        #expect(!n.resto.contains { $0.contains("fora") || $0.contains("COMPOSE_FILE") || $0.contains("COMPOSE_PROJECT_NAME") || $0.contains("inventada") || $0.contains("SSH_AUTH_SOCK") })
        // Só aponta para o Compose do aplicativo conferido, e a pasta comum continua vazia.
        #expect(try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: configuracao.appending(path: "config.json"))) == ["cliPluginsExtraDirs": [app.path + "/Contents/Resources/cli-plugins"]])
        #expect(try FileManager.default.contentsOfDirectory(atPath: vazia.path).isEmpty)
    }
    /// Vale para tudo o que a Trupe pede ao Docker.
    @Test func nadaQueApagueOuMostreSenhas() async throws {
        let c = try compose(), d = try docker(), u = casa.appending(path: "compose.yml"); var todos: [[String]] = []
        for b in [false, true] { todos.append(try c.subir(u, visto: visto, projeto: "loja", construir: b).argumentos) }
        try await c.parar("loja"); todos.append(anotado().args); try await c.derrubar("loja"); todos.append(anotado().args)
        try await d.remover(id); todos.append(anotado().args); #expect(anotado().args == ["rm", id])
        let e = try d.entrar(id); todos.append(e.argumentos); #expect(e.argumentos == ["exec", "-it", id, "sh", "-c", "command -v bash >/dev/null 2>&1 && exec bash || exec sh"] && e.ambiente["DOCKER_CONFIG"] == vazia.path && e.ambiente["TERM"] != nil && e.pasta == vazia)
        for a in AcaoContainer.allCases { try await d.fazer(a, id); todos.append(anotado().args) }
        _ = await d.olhar(); todos.append(anotado().args); _ = try await d.registros(id); todos.append(anotado().args)
        #expect(todos.count == 11)
        for a in todos { #expect(Set(a).isDisjoint(with: ["-v", "--volumes", "-y", "--yes", "--rmi", "prune", "config", "inspect", "--force", "--remove-orphans", "-V", "--renew-anon-volumes"]) && (!a.contains("-f") || a.first == "compose"), "\(a)") }
    }
    @Test func nomeTortoNaoChegaAoDocker() async throws {
        let c = try compose(), u = casa.appending(path: "compose.yml")
        for n in ["", "--help", "-p", "_loja", "Loja", "loja x", "loja\n", "lo/ja", "$(id)", "lojá", "lo\u{200B}ja", "loja\u{301}", String(repeating: "a", count: 201)] {
            #expect(!ComposeMac.nomeValido(n), "\(n)")
            await #expect(throws: ErroDocker.projetoDesconhecido) { try await c.parar(n) }
            await #expect(throws: ErroDocker.projetoDesconhecido) { try await c.derrubar(n) }
            #expect(throws: ErroDocker.projetoDesconhecido) { try c.subir(u, visto: visto, projeto: n, construir: false) }
        }
        #expect(!FileManager.default.fileExists(atPath: nota.path))
        for n in ["loja", "loja-1_x", "9"] { #expect(ComposeMac.nomeValido(n)) }
        for x in ["--help", "abc", id + " x"] { await #expect(throws: ErroDocker.containerDesconhecido) { try await docker().remover(x) }; #expect(throws: ErroDocker.containerDesconhecido) { try docker().entrar(x) } }
        #expect(!FileManager.default.fileExists(atPath: nota.path))
    }
    /// O nome vem da etiqueta do container, que uma imagem de fora pode imitar.
    @Test func oNomeDoProjetoVemDaEtiqueta() async throws {
        func nome(_ etiquetas: String) async throws -> String? {
            guard case .ligado(let l) = await (try docker("echo '{\"ID\":\"\(id)\",\"Names\":\"a\",\"Labels\":\"\(etiquetas)\"}'")).olhar() else { return "desligado" }
            return l.first?.projeto
        }
        #expect(try await nome("com.docker.compose.project=loja,com.docker.compose.project.working_dir=/x") == "loja")
        // Uma pasta com um caractere invisível não passa pela outra, que tem o nome limpo.
        #expect(DockerMac.etiquetas("com.docker.compose.project.working_dir=/a/cli\u{200B}nica,com.docker.compose.service=db") == ["com.docker.compose.service": "db"] && DockerMac.etiquetas("com.docker.compose.project.working_dir=/a/clinica").count == 1)
        for t in ["", "a=1", "com.docker.compose.project=", "com.docker.compose.project=--help", "com.docker.compose.project=Loja X", "com.docker.compose.project=loja\\u202e", "a=1,com.docker.compose.project=clinica,com.docker.compose.project=loja"] { #expect(try await nome(t) == nil, "\(t)") }
    }
    @Test func semOCompose() async throws {
        let u = casa.appending(path: "compose.yml")
        for a in [nil, casa.appending(path: "nada.app")] {
            let c = ComposeMac(try docker(), configuracao: configuracao, aplicativo: a)
            #expect(throws: ErroDocker.semCompose) { try c.subir(u, visto: visto, projeto: "loja", construir: false) }
            await #expect(throws: ErroDocker.semCompose) { try await c.parar("loja") }
        }
        #expect(!FileManager.default.fileExists(atPath: nota.path))
        await #expect(throws: ErroDocker.naoParouTudo) { try await compose("exit 1").parar("loja") }
        await #expect(throws: ErroDocker.naoDerrubou) { try await compose("exit 1").derrubar("loja") }
        await #expect(throws: ErroDocker.naoRemoveu) { try await docker("exit 1").remover(id) }
        for e in [ErroDocker.naoRemoveu, .semCompose, .projetoDesconhecido, .naoParouTudo, .naoDerrubou, .composeMudou, .nomeDeOutro("/x")] { #expect(e.localizedDescription.count > 20) }
    }
    @Test func avisaQuandoOBancoNasceVazio() {
        func c(_ n: String, _ imagem: String) -> ContainerDocker { ContainerDocker(id: n, nome: "loja-\(n)-1", imagem: imagem, estado: .rodando, situacao: "", portas: [], servico: n) }
        func s(_ n: String, _ v: [String]) -> ServicoCompose { ServicoCompose(nome: n, imagem: nil, volumes: v, arquivo: "c.yml", linha: 1) }
        let l = [c("a", "postgres:16"), c("b", "mysql:8"), c("c", "mariadb"), c("d", "loja-app"), c("e", "mongo:7"), c("f", "postgres")]
        // Só o começo do banco (o roteiro de criação) não guarda dado nenhum, e um lugar só de dentro some junto.
        #expect(ComposeMac.semLugarParaOsDados(l, [s("a", ["dados:/var/lib/postgresql/data"]), s("b", ["./init.sql:/docker-entrypoint-initdb.d/init.sql"]), s("c", ["/var/lib/mysql"]), s("d", []), s("e", ["./dados:/data/db"])]) == ["b", "c", "f"])
    }
}
