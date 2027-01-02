import PainelCore
import SwiftUI

/// O que o Git faz além de gravar e enviar: trocar de ramo, descartar, guardar de lado, desfazer e pedir a revisão. Nada disso vai para o disco.
@MainActor @Observable final class EstadoGitMais {
    let pasta: URL
    @ObservationIgnored private let motores: EstadoFerramentas.Motores
    init(_ pasta: URL, _ m: EstadoFerramentas.Motores) { self.pasta = pasta; motores = m }
    private var motorGit: GitProjeto { GitProjeto(pasta: pasta, ambiente: motores.ambiente) }

    // MARK: guardados

    private(set) var guardados: [GuardadoGit] = []
    /// A aba dos guardados está à mostra, no lugar das outras.
    var vendoGuardados = false
    var guardado: String?
    /// O que há no guardado escolhido. Não muda nunca: basta ler uma vez.
    private(set) var dentro: [DiferencaArquivo]?
    @ObservationIgnored private var dono: String?
    func olhar() async {
        guard let l = try? await motorGit.guardados(), !Task.isCancelled else { return }
        if guardados != l { guardados = l }
        if l.isEmpty, vendoGuardados { vendoGuardados = false }
    }
    func lerGuardado() async {
        guard let id = guardado, dono != id || dentro == nil else { return }
        dono = id; dentro = nil
        let r: [DiferencaArquivo]; do { r = try await motorGit.guardado(id) } catch { r = [DiferencaArquivo(caminho: "Guardado", linhas: [], recado: error.localizedDescription)] }
        if !Task.isCancelled, guardado == id { dentro = r }
    }
    /// O motivo de a última versão não poder ser desfeita.
    func impedeDesfazer(_ id: String) async -> String? { do { try await motorGit.conferirDesfazer(id); return nil } catch { return error.localizedDescription } }

    // MARK: pull request

    struct Pedido: Equatable { var titulo = "", texto = "" }
    /// O que a pessoa está escrevendo. Continua ali ao olhar outro item, outra aba ou outra tela.
    var pedido: Pedido?
    /// O formulário está à mostra.
    var pedindo = false
    /// Como ele veio: sem mexer, acompanha o ramo.
    @ObservationIgnored private var inicial: Pedido?
    func abrirPedido(_ g: RetratoGit) {
        if pedido == nil || pedido == inicial { pedido = Pedido(titulo: g.versoes.first?.assunto ?? ""); inicial = pedido }
        pedindo = true
    }
    func fecharPedido() { pedido = nil; pedindo = false }
    /// O ramo principal do projeto no GitHub, para onde o pedido vai.
    private(set) var destino: String?
    private(set) var recadoPedido: String?
    func gitHub(_ r: RemotoGit) -> GitHubProjeto { GitHubProjeto(remoto: r, ambiente: motores.ambiente, pasta: motores.vazia, programa: motores.github) }
    func lerDestino(_ r: RemotoGit) async {
        destino = nil; recadoPedido = nil
        do { let d = try await gitHub(r).ramoPadrao(); if !Task.isCancelled { destino = d } } catch { if !Task.isCancelled { recadoPedido = error.localizedDescription } }
    }
}

extension MudancaGit {
    /// Um projeto dentro do projeto aparece na lista, mas quem mexe nele é ele mesmo.
    var outroProjeto: Bool { caminho.hasSuffix("/") }
}

// MARK: as ações

