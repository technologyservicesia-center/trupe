import AppKit
import Testing

/// Pastas de teste, todas dentro de uma só, que some quando os testes acabam: sem isso, cada bateria deixava centenas de megabytes no Mac.
enum PastaDeTeste {
    private static let raiz: URL = {
        let t = FileManager.default.temporaryDirectory
        // As de uma rodada que caiu no meio.
        for n in (try? FileManager.default.contentsOfDirectory(atPath: t.path)) ?? [] where n.hasPrefix("trupe-testes-") {
            if let p = Int32(n.dropFirst(13)), kill(p, 0) != 0 { apagar(t.appending(path: n)) }
        }
        let u = t.appending(path: "trupe-testes-\(getpid())"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        atexit { PastaDeTeste.apagar(FileManager.default.temporaryDirectory.appending(path: "trupe-testes-\(getpid())")) }
        return u
    }()
    /// Ainda não existe: quem pediu é que cria.
    static func nova(_ nome: String, real: Bool = false) -> URL { (real ? raiz.resolvingSymlinksInPath() : raiz).appending(path: "\(nome)-\(UUID().uuidString)") }
    private static func apagar(_ u: URL) {
        // Os testes de permissão deixam pastas trancadas.
        for case let x as URL in FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil) ?? .init() where (try? x.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])).map({ $0.isDirectory == true && $0.isSymbolicLink != true }) == true { chmod(x.path, 0o700) }
        try? FileManager.default.removeItem(at: u)
    }
}

extension Process {
    /// O `waitUntilExit` do sistema às vezes não volta quando foi outra thread que abriu o programa.
    func esperarFim() { while isRunning { usleep(2000) } }
}

/// Quem está com o cursor. O app põe o cursor no campo logo depois de a janelinha aparecer, e com o Mac ocupado isso leva um instante.
@MainActor func cursor(_ w: NSWindow) async throws -> NSTextView {
    for _ in 0..<100 where !(w.firstResponder is NSTextView) { try await Task.sleep(for: .milliseconds(20)) }
    return try #require(w.firstResponder as? NSTextView, "nenhum campo recebeu o cursor")
}
