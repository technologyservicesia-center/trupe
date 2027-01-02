import PainelCore
import SwiftUI

/// O banco do projeto: as tabelas escritas no código e, nos arquivos SQLite e nos containers no ar, também os dados, que dá para mudar (`MexerBanco`).
struct BancoView: View {
    let espaco: EspacoProjeto, estado: EstadoFerramentas
    @Environment(ModeloPainel.self) private var m
    private var mexer: EstadoMexerBanco { espaco.mexerBanco }
    private enum Item: Identifiable {
        case tabela(TabelaBanco), arquivo(URL, String), container(URL, ContainerDocker?), dentro(URL, TabelaBanco)
        var id: String { switch self { case .tabela(let t): "t \(t.id)"; case .arquivo(let u, _), .container(let u, _): "a \(u.path)"; case .dentro(let u, let t): "d \(u.path) \(t.nome)" } }
    }
    private var itens: [Item] {
        func dentro(_ u: URL) -> [Item] { (estado.dentro[u] ?? []).map { .dentro(u, $0) } }
        return estado.bancosNoAr.flatMap { [Item.container($0.banco, $0.container)] + dentro($0.banco) } + estado.retrato.arquivosBanco.flatMap { u in [Item.arquivo(u, String(u.path.dropFirst(espaco.pasta.path.count + 1)))] + dentro(u) } + estado.retrato.tabelas.map { .tabela($0) }
    }

    var body: some View {
        let l = itens, atual = l.first { $0.id == estado.tabela } ?? l.first
        DuasPartes {
            VStack(alignment: .leading, spacing: 12) {
                if let b = estado.retrato.banco { HStack(spacing: 8) { Text("Banco").foregroundStyle(Tema.apagado); Text(b).fontWeight(.semibold) }.lineLimit(1) }
                if let f = estado.faltaNoAr { Text(f).font(Tema.corpo(11)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true) }
                if estado.retrato.maisTabelas { Text("O projeto tem mais tabelas do que cabe mostrar aqui.").font(Tema.corpo(11)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true) }
                ListaDeItens(itens: l, pesquisa: "Pesquisar tabela", vazio: "O projeto usa um banco, mas as tabelas não estão descritas no código.") { Self.texto($0) } conta: { $0 == 1 ? "1 item" : "\($0)\(estado.retrato.maisTabelas ? "+" : "") itens" } linha: { i in linha(i, i.id == atual?.id) }
            }
        } detalhe: { if let i = atual { detalhe(i) } else { AvisoSimples("As tabelas aparecem aqui quando o projeto as descreve no código.") } }
            // Voltou com uma linha escrita e não gravada: o banco dela reabre.
            .task { if let f = mexer.ficha, estado.dentro[f.banco] == nil { await estado.abrirBanco(f.banco) } }
            // Um banco em container aparece e some junto com ele.
            .task {
                while !Task.isCancelled {
                    if NSApp.isActive || estado.docker == nil { await estado.olharDocker() }
                    // O que está à mostra não troca sozinho quando outro banco entra no alto da lista.
                    if !Task.isCancelled, estado.docker != nil, estado.tabela == nil, let i = itens.first { estado.escolher(i.id) }
                    try? await Task.sleep(for: .seconds(5))
                }
            }
            .onDisappear { estado.esquecerDados(); mexer.esquecer() }
    }
    private static func texto(_ i: Item) -> String { switch i { case .tabela(let t), .dentro(_, let t): t.nome + " " + t.colunas.map(\.nome).joined(separator: " "); case .arquivo(_, let n): n; case .container(let u, let c): "\(u.lastPathComponent) \(c?.imagem ?? "")" } }
    private func linha(_ i: Item, _ escolhida: Bool) -> some View {
        let escolher = { if !escolhida { m.sairDaFicha(espaco) { estado.escolher(i.id); mexer.trocou() } } }
        return switch i {
        case .tabela(let t): LinhaDeItem(titulo: t.nome, detalhe: t.colunas.count == 1 ? "1 campo" : "\(t.colunas.count) campos", escolhida: escolhida, acao: escolher)
        case .dentro(_, let t): LinhaDeItem(titulo: t.nome, detalhe: "\(t.colunas.count == 1 ? "1 campo" : "\(t.colunas.count) campos") · com os dados", escolhida: escolhida, etiqueta: ("dados", Tema.verde), acao: escolher)
        case .arquivo(_, let n): LinhaDeItem(titulo: (n as NSString).lastPathComponent, detalhe: n, escolhida: escolhida, etiqueta: ("SQLite", Tema.laranja), corte: .middle, acao: escolher)
        case .container(let u, let c): LinhaDeItem(titulo: ResumoFerramenta.visivel(u.lastPathComponent).0, detalhe: c.map { ResumoFerramenta.visivel($0.imagem).0 } ?? "O container saiu do ar", escolhida: escolhida, etiqueta: c == nil ? ("parado", Tema.apagado) : ("no ar", Tema.verde), corte: .middle, acao: escolher)
        }
    }

