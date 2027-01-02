import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import PainelCore

/// Só `/bin/zsh -f` e `/bin/sh`, com a pasta pessoal numa temporária: o shell da conta e os arquivos dela ficam de fora.
@Suite(.timeLimit(.minutes(1))) struct PseudoterminalTestes {
    /// Guarda o que o terminal mandou, na ordem em que chegou.
    final class Tela: Sendable {
        private let bytes = Mutex<[UInt8]>([]), fins = Mutex<[Int32]>([])
        /// A saída já inteira na hora do aviso de fim.
        private let noFim = Mutex(0)
        func receber(_ b: [UInt8]) { bytes.withLock { $0 += b } }
        func terminar(_ c: Int32) { noFim.withLock { $0 = tudo.count }; fins.withLock { $0.append(c) } }
        var tudo: [UInt8] { bytes.withLock { $0 } }
        var texto: String { String(decoding: tudo, as: UTF8.self) }
        var codigos: [Int32] { fins.withLock { $0 } }
        var chegouNoFim: Int { noFim.withLock { $0 } }
        func mostra(_ t: String) async -> Bool { await ate { self.texto.contains(t) } }
        func terminou() async -> Bool { await ate { !self.codigos.isEmpty } }
    }
    let casa: URL
    init() throws { casa = try pastaNova() }

    static func ate(_ certo: @Sendable () -> Bool) async -> Bool {
        for _ in 0..<1000 { if certo() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
        return false
    }
    func abrir(_ shell: String, _ args: [String], ambiente: [String: String]? = nil) throws -> (Pseudoterminal, Tela) {
        let t = Tela()
        let p = try Pseudoterminal(shell: shell, argumentos: args, ambiente: ambiente ?? ["HOME": casa.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TERM": "xterm-256color", "PS1": "> "],
                                   pasta: casa, colunas: 80, linhas: 24, aoReceber: t.receber, aoTerminar: t.terminar)
        return (p, t)
    }
    func zsh() throws -> (Pseudoterminal, Tela) { try abrir("/bin/zsh", ["-f"]) }
    func sh(_ roteiro: String, ambiente: [String: String]? = nil) throws -> (Pseudoterminal, Tela) { try abrir("/bin/sh", ["-c", roteiro], ambiente: ambiente) }
    /// Só olha: recolher aqui esconderia um zumbi deixado pelo código.
    static func recolhido(_ p: pid_t) -> Bool { var i = siginfo_t(); return waitid(P_PID, id_t(p), &i, WEXITED | WNOWAIT | WNOHANG) == -1 && errno == ECHILD }

    @Test func eUmTerminalDeVerdade() async throws {
        let (p, t) = try sh("tty; ps -o tty= -p $$; echo oi > /dev/tty && echo controla; pwd; stty size; stty -a")
        #expect(await t.terminou())
        let l = t.texto.components(separatedBy: "\r\n")
        #expect(l[0].hasPrefix("/dev/ttys") && l[1].trimmingCharacters(in: .whitespaces) == l[0].dropFirst(5))
        #expect(Array(l[2...3]) == ["oi", "controla"] && l[4].hasSuffix(casa.path) && l[5] == "24 80")
        #expect(t.texto.contains(" iutf8"))
        await p.encerrar()
    }

    /// Aberto na thread principal, como na tela: a leitura não pode herdar o `@MainActor`.
    @MainActor @Test func controlCVoltaAoShell() async throws {
        let (p, t) = try zsh()
        p.escrever("echo pron$((1+1))to\n".utf8)
        #expect(await t.mostra("pron2to"))
        #expect(await Self.ate { p.naFrente == nil })
        p.escrever("sleep 300\n".utf8)
        #expect(await Self.ate { p.naFrente == "sleep" })
        p.escrever([3])
        #expect(await Self.ate { p.naFrente == nil })
        p.escrever("echo vol$((1+1))tei\n".utf8)
        #expect(await t.mostra("vol2tei"))
        #expect(t.codigos.isEmpty)
        await p.encerrar()
        #expect(p.naFrente == nil)
    }

    /// Quem deu o número ao grupo já terminou, mas o resto continua na frente.
    /// Programas que acabam no instante da pergunta. Perguntar o nome duas vezes já derrubou o app.
    @Test func programaAcabaDuranteAPergunta() async throws {
        let (p, t) = try zsh(); p.escrever("echo pron$((1+1))to\n".utf8); #expect(await t.mostra("pron2to"))
        p.escrever("while true; do /usr/bin/true; done\n".utf8)
        var vistos = 0; let fim = ContinuousClock.now + .seconds(4); while ContinuousClock.now < fim { for _ in 0..<200 where p.naFrente != nil { vistos += 1 }; await Task.yield() }
        #expect(vistos > 0); await p.encerrar()
    }
    @Test func naFrenteNumaSequenciaDeProgramas() async throws {
        let (p, _) = try zsh()
        p.escrever("true | sleep 300\n".utf8)
        #expect(await Self.ate { p.naFrente == "sleep" })
        await p.encerrar()
    }
    @Test func oClaudeNaoApareceComoVersao() {
        #expect(Pseudoterminal.nome("2.1.311", caminho: "/Users/eu/.local/share/claude/versions/2.1.311") == "claude")
        #expect(Pseudoterminal.nome("vim", caminho: "/usr/bin/vim") == "vim" && Pseudoterminal.nome("node", caminho: "") == "node")
    }

    @Test func redimensiona() async throws {
        let (p, t) = try sh("trap 'stty size; exit' WINCH; echo pronto; while :; do sleep 0.05; done")
        #expect(await t.mostra("pronto"))
        p.redimensionar(colunas: 132, linhas: 50)
        #expect(await t.mostra("50 132"))
        // Uma tela ainda sem tamanho não derruba nada.
        p.redimensionar(colunas: 0, linhas: -1)
        await p.encerrar()
        p.redimensionar(colunas: 80, linhas: 24)
    }

    @Test func naoHerdaNadaDoApp() async throws {
        let cano = Pipe(), le = cano.fileHandleForReading.fileDescriptor, escreve = cano.fileHandleForWriting.fileDescriptor
        for d in [le, escreve] { #expect(fcntl(d, F_SETFD, 0) == 0) }
        let (p, t) = try sh("[ -e /dev/fd/\(le) ] || [ -e /dev/fd/\(escreve) ] && echo herdou || echo limpo; sleep 300")
        #expect(await t.mostra("limpo"))
        // Com o terminal ainda aberto, quem lê o cano vê o fim assim que o app fecha a outra ponta.
        try cano.fileHandleForWriting.close()
        #expect(fcntl(le, F_SETFL, O_NONBLOCK) == 0)
        var b: UInt8 = 0
        #expect(read(le, &b, 1) == 0 && t.codigos.isEmpty)
        await p.encerrar()
    }

    @Test func ambienteSemSenhas() async throws {
        let v = AmbienteClaude.terminal(casa: casa, usuario: "eu")
        #expect(v["TERM"] == "xterm-256color" && v["COLORTERM"] == "truecolor" && v["TERM_PROGRAM"] == "Trupe" && v["HOME"] == casa.path)
        #expect(v["LANG"]?.hasSuffix("UTF-8") == true && v["SSH_AUTH_SOCK"] == ProcessInfo.processInfo.environment["SSH_AUTH_SOCK"])
        #expect(FileManager.default.isExecutableFile(atPath: v["SHELL"] ?? ""))
        let (p, t) = try sh("env", ambiente: v)
        #expect(await t.terminou())
        let nomes = Set(t.texto.split(separator: "\r\n").compactMap { $0.split(separator: "=").first.map(String.init) })
        // O sh acrescenta só as dele; do ambiente do app, nada passa.
        #expect(nomes.isSuperset(of: v.keys) && nomes.subtracting(v.keys).isSubset(of: ["PWD", "OLDPWD", "SHLVL", "_"]))
        #expect(!nomes.contains { $0.hasPrefix(NomeAcesso.prefixo) })
        await p.encerrar()
    }

    @Test func saidaGrandeChegaInteiraEEmOrdem() async throws {
        // Sem a troca de "\n" por "\r\n": com a fila cheia, o próprio macOS às vezes repete o "\r" (visto também com o pty do Python).
        let (p, t) = try sh("stty -onlcr; seq 1 500000")
        #expect(await t.terminou())
        let certo = Array((1...500_000).map { "\($0)\n" }.joined().utf8)
        #expect(t.tudo == certo && t.chegouNoFim == certo.count && t.codigos == [0])
        await p.encerrar()
    }

    @Test func colagemGrandeParaQuemNaoLe() async throws {
        let (p, t) = try sh("stty raw -echo; echo pronto; sleep 300")
        #expect(await t.mostra("pronto"))
        let colagem = [UInt8](repeating: 97, count: 8_000_000)
        let tempo = ContinuousClock().measure { p.escrever(colagem); p.redimensionar(colunas: 90, linhas: 30); _ = p.naFrente }
        #expect(tempo < .seconds(1))
        await p.encerrar()
        #expect(t.codigos.count == 1 && Pseudoterminal.naSessao(p.shell).isEmpty)
    }
    @Test func colagemGrandeChegaInteira() async throws {
        let colagem = Data((0..<8_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 / 7) })
        let (p, t) = try sh("stty raw -echo; echo pronto; sleep 0.3; head -c \(colagem.count) | shasum -a 256")
        #expect(await t.mostra("pronto"))
        p.escrever(colagem.prefix(6_000_000)); p.escrever(colagem.dropFirst(6_000_000))
        #expect(await t.terminou())
        #expect(t.texto.contains(SHA256.hash(data: colagem).map { String(format: "%02x", $0) }.joined()))
        await p.encerrar()
    }

    /// O programa pede a identificação do terminal sem parar e nunca lê a resposta.
    @Test func respostasQueNinguemLeTemTeto() async throws {
        let guardado = Mutex<Pseudoterminal?>(nil), lidos = Mutex(0), fins = Mutex<[Int32]>([]), maior = Mutex(0)
        let respostas = Data(String(repeating: "\u{1B}[?65;4;1;2;6;21;22;17;28c", count: 4096).utf8)
        let p = try Pseudoterminal(shell: "/bin/sh", argumentos: ["-c", "stty raw -echo; exec yes \"$(printf '\\033[c')\""], ambiente: ["PATH": "/usr/bin:/bin"], pasta: casa, colunas: 80, linhas: 24,
                                   aoReceber: { b in
            lidos.withLock { $0 += b.count }
            guard let p = guardado.withLock({ $0 }) else { return }
            p.escrever(respostas.prefix(b.count / 4 * 26))
            maior.withLock { $0 = max($0, p.naEspera) }
        }, aoTerminar: { c in fins.withLock { $0.append(c) } })
        guardado.withLock { $0 = p }
        let teto = Pseudoterminal.maximoPendente
        #expect(await Self.ate { maior.withLock { $0 } > teto - 1_000_000 })
        // Cheio, o terminal continua mostrando o que o programa escreve.
        let antes = lidos.withLock { $0 }
        #expect(await Self.ate { lidos.withLock { $0 } > antes + 5_000_000 })
        #expect(maior.withLock { $0 } <= teto && p.naFrente == nil && fins.withLock { $0.isEmpty })
        await p.encerrar()
        #expect(p.naEspera == 0 && fins.withLock { $0.count } == 1 && Pseudoterminal.naSessao(p.shell).isEmpty && Self.recolhido(p.shell))
        guardado.withLock { $0 = nil }
    }
    @Test func blocoQueNaoCabeNaoEntraPelaMetade() async throws {
        let (p, t) = try sh("stty raw -echo; echo pronto; sleep 300")
        #expect(await t.mostra("pronto"))
        let mega = 1_048_576, meio = [UInt8](repeating: 97, count: 20 * mega)
        p.escrever(meio)
        // O terminal guarda perto de 1 KB; o resto fica na espera.
        #expect(await Self.ate { p.naEspera < 20 * mega })
        let espera = p.naEspera
        #expect(espera > 20 * mega - 65_536)
        p.escrever(meio)
        #expect(p.naEspera == espera)
        // O que cabe continua entrando.
        p.escrever(meio.prefix(10 * mega))
        #expect(p.naEspera == espera + 10 * mega && t.codigos.isEmpty)
        await p.encerrar()
        #expect(p.naEspera == 0 && Self.recolhido(p.shell))
    }

    @Test func encerrarNaoDeixaNada() async throws {
        let (p, t) = try zsh(), (outro, telaDoOutro) = try zsh()
        p.escrever("sleep 300 &!\n(trap '' HUP TERM; while :; do sleep 0.2; done) &\nsh -c \"trap '' HUP TERM INT; echo tei$((1+1))moso; while :; do sleep 0.2; done\"\n".utf8)
        #expect(await t.mostra("tei2moso"))
        // O shell, o esquecido em segundo plano e os dois que ignoram o aviso.
        #expect(Pseudoterminal.naSessao(p.shell).count >= 4)
        async let um: Void = p.encerrar(), dois: Void = p.encerrar()
        _ = await (um, dois)
        #expect(Pseudoterminal.naSessao(p.shell).isEmpty && Self.recolhido(p.shell))
        #expect(t.codigos.count == 1)
        await p.encerrar()
        p.escrever("nada\n".utf8)
        // O terminal do lado continua como estava.
        outro.escrever("echo vi$((1+1))vo\n".utf8)
        #expect(await telaDoOutro.mostra("vi2vo"))
        await outro.encerrar()
        #expect(Self.recolhido(outro.shell))
    }

    @Test func avisaOCodigoDeSaida() async throws {
        let (p, t) = try zsh()
        p.escrever("sleep 300 &!\nexit 3\n".utf8)
        #expect(await t.terminou())
        #expect(t.codigos == [3] && t.chegouNoFim == t.tudo.count)
        // Quem ficou em segundo plano só sai com o terminal; até lá, o número do shell continua reservado.
        #expect(Pseudoterminal.naSessao(p.shell).count == 1 && !Self.recolhido(p.shell))
        await p.encerrar()
        #expect(t.codigos == [3] && Pseudoterminal.naSessao(p.shell).isEmpty && Self.recolhido(p.shell))
    }
    @Test func avisaQuandoOShellEMorto() async throws {
        let (p, t) = try sh("kill -9 $$")
        #expect(await t.terminou())
        #expect(t.codigos == [128 + SIGKILL])
        await p.encerrar()
    }

    /// Sem `encerrar()`, o terminal esquecido também não deixa nada rodando.
    @Test func esquecidoSeFechaSozinho() async throws {
        let pid = try { let (p, _) = try sh("sleep 300"); return p.shell }()
        #expect(await Self.ate { Self.recolhido(pid) && Pseudoterminal.naSessao(pid).isEmpty })
    }
    @Test func pastaQueNaoExisteViraErro() {
        #expect(throws: POSIXError.self) { try Pseudoterminal(shell: "/bin/sh", ambiente: [:], pasta: casa.appending(path: "nada"), colunas: 80, linhas: 24, aoReceber: { _ in }, aoTerminar: { _ in }) }
    }
}
