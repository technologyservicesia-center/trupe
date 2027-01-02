import Foundation
import Synchronization

/// Um shell num terminal de verdade: ⌃C, cores e programas de tela cheia funcionam como no Terminal do macOS.
/// Quem abre sempre chama `encerrar()`, mesmo se o shell já saiu sozinho: é ele que fecha o que sobrou.
///
/// Os dois avisos chegam fora da thread principal, um por vez e em ordem. `aoReceber` segura a leitura enquanto
/// não volta: um programa que escreve sem parar espera pela tela, em vez de encher a memória.
public final class Pseudoterminal: Sendable {
    private struct Estado {
        /// O lado do app no terminal. Fica -1 depois de fechado.
        var mestre: Int32
        var leitura: (any DispatchSourceRead)?, escrita: (any DispatchSourceWrite)?
        var pendente = Data()
        var aoTerminar: (@Sendable (Int32) -> Void)?
        var encerramento: Task<Void, Never>?
    }
    /// Um programa pode pedir respostas ao terminal sem parar e nunca ler nenhuma: sem teto, elas tomariam a memória toda.
    static let maximoPendente = 32 * 1_048_576
    private let estado: Mutex<Estado>
    private let fila = DispatchQueue(label: "painel.terminal")
    private let fontes = DispatchGroup()
    /// Também é o número da sessão: tudo o que roda neste terminal responde por ele.
    let shell: pid_t
    private let aoReceber: @Sendable ([UInt8]) -> Void

    /// Sem dizer o shell, vale o `SHELL` do ambiente. `aoTerminar` recebe o código de saída, ou 128 mais o sinal
    /// quando o shell foi morto; chega uma vez só, depois do último pedaço da saída, também ao encerrar por aqui.
    public init(shell: String? = nil, argumentos: [String] = ["-l"], ambiente: [String: String], pasta: URL, colunas: Int, linhas: Int,
                aoReceber: @escaping @Sendable ([UInt8]) -> Void, aoTerminar: @escaping @Sendable (Int32) -> Void) throws {
        let (pid, mestre) = try Self.abrir([shell ?? ambiente["SHELL"] ?? "/bin/zsh"] + argumentos, ambiente, pasta, Self.tamanho(colunas, linhas))
        self.shell = pid; self.aoReceber = aoReceber
        estado = Mutex(Estado(mestre: mestre, aoTerminar: aoTerminar))
        let l = DispatchSource.makeReadSource(fileDescriptor: mestre, queue: fila)
        l.setEventHandler { [weak self] in self?.ler() }
        estado.withLock { $0.leitura = l }
        ligar(l)
    }

    deinit {
        guard estado.withLock({ $0.encerramento == nil }) else { return }
        soltar()
        Task.detached { [shell] in _ = await Self.limpar(shell) }
    }

    /// Volta na hora: o que o programa ainda não leu espera, até 32 MB. O bloco que não cabe é descartado inteiro.
    public func escrever(_ bytes: some Sequence<UInt8>) {
        let d = Data(bytes)
        let parada = estado.withLock { e in
            guard e.mestre >= 0, e.pendente.count + d.count <= Self.maximoPendente else { return false }
            defer { e.pendente.append(d) }
            return e.pendente.isEmpty
        }
        // Com algo já esperando, o envio está em andamento e leva este bloco junto.
        if parada { fila.async { [self] in despejar() } }
    }
    var naEspera: Int { estado.withLock { $0.pendente.count } }

    public func redimensionar(colunas: Int, linhas: Int) {
        var t = Self.tamanho(colunas, linhas)
        estado.withLock { if $0.mestre >= 0 { _ = ioctl($0.mestre, TIOCSWINSZ, &t) } }
    }

    /// O programa que está usando o terminal, ou nulo quando é o próprio shell, à espera de um comando.
    public var naFrente: String? {
        let grupo = estado.withLock { $0.mestre >= 0 ? tcgetpgrp($0.mestre) : -1 }
        guard grupo > 0, grupo != shell else { return nil }
        // Em "cat x | less", quem deu o número ao grupo já pode ter terminado.
        var outros = [pid_t](repeating: 0, count: 64)
        let n = proc_listpgrppids(grupo, &outros, Int32(outros.count * MemoryLayout<pid_t>.size))
        // Um de cada vez, e uma pergunta só: com `lazy.compactMap(…).first` o nome é pedido duas vezes, e o app caía se o programa acabasse no meio.
        for p in [grupo] + outros.prefix(Int(max(n, 0))) { if let nome = Self.nome(p) { return nome } }
        return nil
    }

