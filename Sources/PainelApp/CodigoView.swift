import AppKit
import PainelCore
import SwiftUI

/// A sala Código: escolher um projeto, ver e mudar os arquivos dele e usar o terminal.
struct CodigoView: View {
    @Environment(ModeloPainel.self) private var m
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    private var entrando: Bool { m.codigo.vista != m.visitas && !semMovimento }
    var body: some View {
        Group { if let e = m.codigo.aberto { SalaCodigo(espaco: e).id(e.id) } else { EscolhaProjeto() } }
            .disabled(entrando)
            .overlay { if entrando { MonitorLigando { withAnimation(.easeOut(duration: 0.25)) { m.codigo.vista = m.visitas }; m.codigo.aberto?.acabouACena() }.id(m.visitas) } }
            // Sem a cena, a entrada já conta como vista: os atalhos do teclado esperam por ela.
            .onChange(of: m.visitas, initial: true) { if semMovimento { m.codigo.vista = m.visitas } }
    }
}

// MARK: escolher o projeto

private struct EscolhaProjeto: View {
    @Environment(ModeloPainel.self) private var m
    @State private var busca = ""
    @State private var pagina = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Bichinho(fantasia: .programador, ponto: 3)
                TituloPixel("Código").frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 24).topoPixel()
            VStack(alignment: .leading, spacing: 16) {
                TextField("Pesquisar projeto", text: Binding(get: { busca }, set: { if $0 != busca { busca = $0; pagina = 0 } }), prompt: Text("Pesquisar projeto").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).padding(10).caixaPixel(Tema.painel)
                lista
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.task { await m.lerProjetosDoCodigo() }
    }

    private var encontrados: [ProjetoCodigo] {
        let t = busca.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? m.codigo.lista : m.codigo.lista.filter { $0.nome.localizedStandardContains(t) || $0.lugar(m.casa).localizedStandardContains(t) }
    }
    @ViewBuilder private var lista: some View {
        let todos = encontrados
        if todos.isEmpty {
            VStack(spacing: 18) {
                Bichinho(fantasia: .programador, ponto: 6)
                Text(!m.codigo.lidos ? "Procurando os projetos…" : m.codigo.lista.isEmpty ? "Nenhum projeto ainda. As pastas dentro de Projetos aparecem aqui." : "Nada encontrado para essa pesquisa.").foregroundStyle(Tema.apagado).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let ultimo = todos.filter { $0.id == m.codigo.ajustes.ultimo }, grupos = [ultimo, todos.filter { $0.id != m.codigo.ajustes.ultimo }]
            // As mesmas medidas da Faxina: linha de 48 e título de 51 pontos, mais 8 de espaço.
            GeometryReader { g in
                let paginas = Paginas.repartir(grupos, altura: g.size.height - 42, linha: 56, titulo: 59), n = min(pagina, paginas.count - 1)
                // A sobra se divide entre as linhas: nada de faixa vazia antes do rodapé. A última página acompanha a primeira.
                let alto = [paginas[n], paginas[n == paginas.count - 1 ? 0 : n]].map { p in let l = Double(p.joined().count); return (g.size.height - 42 - 59 * Double(p.count) - 56 * l) / l }.min() ?? 0
                VStack(spacing: 14) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(paginas[n], id: \.first?.id) { grupo in
                                if grupo[0].id == ultimo.first?.id { titulo("Continuar", "O último que você abriu.") } else { titulo("Projetos", "As pastas de Projetos e as das suas conversas.") }
                                ForEach(grupo) { linha($0, 48 + min(max(alto, 0), 36)) }
                            }
                        }.padding(2)
                    }.rolagemLimpa().frame(maxHeight: .infinity)
                    RodapePaginas(texto: todos.count == 1 ? "1 projeto" : "\(todos.count) projetos", pagina: n, paginas: paginas.count) { pagina = $0 }
                }
            }
        }
    }
    private func titulo(_ nome: String, _ explicacao: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(nome).font(Tema.corpo(13).weight(.semibold)).textCase(.uppercase)
            Text(explicacao).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
        }.padding(.top, 14).padding(.bottom, 4).frame(height: 51)
    }
    private func linha(_ p: ProjetoCodigo, _ altura: Double) -> some View {
        Button { m.abrirProjeto(p) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.nome).lineLimit(1)
                    Text(p.lugar(m.casa)).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.middle)
                }.frame(maxWidth: .infinity, alignment: .leading)
                SetaPixel().fill(Tema.laranja).frame(width: 9, height: 13).scaleEffect(x: -1)
            }.padding(.horizontal, 12).frame(height: altura).caixaPixel().contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Abrir \(p.nome)")
    }
}

