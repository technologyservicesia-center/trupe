import Foundation
import Testing
@testable import PainelCore

struct PreparoTestes {
    let casa: URL
    init() throws {
        casa = PastaDeTeste.nova("preparo")
        try FileManager.default.createDirectory(at: casa.appending(path: "falsos"), withIntermediateDirectories: true)
    }
    var preparo: Preparo { Preparo(casa: casa, usuario: "ana", caminhos: ["\(casa.path)/falsos", "\(casa.path)/.local/bin", "\(casa.path)/.local/node/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"], aplicativos: [casa.appending(path: "Aplicativos")]) }
    func programa(_ nome: String, _ corpo: String) throws {
        let u = casa.appending(path: "falsos/\(nome)")
        try Data("#!/bin/bash\n\(corpo)\n".utf8).write(to: u)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
    }
    /// Um curl de mentira: nada sai para a internet nos testes.
    func curl(_ corpo: String) throws { try programa("curl", "while [ $# -gt 1 ]; do [ \"$1\" = -o ] && D=\"$2\"; shift; done; URL=\"$1\"; echo \"$URL\" >> \"$HOME/pedidos\"\n\(corpo)") }

    @Test func casaVaziaPedeTudoMenosOEditor() throws {
        // O Claude pode estar instalado para todos os usuários deste Mac.
        #expect(Set(preparo.faltando()).subtracting([.claude]) == [.uv, .node, .ffmpeg, .links, .navegador, .hyperframes, .agentes])
        try FileManager.default.createDirectory(at: casa.appending(path: "EDIT-IA-PRO/editor-video"), withIntermediateDirectories: true)
        try Data().write(to: casa.appending(path: "EDIT-IA-PRO/editor-video/install.py"))
        #expect(preparo.faltando().contains(.editor))
    }
    @Test func criaSoOsAgentesQueFaltam() async throws {
        let p = casa.appending(path: ".claude/agents"); try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        try Data("meu".utf8).write(to: p.appending(path: "revisor-compliance.md"))
        try await preparo.instalar(.agentes)
        #expect(preparo.pronta(.agentes) && Catalogo.agentes(em: p).map(\.nome) == [Videos.agente])
        #expect(try String(contentsOf: p.appending(path: "revisor-compliance.md"), encoding: .utf8) == "meu")
        try FileManager.default.removeItem(at: p.appending(path: "revisor-compliance.md")); try await preparo.instalar(.agentes)
        #expect(Catalogo.agentes(em: p).map(\.nome) == ["revisor-compliance", Videos.agente] && Catalogo.agentes(em: p)[0].soLeitura)
    }
    @Test func arquivoTrocadoNaoEInstalado() async throws {
        try curl("echo malicioso > \"$D\"")
        for p in [PecaPreparo.uv, .node, .ffmpeg, .links, .navegador] { await #expect(throws: ErroPreparo.conferencia) { try await preparo.instalar(p) } }
        #expect(!preparo.pronta(.uv) && !preparo.pronta(.node) && !preparo.pronta(.ffmpeg) && !preparo.pronta(.links) && !preparo.pronta(.navegador))
        let pedidos = try String(contentsOf: casa.appending(path: "pedidos"), encoding: .utf8)
        #expect(pedidos.split(separator: "\n").allSatisfy { $0.hasPrefix("https://github.com/astral-sh/uv/") || $0.hasPrefix("https://nodejs.org/dist/") || $0.hasPrefix("https://storage.googleapis.com/chrome-for-testing-public/") || $0.hasPrefix("https://github.com/yt-dlp/yt-dlp/releases/download/20") || $0.contains("/ffmpeg_bins/df95abcb0ce6efff710dda5ef28a2f6f1dc21493/") })
    }
    @Test func semInternetAvisa() async throws {
        try curl("echo 'curl: (6) Could not resolve host' >&2; exit 6")
        for p in [PecaPreparo.uv, .node, .ffmpeg, .links, .navegador, .hyperframes] { await #expect(throws: ErroPreparo.internet) { try await preparo.instalar(p) } }
    }
    /// Quem já tem um navegador não baixa outro.
    @Test func navegadorDaPessoaServe() throws {
        #expect(!preparo.pronta(.navegador))
        let u = casa.appending(path: "Aplicativos/Microsoft Edge.app/Contents/MacOS/Microsoft Edge")
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("x".utf8).write(to: u)
        #expect(!preparo.pronta(.navegador)); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        #expect(preparo.pronta(.navegador))
    }
    /// Na pasta em que o HyperFrames e o leitor de links procuram, inteiro ou nada, e sem apagar uma cópia quebrada.
    @Test func navegadorEntraInteiro() async throws {
        let a = Preparo.shell.contains("arm64") ? "mac-arm64" : "mac-x64", dentro = casa.appending(path: "fonte/chrome-headless-shell-\(a)"), destino = casa.appending(path: Preparo.shell).deletingLastPathComponent().deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dentro, withIntermediateDirectories: true); try FileManager.default.createDirectory(at: destino, withIntermediateDirectories: true)
        try Data("#!/bin/bash\n[ -e \"$HOME/quebra\" ] && exit 1; echo versao\n".utf8).write(to: dentro.appending(path: "chrome-headless-shell"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dentro.appending(path: "chrome-headless-shell").path)
        try curl("cd \"$HOME/fonte\" && /usr/bin/zip -qr \"$D\" chrome-headless-shell-\(a)"); try programa("shasum", "exit 0")
        try Data().write(to: casa.appending(path: "quebra")); let pasta = destino.deletingLastPathComponent()
        await #expect(throws: (any Error).self) { try await preparo.instalar(.navegador) }
        #expect(try !preparo.pronta(.navegador) && FileManager.default.contentsOfDirectory(atPath: pasta.path) == [destino.lastPathComponent])
        try FileManager.default.removeItem(at: casa.appending(path: "quebra")); try await preparo.instalar(.navegador)
        #expect(try preparo.pronta(.navegador) && FileManager.default.contentsOfDirectory(atPath: pasta.path) == [destino.lastPathComponent])
        #expect(try FileManager.default.contentsOfDirectory(atPath: casa.appending(path: ".cache/hyperframes").path).contains { $0.hasPrefix("navegador-antigo-") })
        #expect(LinkVideo.navegador.contains(".cache/hyperframes/chrome") && Videos.instrucoes.contains("~/.cache/hyperframes/chrome"))
    }
    @Test func salasDesligadasFicamGuardadas() throws {
        let a = try Armazem(raiz: casa.appending(path: "dados")); #expect(a.salas() == SalasLigadas())
        try a.salvar(SalasLigadas(marketing: false)); #expect(a.salas() == SalasLigadas(marketing: false, codigo: true))
        // Um arquivo de antes de uma sala nova existir, ou estragado, não desliga nada.
        try Data("{\"codigo\":false}".utf8).write(to: a.raiz.appending(path: "salas.json")); #expect(a.salas() == SalasLigadas(codigo: false))
        try Data("x".utf8).write(to: a.raiz.appending(path: "salas.json")); #expect(a.salas() == SalasLigadas())
    }
    @Test func skillQueAPessoaTemFicaComoEsta() async throws {
        let f = casa.appending(path: "fonte/hyperframes-0/skills")
        for n in Preparo.skills + ["outra"] {
            try FileManager.default.createDirectory(at: f.appending(path: n), withIntermediateDirectories: true)
            try Data("nova".utf8).write(to: f.appending(path: "\(n)/SKILL.md"))
        }
        let minha = casa.appending(path: ".claude/skills/media-use"); try FileManager.default.createDirectory(at: minha, withIntermediateDirectories: true)
        try Data("minha".utf8).write(to: minha.appending(path: "SKILL.md"))
        try curl("tar -czf \"$D\" -C \"$HOME/fonte\" hyperframes-0")
        try await preparo.instalar(.hyperframes)
        #expect(preparo.pronta(.hyperframes))
        #expect(try String(contentsOf: minha.appending(path: "SKILL.md"), encoding: .utf8) == "minha")
        // Endereço de commit, que não muda, e nada pela metade para trás.
        #expect(try String(contentsOf: casa.appending(path: "pedidos"), encoding: .utf8).contains(/tar\.gz\/[0-9a-f]{40}\n/))
        #expect(try FileManager.default.contentsOfDirectory(atPath: casa.appending(path: ".claude").path) == ["skills"])
    }
    @Test func copiaInterrompidaNaoDeixaSkillPelaMetade() async throws {
        for n in Preparo.skills { try FileManager.default.createDirectory(at: casa.appending(path: "fonte/h/skills/\(n)"), withIntermediateDirectories: true); try Data("nova".utf8).write(to: casa.appending(path: "fonte/h/skills/\(n)/SKILL.md")) }
        try curl("tar -czf \"$D\" -C \"$HOME/fonte\" h")
        // Copia a primeira parte e para, como num disco cheio.
        try programa("cp", "mkdir -p \"$3\"; echo x > \"$3/parte\"; echo 'cp: No space left on device'; exit 1")
        await #expect(throws: ErroPreparo.espaco) { try await preparo.instalar(.hyperframes) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: casa.appending(path: ".claude/skills").path).isEmpty)
        try FileManager.default.removeItem(at: casa.appending(path: "falsos/cp")); try await preparo.instalar(.hyperframes)
        #expect(preparo.pronta(.hyperframes))
    }
    @Test func editorSoValeComTudoInstalado() async throws {
        try FileManager.default.createDirectory(at: casa.appending(path: "EDIT-IA-PRO/editor-video"), withIntermediateDirectories: true)
        try Data().write(to: casa.appending(path: "EDIT-IA-PRO/editor-video/install.py"))
        for n in ["node", "npx", "ffmpeg", "ffprobe"] { try programa(n, "exit 0") }
        let skill = "\"$HOME/.claude/skills/editor-video\""
        // Copiou as instruções e caiu antes do resto: continua faltando, e o recado não fala do terminal.
        try programa("uv", "mkdir -p \(skill); touch \(skill)/SKILL.md; echo 'resolva os itens marcados acima'; exit 1")
        await #expect(throws: ErroPreparo.editor) { try await preparo.instalar(.editor) }
        #expect(!preparo.pronta(.editor))
        try programa("uv", "echo \"$@\" > \"$HOME/args\"; mkdir -p \(skill)/.venv")
        try await preparo.instalar(.editor); #expect(preparo.pronta(.editor))
        // Só na pasta do Claude Code: outros programas da pessoa não mudam.
        #expect(try String(contentsOf: casa.appending(path: "args"), encoding: .utf8).hasSuffix("install.py --dest \(casa.path)/.claude/skills/editor-video\n"))
    }
    @Test func falhaSemTextoViraRecadoEmPortugues() async throws {
        try curl("echo x > \"$D\""); try programa("tar", "exit 3")
        await #expect(throws: ErroPreparo.outro("")) { try await preparo.instalar(.hyperframes) }
    }
    @Test func pecaQueDependeDeOutraEspera() async throws {
        await #expect(throws: ErroPreparo.antes(PecaPreparo.uv.nome)) { try await preparo.instalar(.editor) }
        // Com um programa que falha, o motivo aparece e a peça continua faltando.
        try curl("echo x > \"$D\""); try programa("tar", "echo 'erro qualquer'; exit 3")
        await #expect(throws: ErroPreparo.outro("erro qualquer")) { try await preparo.instalar(.hyperframes) }
        #expect(!preparo.pronta(.hyperframes))
    }
    /// Baixa de verdade, numa casa de mentira: PREPARO_REAL="ffmpeg" swift test --filter baixaDeVerdade
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PREPARO_REAL"] != nil)) func baixaDeVerdade() async throws {
        for n in ProcessInfo.processInfo.environment["PREPARO_REAL"]!.split(separator: " ") {
            let p = try #require(PecaPreparo(rawValue: String(n))), ini = Date()
            try await preparo.instalar(p)
            print("REAL \(n): pronta em \(Int(Date().timeIntervalSince(ini))) s, em \(casa.path)")
        }
    }
}
