import Foundation

/// O que a sala Código mostra de um projeto além dos arquivos. Só aparece o que o projeto tem.
public enum Ferramenta: String, Sendable, CaseIterable, Codable { case codigo, git, containers, banco, rotas }

/// Uma linha de código ou de diferença, já pronta para a tela.
public struct LinhaCodigo: Sendable, Equatable {
    /// `salto` é o pedaço que não mudou e ficou de fora.
    public enum Sinal: Sendable, Equatable { case igual, entrou, saiu, salto }
    /// O número da linha antes e depois da mudança. Num arquivo comum, só `depois`.
    public let antes: Int?, depois: Int?, sinal: Sinal, texto: String
    public init(_ texto: String, _ sinal: Sinal = .igual, antes: Int? = nil, depois: Int? = nil) { self.texto = texto; self.sinal = sinal; self.antes = antes; self.depois = depois }
}

extension LinhaCodigo {
    /// Por sinal, e não por letra: uma letra só pode ter milhares de acentos. Uma linha enorme travaria a tela.
    public static func curta(_ t: String, _ n: Int = 2000) -> String {
        guard t.utf8.count > n, let i = t.unicodeScalars.index(t.startIndex, offsetBy: n, limitedBy: t.endIndex), i < t.endIndex else { return t }
        return String(t[..<i]) + "…"
    }
}

// MARK: o projeto

/// O que dá para saber só pelos nomes e pelo conteúdo da pasta, sem abrir nenhum programa.
public struct RetratoProjeto: Sendable, Equatable {
    /// Sempre começa por `.codigo`.
    public var ferramentas: [Ferramenta]
    public var servicos: [ServicoCompose]
    /// "PostgreSQL 16", "SQLite"… quando dá para saber.
    public var banco: String?
    public var tabelas: [TabelaBanco]
    /// Arquivos de banco SQLite dentro do projeto.
    public var arquivosBanco: [URL]
    /// O que existe, mas não deu para entender. Frases prontas para a tela.
    /// O que ficou de fora dos arquivos do Compose.
    public var recados: [String]
    /// Há mais tabelas do que as de `tabelas`.
    public var maisTabelas = false
    public init(ferramentas: [Ferramenta] = [.codigo], servicos: [ServicoCompose] = [], banco: String? = nil, tabelas: [TabelaBanco] = [], arquivosBanco: [URL] = [], recados: [String] = []) {
        self.ferramentas = ferramentas; self.servicos = servicos; self.banco = banco; self.tabelas = tabelas; self.arquivosBanco = arquivosBanco; self.recados = recados
    }
}

/// Um serviço escrito num arquivo do Docker Compose. Não diz se está no ar.
public struct ServicoCompose: Sendable, Equatable, Identifiable {
    public var id: String { "\(arquivo):\(nome)" }
    public let nome: String, imagem: String?, portas: [String], depende: [String], volumes: [String]
    /// Dentro do projeto, e a linha em que o serviço começa.
    public let arquivo: String, linha: Int
    public init(nome: String, imagem: String?, portas: [String] = [], depende: [String] = [], volumes: [String] = [], arquivo: String, linha: Int) {
        self.nome = nome; self.imagem = imagem; self.portas = portas; self.depende = depende; self.volumes = volumes; self.arquivo = arquivo; self.linha = linha
    }
}

/// Uma tabela descrita no código do projeto.
public struct TabelaBanco: Sendable, Equatable, Identifiable {
    public struct Coluna: Sendable, Equatable {
        /// `detalhe`: "chave", "obrigatório", "liga em clientes".
        public let nome: String, tipo: String, detalhe: String?
        public init(_ nome: String, _ tipo: String, detalhe: String? = nil) { self.nome = nome; self.tipo = tipo; self.detalhe = detalhe }
    }
    public var id: String { "\(arquivo):\(nome)" }
    public let nome: String, colunas: [Coluna], arquivo: String, linha: Int
    public init(nome: String, colunas: [Coluna], arquivo: String, linha: Int) { self.nome = nome; self.colunas = colunas; self.arquivo = arquivo; self.linha = linha }
}

// MARK: rotas

/// Um endereço que o código do projeto atende. Encontrado no texto: não diz se está no ar.
public struct RotaApi: Sendable, Equatable, Identifiable {
    public var id: String { "\(metodo ?? "") \(caminho) \(arquivo):\(linha)" }
    /// Nulo quando o código aceita qualquer um.
    public let metodo: String?
    /// "/api/clientes/:id". Começa por "…/" quando o começo não dá para saber.
    public let caminho: String
    public let arquivo: String, linha: Int
    public init(metodo: String?, caminho: String, arquivo: String, linha: Int) { self.metodo = metodo; self.caminho = caminho; self.arquivo = arquivo; self.linha = linha }
}

// MARK: Git e GitHub

