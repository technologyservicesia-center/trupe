import AppKit
import PainelCore
import SwiftUI
import UniformTypeIdentifiers

/// Quem confere e instala o que o Marketing precisa.
struct Preparador: Sendable {
    let faltando: @Sendable () -> [PecaPreparo]
    let instalar: @Sendable (PecaPreparo) async throws -> Void
    /// Traz o que um link mostra para uma pasta só dele: devolve o vídeo ou, se vieram imagens, a pasta.
    var baixar: @Sendable (URL, URL) async throws -> URL = { _, _ in throw ErroLink.recusado }
    /// Para onde vai a versão trocada por uma mais nova.
    var lixeira: @Sendable (URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: FileManager.default.temporaryDirectory.appending(path: "trupe-lixeira-\(UUID())")) }
    static func completo(_ p: Preparo) -> Preparador {
        Preparador(faltando: { p.faltando() }, instalar: { try await p.instalar($0) }, baixar: { try await p.baixarLink($0, para: $1) },
                   lixeira: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) })
    }
    /// Não baixa nada nem usa a Lixeira da pessoa: só escreve o agente que falta.
    static func soAgente(em pasta: URL) -> Preparador {
        Preparador(faltando: { Videos.agenteEmDia(em: pasta) ? [] : [.agentes] },
                   instalar: { _ in try Videos.garantirAgente(em: pasta) })
    }
}

/// O pedido que a pessoa está montando e as peças dela. Fica no modelo para não se perder ao trocar de tela.
@MainActor @Observable final class EstadoMarketing {
    /// Uma cópia para Downloads por vez: dois cliques não baixam duas.
    @ObservationIgnored var copiando = false
    enum Aba: String, CaseIterable {
        case video = "Vídeo", carrossel = "Carrossel", post = "Post", meus = "Suas criações"
        var tipo: TipoPeca? { switch self { case .video: .video; case .carrossel: .carrossel; case .post: .post; case .meus: nil } }
    }
    /// As três primeiras abas são o que criar. O que já foi escrito vale para qualquer uma.
    var aba = Aba.video {
        didSet {
            guard let t = aba.tipo, t != tipo else { return }
            tipo = t; recado = nil
            if let m = modelo, !opcoes.contains(m) { modelo = nil }
        }
    }
    private(set) var tipo = TipoPeca.video
    /// A cena de entrada já passou para esta contagem de `visitas`.
    var vista = -1

    var modelos: [ModeloVideo] = []
    /// As criações prontas da pessoa, que também servem de modelo.
    private(set) var criadas: [ModeloVideo] = []
    /// Vídeo segue vídeo; carrossel e post seguem carrossel ou post. As criações vêm primeiro.
    var opcoes: [ModeloVideo] { (criadas + modelos).filter { ($0.tipo == .video) == (tipo == .video) } }
    /// Uma referência só: o link, o modelo escolhido ou o arquivo enviado.
    private(set) var modelo: ModeloVideo?
    private(set) var enviado: URL?
    var titulo = ""
    var extras = ""
    private(set) var materiais: [URL] = []
    var criando = false
    var recado: String?

    /// O link colado na janelinha ou arrastado do navegador.
    private(set) var link: URL?
    /// A janelinha de colar o link está aberta.
    var colando = false
    /// O menu do botão direito, aberto sobre um modelo.
    var menu: MenuModelo?
    /// A peça aberta para assistir.
    var vendo: PecaVista?
    /// O link a seguir: o colado ou, sem outra referência, o que a pessoa escreveu no meio do pedido.
    var fonte: URL? { link ?? (modelo == nil && enviado == nil ? LinkVideo.noTexto(extras) : nil) }
    /// Abrindo o link, já depois do clique em criar.
    var baixando = false
    @ObservationIgnored var download: Task<URL, Error>?

    /// A pesquisa e a página de "Suas criações": abrir uma peça e voltar não as perde.
    var procura = ""
    var pagina = 0

    var versoes: [UUID: [VersaoVideo]] = [:]
    /// A entrega mais nova não abre: a tela continua na última que funciona.
    var comDefeito: Set<UUID> = []
    /// A versão anterior foi para a Lixeira.
    var trocou: Set<UUID> = []
    /// As que já se sabe que tocam, para não abrir o arquivo a cada olhada.
    @ObservationIgnored fileprivate var tocam: Set<VersaoVideo> = []

    var faltam: [PecaPreparo] = []
    var instalando: PecaPreparo?
    var preparando = false
    /// Pediram de novo no meio: recomeça assim que a peça de agora acabar.
    var denovo = false
    /// Já se sabe o que falta neste Mac.
    var conferido = false
    /// A instalação em andamento, para parar junto com o app.
    var tarefa: Task<Void, Error>?
    var erros: [PecaPreparo: String] = [:]