    /// Fecha o terminal e encerra o que ainda roda na sessão dele, inclusive em segundo plano. Escapa quem criou sessão
    /// própria (`tmux`, servidores que se soltam do terminal) e quem é de outro usuário, como o root do `sudo`: o macOS
    /// não deixa o app encerrar esses. Depois que volta, nenhum aviso chega mais.
    public func encerrar() async {
        await estado.withLock { e in
            if let t = e.encerramento { return t }
            let t = Task.detached { [self] in
                soltar()
                let codigo = await Self.limpar(shell)
                await withCheckedContinuation { c in fila.async { self.avisar(codigo); c.resume() } }
            }
            e.encerramento = t
            return t
        }.value
    }

    // MARK: Leitura e escrita, sempre na fila

    private func ligar(_ f: any DispatchSourceProtocol) {
        fontes.enter()
        f.setCancelHandler { [fontes] in fontes.leave() }
        f.resume()
    }

    private func ler() {
        var acabou = false
        let d = estado.withLock { e -> [UInt8] in
            let m = e.mestre
            guard m >= 0 else { return [] }
            return [UInt8](unsafeUninitializedCapacity: 16_384) { b, n in
                while n < b.count {
                    let r = read(m, b.baseAddress! + n, b.count - n)
                    if r > 0 { n += r } else if r == 0 || errno != EINTR { acabou = r == 0 || errno != EAGAIN; break }
                }
            }
        }
        if !d.isEmpty { aoReceber(d) }
        guard acabou else { return }
        // Quando o dono da sessão sai, o sistema tira o terminal de todos: o fim da saída é o fim do shell.
        soltar()
        DispatchQueue.global().async { [weak self, shell] in
            // Só olha o código. Recolher aqui soltaria o número do shell, que `encerrar()` usa para achar o que sobrou.
            guard let codigo = Self.saida(shell, WNOWAIT), let self else { return }
            fila.async { self.avisar(codigo) }
        }
    }

    /// Um pedaço por vez, sem segurar a trava. O terminal guarda perto de 1 KB: o resto vai quando o programa ler.
    private func despejar() {
        estado.withLock { e in
            let m = e.mestre
            if m >= 0, !e.pendente.isEmpty {
                let n = e.pendente.withUnsafeBytes { write(m, $0.baseAddress, min($0.count, 16_384)) }
                if n > 0 { e.pendente.removeFirst(n) } else if errno != EAGAIN, errno != EINTR { e.pendente = Data() }
            }
            // `Data` guarda o começo já enviado: uma fila que anda sem nunca esvaziar cresceria para sempre.
            if e.pendente.startIndex > e.pendente.count { e.pendente = Data(e.pendente) }
            if e.pendente.isEmpty {
                e.escrita?.cancel(); e.escrita = nil
            } else if e.escrita == nil {
                let f = DispatchSource.makeWriteSource(fileDescriptor: m, queue: fila)
                f.setEventHandler { [weak self] in self?.despejar() }
                e.escrita = f
                ligar(f)
            }
        }
    }

    private func avisar(_ codigo: Int32) {
        let avisa = estado.withLock { e in defer { e.aoTerminar = nil }; return e.aoTerminar }
        avisa?(codigo)
    }

    /// Fechar o lado do app avisa o shell (HUP). O descritor só fecha depois que as fontes param de olhar para ele.
    private func soltar() {
        estado.withLock { e in
            let m = e.mestre
            guard m >= 0 else { return }
            e.mestre = -1; e.pendente = Data()
            e.leitura?.cancel(); e.escrita?.cancel()
            e.leitura = nil; e.escrita = nil
            fontes.notify(queue: .global()) { close(m) }
        }
    }

    // MARK: Processos

    private static func abrir(_ comando: [String], _ ambiente: [String: String], _ pasta: URL, _ tamanho: winsize) throws -> (pid_t, Int32) {
        func conferir(_ certo: Bool, _ codigo: Int32? = nil) throws { if !certo { throw POSIXError(POSIXErrorCode(rawValue: codigo ?? errno) ?? .EIO) } }
        let m = posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC)
        try conferir(m >= 0)
        var aberto = false
        defer { if !aberto { close(m) } }
        var nome = [CChar](repeating: 0, count: 128)
        try conferir(grantpt(m) == 0 && unlockpt(m) == 0 && ptsname_r(m, &nome, nome.count) == 0 && fcntl(m, F_SETFL, O_NONBLOCK) == 0)
        let s = open(nome, O_RDWR | O_NOCTTY | O_CLOEXEC)
        try conferir(s >= 0)
        defer { close(s) }
        var tamanho = tamanho, modo = termios()
        try conferir(ioctl(m, TIOCSWINSZ, &tamanho) == 0 && tcgetattr(s, &modo) == 0)
        // Sem isto, apagar um "ç" fora do shell deixa meio caractere para trás.
        modo.c_iflag |= tcflag_t(IUTF8)
        try conferir(tcsetattr(s, TCSANOW, &modo) == 0)

