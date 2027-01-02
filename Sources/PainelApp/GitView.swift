import PainelCore
import SwiftUI

/// O Git do projeto: o que mudou, as versões gravadas e o que há no GitHub.
struct GitView: View {
    let espaco: EspacoProjeto
    @Bindable var estado: EstadoFerramentas
    @Environment(ModeloPainel.self) private var m
    @State private var ramoNovo: String?
    @FocusState private var nomeando: Bool
    private var mais: EstadoGitMais { espaco.gitMais }

    var body: some View {
        VStack(spacing: 0) {
            if let g = estado.git {
                barra(g)
                if let r = estado.recadoGit { recado(r) }
                if ramoNovo != nil { novoRamo }
                HStack(spacing: 10) {
                    aba("O que mudou", .mudancas)
                    aba("Versões", .versoes)
                    if !mais.guardados.isEmpty { aba("Guardados", nil) }
                    if g.remoto?.noGitHub == true { aba("GitHub", .github) }
                    Spacer(minLength: 0)
                    acaoDaAba(g)
                }.frame(height: 32).padding(.horizontal, 14).padding(.top, 12)
                if mais.vendoGuardados { GuardadosView(espaco: espaco) } else {
                    switch estado.abaGit {
                    case .mudancas: mudancas(g)
                    case .versoes: versoes(g)
                    case .github: github(g)
                    }
                }
            } else { AvisoSimples(estado.recadoGit ?? "Lendo o Git deste projeto…") }
        }
        .task { while !Task.isCancelled { if NSApp.isActive || estado.git == nil { await estado.olharGit(); await mais.olhar() }; try? await Task.sleep(for: .seconds(5)) } }
        // A mudança escolhida também muda por fora: o Claude pode estar escrevendo no arquivo.
        .onChange(of: estado.abaGit) { mais.vendoGuardados = false }
        .task(id: "\(estado.abaGit) \(estado.mudanca ?? "") \(estado.versao ?? "")") {
            // A primeira é sempre: trocar de item com o app atrás deixaria na tela o que era do outro.
            await estado.lerDiferenca()
            while estado.abaGit == .mudancas {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                if NSApp.isActive || estado.diferencas == nil { await estado.lerDiferenca() }
            }
        }
    }

    // MARK: o alto

