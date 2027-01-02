import AppKit
import PainelCore
import SwiftUI

/// O projeto inteiro no Docker: subir, construir de novo, parar e derrubar. Nada disso vai para o disco.
@MainActor @Observable final class EstadoProjetoDocker {
    let pasta: URL
    @ObservationIgnored private let motores: EstadoFerramentas.Motores
    /// Os testes usam uma pasta de mentira: a de verdade só vale com a assinatura da Docker.
    @ObservationIgnored var aplicativo: @Sendable () -> URL? = { DockerMac.aplicativo() }
    /// Com outro app na frente, ninguém está olhando: a leitura espera. Num teste, o app nunca está na frente.
    @ObservationIgnored var emUso: () -> Bool = { NSApp.isActive }
    init(_ pasta: URL, _ m: EstadoFerramentas.Motores) { self.pasta = pasta; motores = m }

    /// O arquivo do Compose que a pessoa escolheu, quando há mais de um.
    var arquivo: String?
    /// Lê os registros a cada segundo.
    var aoVivo = false
    var recado: String?
    /// O que está sendo feito: "Parando tudo…".
    private(set) var fazendo: String?
    /// O terminal em que o projeto está subindo.
    private(set) var subida: TerminalAberto?
    var subindo: Bool { subida.map { $0.codigo == nil } ?? false }
    var ocupado: Bool { fazendo != nil || subindo }

    // MARK: o que é deste projeto

    /// O que o Docker tem de um arquivo do Compose: os containers que nasceram na pasta dele, com os nomes que ela usa lá.
    struct Situacao { var containers: [ContainerDocker] = [], nomes: [String] = []; var noAr: [ContainerDocker] { containers.filter { $0.estado != .parado } } }
    func situacao(_ arquivo: String, _ d: EstadoDocker?) -> Situacao {
        guard case .ligado(let todos)? = d else { return Situacao() }
        let p = lugar(arquivo), l = todos.filter { $0.pasta == p }
        return Situacao(containers: l, nomes: Set(l.compactMap(\.projeto)).sorted())
    }
    /// A pasta em que o arquivo está, como o Docker a anota em cada container.
    func lugar(_ arquivo: String) -> String { compose(arquivo).deletingLastPathComponent().path }
    private func compose(_ arquivo: String) -> URL { pasta.standardizedFileURL.appending(path: arquivo) }
    /// Dois projetos com o mesmo nome são um só para o Docker: mexer em um mexeria no outro.
    private func conferirNome(_ nomes: [String], _ arquivo: String, _ d: EstadoDocker?) throws {
        guard case .ligado(let todos)? = d, !nomes.isEmpty else { throw ErroDocker.projetoDesconhecido }
        if let x = todos.first(where: { $0.projeto.map(nomes.contains) ?? false && $0.pasta != lugar(arquivo) }) { throw ErroDocker.nomeDeOutro(Pergunta.citar(x.pasta ?? "outra pasta", 120)) }
    }
    /// O arquivo que o Docker usaria sozinho, se houver: um projeto pode ter outros, para o servidor ou para testes.
    static func principal(_ arquivos: [String]) -> String? { arquivos.first { comuns.contains(nome($0)) } ?? arquivos.first }
    private static let comuns = ["compose.yaml", "compose.yml", "docker-compose.yml", "docker-compose.yaml"]
    private static func nome(_ arquivo: String) -> String { (arquivo as NSString).lastPathComponent }
    /// O que escrever no terminal, já na pasta do arquivo. Um nome que o shell entenderia de outro jeito não entra num comando para copiar.
    static func comando(_ arquivo: String) -> String {
        let n = nome(arquivo), simples = n.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0 & 0xDF) || [45, 46, 95].contains($0) }
        return comuns.contains(n) || !simples ? "docker compose up -d" : "docker compose -f \(n) up -d"
    }

    // MARK: agir

    private var docker: DockerMac { DockerMac(ambiente: motores.ambiente, pasta: motores.vazia, programa: motores.docker) }
    private var configuracao: URL { motores.vazia.deletingLastPathComponent().appending(path: "docker-compose") }
    @ObservationIgnored private var copiado: String?
    /// Conferir a assinatura do Docker lê o disco.
    private func motor() async -> ComposeMac {
        let d = docker, c = configuracao, app = aplicativo
        return await foraDaTela(.userInitiated) { ComposeMac(d, configuracao: c, aplicativo: app()) }
    }
    func conferir(_ arquivo: String) async -> ComposeConfiavel.Leitura { let u = compose(arquivo), p = pasta; return await foraDaTela(.userInitiated) { ComposeConfiavel.ler(u, projeto: p) } }
    /// Com que nome ele sobe: o que já tem no Docker, para não virar um segundo projeto, ou o do arquivo.
    func nome(_ l: ComposeConfiavel.Leitura, _ arquivo: String, _ d: EstadoDocker?) throws -> String {
        let usados = situacao(arquivo, d).nomes
        guard let n = l.nome.flatMap({ usados.isEmpty || usados.contains($0) ? $0 : nil }) ?? usados.first else { throw ErroDocker.projetoDesconhecido }
        try conferirNome([n], arquivo, d); return n
    }
    /// `visto` é o que a pessoa leu na pergunta: se o arquivo mudou depois, o sim não vale.
    func subir(_ arquivo: String, visto: ComposeConfiavel.Leitura, nome: String, construir: Bool, abrir: (ComandoDocker) -> TerminalAberto?) async {
        guard !ocupado else { return }
        fazendo = "Preparando…"; recado = nil
        do {
            guard visto.motivos.isEmpty, await conferir(arquivo) == visto else { throw ErroDocker.composeMudou }
            copiado = nome; subida = abrir(try await motor().subir(compose(arquivo), visto: visto, projeto: nome, construir: construir))
        } catch { recado = error.localizedDescription }
        if subida == nil { apagarCopia() }
        fazendo = nil
    }
    private func apagarCopia() { if let n = copiado { ComposeMac.esquecer(n, em: configuracao); copiado = nil } }
    /// Quem fechou o terminal no meio já sabe que parou: `aVista` diz se ele continua aberto.
    func terminouDeSubir(aVista: Bool) {
        if aVista, let c = subida?.codigo, c != 0 { recado = "O Docker não conseguiu subir tudo. O motivo está no terminal, aqui embaixo." }
        subida = nil; apagarCopia()
    }
    /// Quem chama já perguntou. Os nomes são relidos agora: entre a pergunta e o sim, outro projeto pode ter aparecido.
    func parar(_ arquivo: String, _ f: EstadoFerramentas) async { await comTodos("Parando tudo…", arquivo, f) { try await $0.parar($1) } }
    func derrubar(_ arquivo: String, _ f: EstadoFerramentas) async { await comTodos("Derrubando…", arquivo, f) { try await $0.derrubar($1) } }
    private func comTodos(_ oQue: String, _ arquivo: String, _ f: EstadoFerramentas, _ acao: @escaping (ComposeMac, String) async throws -> Void) async {
        await fazer(oQue, f) { [self] in
            await f.olharDocker()
            let nomes = situacao(arquivo, f.docker).nomes; try conferirNome(nomes, arquivo, f.docker)
            let m = await motor(); for n in nomes { try await acao(m, n) }
        }
    }
    func remover(_ c: ContainerDocker, _ f: EstadoFerramentas) async { let d = docker; await fazer("Removendo…", f) { try await d.remover(c.id) } }
    func entrar(_ c: ContainerDocker) throws -> ComandoDocker { try docker.entrar(c.id) }
    /// Uma ação por vez, e a lista é relida no fim, tenha dado certo ou não.
    private func fazer(_ oQue: String, _ f: EstadoFerramentas, _ acao: () async throws -> Void) async {
        guard !ocupado, f.ocupado == nil else { return }
        fazendo = oQue; recado = nil
        do { try await acao() } catch { recado = error.localizedDescription }
        await f.olharDocker(); fazendo = nil
    }
}

