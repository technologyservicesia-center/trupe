import Foundation
import Synchronization

/// O que um programa curto devolveu.
public struct SaidaPrograma: Sendable {
    /// Morto por um sinal: 128 mais o número dele, como no shell.
    public let codigo: Int32, saida: Data, erro: Data
    /// A saída ou o erro passaram do teto: veio só o começo.
    public let cortada: Bool
}

/// Como `Executor.rodar`, mas com código, saída e erro separados, e um teto para cada saída.
/// Não usa `Process`, que troca "ç" por "c" mais cedilha nos argumentos e no ambiente: o programa receberia outro nome.
public enum Programa {
    private final class Aviso: Sendable { let cancelado = Mutex(false) }

    /// Só dá erro se não abrir, demorar demais ou for cancelado. Código diferente de zero é com quem chamou.
    /// Passar do teto na saída encerra o programa: ninguém leria o resto.
    public static func rodar(_ exe: URL, _ args: [String], ambiente: [String: String], pasta: URL,
                             entrada: Data = Data(), limite: Duration, teto: Int = 4 * 1_048_576) async throws -> SaidaPrograma {
        try Task.checkCancellation()
        let aviso = Aviso()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                // Numa thread própria: vários programas presos juntos ocupariam as que servem para mandar parar.
                Thread.detachNewThread {
                    c.resume(with: Result {
                        let (pid, canos) = try abrir([exe.path] + args, ambiente, pasta)
                        return try acompanhar(pid, canos, entrada, limite, teto) { aviso.cancelado.withLock { $0 } }
                    })
                }
            }
        } onCancel: { aviso.cancelado.withLock { $0 = true } }
    }

    private static func acompanhar(_ pid: pid_t, _ abertos: [Int32], _ entrada: Data, _ limite: Duration, _ teto: Int, _ cancelado: () -> Bool) throws -> SaidaPrograma {
        var canos = [pollfd(fd: abertos[0], events: Int16(POLLIN), revents: 0), pollfd(fd: abertos[1], events: Int16(POLLIN), revents: 0), pollfd(fd: abertos[2], events: Int16(POLLOUT), revents: 0)]
        func fechar(_ i: Int) { if canos[i].fd >= 0 { close(canos[i].fd); canos[i].fd = -1 } }
        defer { (0...2).forEach(fechar) }
        if entrada.isEmpty { fechar(2) }

        var lidos = [Data(), Data()], cortada = false, escrito = 0, bloco = [UInt8](repeating: 0, count: 65_536), pausa: UInt32 = 500
        var codigo: Int32?, saiu = ContinuousClock.now, motivo: (any Error)?, matar: ContinuousClock.Instant?
        let prazo = saiu + limite
        // O grupo leva junto os ajudantes que o programa abriu. Ele só é recolhido no fim: até lá o número não vai para outro.
        func parar() { kill(-pid, SIGTERM); if matar == nil { matar = .now + .seconds(1) } }
        while true {
            if codigo == nil { codigo = fim(pid, WNOHANG | WNOWAIT); saiu = .now }
            let lendo = canos[0].fd >= 0 || canos[1].fd >= 0, agora = ContinuousClock.now
            // Alguém que ele deixou para trás pode segurar a saída aberta: não esperamos por ele, nem o deixamos rodando.
            if codigo != nil, !lendo || agora - saiu > .seconds(2) { if lendo { kill(-pid, SIGKILL) }; break }
            if motivo == nil, cancelado() || agora > prazo { motivo = cancelado() ? CancellationError() : ErroProcesso.demorou; parar() }
            if let m = matar, agora > m {
                kill(-pid, SIGKILL)
                // Preso num disco que não responde, nem este sinal alcança: não seguramos quem chamou.
                if agora > m + .seconds(2) { break }
            }
            // Com as saídas já fechadas, só falta o programa terminar.
            guard lendo else { usleep(pausa); pausa = min(pausa * 2, 20_000); continue }
            guard poll(&canos, 3, 50) > 0 else { continue }
            for i in 0...1 where canos[i].fd >= 0 && canos[i].revents != 0 {
                let n = read(canos[i].fd, &bloco, bloco.count)
                if n == 0 || n < 0 && errno != EAGAIN && errno != EINTR { fechar(i); continue }
                guard n > 0 else { continue }
                let cabe = min(n, teto - lidos[i].count)
                lidos[i].append(contentsOf: bloco[..<cabe])
                if cabe < n { cortada = true; if i == 0, matar == nil { parar() } }
            }
            if canos[2].fd >= 0, canos[2].revents != 0 {
                let n = entrada.withUnsafeBytes { write(canos[2].fd, $0.baseAddress! + escrito, min($0.count - escrito, 65_536)) }
                if n > 0 { escrito += n }
                if escrito == entrada.count || n < 0 && errno != EAGAIN && errno != EINTR { fechar(2) }
            }
        }
        // Um ajudante pode ter ignorado o primeiro pedido e soltado a saída.
        if matar != nil { kill(-pid, SIGKILL) }
        if codigo != nil { _ = fim(pid, 0) } else { Thread.detachNewThread { _ = fim(pid, 0) } }
        if let motivo { throw motivo }
        return SaidaPrograma(codigo: codigo ?? 128 + SIGKILL, saida: lidos[0], erro: lidos[1], cortada: cortada)
    }

    /// Devolve o programa, já no grupo dele, e o lado do app na saída, no erro e na entrada.
    private static func abrir(_ comando: [String], _ ambiente: [String: String], _ pasta: URL) throws -> (pid_t, [Int32]) {
        func conferir(_ certo: Bool, _ codigo: Int32? = nil) throws { if !certo { throw POSIXError(POSIXErrorCode(rawValue: codigo ?? errno) ?? .EIO) } }
        let variaveis = ambiente.map { "\($0)=\($1)" }
        // O nome acabaria ali, e o programa receberia outro.
        try conferir(!(comando + variaveis).contains { $0.utf8.contains(0) }, EINVAL)
        // Pares de leitura e escrita: entrada, saída e erro.
        var c = [Int32](repeating: -1, count: 6), aberto = false
        defer { for (i, f) in c.enumerated() where f >= 0 && (!aberto || [0, 3, 5].contains(i)) { close(f) } }
        for i in 0..<3 { try conferir(c.withUnsafeMutableBufferPointer { pipe($0.baseAddress! + i * 2) } == 0) }
        for f in c { _ = fcntl(f, F_SETFD, FD_CLOEXEC) }
        for i in [1, 2, 4] { try conferir(fcntl(c[i], F_SETFL, O_NONBLOCK) == 0) }
        // Se o programa não ler a entrada, escrever nela dá erro, em vez de derrubar o app.
        _ = fcntl(c[1], F_SETNOSIGPIPE, 1)

        var atributos: posix_spawnattr_t?, acoes: posix_spawn_file_actions_t?
        posix_spawnattr_init(&atributos); posix_spawn_file_actions_init(&acoes)
        defer { posix_spawnattr_destroy(&atributos); posix_spawn_file_actions_destroy(&acoes) }
        // Grupo próprio, nenhum outro descritor do app, e os sinais como num programa novo.
        posix_spawnattr_setflags(&atributos, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        posix_spawnattr_setpgroup(&atributos, 0)
        var todos = sigset_t(), nenhum = sigset_t()
        sigfillset(&todos); sigemptyset(&nenhum)
        posix_spawnattr_setsigdefault(&atributos, &todos); posix_spawnattr_setsigmask(&atributos, &nenhum)
        for (i, f) in [c[0], c[3], c[5]].enumerated() { posix_spawn_file_actions_adddup2(&acoes, f, Int32(i)) }
        posix_spawn_file_actions_addchdir_np(&acoes, pasta.path)

        var args = comando.map { strdup($0) } + [nil], env = variaveis.map { strdup($0) } + [nil]
        defer { (args + env).forEach { free($0) } }
        var pid: pid_t = 0
        let r = posix_spawn(&pid, comando[0], &acoes, &atributos, &args, &env)
        try conferir(r == 0, r)
        aberto = true
        return (pid, [c[2], c[4], c[1]])
    }

    /// Nulo quando ainda roda, com `WNOHANG`.
    private static func fim(_ pid: pid_t, _ opcoes: Int32) -> Int32? {
        var i = siginfo_t()
        while waitid(P_PID, id_t(pid), &i, WEXITED | opcoes) != 0 { if errno != EINTR { return 128 + SIGKILL } }
        return i.si_pid == 0 ? nil : i.si_code == CLD_EXITED ? i.si_status : 128 + i.si_status
    }
}