    private func barra(_ g: RetratoGit) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                BotaoRamo(espaco: espaco, git: g)
                if let r = g.remoto {
                    Button { if let u = r.pagina { m.link = u } } label: { Text(r.noGitHub ? "github.com/\(r.projeto)" : "\(r.site)/\(r.projeto)").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).underline(r.noGitHub).lineLimit(1).truncationMode(.middle) }
                        .buttonStyle(.plain).disabled(!r.noGitHub).help(r.noGitHub ? "Abrir no GitHub" : "")
                } else { Text("Só neste Mac, sem GitHub").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let f = estado.fazendo { Text(f).foregroundStyle(Tema.laranja).fixedSize() }
            Group {
                Button("Novo ramo") { ramoNovo = ramoNovo == nil ? "" : nil }.help("Um ramo separa o seu trabalho do principal (branch)")
                if g.remoto != nil {
                    if let n = g.paraTrazer, n > 0 { Button("Trazer \(n)") { trazer(g, n) }.help("Traz para este Mac as versões que estão no site (pull)") }
                    else { Button("Buscar") { Task { await estado.fazerNoGit("Buscando…") { try await $0.buscar() } } }.help("Olha se há versões novas no site, sem mudar nada aqui (fetch)") }
                    Button(g.paraEnviar.map { $0 > 0 ? "Enviar \($0)" : "Enviar" } ?? "Enviar") { enviar(g) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
                        .disabled(g.ramo == nil || estado.noPrincipal || g.versoes.isEmpty || g.paraEnviar == 0).help(estado.noPrincipal ? "O ramo principal não é enviado por aqui. Crie um ramo." : "Manda para o site as versões gravadas neste ramo (push)")
                }
            }.buttonStyle(BotaoPixel()).fixedSize().disabled(estado.fazendo != nil)
        }.padding(.horizontal, 14).padding(.vertical, 10).overlay(alignment: .bottom) { Rectangle().fill(Tema.linha).frame(height: 2) }
    }
    private func recado(_ t: String) -> some View {
        HStack(spacing: 12) {
            Text(t).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            Button("Entendi") { estado.recadoGit = nil }.buttonStyle(BotaoPixel()).fixedSize()
        }.padding(12).caixaPixel(borda: Tema.amarelo).padding(.horizontal, 14).padding(.top, 12)
    }
    private var novoRamo: some View {
        HStack(spacing: 10) {
            TextField("Nome do ramo", text: Binding(get: { ramoNovo ?? "" }, set: { ramoNovo = $0 }), prompt: Text("Nome do ramo, por exemplo ajuste-do-menu").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).focused($nomeando).onSubmit(criar).padding(9).caixaPixel(Tema.painel, borda: Tema.laranja)
            Button("Criar", action: criar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(nome.isEmpty).fixedSize()
            Button("Cancelar") { ramoNovo = nil }.buttonStyle(BotaoPixel()).fixedSize()
        }.padding(.horizontal, 14).padding(.top, 12).task { try? await Task.sleep(for: .milliseconds(50)); nomeando = true }
    }
    /// "Ajuste do menu" vira "Ajuste-do-menu": o Git não aceita espaços.
    private var nome: String { (ramoNovo ?? "").split(whereSeparator: \.isWhitespace).joined(separator: "-") }
    private func criar() { let n = nome; guard !n.isEmpty else { return }; Task { if await estado.fazerNoGit("Criando…", { try await $0.criarRamo(n) }) { ramoNovo = nil } } }
    private func enviar(_ g: RetratoGit) {
        guard let ramo = g.ramo, let r = g.remoto else { return }
        m.pergunta = Pergunta(titulo: "Enviar para o site?", texto: "As versões gravadas neste ramo vão para \(r.noGitHub ? "o GitHub" : Pergunta.citar(r.site)) e quem tem acesso ao projeto passa a ver.", fantasia: .programador, destinos: [(ResumoFerramenta.visivel(ramo).0, r.projeto)], acao: "Enviar") { [estado] in
            Task { await estado.fazerNoGit("Enviando…") { try await $0.enviar(ramo, para: r) } }
        }
    }
    private func trazer(_ g: RetratoGit, _ n: Int) {
        guard let ramo = g.ramo, let r = g.remoto else { return }
        m.pergunta = Pergunta(titulo: "Trazer do site?", texto: "\(n == 1 ? "Uma versão que está" : "\(n) versões que estão") no site \(n == 1 ? "vem" : "vêm") para este Mac, e os arquivos do projeto mudam junto. O que você mudou aqui não é apagado: se bater de frente, nada é trazido.", fantasia: .programador, acao: "Trazer") { [estado] in
            Task { await estado.fazerNoGit("Trazendo…") { try await $0.trazer(ramo, de: r) } }
        }
    }
    /// Uma ação por aba, sempre no mesmo canto.
    @ViewBuilder private func acaoDaAba(_ g: RetratoGit) -> some View {
        Group {
            if mais.vendoGuardados { EmptyView() } else {
                switch estado.abaGit {
                case .mudancas: Button("Guardar de lado") { m.guardarDeLado(em: espaco) }.disabled(!g.mudancas.contains { !$0.outroProjeto } || g.versoes.isEmpty).help("Tira da pasta o que não foi gravado, para trazer de volta depois (stash)")
                case .versoes: Button("Desfazer a última") { m.desfazerUltima(em: espaco) }.disabled(g.ramo == nil || estado.noPrincipal || g.versoes.isEmpty || g.paraEnviar == 0)
                    .help(estado.noPrincipal ? "No ramo principal, nada é desfeito por aqui." : g.paraEnviar == 0 ? "A última versão já está no site." : "Tira a última versão do ramo sem mexer nos arquivos (reset)")
                case .github: if !mais.pedindo { Button("Criar pull request") { mais.abrirPedido(g) }.disabled(g.ramo == nil || estado.noPrincipal || estado.pedidos == nil).help(estado.noPrincipal ? "O pull request sai de um ramo de trabalho, e não do principal." : "Pede que alguém confira este ramo antes de ele entrar no principal") }
                }
            }
        }.buttonStyle(BotaoPixel()).fixedSize().disabled(estado.fazendo != nil)
    }
    /// Sem `a`, é a dos guardados.
    private func aba(_ t: String, _ a: EstadoFerramentas.AbaGit?) -> some View {
        let ativa = a == nil ? mais.vendoGuardados : estado.abaGit == a && !mais.vendoGuardados
        return Button { if let a { estado.abaGit = a }; mais.vendoGuardados = a == nil } label: {
            Text(t).font(Tema.corpo(12).weight(.semibold)).foregroundStyle(ativa ? Tema.sobreCor : Tema.apagado).padding(.horizontal, 12).padding(.vertical, 6)
                .background(FormaPixel(degrau: 3).fill(ativa ? Tema.laranja : Tema.painel)).overlay(FormaPixel(degrau: 3).stroke(ativa ? Tema.laranja : Tema.linha, lineWidth: 2)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(t).accessibilityAddTraits(ativa ? .isSelected : [])
    }

    // MARK: o que mudou

    private func mudancas(_ g: RetratoGit) -> some View {
        let atual = g.mudancas.first { $0.caminho == estado.mudanca }
        return DuasPartes {
            VStack(spacing: 12) {
                ListaDeItens(itens: g.mudancas, pesquisa: "Pesquisar arquivo", vazio: "Nada mudou desde a última versão gravada.") { $0.caminho } conta: { _ in "\(estado.marcadas.count) de \(g.mudancas.count)" } linha: { c in
                    let pasta = (c.caminho as NSString).deletingLastPathComponent, (t, cor) = c.caminho.hasSuffix("/") ? ("outro projeto", Tema.apagado) : Self.estado(c.estado)
                    LinhaDeItem(titulo: (c.caminho as NSString).lastPathComponent, detalhe: c.antes.map { "antes: \($0)" } ?? (pasta.isEmpty ? "na pasta do projeto" : pasta), escolhida: c == atual, etiqueta: (t, cor), corte: .middle) { estado.mudanca = c.caminho } antes: {
                        Button { estado.marcar(c, !estado.marcada(c)) } label: { CaixaMarca(marcada: estado.marcada(c)).padding(4).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(!estado.podeMarcar(c))
                            .help("Entra na próxima versão").accessibilityLabel("\(c.caminho) entra na próxima versão").accessibilityAddTraits(estado.marcada(c) ? .isSelected : [])
                    }
                }
                if !g.mudancas.isEmpty { gravar }
            }
        } detalhe: {
            if let c = atual { VStack(spacing: 12) { cabecalho(c); diferencas } }
            else { AvisoSimples(g.mudancas.isEmpty ? "Tudo o que está na pasta já está gravado." : "Escolha um arquivo para ver o que mudou nele.") }
        }.onChange(of: g.mudancas.map(\.caminho), initial: true) { _, l in if !l.contains(estado.mudanca ?? "") { estado.mudanca = l.first } }
    }
    private func cabecalho(_ c: MudancaGit) -> some View {
        CabecalhoDetalhe(titulo: (c.caminho as NSString).lastPathComponent, detalhe: c.caminho) {
            if estado.podeMarcar(c) { Button(c.estado == .apagado ? "Recuperar" : "Descartar") { m.descartar(c, em: espaco) }.buttonStyle(BotaoPixel()).fixedSize().disabled(estado.fazendo != nil).help(c.estado == .apagado ? "Traz o arquivo da última versão gravada" : "Volta à última versão gravada; o de agora vai para a Lixeira") }
            if c.estado != .apagado { AbrirNoEditor(espaco: espaco, arquivo: c.caminho, linha: estado.diferencas?.first?.linhas.first { $0.sinal == .entrou }?.depois ?? 1) }
        }
    }
    @ViewBuilder private var gravar: some View {
        if estado.noPrincipal {
            Text("Você está no ramo principal (\(estado.git?.ramo ?? "")). Para gravar, crie um ramo no botão acima: assim o principal só muda quando você quiser.").font(Tema.corpo(12)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true).padding(10).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(borda: Tema.amarelo, degrau: 3)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                TextField("O que você mudou", text: $estado.mensagem, prompt: Text("O que você mudou, em poucas palavras").foregroundStyle(Tema.apagado), axis: .vertical).textFieldStyle(.plain).lineLimit(1...3).padding(9).caixaPixel(Tema.painel)
                if !espaco.documentos.allSatisfy({ !$0.sujo }) { Text("O que ainda não foi salvo no editor não entra na versão.").font(Tema.corpo(11)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true) }
                Button { pedirParaGravar() } label: { Text("Gravar versão").frame(maxWidth: .infinity) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).help("Guarda os arquivos marcados como uma versão neste Mac (commit)")
                    .disabled(estado.fazendo != nil || estado.marcadas.isEmpty || estado.mensagem.allSatisfy(\.isWhitespace))
            }
        }
    }
    private func pedirParaGravar() {
        let senhas = estado.marcadas.filter { estado.sensiveis.contains($0.caminho) }
        guard !senhas.isEmpty else { Task { await estado.gravarVersao() }; return }
        m.pergunta = Pergunta(titulo: "Gravar com senhas dentro?", texto: "\(senhas.count == 1 ? "Este arquivo costuma" : "Estes arquivos costumam") guardar senhas. Depois de gravadas numa versão e enviadas, elas ficam na história do projeto mesmo que o arquivo saia.\(senhas.count > 4 ? " Além dos quatro abaixo, há mais \(senhas.count - 4)." : "")", fantasia: .programador, destinos: senhas.prefix(4).map { ($0.caminho, "Entra") }, acao: "Gravar assim mesmo", perigo: true) { [estado] in Task { await estado.gravarVersao() } }
    }
    @ViewBuilder private var diferencas: some View {
        if let l = estado.diferencas { DiferencasGit(lista: l) } else { Demora("Comparando…") }
    }
    static func estado(_ e: MudancaGit.Estado) -> (String, Color) {
        switch e { case .novo: ("novo", Tema.verde); case .mudou: ("mudou", Tema.amarelo); case .apagado: ("apagado", Tema.vermelho); case .renomeado: ("mudou de nome", Tema.amarelo); case .conflito: ("conflito", Tema.vermelho) }
    }

    // MARK: versões

    private func versoes(_ g: RetratoGit) -> some View {
        let atual = g.versoes.first { $0.id == estado.versao }
        return DuasPartes {
            VStack(alignment: .leading, spacing: 12) {
                if g.cortado { Text("Este projeto veio sem o histórico inteiro: faltam aqui versões mais antigas.").font(Tema.corpo(11)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true) }
                ListaDeItens(itens: g.versoes, pesquisa: "Pesquisar versão", vazio: "Nenhuma versão gravada ainda.") { "\($0.assunto) \($0.autor) \($0.id)" } conta: { $0 == 1 ? "1 versão" : "\($0) versões" } linha: { v in
                    LinhaDeItem(titulo: v.assunto, detalhe: "\(v.autor) · \(Self.quando(v.data))", escolhida: v == atual, etiqueta: (v.curto, Tema.apagado)) { estado.versao = v.id }
                }
            }
        } detalhe: {
            if let v = atual { VStack(spacing: 12) { CabecalhoDetalhe(titulo: v.assunto, detalhe: "\(v.autor) · \(v.data.formatted(.dateTime.day().month().year().hour().minute().locale(Locale(identifier: "pt_BR")))) · \(v.curto)") {}; diferencas } }
            else { AvisoSimples("Escolha uma versão para ver o que mudou nela.") }
        }.onChange(of: g.versoes.first?.id, initial: true) { if !g.versoes.contains(where: { $0.id == estado.versao }) { estado.versao = g.versoes.first?.id } }
    }
    static func quando(_ d: Date) -> String {
        if abs(d.timeIntervalSinceNow) < 60 { return "agora" }
        let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "pt_BR"); return f.localizedString(for: d, relativeTo: Date())
    }

    // MARK: GitHub

    private func github(_ g: RetratoGit) -> some View {
        let todos = (estado.pedidos ?? []) + (estado.execucoes ?? []), atual = todos.first { $0.id == estado.itemGitHub } ?? todos.first, abertos = Set((estado.pedidos ?? []).map(\.id))
        return Group {
            if let r = estado.recadoGitHub, todos.isEmpty { AvisoSimples(r) }
            else if estado.pedidos == nil { AvisoSimples("Perguntando ao GitHub…") }
            else {
                DuasPartes {
                    ListaDeItens(itens: todos, pesquisa: "Pesquisar no GitHub", vazio: "Nenhum pull request aberto e nenhuma verificação automática neste projeto.") { "\($0.titulo) \($0.detalhe)" } conta: { $0 == 1 ? "1 item" : "\($0) itens" } linha: { i in
                        LinhaDeItem(titulo: i.titulo, detalhe: (abertos.contains(i.id) ? "Pull request · " : "Verificação · ") + i.detalhe, escolhida: i.id == atual?.id && !mais.pedindo, etiqueta: Self.estado(i.estado)) { estado.itemGitHub = i.id; mais.pedindo = false }
                    }
                } detalhe: {
                    if mais.pedindo { FormularioPedido(espaco: espaco, git: g) }
                    else if let i = atual {
                        VStack(alignment: .leading, spacing: 14) {
                            CabecalhoDetalhe(titulo: i.titulo, detalhe: abertos.contains(i.id) ? "Pull request aberto" : "Verificação automática (Actions)") { Button("Abrir no GitHub") { m.link = i.pagina }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize() }
                            VStack(alignment: .leading, spacing: 10) {
                                campo("Situação", Self.estado(i.estado).0, Self.estado(i.estado).1); campo("Detalhe", i.detalhe)
                                if let d = i.data { campo("Quando", Self.quando(d)) }
                            }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).caixaPixel(Tema.fundo)
                        }
                    } else { AvisoSimples("O que estiver em andamento no GitHub aparece aqui.") }
                }
            }
        }.task(id: g.remoto?.projeto) { while !Task.isCancelled { if NSApp.isActive || estado.pedidos == nil { await estado.lerGitHub() }; try? await Task.sleep(for: .seconds(60)) } }
    }
    private func campo(_ n: String, _ v: String, _ cor: Color = Tema.texto) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) { Text(n).foregroundStyle(Tema.apagado).frame(width: 90, alignment: .leading); Text(v).foregroundStyle(cor).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
    }
    static func estado(_ e: ItemGitHub.Estado) -> (String, Color) { switch e { case .passou: ("passou", Tema.verde); case .falhou: ("falhou", Tema.vermelho); case .rodando: ("rodando", Tema.amarelo); case .parado: ("parado", Tema.apagado) } }
}
