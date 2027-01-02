import AppKit
import PainelCore
import SwiftUI

/// Trabalho demorado fora da tela, que para junto com quem espera por ele. `Task.detached` sozinho seguiria até o fim depois de a pessoa sair.
func foraDaTela<T: Sendable>(_ p: TaskPriority, _ f: @escaping @Sendable () -> T) async -> T {
    let t = Task.detached(priority: p, operation: f)
    return await withTaskCancellationHandler { await t.value } onCancel: { t.cancel() }
}

/// O que a sala Código sabe de um projeto além dos arquivos: Git, containers, banco e rotas. Nada disso vai para o disco.
@MainActor @Observable final class EstadoFerramentas {
    /// Com que programas e em que pasta vazia os motores trabalham. Os testes trocam por programas de mentira.
    struct Motores: Sendable { var ambiente: [String: String], vazia: URL, docker: URL?, github: URL? }
    enum AbaGit: CaseIterable { case mudancas, versoes, github }

    let pasta: URL
    private let motores: Motores
    var atual = Ferramenta.codigo
    private(set) var retrato = RetratoProjeto()
    private(set) var lido = false
    init(_ pasta: URL, _ m: Motores) { self.pasta = pasta; motores = m }

    /// Relê o projeto: uma pasta nova pode ganhar Git ou um servidor a qualquer momento.
    func olharProjeto() async {
        let p = pasta, r = await foraDaTela(.utility) { DetectorProjeto.olhar(p) }
        // Parada no meio, a leitura viria pela metade.
        guard !Task.isCancelled else { return }
        if retrato != r { retrato = r }
        lido = true
        // Sumiu do projeto enquanto estava à mostra.
        if !r.ferramentas.contains(atual) { atual = .codigo }
    }
    /// O pedaço do arquivo a partir da linha, para ler sem sair daqui. `esconder`: nos arquivos de configuração, como o Compose, que costumam ter senha escrita.
    func trecho(_ arquivo: String, _ linha: Int, esconder: Bool) async -> PassoCodigo.Parte {
        let p = pasta, u = pasta.appending(path: arquivo)
        return await foraDaTela(.userInitiated) {
            guard case .texto(let t) = Documento.ler(u, dentroDe: p, aceito: false) else { return .init(arquivo, recado: "Este arquivo não abre aqui.") }
            let de = max(linha - 3, 0), linhas = (esconder ? ComposeSemSenhas.linhas(t.texto, ate: de + 120) : t.texto.components(separatedBy: "\n")).dropFirst(de).prefix(120)
            return .init(arquivo, Linguagem(arquivo: arquivo, inicio: t.texto), linhas.enumerated().map { LinhaCodigo(ResumoFerramenta.visivel(LinhaCodigo.curta($1)).0, depois: de + $0 + 1) })
        }
    }

    // MARK: rotas

    private(set) var rotas: [RotaApi]?
    private(set) var maisRotas = false
    var rota: String?
    func lerRotas() async {
        let p = pasta, r = await foraDaTela(.userInitiated) { RotasProjeto.ler(p) }
        guard !Task.isCancelled else { return }
        if rotas != r.rotas { rotas = r.rotas }
        maisRotas = r.mais
    }

    // MARK: Git

    private(set) var git: RetratoGit?
    /// O que deu errado, em palavras simples.
    var recadoGit: String?
    /// O que está sendo feito: "Enviando…".
    private(set) var fazendo: String?
    var abaGit = AbaGit.mudancas
    var mudanca: String?
    var versao: String?
    var itemGitHub: String?
    /// O que a pessoa marcou ou desmarcou. O resto segue a regra: tudo entra, menos o que costuma ter senha.
    private var escolha: [String: Bool] = [:]
    /// Os que costumam ter senha. Conferidos fora da tela, uma vez por leitura: com milhares de arquivos, custa segundos.
    private(set) var sensiveis: Set<String> = []
    var mensagem = ""
    private(set) var diferencas: [DiferencaArquivo]?
    private(set) var pedidos: [ItemGitHub]?
    private(set) var execucoes: [ItemGitHub]?
    private(set) var recadoGitHub: String?