    var referencia: String? { fonte.map { "Link do \(LinkVideo.site($0))" } ?? enviado?.deletingPathExtension().lastPathComponent ?? modelo?.nome }
    /// O nome da peça quando a pessoa não escreve um.
    var sugestao: String {
        let t = tipo.nome.prefix(1).uppercased() + tipo.nome.dropFirst(), estilo = referencia?.replacing(#/^(?:Vídeo|Carrossel|Post) como /#, with: "")
        return fonte.map { "\(t) do link do \(LinkVideo.site($0))" } ?? estilo.map { "\(t) como \($0)" } ?? "\(t) novo"
    }
    /// Falta algo sem o qual a peça não sai.
    var bloqueado: Bool { !conferido || faltam.contains { !$0.opcional } }
    var temPedido: Bool { referencia != nil || !extras.allSatisfy(\.isWhitespace) }
    var podeCriar: Bool { temPedido && !criando && !baixando && !bloqueado }

    /// Um link que serve toma o lugar da outra referência. Devolve `false` se o texto não é um.
    @discardableResult func colar(_ t: String) -> Bool {
        guard let u = LinkVideo.endereco(t) else { return false }
        link = u; modelo = nil; enviado = nil; recado = nil; return true
    }
    func tirarLink() { link = nil }
    func escolher(_ m: ModeloVideo) { link = nil; modelo = modelo == m ? nil : m; enviado = nil; recado = nil }
    func enviar(_ u: URL?) {
        // Do navegador vem um endereço; do Finder, um arquivo.
        if let u, !u.isFileURL { if !colar(u.absoluteString) { recado = ErroLink.invalido.localizedDescription }; return }
        guard let u, Videos.extensoes.union(Videos.imagens).contains(u.pathExtension.lowercased()), Self.arquivo(u) else {
            if u != nil { recado = "Não consigo usar esse arquivo. Envie um vídeo MP4 ou MOV, ou uma imagem." }
            return
        }
        link = nil; enviado = u; modelo = nil; recado = nil
    }
    func juntar(_ us: [URL]) {
        for u in us where Self.arquivo(u) && !materiais.contains(u) { materiais.append(u) }
        recado = us.contains { !Self.arquivo($0) } ? "Pastas não entram. Junte os arquivos um a um ou selecione vários." : nil
    }
    func tirar(_ u: URL) { materiais.removeAll { $0 == u } }
    func limpar() { link = nil; modelo = nil; enviado = nil; titulo = ""; extras = ""; materiais = []; recado = nil }
    /// O modelo pode ter saído da pasta desde a última visita.
    func receber(_ l: [ModeloVideo]) { modelos = l; if let m = modelo, m.criacao == nil { modelo = l.first { $0.id == m.id } } }
    /// Um ajuste troca o arquivo da criação: o modelo escolhido passa a ser a versão nova.
    func receber(criadas l: [ModeloVideo]) { guard l != criadas else { return }; criadas = l; if let m = modelo, m.criacao != nil { modelo = l.first { $0.id == m.id } } }
    private static func arquivo(_ u: URL) -> Bool { u.isFileURL && (try? FileManager.default.attributesOfItem(atPath: u.path)[.type] as? FileAttributeType) == .typeRegular }
}

extension ModeloPainel {
    /// As conversas do menu. As das peças ficam no Marketing.
    var conversas: [Canal] { ativos.filter { $0.video == nil } }
    var videos: [Canal] { ativos.filter { $0.video != nil } }
    /// O diretor só trabalha a partir da tela dele, que prepara a pasta e o pedido.
    var agentesDeConversa: [Agente] { agentes.filter { $0.nome != Videos.agente } }
    var noMarketing: Bool { if case .canal(let id) = tela { canal(id)?.video != nil } else { tela == .marketing } }

    func abrirMarketing() async {
        let casa = casa
        marketing.receber(await Task.detached { Videos.modelos(casa: casa) }.value)
        for c in videos { await lerVersoes(c.id) }
        if !marketing.preparando { await prepararMac() }
    }
    func lerVersoes(_ id: UUID, criadas: Bool = true) async {
        guard let c = canal(id), c.video != nil else { return }
        let pasta = URL(filePath: c.pasta), tipo = c.video?.tipo ?? .video
        let k = marketing, tocam = k.tocam
        var (v, defeito) = await Task.detached {
            // Uma final que não toca não pode custar a versão que funcionava, nem ficar no lugar dela.
            var v = Videos.versoes(em: pasta, tipo: tipo), defeito = false
            while let u = v.last, !tocam.contains(u) { if await Miniatura.abre(u) { break }; v.removeLast(); defeito = true }
            return (v, defeito)
        }.value
        guard canal(id) != nil else { return }
        // No meio de um pedido o diretor ainda pode usar a versão anterior. Conferido aqui, sem espera até a troca: a pessoa pode ter pedido algo durante a leitura.
        var saiu = false
        // Nem a que está aberta para assistir sai da frente de quem olha.
        if !defeito, v.count > 1, carregado(id)?.ocupado != true, k.vendo.map({ !v.contains($0.versao) }) ?? true { let antes = v.count; v = Videos.deixarSoAFinal(v, lixeira: preparador.lixeira); saiu = v.count < antes }
        if let u = v.last { k.tocam.insert(u) }
        if saiu { k.trocou.insert(id) }
        if k.comDefeito.contains(id) != defeito { if defeito { k.comDefeito.insert(id) } else { k.comDefeito.remove(id) } }
        // Só quando muda: escrever sempre redesenharia a tela a cada olhada.
        if k.versoes[id] != v { k.versoes[id] = v }
        if criadas { lerCriadas() }
    }
    func lerCriadas() { marketing.receber(criadas: videos.compactMap { c in marketing.versoes[c.id]?.last.map { ModeloVideo(criacao: c, $0) } }.sorted { $0.mexido > $1.mexido }) }

