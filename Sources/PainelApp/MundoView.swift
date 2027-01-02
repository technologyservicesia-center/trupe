import PainelCore
import SwiftUI

extension Ficha {
    static func nome(_ agente: String) -> String { agente.isEmpty ? "Claude" : agente == Videos.agente ? "marketing" : agente }
}

extension ModeloPainel {
    /// A situação de cada agente, somando todas as conversas e os ajudantes que elas chamaram.
    var fichas: [Ficha] {
        let existentes = Set(agentes.map(\.nome))
        var achados: [String: Ficha] = [:]
        func anotar(_ nome: String, _ s: Ficha.Situacao, _ c: Canal) {
            var f = achados[nome] ?? Ficha(id: nome, nome: Ficha.nome(nome), fantasia: .pirata, conversa: c.id, titulo: c.titulo)
            if s != .folga { f.tarefas += 1 }
            // Vale a conversa mais urgente: quem espera você, depois quem trabalha.
            if s == .esperando && f.situacao != .esperando || s == .trabalhando && f.situacao == .folga { f.situacao = s; f.conversa = c.id; f.titulo = c.titulo }
            achados[nome] = f
        }
        for c in (salas.marketing ? ativos : conversas).sorted(by: { $0.atualizado > $1.atualizado }) {
            // `carregado`, e não `estado`: aqui não se lê histórico do disco.
            let dono = c.agente ?? "", e = carregado(c.id), ajudantes = e?.ajudantes ?? [:]
            let pediu = e?.pedidos.contains { $0.ajudante.map { ajudantes[$0] == nil } ?? true } == true
            anotar(dono, pediu ? .esperando : e?.trabalhando == true || e?.comandos.isEmpty == false ? .trabalhando : .folga, c)
            for (id, a) in ajudantes {
                // Ajudantes de fora da Trupe, como os que vêm com o Claude Code, contam para o dono da conversa.
                anotar(existentes.contains(a.agente) ? a.agente : dono, e?.pedidos.contains { $0.ajudante == id } == true ? .esperando : .trabalhando, c)
            }
        }
        var vistos = Set<String>()
        // Agente com o arquivo apagado continua no prédio enquanto trabalha.
        let apagados = achados.values.filter { $0.situacao != .folga }.map(\.id).sorted()
        // Só entra no prédio quem tem conversa ou foi chamado agora: os mesmos agentes do menu.
        let presentes = ([""] + agentes.map(\.nome)).filter { achados[$0] != nil } + apagados
        let nomes = (presentes.isEmpty ? [""] : presentes).filter { vistos.insert($0).inserted }

        // O personagem é o da conversa mais recente; quem foi só chamado por outra conversa recebe um que ninguém usa.
        var roupas = Dictionary(uniqueKeysWithValues: GrupoCanais.agrupar(ativos).map { ($0.id, fantasia($0.recente.id)) })
        var livres = Fantasia.sorteaveis.filter { !roupas.values.contains($0) }
        for (i, n) in nomes.enumerated() where roupas[n] == nil {
            roupas[n] = livres.isEmpty ? Fantasia.sorteaveis[i % Fantasia.sorteaveis.count] : livres.removeFirst()
        }
        return nomes.map { n in
            let a = achados[n]
            return Ficha(id: n, nome: Ficha.nome(n), fantasia: roupas[n] ?? .pirata, situacao: a?.situacao ?? .folga,
                         conversa: a?.conversa, titulo: a?.titulo, tarefas: a?.tarefas ?? 0)
        } + [fichaFaxineira]
    }
}

/// O escritório da Trupe: o planeta, o mergulho e o prédio com todo mundo dentro.
struct MundoView: View {
    @Environment(ModeloPainel.self) private var m
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    @Environment(\.displayScale) private var densidade
    @Environment(\.controlActiveState) private var janela
    @Environment(\.isEnabled) private var livre
    @Environment(\.festa) private var festa
    /// A situação com a lista de nomes aberta.
    @State private var lista: Ficha.Situacao?
    @State private var cena = CenaMundo()
    /// Hora em que a viagem começou; vazio depois da chegada.
    @State private var partida: Date? = Date()
    @State private var escolhido: String?
    @State private var emCima: String?
    private let topo = 88.0

    private var viajando: Bool { partida != nil && !semMovimento }

