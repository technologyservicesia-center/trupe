import PainelCore
import SwiftUI

struct ConversaView: View {
    let id: UUID
    @Environment(ModeloPainel.self) private var m
    @State private var verAcessos = false

    var body: some View {
        VStack(spacing: 0) {
            if let c = m.canal(id) { topo(c, m.estado(id)) }
            ConversaCorpo(id: id)
        }
    }

    private func topo(_ c: Canal, _ e: EstadoCanal) -> some View {
        HStack(spacing: 12) {
            TituloPixel(c.titulo).layoutPriority(1)
            // Passeia sobre a linha do topo; o título longo se encurta antes de tirar o lugar dele.
            Passeio(humor: e.humor, fantasia: m.fantasia(id), chao: false).frame(minWidth: 110, maxWidth: .infinity, maxHeight: .infinity)
            // Mudar as senhas reabre o processo, o que derrubaria um ajudante ainda trabalhando.
            Button("Senhas: \(c.acessos.count)") { verAcessos = true }.buttonStyle(BotaoPixel()).fixedSize().disabled(e.ocupado)
                .listaPixel($verAcessos, nome: "senhas", largura: 400) {
                    BalaoAcessos(escolhidos: Binding(get: { m.canal(id)?.acessos ?? [] }, set: { v in m.alterar(id) { $0.acessos = v } }), direto: c.modo == .direto)
                }.onChange(of: e.ocupado) { if e.ocupado { verAcessos = false } }
            if m.salas.codigo { BotaoIcone(icone: .codigo, nome: "Ver o código do projeto desta conversa") { Task { await m.abrirCodigoDaConversa(id) } } }
            SeletorPermissoes(canal: c, ocupado: e.ocupado)
        }
        .padding(.horizontal, 24).topoPixel()
    }
}

/// Como a conversa pede permissão. Vale na hora, menos entrar ou sair de "Só planejar": isso reabre o processo e espera o trabalho acabar.
struct SeletorPermissoes: View {
    let canal: Canal
    let ocupado: Bool
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        SeletorPixel(rotulo: "Permissões", valor: canal.modo.nome) { fechar in
            ForEach(ModoPermissao.allCases.filter { !ocupado || $0 != .planejar }, id: \.self) { x in ItemMenu(x.nome, marcado: x == canal.modo) { fechar(); m.mudarModo(canal.id, x) } }
        }.frame(width: 210).disabled(ocupado && canal.modo == .planejar)
    }
}

/// As mensagens, os pedidos e onde escrever: a conversa inteira, menos o topo.
struct ConversaCorpo: View {
    let id: UUID
    var margem: CGFloat = 24
    var convite = "Escreva para o Claude"
    @Environment(ModeloPainel.self) private var m
    @FocusState private var foco: Bool
    /// A primeira mensagem à mostra. Fica parada enquanto as novas chegam: se andasse junto, o pedido da pessoa sairia da tela no meio de um vídeo, que tem dezenas de passos.
    @State private var inicio: Int?
    /// A tela acompanha o fim só para quem está nele. Quem subiu para ler não é tirado do lugar.
    @State private var seguindo = true
    /// A pessoa está com a mão na rolagem: nada mexe na tela até ela soltar.
    @State private var rolando = false
    /// Ao mudar de tamanho, a janela também desloca a conversa: logo depois disso, uma mudança de posição não é a pessoa subindo.
    @State private var janelaMudou = Date.distantPast
    @State private var chegou = false
    @State private var soltando = false
    @State private var altoAnexos: CGFloat = 44
    private static let leva = 60, maximo = 400

    /// Conversas trazidas de fora podem ter milhares de mensagens: abre nas últimas, com o último pedido da pessoa entre elas, e mostra o resto a pedido.
    static func comeco(_ itens: [ItemConversa]) -> Int {
        let n = itens.count, pedido = itens.suffix(maximo / 2).lastIndex { $0.tipo == .pessoa } ?? n
        return max(min(n - leva, pedido), 0)
    }