    private var motorGit: GitProjeto { GitProjeto(pasta: pasta, ambiente: motores.ambiente) }
    /// Um conflito se resolve antes, e uma pasta com versões próprias é gravada por ela mesma.
    func podeMarcar(_ c: MudancaGit) -> Bool { c.estado != .conflito && !c.caminho.hasSuffix("/") }
    func marcada(_ c: MudancaGit) -> Bool { podeMarcar(c) && escolha[c.caminho] ?? !sensiveis.contains(c.caminho) }
    func marcar(_ c: MudancaGit, _ v: Bool) { escolha[c.caminho] = v }
    var marcadas: [MudancaGit] { (git?.mudancas ?? []).filter(marcada) }
    var noPrincipal: Bool { ["main", "master"].contains(git?.ramo) }

    func olharGit() async {
        guard fazendo == nil else { return }
        do {
            let r = try await motorGit.olhar()
            guard fazendo == nil, !Task.isCancelled else { return }
            var s = sensiveis
            if git?.mudancas != r.mudancas {
                s = await Task.detached { Set(r.mudancas.map(\.caminho).filter { ArquivoSensivel.motivo(($0 as NSString).lastPathComponent) != nil }) }.value
                guard fazendo == nil, !Task.isCancelled else { return }
            }
            if sensiveis != s { sensiveis = s }
            // O projeto acabou de ganhar o Git: o recado de que ele não tinha já não vale.
            if git == nil { recadoGit = nil }
            if git != r { git = r; escolha = escolha.filter { e in r.mudancas.contains { $0.caminho == e.key } } }
        } catch { if git == nil, !Task.isCancelled { recadoGit = error.localizedDescription } }
    }
    /// De quem é a diferença que está na tela.
    private var dona = ""
    func lerDiferenca() async {
        let id = (abaGit, mudanca, versao), nova = "\(abaGit) \(mudanca ?? "") \(versao ?? "")"
        // Nunca o código de um arquivo com o nome de outro.
        if dona != nova { dona = nova; diferencas = nil }
        let r: [DiferencaArquivo]?
        switch abaGit {
        case .mudancas:
            guard let c = git?.mudancas.first(where: { $0.caminho == mudanca }) else { diferencas = nil; return }
            do { r = [try await motorGit.diferenca(c)] } catch { r = [DiferencaArquivo(caminho: c.caminho, linhas: [], recado: error.localizedDescription)] }
        case .versoes:
            guard let versao else { diferencas = nil; return }
            do { r = try await motorGit.versao(versao) } catch { r = [DiferencaArquivo(caminho: "Versão", linhas: [], recado: error.localizedDescription)] }
        case .github: r = nil
        }
        // A pessoa pode ter escolhido outro item durante a leitura.
        if !Task.isCancelled, id == (abaGit, mudanca, versao), diferencas != r { diferencas = r }
    }
    /// Uma ação por vez, e a tela relê tudo no fim, tenha dado certo ou não.
    @discardableResult func fazerNoGit(_ oQue: String, _ f: @Sendable @escaping (GitProjeto) async throws -> Void) async -> Bool {
        guard fazendo == nil else { return false }
        fazendo = oQue; recadoGit = nil
        var certo = true
        do { try await f(motorGit) } catch { recadoGit = error.localizedDescription; certo = false }
        fazendo = nil; await olharGit()
        return certo
    }
    func gravarVersao() async {
        let t = mensagem.trimmingCharacters(in: .whitespacesAndNewlines), l = marcadas.map(\.caminho)
        guard !t.isEmpty, !l.isEmpty else { return }
        if await fazerNoGit("Gravando…", { try await $0.gravar(t, l) }) { if mensagem.trimmingCharacters(in: .whitespacesAndNewlines) == t { mensagem = "" }; mudanca = nil; diferencas = nil }
    }
    func lerGitHub() async {
        guard let r = git?.remoto, r.noGitHub else { return }
        let g = GitHubProjeto(remoto: r, ambiente: motores.ambiente, pasta: motores.vazia, programa: motores.github)
        do {
            async let a = g.pedidos(), b = g.execucoes()
            let (x, y) = try await (a, b)
            if pedidos != x { pedidos = x }; if execucoes != y { execucoes = y }
            recadoGitHub = nil
        } catch { if !Task.isCancelled { recadoGitHub = error.localizedDescription } }
    }