        var atributos: posix_spawnattr_t?, acoes: posix_spawn_file_actions_t?
        posix_spawnattr_init(&atributos); posix_spawn_file_actions_init(&acoes)
        defer { posix_spawnattr_destroy(&atributos); posix_spawn_file_actions_destroy(&acoes) }
        // Sessão própria, nenhum descritor do app além do terminal, e os sinais como num programa novo.
        posix_spawnattr_setflags(&atributos, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        var todos = sigset_t(), nenhum = sigset_t()
        sigfillset(&todos); sigemptyset(&nenhum)
        posix_spawnattr_setsigdefault(&atributos, &todos); posix_spawnattr_setsigmask(&atributos, &nenhum)
        for i in 0..<3 { posix_spawn_file_actions_adddup2(&acoes, s, Int32(i)) }
        posix_spawn_file_actions_addchdir_np(&acoes, pasta.path)

        // O sh reabre o terminal já como dono da sessão: é essa abertura que faz ⌃C funcionar.
        // O bash faria isso sem pedir, e aqui o sh costuma ser ele; com o dash no lugar, só assim (provado).
        var args = (["/bin/sh", "-c", #"t=$1; shift; exec "$@" <>"$t" >&0 2>&0"#, "sh", texto(nome)] + comando).map { strdup($0) } + [nil]
        var env = ambiente.map { strdup("\($0)=\($1)") } + [nil]
        defer { (args + env).forEach { free($0) } }
        var pid: pid_t = 0
        let r = posix_spawn(&pid, "/bin/sh", &acoes, &atributos, &args, &env)
        try conferir(r == 0, r)
        aberto = true
        return (pid, m)
    }

    private static func tamanho(_ colunas: Int, _ linhas: Int) -> winsize {
        winsize(ws_row: UInt16(clamping: max(linhas, 1)), ws_col: UInt16(clamping: max(colunas, 1)), ws_xpixel: 0, ws_ypixel: 0)
    }

    /// Espera 1 s pelo fechamento, manda TERM, espera mais 1 s e manda KILL. O shell só é recolhido no fim:
    /// até lá o número dele não vai para outro processo, e a sessão continua sendo só a deste terminal.
    private static func limpar(_ shell: pid_t) async -> Int32 {
        // O segundo KILL pega quem nasceu durante o primeiro.
        for sinal in [SIGTERM, SIGKILL, SIGKILL] {
            if await esvaziou(shell) { break }
            // Confere de novo na hora: desde a lista, o número pode ter passado para outro programa.
            for p in naSessao(shell) where getsid(p) == shell { kill(p, sinal) }
        }
        for _ in 0..<100 {
            if let codigo = saida(shell, WNOHANG) { return codigo }
            try? await Task.sleep(for: .milliseconds(20))
        }
        // Preso num disco que não responde, nem o KILL alcança: é recolhido quando sair, sem segurar o app.
        Thread.detachNewThread { _ = saida(shell, 0) }
        return 128 + SIGKILL
    }

    private static func esvaziou(_ shell: pid_t) async -> Bool {
        for _ in 0..<50 {
            if naSessao(shell).isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Quem ainda roda na sessão do shell. Os que já saíram e esperam ser recolhidos não contam.
    static func naSessao(_ shell: pid_t) -> [pid_t] {
        var v = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 256)
        let n = proc_listallpids(&v, Int32(v.count * MemoryLayout<pid_t>.size))
        return v.prefix(Int(max(n, 0))).filter { $0 > 0 && getsid($0) == shell }
    }

    /// Nulo quando ainda roda (com `WNOHANG`) ou quando já foi recolhido.
    private static func saida(_ shell: pid_t, _ opcoes: Int32) -> Int32? {
        var i = siginfo_t()
        while waitid(P_PID, id_t(shell), &i, WEXITED | opcoes) != 0 { if errno != EINTR { return nil } }
        return i.si_pid == 0 ? nil : i.si_code == CLD_EXITED ? i.si_status : 128 + i.si_status
    }

    private static func nome(_ p: pid_t) -> String? {
        var n = [CChar](repeating: 0, count: 256), c = [CChar](repeating: 0, count: 4096)
        guard proc_name(p, &n, 256) > 0 else { return nil }
        proc_pidpath(p, &c, 4096)
        return nome(texto(n), caminho: texto(c))
    }

    private static func texto(_ c: [CChar]) -> String { String(decoding: c.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) }

    /// O instalador do Claude guarda o programa em "claude/versions/2.1.311": o arquivo tem o nome da versão.
    static func nome(_ n: String, caminho: String) -> String {
        let partes = caminho.split(separator: "/")
        return partes.count > 2 && partes[partes.count - 2] == "versions" ? String(partes[partes.count - 3]) : n
    }
}
