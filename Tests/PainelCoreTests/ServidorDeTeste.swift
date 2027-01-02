import Foundation
import Network
import Synchronization

/// Um servidor de mentira, só neste Mac e numa porta livre, que anota cada pedido como ele chegou.
final class ServidorDeTeste: Sendable {
    struct Pedido: Sendable {
        let cru: String
        var linha: String { cru.components(separatedBy: "\r\n").first ?? "" }
        var corpo: String { cru.range(of: "\r\n\r\n").map { String(cru[$0.upperBound...]) } ?? "" }
        func cabecalho(_ n: String) -> String? { cru.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix(n.lowercased() + ":") }.map { $0.dropFirst(n.count + 1).trimmingCharacters(in: .whitespaces) } }
    }
    enum Volta: Sendable {
        case resposta(Int, [String: String] = [:], Data)
        /// Manda o começo e para, com a conexão aberta, ou repete o pedaço sem parar.
        case comeco(String), semFim(Data)
        /// Cabeçalhos que não acabam: a resposta nunca chega a começar.
        case topoSemFim(Data)
        /// O corpo acaba, e o que vem depois dele, não.
        case fimSemFim(Data)
        case calar, desligar
        static func texto(_ t: String, _ codigo: Int = 200, _ c: [String: String] = [:]) -> Volta { .resposta(codigo, c, Data(t.utf8)) }
        static func ir(_ para: String, _ codigo: Int = 302) -> Volta { .resposta(codigo, ["Location": para], Data()) }
    }
    private let ouvinte: NWListener, guardados = Mutex<[Pedido]>([]), abertas = Mutex<[NWConnection]>([]), fila = DispatchQueue(label: "servidor-de-teste")
    let porta: Int
    var pedidos: [Pedido] { guardados.withLock { $0 } }
    var conexoes: Int { abertas.withLock { $0.count } }
    var endereco: String { "http://localhost:\(porta)" }

    init(_ atender: @escaping @Sendable (Pedido) -> Volta) async throws {
        let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let o = try NWListener(using: p), pronta = AsyncStream<Int>.makeStream(); ouvinte = o
        o.stateUpdateHandler = { e in if case .ready = e { pronta.continuation.yield(Int(o.port?.rawValue ?? 0)) }; if case .failed = e { pronta.continuation.yield(0) } }
        let chegou = AsyncStream<NWConnection>.makeStream(); o.newConnectionHandler = { chegou.continuation.yield($0) }
        o.start(queue: fila)
        var i = pronta.stream.makeAsyncIterator(); porta = await i.next() ?? 0
        Task { [weak self] in for await c in chegou.stream { self?.receber(c, atender) } }
    }
    deinit { parar() }
    func parar() { ouvinte.cancel(); abertas.withLock { $0.forEach { $0.cancel() } } }

    private func receber(_ c: NWConnection, _ atender: @escaping @Sendable (Pedido) -> Volta) { abertas.withLock { $0.append(c) }; c.start(queue: fila); ler(c, Data(), atender) }
    private func ler(_ c: NWConnection, _ ja: Data, _ atender: @escaping @Sendable (Pedido) -> Volta) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] d, _, fim, _ in
            var t = ja; t.append(d ?? Data())
            // Chegou uma conversa cifrada num servidor que não a entende: ele responde aberto, como o Node faz.
            if t.first == 0x16 { return c.send(content: Data("HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n".utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in }) }
            let p = Pedido(cru: String(decoding: t, as: UTF8.self))
            guard p.cru.contains("\r\n\r\n"), p.corpo.utf8.count >= Int(p.cabecalho("Content-Length") ?? "0") ?? 0 else { if !fim { self?.ler(c, t, atender) }; return }
            self?.guardados.withLock { $0.append(p) }
            switch atender(p) {
            case .resposta(let n, let h, let corpo):
                let topo = "HTTP/1.1 \(n) X\r\n" + h.map { "\($0.key): \($0.value)\r\n" }.joined() + "Content-Length: \(corpo.count)\r\nConnection: close\r\n\r\n"
                c.send(content: Data(topo.utf8) + (p.linha.hasPrefix("HEAD ") ? Data() : corpo), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
            case .comeco(let s): c.send(content: Data(s.utf8), completion: .contentProcessed { _ in })
            case .semFim(let pedaco):
                c.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in }); Self.repetir(c, pedaco)
            case .topoSemFim(let pedaco): c.send(content: Data("HTTP/1.1 200 OK\r\n".utf8), completion: .contentProcessed { _ in }); Self.repetir(c, pedaco)
            case .fimSemFim(let pedaco): c.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nTransfer-Encoding: chunked\r\n\r\n2\r\noi\r\n0\r\n".utf8), completion: .contentProcessed { _ in }); Self.repetir(c, pedaco)
            case .calar: break
            case .desligar: c.cancel()
            }
        }
    }
    private static func repetir(_ c: NWConnection, _ d: Data) { c.send(content: d, completion: .contentProcessed { e in if e == nil { repetir(c, d) } }) }
}