    // MARK: containers

    private(set) var docker: EstadoDocker?
    private(set) var registros: String?
    private(set) var ocupado: String?
    var recadoDocker: String?
    var item: String?
    private var motorDocker: DockerMac { DockerMac(ambiente: motores.ambiente, pasta: motores.vazia, programa: motores.docker) }
    func olharDocker() async {
        let e = await motorDocker.olhar()
        // Uma leitura interrompida volta como se o Docker estivesse desligado.
        guard !Task.isCancelled else { return }
        if docker != e { docker = e }
        if case .ligado = e { ligando = nil }
    }
    /// Quando a pessoa pediu para ligar o Docker, que leva cerca de um minuto.
    var ligando: Date?
    func lerRegistros(_ id: String?) async {
        guard let id else { registros = nil; return }
        let r: String; do { r = try await motorDocker.registros(id) } catch { r = error.localizedDescription }
        if !Task.isCancelled, registros != r { registros = r }
    }
    func esquecerRegistros() { registros = nil }
    func fazer(_ a: AcaoContainer, _ c: ContainerDocker) async {
        guard ocupado == nil else { return }
        ocupado = c.id; recadoDocker = nil
        do { try await motorDocker.fazer(a, c.id) } catch { recadoDocker = error.localizedDescription }
        await olharDocker(); ocupado = nil
    }

    // MARK: banco

    var tabela: String?
    /// As tabelas de cada banco, um arquivo ou um container, lidas só quando a pessoa abre.
    private(set) var dentro: [URL: [TabelaBanco]] = [:]
    private(set) var dados: PaginaBanco?
    private var lida: String?
    private(set) var recadoBanco: String?
    private func consulta(_ u: URL) -> ConsultaSQLite { ConsultaSQLite(arquivo: u, dentroDe: pasta, pasta: motores.vazia) }
    private func container(_ u: URL) async throws -> BancoContainer { try await .achar(u, projeto: pasta, docker: motorDocker) }
    /// Os bancos deste projeto que rodam em containers no ar. Um que foi aberto continua na lista mesmo se parar.
    var bancosNoAr: [(banco: URL, container: ContainerDocker?)] {
        var l: [(banco: URL, container: ContainerDocker?)] = []
        if case .ligado(let c)? = docker { l = c.filter { BancoContainer($0, projeto: pasta, docker: motorDocker) != nil }.compactMap { c in URL.container(c).map { ($0, c) } } }
        return l + dentro.keys.filter { u in u.noContainer && !l.contains { $0.banco == u } }.sorted { $0.path < $1.path }.map { ($0, nil) }
    }
    /// O projeto usa um banco em container, mas ele não está no ar: o que falta para ver os dados.
    var faltaNoAr: String? {
        guard retrato.servicos.contains(where: { $0.imagem.flatMap(BancoContainer.tipo) != nil }), bancosNoAr.isEmpty else { return nil }
        return switch docker { case .ligado?: "Para ver os dados, suba o banco em Containers."; case .desligado?: "Para ver os dados, ligue o Docker em Containers."; case .semDocker?: "Para ver os dados, falta o Docker neste Mac."; case nil: nil }
    }
    func abrirBanco(_ u: URL) async {
        recadoBanco = nil
        do { let r = u.noContainer ? try await container(u).tabelas() : try await consulta(u).tabelas(); if !Task.isCancelled, atual == .banco { dentro[u] = r } } catch { if !Task.isCancelled { recadoBanco = error.localizedDescription } }
    }
    /// O recado é de um arquivo só: escolher outro item o tira da tela.
    func escolher(_ id: String) { if tabela != id { tabela = id; recadoBanco = nil } }
    func fecharBanco(_ u: URL) { dentro[u] = nil; dados = nil }
    func lerDados(_ u: URL, _ t: String, _ pagina: Int) async {
        // Nunca as linhas de uma tabela com o nome de outra.
        if lida != "\(u.path) \(t)" { dados = nil; lida = "\(u.path) \(t)" }
        let r: Result<PaginaBanco, any Error>; do { r = .success(u.noContainer ? try await container(u).linhas(t, pagina: pagina) : try await consulta(u).linhas(t, pagina: pagina)) } catch { r = .failure(error) }
        guard !Task.isCancelled else { return }
        switch r { case .success(let p): dados = p; recadoBanco = nil; case .failure(let e): dados = nil; recadoBanco = e.localizedDescription }
    }
    /// Os dados ficam só na tela: ao sair daqui, somem.
    func esquecerDados() { dados = nil; dentro = [:]; recadoBanco = nil; registros = nil }
}