extension ProjetoCodigo {
    /// O caminho como a pessoa conhece, a partir da pasta pessoal.
    func lugar(_ casa: URL) -> String { pasta.path.hasPrefix(casa.path + "/") ? "~" + pasta.path.dropFirst(casa.path.count) : pasta.path }
}

/// A lista para ir direto a outro projeto. O que está aberto neste continua como está.
struct MenuProjetosPixel: View {
    let ponto: CGPoint
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let k = m.codigo, abertos = Set(k.espacos.map(\.id))
        // Os que já têm algo aberto vêm primeiro.
        let outros = k.espacos.map(\.projeto).filter { $0.id != k.aberto?.id } + k.projetos.filter { !abertos.contains($0.id) }
        MenuPixel(ponto: ponto, nome: "projetos", fechar: fechar) {
            HStack(spacing: 10) {
                Bichinho(fantasia: .programador, ponto: 1.5, animado: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(k.aberto?.projeto.nome ?? "Código").font(Tema.corpo(12).weight(.semibold)).textCase(.uppercase).lineLimit(1)
                    Text("Trocar de projeto").font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                }
            }.padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 6)
            Divisoria().padding(.bottom, 4)
            if outros.isEmpty { Text("Nenhum outro projeto.").font(Tema.corpo(12)).foregroundStyle(Tema.apagado).padding(.horizontal, 10).frame(height: 30) }
            else {
                ScrollView { VStack(spacing: 2) { ForEach(outros) { p in ItemMenu(p.nome) { fechar(); m.abrirProjeto(p) } } } }
                    .rolagemLimpa(Tema.painel).frame(height: min(CGFloat(outros.count) * 32 - 2, 318))
            }
        }.task { await m.lerProjetosDoCodigo() }
    }
    private func fechar() { m.codigo.menu = nil }
}

// MARK: o projeto aberto

private struct SalaCodigo: View {
    let espaco: EspacoProjeto
    @Environment(ModeloPainel.self) private var m
    /// A altura enquanto a pessoa arrasta a divisória.
    @State private var arrastando: Double?
    @State private var nome = CGRect.zero