    /// Abre a peça por cima do app.
    func ver(_ nome: String, _ v: VersaoVideo) async {
        let onde = tela, p = await Task.detached { await Miniatura.abre(v) ? await Miniatura.proporcao(v.paginas[0]) : nil }.value
        guard tela == onde, !novoCanal, !algoPorCima else { return }
        if let p { marketing.vendo = PecaVista(nome: nome, versao: v, proporcao: p) } else { aviso = "\(Pergunta.citar(nome)) não abriu. O arquivo pode ter sido movido ou estar com defeito." }
    }
    /// Põe uma cópia em Downloads, com o nome da peça.
    func baixar(_ nome: String, _ v: VersaoVideo) async {
        guard !marketing.copiando else { return }
        marketing.copiando = true; defer { marketing.copiando = false }
        let pasta = casa.appending(path: "Downloads"), onde = await Task.detached { try? Videos.baixar(v, nome: nome, para: pasta) }.value
        guard let onde else { aviso = "Não consegui baixar \(Pergunta.citar(nome)). Confira se há espaço no Mac e se a Trupe pode usar a pasta Downloads, em Ajustes do Sistema → Privacidade e Segurança → Arquivos e Pastas."; return }
        // Copiar um vídeo demora: nesse meio-tempo, a pessoa pode ter aberto outra pergunta.
        while perguntando { try? await Task.sleep(for: .milliseconds(200)) }
        let abrir = abrirFora, telas = v.paginas.count
        pergunta = Pergunta(titulo: "Baixado", texto: v.paginas == [v.arquivo] ? "A cópia está na pasta Downloads, pronta para postar." : telas == 1 ? "A tela está numa pasta em Downloads." : "As \(telas) telas estão numa pasta em Downloads, na ordem de postar.", fantasia: .diretor, destinos: [(onde.lastPathComponent, "Downloads")], acao: "Ver na pasta", fechar: "Fechar") { abrir(onde, false) }
    }
    /// A peça em andamento que segue este modelo: ele não é copiado, e o diretor pode abri-lo a cada ajuste.
    private func usando(_ x: ModeloVideo) -> [Canal] {
        let l = Set((x.arquivos + [x.arquivo]).map { $0.standardizedFileURL.path }); return videos.filter { c in c.video.map { l.contains(URL(filePath: $0.arquivo).standardizedFileURL.path) } == true }
    }
    private func emUso(_ x: ModeloVideo) -> Bool {
        guard let c = usando(x).first(where: { carregado($0.id)?.ocupado == true }) else { return false }
        aviso = "O diretor está usando \(Pergunta.citar(x.nome)) para fazer \(Pergunta.citar(c.titulo)). Exclua quando ele terminar."; return true
    }
    func perguntarExcluir(_ antigo: ModeloVideo) async {
        let casa = casa, onde = tela; marketing.receber(await Task.detached { Videos.modelos(casa: casa) }.value)
        guard tela == onde, !novoCanal, !algoPorCima, let x = marketing.modelos.first(where: { $0.id == antigo.id }), !emUso(x) else { return }
        pergunta = Self.excluir(x, usado: usando(x).first?.titulo) { [self] in Task { await excluir(x) } }
    }
    /// A pergunta mostra o que sai: os arquivos do vídeo, com o do cartão primeiro, ou os conjuntos em que o carrossel está.
    static func excluir(_ x: ModeloVideo, usado: String?, fazer: @escaping @MainActor () -> Void) -> Pergunta {
        func daEntrega(_ u: URL) -> [String] { Array(u.pathComponents.drop { $0 != "_ENTREGA" }.dropFirst()) }
        let video = x.tipo == .video, cabem = 4
        var nomes: [String] = []
        for u in (video ? [x.arquivo] : []) + x.arquivos { let p = daEntrega(u), n = (video ? p.last : p.first) ?? u.lastPathComponent; if !nomes.contains(n) { nomes.append(n) } }
        var l = nomes.prefix(nomes.count > cabem ? cabem - 1 : cabem).map { (o: $0, para: "Lixeira") }
        if nomes.count > l.count { l.append((o: "Mais \(nomes.count - l.count) \(video ? "arquivos dele" : "conjuntos")", para: "Lixeira")) }
        var t = "\(Pergunta.citar(x.nome)) sai dos modelos."
        if !video, nomes.count > 1 { t = "\(Pergunta.citar(x.nome)) está em \(nomes.count) conjuntos e sai de todos, mesmo que as telas sejam diferentes." }
        if !video, x.arquivos.contains(where: { Videos.imagens.contains($0.pathExtension.lowercased()) }) { t += " O que mais houver na pasta fica." }
        if x.projeto != nil { t += " O projeto para editar continua na pasta." }
        if let usado { t += " \(Pergunta.citar(usado)) segue este estilo: um ajuste nele vai ficar sem a referência." }
        return Pergunta(titulo: "Excluir o \(x.tipo.nome)?", texto: t, fantasia: .diretor, destinos: l, acao: "Excluir", fazer: fazer)
    }
    /// Só o que a pergunta mostrou: se algo mudou na pasta depois dela, nada sai.
    func excluir(_ x: ModeloVideo) async {
        guard !emUso(x) else { return }
        let lixeira = preparador.lixeira, casa = casa
        let (mudou, ficou, l) = await Task.detached {
            guard Videos.modelos(casa: casa).contains(x) else { return (true, 0, Videos.modelos(casa: casa)) }
            var ficou = 0
            for u in x.arquivos { do { try lixeira(u) } catch { ficou += 1 } }
            return (false, ficou, Videos.modelos(casa: casa))
        }.value
        marketing.receber(l)
        if mudou { aviso = "Os arquivos de \(Pergunta.citar(x.nome)) mudaram enquanto a pergunta estava aberta. Nada foi excluído. Se ainda quiser, peça de novo." }
        else if ficou > 0 { aviso = "Não consegui mandar tudo de \(Pergunta.citar(x.nome)) para a Lixeira. Confira se o arquivo está aberto em outro programa." }
    }