extension ModeloPainel {
    var motoresDoCodigo: EstadoFerramentas.Motores {
        var a = AmbienteClaude.variaveis(casa: casa, usuario: usuario)
        // Para enviar por SSH: aqui vai só o endereço do agente do macOS, nunca a chave.
        if let s = ProcessInfo.processInfo.environment["SSH_AUTH_SOCK"], !s.isEmpty { a["SSH_AUTH_SOCK"] = s }
        return .init(ambiente: a, vazia: armazem.raiz.appending(path: "vazia"), docker: codigo.programas.docker, github: codigo.programas.github)
    }
}

extension Ferramenta {
    var nome: String { switch self { case .codigo: "Código"; case .git: "Git"; case .containers: "Containers"; case .banco: "Banco de dados"; case .rotas: "Rotas de API" } }
}

// MARK: a faixa

/// O que este projeto tem. Só aparece quando há mais do que os arquivos.
struct FaixaFerramentas: View {
    let estado: EstadoFerramentas
    var body: some View {
        AbasCheias { ForEach(estado.retrato.ferramentas, id: \.self) { f in aba(f) } }.padding(.horizontal, 12).frame(height: 40).background(Tema.painel).overlay(alignment: .bottom) { Rectangle().fill(Tema.linha).frame(height: 2) }
    }
    private func aba(_ f: Ferramenta) -> some View {
        let ativa = estado.atual == f
        return Button { estado.atual = f } label: {
            Text(f.nome).font(Tema.corpo(12).weight(ativa ? .semibold : .regular)).foregroundStyle(ativa ? Tema.texto : Tema.apagado).lineLimit(1).fixedSize().padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                .overlay(alignment: .bottom) { if ativa { Rectangle().fill(Tema.laranja).frame(height: 3) } }
        }.buttonStyle(.plain).accessibilityLabel(f.nome).accessibilityAddTraits(ativa ? .isSelected : [])
    }
}

/// Abas que ocupam a linha até o fim: cada uma tem o tamanho do nome mais a mesma parte da sobra.
struct AbasCheias: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? naturais(subviews).reduce(0, +), height: proposal.height ?? 40)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let n = naturais(subviews), folga = (b.width - n.reduce(0, +)) / Double(max(n.count, 1)); var x = b.minX
        for (v, l) in zip(subviews, n) { v.place(at: CGPoint(x: x, y: b.minY), proposal: ProposedViewSize(width: max(l + folga, 0), height: b.height)); x += l + folga }
    }
    private func naturais(_ s: Subviews) -> [Double] { s.map { $0.sizeThatFits(.unspecified).width } }
}