extension ModeloPainel {
    /// Estas ações trocam arquivos por baixo do editor: o que a pessoa escreveu vai antes para o disco.
    private func semPerderTexto(_ e: EspacoProjeto, _ fazer: @escaping @MainActor () -> Void) {
        let d = e.documentos.filter(\.sujo)
        guard !d.isEmpty else { return fazer() }
        pergunta = Pergunta(titulo: "Salvar antes?", texto: (d.count == 1 ? "O que você escreveu em \(Pergunta.citar(d[0].nome)) ainda não foi salvo." : "\(d.count) arquivos abertos no editor ainda não foram salvos.") + " Isto mexe nos arquivos do projeto, e o que não estiver salvo ficaria de fora.",
                            fantasia: .programador, acao: "Salvar e continuar") { [self] in Task {
            for x in d where x.sujo { guard await salvar(x, em: e) else { e.ferramentas.recadoGit = "\(Pergunta.citar(x.nome)) não foi salvo. Abra o arquivo, resolva o que ele pede e tente de novo."; return } }
            await e.ferramentas.olharGit(); fazer()
        } }
    }
    /// Uma conversa trabalhando nesta pasta, numa dentro dela ou numa em volta: a mesma regra das tarefas agendadas.
    private func claudeAqui(_ e: EspacoProjeto) -> String? {
        func dentro(_ a: String, _ b: String) -> Bool { a == b || a.hasPrefix(b.hasSuffix("/") ? b : b + "/") }
        let aqui = e.pasta.standardizedFileURL.path, geral = pastaProjetos.path
        let c = canais.first { c in let p = URL(filePath: c.pasta).standardizedFileURL.path; return p != geral && carregado(c.id)?.ocupado == true && (dentro(p, aqui) || dentro(aqui, p)) }
        return c.map { "O Claude está trabalhando nesta pasta agora, em \(Pergunta.citar($0.titulo)), e pode mexer nos mesmos arquivos." }
    }
    private func frase(_ partes: String?...) -> String { partes.compactMap(\.self).joined(separator: " ") }

    func trocarRamo(_ nome: String, em e: EspacoProjeto) {
        let f = e.ferramentas
        guard f.fazendo == nil, let g = f.git, nome != g.ramo else { return }
        semPerderTexto(e) { [self] in
            let ir: @MainActor () -> Void = { Task { await f.fazerNoGit("Trocando…") { try await $0.trocarRamo(nome) } } }
            let n = f.git?.mudancas.filter { !$0.outroProjeto }.count ?? 0, claude = claudeAqui(e)
            guard n > 0 || claude != nil else { return ir() }
            let vao = n == 0 ? nil : (n == 1 ? "Um arquivo mudado ainda não foi gravado e vai junto." : "\(n) arquivos mudados ainda não foram gravados e vão junto.") + " Se algo bater de frente com o outro ramo, nada muda."
            pergunta = Pergunta(titulo: "Trocar de ramo?", texto: frase(vao, claude), fantasia: .programador, destinos: [(ResumoFerramenta.visivel(g.ramo ?? "versão solta").0, String(ResumoFerramenta.visivel(nome).0.prefix(28)))], acao: "Trocar", fazer: ir)
        }
    }

    func descartar(_ c: MudancaGit, em e: EspacoProjeto) {
        let f = e.ferramentas, lixeira = preparador.lixeira, nome = Pergunta.citar((c.caminho as NSString).lastPathComponent)
        guard f.fazendo == nil, f.podeMarcar(c) else { return }
        semPerderTexto(e) { [self] in
            let ir: @MainActor () -> Void = { Task { await f.fazerNoGit(c.estado == .apagado ? "Recuperando…" : "Descartando…") { try await $0.descartar(c, lixeira: lixeira) } } }
            if c.estado == .apagado {
                pergunta = Pergunta(titulo: "Recuperar o arquivo?", texto: frase("\(nome) volta para a pasta como estava na última versão gravada.", claudeAqui(e)), fantasia: .programador, acao: "Recuperar", fazer: ir); return
            }
            let volta = switch c.estado {
            case .novo: "\(nome) ainda não está em nenhuma versão e sai do projeto."
            case .renomeado: "\(nome) volta a se chamar \(Pergunta.citar(((c.antes ?? c.caminho) as NSString).lastPathComponent)), como na última versão gravada."
            default: "\(nome) volta a ser como na última versão gravada."
            }
            pergunta = Pergunta(titulo: "Descartar a mudança?", texto: frase(volta, "O que está na pasta agora vai para a Lixeira do Mac.", claudeAqui(e)), fantasia: .programador, destinos: [(ResumoFerramenta.visivel(c.caminho).0, "Lixeira")], acao: "Descartar", perigo: true, fazer: ir)
        }
    }