    var body: some View {
        let e = m.estado(id), escondidas = inicio.flatMap { $0 < max(e.itens.count, 1) ? $0 : nil } ?? Self.comeco(e.itens)
        VStack(spacing: 0) {
            ScrollViewReader { rolagem in
            ScrollView {
                // Sem `LazyVStack`: ele estima a altura das mensagens e, ao descer para o fim, às vezes parava num pedaço sem nada, com a conversa inteira sumida.
                VStack(alignment: .leading, spacing: 14) {
                    if escondidas > 0 {
                        Button("Mostrar mensagens anteriores (\(escondidas))") {
                            let primeira = e.itens[escondidas].id
                            inicio = max(escondidas - Self.leva, 0); seguindo = false
                            // Mantém na tela o que já estava sendo lido.
                            Task { rolagem.scrollTo(primeira, anchor: .top) }
                        }.buttonStyle(BotaoPixel()).frame(maxWidth: .infinity)
                    }
                    ForEach(escondidas / Bloco.tamanho..<(e.itens.count + Bloco.tamanho - 1) / Bloco.tamanho, id: \.self) { n in
                        Bloco(itens: Array(e.itens[max(n * Bloco.tamanho, escondidas)..<min((n + 1) * Bloco.tamanho, e.itens.count)]), conta: m.conta, fantasia: m.fantasia(id), canal: id).equatable()
                    }
                    if !e.parcial.isEmpty { BolhaClaude(texto: e.parcial, fantasia: m.fantasia(id)) }
                    else if e.digitando || e.esperando != nil { BolhaDigitando(fantasia: m.fantasia(id), espera: e.aviso) }
                    if e.sumiu {
                        Button("Recomeçar conversa") { m.recomecar(id) }.buttonStyle(BotaoPixel(cor: Tema.amarelo, letra: Tema.sobreCor))
                    }
                }
                // A largura ideal é fixa: sem isso, seria a da frase que está chegando, e a conversa inteira era medida de novo a cada pedaço dela.
                .padding(margem).frame(idealWidth: 400, maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(height: 1).id("fim")
            }
            .rolagemLimpa()
            .defaultScrollAnchor(.bottom)
            .onScrollGeometryChange(for: Leitura.self) { Leitura(topo: $0.visibleRect.minY, janela: $0.visibleRect.size, alto: $0.contentSize.height) } action: { antes, agora in
                // Quem rola é a pessoa quando só a posição muda, ou quando ela sobe. O resto é a conversa crescendo ou a janela mudando de tamanho.
                if agora.janela != antes.janela { janelaMudou = .now }
                let daPessoa = rolando || Date.now.timeIntervalSince(janelaMudou) > 0.3
                if daPessoa, agora.janela == antes.janela && agora.alto == antes.alto || agora.topo < antes.topo - 1 && agora.longe { seguindo = !agora.longe; if seguindo { chegou = false } }
                else if seguindo, !rolando, agora.falta > 1 { rolagem.scrollTo("fim", anchor: .bottom) }
                // Quando a janela muda de altura, o macOS às vezes para antes do fim, embora a medida diga que chegou: confere depois que ela se acertar.
                if seguindo, agora.janela != antes.janela { Task { if seguindo, !rolando { rolagem.scrollTo("fim", anchor: .bottom) } } }
            }
            .onScrollPhaseChange { _, fase, onde in
                let mexe = fase == .tracking || fase == .interacting || fase == .decelerating; guard mexe != rolando else { return }
                rolando = mexe; guard !mexe else { return }
                // Quem só segurou a tela enquanto a resposta crescia não subiu: continua acompanhando.
                let g = onde.geometry; if !Leitura(topo: g.visibleRect.minY, janela: g.visibleRect.size, alto: g.contentSize.height).longe { seguindo = true }
                if seguindo { chegou = false; rolagem.scrollTo("fim", anchor: .bottom) }
            }
            .overlay(alignment: .bottom) {
                if chegou, !seguindo { Button("Ver mensagens novas") { seguindo = true; rolando = false; chegou = false; rolagem.scrollTo("fim", anchor: .bottom) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).padding(.bottom, 12) }
            }
            .onChange(of: [e.itens.count, e.parcial.count, e.pedidos.count, Int(altoAnexos), e.anexos.count, e.recadoAnexo?.count ?? 0, e.sitesNoChrome.count, e.digitando ? 1 : e.esperando != nil ? 2 : 0]) { if seguindo, !rolando { rolagem.scrollTo("fim", anchor: .bottom) } }
            .onChange(of: e.itens.count) { antes, agora in
                if !seguindo || rolando, agora > antes { chegou = true }
                // Só para quem está no fim, onde o corte não se vê: milhares de mensagens de uma vez deixariam a tela lenta.
                if seguindo, !rolando, agora - escondidas > Self.maximo { inicio = Self.comeco(e.itens) }
            }
            }
            if let p = e.pedidos.first {
                Group {
                    if p.ferramenta == "AskUserQuestion" { CartaoPergunta(pedido: p, canal: id) }
                    else { CartaoPermissao(pedido: p, canal: id, limpar: e.redator) }
                }.id(p.id).padding(.horizontal, margem).padding(.bottom, 10)
            }
            if !e.sitesNoChrome.isEmpty {
                HStack(spacing: 12) {
                    Text("Chrome liberado: \(e.sitesNoChrome.sorted().joined(separator: ", "))").font(Tema.corpo(12)).foregroundStyle(Tema.amarelo).lineLimit(1).truncationMode(.tail).help(e.sitesNoChrome.sorted().joined(separator: "\n")).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Voltar a perguntar") { e.sitesNoChrome = [] }.buttonStyle(BotaoPixel()).fixedSize()
                }.padding(.horizontal, margem).padding(.top, 10)
            }
            compositor(e).padding(.horizontal, margem).padding(.top, 10).padding(.bottom, 20)
        }
        .overlay { AlvoDeArquivos(pode: m.podeAnexar, emCima: { soltando = $0 }, soltar: anexar).accessibilityHidden(true) }
        .onAppear { foco = true; if inicio == nil { inicio = Self.comeco(e.itens) } }
    }
    private func anexar(_ us: [URL]) {
        guard !us.isEmpty, m.podeAnexar else { return }
        m.anexar(us, em: id); foco = true
    }

    private func compositor(_ e: EstadoCanal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AnexosEscolhidos(anexos: Bindable(e).anexos, recado: Bindable(e).recadoAnexo, alto: $altoAnexos)
            escrever(e)
        }
        .padding(10).caixaPixel(Tema.painel, borda: foco || soltando ? Tema.laranja : Tema.linha)
        .background { VigiaCola(ligado: foco && m.podeAnexar, anexar: anexar) }
    }
    private func escrever(_ e: EstadoCanal) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            BotaoIcone(icone: .clipe, nome: "Anexar arquivos") { anexar(Escolher.arquivos("Escolha os arquivos para o Claude ler", tipos: [], varios: true)) }
            TextField(soltando ? "Solte os arquivos aqui" : convite, text: Bindable(e).rascunho, axis: .vertical)
                .textFieldStyle(.plain).font(Tema.corpo(14)).lineLimit(1...10).focused($foco)
                .onSubmit { enviar(e) }.padding(.vertical, 8)
            if e.ocupado { Button("Parar") { m.parar(id) }.buttonStyle(BotaoPixel(cor: Tema.vermelho, letra: Tema.sobreCor)) }
            // Também no meio do trabalho: o Claude lê quando acaba o passo em que está.
            Button("Enviar") { enviar(e) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
                .disabled(e.anexos.isEmpty && e.rascunho.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
    private func enviar(_ e: EstadoCanal) {
        let t = e.rascunho.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || !e.anexos.isEmpty, !m.saindo else { return }
        let us = e.anexos
        seguindo = true; rolando = false; chegou = false
        e.rascunho = ""; e.anexos = []; e.recadoAnexo = nil; m.enviar(t, anexos: us, para: id)
    }
}

/// Um pedaço da conversa. Só o último muda enquanto a resposta chega: os outros não são medidos de novo, e uma conversa comprida não fica lenta.
private struct Bloco: View, Equatable {
    static let tamanho = 20
    let itens: [ItemConversa], conta: ContaClaude?, fantasia: Fantasia, canal: UUID
    var body: some View {
        Coluna(vao: 14) { ForEach(itens) { Bolha(item: $0, conta: conta, fantasia: fantasia, canal: canal) } }
    }
}

/// Um embaixo do outro, sempre na margem esquerda. O `VStack` pergunta o alinhamento de cada coisa que tem dentro a cada mudança, e com centenas de mensagens isso passava de 400 milésimos.
private struct Coluna: Layout {
    let vao: CGFloat
    /// As alturas já medidas em cada largura: a janela pergunta por mais de uma a cada mudança.
    typealias Medida = [CGFloat: [CGFloat]]
    func makeCache(subviews: Subviews) -> Medida { [:] }
    func updateCache(_ c: inout Medida, subviews: Subviews) { c = [:] }
    private func altos(_ l: CGFloat, _ v: Subviews, _ c: inout Medida) -> [CGFloat] {
        if let a = c[l], a.count == v.count { return a }
        if c.count > 7 { c = [:] }
        let a = v.map { $0.sizeThatFits(ProposedViewSize(width: l, height: nil)).height }; c[l] = a; return a
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews v: Subviews, cache c: inout Medida) -> CGSize {
        let l = p.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width; guard l.isFinite else { return CGSize(width: 320, height: 0) }
        return CGSize(width: l, height: altos(l, v, &c).reduce(0, +) + vao * CGFloat(max(v.count - 1, 0)))
    }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews v: Subviews, cache c: inout Medida) {
        var y = r.minY; for (x, a) in zip(v, altos(r.width, v, &c)) { x.place(at: CGPoint(x: r.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: r.width, height: nil)); y += a + vao }
    }
    func explicitAlignment(of g: HorizontalAlignment, in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Medida) -> CGFloat? { nil }
    func explicitAlignment(of g: VerticalAlignment, in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Medida) -> CGFloat? { nil }
}

/// Onde a pessoa está na conversa.
private struct Leitura: Equatable {
    var topo: CGFloat, janela: CGSize, alto: CGFloat
    var falta: CGFloat { alto - topo - janela.height }
    var longe: Bool { falta > 40 }
}

struct Bolha: View {
    let item: ItemConversa
    let conta: ContaClaude?
    let fantasia: Fantasia
    /// De onde vêm os arquivos anexados.
    var canal: UUID?
    @Environment(ModeloPainel.self) private var m
    @State private var emCima = false
    var body: some View {
        switch item.tipo {
        case .pessoa:
            HStack(alignment: .top, spacing: Fotinha.vao) {
                VStack(alignment: .leading, spacing: 10) {
                    if !item.texto.isEmpty { Text(item.texto).textSelection(.enabled) }
                    if let canal, let l = item.anexos, !l.isEmpty { AnexosEnviados(anexos: l, canal: canal) }
                }.padding(14).caixaPixel(Tema.elevado)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                InicialConta(conta: conta, lado: Fotinha.lado)
            }.padding(.leading, Fotinha.lado + Fotinha.vao)
        case .claude: BolhaClaude(texto: item.texto, fantasia: fantasia)
        case .ferramenta:
            let falhou = item.detalhe?.contains("\nNão deu certo:") == true
            Button { if let canal { m.verPasso(item, em: canal) } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Rectangle().fill(falhou ? Tema.vermelho : Tema.verde).frame(width: 6, height: 6)
                    Text(ResumoFerramenta.nome(item.texto)).foregroundStyle(emCima ? Tema.laranja : Tema.texto)
                    Text(item.detalhe?.components(separatedBy: "\n").first ?? "").foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.middle)
                    // Sempre à vista: sem ele, nada diz que a linha abre o código.
                    Text("ver código").foregroundStyle(Tema.laranja).underline(emCima).fixedSize().opacity(emCima ? 1 : 0.75)
                }.font(Tema.corpo(12)).padding(.vertical, 2).contentShape(Rectangle())
            }.buttonStyle(.plain).onHover { emCima = $0 }.help("Ver o código deste passo").accessibilityHint("Mostra o código").padding(.leading, Fotinha.lado + Fotinha.vao)
        case .aviso:
            Text(item.texto).foregroundStyle(Tema.amarelo).textSelection(.enabled).padding(12).caixaPixel(borda: Tema.amarelo)
                .padding(.horizontal, Fotinha.lado + Fotinha.vao)
        }
    }
}

