import Foundation
import Testing
@testable import PainelCore

/// Mede o detector nos projetos do Mac, só lendo: `PROJETOS=~/Projetos swift test --filter ProjetosDeVerdade`. Mostra a estrutura, nunca os dados.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PROJETOS"] != nil)) struct ProjetosDeVerdadeTestes {
    @Test func cadaUmEmMenosDeMeioSegundo() throws {
        let base = URL(filePath: ((ProcessInfo.processInfo.environment["PROJETOS"] ?? "") as NSString).expandingTildeInPath), so = ProcessInfo.processInfo.environment["PROJETO"]
        for u in try FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isDirectoryKey]).sorted(by: { $0.path < $1.path }) where try u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true && (so == nil || so == u.lastPathComponent) {
            var r = RetratoProjeto()
            let t = ContinuousClock().measure { r = DetectorProjeto.olhar(u) }
            print("== \(u.lastPathComponent) \(t): \(r.ferramentas.map(\.rawValue).joined(separator: " ")) | \(r.banco ?? "-") | \(r.servicos.count) serviços | \(r.tabelas.count) tabelas, \(r.tabelas.reduce(0) { $0 + $1.colunas.count }) colunas | \(r.arquivosBanco.count) arquivos de banco | \(r.recados)")
            if so != nil {
                for s in r.servicos { print("  \(s.arquivo):\(s.linha) \(s.nome) \(s.imagem ?? "-") portas \(s.portas) depende \(s.depende) volumes \(s.volumes)") }
                for a in r.arquivosBanco { print("  banco \(a.path.dropFirst(u.path.count))") }
                for t in r.tabelas { print("  \(t.arquivo):\(t.linha) \(t.nome): " + t.colunas.map { "\($0.nome) \($0.tipo)" + ($0.detalhe.map { " [\($0)]" } ?? "") }.joined(separator: "; ")) }
            }
            #if !DEBUG
            #expect(t < .milliseconds(500), "\(u.lastPathComponent)")
            #endif
        }
    }
}