    @ViewBuilder private func detalhe(_ i: Item) -> some View {
        switch i {
        case .tabela(let t):
            VStack(spacing: 12) {
                CabecalhoDetalhe(titulo: t.nome, detalhe: "Descrita em \(t.arquivo)") { AbrirNoEditor(espaco: espaco, arquivo: t.arquivo, linha: t.linha) }
                campos(t)
            }
        case .arquivo(let u, let n): aberto(u, (n as NSString).lastPathComponent, n, "Um arquivo de banco de dados. Ao abrir, os dados aparecem só na tela. Para mudar algo, a Trupe pergunta antes e guarda uma cópia do banco neste Mac.")
        case .container(let u, let c): aberto(u, ResumoFerramenta.visivel(u.lastPathComponent).0, c.map { ResumoFerramenta.visivel($0.imagem).0 } ?? "O container saiu do ar", "O banco deste projeto, num container que está no ar neste Mac. Ao abrir, os dados aparecem só na tela. Para mudar algo, a Trupe pergunta antes. Deste banco ela não guarda cópia.")
        case .dentro(let u, let t):
            let ficha = mexer.ficha.flatMap { $0.banco == u && $0.tabela == t.nome ? $0 : nil }
            VStack(spacing: 12) {
                if let ficha, mexer.aba == .linhas { cabecalho(ficha) } else {
                    CabecalhoDetalhe(titulo: t.nome, detalhe: u.lastPathComponent) {
                        if mexer.aba == .linhas, estado.dados?.chaves != nil { Button("Incluir linha") { Task { await m.abrirLinha(espaco, u, t.nome, nil) } }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize().disabled(mexer.fazendo != nil) }
                    }
                }
                abas(u, u.noContainer ? [.linhas, .consulta] : [.linhas, .consulta, .copias])
                switch mexer.aba {
                case .linhas: if let ficha { FormularioDaLinha(ficha: ficha, mexer: mexer) } else { linhas(u, t) }
                case .consulta: ConsultaDoBanco(espaco: espaco, banco: u, ajuda: "Escreva uma consulta em SQL. O que ela trouxer aparece aqui, e o que for mudar é perguntado antes.")
                case .copias: CopiasDoBanco(espaco: espaco, banco: u)
                }
            }.task(id: "\(i.id) \(mexer.pagina) \(mexer.vez)") {
                await estado.lerDados(u, t.nome, mexer.pagina)
                // A última linha da última página saiu: volta uma.
                if !Task.isCancelled, let d = estado.dados, d.linhas.isEmpty, d.total > 0, mexer.pagina > 0 { mexer.pagina = (d.total - 1) / ConsultaSQLite.porPagina }
            }
        }
    }
    /// Um banco inteiro, antes e depois de aberto.
    private func aberto(_ u: URL, _ titulo: String, _ detalhe: String, _ convite: String) -> some View {
        VStack(spacing: 12) {
            CabecalhoDetalhe(titulo: titulo, detalhe: detalhe) { if estado.dentro[u] != nil { Button("Fechar") { m.sairDaFicha(espaco) { estado.fecharBanco(u); mexer.fechou(u) } }.buttonStyle(BotaoPixel()).fixedSize().disabled(mexer.fazendo != nil) } }
            if let l = estado.dentro[u] {
                abas(u, u.noContainer ? [.consulta] : [.consulta, .copias])
                if mexer.aba == .copias { CopiasDoBanco(espaco: espaco, banco: u) }
                else { ConsultaDoBanco(espaco: espaco, banco: u, ajuda: l.isEmpty ? "Este banco ainda não tem nenhuma tabela. Escreva uma consulta em SQL para criar a primeira." : "\(l.count == 1 ? "A tabela dele está" : "As \(l.count) tabelas dele estão") na lista ao lado. Aqui você escreve uma consulta em SQL: o que ela trouxer aparece neste lugar, e o que for mudar é perguntado antes.") }
            } else {
                VStack(spacing: 18) {
                    Bichinho(fantasia: .programador, ponto: 6)
                    Text(estado.recadoBanco ?? convite).foregroundStyle(Tema.apagado).multilineTextAlignment(.center).frame(maxWidth: 420)
                    Button("Abrir o banco") { Task { await estado.abrirBanco(u) } }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
    private func cabecalho(_ f: EstadoMexerBanco.Ficha) -> some View {
        CabecalhoDetalhe(titulo: f.chave.map { "Linha \(f.banco.noContainer ? ResumoFerramenta.visivel(BancoContainer.naTela($0)).0 : $0)" } ?? "Linha nova", detalhe: "\(f.tabela) · \(f.banco.lastPathComponent)") {
            HStack(spacing: 6) {
                BotaoIcone(icone: .voltar, nome: "Voltar para as linhas") { m.sairDaFicha(espaco) }
                if f.chave != nil { BotaoIcone(icone: .lixeira, nome: "Excluir esta linha") { m.excluirFicha(espaco) } }
                Button(f.chave == nil ? "Incluir" : "Gravar") { m.gravarFicha(espaco) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).keyboardShortcut(.return, modifiers: .command).disabled(!mexer.podeGravar).help("⌘Return")
            }.fixedSize().disabled(mexer.fazendo != nil)
        }
    }
    @ViewBuilder private func linhas(_ u: URL, _ t: TabelaBanco) -> some View {
        if let r = estado.recadoBanco { AvisoSimples(r) } else if let d = estado.dados {
            if d.chaves == nil { Text("\(u.noContainer ? "Esta tabela não tem uma chave que aponte cada linha" : "Esta tabela não tem número interno nas linhas"): aqui é só para ver. Para mudar, use a aba Consulta.").font(Tema.corpo(12)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
            TabelaDeDados(dados: d, pagina: mexer.pagina, vazia: d.chaves == nil ? "Nenhuma linha nesta tabela." : "Nenhuma linha nesta tabela. Use “Incluir linha” para criar a primeira.", abrir: d.chaves.map { c in { n in Task { await m.abrirLinha(espaco, u, t.nome, c[n]) } } }) { mexer.pagina = $0 }
        } else { Demora("Lendo…") }
    }
    /// As partes de um banco aberto e, embaixo, o que está sendo feito ou o que deu errado.
    private func abas(_ u: URL, _ quais: [EstadoMexerBanco.Aba]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(quais, id: \.self) { a in
                    // No arquivo não há linhas: vale a consulta.
                    let ativa = mexer.aba == a || a == .consulta && !quais.contains(mexer.aba)
                    Button { if !ativa { mexer.aba = a; mexer.recado = nil } } label: {
                        Text(a.rawValue).font(Tema.corpo(12).weight(.semibold)).foregroundStyle(ativa ? Tema.sobreCor : Tema.apagado).padding(.horizontal, 12).padding(.vertical, 6)
                            .background(FormaPixel(degrau: 3).fill(ativa ? Tema.laranja : Tema.painel)).overlay(FormaPixel(degrau: 3).stroke(ativa ? Tema.laranja : Tema.linha, lineWidth: 2)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(ativa ? .isSelected : [])
                }
                Spacer(minLength: 0)
                if let f = mexer.fazendo ?? (mexer.abrindo ? "Abrindo…" : nil) { Text(f).font(Tema.corpo(12)).foregroundStyle(Tema.laranja).lineLimit(1) }
            }
            if let r = mexer.recado {
                HStack(spacing: 12) {
                    Text(r.texto).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    if r.reler { Button("Ler de novo") { Task { await m.relerFicha(espaco) } }.buttonStyle(BotaoPixel()).fixedSize().help("Traz a linha como está agora no banco. O que você escreveu continua.") }
                    else { Button("Entendi") { mexer.recado = nil }.buttonStyle(BotaoPixel()).fixedSize() }
                }.padding(10).caixaPixel(borda: r.certo ? Tema.verde : Tema.amarelo)
            }
        }
    }
    private func campos(_ t: TabelaBanco) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(t.colunas.enumerated()), id: \.offset) { n, c in
                    HStack(spacing: 12) {
                        Text(c.nome).fontWeight(.semibold).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                        Text(c.tipo).foregroundStyle(Tema.laranja).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                        Text(c.detalhe ?? "").font(Tema.corpo(12)).foregroundStyle(Tema.apagado).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).help(c.detalhe ?? "")
                    }.padding(.horizontal, 14).frame(height: 36).background(n % 2 == 0 ? Color.clear : Tema.elevado.opacity(0.5)).textSelection(.enabled)
                }
            }.padding(.vertical, 6)
        }.rolagemLimpa(Tema.fundo).frame(maxWidth: .infinity, maxHeight: .infinity).caixaPixel(Tema.fundo)
    }
}

/// As linhas de uma tabela, 50 por vez, rolando para os dois lados.
struct TabelaDeDados: View {
    let dados: PaginaBanco, pagina: Int
    var vazia = "Nenhuma linha nesta tabela."
    /// No lugar da contagem.
    var conta: String?
    /// O clique numa linha. Sem ele, dá para selecionar o texto dos campos.
    var abrir: ((Int) -> Void)?
    let ir: (Int) -> Void
    @State private var emCima: Int?
    var body: some View {
        VStack(spacing: 10) {
            if dados.linhas.isEmpty { Text(vazia).foregroundStyle(Tema.apagado).multilineTextAlignment(.center).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).caixaPixel(Tema.fundo) }
            else {
                GeometryReader { g in
                    let larguras = dados.colunas.indices.map { c in min(max(Double(max(dados.colunas[c].count, dados.linhas.map { c < $0.count ? min($0[c]?.count ?? 5, 60) : 0 }.max() ?? 0)) * 7.6 + 28, 90), 320) }
                    // Sobrou lugar: a última coluna vai até a borda.
                    let falta = max(g.size.width - 4 - larguras.reduce(0, +), 0)
                    ScrollView([.horizontal, .vertical]) {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                            Section {
                                ForEach(Array(dados.linhas.enumerated()), id: \.offset) { n, l in
                                    let fundo = emCima == n ? Tema.elevado : n % 2 == 0 ? Color.clear : Tema.elevado.opacity(0.5)
                                    if let abrir { Button { abrir(n) } label: { linha(l, larguras, falta).background(fundo).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { if $0 { emCima = n } else if emCima == n { emCima = nil } }.accessibilityHint("Abre a linha para mudar ou excluir") }
                                    else { linha(l, larguras, falta).textSelection(.enabled).background(fundo) }
                                }
                            } header: { linha(dados.colunas, larguras, falta).fontWeight(.semibold).foregroundStyle(Tema.laranja).background(Tema.painel) }
                        }
                    }.scrollIndicators(.never).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.padding(2).caixaPixel(Tema.fundo)
            }
            let paginas = max((dados.total + 49) / 50, 1)
            RodapePaginas(texto: conta ?? (dados.total == 1 ? "1 linha" : "\(dados.total.formatted(.number.locale(Locale(identifier: "pt_BR")))) linhas"), pagina: min(pagina, paginas - 1), paginas: paginas, ir: ir)
        }
    }
    private func linha(_ l: [String?], _ larguras: [Double], _ falta: Double) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(l.prefix(larguras.count).enumerated()), id: \.offset) { c, v in
                Text(v.map { ResumoFerramenta.visivel($0.replacingOccurrences(of: "\n", with: " ")).0 } ?? "vazio").foregroundStyle(v == nil ? AnyShapeStyle(Tema.apagado) : AnyShapeStyle(.foreground)).lineLimit(1).padding(.horizontal, 12)
                    .frame(width: larguras[c] + (c == l.count - 1 ? falta : 0), height: 32, alignment: .leading).help(v ?? "Campo vazio")
            }
        }.font(Tema.corpo(12))
    }
}