    /// Instala o que falta, uma peça por vez. O Claude Code vem sempre, porque é ele quem responde nas conversas; o resto, só com o Marketing ligado. Uma que falha não impede as outras.
    /// O editor roda um instalador da pasta da pessoa: só com o clique dela.
    func prepararMac(editor: Bool = false, denovo: Bool = false) async {
        let k = marketing, p = preparador
        guard !k.preparando else { if denovo { k.denovo = true }; return }
        k.preparando = true
        repeat { k.denovo = false; await prepararPecas(k, p, editor: editor) } while k.denovo
        k.preparando = false; k.instalando = nil
    }
    private func prepararPecas(_ k: EstadoMarketing, _ p: Preparador, editor: Bool) async {
        k.erros = [:]; acharClaude()
        k.faltam = await Task.detached { p.faltando() }.value; k.conferido = true
        let pecas = k.faltam.filter { $0 != .editor || editor }
        guard !pecas.isEmpty else { return }
        for peca in pecas where peca == .claude || salas.marketing {
            if k.denovo { break }
            k.instalando = peca
            let t = Task { try await p.instalar(peca) }; k.tarefa = t
            do { try await t.value } catch { if t.isCancelled { break }; k.erros[peca] = error.localizedDescription }
            // Num Mac novo, a pessoa já pode entrar na conta enquanto o resto chega.
            // Mesmo com erro no fim: o instalador pode ter posto o programa no lugar e falhado depois.
            if peca == .claude { acharClaude() }
        }
        k.tarefa = nil
        k.faltam = await Task.detached { p.faltando() }.value
        recarregar()
    }

    /// O programa pode ter chegado por aqui ou por fora, pelo Terminal.
    private func acharClaude() {
        guard executavel == nil, let x = AmbienteClaude.localizar(casa: casa) else { return }
        executavel = x; Task { await conferirConta() }
    }

    /// O programa dos links pode estar chegando ou ter falhado antes. Desistir do link não para a instalação.
    private func esperarLinks() async throws {
        let k = marketing
        while k.preparando, k.faltam.contains(.links) { try await Task.sleep(for: .milliseconds(100)) }
        guard k.faltam.contains(.links) else { return }
        Task { await prepararMac() }
        repeat { try await Task.sleep(for: .milliseconds(100)) } while k.preparando
        if k.faltam.contains(.links) { throw ErroLink.falta }
    }

    /// Abre o link, se houver, copia os arquivos para a pasta da peça e começa a conversa com o diretor.
    func criarPeca() async {
        let k = marketing, p = preparador
        guard k.podeCriar, !saindo else { return }
        guard logado != false else { k.recado = "Entre na sua conta do Claude antes, no fim do menu."; return }
        let link = k.fonte, tipo = k.tipo, sugestao = k.sugestao, noTexto = k.link == nil
        var trazido: URL?, falhou: String?
        let temporaria = FileManager.default.temporaryDirectory.appending(path: "trupe-link-\(UUID())")
        defer { if link != nil { try? FileManager.default.removeItem(at: temporaria) } }
        if let link {
            k.baixando = true; k.recado = nil
            // Tudo na mesma tarefa: "Parar" ou fechar o app valem também enquanto o Mac é preparado.
            let t = Task { try await esperarLinks(); return try await p.baixar(link, temporaria) }; k.download = t
            // Não abriu? O pedido segue com o link e o diretor dá um jeito.
            do { trazido = try await t.value } catch { falhou = (error as? ErroLink ?? .recusado).localizedDescription }
            k.baixando = false; k.download = nil
            if t.isCancelled || saindo { return }
        }
        // O nome de um arquivo recebido de alguém entra na fala da pessoa: só como nome, curto e sem fechar as aspas.
        func limpo(_ t: String) -> String { String(Canal.nome(t).filter { c in !"“”„‟\"＂".contains(c) && !c.unicodeScalars.contains { [.control, .format].contains($0.properties.generalCategory) } }.prefix(60)) }
        k.criando = true; k.recado = nil; defer { k.criando = false }
        let escrito = k.titulo.trimmingCharacters(in: .whitespacesAndNewlines), nome = k.referencia.map(limpo) ?? ""
        let titulo = Canal.nome(escrito.isEmpty ? limpo(sugestao) : escrito)
        let casa = casa, modelo = k.modelo, enviado = trazido ?? k.enviado ?? (modelo?.criacao == nil ? nil : modelo?.arquivo), materiais = k.materiais, motivo = falhou
        let extras = k.extras.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let r = try await Task.detached {
                try Videos.preparar(titulo: titulo, tipo: tipo, em: Videos.pasta(casa: casa), modelo: modelo, enviado: enviado, link: link, falhou: motivo, extras: extras, materiais: materiais)
            }.value
            var c = Canal(titulo: titulo, agente: Videos.agente, pasta: r.pasta.path, modo: modoPadrao)
            c.video = PedidoVideo(referencia: nome, arquivo: r.referencia?.path ?? "", tipo: tipo)
            // O link que já está no meio do texto não se repete.
            let estilo = if let link { noTexto ? "" : " no estilo deste link: \(link.absoluteString)" } else { nome.isEmpty ? "" : " no estilo de “\(nome)”." }
            var pedido = [(escrito.isEmpty ? "Faça um \(tipo.nome)" : "Faça o \(tipo.nome) “\(titulo)”") + (estilo.isEmpty ? "." : estilo)]
            if !extras.isEmpty { pedido.append(extras) }
            if !materiais.isEmpty { pedido.append(materiais.count == 1 ? "Juntei 1 arquivo." : "Juntei \(materiais.count) arquivos.") }
            // Com uma pesquisa ou outra página aberta, a peça nova nasceria escondida.
            k.limpar(); k.procura = ""; k.pagina = 0; k.aba = .meus
            // Uma cópia grande demora: se a pessoa já foi para outra tela, a peça começa sem tirá-la de lá.
            abrir(c, mensagem: pedido.joined(separator: "\n\n"), mostrar: tela == .marketing)
        } catch { k.recado = "Não consegui preparar o \(tipo.nome). \(error.localizedDescription)" }
    }