    var body: some View {
        VStack(spacing: 0) {
            topo
            if espaco.ferramentas.retrato.ferramentas.count > 1 { FaixaFerramentas(estado: espaco.ferramentas) }
            GeometryReader { g in
                VStack(spacing: 0) {
                    if espaco.ferramentas.atual == .codigo {
                        HStack(spacing: 0) {
                            ArvoreView(espaco: espaco).frame(width: min(max(g.size.width * 0.25, 220), 340))
                            Rectangle().fill(Tema.linha).frame(width: 2)
                            centro.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }.frame(maxHeight: .infinity)
                    } else { TelaFerramenta(espaco: espaco).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    if espaco.mostraTerminal {
                        divisoria(g.size.height)
                        PainelTerminal(espaco: espaco).frame(height: altura(g.size.height))
                    }
                }
            }
        }
        .background { atalhos }
        // Os arquivos também mudam por fora: pelo Claude, pelo terminal ou por outro programa.
        .task { while !Task.isCancelled { await espaco.olharDisco(); try? await Task.sleep(for: .seconds(1)) } }
        .task { while !Task.isCancelled { if NSApp.isActive || !espaco.ferramentas.lido { await espaco.ferramentas.olharProjeto() }; try? await Task.sleep(for: .seconds(15)) } }
    }

    private var topo: some View {
        HStack(spacing: 12) {
            Button { m.codigo.voltar() } label: {
                SetaPixel().fill(Tema.laranja).frame(width: 10, height: 14).padding(8).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Voltar para os projetos").accessibilityLabel("Voltar para os projetos")
            Bichinho(fantasia: .programador, humor: m.codigo.rodando.isEmpty ? .parado : .pensando, ponto: 3)
            Button { m.codigo.menu = CGPoint(x: nome.minX, y: nome.maxY + 4) } label: {
                HStack(spacing: 14) {
                    TituloPixel(espaco.projeto.nome)
                    SetaPixel().fill(Tema.laranja).frame(width: 8, height: 12).rotationEffect(.degrees(-90))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Trocar de projeto").accessibilityLabel("\(espaco.projeto.nome). Trocar de projeto")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { nome = $0 }
            Spacer(minLength: 12)
            HStack(spacing: 4) {
                BotaoIcone(icone: .lupa, nome: "Procurar no arquivo (⌘F)") { espaco.abrirProcurar() }.disabled(espaco.documento?.caixa == nil || espaco.ferramentas.atual != .codigo)
                BotaoIcone(icone: .terminal, nome: espaco.mostraTerminal ? "Esconder o terminal (⌘J)" : "Mostrar o terminal (⌘J)") { m.alternarTerminal(espaco) }
            }
            Button("Salvar") { salvar() }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(!podeSalvar).keyboardShortcut("s").fixedSize().help("Salvar (⌘S)")
        }.padding(.leading, 16).padding(.trailing, 24).topoPixel()
    }
    /// Com um conflito à mostra, quem decide é a faixa: salvar por cima apagaria o que veio de fora.
    private var podeSalvar: Bool {
        guard espaco.ferramentas.atual == .codigo, let d = espaco.documento, d.caixa != nil, !d.salvando else { return false }
        return d.conflito == .sumiu || d.sujo && d.conflito == nil
    }
    private func salvar() { if let d = espaco.documento { Task { await m.salvar(d, em: espaco) } } }

    /// Sem Esc, que é do vim, e sem Control, que é do terminal.
    private var atalhos: some View {
        AtalhosComando { letra, shift in
            switch (letra, shift) {
            case ("t", false): m.novoTerminal(em: espaco)
            case ("j", false): m.alternarTerminal(espaco)
            case ("f", false): espaco.abrirProcurar()
            case ("f", true): espaco.abrirBusca()
            default: return false
            }
            return true
        }.accessibilityHidden(true)
    }

    // MARK: a divisória do terminal

    /// Sobra sempre um pedaço para o editor e outro para o terminal, mesmo numa janela pequena.
    private func altura(_ total: Double, _ pedida: Double? = nil) -> Double { max(120, min(pedida ?? arrastando ?? m.codigo.ajustes.alturaTerminal, total - 180)) }
    private func divisoria(_ total: Double) -> some View {
        Rectangle().fill(arrastando == nil ? Tema.linha : Tema.laranja).frame(height: 2)
            .overlay {
                Arraste { arrastando = altura(total, altura(total, m.codigo.ajustes.alturaTerminal) + $0) } soltar: {
                    if let a = arrastando { m.codigo.ajustes.alturaTerminal = a; m.guardarAjustesDoCodigo() }
                    arrastando = nil
                }.frame(height: 12)
                    .accessibilityElement().accessibilityLabel("Altura do terminal").accessibilityAdjustableAction { d in
                        m.codigo.ajustes.alturaTerminal = altura(total, altura(total) + (d == .increment ? 40 : -40)); m.guardarAjustesDoCodigo()
                    }
            }.zIndex(1)
    }

    // MARK: abas e arquivo

    @ViewBuilder private var centro: some View {
        if let d = espaco.documento {
            VStack(spacing: 0) {
                FaixaAbas(abas: espaco.documentos.map { AbaFaixa(id: $0.id, nome: $0.nome, ajuda: $0.lugar, marca: $0.conflito != nil ? Tema.amarelo : $0.sujo ? Tema.laranja : nil) }, atual: d.id) { id in
                    if let x = espaco.documentos.first(where: { $0.id == id }) { espaco.mostrar(x) }
                } fechar: { id in if let x = espaco.documentos.first(where: { $0.id == id }) { m.fecharAba(x, de: espaco) } }
                sobre(d)
                if espaco.procurarAberto, d.caixa != nil { BarraProcurar(espaco: espaco) }
                if let c = d.conflito { FaixaConflito(espaco: espaco, documento: d, conflito: c) }
                switch d.conteudo {
                case .texto(let caixa): CaixaNativa(vista: caixa).id(ObjectIdentifier(caixa)).frame(maxWidth: .infinity, maxHeight: .infinity)
                case .imagem: ImagemArquivo(documento: d)
                case .cartao(let motivo): cartao(d, motivo)
                }
            }
        } else {
            VStack(spacing: 18) {
                Bichinho(fantasia: .programador, ponto: 6)
                Text("Escolha um arquivo ao lado.").foregroundStyle(Tema.apagado)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    /// Discreto: onde o arquivo está, a linguagem e se falta salvar.
    private func sobre(_ d: Documento) -> some View {
        HStack(spacing: 12) {
            Text(d.lugar).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading).help(d.lugar)
            if d.salvando { Text("Salvando…").fixedSize() } else if d.sujo { Text("Não salvo").foregroundStyle(Tema.laranja).fixedSize() }
            if d.lido?.soLeitura == true { Text("Só leitura").fixedSize().help(ErroArquivo.soLeitura.localizedDescription) }
            if d.caixa != nil { Text(d.nomeDaLinguagem).fixedSize() }
        }.font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).padding(.horizontal, 12).frame(height: 28)
    }
    private func cartao(_ d: Documento, _ motivo: String) -> some View {
        VStack(spacing: 18) {
            Bichinho(fantasia: .programador, ponto: 6)
            Text(motivo).foregroundStyle(Tema.apagado).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([d.arquivo]) }.buttonStyle(BotaoPixel())
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Teclas com ⌘ que só valem nesta sala. Direto no AppKit: com ⌘F e ⇧⌘F na mesma tela, o `keyboardShortcut` às vezes troca um pelo outro (visto nos testes).
private struct AtalhosComando: NSViewRepresentable {
    /// Recebe a letra e se o Shift está apertado. Devolve falso quando a tecla não é daqui.
    let fazer: (String, Bool) -> Bool
    final class Area: NSView {
        var fazer: (String, Bool) -> Bool = { _, _ in false }
        var ligado = true
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            let teclas = e.modifierFlags.intersection([.command, .shift, .option, .control])
            guard ligado, teclas == .command || teclas == [.command, .shift], let l = e.charactersIgnoringModifiers?.lowercased() else { return false }
            return fazer(l, teclas.contains(.shift))
        }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ v: Area, context: Context) { v.fazer = fazer; v.ligado = context.environment.isEnabled }
}

/// Uma faixa que se arrasta para cima e para baixo. Diz quanto o mouse subiu desde o começo.
private struct Arraste: NSViewRepresentable {
    let mover: (Double) -> Void, soltar: () -> Void
    final class Area: NSView {
        var mover: (Double) -> Void = { _ in }, soltar: () -> Void = {}
        private var inicio = 0.0
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeUpDown) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { inicio = e.locationInWindow.y }
        override func mouseDragged(with e: NSEvent) { mover(e.locationInWindow.y - inicio) }
        override func mouseUp(with e: NSEvent) { soltar() }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ v: Area, context: Context) { v.mover = mover; v.soltar = soltar }
}

/// O que fazer quando o disco e a tela não concordam.
private struct FaixaConflito: View {
    let espaco: EspacoProjeto, documento: Documento, conflito: Documento.Conflito
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { texto.fixedSize(); Spacer(minLength: 0); botoes }
            VStack(alignment: .leading, spacing: 10) { texto.fixedSize(horizontal: false, vertical: true); HStack(spacing: 12) { botoes } }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(12).frame(maxWidth: .infinity).caixaPixel(borda: Tema.amarelo).padding(.horizontal, 12).padding(.bottom, 8).disabled(documento.salvando)
    }
    private var texto: some View {
        let t = switch conflito {
        case .mudou: "Este arquivo mudou no disco."
        case .sumiu: "Este arquivo foi apagado da pasta."
        case .naoAbre: "Este arquivo mudou no disco e não abre mais aqui. Copie o seu texto antes de fechar."
        }
        return Text(t).foregroundStyle(Tema.amarelo)
    }
    @ViewBuilder private var botoes: some View {
        switch conflito {
        case .mudou(let atual):
            Button("Usar a do disco") { documento.adotar(atual) }.buttonStyle(BotaoPixel()).fixedSize()
            Button("Ficar com a minha") { Task { await m.salvar(documento, em: espaco, por: atual) } }.buttonStyle(BotaoPixel()).fixedSize()
        case .sumiu:
            if documento.caixa != nil, documento.lido?.soLeitura == false { Button("Salvar de novo") { Task { await m.salvar(documento, em: espaco) } }.buttonStyle(BotaoPixel()).fixedSize() }
            fechar
        case .naoAbre: fechar
        }
    }
    /// Quem clica aqui acabou de ler que o arquivo sumiu: só o que ainda não foi salvo pede outra pergunta.
    private var fechar: some View { Button("Fechar") { if documento.sujo { m.fecharAba(documento, de: espaco) } else { espaco.tirar(documento) } }.buttonStyle(BotaoPixel()).fixedSize() }
}

/// A busca dentro do arquivo aberto.
private struct BarraProcurar: View {
    @Bindable var espaco: EspacoProjeto
    @FocusState private var escrevendo: Bool
    var body: some View {
        let o = espaco.ocorrencia
        HStack(spacing: 8) {
            TextField("Procurar no arquivo", text: $espaco.procurado, prompt: Text("Procurar no arquivo").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).focused($escrevendo)
                .onSubmit { espaco.procurar(1); escrevendo = true }
                .onKeyPress(.escape) { espaco.fecharProcurar(); return .handled }
                .padding(.horizontal, 10).frame(height: 32).caixaPixel(Tema.painel, degrau: 3)
            if !espaco.procurado.isEmpty { Text(o.total == 0 ? "Nada" : "\(o.atual) de \(o.total)").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize() }
            HStack(spacing: 0) {
                seta("Anterior", -1, o.total); seta("Próxima", 1, o.total)
                Button { espaco.fecharProcurar() } label: { XisPixel().fill(Tema.apagado).frame(width: 10, height: 10).frame(width: 28, height: 32).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Fechar a busca").accessibilityLabel("Fechar a busca")
            }
        }.padding(.horizontal, 12).padding(.bottom, 8)
            .onChange(of: espaco.focoProcurar, initial: true) { escrevendo = true }
    }
    private func seta(_ nome: String, _ passo: Int, _ total: Int) -> some View {
        Button { espaco.procurar(passo) } label: { SetaPixel().fill(Tema.laranja).frame(width: 9, height: 13).scaleEffect(x: passo < 0 ? 1 : -1).frame(width: 28, height: 32).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(total == 0).opacity(total == 0 ? 0.4 : 1).help(nome).accessibilityLabel(nome)
    }
}

private struct ImagemArquivo: View {
    let documento: Documento
    @State private var imagem: CGImage?
    var body: some View {
        // Uma figura pequena aparece no tamanho dela, sem esticar.
        Color.clear.overlay { if let i = imagem { Image(decorative: i, scale: 1).resizable().scaledToFit().frame(maxWidth: Double(i.width), maxHeight: Double(i.height)) } }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement().accessibilityLabel(documento.nome).accessibilityAddTraits(.isImage)
            .task(id: documento.assinatura) { let u = documento.arquivo, i = await Task.detached { Miniatura.reduzida(u, 2000) }.value; if !Task.isCancelled { imagem = i } }
    }
}

// MARK: faixas de abas

struct AbaFaixa: Identifiable { let id: UUID, nome: String, ajuda: String; var marca: Color? }

/// Abas de arquivos ou de terminais. Dividem a largura toda; quando não cabem, setas mostram as outras.
struct FaixaAbas<Fim: View>: View {
    let abas: [AbaFaixa], atual: UUID?, escolher: (UUID) -> Void, fechar: (UUID) -> Void
    @ViewBuilder let fim: () -> Fim
    @State private var primeira = 0
    init(abas: [AbaFaixa], atual: UUID?, escolher: @escaping (UUID) -> Void, fechar: @escaping (UUID) -> Void, @ViewBuilder fim: @escaping () -> Fim = { EmptyView() }) {
        self.abas = abas; self.atual = atual; self.escolher = escolher; self.fechar = fechar; self.fim = fim
    }
    var body: some View {
        HStack(spacing: 0) {
            GeometryReader { g in
                let minimo = 140.0, todas = g.size.width >= Double(abas.count) * minimo, espaco = todas ? g.size.width : g.size.width - 64
                let cabem = max(1, min(abas.count, Int(espaco / minimo))), de = max(0, min(primeira, abas.count - cabem))
                HStack(spacing: 0) {
                    ForEach(abas[de..<min(abas.count, de + cabem)]) { aba($0).frame(maxWidth: .infinity) }
                    if !todas {
                        seta("Abas anteriores", 1, de > 0) { primeira = max(0, de - cabem) }
                        seta("Próximas abas", -1, de + cabem < abas.count) { primeira = min(abas.count - cabem, de + cabem) }
                    }
                }.frame(maxHeight: .infinity)
                    .onChange(of: "\(atual?.uuidString ?? "") \(cabem) \(abas.count)", initial: true) {
                        // A aba escolhida fica sempre à vista.
                        guard let i = abas.firstIndex(where: { $0.id == atual }) else { return }
                        primeira = min(max(primeira, i - cabem + 1), i)
                    }
            }
            fim()
        }.frame(height: 38).background(Tema.painel).overlay(alignment: .bottom) { Rectangle().fill(Tema.linha).frame(height: 2) }
    }
    private func aba(_ a: AbaFaixa) -> some View {
        let ativa = a.id == atual
        return Button { escolher(a.id) } label: {
            HStack(spacing: 8) {
                if let c = a.marca { Rectangle().fill(c).frame(width: 8, height: 8) }
                Text(a.nome).font(Tema.corpo(12)).foregroundStyle(ativa ? Tema.texto : Tema.apagado).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }.padding(.leading, 12).padding(.trailing, 30).frame(maxHeight: .infinity).fundoDeAba(ativa, linha: a.id != abas.last?.id || Fim.self != EmptyView.self).contentShape(Rectangle())
        }.buttonStyle(.plain).help(a.ajuda).accessibilityLabel(a.nome).accessibilityAddTraits(ativa ? .isSelected : []).accessibilityValue(a.marca == nil ? "" : "Não salvo")
            .overlay(alignment: .trailing) {
                Button { fechar(a.id) } label: { XisPixel().fill(Tema.apagado).frame(width: 8, height: 8).frame(width: 30, height: 36).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Fechar (⌘W)").accessibilityLabel("Fechar \(a.nome)")
            }
    }
    private func seta(_ nome: String, _ lado: Double, _ tem: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) { SetaPixel().fill(Tema.laranja).frame(width: 9, height: 13).scaleEffect(x: lado).frame(width: 32, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!tem).opacity(tem ? 1 : 0.3).help(nome).accessibilityLabel(nome)
    }
}

extension View {
    /// A aba escolhida tem o fundo da área que ela abre e, com `marca`, uma linha laranja em cima. A `linha` separa da próxima.
    func fundoDeAba(_ ativa: Bool, linha: Bool, marca: Bool = true) -> some View {
        background(ativa ? Tema.fundo : .clear)
            .overlay(alignment: .top) { if ativa, marca { Rectangle().fill(Tema.laranja).frame(height: 2) } }
            .overlay(alignment: .trailing) { if linha { Rectangle().fill(Tema.linha).frame(width: 2) } }
    }
}

// MARK: terminal

private struct PainelTerminal: View {
    let espaco: EspacoProjeto
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        VStack(spacing: 0) {
            // O número distingue dois terminais com o mesmo programa.
            FaixaAbas(abas: espaco.terminais.enumerated().map { n, t in AbaFaixa(id: t.id, nome: "\(n + 1) \(t.titulo)", ajuda: t.rodando.map { "\($0) está rodando" } ?? "Terminal \(n + 1)") }, atual: espaco.terminal) { id in
                if let t = espaco.terminais.first(where: { $0.id == id }) { espaco.mostrar(t) }
            } fechar: { id in if let t = espaco.terminais.first(where: { $0.id == id }) { m.fecharTerminal(t, de: espaco) } } fim: {
                HStack(spacing: 4) {
                    BotaoIcone(icone: .mais, nome: "Novo terminal (⌘T)") { m.novoTerminal(em: espaco) }
                    BotaoIcone(icone: .abaixar, nome: "Esconder o terminal (⌘J)") { m.alternarTerminal(espaco) }
                }.padding(.horizontal, 8)
            }
            if let t = espaco.terminalAtual {
                if t.codigo != nil {
                    HStack(spacing: 12) {
                        Text("Este terminal terminou.").foregroundStyle(Tema.amarelo).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Abrir outro") { m.fecharTerminal(t, de: espaco); m.novoTerminal(em: espaco) }.buttonStyle(BotaoPixel()).fixedSize()
                    }.padding(.horizontal, 12).padding(.top, 8)
                }
                CaixaNativa(vista: t.vista).id(t.id).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.background(Tema.fundo)
    }
}