struct TelaFerramenta: View {
    let espaco: EspacoProjeto
    var body: some View {
        switch espaco.ferramentas.atual {
        case .codigo: EmptyView()
        case .git: GitView(espaco: espaco, estado: espaco.ferramentas)
        case .containers: ContainersView(espaco: espaco, estado: espaco.ferramentas)
        case .banco: BancoView(espaco: espaco, estado: espaco.ferramentas)
        case .rotas: RotasView(espaco: espaco, estado: espaco.ferramentas)
        }
    }
}

// MARK: peças comuns

/// A lista de um lado e o que foi escolhido do outro, até o fim da tela.
struct DuasPartes<Lista: View, Detalhe: View>: View {
    @ViewBuilder let lista: () -> Lista
    @ViewBuilder let detalhe: () -> Detalhe
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                lista().padding(14).frame(width: min(max(g.size.width * 0.38, 270), 480)).frame(maxHeight: .infinity, alignment: .top)
                Rectangle().fill(Tema.linha).frame(width: 2)
                detalhe().padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// Uma lista com pesquisa e páginas. As linhas dividem a sobra, para não ficar uma faixa vazia antes do rodapé.
struct ListaDeItens<T: Identifiable, Linha: View>: View {
    let itens: [T], pesquisa: String, vazio: String
    var alto = 46.0
    /// Numa sala inteira, com o personagem dela: a pesquisa e as páginas ficam sempre à vista, como nas outras salas.
    var sala: Fantasia?
    let texto: (T) -> String, conta: (Int) -> String
    @ViewBuilder let linha: (T) -> Linha
    @State private var busca = ""
    @State private var pagina = 0

