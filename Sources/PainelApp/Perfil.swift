import PainelCore
import SwiftUI

/// Quadrinho da conta. O Claude Code não informa a foto, então mostra a inicial do nome cadastrado nela.
struct InicialConta: View {
    let conta: ContaClaude?
    let lado: CGFloat
    var body: some View {
        Group {
            if let letra = conta?.nome.first.map(String.init), FontePixel.desenha(letra) {
                // A letra ocupa as linhas 3 a 9 das 12 do desenho: sobe um pouco para ficar no meio.
                let p = (lado / 13).rounded(.down)
                TextoPixel(letra, ponto: p, cor: Tema.sobreCor).offset(y: -p / 2)
            } else { Bichinho(ponto: (lado / 20).rounded(.down), animado: false).offset(y: -(lado / 20).rounded(.down)) }
        }
        .frame(width: lado, height: lado)
        .background(FormaPixel(degrau: 3).fill(conta == nil ? Tema.elevado : Tema.laranja))
        .accessibilityHidden(true)
    }
}

/// Rodapé do menu: quem está conectado, Configurações e Sair.
struct RodapePerfil: View {
    let encolhida: Bool
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let nome = m.conta?.primeiroNome ?? "Minha conta"
        if encolhida {
            Button { m.configuracoes = true } label: { InicialConta(conta: m.conta, lado: 40).contentShape(Rectangle()) }
                .buttonStyle(.plain).frame(maxWidth: .infinity).help("\(nome): configurações").accessibilityLabel("Configurações de \(nome)")
        } else {
            HStack(spacing: 4) {
                HStack(spacing: 10) {
                    InicialConta(conta: m.conta, lado: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(nome).font(Tema.corpo(13).weight(.semibold)).lineLimit(1)
                        Text(m.conta?.plano ?? "Claude").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
                    }
                }.accessibilityElement(children: .combine).frame(maxWidth: .infinity, alignment: .leading)
                BotaoIcone(icone: .engrenagem, nome: "Configurações") { m.configuracoes = true }
                BotaoIcone(icone: .sair, nome: m.saindo ? "Saindo…" : "Sair da conta") { m.pedirSaida() }.disabled(m.saindo)
            }
        }
    }
}

/// Ícones em pixel de 11 x 11.
enum IconePixel: CaseIterable {
    case engrenagem, sair, voltar, lixeira, link, clipe, papel, lupa, terminal, mais, abaixar, codigo, tocar, pausar, lapis, novoArquivo, novaPasta, baixar
    var mapa: [String] {
        switch self {
        case .engrenagem: ["....###....", ".#..###..#.", "..#######..", ".####.####.", "###.....###", "###.....###", "###.....###", ".####.####.", "..#######..", ".#..###..#.", "....###...."]
        case .sair: ["######.....", "#..........", "#......#...", "#......##..", "#..#######.", "#..########", "#..#######.", "#......##..", "#......#...", "#..........", "######....."]
        case .voltar: ["...........", "...#.......", "..##.......", ".########..", "#########..", ".########..", "..##...###.", "...#....##.", ".......###.", "..######...", "..#####...."]
        case .tocar: ["...........", "..##.......", "..####.....", "..######...", "..########.", "..#########", "..########.", "..######...", "..####.....", "..##.......", "..........."]
        case .pausar: ["..........."] + Array(repeating: "..###.###..", count: 9) + ["..........."]
        case .lapis: ["........##.", ".......####", "......##.##", ".....##.##.", "....##.##..", "...##.##...", "..##.##....", ".##.##.....", ".#.##......", ".###.......", "..........."]
        case .link: ["...........", "...........", "...........", ".####.####.", "#.........#", "#..#####..#", "#.........#", ".####.####.", "...........", "...........", "..........."]
        case .clipe: ["......###..", ".....#...#.", "....#..#..#", "...#..#.#.#", "..#..#..#.#", ".#..#..#..#", "#..#..#..#.", "#.#..#..#..", "#.###..#...", "#.....#....", ".#####....."]
        case .papel: [".######....", ".#....##...", ".#....###..", ".#......#..", ".#.####.#..", ".#......#..", ".#.####.#..", ".#......#..", ".#.####.#..", ".#......#..", ".########.."]
        case .lupa: ["...####....", "..#....#...", ".#......#..", ".#......#..", ".#......#..", ".#......#..", "..#....#...", "...#####...", ".......##..", "........##.", ".........##"]
        case .terminal: ["...........", "###########", "#.........#", "#.#.......#", "#..#......#", "#...#.....#", "#..#......#", "#.#..####.#", "#.........#", "###########", "..........."]
        case .mais: ["...........", "....###....", "....###....", "....###....", ".#########.", ".#########.", ".#########.", "....###....", "....###....", "....###....", "..........."]
        case .abaixar: ["...........", "...........", "...........", ".#.......#.", ".##.....##.", "..##...##..", "...##.##...", "....###....", ".....#.....", "...........", "..........."]
        case .baixar: ["....###....", "....###....", "....###....", "....###....", ".#########.", "..#######..", "...#####...", "....###....", "#....#....#", "#.........#", "###########"]
        case .codigo: ["...........", "......#....", "..#...#.#..", ".##..##.##.", "##...#...##", "#....#....#", "##...#...##", ".##.##..##.", "..#.#...#..", "....#......", "..........."]
        case .novoArquivo: ["######.....", "#....##....", "#....###...", "#......#...", "#......#...", "#......#...", "#.......#..", "#.......#..", "#.....#####", "#.......#..", "######..#.."]
        case .novaPasta: ["...........", "####.......", "#...######.", "#.........#", "#.........#", "#.........#", "#.......#..", "#.......#..", "#.....#####", "#.......#..", "######..#.."]
        case .lixeira: ["....###....", "....#.#....", "###########", "...........", ".#########.", ".#.#.#.#.#.", ".#.#.#.#.#.", ".#.#.#.#.#.", ".#.#.#.#.#.", ".#########.", "..#######.."]
        }
    }
}