    func guardarDeLado(em e: EspacoProjeto) {
        let f = e.ferramentas
        guard f.fazendo == nil else { return }
        semPerderTexto(e) { [self] in
            let l = (f.git?.mudancas ?? []).filter { !$0.outroProjeto }, escrito = f.mensagem.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let p = l.first else { return }
            // O que a pessoa já escreveu diz melhor o que é. Sem isso, o nome do primeiro arquivo.
            let nome = !escrito.isEmpty ? escrito : (p.caminho as NSString).lastPathComponent + (l.count > 1 ? " e mais \(l.count - 1)" : "")
            let senha = l.first { f.sensiveis.contains($0.caminho) }.map { "Isso inclui \(Pergunta.citar(($0.caminho as NSString).lastPathComponent)), que costuma guardar senhas: o que depende dele para de funcionar até lá." }
            pergunta = Pergunta(titulo: "Guardar de lado?", texto: frase("A pasta volta a ser como na última versão gravada, sem \(l.count == 1 ? "o arquivo que mudou" : "os \(l.count) arquivos que mudaram"). Tudo fica guardado só neste Mac, na aba Guardados, até você trazer de volta.", senha, claudeAqui(e)), fantasia: .programador, destinos: [(nome, "Guardados")], acao: "Guardar") {
                Task { if await f.fazerNoGit("Guardando…", { try await $0.guardar(nome) }), f.mensagem.trimmingCharacters(in: .whitespacesAndNewlines) == escrito { f.mensagem = "" }; await e.gitMais.olhar() }
            }
        }
    }

    func trazerDeVolta(_ g: GuardadoGit, em e: EspacoProjeto) {
        let f = e.ferramentas
        guard f.fazendo == nil else { return }
        semPerderTexto(e) { [self] in
            // Perguntar e só depois recusar cansaria à toa.
            guard f.git?.mudancas.contains(where: { !$0.outroProjeto }) != true else { f.recadoGit = ErroGit.pastaComMudancas.localizedDescription; return }
            pergunta = Pergunta(titulo: "Trazer de volta?", texto: frase("Os arquivos guardados voltam para a pasta e saem da lista. Se algo bater de frente com o que mudou depois, nada é mexido.", claudeAqui(e)), fantasia: .programador, destinos: [(g.nome, "Projeto")], acao: "Trazer de volta") {
                Task { if await f.fazerNoGit("Trazendo…", { try await $0.trazerGuardado(g.id) }) { f.abaGit = .mudancas; e.gitMais.vendoGuardados = false }; await e.gitMais.olhar() }
            }
        }
    }

    func desfazerUltima(em e: EspacoProjeto) {
        let f = e.ferramentas
        guard f.fazendo == nil, f.git?.versoes.isEmpty == false else { return }
        semPerderTexto(e) { [self] in Task {
            guard let v = f.git?.versoes.first else { return }
            if let r = await e.gitMais.impedeDesfazer(v.id) { f.recadoGit = r; return }
            pergunta = Pergunta(titulo: "Desfazer a última versão?", texto: frase("Ela sai deste ramo, e o que ela tinha volta para a lista do que mudou, pronto para gravar de novo. Nenhum arquivo da pasta muda.", claudeAqui(e)), fantasia: .programador, destinos: [(v.assunto, "O que mudou")], corte: .tail, acao: "Desfazer") {
                Task {
                    let certo = await f.fazerNoGit("Desfazendo…") { git in
                        let t = try await git.desfazerUltima(v.id)
                        // A mensagem volta ao campo, menos quando a pessoa já escreveu outra.
                        await MainActor.run { if f.mensagem.allSatisfy(\.isWhitespace) { f.mensagem = t } }
                    }
                    if certo { f.abaGit = .mudancas }
                }
            }
        } }
    }