/// Os arquivos que foram com a mensagem. O clique abre a cópia guardada.
private struct AnexosEnviados: View {
    let anexos: [Anexo], canal: UUID
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(anexos.enumerated()), id: \.offset) { _, a in
                FichaAnexo(nome: a.nome, arquivo: Anexos.lugar(a, em: m.armazem.anexos(canal)), abrir: a.guardado ? { Task { await m.abrirAnexo(a, em: canal) } } : nil)
            }
        }.frame(maxWidth: 300)
    }
}

/// A resposta usa a mesma caixa da mensagem enviada, do lado esquerdo.
struct BolhaClaude: View {
    let texto: String
    let fantasia: Fantasia
    var body: some View { CaixaClaude(fantasia: fantasia) { TextoRico(texto: texto) } }
}
private struct CaixaClaude<C: View>: View {
    let fantasia: Fantasia
    @ViewBuilder let conteudo: C
    var body: some View {
        HStack(alignment: .top, spacing: Fotinha.vao) {
            Fotinha(fantasia: fantasia)
            conteudo.padding(14).caixaPixel(Tema.elevado).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.trailing, Fotinha.lado + Fotinha.vao)
    }
}
/// Os três pontinhos, no lugar em que a resposta vai aparecer. Têm a altura de uma linha: quando o texto chega, a conversa não pula.
struct BolhaDigitando: View {
    let fantasia: Fantasia
    /// O que ela espera acabar, quando já respondeu e vai continuar sozinha.
    var espera: String?
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    /// Qual ponto está no alto no instante `t`. Depois do terceiro, uma pausa.
    static func alto(_ t: TimeInterval) -> Int { Int((t / 0.18).rounded(.down)) % 5 }
    var body: some View {
        CaixaClaude(fantasia: fantasia) {
            Compasso(cada: 0.09, parado: semMovimento) { agora in
                let a = semMovimento ? -1 : Self.alto(agora.timeIntervalSinceReferenceDate)
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in Rectangle().fill(i == a ? Tema.laranja : Tema.apagado).frame(width: 6, height: 6).offset(y: i == a ? -4 : 0) }
                    if let espera { Text(espera).font(Tema.corpo(12)).foregroundStyle(Tema.apagado).lineLimit(1).padding(.leading, 6) }
                }
            }.frame(height: 18).padding(.horizontal, 2)
        }.accessibilityElement(children: .ignore).accessibilityLabel(espera ?? "O Claude está digitando")
    }
}

