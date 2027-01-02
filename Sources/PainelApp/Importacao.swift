import PainelCore
import SwiftUI

/// Em que ponto está a vinda das conversas feitas fora da Trupe.
enum EtapaImportacao: Equatable {
    case procurando, organizando(Int), trazendo(Int, de: Int), pronta(ResumoImportacao), falhou(String)
    var andando: Bool {
        switch self { case .procurando, .organizando, .trazendo: true; case .pronta, .falhou: false }
    }
    var texto: String {
        switch self {
        case .procurando: "Procurando suas conversas…"
        case .organizando(let n): n == 1 ? "Vendo quem cuida de 1 conversa…" : "Separando \(n) conversas por assunto…"
        case .trazendo(let i, let n): "Trazendo conversas: \(i) de \(n)"
        case .pronta(let r): r.total == 0 ? "Está tudo aqui. Nenhuma conversa nova." : r.total == 1 ? "Trouxe 1 conversa." : "Trouxe \(r.total) conversas."
        case .falhou(let t): t
        }
    }
}

struct ResumoImportacao: Equatable {
    struct Equipe: Equatable, Identifiable {
        var id: String { agente }
        let agente: String, descricao: String, fantasia: Fantasia, conversas: Int, novo: Bool
        /// Só dos criados agora, para a pessoa poder conferir.
        var instrucoes = ""
    }
    var total = 0
    var equipes: [Equipe] = []
}

extension ModeloPainel {
    /// Espera a vez: por cima de outra janelinha, Esc e Enter agiriam nas duas.
    var mostraImportacao: Bool { verImportacao && !abertura && !novoCanal && !configuracoes && formularioAcesso == nil && !verChaves && !perguntando && !menuAberto }

    /// O que acontece quando o app abre: o que falta neste Mac vem sozinho, sem segurar o resto.
    func conectar() async {
        // Sem o Claude Code não há conta para conferir: `prepararMac` chama a conferência assim que ele chega.
        guard executavel != nil else { return await prepararMac() }
        // Uma vez por abertura do app: reabrir a janela não baixa de novo o que falhou.
        if !marketing.conferido { Task { await prepararMac() } }
        await conferirConta()
    }
    /// Confere a conta e, se estiver conectada, traz as conversas que ainda não estão aqui.
    func conferirConta() async {
        if await verificarLogin(), logado == true { Task { await lerUso() }; await puxarConversas() }
    }

    /// `pedido` é quando a pessoa clicou para puxar, e não o app ao abrir.
    func puxarConversas(pedido: Bool = false, semOrganizar: Bool = false) async {
        guard !puxando else { verImportacao = verImportacao || pedido; return }
        puxando = true; defer { puxando = false }
        // Os canais também contam: se o arquivo de controle se perder, nada volta em dobro.
        let conhecidas = armazem.importadas().union(canais.compactMap(\.origem?.id))
        // Só a primeira vez abre a janela; depois, as novas chegam em silêncio.
        let primeira = conhecidas.isEmpty
        if pedido { verImportacao = true }
        importacao = .procurando
        let leitor = LeitorConversas(casa: casa), proprias = Set(canais.compactMap(\.sessao))
        let achadas = await Task.detached { leitor.listar(proprias: proprias) }.value
        await atualizar(achadas, leitor)
        // Uma conversa do terminal muda de id quando passa a ser aberta também no app do Claude.
        let novas = achadas.filter { !conhecidas.contains($0.id) && conhecidas.isDisjoint(with: $0.versoes) }
        guard !novas.isEmpty else {
            importacao = pedido || verImportacao ? .pronta(ResumoImportacao()) : nil
            return
        }
        if primeira { verImportacao = true }
        let lidas = await ler(novas, leitor)

        var plano = Organizador.Plano()
        if !semOrganizar {
            importacao = .organizando(novas.count)
            guard let p = await organizar(novas, lidas, maximo: primeira ? Fantasia.sorteaveis.count - 2 : 2) else {
                importacao = .falhou("Não consegui separar suas conversas por assunto agora. Confira a internet e o limite do seu plano.")
                if primeira || pedido { verImportacao = true }
                if !verImportacao { importacao = nil }  // tenta de novo na próxima vez que abrir
                return
            }
            plano = p
        }
        await trazer(novas, lidas, plano, conhecidas)
        // Agente novo é algo que a pessoa precisa saber, mesmo quando as conversas chegam em silêncio.
        if primeira || pedido || !plano.novos.isEmpty { verImportacao = true }
        if !verImportacao { importacao = nil }
    }

