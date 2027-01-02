import Foundation

public struct ItemArvore: Sendable, Identifiable, Equatable {
    public let nome: String, url: URL
    public let pasta: Bool, atalho: Bool
    /// Pasta de pacotes ou de arquivos gerados: aparece apagada, abre a pedido e fica fora da busca.
    public let pesada: Bool
    /// Por que perguntar antes de abrir, ou nil se não precisa.
    public let sensivel: String?
    public var id: String { url.path }
    /// Um atalho poderia levar para fora do projeto ou de volta para a mesma pasta, sem fim.
    public var expande: Bool { pasta && !atalho }
}

public enum ArvoreProjeto {
    /// Sempre em minúsculas. Vale só para pastas.
    public static let pesadas = ChavesProjetos.puladas.union([
        ".build", ".venv", ".env", ".next", ".nuxt", ".svelte-kit", ".turbo", ".cache", ".parcel-cache", ".gradle", ".tox", ".mypy_cache", ".pytest_cache", ".ruff_cache", ".terraform", ".vs", "bower_components", "coverage",
    ])
    static let escondidos: Set<String> = [".git", ".ds_store"]

    /// Um nível por vez: pastas primeiro, na ordem do Finder.
    public static func listar(_ pasta: URL, dentroDe projeto: URL) throws -> [ItemArvore] {
        let caminho = try ArquivoTexto.real(pasta, dentroDe: projeto)
        var s = stat()
        // O próprio projeto pode ser um atalho; uma pasta dentro dele, não.
        if pasta.path != projeto.path, lstat(pasta.path, &s) == 0, s.st_mode & S_IFMT == S_IFLNK { return [] }
        let nomes: [String]
        do { nomes = try FileManager.default.contentsOfDirectory(atPath: caminho) }
        catch { throw ErroArquivo.sistema(((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError).map { Int32($0.code) } ?? EIO) }
        return nomes.filter { !escondidos.contains($0.lowercased()) }.compactMap { item($0, em: pasta) }.sorted {
            $0.pasta == $1.pasta ? $0.nome.localizedStandardCompare($1.nome) == .orderedAscending : $0.pasta
        }
    }
    private static func item(_ nome: String, em pasta: URL) -> ItemArvore? {
        let u = pasta.appending(path: nome)
        var s = stat()
        guard lstat(u.path, &s) == 0 else { return nil }
        let atalho = s.st_mode & S_IFMT == S_IFLNK
        // Atalho quebrado: `s` continua sendo o do próprio atalho, que não é pasta.
        if atalho { _ = stat(u.path, &s) }
        let ePasta = s.st_mode & S_IFMT == S_IFDIR
        // Um atalho com nome comum pode levar a um arquivo de segredo.
        let motivo = ePasta ? nil : ArquivoSensivel.motivo(nome) ?? (atalho ? ArquivoSensivel.motivo(u.resolvingSymlinksInPath().lastPathComponent) : nil)
        return ItemArvore(nome: nome, url: u, pasta: ePasta, atalho: atalho, pesada: ePasta && pesadas.contains(nome.lowercased()), sensivel: motivo)
    }
}
