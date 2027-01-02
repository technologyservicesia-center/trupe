import Foundation

/// Escrita serial no stdin, fora da thread principal, para nunca travar o app se o pipe encher.
private final class FilaEscrita: Sendable {
    private let fila = DispatchQueue(label: "painel.stdin")
    private let saida: FileHandle
    init(_ saida: FileHandle) {
        self.saida = saida
        _ = fcntl(saida.fileDescriptor, F_SETNOSIGPIPE, 1)
    }
    func escrever(_ d: Data) { fila.async { [saida] in try? saida.write(contentsOf: d) } }
    func fechar() { fila.async { [saida] in try? saida.close() } }
}

private enum Bruto: Sendable { case saida(Data), erro(Data), fimSaida, fimErro, saiu(Int32), prazo }

/// Dono de um processo `claude` de longa duração.
public actor SessaoClaude {
    public nonisolated let eventos: AsyncStream<EventoClaude>
    private let canal: AsyncStream<EventoClaude>.Continuation
    private let processo = Process()
    private let escrita: FilaEscrita
    private var turnoAtivo = false
    private var numeroTurno = 0
    private var pendentes: Set<String> = []
    private var viva = true

    public init(executavel: URL, argumentos: [String], ambiente: [String: String], pasta: URL) throws {
        (eventos, canal) = AsyncStream.makeStream(of: EventoClaude.self)
        let entrada = Pipe(), saida = Pipe(), erro = Pipe()
        escrita = FilaEscrita(entrada.fileHandleForWriting)
        processo.executableURL = executavel
        processo.arguments = argumentos
        processo.environment = ambiente
        processo.currentDirectoryURL = pasta
        processo.standardInput = entrada; processo.standardOutput = saida; processo.standardError = erro

        // Um único fluxo mantém a ordem dos pedaços.
        let (brutos, b) = AsyncStream.makeStream(of: Bruto.self)
        saida.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; b.yield(.fimSaida) } else { b.yield(.saida(d)) }
        }
        erro.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; b.yield(.fimErro) } else { b.yield(.erro(d)) }
        }
        processo.terminationHandler = { p in
            b.yield(.saiu(p.terminationStatus))
            // Um processo neto pode segurar o pipe aberto; não esperamos por ele para sempre.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { b.yield(.prazo) }
        }
        try processo.run()
        Task { await self.consumir(brutos) }
        escrita.escrever(Self.linha(MensagemSaida.inicializar(id: "inicio")))
    }

    private static func linha(_ v: ValorJSON) -> Data { v.dados() + Data([0x0A]) }

    private func consumir(_ brutos: AsyncStream<Bruto>) async {
        var linhas = SeparadorDeLinhas(), erros = Data()
        var codigo: Int32?, fimS = false, fimE = false
        for await b in brutos {
            switch b {
            case .saida(let d): linhas.receber(d).forEach(tratar)
            case .erro(let d): erros.append(d); if erros.count > 65_536 { erros = Data(erros.suffix(65_536)) }
            case .fimSaida: fimS = true
            case .fimErro: fimE = true
            case .saiu(let c): codigo = c
            case .prazo: fimS = true; fimE = true
            }
            if fimS, fimE, codigo != nil { break }
        }
        if let ultima = linhas.finalizar() { tratar(ultima) }
        viva = false
        canal.yield(.encerrou(codigo: codigo ?? -1, erros: String(decoding: erros, as: UTF8.self)))
        canal.finish()
    }

    private func tratar(_ linha: Data) {
        for e in EventoClaude.interpretar(linha) {
            switch e {
            case .controleDesconhecido(let id): mandar(MensagemSaida.naoSuportado(id)); continue
            case .permissao(let p): pendentes.insert(p.id)
            case .cancelouPedido(let id): pendentes.remove(id)
            // O CLI também abre turnos sozinho, quando um comando em segundo plano termina.
            case .iniciou: turnoAtivo = true
            // O turno seguinte é outro: quem parou este não pode derrubar o que vier depois.
            case .terminouTurno: turnoAtivo = false; numeroTurno += 1
            default: break
            }
            canal.yield(e)
        }
    }

    private func mandar(_ v: ValorJSON) { if viva { escrita.escrever(Self.linha(v)) } }

    /// Devolve `false` se o processo já tiver terminado. Pode ser no meio de um turno: o Claude lê no fim do passo em que está.
    @discardableResult
    public func enviar(_ texto: String, id: UUID? = nil) -> Bool {
        guard viva, processo.isRunning else { return false }
        // No meio de um turno, o número fica: se a pessoa parar e o Claude não responder, ele ainda é fechado à força.
        if !turnoAtivo { turnoAtivo = true; numeroTurno += 1 }
        mandar(MensagemSaida.usuario(texto, id: id))
        return true
    }
    public func retirar(_ l: [UUID]) { for m in l { mandar(MensagemSaida.retirar(id: UUID().uuidString, m)) } }

    /// Cada pedido só pode ser respondido uma vez.
    @discardableResult
    public func responder(_ id: String, _ resposta: ValorJSON) -> Bool {
        guard pendentes.remove(id) != nil else { return false }
        mandar(resposta)
        return true
    }

    public func mudarModo(_ m: ModoPermissao) { if viva, processo.isRunning { mandar(MensagemSaida.mudarModo(id: UUID().uuidString, m)) } }

    /// `retirando` vai antes: o que ficasse na fila faria o Claude continuar logo depois de parar.
    public func interromper(retirando l: [UUID] = []) async {
        retirar(l)
        guard viva, turnoAtivo else { return }
        let turno = numeroTurno
        mandar(MensagemSaida.interromper(id: UUID().uuidString))
        try? await Task.sleep(for: .seconds(5))
        if viva, turnoAtivo, turno == numeroTurno { await forcarFim() }
    }

    public func fechar() async {
        guard viva else { return }
        escrita.fechar()
        for _ in 0..<15 where processo.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
        await forcarFim()
    }

    private func forcarFim() async {
        guard processo.isRunning else { return }
        processo.terminate()
        for _ in 0..<20 where processo.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
        if processo.isRunning { kill(processo.processIdentifier, SIGKILL) }
    }
}