// MARK: as perguntas

extension ModeloPainel {
    /// Confere o arquivo e, se der para confiar nele, mostra o que vai rodar. Só o sim abre o terminal.
    func pedirParaSubir(_ arquivo: String, em e: EspacoProjeto, construir: Bool) async {
        let p = e.projetoDocker, l = await p.conferir(arquivo), pasta = e.pasta.appending(path: arquivo).deletingLastPathComponent()
        guard l.motivos.isEmpty else {
            pergunta = Pergunta(titulo: "A Trupe não sobe este projeto", texto: "O arquivo \(Pergunta.citar(arquivo)) pede algo que pode alcançar o seu Mac, ou que não deu para conferir. Se você conhece quem fez e confia, abra o terminal e rode: \(EstadoProjetoDocker.comando(arquivo))", trecho: l.motivos.joined(separator: "\n"), fantasia: .programador, acao: "Abrir o terminal") { [self] in novoTerminal(em: e, pasta: pasta) }
            return
        }
        let nome: String; do { nome = try p.nome(l, arquivo, e.ferramentas.docker) } catch { p.recado = error.localizedDescription; return }
        let nova = p.situacao(arquivo, e.ferramentas.docker).containers.isEmpty, redes = l.redesDeFora.map { Pergunta.citar($0, 40) }
        let texto = "O Docker baixa o que falta\(construir ? ", monta tudo de novo" : "") e roda os programas deste projeto no seu Mac. O andamento aparece no terminal, e fechar o terminal cancela."
            + (nova ? " É a primeira vez dele aqui: só continue se confia em quem fez. No Docker ele se chama \(Pergunta.citar(nome)) e usa o que já estiver guardado com esse nome." : construir ? " O que está no ar pode reiniciar." : "")
            + Self.naRede(l.servicos) + (redes.isEmpty ? "" : " Ele precisa \(redes.count == 1 ? "da rede \(redes[0]), que já tem" : "das redes \(redes.joined(separator: ", ")), que já têm") de existir neste Mac.")
        pergunta = Pergunta(titulo: construir ? "Construir de novo?" : "Subir o projeto?", texto: texto, trecho: l.servicos.map(Self.frase).joined(separator: "\n"), fantasia: .programador, acao: construir ? "Construir" : "Subir", perigo: nova) { [self] in
            Task {
                await p.subir(arquivo, visto: l, nome: nome, construir: construir) { c in
                    let antes = e.terminais.count
                    novoTerminal(em: e, programa: c.programa, argumentos: c.argumentos, ambiente: c.ambiente, pasta: c.pasta)
                    return e.terminais.count > antes ? e.terminais.last : nil
                }
            }
        }
    }
    /// Uma porta sem endereço vale para todos: quem está no mesmo Wi-Fi também entra por ela.
    static func naRede(_ l: [ServicoCompose]) -> String {
        let p = l.flatMap(\.portas).filter { t in !["127.", "localhost:", "[::1]:"].contains { t.hasPrefix($0) } }
        return p.isEmpty ? "" : " \(p.count == 1 ? "A porta \(p[0]) fica aberta" : "As portas \(p.prefix(6).joined(separator: ", "))\(p.count > 6 ? " e outras" : "") ficam abertas") também para quem estiver na mesma rede que este Mac."
    }
    /// "db: postgres:16-alpine, porta 5432:5432".
    private static func frase(_ s: ServicoCompose) -> String {
        "\(s.nome): \(s.imagem ?? "montado pelo próprio projeto")" + (s.portas.isEmpty ? "" : ", \(s.portas.count == 1 ? "porta" : "portas") \(s.portas.joined(separator: ", "))")
    }
    func pedirParaPararTudo(_ arquivo: String, em e: EspacoProjeto) {
        let n = e.projetoDocker.situacao(arquivo, e.ferramentas.docker).noAr
        pergunta = Pergunta(titulo: "Parar tudo?", texto: "\(n.count == 1 ? "O container deste projeto para" : "Os \(n.count) containers deste projeto param") de responder até você subir de novo. Os dados continuam guardados. Isso vale só para o Docker deste Mac.", trecho: n.map(\.nome).joined(separator: "\n"), fantasia: .programador, acao: "Parar tudo") { Task { await e.projetoDocker.parar(arquivo, e.ferramentas) } }
    }
    func pedirParaDerrubar(_ arquivo: String, em e: EspacoProjeto) {
        let l = e.projetoDocker.situacao(arquivo, e.ferramentas.docker).containers, vazios = ComposeMac.semLugarParaOsDados(l, e.ferramentas.retrato.servicos.filter { $0.arquivo == arquivo }).map { Pergunta.citar($0, 40) }
        let aviso = vazios.isEmpty ? "" : " Atenção: \(vazios.joined(separator: ", ")) \(vazios.count == 1 ? "guarda" : "guardam") os dados só dentro do container. Eles se perdem, e o próximo nasce vazio. Para só desligar, use “Parar tudo”."
        pergunta = Pergunta(titulo: "Derrubar o projeto?", texto: "\(l.count == 1 ? "O container deste projeto sai" : "Os \(l.count) containers deste projeto saem") do Docker deste Mac, com os registros e o que estava só dentro deles. Os arquivos do projeto e os dados guardados fora dos containers continuam.\(aviso)", trecho: l.map(\.nome).joined(separator: "\n"), fantasia: .programador, acao: "Derrubar", perigo: true) { Task { await e.projetoDocker.derrubar(arquivo, e.ferramentas) } }
    }
    func pedirParaRemover(_ c: ContainerDocker, em e: EspacoProjeto) {
        pergunta = Pergunta(titulo: "Remover o container?", texto: "\(Pergunta.citar(c.nome)) sai do Docker deste Mac, com os registros e o que estava só dentro dele. Não dá para recuperar. Os dados guardados fora dele continuam.", fantasia: .programador, acao: "Remover", perigo: true) { Task { await e.projetoDocker.remover(c, e.ferramentas) } }
    }
    func entrarNoContainer(_ c: ContainerDocker, em e: EspacoProjeto) {
        do { let x = try e.projetoDocker.entrar(c); novoTerminal(em: e, programa: x.programa, argumentos: x.argumentos, ambiente: x.ambiente, pasta: x.pasta) } catch { e.projetoDocker.recado = error.localizedDescription }
    }
}
