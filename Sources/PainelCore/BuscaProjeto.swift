import Foundation

public struct ResultadoBusca: Sendable, Identifiable, Equatable {
    public let arquivo: URL
    /// Caminho dentro do projeto.
    public let lugar: String
    /// A primeira é 1.
    public let linha: Int
    public let trecho: String
    public var id: String { "\(lugar):\(linha)" }
}

/// Procura um texto nos arquivos do projeto, sem diferenciar maiúsculas nem acentos. Demora: rode fora da thread principal.
public struct BuscaProjeto: Sendable {
    public let projeto: URL
    public init(projeto: URL) { self.projeto = projeto }

    public static let limite = 500
    private static let tamanhoMaximo = 1024 * 1024, letrasDoTrecho = 200, letrasAntes = 60
    private static let idioma = Locale(identifier: "pt_BR")

    /// Um resultado por linha, na ordem da árvore. `mais` diz se havia além do limite. Cancelada, devolve o que já achou.
    public func procurar(_ termo: String) -> (achados: [ResultadoBusca], mais: Bool) {
        let t = termo.trimmingCharacters(in: .newlines), agulha = Array(Self.dobrar(t).utf8)
        guard !agulha.isEmpty, !t.allSatisfy(\.isWhitespace) else { return ([], false) }
        var r: [ResultadoBusca] = []
        percorrer { i, lugar in
            guard let d = try? ArquivoTexto.ler(i.url.path, ate: Self.tamanhoMaximo) else { return true }
            for (linha, texto) in Self.linhas(d, com: agulha, ate: Self.limite + 1 - r.count) {
                r.append(ResultadoBusca(arquivo: projeto.appending(path: lugar), lugar: lugar, linha: linha, trecho: Self.trecho(texto, t)))
            }
            return r.count <= Self.limite
        }
        return (Array(r.prefix(Self.limite)), r.count > Self.limite)
    }
    /// Passa pelos arquivos que a busca pode ler. Para quando `ver` devolve falso ou a tarefa é cancelada.
    func percorrer(_ ver: (ItemArvore, String) -> Bool) {
        // Do caminho real em diante não há atalhos: se um aparecer no meio, a leitura falha em vez de sair do projeto.
        guard let raiz = (try? ArquivoTexto.real(projeto, dentroDe: projeto)).map({ URL(filePath: $0) }) else { return }
        func andar(_ pasta: URL, _ dentro: String) -> Bool {
            for i in autoreleasepool(invoking: { (try? ArvoreProjeto.listar(pasta, dentroDe: raiz)) ?? [] }) where !i.atalho && !i.pesada && i.sensivel == nil {
                if Task.isCancelled { return false }
                let segue = i.pasta ? andar(i.url, dentro + i.nome + "/") : autoreleasepool { ver(i, dentro + i.nome) }
                if !segue { return false }
            }
            return true
        }
        _ = andar(raiz, "")
    }

    private static func dobrar(_ t: String) -> String { t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: idioma) }

    /// Compara os bytes já sem acento e devolve a linha como está no arquivo. Tirar os acentos não mexe nas quebras: a conta das linhas é a mesma.
    private static func linhas(_ d: Data, com agulha: [UInt8], ate maximo: Int) -> [(Int, String)] {
        let original: [UInt8], dobrado: [UInt8]
        // Quase todo código é só ASCII, e assim dispensa o caminho mais lento.
        if d.allSatisfy({ $0 < 128 }) {
            original = Array(d); if original.contains(0) { return [] }
            dobrado = original.map { (65...90).contains($0) ? $0 + 32 : $0 }
        } else {
            guard let (t, _) = try? ArquivoTexto.decodificar(d) else { return [] }
            original = Array(t.utf8); dobrado = Array(dobrar(t).utf8)
        }
        var achadas: [Int] = []
        dobrado.withUnsafeBytes { b in
            guard let inicio = b.baseAddress else { return }
            var i = 0, linha = 0
            while achadas.count < maximo, let p = memmem(inicio + i, b.count - i, agulha, agulha.count) {
                let onde = inicio.distance(to: UnsafeRawPointer(p))
                for x in b[i..<onde] where x == 10 { linha += 1 }
                achadas.append(linha)
                guard let fim = b[onde...].firstIndex(of: 10) else { break }
                linha += 1; i = fim + 1
            }
        }
        guard !achadas.isEmpty else { return [] }
        let todas = original.split(separator: 10, omittingEmptySubsequences: false)
        return achadas.filter { $0 < todas.count }.map { ($0 + 1, String(decoding: todas[$0], as: UTF8.self)) }
    }
    /// Uma linha comprida é cortada em volta do que foi achado.
    private static func trecho(_ linha: String, _ termo: String) -> String {
        let l = linha.trimmingCharacters(in: .whitespacesAndNewlines)
        guard l.count > letrasDoTrecho else { return l }
        let onde = l.range(of: termo, options: [.caseInsensitive, .diacriticInsensitive], locale: idioma)?.lowerBound ?? l.startIndex
        let r = l[(l.index(onde, offsetBy: -letrasAntes, limitedBy: l.startIndex) ?? l.startIndex)...].prefix(letrasDoTrecho)
        return (r.startIndex > l.startIndex ? "…" : "") + r + (r.endIndex < l.endIndex ? "…" : "")
    }
}