    /// Só lê o que já está no site: o texto por salvar e o que falta gravar não fazem diferença aqui.
    func criarPedido(em e: EspacoProjeto) {
        let f = e.ferramentas, k = e.gitMais
        guard f.fazendo == nil, let ramo = f.git?.ramo, let r = f.git?.remoto, let p = k.pedido, let destino = k.destino else { return }
        let titulo = p.titulo.trimmingCharacters(in: .whitespacesAndNewlines), texto = p.texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titulo.isEmpty else { return }
        pergunta = Pergunta(titulo: "Criar o pull request?", texto: "O pedido aparece em \(r.projeto), no GitHub, para quem tem acesso ao projeto. Ele só pede a revisão: nada é juntado.",
                            trecho: ResumoFerramenta.visivel(texto.isEmpty ? titulo : "\(titulo)\n\n\(texto)").0, fantasia: .programador, destinos: [(ResumoFerramenta.visivel(ramo).0, String(ResumoFerramenta.visivel(destino).0.prefix(28)))], acao: "Criar") {
            Task {
                let hub = k.gitHub(r)
                let certo = await f.fazerNoGit("Criando…") { git in
                    try await git.conferirEnviado(ramo, para: r)
                    let u = try await hub.criarPedido(titulo: titulo, texto: texto, de: ramo, para: destino)
                    await MainActor.run { k.fecharPedido(); f.itemGitHub = u.lastPathComponent }
                }
                if certo { await f.lerGitHub() }
            }
        }
    }
}

// MARK: peças da tela