    /// Quatro arquivos por vez: juntos, podem passar de 2 GB.
    private func ler(_ novas: [ConversaAchada], _ leitor: LeitorConversas) async -> [[ItemConversa]] {
        await withTaskGroup(of: (Int, [ItemConversa]).self) { g in
            var r = [[ItemConversa]](repeating: [], count: novas.count), proxima = 0
            func mais() { if proxima < novas.count { let i = proxima, c = novas[i]; proxima += 1; g.addTask { (i, leitor.itens(c)) } } }
            for _ in 0..<4 { mais() }
            for await (i, itens) in g { r[i] = itens; mais() }
            return r
        }
    }

    private func organizar(_ novas: [ConversaAchada], _ lidas: [[ItemConversa]], maximo: Int) async -> Organizador.Plano? {
        guard let executavel else { return nil }
        recarregar()
        let entradas = zip(novas, lidas).map { Organizador.Entrada(titulo: $0.titulo, pasta: URL(filePath: $0.pasta).lastPathComponent, itens: $1) }
        let o = Organizador(agentes: agentesDeConversa, conversas: entradas, maximo: maximo)
        guard let d = try? await Executor.rodar(executavel, AmbienteClaude.argumentosRoteador(esquema: Organizador.esquema, modelo: "sonnet"),
                                                ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario),
                                                pasta: armazem.raiz.appending(path: "vazia"), entrada: o.pedido(), limite: .seconds(240)) else { return nil }
        return o.interpretar(d)
    }

    private func trazer(_ novas: [ConversaAchada], _ lidas: [[ItemConversa]], _ plano: Organizador.Plano, _ conhecidas: Set<String>) async {
        var criados = Set<String>()
        for a in plano.novos { if (try? a.salvar(em: pastaAgentes)) != nil { criados.insert(a.nome) } }
        recarregar()
        let existem = Set(agentes.map(\.nome))
        // Cada agente é sempre o mesmo personagem: aqui, no menu e no World.
        var roupas = Dictionary(uniqueKeysWithValues: GrupoCanais.agrupar(canais).map { ($0.id, fantasia($0.recente.id)) })
        var contagem: [String: Int] = [:], vindas = conhecidas, falhas = 0
        for (i, c) in novas.enumerated() {
            importacao = .trazendo(i + 1, de: novas.count)
            let dono = plano.dono[i].flatMap { existem.contains($0) ? $0 : nil }
            let chave = dono ?? ""
            let roupa = roupas[chave] ?? Fantasia.sortear(usadas: canais.compactMap(\.fantasia) + roupas.values.map(\.rawValue))
            roupas[chave] = roupa
            // A pasta pode ter sido apagada; a memória é achada pelo id, então a conversa continua a partir de outra.
            var canal = Canal(titulo: plano.titulos[i] ?? c.titulo, agente: dono, pasta: pastaViva(c.pasta), modo: modoPadrao)
            canal.origem = .init(id: c.id, sessao: c.sessao, visto: c.atualizado)
            canal.fantasia = roupa.rawValue; canal.atualizado = c.atualizado
            let armazem = armazem, id = canal.id, itens = lidas[i]
            do {
                // Uma por vez, com o histórico antes: se o app fechar no meio, a próxima abertura segue de onde parou.
                try await Task.detached { try armazem.salvar(itens, de: id) }.value
                canais.append(canal); canais.sort { $0.atualizado > $1.atualizado }
                try armazem.salvar(canais)
                vindas.insert(c.id)
                try armazem.salvar(importadas: vindas)
                contagem[chave, default: 0] += 1
            } catch { falhas += 1 }
        }
        if falhas > 0 { aviso = "Não consegui trazer \(falhas) \(falhas == 1 ? "conversa" : "conversas"). Vou tentar de novo na próxima vez que o app abrir." }
        let descricoes = Dictionary(agentes.map { ($0.nome, $0.descricao) }) { a, _ in a }
        importacao = .pronta(ResumoImportacao(total: contagem.values.reduce(0, +), equipes: contagem.map { nome, n in
            .init(agente: nome, descricao: nome.isEmpty ? "Perguntas e assuntos soltos" : descricoes[nome] ?? "", fantasia: roupas[nome] ?? .pirata, conversas: n, novo: criados.contains(nome),
                  instrucoes: criados.contains(nome) ? plano.novos.first { $0.nome == nome }?.instrucoes ?? "" : "")
        }.sorted { ($0.agente.isEmpty ? 0 : 1, $0.conversas, $1.agente) > ($1.agente.isEmpty ? 0 : 1, $1.conversas, $0.agente) }))
    }

    /// Conversa que andou lá fora e ainda não foi continuada por aqui: traz o que há de novo.
    private func atualizar(_ achadas: [ConversaAchada], _ leitor: LeitorConversas) async {
        // Pelas versões também: a do terminal muda de id quando é continuada no app do Claude.
        let porId = Dictionary(achadas.flatMap { a in ([a.id] + a.versoes).map { ($0, a) } }) { a, _ in a }
        for c in canais where c.sessao == nil {
            // Mais recente que `visto`: a pessoa já escreveu nela por aqui, mesmo que a mensagem não tenha saído.
            guard let o = c.origem, o.sessao != nil, c.atualizado <= o.visto, let nova = porId[o.id], nova.atualizado > o.visto else { continue }
            let itens = await Task.detached { leitor.itens(nova) }.value
            // Enquanto lia, a pessoa pode ter escrito aqui: aí vale o que está aqui.
            guard let agora = canal(c.id), agora.sessao == nil, agora.atualizado == c.atualizado, carregado(c.id)?.ocupado != true, itens.count >= estado(c.id).itens.count else { continue }
            estado(c.id).itens = itens
            salvarHistorico(c.id)
            alterar(c.id) { $0.origem = .init(id: o.id, sessao: nova.sessao, visto: nova.atualizado); $0.atualizado = nova.atualizado; $0.arquivado = nil }
        }
        canais.sort { $0.atualizado > $1.atualizado }
    }

    private func pastaViva(_ p: String) -> String {
        [p, pastaProjetos.path].first { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue } ?? casa.path
    }
}