/// O agente ao lado da resposta dele, no mesmo tamanho da foto da pessoa.
struct Fotinha: View {
    static let lado: CGFloat = 44, vao: CGFloat = 10
    let fantasia: Fantasia
    var body: some View {
        Bichinho(fantasia: fantasia, ponto: 2, animado: false).frame(width: Self.lado, height: Self.lado)
            .background(FormaPixel(degrau: 3).fill(Tema.elevado)).overlay(FormaPixel(degrau: 3).stroke(Tema.linha, lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// Markdown simples: títulos, listas, blocos de código e negrito. Só abre links http e https.
struct TextoRico: View {
    let texto: String
    @Environment(ModeloPainel.self) private var m
    private enum Bloco { case linha(String), titulo(String), item(String), codigo(String) }
    private var blocos: [Bloco] {
        var r: [Bloco] = [], codigo: [String]?
        for l in texto.components(separatedBy: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if let c = codigo { r.append(.codigo(c.joined(separator: "\n"))); codigo = nil } else { codigo = [] }
            } else if codigo != nil { codigo?.append(l) }
            else if t.isEmpty { continue }
            else if t.hasPrefix("#") { r.append(.titulo(t.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))) }
            else if t.hasPrefix("- ") || t.hasPrefix("* ") { r.append(.item(String(t.dropFirst(2)))) }
            else { r.append(.linha(t)) }
        }
        if let c = codigo { r.append(.codigo(c.joined(separator: "\n"))) }
        return r
    }
    private func rico(_ t: String) -> AttributedString {
        (try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocos.enumerated()), id: \.offset) { _, b in
                switch b {
                case .linha(let t): Text(rico(t)).lineSpacing(4)
                case .titulo(let t): Text(rico(t)).font(Tema.corpo(15).weight(.bold)).foregroundStyle(Tema.laranja).padding(.top, 6)
                case .item(let t):
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Rectangle().fill(Tema.laranja).frame(width: 5, height: 5).offset(y: -3)
                        Text(rico(t)).lineSpacing(4)
                    }
                case .codigo(let t):
                    // Com a barra: um mouse comum não rola para o lado.
                    ScrollView(.horizontal) { Text(t).font(Tema.corpo(12)).padding(12) }
                        .frame(maxWidth: .infinity, alignment: .leading).caixaPixel(Tema.fundo)
                }
            }
        }
        .textSelection(.enabled)
        .environment(\.openURL, OpenURLAction { u in
            // O texto do link pode mentir: a pessoa vê o endereço real antes de abrir.
            if ["http", "https"].contains(u.scheme?.lowercased()) { m.link = u; return .handled }
            return .discarded
        })
    }
}

