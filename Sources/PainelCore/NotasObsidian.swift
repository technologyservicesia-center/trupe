import Foundation
import CryptoKit

public struct NotaLida: Sendable, Equatable { public let texto: String; public let marca: String }

public enum ErroNota: Error, LocalizedError, Equatable {
    case semBase, ilegivel(String), conflito(atual: NotaLida)
    public var errorDescription: String? {
        switch self {
        case .semBase: "Não encontrei a pasta do Obsidian (~/Cerebro)."
        case .ilegivel(let n): "Não consegui ler a nota \(n) no Obsidian."
        case .conflito: "A nota mudou no Obsidian enquanto você editava aqui."
        }
    }
}

public struct NotasObsidian: Sendable {
    public let base: URL
    public var pasta: URL { base.appending(path: "Trupe") }
    public var regras: URL { pasta.appending(path: "Regras fixas.md") }
    public var acessos: URL { pasta.appending(path: "Acessos.md") }
    private var pastaAntiga: URL { base.appending(path: "Painel Claude") }
    public var temPastaAntiga: Bool { FileManager.default.fileExists(atPath: pastaAntiga.path) }
    public init(base: URL) { self.base = base }

    static let regrasIniciais = """
    ---
    tipo: referencia
    ---
    # Regras fixas

    Tudo o que estiver aqui vale para todos os canais do Trupe. Edite à vontade.
    Não escreva senhas nesta nota: cadastre em Acessos, dentro do app.

    - Responda sempre em português do Brasil, em linguagem simples.
    - Explique em poucas palavras o que vai fazer antes de mudar alguma coisa.
    - Pergunte antes de publicar, apagar ou enviar qualquer coisa.
    """
    private static let inicio = "<!-- painel-claude:inicio -->", fim = "<!-- painel-claude:fim -->"

    private func preparar() throws {
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: base.path, isDirectory: &dir), dir.boolValue else { throw ErroNota.semBase }
        // O app se chamava Painel Claude: leva as notas junto, sem sobrescrever nada.
        let antiga = pastaAntiga
        if FileManager.default.fileExists(atPath: antiga.path), !FileManager.default.fileExists(atPath: pasta.path) {
            try FileManager.default.moveItem(at: antiga, to: pasta)
        }
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    }
    private func ler(_ u: URL) throws -> NotaLida {
        guard let d = try? Data(contentsOf: u), let t = String(data: d, encoding: .utf8)
        else { throw ErroNota.ilegivel(u.lastPathComponent) }
        return NotaLida(texto: t, marca: SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined())
    }
    /// Cria a nota se não existir; se existir e não puder ser lida, falha em vez de seguir sem regras.
    public func lerRegras() throws -> NotaLida {
        try preparar()
        if !FileManager.default.fileExists(atPath: regras.path) { try Data(Self.regrasIniciais.utf8).write(to: regras, options: .withoutOverwriting) }
        return try ler(regras)
    }
    public func salvarRegras(_ texto: String, lida: NotaLida) throws -> NotaLida {
        let atual = try lerRegras()
        guard atual.marca == lida.marca else { throw ErroNota.conflito(atual: atual) }
        try Data(texto.utf8).write(to: regras, options: .atomic)
        return try ler(regras)
    }
    /// Atualiza só o trecho do app; o que a pessoa escreveu em volta continua lá.
    public func espelharAcessos(_ lista: [Acesso]) throws {
        try preparar()
        let linhas = lista.map { a in
            let d = a.descricao.split(whereSeparator: \.isNewline).joined(separator: " ").replacingOccurrences(of: "|", with: "\\|")
            return "| `\(a.nome)` | \(d) | Cofre do macOS (Keychain) |"
        }
        let bloco = ([Self.inicio, "| Nome | Para que serve | Onde está a senha |", "|---|---|---|"] + linhas + [Self.fim]).joined(separator: "\n")
        var texto = "---\ntipo: referencia\n---\n# Acessos\n\nLista feita pelo Trupe. As senhas não ficam aqui: estão no cofre do macOS.\nPara cadastrar ou trocar uma senha, use a área Cérebro do app.\n\n\(bloco)\n"
        if FileManager.default.fileExists(atPath: acessos.path) {
            texto = try ler(acessos).texto
            if let i = texto.range(of: Self.inicio), let f = texto.range(of: Self.fim), i.lowerBound < f.lowerBound {
                texto.replaceSubrange(i.lowerBound..<f.upperBound, with: bloco)
            } else { texto += "\n\n\(bloco)\n" }
        }
        try Data(texto.utf8).write(to: acessos, options: .atomic)
    }

    public static func montarInstrucoes(regras: String, acessos: [Acesso]) -> String {
        var t = "# Regras fixas do usuário (nota do Obsidian)\n\n\(regras)\n\n# Projeto\n\nSe existir um CLAUDE.md na pasta deste canal, leia-o antes de começar: ele não é carregado sozinho.\n\n# Agendar\n\nAqui você não agenda nada nem volta sozinho mais tarde. Se o usuário quiser algo repetido ou com hora marcada, diga para ele criar em Tarefas agendadas, no menu da Trupe.\n"
        if !acessos.isEmpty {
            t += "\n# Acessos liberados neste canal\n\nEstão em variáveis de ambiente. Use pela variável (por exemplo \"$NOME\"), nunca mostre, grave ou repita o valor.\n"
            // A descrição de uma chave importada traz nomes de pastas, que podem vir de um projeto baixado: aqui vai só o nome.
            for a in acessos { t += a.origem == nil ? "- \(a.nome): \(a.descricao)\n" : "- \(a.nome)\n" }
        }
        return t
    }
}