/// O ramo de agora, que abre a lista dos outros.
struct BotaoRamo: View {
    let espaco: EspacoProjeto, git: RetratoGit
    @Environment(ModeloPainel.self) private var m
    @State private var aberta = false
    @State private var busca = ""
    @FocusState private var buscando: Bool
    private static let cabem = 60
    var body: some View {
        Button { busca = ""; aberta = true } label: {
            HStack(spacing: 8) {
                Text("Ramo").foregroundStyle(Tema.apagado)
                Text(ResumoFerramenta.visivel(git.ramo ?? "nenhum").0).fontWeight(.semibold).truncationMode(.middle)
                if temOutro { SetaPixel().fill(Tema.laranja).frame(width: 6, height: 9).rotationEffect(.degrees(-90)) }
            }.lineLimit(1).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!temOutro || espaco.ferramentas.fazendo != nil).help(temOutro ? "Trocar de ramo" : "Este projeto só tem um ramo").accessibilityLabel("Ramo \(git.ramo ?? "nenhum"). Trocar de ramo")
            .listaPixel($aberta, nome: "ramos", largura: 340) { lista }
    }
    private var temOutro: Bool { git.ramos.contains { $0 != git.ramo } }
    @ViewBuilder private var lista: some View {
        let t = busca.trimmingCharacters(in: .whitespaces), achados = t.isEmpty ? git.ramos : git.ramos.filter { $0.localizedStandardContains(t) }
        if git.ramos.count > 9 { CampoDeBusca(nome: "Pesquisar ramo", texto: $busca, foco: $buscando).padding(.bottom, 6) }
        if achados.isEmpty { Text("Nenhum ramo com esse nome.").font(Tema.corpo(12)).foregroundStyle(Tema.apagado).padding(.horizontal, 10).frame(height: 30) }
        else {
            OpcoesRolando(quantas: min(achados.count, Self.cabem)) {
                ForEach(achados.prefix(Self.cabem), id: \.self) { r in ItemMenu(ResumoFerramenta.visivel(r).0, marcado: r == git.ramo) { aberta = false; m.trocarRamo(r, em: espaco) } }
            }
            if achados.count > Self.cabem { Text("Mais \(achados.count - Self.cabem). Pesquise pelo nome.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).padding(.horizontal, 10).frame(height: 26) }
        }
    }
}

struct GuardadosView: View {
    let espaco: EspacoProjeto
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        @Bindable var k = espaco.gitMais
        let atual = k.guardados.first { $0.id == k.guardado }
        DuasPartes {
            ListaDeItens(itens: k.guardados, pesquisa: "Pesquisar guardado", vazio: "Nada guardado de lado.") { "\($0.nome) \($0.ramo ?? "")" } conta: { $0 == 1 ? "1 guardado" : "\($0) guardados" } linha: { g in
                LinhaDeItem(titulo: g.nome, detalhe: onde(g), escolhida: g == atual) { k.guardado = g.id }
            }
        } detalhe: {
            if let g = atual {
                VStack(spacing: 12) {
                    CabecalhoDetalhe(titulo: g.nome, detalhe: onde(g)) {
                        Button("Trazer de volta") { m.trazerDeVolta(g, em: espaco) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize().disabled(espaco.ferramentas.fazendo != nil).help("Devolve os arquivos para a pasta e tira da lista (stash pop)")
                    }
                    if let l = k.dentro { DiferencasGit(lista: l) } else { Demora("Abrindo o que foi guardado…") }
                }
            } else { AvisoSimples("Escolha um guardado para ver o que há nele.") }
        }
        .onChange(of: k.guardados.map(\.id), initial: true) { _, l in if !l.contains(k.guardado ?? "") { k.guardado = l.first } }
        .task(id: k.guardado) { await k.lerGuardado() }
    }
    /// Em que ramo a pessoa estava, e quando.
    private func onde(_ g: GuardadoGit) -> String { [g.ramo, GitView.quando(g.data)].compactMap(\.self).joined(separator: " · ") }
}

struct DiferencasGit: View {
    let lista: [DiferencaArquivo]
    var body: some View {
        CodigoEmLinhas(partes: lista.map { d in .init(d.caminho, Linguagem(arquivo: d.caminho), d.linhas, recado: d.recado ?? (d.linhas.isEmpty ? "O conteúdo é o mesmo: mudou só o nome ou a permissão." : nil)) }).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// O formulário do pull request, ao lado da lista do GitHub.
struct FormularioPedido: View {
    let espaco: EspacoProjeto, git: RetratoGit
    @Environment(ModeloPainel.self) private var m
    @FocusState private var noTitulo: Bool
    var body: some View {
        let k = espaco.gitMais, r = Binding(get: { k.pedido ?? .init() }, set: { if k.pedido != nil { k.pedido = $0 } }), falta = recado
        VStack(alignment: .leading, spacing: 12) {
            CabecalhoDetalhe(titulo: "Novo pull request", detalhe: "\(git.ramo ?? "") → \(k.destino ?? "…")") {
                Button("Cancelar") { k.fecharPedido() }.buttonStyle(BotaoPixel()).fixedSize()
                Button("Criar") { m.criarPedido(em: espaco) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize()
                    .disabled(falta != nil || k.destino == nil || espaco.ferramentas.fazendo != nil || r.wrappedValue.titulo.allSatisfy(\.isWhitespace))
            }
            Text("Pede que alguém confira este ramo antes de ele entrar no principal.").font(Tema.corpo(12)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true)
            if let falta { Text(falta).font(Tema.corpo(12)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true).padding(10).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(borda: Tema.amarelo, degrau: 3) }
            VStack(alignment: .leading, spacing: 6) {
                nome("Título")
                TextField("Título", text: r.titulo, prompt: Text("Ex.: Desconto no total do pedido").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).focused($noTitulo).padding(10).caixaPixel(Tema.painel)
            }
            VStack(alignment: .leading, spacing: 6) {
                nome("O que mudou e como conferir (se quiser)")
                TextEditor(text: r.texto).rolagemLimpa(Tema.painel, editor: true).scrollContentBackground(.hidden).font(Tema.corpo(13)).padding(8).frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity).caixaPixel(Tema.painel).accessibilityLabel("O que mudou e como conferir")
            }
        }.task(id: git.remoto) { if let x = git.remoto { await k.lerDestino(x) } }.onAppear { noTitulo = true }.onChange(of: git.ramo) { k.abrirPedido(git) }
    }
    private var recado: String? {
        let k = espaco.gitMais
        if let t = k.recadoPedido { return t }
        if let d = k.destino, d == git.ramo { return "Este já é o ramo principal no GitHub. Crie um ramo para o seu trabalho." }
        return git.paraEnviar == 0 ? nil : "O GitHub ainda não tem tudo deste ramo. Use o botão Enviar, lá em cima, antes de criar o pedido."
    }
    private func nome(_ t: String) -> some View { Text(t).font(Tema.corpo(12)).foregroundStyle(Tema.apagado) }
}