    enum SituacaoVideo { case espera, fazendo, pronto, parado }
    func situacao(_ c: Canal) -> SituacaoVideo {
        let e = carregado(c.id)
        if e?.pedidos.isEmpty == false { return .espera }
        if e?.ocupado == true { return .fazendo }
        return marketing.versoes[c.id]?.isEmpty == false ? .pronto : .parado
    }
    /// O recado do Marketing no menu e a cor do sinal.
    var avisoMarketing: (texto: String, cor: Color?) {
        let todos = videos.map(situacao)
        let esperando = todos.contains { if case .espera = $0 { true } else { false } }
        let fazendo = todos.filter { if case .fazendo = $0 { true } else { false } }.count
        if esperando { return ("Precisa de você", Tema.amarelo) }
        if fazendo > 0 { return (fazendo == 1 ? "Fazendo 1 criação" : "Fazendo \(fazendo) criações", Tema.laranja) }
        if marketing.baixando { return ("Abrindo o link", Tema.laranja) }
        if marketing.criando { return ("Copiando arquivos", Tema.laranja) }
        if marketing.instalando != nil { return ("Preparando o Mac", Tema.laranja) }
        return ("Vídeos e posts", nil)
    }
}

/// A sala do Marketing: escolher o que criar e o estilo, contar o que quer e acompanhar.
struct MarketingView: View {
    @Environment(ModeloPainel.self) private var m
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    private var entrando: Bool { m.marketing.vista != m.visitas && !semMovimento }

    var body: some View {
        let k = m.marketing
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Bichinho(fantasia: .diretor, humor: k.criando || k.baixando || k.instalando != nil ? .pensando : .parado, ponto: 3)
                TituloPixel("Marketing").frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 24).topoPixel()
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ForEach(EstadoMarketing.Aba.allCases, id: \.self) { a in AbaPixel(a.rawValue, ativa: k.aba == a) { k.aba = a } }
                }
                preparo
                if k.aba == .meus { Criacoes() } else { NovaPeca() }
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .disabled(entrando)
        .overlay { if entrando { ClaqueteBatendo { withAnimation(.easeOut(duration: 0.25)) { k.vista = m.visitas } }.id(m.visitas) } }
        // A peça pode ficar pronta com a pessoa parada aqui, e já vale como modelo.
        .task { while !Task.isCancelled { for c in m.videos { await m.lerVersoes(c.id, criadas: false) }; m.lerCriadas(); try? await Task.sleep(for: .seconds(2)) } }
        // Em tarefa própria: sair da tela não pode parar uma instalação no meio.
        .onChange(of: m.visitas, initial: true) { Task { await m.abrirMarketing() } }
    }

    @ViewBuilder private var preparo: some View {
        let k = m.marketing
        if let p = k.instalando, p != .agentes {
            VStack(alignment: .leading, spacing: 10) {
                Text("Preparando o Mac: \(p.nome). \(p.detalhe)").fixedSize(horizontal: false, vertical: true)
                BarraPixel(parte: nil)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).caixaPixel()
        } else if !k.preparando, k.erros.isEmpty, k.faltam.contains(.editor) {
            HStack(spacing: 14) {
                Text("O seu pacote EDIT IA PRO está neste Mac, mas o editor de vídeo dele não está instalado. Leva uns 10 minutos.").fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button("Instalar") { Task { await m.prepararMac(editor: true) } }.buttonStyle(BotaoPixel()).fixedSize().accessibilityLabel("Instalar o editor de vídeo")
            }.padding(14).caixaPixel()
        } else if !k.preparando, !k.erros.isEmpty {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(PecaPreparo.allCases.filter { k.erros[$0] != nil }) { p in
                        Text("\(p.nome): \(k.erros[p] ?? "")").foregroundStyle(p.opcional ? Tema.amarelo : Tema.vermelho).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button("Tentar de novo") { Task { await m.prepararMac(editor: k.erros[.editor] != nil) } }.buttonStyle(BotaoPixel()).fixedSize()
            }.padding(14).caixaPixel(borda: Tema.amarelo)
        }
    }
}

// MARK: peça nova