    var body: some View {
        let t = busca.trimmingCharacters(in: .whitespacesAndNewlines), achados = t.isEmpty ? itens : itens.filter { texto($0).localizedStandardContains(t) }
        VStack(spacing: 10) {
            if sala != nil || itens.count > 5 || !t.isEmpty {
                TextField(pesquisa, text: Binding(get: { busca }, set: { if $0 != busca { busca = $0; pagina = 0 } }), prompt: Text(pesquisa).foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).padding(9).caixaPixel(Tema.painel)
            }
            if achados.isEmpty {
                VStack(spacing: 18) {
                    // Numa janela baixa, só o texto.
                    if let sala { ViewThatFits(in: .vertical) { Bichinho(fantasia: sala, ponto: 6); Color.clear.frame(height: 0) } }
                    Text(itens.isEmpty ? vazio : "Nada encontrado para essa pesquisa.").foregroundStyle(Tema.apagado).multilineTextAlignment(.center).frame(maxWidth: sala == nil ? .infinity : 460).layoutPriority(1)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if sala != nil { RodapePaginas(texto: conta(0), pagina: 0, paginas: 1) { _ in } }
            } else {
                GeometryReader { g in
                    let espaco = 8.0, area = g.size.height - (sala == nil ? 36 : 44), cabem = max(1, Int((area + espaco) / (alto + espaco))), paginas = (achados.count + cabem - 1) / cabem, n = min(pagina, paginas - 1)
                    let sobra = (area + espaco) / Double(min(cabem, achados.count)) - espaco - alto
                    VStack(spacing: 10) {
                        VStack(spacing: espaco) { ForEach(achados.dropFirst(n * cabem).prefix(cabem)) { linha($0).frame(height: alto + min(max(sobra, 0), 14)) } }.frame(maxHeight: .infinity, alignment: .top)
                        if sala == nil { rodape(conta(achados.count), n, paginas) } else { RodapePaginas(texto: conta(achados.count), pagina: n, paginas: paginas) { pagina = $0 } }
                    }
                }
            }
        }
    }
    /// O das outras salas não cabe numa coluna estreita: aqui os botões são setas, e só aparecem quando há mais de uma página.
    private func rodape(_ t: String, _ n: Int, _ paginas: Int) -> some View {
        HStack(spacing: 6) {
            Text(t).foregroundStyle(Tema.apagado).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if paginas > 1 {
                seta("Página anterior", 1, n > 0) { pagina = n - 1 }
                Text("\(n + 1) de \(paginas)").fixedSize().accessibilityLabel("Página \(n + 1) de \(paginas)")
                seta("Próxima página", -1, n + 1 < paginas) { pagina = n + 1 }
            }
        }.font(Tema.corpo(12)).frame(height: 26)
    }
    private func seta(_ nome: String, _ lado: Double, _ ativa: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) { SetaPixel().fill(Tema.laranja).frame(width: 8, height: 12).scaleEffect(x: lado).frame(width: 28, height: 26).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(!ativa).opacity(ativa ? 1 : 0.3).help(nome).accessibilityLabel(nome)
    }
}

/// Uma linha das listas: o que é, um detalhe embaixo e, se couber, uma etiqueta.
struct LinhaDeItem<Antes: View>: View {
    let titulo: String, detalhe: String, escolhida: Bool
    var etiqueta: (String, Color)?
    /// Num caminho, o fim importa tanto quanto o começo.
    var corte = Text.TruncationMode.tail
    let acao: () -> Void
    @ViewBuilder let antes: () -> Antes
    var body: some View {
        HStack(spacing: 8) {
            antes()
            Button(action: acao) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ResumoFerramenta.visivel(titulo).0).lineLimit(1).truncationMode(corte)
                        if !detalhe.isEmpty { Text(ResumoFerramenta.visivel(detalhe).0).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(corte) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if let (t, c) = etiqueta { Text(t).font(Tema.corpo(11).weight(.semibold)).foregroundStyle(c).fixedSize() }
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(escolhida ? [.isButton, .isSelected] : .isButton)
        }.padding(.horizontal, 10).frame(maxHeight: .infinity).caixaPixel(escolhida ? Tema.elevado : Tema.painel, borda: escolhida ? Tema.laranja : Tema.linha, degrau: 3).help(titulo)
    }
}
extension LinhaDeItem where Antes == EmptyView {
    init(titulo: String, detalhe: String, escolhida: Bool, etiqueta: (String, Color)? = nil, corte: Text.TruncationMode = .tail, acao: @escaping () -> Void) { self.init(titulo: titulo, detalhe: detalhe, escolhida: escolhida, etiqueta: etiqueta, corte: corte, acao: acao, antes: { EmptyView() }) }
}

/// O alto do lado direito: o que está escolhido e o que dá para fazer com ele.
struct CabecalhoDetalhe<Botoes: View>: View {
    let titulo: String, detalhe: String
    @ViewBuilder let botoes: () -> Botoes
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(ResumoFerramenta.visivel(titulo).0).font(Tema.corpo(14).weight(.semibold)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                if !detalhe.isEmpty { Text(ResumoFerramenta.visivel(detalhe).0).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.tail).help(detalhe) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            botoes()
        }.frame(minHeight: 36)
    }
}
struct AvisoSimples: View {
    let texto: String
    init(_ t: String) { texto = t }
    var body: some View {
        VStack(spacing: 18) {
            Bichinho(fantasia: .programador, ponto: 6)
            Text(texto).foregroundStyle(Tema.apagado).multilineTextAlignment(.center).frame(maxWidth: 420)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
/// O arquivo a partir de uma linha, com o botão que abre no editor.
struct TrechoDeArquivo: View {
    let espaco: EspacoProjeto, arquivo: String, linha: Int
    var esconder = false
    @State private var parte: PassoCodigo.Parte?
    var body: some View {
        Group { if let parte { CodigoEmLinhas(partes: [parte]) } else { Color.clear } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: "\(arquivo):\(linha)") { parte = nil; let p = await espaco.ferramentas.trecho(arquivo, linha, esconder: esconder); if !Task.isCancelled { parte = p } }
    }
}
struct AbrirNoEditor: View {
    let espaco: EspacoProjeto, arquivo: String, linha: Int
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        Button("Abrir no editor") { m.abrirArquivo(espaco.pasta.appending(path: arquivo), em: espaco, sensivel: ArquivoSensivel.motivo((arquivo as NSString).lastPathComponent), linha: linha) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize()
    }
}