struct CartaoPermissao: View {
    let pedido: PedidoPermissao
    let canal: UUID
    let limpar: Redator
    @Environment(ModeloPainel.self) private var m
    private var titulo: String {
        // Quem pede pode ser um ajudante, que segue trabalhando depois da resposta.
        let ajudante = pedido.ajudante.flatMap { m.estado(canal).ajudantes[$0]?.agente } ?? ""
        let quem = ajudante.isEmpty ? "O Claude" : "O agente \(ajudante)"
        return switch pedido.ferramenta {
        case "Bash": "\(quem) quer rodar um comando"
        case "Edit", "Write", "NotebookEdit": "\(quem) quer mudar um arquivo"
        case "WebFetch", "WebSearch": "\(quem) quer consultar a internet"
        case "ExitPlanMode": "\(quem) terminou o plano. Posso começar?"
        default: "\(quem) quer \(ChromeClaude.pedido(pedido) ?? "usar \(pedido.ferramenta)")"
        }
    }
    /// O botão também permite o pedido da tela. Por isso não aparece no que sempre pergunta (apagar, publicar, enviar) nem no plano, que pedem uma leitura própria.
    private var podeAprovarDireto: Bool { [.perguntar, .editar].contains(m.canal(canal)?.modo) && pedido.ferramenta != "ExitPlanMode" && !pedido.sempre }
    /// Os sites que o botão libera. No plano, nada se libera de antemão.
    private var sites: [String] { m.canal(canal)?.modo == .planejar ? [] : ChromeClaude.aLiberar(pedido) }
    @State private var leuTudo = false
    @State private var pronto = false