private struct NovaPeca: View {
    @Environment(ModeloPainel.self) private var m
    @State private var busca = ""
    @State private var pagina = 0
    var body: some View {
        let k = m.marketing
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                RotuloPixel("Escolha o estilo")
                CampoPesquisa(busca: $busca, pagina: $pagina)
                GeometryReader { g in modelos(Paginas.grade(largura: g.size.width - 4, altura: g.size.height - 50, itens: k.opcoes.count, proporcao: k.tipo == .video ? 9 / 16 : 4 / 5)) }
            }
            .frame(maxWidth: .infinity)
            .dropDestination(for: URL.self) { us, _ in k.enviar(us.first); return true }
            .disabled(k.baixando)
            Pedido().frame(minWidth: 270, idealWidth: 340, maxWidth: 400).fixedSize(horizontal: false, vertical: false)
        }.frame(maxHeight: .infinity).disabled(k.criando)
            .onChange(of: k.tipo) { busca = ""; pagina = 0 }
    }
    private func modelos(_ g: Paginas.Grade) -> some View {
        let termo = busca.trimmingCharacters(in: .whitespacesAndNewlines), achados = termo.isEmpty ? m.marketing.opcoes : m.marketing.opcoes.filter { $0.nome.localizedStandardContains(termo) }
        // Enviar e colar ficam em todas as páginas.
        let p = Paginas.pagina(achados, pagina, de: g.cabem - 2)
        return VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Em cima: os cartões fixos podem ocupar a altura toda.
                    if achados.isEmpty, !termo.isEmpty { Text("Nada encontrado para essa pesquisa.").foregroundStyle(Tema.apagado) }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Paginas.espaco), count: g.colunas), alignment: .leading, spacing: Paginas.espaco) {
                        CartaoEnviar(alto: g.alto)
                        CartaoLink(alto: g.alto)
                        ForEach(p.itens) { CartaoModelo(modelo: $0, alto: g.alto) }
                    }
                }.padding(2)
            }.rolagemLimpa().frame(maxHeight: .infinity)
            RodapePaginas(texto: achados.count == 1 ? "1 modelo" : "\(achados.count) modelos", pagina: p.pagina, paginas: p.paginas) { pagina = $0 }
        }
    }
}

/// Pesquisar volta para a primeira página.
private struct CampoPesquisa: View {
    @Binding var busca: String
    @Binding var pagina: Int
    var body: some View { TextField("Pesquisar", text: Binding(get: { busca }, set: { if $0 != busca { busca = $0; pagina = 0 } })).textFieldStyle(.plain).lineLimit(1).padding(10).caixaPixel(Tema.painel) }
}

/// Onde a pessoa cola o endereço de um vídeo ou post para seguir o estilo.
struct ColarLink: View {
    @Environment(ModeloPainel.self) private var m
    @State private var texto = ""
    @FocusState private var escrevendo: Bool
    var body: some View {
        let k = m.marketing, u = LinkVideo.endereco(texto), vazio = texto.allSatisfy(\.isWhitespace)
        PerguntaPixel(titulo: "Colar um link", fantasia: .diretor, fechar: fechar) {
            Text("Cole o endereço de um vídeo, carrossel ou post. O \(k.tipo.nome) segue o estilo dele.").fixedSize(horizontal: false, vertical: true)
            TextField("Link do estilo", text: $texto, prompt: Text("Cole aqui com ⌘V").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).focused($escrevendo).onSubmit(usar)
                .padding(10).caixaPixel(Tema.fundo, borda: u == nil ? Tema.linha : Tema.laranja)
            // O lugar do recado já fica guardado: a caixa não pula enquanto a pessoa cola.
            Text(vazio ? " " : u.map { "Link do \(LinkVideo.site($0))" } ?? ErroLink.invalido.localizedDescription).font(Tema.corpo(12)).foregroundStyle(u == nil ? Tema.amarelo : Tema.verde).lineLimit(2)
            HStack(spacing: 12) {
                if k.link != nil { Button("Tirar o link") { k.tirarLink(); fechar() }.buttonStyle(BotaoPixel()) }
                Spacer()
                Button("Cancelar", action: fechar).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction)
                Button("Usar", action: usar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(u == nil)
            }
        }
        .onAppear { soltarTeclado(); texto = k.link?.absoluteString ?? "" }
        // Pedido já no `onAppear`, o cursor às vezes se perdia: o campo ainda não estava na janela, e o ⌘V não colava.
        .task { try? await Task.sleep(for: .milliseconds(50)); escrevendo = true }
    }
    private func fechar() { m.marketing.colando = false }
    private func usar() { if m.marketing.colar(texto) { fechar() } }
}

/// Título de uma parte do formulário.
struct RotuloPixel: View {
    let texto: String
    init(_ t: String) { texto = t }
    var body: some View { Text(texto).font(Tema.corpo(12).weight(.semibold)).textCase(.uppercase).foregroundStyle(Tema.apagado) }
}

/// Imagem em cima, nome embaixo: o mesmo cartão para modelos, envio e peças prontas.
private struct CartaoVideo<Imagem: View, Rodape: View>: View {
    let nome: String
    var marcado = false
    /// Sem altura marcada, a imagem fica em 4 por 5.
    var alto: CGFloat?
    let acao: () -> Void
    @ViewBuilder let imagem: () -> Imagem
    @ViewBuilder let rodape: () -> Rodape
    var body: some View {
        Button(action: acao) {
            VStack(alignment: .leading, spacing: 8) {
                if alto != nil { imagem().frame(maxWidth: .infinity, maxHeight: .infinity).clipped().background(Tema.fundo) }
                else { imagem().frame(maxWidth: .infinity).aspectRatio(4 / 5, contentMode: .fit).clipped().background(Tema.fundo) }
                // Altura fixa: nome de uma ou de duas linhas, os cartões ficam iguais.
                Text(nome).font(Tema.corpo(11)).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .topLeading)
                rodape()
            }.padding(8).frame(height: alto).caixaPixel(marcado ? Tema.elevado : Tema.painel, borda: marcado ? Tema.laranja : Tema.linha).contentShape(Rectangle())
        }.buttonStyle(.plain).help(nome).accessibilityLabel(nome).accessibilityAddTraits(marcado ? .isSelected : [])
    }
}