struct DesenhoIcone: View {
    let icone: IconePixel, ponto: Double, cor: Color
    var body: some View {
        Canvas { ctx, _ in
            for (l, linha) in icone.mapa.enumerated() {
                for (c, ch) in linha.enumerated() where ch == "#" {
                    ctx.fill(Path(CGRect(x: Double(c) * ponto, y: Double(l) * ponto, width: ponto, height: ponto)), with: .color(cor), style: FillStyle(antialiased: false))
                }
            }
        }.frame(width: 11 * ponto, height: 11 * ponto).accessibilityHidden(true)
    }
}

/// Botão só com o ícone; o nome aparece ao parar o mouse em cima.
struct BotaoIcone: View {
    let icone: IconePixel
    let nome: String
    let acao: () -> Void
    @State private var emCima = false
    @Environment(\.isEnabled) private var ativo
    var body: some View {
        Button(action: acao) {
            DesenhoIcone(icone: icone, ponto: 1.5, cor: emCima ? Tema.laranja : Tema.texto).frame(width: 34, height: 34)
            .background(FormaPixel(degrau: 3).fill(emCima ? Tema.elevado : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(ativo ? 1 : 0.4).onHover { emCima = $0 }.help(nome).accessibilityLabel(nome)
    }
}

struct ConfiguracoesModal: View {
    @Environment(ModeloPainel.self) private var m
    @AppStorage("historinhas") private var historinhas = true
    @AppStorage(Aparencia.chave) private var tema = Aparencia.escuro
    @AppStorage(Festa.chave) private var enfeites = Festa.pelaData

    var body: some View {
        ZStack {
            Tema.veu.ignoresSafeArea().onTapGesture { fechar() }
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    TituloPixel("Configurações").frame(maxWidth: .infinity, alignment: .leading)
                    Button("Fechar") { fechar() }.buttonStyle(BotaoPixel()).keyboardShortcut(m.listaAberta || m.perguntando ? nil : .cancelAction)
                }
                // Numa janela baixa, só o miolo rola: o título e o Fechar ficam à vista.
                ViewThatFits(in: .vertical) {
                    opcoes
                    ScrollView { opcoes }.rolagemLimpa(Tema.painel)
                }
            }
            .padding(24).frame(maxWidth: 560).caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
            .font(Tema.corpo()).foregroundStyle(Tema.texto).padding(40)
        }.mostraListas()
    }
    private var opcoes: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                InicialConta(conta: m.conta, lado: 60)
                VStack(alignment: .leading, spacing: 8) {
                    Text(m.logado == false ? "Você não está conectado" : m.conta?.nome ?? "Minha conta").font(Tema.corpo(16).weight(.semibold)).lineLimit(1)
                    if let e = m.conta?.email { Text(e).font(Tema.corpo(12)).foregroundStyle(Tema.apagado).lineLimit(1).textSelection(.enabled) }
                    if m.logado != false { Text(m.conta?.plano ?? "Claude").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }
                }
            }
            Rectangle().fill(Tema.linha).frame(height: 2)
            HStack(spacing: 8) {
                Text("Tema").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Aparencia.allCases, id: \.self) { a in
                    Button(a.nome) { tema = a }.buttonStyle(a == tema ? BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor) : BotaoPixel()).fixedSize()
                        .accessibilityLabel("Tema \(a.nome.lowercased())").accessibilityAddTraits(a == tema ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Datas festivas")
                    Text("A Trupe se enfeita em cada festa. Escolha uma para ver agora.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                SeletorPixel(rotulo: "Datas festivas", valor: Festa.nome(enfeites)) { fechar in
                    let l = [Festa.pelaData, Festa.nunca] + Festa.allCases.map(\.rawValue)
                    OpcoesRolando(quantas: l.count) { ForEach(l, id: \.self) { e in ItemMenu(Festa.nome(e)) { enfeites = e; fechar() } } }
                }.frame(width: 260)
            }
            Rectangle().fill(Tema.linha).frame(height: 2)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Permissões").frame(maxWidth: .infinity, alignment: .leading)
                    ForEach([ModoPermissao.perguntar, .direto], id: \.self) { p in
                        Button(p.nome) { m.pedirModoDeTodas(p) }.buttonStyle(p == m.modoPadrao ? BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor) : BotaoPixel()).fixedSize()
                            .accessibilityAddTraits(p == m.modoPadrao ? .isSelected : [])
                    }
                }
                Text("Em Aprovar direto, a Trupe só pergunta antes dos comandos mais comuns de apagar, publicar ou enviar, e pode não reconhecer todos. Conversas em Só planejar não mudam.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true)
            }
            Rectangle().fill(Tema.linha).frame(height: 2)
            Toggle(isOn: $historinhas) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Historinha ao abrir")
                    Text("Desligada, o app abre direto na animação da Trupe.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).tint(Tema.laranja)
            Rectangle().fill(Tema.linha).frame(height: 2)
            sala("Avisos", "A Trupe avisa no canto da tela quando uma conversa termina ou precisa de você, e também quando o Claude Code chama no Terminal, no VS Code ou no app do Claude.", m.avisos.ajustes.ligados, m.ligarAvisos)
            if m.avisos.ajustes.ligados { sala("Som nos avisos", "Toca só quando alguém está parado esperando você.", m.avisos.ajustes.som, m.ligarSomDosAvisos) }
            Rectangle().fill(Tema.linha).frame(height: 2)
            sala("Marketing", "Vídeos, carrosséis e posts. Desligado, some do menu e a Trupe não instala os programas dele.", m.salas.marketing, m.ligarMarketing)
            sala("Código", "Projetos, Git e terminal. Desligado, some do menu.", m.salas.codigo, m.ligarCodigo)
            Rectangle().fill(Tema.linha).frame(height: 2)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Faxina")
                    Text("O que procurar e de quanto em quanto tempo.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button("Ajustar") { fechar(); m.faxina.aba = .ajustes; m.tela = .faxina }.buttonStyle(BotaoPixel())
            }
            if m.logado != false {
                Rectangle().fill(Tema.linha).frame(height: 2)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Conversas do Claude")
                        Text("As novas chegam sozinhas quando o app abre.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Button("Puxar agora") { fechar(); Task { await m.puxarConversas(pedido: true) } }.buttonStyle(BotaoPixel())
                }
                Rectangle().fill(Tema.linha).frame(height: 2)
                HStack {
                    Text("Conta do Claude neste Mac").frame(maxWidth: .infinity, alignment: .leading)
                    Button("Sair da conta") { fechar(); m.pedirSaida() }.buttonStyle(BotaoPixel(cor: Tema.vermelho, letra: Tema.sobreCor)).disabled(m.saindo)
                }
            }
        }
    }
    /// Uma sala do menu que a pessoa pode desligar.
    private func sala(_ nome: String, _ detalhe: String, _ ligada: Bool, _ mudar: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { ligada }, set: { mudar($0) })) {
            VStack(alignment: .leading, spacing: 4) {
                Text(nome)
                Text(detalhe).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).tint(Tema.laranja)
    }
    private func fechar() { m.configuracoes = false }
}