    var body: some View {
        let (destino, resto) = ResumoFerramenta.completo(pedido.entrada)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(titulo).font(Tema.corpo(14).weight(.semibold)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if m.estado(canal).pedidos.count > 1 { Text("1 de \(m.estado(canal).pedidos.count)").font(Tema.corpo(11)).foregroundStyle(Tema.apagado) }
            }
            ForEach(Array(destino.enumerated()), id: \.offset) { _, c in campo(c) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) { ForEach(Array(resto.enumerated()), id: \.offset) { _, c in campo(c) } }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .rolagemLimpa()
            .frame(maxHeight: 200).fixedSize(horizontal: false, vertical: true).background(Tema.fundo)
            .onScrollGeometryChange(for: Bool.self) { g in g.containerSize.height > 0 && g.visibleRect.maxY >= g.contentSize.height - 4 } action: { _, fim in
                if fim { leuTudo = true }
            }
            if (destino + resto).contains(where: \.suspeito) {
                Text("Atenção: há caracteres escondidos neste pedido, marcados com ⟨U+…⟩. Na dúvida, não permita.").foregroundStyle(Tema.vermelho)
            }
            HStack {
                Button("Permitir uma vez") { m.responder(pedido, MensagemSaida.permitir(pedido.id, entrada: pedido.entrada), em: canal) }
                    .buttonStyle(BotaoPixel(cor: Tema.verde, letra: Tema.sobreCor)).disabled(!leuTudo || !pronto)
                Button("Não permitir") { m.responder(pedido, MensagemSaida.negar(pedido.id, motivo: "A pessoa não permitiu. Pergunte o que ela prefere."), em: canal) }
                    .buttonStyle(BotaoPixel()).disabled(!pronto)
                if !leuTudo { Text("Role até o fim para liberar.").font(Tema.corpo(11)).foregroundStyle(Tema.amarelo) }
            }
            if !sites.isEmpty {
                Button("Permitir \(sites.joined(separator: " e ")) nesta conversa") { m.liberarSites(pedido, em: canal) }
                    .buttonStyle(BotaoPixel()).disabled(!leuTudo || !pronto).help("Abre, lê, clica e escreve ali, e cuida das abas que abriu, até você sair da Trupe. Rodar um código na página e enviar um arquivo pelo botão dela continuam perguntando.")
                Text("Sem perguntar de novo, inclusive para enviar, publicar, comprar ou apagar \(sites.count == 1 ? "nesse site" : "nesses sites") com a sua conta. Vale também para os ajudantes.")
                    .font(Tema.corpo(11)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true)
            }
            if podeAprovarDireto {
                Button("Aprovar direto daqui em diante") {
                    m.mudarModo(canal, .direto); m.responder(pedido, MensagemSaida.permitir(pedido.id, entrada: pedido.entrada), em: canal)
                }.buttonStyle(BotaoPixel()).disabled(!leuTudo || !pronto).help("Permite este pedido e para de perguntar nesta conversa e nos ajudantes dela, menos nos comandos mais comuns de apagar, publicar ou enviar.")
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(Tema.painel, borda: Tema.amarelo)
        // Evita que um clique duplo aprove o pedido seguinte sem leitura.
        .task { try? await Task.sleep(for: .milliseconds(600)); pronto = true }
    }
    private func campo(_ c: ResumoFerramenta.Campo) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(limpar.limpar(c.rotulo)).font(Tema.corpo(11)).foregroundStyle(Tema.laranja)
            Text(limpar.limpar(c.valor)).font(Tema.corpo(12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CartaoPergunta: View {
    let pedido: PedidoPermissao
    let canal: UUID
    @Environment(ModeloPainel.self) private var m
    @State private var escolhas: [String: [String]] = [:]
    @State private var livres: [String: String] = [:]

    private struct Pergunta { let texto: String, varias: Bool, opcoes: [(String, String)] }
    private var perguntas: [Pergunta] {
        (pedido.entrada["questions"]?.comoLista ?? []).compactMap { q in
            guard let t = q["question"]?.comoTexto else { return nil }
            return Pergunta(texto: t, varias: q["multiSelect"]?.comoLogico ?? false,
                            opcoes: (q["options"]?.comoLista ?? []).compactMap { o in o["label"]?.comoTexto.map { ($0, o["description"]?.comoTexto ?? "") } })
        }
    }
    private var respostas: [String: String] {
        var r: [String: String] = [:]
        for p in perguntas {
            let livre = (livres[p.texto] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let v = (escolhas[p.texto] ?? []) + (livre.isEmpty ? [] : [livre])
            if !v.isEmpty { r[p.texto] = v.joined(separator: ", ") }
        }
        return r
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(perguntas, id: \.texto) { p in
                        Text(p.texto).font(Tema.corpo(14).weight(.semibold))
                        ForEach(p.opcoes, id: \.0) { o in opcao(p, o) }
                        TextField("Ou escreva outra resposta", text: Binding(get: { livres[p.texto] ?? "" }, set: { livres[p.texto] = $0; if !p.varias, !$0.isEmpty { escolhas[p.texto] = [] } }))
                            .textFieldStyle(.plain).padding(10).caixaPixel(Tema.fundo)
                    }
                }.padding(2)
            }.rolagemLimpa(Tema.painel).frame(maxHeight: 320).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Responder") { m.responder(pedido, MensagemSaida.responderPergunta(pedido, respostas: respostas), em: canal) }
                    .buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(respostas.count < perguntas.count)
                Button("Pular") { m.responder(pedido, MensagemSaida.negar(pedido.id, motivo: "A pessoa preferiu não responder."), em: canal) }.buttonStyle(BotaoPixel())
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(Tema.painel, borda: Tema.amarelo)
    }
    private func opcao(_ p: Pergunta, _ o: (String, String)) -> some View {
        let marcada = escolhas[p.texto]?.contains(o.0) == true
        return Button {
            if p.varias { if marcada { escolhas[p.texto]?.removeAll { $0 == o.0 } } else { escolhas[p.texto, default: []].append(o.0) } }
            else { escolhas[p.texto] = [o.0]; livres[p.texto] = "" }
        } label: {
            HStack(spacing: 10) {
                Rectangle().fill(marcada ? Tema.laranja : Tema.linha).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(o.0)
                    if !o.1.isEmpty { Text(o.1).font(Tema.corpo(11)).foregroundStyle(Tema.apagado) }
                }
                Spacer(minLength: 0)
            }.padding(10).caixaPixel(Tema.elevado, borda: marcada ? Tema.laranja : Tema.linha).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(marcada ? .isSelected : [])
    }
}

/// Com as chaves dos projetos, a lista passa da altura da tela.
struct BalaoAcessos: View {
    @Binding var escolhidos: [String]
    var direto = false
    var body: some View {
        ScrollView { EscolhaAcessos(escolhidos: $escolhidos, direto: direto).padding(16) }.rolagemLimpa(Tema.painel).background(Tema.painel).frame(maxHeight: 420).fixedSize(horizontal: false, vertical: true)
    }
}

struct EscolhaAcessos: View {
    @Binding var escolhidos: [String]
    /// A conversa está em "Aprovar direto".
    var direto = false
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if m.acessos.isEmpty { Text("Nenhuma senha cadastrada. Cadastre em Cérebro e acessos.").foregroundStyle(Tema.apagado) }
            // As cadastradas à mão primeiro; depois, um grupo por projeto, que dá para liberar inteiro.
            ForEach(m.acessos.filter { $0.pasta == nil }) { linha($0) }
            ForEach(Set(m.acessos.compactMap(\.pasta)).sorted(), id: \.self) { p in
                let grupo = m.acessos.filter { $0.pasta == p }
                Toggle(isOn: Binding(get: { grupo.allSatisfy { escolhidos.contains($0.nome) } }, set: { marcar(grupo.map(\.nome), $0) })) {
                    Text("\(grupo[0].projeto ?? p): todas (\(grupo.count))").fontWeight(.semibold)
                }.padding(.top, 8)
                ForEach(grupo) { linha($0).padding(.leading, 18) }
            }
            if !escolhidos.isEmpty {
                Text((direto ? "Em Aprovar direto, o Claude pode usar estas senhas sem perguntar antes. " : "O Claude deste canal vai poder usar e ler estas senhas. ") + "Se um comando as mostrar, elas ficam no registro do Claude Code neste Mac.")
                    .font(Tema.corpo(11)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true)
            }
        }.font(Tema.corpo(12)).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func linha(_ a: Acesso) -> some View {
        Toggle(isOn: Binding(get: { escolhidos.contains(a.nome) }, set: { marcar([a.nome], $0) })) {
            VStack(alignment: .leading) { Text(a.nome); Text(a.descricao).font(Tema.corpo(11)).foregroundStyle(Tema.apagado) }
        }
    }
    /// Troca tudo de uma vez: cada mudança na lista reabre a conversa.
    private func marcar(_ nomes: [String], _ v: Bool) { escolhidos = escolhidos.filter { !nomes.contains($0) } + (v ? nomes : []) }
}