public struct RetratoGit: Sendable, Equatable {
    /// Nulo quando o projeto está numa versão solta, fora de um ramo.
    public var ramo: String?
    /// Quantas versões daqui ainda não foram enviadas, e quantas de lá ainda não vieram. Nulo sem ramo no remoto.
    public var paraEnviar: Int?, paraTrazer: Int?
    public var remoto: RemotoGit?
    public var mudancas: [MudancaGit], ramos: [String], versoes: [VersaoGit]
    /// O histórico não está inteiro aqui.
    public var cortado = false
    public init(ramo: String?, paraEnviar: Int? = nil, paraTrazer: Int? = nil, remoto: RemotoGit? = nil, mudancas: [MudancaGit] = [], ramos: [String] = [], versoes: [VersaoGit] = [], cortado: Bool = false) {
        self.ramo = ramo; self.paraEnviar = paraEnviar; self.paraTrazer = paraTrazer; self.remoto = remoto; self.mudancas = mudancas; self.ramos = ramos; self.versoes = versoes; self.cortado = cortado
    }
}
/// De onde o projeto vem, sem usuário nem senha no endereço.
public struct RemotoGit: Sendable, Equatable {
    /// "github.com" e "dono/projeto".
    public let site: String, projeto: String
    public var noGitHub: Bool { site == "github.com" }
    public var pagina: URL? { noGitHub ? URL(string: "https://github.com/\(projeto)") : nil }
    public init(site: String, projeto: String) { self.site = site; self.projeto = projeto }
}
public struct MudancaGit: Sendable, Equatable, Identifiable {
    public enum Estado: Sendable, Equatable { case novo, mudou, apagado, renomeado, conflito }
    public var id: String { caminho }
    /// `antes`: o nome antigo, quando mudou de nome.
    public let caminho: String, antes: String?, estado: Estado
    public init(_ caminho: String, _ estado: Estado, antes: String? = nil) { self.caminho = caminho; self.estado = estado; self.antes = antes }
}
/// Uma versão gravada (commit).
public struct VersaoGit: Sendable, Equatable, Identifiable {
    public let id: String, assunto: String, autor: String, data: Date
    public var curto: String { String(id.prefix(7)) }
    public init(id: String, assunto: String, autor: String, data: Date) { self.id = id; self.assunto = assunto; self.autor = autor; self.data = data }
}
/// O que mudou num arquivo.
public struct DiferencaArquivo: Sendable, Equatable, Identifiable {
    public var id: String { caminho }
    public let caminho: String, linhas: [LinhaCodigo]
    /// No lugar das linhas: "É uma imagem ou outro arquivo que não é texto.", "Costuma guardar senhas."…
    public let recado: String?
    public init(caminho: String, linhas: [LinhaCodigo], recado: String? = nil) { self.caminho = caminho; self.linhas = linhas; self.recado = recado }
}
/// Um pull request aberto ou uma execução automática (Actions).
public struct ItemGitHub: Sendable, Equatable, Identifiable {
    public enum Estado: Sendable, Equatable { case passou, falhou, rodando, parado }
    public let id: String, titulo: String, detalhe: String, estado: Estado, pagina: URL, data: Date?
    public init(id: String, titulo: String, detalhe: String, estado: Estado, pagina: URL, data: Date?) { self.id = id; self.titulo = titulo; self.detalhe = detalhe; self.estado = estado; self.pagina = pagina; self.data = data }
}

// MARK: containers

public struct ContainerDocker: Sendable, Equatable, Identifiable {
    public enum Estado: Sendable, Equatable { case rodando, comProblema, reiniciando, parado }
    /// `situacao`: "há 3 horas". `servico`, `pasta`: do Compose, quando o container veio dele.
    public let id: String, nome: String, imagem: String, estado: Estado, situacao: String, portas: [String], servico: String?, pasta: String?
    /// O nome do projeto no Compose, que serve para parar tudo de uma vez.
    public let projeto: String?
    public init(id: String, nome: String, imagem: String, estado: Estado, situacao: String, portas: [String], servico: String? = nil, pasta: String? = nil, projeto: String? = nil) {
        self.id = id; self.nome = nome; self.imagem = imagem; self.estado = estado; self.situacao = situacao; self.portas = portas; self.servico = servico; self.pasta = pasta; self.projeto = projeto
    }
}
public enum EstadoDocker: Sendable, Equatable { case semDocker, desligado, ligado([ContainerDocker]) }
public enum AcaoContainer: String, Sendable, CaseIterable { case ligar = "start", parar = "stop", reiniciar = "restart" }

// MARK: dados de um banco

public struct PaginaBanco: Sendable, Equatable {
    /// Nulo é um campo vazio no banco.
    public let colunas: [String], linhas: [[String?]], total: Int
    /// O número interno de cada linha, para mudar exatamente aquela. Nulo quando a tabela não tem.
    public let chaves: [String]?
    public init(colunas: [String], linhas: [[String?]], total: Int, chaves: [String]? = nil) { self.colunas = colunas; self.linhas = linhas; self.total = total; self.chaves = chaves }
}