private struct CartaoModelo: View {
    let modelo: ModeloVideo, alto: Double
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        CartaoVideo(nome: modelo.nome, marcado: m.marketing.modelo == modelo, alto: alto) { m.marketing.escolher(modelo) } imagem: { Miniatura(arquivo: modelo.tipo == .video ? modelo.arquivo : Videos.paginas(modelo.arquivo).first ?? modelo.arquivo, corte: modelo.tipo == .video ? 0.2 : 0.04) } rodape: { EmptyView() }
            .aoClicarComDireito(opcoes).accessibilityAction(named: "Opções") { opcoes(CGPoint(x: 340, y: 200)) }
    }
}

private extension CartaoModelo {
    /// Durante a cópia ou o download, o modelo escolhido ainda está em uso.
    func opcoes(_ p: CGPoint) { let k = m.marketing; if !k.criando, !k.baixando { if let c = modelo.criacao { m.menuCanal = MenuCanal(id: c, ponto: p) } else { k.menu = MenuModelo(modelo: modelo, ponto: p) } } }
}

private struct CartaoEnviar: View {
    let alto: Double
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let k = m.marketing
        CartaoVideo(nome: k.enviado?.lastPathComponent ?? "Enviar um arquivo", marcado: k.enviado != nil, alto: alto) {
            k.enviar(Escolher.arquivos("Escolha o vídeo ou a imagem de referência", tipos: [.mpeg4Movie, .quickTimeMovie, .png, .jpeg, .webP, .heic] + [UTType("com.apple.m4v-video")].compactMap { $0 }).first)
        } imagem: {
            if let u = k.enviado { Miniatura(arquivo: u) } else { ZStack { Color.clear; TextoPixel("+", ponto: 6, cor: Tema.laranja) } }
        } rodape: { EmptyView() }
    }
}

private struct CartaoLink: View {
    let alto: Double
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let k = m.marketing
        CartaoVideo(nome: k.link.map { "Link do \(LinkVideo.site($0))" } ?? "Colar um link", marcado: k.link != nil, alto: alto) { k.colando = true } imagem: {
            ZStack { Color.clear; DesenhoIcone(icone: .link, ponto: 4, cor: Tema.laranja) }
        } rodape: { EmptyView() }
    }
}

private struct Pedido: View {
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        @Bindable var k = m.marketing
        VStack(alignment: .leading, spacing: 12) {
            Group {
            RotuloPixel("Nome do \(k.tipo.nome)")
            TextField("Nome do \(k.tipo.nome)", text: $k.titulo, prompt: Text(k.referencia == nil ? "Ex.: Promoção de verão" : k.sugestao).foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).padding(10).caixaPixel(Tema.fundo)
            RotuloPixel("O que você quer nele")
            TextEditor(text: $k.extras).rolagemLimpa(editor: true).scrollContentBackground(.hidden).font(Tema.corpo(13)).padding(8).caixaPixel(Tema.fundo)
                .overlay(alignment: .topLeading) {
                    if k.extras.isEmpty {
                        Text(k.tipo == .video ? "Conte o assunto, a fala, o que aparece na tela e onde vai ser publicado. Pode colar links aqui também." : "Conte o assunto, os textos e onde vai ser publicado. Pode colar links aqui também.").foregroundStyle(Tema.apagado).padding(.horizontal, 13).padding(.vertical, 8).allowsHitTesting(false)
                    }
                }.frame(minHeight: 70, maxHeight: .infinity).accessibilityLabel("O que você quer no \(k.tipo.nome)")
            HStack {
                RotuloPixel("Logo, fotos e gravações")
                Spacer(minLength: 8)
                Button("Juntar") { k.juntar(Escolher.arquivos("Escolha os arquivos do \(k.tipo.nome)", tipos: [], varios: true)) }.buttonStyle(BotaoPixel()).fixedSize().accessibilityLabel("Juntar arquivos")
            }
            Text("O Claude lê o que você juntar. Não ponha dados de paciente.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true)
            if !k.materiais.isEmpty {
                ScrollView {
                    VStack(spacing: 6) { ForEach(k.materiais, id: \.self) { u in material(u) } }.padding(2)
                }.rolagemLimpa().frame(maxHeight: min(CGFloat(k.materiais.count) * 38 + 4, 118))
            }
            }.disabled(k.baixando)
            if let r = k.recado { Text(r).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true) }
            if k.baixando {
                Text("Abrindo o link…"); BarraPixel(parte: nil)
                Button { k.download?.cancel() } label: { Text("Parar").frame(maxWidth: .infinity) }.buttonStyle(BotaoPixel())
            } else {
                Button { Task { await m.criarPeca() } } label: {
                    Text(k.criando ? "Copiando os arquivos…" : k.preparando && k.bloqueado ? "Preparando o Mac…" : !k.temPedido ? "Escolha ou conte o que quer" : "Fazer o \(k.tipo.nome)").frame(maxWidth: .infinity)
                }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(!k.podeCriar)
            }
        }
        .dropDestination(for: URL.self) { us, _ in if !k.baixando { k.juntar(us) }; return true }
    }
    private func material(_ u: URL) -> some View {
        HStack(spacing: 8) {
            Text(u.lastPathComponent).font(Tema.corpo(12)).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            Button { m.marketing.tirar(u) } label: { XisPixel().fill(Tema.apagado).frame(width: 10, height: 10).padding(6).contentShape(Rectangle()) }
                .buttonStyle(.plain).help("Tirar").accessibilityLabel("Tirar \(u.lastPathComponent)")
        }.padding(.leading, 10).padding(.trailing, 4).frame(height: 32).caixaPixel(Tema.elevado, degrau: 3)
    }
}

