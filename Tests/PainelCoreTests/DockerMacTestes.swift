import Foundation
import Testing
@testable import PainelCore

/// Nunca chama o Docker de verdade: um roteiro imita as respostas e anota como foi chamado.
@Suite(.timeLimit(.minutes(1))) struct DockerMacTestes {
    let casa: URL, vazia: URL
    let id = String(repeating: "ab12", count: 16)
    init() throws { casa = try pastaNova(); vazia = casa.appending(path: "vazia"); try FileManager.default.createDirectory(at: vazia, withIntermediateDirectories: true) }
    func docker(_ roteiro: String, ambiente: [String: String] = [:]) throws -> DockerMac {
        let u = casa.appending(path: "docker"), nota = casa.appending(path: "nota").path
        try "#!/bin/sh\n{ echo \"$@\"; pwd; /usr/bin/env; } > '\(nota)'\n\(roteiro)\n".write(to: u, atomically: true, encoding: .utf8); chmod(u.path, 0o755)
        return DockerMac(ambiente: ["HOME": casa.path].merging(ambiente) { $1 }, pasta: vazia, programa: u)
    }
    func nota() -> [String] { ((try? String(contentsOf: casa.appending(path: "nota"), encoding: .utf8)) ?? "").components(separatedBy: "\n") }

    @Test func listaOsContainers() async throws {
        let linha = #"{"Command":"\"run --senha inventada-1\"","ID":"\#(id)","Image":"postgres:16","Labels":"a=1,com.docker.compose.project.working_dir=/Users/x/a, b,com.docker.compose.service=banco,z=inventada-2","Names":"loja-banco-1","Ports":"0.0.0.0:5433-\u003e5432/tcp, [::]:5433-\u003e5432/tcp, 127.0.0.1:53-\u003e53/udp, 9000/tcp","State":"running","Status":"Up 3 hours (healthy)"}"#
        let d = try docker("cat <<'F'\nlixo\n\(linha)\n\(linha)\n{\"ID\":\"--help\",\"Names\":\"x\"}\n{\"ID\":\"\(String(repeating: "c", count: 64))\",\"Image\":\"sha256:\(String(repeating: "d", count: 64))\",\"State\":\"exited\",\"Status\":\"Exited (1) 2 days ago\"}\nF")
        let r = await d.olhar()
        #expect(r == .ligado([
            ContainerDocker(id: id, nome: "loja-banco-1", imagem: "postgres:16", estado: .rodando, situacao: "no ar há 3 horas", portas: ["5433:5432", "127.0.0.1:53:53/udp"], servico: "banco", pasta: "/Users/x/a, b"),
            ContainerDocker(id: String(repeating: "c", count: 64), nome: String(repeating: "c", count: 12), imagem: "sha256:dddddddddddd", estado: .parado, situacao: "parou há 2 dias, com erro 1", portas: []),
        ]))
        #expect(nota()[0] == "ps -a --no-trunc --format {{json .}}" && !"\(r)".contains("inventada"))
    }
    @Test func soODockerDesteMacENaPastaVazia() async throws {
        let d = try docker("exit 0", ambiente: ["DOCKER_HOST": "ssh://root@fora", "DOCKER_CONTEXT": "vps", "DOCKER_CONFIG": "/tmp/x", "PATH": "/tmp/projeto", "ACESSO_X": "inventada", "DYLD_INSERT_LIBRARIES": "/tmp/x"])
        #expect(await d.olhar() == .ligado([]))
        let n = nota()
        #expect(n[1].hasSuffix(vazia.path) && n.contains("DOCKER_HOST=unix://\(casa.path)/.docker/run/docker.sock") && n.contains("DOCKER_CONFIG=\(vazia.path)") && n.contains("PATH=/usr/bin:/bin:/usr/sbin:/sbin"))
        #expect(!n.contains { $0.contains("vps") || $0.contains("fora") || $0.contains("inventada") || $0.contains("DYLD_") || $0.contains("projeto") })
    }
    @Test func desligadoOuSemDockerNaoEErro() async throws {
        #expect(await (try docker("echo 'Cannot connect to the Docker daemon' >&2; exit 1")).olhar() == .desligado)
        #expect(await DockerMac(ambiente: [:], pasta: vazia, programa: casa.appending(path: "nada")).olhar() == .desligado)
        #expect(DockerMac.localizar(casa.path) == nil || DockerMac.localizar(casa.path)?.path.hasPrefix(casa.path) == false)
        let u = casa.appending(path: ".docker/bin/docker"); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data().write(to: u)
        #expect(DockerMac.localizar(casa.path) != u); chmod(u.path, 0o755); #expect(DockerMac.localizar(casa.path)?.path == u.path)
    }
    @Test func situacoesEmPortugues() {
        for (e, t, estado, frase) in [("running", "Up About an hour", ContainerDocker.Estado.rodando, "no ar há cerca de uma hora"), ("running", "Up 1 second (health: starting)", .rodando, "no ar há 1 segundo, ainda começando"), ("running", "Up 5 weeks (unhealthy)", .comProblema, "no ar há 5 semanas, mas não responde bem"),
                                      ("paused", "Up 2 hours (Paused)", .parado, "pausado"), ("restarting", "Restarting (2) 5 seconds ago", .reiniciando, "reiniciando, com erro 2"), ("exited", "Exited (0) 3 months ago", .parado, "parou há 3 meses"), ("exited", "Exited (143) 1 minute ago", .parado, "parou há 1 minuto"),
                                      ("exited", "Exited (137) Less than a second ago", .parado, "parou há menos de um segundo, encerrado à força"), ("created", "Created", .parado, "criado, ainda não foi ligado"), ("dead", "Dead", .comProblema, "parou e o Docker não conseguiu remover"), ("", "Up 4 days", .rodando, "no ar há 4 dias"), ("novo", "???", .parado, "parou")] {
            let r = DockerMac.situacao(e, t); #expect(r.0 == estado && r.1 == frase, "\(t)")
        }
    }

    // MARK: registros

    @Test func registrosDasDuasSaidasSemCoresNemSenhas() async throws {
        let d = try docker("printf 'um\\n'; printf '\\033[31merro\\033[0m \\033]0;titulo\\007fim\\n' >&2; printf 'SENHA=\\033[1minventada99\\033[0m\\r\\ndois\\n'; echo 'postgres://loja:inventada8@banco/x' >&2")
        #expect(try await d.registros(id) == "um\nerro fim\nSENHA=[escondido]\ndois\npostgres://loja:[escondido]@banco/x\n" && nota()[0] == "logs --tail 300 \(id)")
        await #expect(throws: ErroDocker.semRegistros) { _ = try await docker("echo inventada; exit 1").registros(id) }
    }
    @Test func registrosTemTeto() async throws {
        let teto = DockerMac.tetoDosRegistros
        let t = try await docker("/usr/bin/yes 'linha de registro' | /usr/bin/head -c 3000000; echo ultima").registros(id)
        #expect(t.utf8.count <= teto && t.utf8.count > teto / 2 && t.hasPrefix("linha de registro\n") && t.hasSuffix("ultima\n"))
        // Sem fim: para sozinho no limite de leitura.
        let sem = try await docker("exec /usr/bin/yes x").registros(id); #expect(sem.utf8.count <= teto && sem.hasPrefix("x\n"))
    }
    @Test func cortesNaoDeixamMeiaSenha() {
        #expect(DockerMac.limpar(Data("tada99\nok\n".utf8), cortado: true) == "ok\n" && DockerMac.limpar(Data("tada99 ok".utf8), cortado: true) == "ok" && DockerMac.limpar(Data("tada99".utf8), cortado: true).isEmpty)
        #expect(DockerMac.limpar(Data("MIIinventada\nabc\n-----END RSA PRIVATE KEY-----\nok".utf8), cortado: false) == "[escondido]\nok")
        #expect(DockerMac.limpar(Data("ok\n-----BEGIN PRIVATE KEY-----\nMIIinventada\n-----END PRIVATE KEY-----\nfim".utf8), cortado: false) == "ok\n[escondido]\nfim")
        #expect(DockerMac.semCores("a\u{202E}b\u{1B}]52;c;xyz\nc\u{1B}[2J\u{9B}31md\u{0}\te\u{1B}") == "ab\ncd\te" && DockerMac.semCores("a\rb\r\nc") == "a\nb\nc")
        #expect(DockerMac.semCores("e" + String(repeating: "\u{301}", count: 5000)).unicodeScalars.count == 1 + LimiteAcentos.maximo && DockerMac.semCores("família 👨‍👩‍👧 ação") == "família 👨‍👩‍👧 ação")
        #expect(DockerMac.limpar(Data([0xFF, 0x41]), cortado: false) == "\u{FFFD}A")
    }

    @Test func registrosFeitosParaTravar() {
        for t in ["senha ", "senha=", "a", "x://", "-----BEGIN ", "-----END ", "curl -u ", "eyJaaaaaaaaa.", "token|", "\u{1B}[", "\u{1B}]", "\u{301}", "-----BEGIN PRIVATE KEY-----\n"] {
            let d = Data(String(repeating: t, count: 128 * 1024 / t.utf8.count).utf8)
            #expect(ContinuousClock().measure { _ = DockerMac.limpar(d, cortado: false) } < .seconds(5), "\(t)")
        }
    }

    // MARK: ações

    @Test func soIdConferidoChegaAoDocker() async throws {
        let d = try docker("exit 0")
        for a in AcaoContainer.allCases { try await d.fazer(a, id); #expect(nota()[0] == "\(a.rawValue) \(id)") }
        try? FileManager.default.removeItem(at: casa.appending(path: "nota"))
        for x in ["", "--help", "-f", "loja", "abc", id + " x", id + "\n", id.uppercased(), id + "a", "$(id)", "../../etc", "ａｂ12ab12ab12"] {
            await #expect(throws: ErroDocker.containerDesconhecido) { try await d.fazer(.parar, x) }
            await #expect(throws: ErroDocker.containerDesconhecido) { _ = try await d.registros(x) }
        }
        #expect(!FileManager.default.fileExists(atPath: casa.appending(path: "nota").path))
        await #expect(throws: ErroDocker.semDocker) { try await DockerMac(ambiente: [:], pasta: vazia, programa: casa.appending(path: "nada")).fazer(.ligar, id) }
        await #expect(throws: ErroDocker.naoFez(.ligar)) { try await docker("echo inventada >&2; exit 1").fazer(.ligar, id) }
    }

    // MARK: processo

    @Test func prazoECancelamentoEncerramTudo() async throws {
        func rodar(_ t: String, _ limite: Duration = .milliseconds(400), teto: Int = 1000) async throws -> ProcessoCurto.Saida { try await ProcessoCurto.rodar(URL(filePath: "/bin/sh"), ["-c", t], ambiente: [:], pasta: vazia, limite: limite, teto: teto) }
        let c = ContinuousClock(), antes = c.now
        await #expect(throws: ErroProcesso.demorou) { _ = try await rodar("sleep 20") }
        // Quem fica para trás segurando a saída também não prende a leitura.
        await #expect(throws: ErroProcesso.demorou) { _ = try await rodar("sleep 20 & echo oi") }
        await #expect(throws: ErroProcesso.demorou) { _ = try await rodar("exec >&-; sleep 20") }
        #expect(try await rodar("/usr/bin/yes", .seconds(10)).passou)
        #expect(try await rodar("cat; exit 3", .seconds(10)).codigo == 3)
        let t = Task { try await rodar("sleep 20", .seconds(20)) }
        try await Task.sleep(for: .milliseconds(200)); t.cancel()
        await #expect(throws: CancellationError.self) { _ = try await t.value }
        #expect(c.now - antes < .seconds(15))
    }
    /// Um projeto baixado pode trazer um aplicativo com o nome e o identificador do Docker.
    @Test func soAbreODockerDeVerdade() throws {
        let p = try ProjetoDeTeste(), falso = p.pasta.appending(path: "Docker.app/Contents")
        try FileManager.default.createDirectory(at: falso.appending(path: "MacOS"), withIntermediateDirectories: true)
        try Data(#"<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.docker.docker</string><key>CFBundleExecutable</key><string>x</string></dict></plist>"#.utf8).write(to: falso.appending(path: "Info.plist"))
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: falso.appending(path: "MacOS/x").path)
        #expect(DockerMac.aplicativo(em: [p.pasta.appending(path: "Docker.app").path, p.pasta.appending(path: "nada.app").path, "/System/Applications/Calculator.app"]) == nil)
        if FileManager.default.fileExists(atPath: "/Applications/Docker.app") { let c = ContinuousClock(); var u: URL?; #expect(c.measure { u = DockerMac.aplicativo() } < .seconds(5)); #expect(u != nil) }
    }
}
