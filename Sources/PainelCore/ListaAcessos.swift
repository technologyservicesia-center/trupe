import Foundation

/// Pesquisa e páginas da lista de senhas. Só trabalha com nome e descrição, nunca com valores.
public struct ListaAcessos: Sendable, Equatable {
    public static let porPagina = 8
    public let total: Int
    public let paginas: Int
    /// Página de fato mostrada, já dentro do limite (começa em 0).
    public let pagina: Int
    public let itens: [Acesso]

    public init(_ todos: [Acesso], busca: String = "", pagina: Int = 0) {
        let achados = Self.filtrar(todos, busca)
        total = achados.count
        paginas = max(1, (total + Self.porPagina - 1) / Self.porPagina)
        self.pagina = min(max(0, pagina), paginas - 1)
        itens = Array(achados.dropFirst(self.pagina * Self.porPagina).prefix(Self.porPagina))
    }

    /// Página em que um acesso aparece quando não há pesquisa.
    public static func pagina(de nome: String, em todos: [Acesso]) -> Int {
        (todos.firstIndex { $0.nome == nome } ?? 0) / porPagina
    }

    private static func filtrar(_ todos: [Acesso], _ busca: String) -> [Acesso] {
        let termo = busca.trimmingCharacters(in: .whitespacesAndNewlines)
        if termo.isEmpty { return todos }
        // "e-mail" também acha ACESSO_SENHA_DO_E_MAIL.
        let codigo = String(NomeAcesso.sugerir(termo).dropFirst(NomeAcesso.prefixo.count))
        return todos.filter {
            let nome = $0.nome.hasPrefix(NomeAcesso.prefixo) ? String($0.nome.dropFirst(NomeAcesso.prefixo.count)) : $0.nome
            return $0.descricao.localizedStandardContains(termo) || nome.localizedStandardContains(termo) || (!codigo.isEmpty && nome.contains(codigo))
        }
    }
}