/// Um X em degraus.
struct XisPixel: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let u = r.width / 5
        for i in 0..<5 { for x in Set([i, 4 - i]) { p.addRect(CGRect(x: r.minX + CGFloat(x) * u, y: r.minY + CGFloat(i) * u, width: u, height: u)) } }
        return p
    }
}

@MainActor enum Escolher {
    static func arquivos(_ titulo: String, tipos: [UTType], varios: Bool = false) -> [URL] {
        let p = NSOpenPanel()
        p.message = titulo; p.prompt = "Escolher"; p.canChooseDirectories = false; p.allowsMultipleSelection = varios
        if !tipos.isEmpty { p.allowedContentTypes = tipos }
        return p.runModal() == .OK ? p.urls : []
    }
}

// MARK: suas criações

private struct Criacoes: View {
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        @Bindable var k = m.marketing
        if m.videos.isEmpty {
            VStack(spacing: 18) {
                Bichinho(fantasia: .diretor, ponto: 6)
                Text("Suas criações aparecem aqui.").foregroundStyle(Tema.apagado)
                Button("Fazer a primeira") { m.marketing.aba = .video }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                CampoPesquisa(busca: $k.procura, pagina: $k.pagina)
                // Com poucas, os cartões ficam do tamanho que teriam numa página cheia.
                GeometryReader { g in pecas(Paginas.grade(largura: g.size.width - 4, altura: g.size.height - 50, itens: max(m.videos.count, 12), proporcao: 4 / 5, fixos: 0, lado: 130)) }
            }
        }
    }
    private func pecas(_ g: Paginas.Grade) -> some View {
        let k = m.marketing, termo = k.procura.trimmingCharacters(in: .whitespacesAndNewlines), achadas = termo.isEmpty ? m.videos : m.videos.filter { $0.titulo.localizedStandardContains(termo) || $0.video?.tipo.nome.localizedStandardContains(termo) == true }
        let p = Paginas.pagina(achadas, k.pagina, de: g.cabem)
        return VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if achadas.isEmpty { Text("Nada encontrado para essa pesquisa.").foregroundStyle(Tema.apagado) }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Paginas.espaco), count: g.colunas), alignment: .leading, spacing: Paginas.espaco) { ForEach(p.itens) { cartao($0, g.alto) } }
                }.padding(2)
            }.rolagemLimpa().frame(maxHeight: .infinity)
            RodapePaginas(texto: achadas.count == 1 ? "1 criação" : "\(achadas.count) criações", pagina: p.pagina, paginas: p.paginas) { k.pagina = $0 }
        }
    }
    private func cartao(_ c: Canal, _ alto: Double) -> some View {
        CartaoVideo(nome: c.titulo, alto: alto) { m.tela = .canal(c.id) } imagem: {
            if let v = m.marketing.versoes[c.id]?.last { Miniatura(arquivo: v.paginas[0], chegou: v.chegou) }
            else { ZStack { Color.clear; Bichinho(fantasia: .diretor, humor: humor(c), ponto: 4) } }
        } rodape: { situacao(c) }
        .aoClicarComDireito { m.menuCanal = MenuCanal(id: c.id, ponto: $0) }
        .accessibilityAction(named: "Opções") { m.menuCanal = MenuCanal(id: c.id, ponto: CGPoint(x: 340, y: 200)) }
        .overlay(alignment: .topTrailing) {
            if let v = m.marketing.versoes[c.id]?.last { BotaoIcone(icone: .baixar, nome: "Baixar") { Task { await m.baixar(c.titulo, v) } }.background(FormaPixel(degrau: 3).fill(Tema.painel)).padding(14) }
        }
    }
    private func humor(_ c: Canal) -> Humor { m.carregado(c.id)?.humor == .andando ? .parado : m.carregado(c.id)?.humor ?? .parado }
    private func situacao(_ c: Canal) -> some View {
        let (t, cor): (String, Color) = switch m.situacao(c) {
        case .espera: ("Precisa de você", Tema.amarelo)
        case .fazendo: ("Fazendo…", Tema.laranja)
        case .pronto: ("Pronto", Tema.verde)
        case .parado: ("Parado", Tema.apagado)
        }
        let sinal = HStack(spacing: 7) { Rectangle().fill(cor).frame(width: 8, height: 8); Text(t).font(Tema.corpo(11)).foregroundStyle(cor).lineLimit(1) }
        // Num cartão estreito fica só a situação, inteira.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { sinal; Spacer(minLength: 8); Text(c.video?.tipo.nome ?? "").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }
            sinal.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
