import Foundation

/// O projeto inteiro no Docker deste Mac. O `docker compose` só é usado para agir, nunca para ler: `config` e parecidos mostram as senhas.
/// Quem chama já perguntou à pessoa, e o arquivo já passou por `ComposeConfiavel`.
///
/// Fica de fora, de propósito: `--yes`, que aceitaria sozinho recriar um volume e perder os dados, e `-v`, `--rmi` e `prune`, que apagam sem volta.
public struct ComposeMac: Sendable {
    static let maiorNome = 200
    private let docker: DockerMac, configuracao: URL, aplicativo: URL?

    /// `configuracao`: uma pasta só para isto. A comum da Trupe é vazia, e sem dizer onde o Compose está ele nem existe; a da pessoa pode apontar para um servidor.
    /// `aplicativo`: o de `DockerMac.aplicativo`, com a assinatura conferida.
    public init(_ docker: DockerMac, configuracao: URL, aplicativo: URL?) { self.docker = docker; self.configuracao = configuracao; self.aplicativo = aplicativo }

    /// Começa por letra ou número: nunca vira uma opção do comando.
    public static func nomeValido(_ n: String) -> Bool {
        func letra(_ b: UInt8) -> Bool { (97...122).contains(b) || (48...57).contains(b) }
        return (1...maiorNome).contains(n.utf8.count) && letra(n.utf8.first ?? 0) && n.utf8.allSatisfy { letra($0) || $0 == 45 || $0 == 95 }
    }

    /// Para rodar num terminal, à vista: baixar e montar demora, e o Docker pode ter perguntas.
    /// O arquivo e o nome vão escritos: sem eles, o `.env` do projeto escolheria outros.
    /// O Docker recebe uma cópia do texto que foi conferido, só para a pessoa: o do projeto poderia ser trocado entre a conferência e a leitura dele.
    public func subir(_ arquivo: URL, visto: ComposeConfiavel.Leitura, projeto: String, construir: Bool) throws -> ComandoDocker {
        guard Self.nomeValido(projeto), visto.motivos.isEmpty else { throw ErroDocker.projetoDesconhecido }
        let v = try ambiente(), copia = configuracao.appending(path: "\(projeto).yml")
        try ArquivoPrivado.gravar(Data(visto.texto.utf8), em: copia)
        return try docker.comando(["compose", "-p", projeto, "-f", copia.path, "--project-directory", arquivo.deletingLastPathComponent().path, "up", "-d"] + (construir ? ["--build"] : []), v)
    }
    /// Depois de subir, a cópia não serve mais: o Compose pode ter uma senha escrita.
    public static func esquecer(_ projeto: String, em configuracao: URL) { if nomeValido(projeto) { try? FileManager.default.removeItem(at: configuracao.appending(path: "\(projeto).yml")) } }
    public func parar(_ projeto: String) async throws { try await agir(projeto, "stop", .naoParouTudo) }
    /// Tira os containers e as redes do projeto. Os volumes ficam.
    public func derrubar(_ projeto: String) async throws { try await agir(projeto, "down", .naoDerrubou) }

    private func agir(_ projeto: String, _ acao: String, _ erro: ErroDocker) async throws {
        guard Self.nomeValido(projeto) else { throw ErroDocker.projetoDesconhecido }
        // Cada container tem dez segundos para terminar sozinho, e os que dependem de outros esperam a vez.
        guard try await docker.rodar(["compose", "-p", projeto, acao], ambiente(), .seconds(180), teto: 256 * 1024).codigo == 0 else { throw erro }
    }
    /// A configuração é refeita a cada vez: vale só o que está escrito aqui.
    private func ambiente() throws -> [String: String] {
        guard let pecas = aplicativo?.appending(path: "Contents/Resources/cli-plugins"), FileManager.default.isExecutableFile(atPath: pecas.appending(path: "docker-compose").path) else { throw ErroDocker.semCompose }
        try ArquivoPrivado.pasta(configuracao)
        try ArquivoPrivado.gravar(JSONEncoder().encode(["cliPluginsExtraDirs": [pecas.path]]), em: configuracao.appending(path: "config.json"))
        // O `.env` do projeto também poderia pedir para apagar o que não está no arquivo.
        return docker.ambiente.merging(["DOCKER_CONFIG": configuracao.path, "COMPOSE_REMOVE_ORPHANS": "false"]) { $1 }
    }

    // MARK: o que se perde

    private static let lugaresDeDados = ["/var/lib/postgresql", "/var/lib/mysql", "/data/db", "/var/opt/mssql", "/bitnami/", "/home/postgres/pgdata"]
    /// Os bancos que guardam os dados só dentro do container: removido, o próximo nasce vazio. Na dúvida, avisa.
    public static func semLugarParaOsDados(_ containers: [ContainerDocker], _ servicos: [ServicoCompose]) -> [String] {
        containers.filter { DetectorProjeto.bancoDaImagem($0.imagem) != nil }.filter { c in
            guard let s = servicos.first(where: { $0.nome == c.servico }) else { return true }
            return !s.volumes.contains { v in let p = v.split(separator: ":"); return p.count > 1 && lugaresDeDados.contains { p[1].hasPrefix($0) } }
        }.map { $0.servico ?? $0.nome }
    }
}