    var body: some View {
        let fichas = m.fichas
        GeometryReader { g in
            Compasso(cada: viajando ? 1 / 30 : janela == .inactive ? 1 / 10 : 1 / 20, parado: semMovimento || !livre) { agora in
                instante(g.size, agora, fichas).cenaNoturna()
            }
            .contentShape(Rectangle())
            // Vale já no primeiro clique, mesmo com outro app na frente.
            .allowsWindowActivationEvents(true)
            .onTapGesture { p in
                if viajando { chegar() } else if cena.noPolicial(p), cena.quem(em: p) == nil { m.visitas += 1; m.tela = .cerebro } else { escolher(cena.quem(em: p)) }
            }
            .onContinuousHover { fase in
                var quem: String?
                if case .active(let p) = fase, !viajando { quem = cena.quem(em: p) ?? (cena.noPolicial(p) ? "policial" : nil) }
                if quem != emCima { emCima = quem }
            }
            .pointerStyle(emCima == nil ? nil : .link)
        }
        .clipped()
        // Para leitores de tela é uma figura; as pessoas se escolhem pelas listas do topo.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Escritório da Trupe").accessibilityAddTraits(.isImage)
        .accessibilityHidden(!livre)
        .overlay(alignment: .top) { if !viajando { cabecalho(fichas).geometryGroup().transition(.move(edge: .top)) } }
        .botaoPular(viajando, acao: chegar)
        .clipped()
        .task {
            m.recarregar()
            try? await Task.sleep(for: .seconds(Viagem.duracao))
            if !Task.isCancelled { chegar() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in m.recarregar() }
    }

    private func instante(_ tam: CGSize, _ agora: Date, _ fichas: [Ficha]) -> some View {
        let v = viajando ? partida.map { min(max(agora.timeIntervalSince($0), 0), Viagem.duracao) } : nil
        cena.festa = festa
        let imagem = cena.pintar(tam, topo: topo, densidade: densidade, fichas: fichas, agora: agora, viagem: v, semMovimento: semMovimento)
        return ZStack(alignment: .topLeading) {
            Tema.fundo
            if let imagem {
                Image(decorative: imagem, scale: 1).interpolation(.none).resizable()
                    .frame(width: Double(imagem.width) * cena.ponto, height: Double(imagem.height) * cena.ponto)
            }
            if v == nil {
                Canvas { ctx, _ in
                    for e in cena.etiquetas(mouse: emCima) {
                        ctx.draw(Text(e.nome).font(Tema.corpo(cena.letra).weight(.medium)).foregroundStyle(e.cor), at: CGPoint(x: e.x, y: e.y))
                    }
                }
            }
        }
    }

    private func chegar() { withAnimation(.easeOut(duration: 0.3)) { partida = nil } }
    private func escolher(_ id: String?) { escolhido = id; cena.escolhido = id }

    // MARK: topo

    private func cabecalho(_ fichas: [Ficha]) -> some View {
        HStack(spacing: 14) {
            GloboPixel(ponto: 3)
            TituloPixel("World").frame(maxWidth: .infinity, alignment: .leading)
            if let f = fichas.first(where: { $0.id == escolhido }) { cartao(f).layoutPriority(1) } else { contagem(fichas) }
        }.padding(.horizontal, 24).topoPixel()
    }
    /// Quantos estão em cada situação. O clique abre a lista de nomes, para não ter de caçar quem está andando.
    private func contagem(_ fichas: [Ficha]) -> some View {
        HStack(spacing: 18) {
            ForEach([(Ficha.Situacao.esperando, "esperando você", Tema.amarelo), (.trabalhando, "trabalhando", Tema.laranja), (.folga, "de folga", Tema.verde)], id: \.1) { s, nome, cor in
                let grupo = fichas.filter { $0.situacao == s }
                let rotulo = HStack(spacing: 7) { Rectangle().fill(cor).frame(width: 8, height: 8); Text("\(grupo.count) \(nome)").font(Tema.corpo(12)).lineLimit(1) }
                if !grupo.isEmpty {
                    Button { lista = s } label: { rotulo.contentShape(Rectangle()) }.buttonStyle(.plain)
                        .listaPixel(Binding(get: { lista == s }, set: { lista = $0 ? s : nil }), nome: nome) {
                            OpcoesRolando(quantas: grupo.count) { ForEach(grupo) { f in ItemMenu(f.nome) { lista = nil; escolher(f.id) } } }
                        }
                } else if s != .esperando { rotulo }
            }
        }.fixedSize()
    }
    private func cartao(_ f: Ficha) -> some View {
        HStack(spacing: 12) {
            Bichinho(fantasia: f.fantasia, humor: f.situacao == .esperando ? .chamando : f.situacao == .trabalhando ? .pensando : .feliz, ponto: 2.5)
            VStack(alignment: .leading, spacing: 3) {
                Text(f.nome).font(Tema.corpo(13).weight(.semibold)).textCase(.uppercase).lineLimit(1)
                // O que a pessoa faz muda sozinho; o resto do cartão, só quando a situação muda.
                Compasso(cada: 0.5) { _ in
                    Text(cena.mundo.moradores.first { $0.id == f.id }?.fazendo(cena.mundo.agora) ?? descricao(f)).font(Tema.corpo(12))
                        .foregroundStyle(f.situacao == .esperando ? Tema.amarelo : f.situacao == .trabalhando ? Tema.laranja : Tema.verde).lineLimit(1)
                }
                Text(f.titulo.map { f.situacao == .folga && f.id != ModeloPainel.faxineira ? "Última conversa: \($0)" : $0 } ?? "Ainda não tem conversa").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
            }.frame(maxWidth: 280, alignment: .leading)
            if f.id == ModeloPainel.faxineira { Button("Abrir faxina") { m.faxina.aba = .limpar; m.tela = .faxina }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize() }
            else if let c = f.conversa { Button("Abrir conversa") { m.tela = .canal(c) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize() }
            else { Button("+ Novo canal") { m.preferido = f.id.isEmpty ? nil : f.id; m.novoCanal = true }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize() }
        }
    }
    private func descricao(_ f: Ficha) -> String {
        switch f.situacao { case .folga: "de folga"; case .trabalhando: "trabalhando"; case .esperando: "esperando sua resposta" }
    }
}

/// O planetinha de World. Gira quando o mouse passa por cima.
struct GloboPixel: View {
    var ponto: CGFloat = 2
    @State private var emCima = false
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !emCima || semMovimento)) { linha in
            let voltas = Viagem.miniaturas, i = emCima && !semMovimento ? Int(linha.date.timeIntervalSinceReferenceDate / 0.12) % max(voltas.count, 1) : 0
            if voltas.indices.contains(i) { Image(decorative: voltas[i], scale: 1).interpolation(.none).resizable() }
        }
        .frame(width: 16 * ponto, height: 16 * ponto).contentShape(Rectangle()).onHover { emCima = $0 }
        .accessibilityHidden(true)
    }
}