public enum ErroProcesso: Error, Equatable { case demorou, falhou(Int32) }

public enum Executor {
    /// Roda um comando curto, com entrada por stdin e limite de tempo.
    public static func rodar(_ exe: URL, _ args: [String], ambiente: [String: String], pasta: URL,
                             entrada: String = "", limite: Duration) async throws -> Data {
        let p = Process(), e = Pipe(), s = Pipe()
        p.executableURL = exe; p.arguments = args; p.environment = ambiente; p.currentDirectoryURL = pasta
        p.standardInput = e; p.standardOutput = s; p.standardError = FileHandle.nullDevice
        let (saiu, c) = AsyncStream.makeStream(of: Int32.self)
        p.terminationHandler = { c.yield($0.terminationStatus); c.finish() }
        try p.run()
        // Um roteiro chama outros programas: parar só o primeiro deixaria os outros rodando sozinhos.
        // Um roteiro curto pode já ter saído (-1), e quem ele deixou para trás continua no grupo dele.
        let pid = p.processIdentifier, dono = getpgid(pid), grupo = dono == pid || dono < 0
        let parar: @Sendable (Int32) -> Void = { sinal in if grupo { kill(-pid, sinal) } else if p.isRunning { kill(pid, sinal) } }
        let fila = FilaEscrita(e.fileHandleForWriting)
        fila.escrever(Data(entrada.utf8)); fila.fechar()
        let estourou = Task { () -> Bool in
            do { try await Task.sleep(for: limite) } catch { return false }
            parar(SIGTERM)
            try? await Task.sleep(for: .seconds(1))
            parar(SIGKILL)
            return true
        }
        // Numa thread própria: a leitura fica presa até o fim, e várias juntas ocupariam as que servem para mandar parar.
        let leitura = Task { await withCheckedContinuation { r in Thread.detachNewThread { r.resume(returning: (try? s.fileHandleForReading.readToEnd()) ?? Data()) } } }
        var codigo: Int32 = -1
        // O limite vale até o fim da leitura: um programa esquecido em segundo plano seguraria a saída aberta para sempre.
        let d = await withTaskCancellationHandler {
            for await x in saiu { codigo = x }
            return await leitura.value
        } onCancel: {
            parar(SIGTERM)
            Task { try? await Task.sleep(for: .seconds(1)); parar(SIGKILL) }
        }
        estourou.cancel()
        if await estourou.value { throw ErroProcesso.demorou }
        try Task.checkCancellation()
        // O roteador devolve código de erro junto com um JSON que explica o motivo.
        if codigo != 0 && d.isEmpty { throw ErroProcesso.falhou(codigo) }
        return d
    }
}
