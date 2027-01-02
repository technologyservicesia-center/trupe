import Foundation

/// Uma cópia do banco, de antes de uma mudança.
public struct CopiaBanco: Sendable, Equatable, Identifiable { public let id: String, data: Date, tamanho: Int64 }

/// As cópias ficam na pasta de dados do app, só para a pessoa (0700 e 0600), e fora do Time Machine: podem ter dados de pacientes, e nunca saem deste Mac.
extension GravacaoSQLite {
    static let guardadas = 5
    static let livreNoDisco: @Sendable (URL) -> Int64 = { u in
        (try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? (try? FileManager.default.attributesOfFileSystem(forPath: u.path)[.systemFreeSize] as? Int64) ?? 0
    }
    /// Uma pasta por banco, pelo caminho de verdade dele.
    private func pastaDasCopias() throws -> URL {
        guard let caminho = try? ArquivoTexto.real(consulta.arquivo, dentroDe: consulta.projeto) else { throw ErroBanco.fora }
        return copias.appending(path: String(Videos.soma(Data(caminho.utf8)).prefix(32)))
    }
    private static func eCopia(_ n: String) -> Bool { n.wholeMatch(of: /[0-9]{13}\.db/) != nil }

    /// Da mais nova para a mais antiga.
    public func lista() -> [CopiaBanco] {
        guard let p = try? pastaDasCopias() else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: p.path)) ?? []).filter(Self.eCopia).sorted(by: >).compactMap { n in
            var s = stat(); guard lstat(p.appending(path: n).path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, let ms = Double(n.dropLast(3)) else { return nil }
            return CopiaBanco(id: n, data: Date(timeIntervalSince1970: ms / 1000), tamanho: s.st_size)
        }
    }
    /// Guarda o banco como está agora e tira as mais antigas. Sem ela, quem chama não grava.
    @discardableResult public func copiar() async throws -> CopiaBanco { let c = try await guardar(); tirarAntigas(); return c }
    /// Antes, guarda como o banco está agora: voltar também se desfaz. Entra pelo próprio SQLite, para os programas que estão com ele aberto verem a troca inteira ou nenhuma.
    /// `semCopia` é para um banco com defeito, que já não deixa copiar.
    public func voltar(_ c: CopiaBanco, semCopia: Bool = false) async throws {
        let (banco, _) = try consulta.abrir(gravando: true), pasta = try pastaDasCopias()
        guard lista().contains(where: { $0.id == c.id }) else { throw ErroBanco.recusou("Esta cópia não existe mais.") }
        // As antigas só saem no fim: a escolhida pode ser uma delas.
        if !semCopia { try await guardar() }
        let s = try await programa(["-nofollow", banco], ".timeout 1000\n.restore main \(c.id)\n", .seconds(120), em: pasta)
        guard s.codigo == 0 else {
            // O SQLite não troca o tamanho das páginas de um banco com diário à parte, e diz só que ele é protegido.
            func paginas(_ u: URL) -> Data? { let f = try? FileHandle(forReadingFrom: u); defer { try? f?.close() }; return (try? f?.read(upToCount: 18))?.dropFirst(16) }
            if comWAL, paginas(consulta.arquivo) != paginas(pasta.appending(path: c.id)) { throw ErroBanco.recusou("O arquivo do banco foi reorganizado depois desta cópia, e por aqui não dá para voltar a ela. Nada mudou.") }
            throw Self.explicar(String(decoding: s.erro, as: UTF8.self))
        }
        tirarAntigas()
    }
    public func apagarCopias() throws {
        let p = try pastaDasCopias()
        do { try FileManager.default.removeItem(at: p) } catch CocoaError.fileNoSuchFile {}
    }

    private func tirarAntigas() { if let p = try? pastaDasCopias() { for c in lista().dropFirst(Self.guardadas) { try? FileManager.default.removeItem(at: p.appending(path: c.id)) } } }
    @discardableResult private func guardar() async throws -> CopiaBanco {
        let p = try pastaDasCopias(); try preparar(p)
        // Um número por cópia, sempre maior que o da anterior, mesmo que o relógio do Mac volte.
        let ms = max(Int64(Date().timeIntervalSince1970 * 1000), (lista().first.flatMap { Int64($0.id.dropLast(3)) } ?? 0) + 1), nome = String(format: "%013lld.db", ms)
        // Só ganha o nome depois de pronta: uma cópia pela metade nunca aparece na lista.
        let parcial = "parcial-\(UUID().uuidString).db"
        defer { Self.limpar(p.appending(path: parcial)) }
        try await duplicar(em: p, parcial)
        guard rename(p.appending(path: parcial).path, p.appending(path: nome).path) == 0, let c = lista().first(where: { $0.id == nome }) else { throw ErroBanco.semCopia }
        return c
    }
    /// Para o ensaio. Quem recebe chama `limpar` no fim.
    func descartavel() async throws -> (URL, limpar: @Sendable () -> Void) {
        try preparar(copias)
        guard let real = realpath(copias.path, nil) else { throw ErroBanco.semCopia }; defer { free(real) }
        let pasta = URL(filePath: String(cString: real)), u = pasta.appending(path: "ensaio-\(UUID().uuidString).db")
        // As de um app que fechou no meio.
        for n in (try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? [] where n.hasPrefix("ensaio-") {
            var s = stat(); if lstat(pasta.appending(path: n).path, &s) == 0, Date().timeIntervalSince1970 - Double(s.st_mtimespec.tv_sec) > 3600 { unlink(pasta.appending(path: n).path) }
        }
        do { try await duplicar(em: pasta, u.lastPathComponent) } catch { Self.limpar(u); throw error }
        return (u, { Self.limpar(u) })
    }
    private func preparar(_ p: URL) throws {
        do {
            try ArquivoPrivado.pasta(copias); try ArquivoPrivado.pasta(p)
            var r = copias, v = URLResourceValues(); v.isExcludedFromBackup = true; try r.setResourceValues(v)
        } catch { throw ErroBanco.semCopia }
    }
    private static func limpar(_ u: URL) { for f in ["", "-journal", "-wal", "-shm"] { unlink(u.path + f) } }
    /// Pela própria cópia do SQLite, que leva junto o que ainda está no `-wal`. O nome é nosso e vai sozinho, com o programa rodando na pasta das cópias: assim nenhum caminho precisa de aspas.
    private func duplicar(em p: URL, _ nome: String) async throws {
        let (banco, _) = try consulta.abrir()
        guard let caminho = try? ArquivoTexto.real(consulta.arquivo, dentroDe: consulta.projeto) else { throw ErroBanco.fora }
        let tamanho = ["", "-wal"].reduce(Int64(0)) { t, f in var s = stat(); return lstat(caminho + f, &s) == 0 ? t + s.st_size : t }
        // A folga é para a própria gravação, que também precisa de espaço.
        guard livre(p) > tamanho * 2 + 50 * 1024 * 1024 else { throw ErroBanco.semEspaco }
        // Já nasce fechada para os outros: o `sqlite3` criaria com a permissão comum.
        let d = open(p.appending(path: nome).path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600); guard d >= 0 else { throw ErroBanco.semCopia }; close(d)
        do {
            let s = try await programa(["-readonly", "-nofollow", banco], ".timeout 1000\n.backup main \(nome)\n", .seconds(120), em: p)
            guard s.codigo == 0 else { throw Self.explicar(String(decoding: s.erro, as: UTF8.self)) }
            // Fora do modo WAL, a cópia é um arquivo só. Abrir para isso também prova que ela serve.
            let c = try await programa([nome], "PRAGMA journal_mode=DELETE;\nSELECT 'tabelas', count(*) FROM sqlite_schema;\n", .seconds(30), em: p)
            guard c.codigo == 0, String(decoding: c.saida, as: UTF8.self).contains("tabelas|") else { throw ErroBanco.semCopia }
        } catch ErroBanco.semEspaco { throw ErroBanco.semEspaco } catch let e as CancellationError { throw e } catch ErroBanco.emUso { throw ErroBanco.emUso } catch { throw ErroBanco.semCopia }
        for f in ["-wal", "-shm", "-journal"] { unlink(p.appending(path: nome).path + f) }
    }
}