/// Mostra o andamento e, no fim, quem ficou com o quê.
struct ImportacaoModal: View {
    @Environment(ModeloPainel.self) private var m
    @State private var aberto: String?

    var body: some View {
        let etapa = m.importacao ?? .procurando
        ZStack {
            Tema.veu.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                TituloPixel("Suas conversas").frame(maxWidth: .infinity, alignment: .leading)
                switch etapa {
                case .pronta(let r):
                    Text(etapa.texto + (r.equipes.contains(where: \.novo) ? " Criei os agentes que faltavam. Clique em um novo para ver como ele vai trabalhar." : "")).fixedSize(horizontal: false, vertical: true)
                    if !r.equipes.isEmpty { lista(r) }
                    HStack {
                        if r.total > 0 { Button("Ver no World") { fechar(); m.viagens += 1; m.tela = .mundo }.buttonStyle(BotaoPixel()) }
                        Spacer()
                        Button(r.total > 0 ? "Começar" : "Fechar", action: fechar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).keyboardShortcut(.defaultAction)
                    }
                case .falhou(let t):
                    HStack(spacing: 18) {
                        Bichinho(humor: .chamando, ponto: 5).frame(width: 80)
                        Text(t).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button("Agora não", action: fechar).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction)
                        Spacer()
                        Button("Trazer sem separar") { Task { await m.puxarConversas(pedido: true, semOrganizar: true) } }.buttonStyle(BotaoPixel())
                        Button("Tentar de novo") { Task { await m.puxarConversas(pedido: true) } }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).keyboardShortcut(.defaultAction)
                    }
                default:
                    HStack(spacing: 18) {
                        Bichinho(fantasia: .detetive, humor: .pensando, ponto: 5).frame(width: 80)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(etapa.texto).contentTransition(.identity)
                            BarraPixel(parte: parte(etapa))
                        }
                    }
                    HStack {
                        Text("As originais continuam no app do Claude.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                        Spacer()
                        Button("Continuar usando") { m.verImportacao = false }.buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction)
                    }
                }
            }
            .padding(24).frame(maxWidth: 620).caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
            .font(Tema.corpo()).foregroundStyle(Tema.texto).padding(40)
        }
    }

    private func lista(_ r: ResumoImportacao) -> some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(r.equipes) { e in
                    if e.novo {
                        Button { aberto = aberto == e.id ? nil : e.id } label: { linha(e) }.buttonStyle(.plain).accessibilityHint("Mostra as instruções")
                    } else { linha(e) }
                    if e.novo, aberto == e.id {
                        Text(e.descricao + "\n\n" + e.instrucoes).font(Tema.corpo(12)).foregroundStyle(Tema.apagado).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12).caixaPixel(Tema.elevado).padding(.horizontal, 8).padding(.bottom, 6)
                    }
                }
            }.padding(8)
        }.rolagemLimpa().frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true).caixaPixel(Tema.fundo)
    }
    private func linha(_ e: ResumoImportacao.Equipe) -> some View {
        HStack(spacing: 12) {
            Bichinho(fantasia: e.fantasia, ponto: 2, animado: false).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.agente.isEmpty ? "Claude geral" : e.agente).font(Tema.corpo(13).weight(.semibold)).lineLimit(1)
                Text(e.descricao).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if e.novo {
                Text("Novo").font(Tema.corpo(11).weight(.semibold)).foregroundStyle(Tema.sobreCor)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(FormaPixel(degrau: 2).fill(Tema.verde))
            }
            Text(e.conversas == 1 ? "1 conversa" : "\(e.conversas) conversas").font(Tema.corpo(12)).lineLimit(1).fixedSize()
        }.padding(.horizontal, 12).padding(.vertical, 7).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
    private func parte(_ e: EtapaImportacao) -> Double? {
        if case .trazendo(let i, let n) = e { return Double(i) / Double(max(n, 1)) }
        return nil
    }
    private func fechar() { m.verImportacao = false; m.importacao = nil }
}

/// Barra em blocos. Sem medida conhecida, um bloco passeia de um lado ao outro.
struct BarraPixel: View {
    let parte: Double?
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    var body: some View {
        Compasso(cada: 1 / 10, parado: parte != nil || semMovimento) { agora in
            Canvas { ctx, t in
                let n = Int(t.width / 14), passo = Int(agora.timeIntervalSinceReferenceDate * 10)
                for i in 0..<max(n, 1) {
                    let cheio = parte.map { Double(i) < $0 * Double(n) } ?? (0..<4).contains((passo - i + n * 1000) % max(n, 1))
                    ctx.fill(Path(CGRect(x: Double(i) * 14, y: 0, width: 10, height: t.height)), with: .color(cheio ? Tema.laranja : Tema.linha), style: FillStyle(antialiased: false))
                }
            }
        }.frame(height: 10).accessibilityHidden(true)
    }
}
