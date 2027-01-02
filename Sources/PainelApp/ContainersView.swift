import AppKit
import PainelCore
import SwiftUI

/// Os containers do projeto: o que está escrito no Compose e o que o Docker deste Mac tem.
struct ContainersView: View {
    let espaco: EspacoProjeto, estado: EstadoFerramentas
    @Environment(ModeloPainel.self) private var m
    /// De qual container são os registros à mostra.
    @State private var dono: String?
    @State private var portasAbertas = false
    private var projeto: EstadoProjetoDocker { espaco.projetoDocker }
    /// Um serviço do projeto, com o container dele quando existe, ou um container de outro lugar.
    private struct Item: Identifiable { let id: String, servico: ServicoCompose?, container: ContainerDocker?; var daqui = false }

    var body: some View {
        let l = itens, atual = l.first { $0.id == estado.item } ?? l.first, ligado = atual?.container.map { $0.estado != .parado } ?? false
        VStack(spacing: 0) {
            if let a = arquivo { barra(a) }
            faixa
            DuasPartes {
                ListaDeItens(itens: l, pesquisa: "Pesquisar container", vazio: "Este projeto não tem nenhum serviço escrito para o Docker.") { "\($0.servico?.nome ?? "") \($0.container?.nome ?? "") \($0.servico?.imagem ?? $0.container?.imagem ?? "")" } conta: { $0 == 1 ? "1 container" : "\($0) containers" } linha: { i in
                    LinhaDeItem(titulo: i.servico?.nome ?? i.container?.nome ?? "", detalhe: i.servico == nil ? Self.dono(i) : i.servico?.imagem ?? "Montado pelo próprio projeto", escolhida: i.id == atual?.id, etiqueta: Self.situacao(i.container?.estado, estado.docker)) { estado.item = i.id }
                }
            } detalhe: { if let i = atual { detalhe(i) } else { AvisoSimples("Os containers do projeto aparecem aqui.") } }
        }
        .task { while !Task.isCancelled { if NSApp.isActive || estado.docker == nil { await estado.olharDocker() }; try? await Task.sleep(for: .seconds(5)) } }
        .task(id: "\(atual?.container?.id ?? "") \(projeto.aoVivo && ligado)") {
            let id = atual?.container?.id
            // Ligar o "Ao vivo" não apaga o que já está na tela.
            if dono != id { dono = id; estado.esquecerRegistros() }
            while !Task.isCancelled { if projeto.emUso() || estado.registros == nil { await estado.lerRegistros(id) }; try? await Task.sleep(for: .seconds(projeto.aoVivo && ligado ? 1 : 5)) }
        }
        .onChange(of: projeto.subindo, initial: true) { _, subindo in
            guard !subindo, let t = projeto.subida else { return }
            projeto.terminouDeSubir(aVista: espaco.terminais.contains { $0.id == t.id }); Task { await estado.olharDocker() }
        }
        .onDisappear { estado.esquecerRegistros(); dono = nil }
    }

    private static func dono(_ i: Item) -> String { i.daqui ? "Deste projeto" : "De outro projeto neste Mac" }
    private var itens: [Item] {
        var todos: [ContainerDocker] = []; if case .ligado(let l)? = estado.docker { todos = l }
        let pasta = espaco.pasta.standardizedFileURL.path
        // O mesmo nome de serviço existe em vários projetos: vale o que nasceu nesta pasta.
        let daqui = todos.filter { c in c.pasta.map { $0 == pasta || $0.hasPrefix(pasta + "/") } ?? false }
        let lugares = Set(arquivos.map(projeto.lugar))
        // Com dois arquivos no projeto, cada um tem os seus. O que nasceu numa pasta sem nenhum deles vale para qualquer um.
        let servicos = estado.retrato.servicos.map { s in let l = projeto.lugar(s.arquivo); return Item(id: s.id, servico: s, container: daqui.first { $0.servico == s.nome && $0.pasta == l } ?? daqui.first { $0.servico == s.nome && !lugares.contains($0.pasta ?? "") }) }, usados = Set(servicos.compactMap { $0.container?.id })
        // Uma segunda cópia de um serviço, ou um que já saiu do Compose, continua sendo deste projeto.
        return servicos + daqui.filter { !usados.contains($0.id) }.map { Item(id: $0.id, servico: nil, container: $0, daqui: true) }
            + todos.filter { c in !daqui.contains { $0.id == c.id } }.map { Item(id: $0.id, servico: nil, container: $0) }
    }

    // MARK: o projeto inteiro

    /// Os arquivos do Compose com serviços, na ordem em que foram achados.
    private var arquivos: [String] { estado.retrato.servicos.reduce(into: []) { if !$0.contains($1.arquivo) { $0.append($1.arquivo) } } }
    private var arquivo: String? { let l = arquivos; return l.first { $0 == projeto.arquivo } ?? EstadoProjetoDocker.principal(l) }
    private func barra(_ a: String) -> some View {
        let s = projeto.situacao(a, estado.docker), servicos = estado.retrato.servicos.filter { $0.arquivo == a }, noAr = Set(s.noAr.compactMap(\.servico)).intersection(servicos.map(\.nome)).count
        let ligado = if case .ligado? = estado.docker { true } else { false }, tudo = !servicos.isEmpty && noAr == servicos.count, livre = ligado && !projeto.ocupado && estado.ocupado == nil
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                if arquivos.count > 1 {
                    SeletorPixel(rotulo: "Arquivo do Docker", valor: a) { fechar in OpcoesRolando(quantas: arquivos.count) { ForEach(arquivos, id: \.self) { x in ItemMenu(ResumoFerramenta.visivel(x).0, marcado: x == a) { projeto.arquivo = x; fechar() } } } }.frame(maxWidth: 300)
                } else { Text(ResumoFerramenta.visivel(a).0).fontWeight(.semibold).lineLimit(1).truncationMode(.middle).help(a) }
                Text(projeto.fazendo ?? (projeto.subindo ? "Subindo… veja no terminal" : !ligado ? "\(servicos.count) \(servicos.count == 1 ? "serviço" : "serviços")" : noAr == 0 ? "Nada no ar" : "\(noAr) de \(servicos.count) no ar"))
                    .font(Tema.corpo(11)).foregroundStyle(projeto.ocupado ? Tema.laranja : Tema.apagado).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Group {
                Button("Construir de novo") { subir(a, true) }.buttonStyle(BotaoPixel()).disabled(!livre).help("Monta de novo as imagens do projeto e sobe (up --build)")
                Button("Derrubar") { m.pedirParaDerrubar(a, em: espaco) }.buttonStyle(BotaoPixel()).disabled(!livre || s.nomes.isEmpty).help("Para tudo e tira os containers do Docker (down)")
                Button("Parar tudo") { m.pedirParaPararTudo(a, em: espaco) }.buttonStyle(tudo ? BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor) : BotaoPixel()).disabled(!livre || s.noAr.isEmpty || s.nomes.isEmpty).help("Desliga os containers deste projeto, sem apagar nada (stop)")
                Button("Subir") { subir(a, false) }.buttonStyle(tudo ? BotaoPixel() : BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(!livre).help("Liga todos os serviços do projeto (up)")
            }.fixedSize()
        }.padding(.horizontal, 14).padding(.vertical, 10).overlay(alignment: .bottom) { Rectangle().fill(Tema.linha).frame(height: 2) }
    }
    private func subir(_ a: String, _ construir: Bool) { Task { await m.pedirParaSubir(a, em: espaco, construir: construir) } }

    // MARK: o Docker

    @ViewBuilder private var faixa: some View {
        switch estado.docker {
        case .desligado?:
            if let d = estado.ligando, -d.timeIntervalSinceNow < 120 { aviso("Ligando o Docker. Leva cerca de um minuto, e os containers aparecem aqui sozinhos.") {} }
            else { aviso("O Docker está desligado neste Mac. Abaixo está o que o projeto usa; para ver e controlar os containers daqui, ligue o Docker.") {
                Button("Ligar o Docker") { ligarDocker() }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize()
            } }
        case .semDocker?: aviso("O Docker não está instalado neste Mac. Abaixo está o que o projeto usa.") {}
        default: EmptyView()
        }
        if let r = estado.recadoDocker { aviso(r) { Button("Entendi") { estado.recadoDocker = nil }.buttonStyle(BotaoPixel()).fixedSize() } }
        if let r = projeto.recado { aviso(r) { Button("Entendi") { projeto.recado = nil }.buttonStyle(BotaoPixel()).fixedSize() } }
        ForEach(estado.retrato.recados, id: \.self) { r in aviso(r) {} }
    }
    private func aviso(_ t: String, @ViewBuilder botao: () -> some View) -> some View {
        HStack(spacing: 12) { Text(t).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading); botao() }.padding(12).caixaPixel(borda: Tema.amarelo).padding(.horizontal, 14).padding(.top, 12)
    }
    private func ligarDocker() {
        estado.ligando = Date()
        Task {
            guard let u = await foraDaTela(.userInitiated, { DockerMac.aplicativo() }) else { estado.ligando = nil; m.aviso = "Não encontrei o Docker na pasta Aplicativos deste Mac."; return }
            let c = NSWorkspace.OpenConfiguration(); c.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: u, configuration: c)
        }
    }
    static func situacao(_ e: ContainerDocker.Estado?, _ d: EstadoDocker?) -> (String, Color)? {
        switch e {
        case .rodando?: ("no ar", Tema.verde)
        case .comProblema?: ("com problema", Tema.vermelho)
        case .reiniciando?: ("reiniciando", Tema.amarelo)
        case .parado?: ("parado", Tema.apagado)
        case nil: if case .ligado? = d { ("não está aqui", Tema.apagado) } else { nil }
        }
    }

    // MARK: um container

    private func detalhe(_ i: Item) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CabecalhoDetalhe(titulo: i.servico?.nome ?? i.container?.nome ?? "", detalhe: i.servico == nil ? Self.dono(i) : i.container?.nome ?? "Escrito em \(i.servico?.arquivo ?? "")") {
                if let c = i.container { acoes(c) } else if let s = i.servico { AbrirNoEditor(espaco: espaco, arquivo: s.arquivo, linha: s.linha) }
            }
            if let c = i.container {
                // Numa janela baixa com o terminal aberto, os registros valem mais.
                ViewThatFits(in: .vertical) { VStack(alignment: .leading, spacing: 12) { caixa(i); registros(c) }; registros(c) }
            } else { caixa(i); if let s = i.servico { TrechoDeArquivo(espaco: espaco, arquivo: s.arquivo, linha: s.linha, esconder: true) } }
        }
    }
    private func registros(_ c: ContainerDocker) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text(c.estado == .parado ? "O que ele escreveu antes de parar" : projeto.aoVivo ? "Atualiza a cada segundo" : "Atualiza a cada 5 segundos").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if c.estado != .parado {
                    Button { projeto.aoVivo.toggle() } label: { HStack(spacing: 8) { CaixaMarca(marcada: projeto.aoVivo); Text("Ao vivo").font(Tema.corpo(12)) }.contentShape(Rectangle()) }.buttonStyle(.plain).fixedSize()
                        .help("Mostra os registros assim que o container escreve").accessibilityAddTraits(projeto.aoVivo ? .isSelected : [])
                }
            }.frame(height: 20)
            let t = estado.registros.map { $0.hasSuffix("\n") ? String($0.dropLast()) : $0 }
            CodigoEmLinhas(partes: [.init("Últimos registros", (t ?? "").split(separator: "\n", omittingEmptySubsequences: false).suffix(300).map { LinhaCodigo(LinhaCodigo.curta(String($0))) }, t)], noFim: true).frame(maxWidth: .infinity, minHeight: 90, idealHeight: 90, maxHeight: .infinity)
                // Os registros chegam, ou o terminal abre e a altura muda de uma vez: sem recomeçar, a lista para fora do lugar e sobra um vazio.
                .id("\(espaco.mostraTerminal) \(estado.registros == nil)")
        }
    }
    @ViewBuilder private func caixa(_ i: Item) -> some View {
        let campos = campos(i)
        if !campos.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(campos, id: \.0) { n, v in
                    HStack(alignment: .firstTextBaseline, spacing: 12) { Text(n).foregroundStyle(Tema.apagado).frame(width: 90, alignment: .leading); Text(v).lineLimit(2).truncationMode(.middle).textSelection(.enabled).help(v) }
                }
            }.font(Tema.corpo(12)).padding(12).frame(maxWidth: .infinity, alignment: .leading).caixaPixel()
        }
    }
    private func campos(_ i: Item) -> [(String, String)] {
        let s = i.servico, c = i.container, portas = c.map(\.portas).flatMap { $0.isEmpty ? nil : $0 } ?? s?.portas ?? []
        return [("Situação", c?.situacao ?? ""), ("Imagem", c?.imagem ?? s?.imagem ?? ""), ("Portas", portas.joined(separator: ", ")), ("Depende de", s?.depende.joined(separator: ", ") ?? ""), ("Guarda em", s?.volumes.joined(separator: ", ") ?? "")].filter { !$0.1.isEmpty }
    }
    @ViewBuilder private func acoes(_ c: ContainerDocker) -> some View {
        if estado.ocupado == c.id { Text("Aguarde…").foregroundStyle(Tema.laranja).fixedSize() }
        HStack(spacing: 2) {
            if c.estado == .parado { BotaoIcone(icone: .lixeira, nome: "Remover o container") { m.pedirParaRemover(c, em: espaco) } }
            else {
                let portas = PortaLocal.ler(c.portas)
                if let p = portas.first {
                    BotaoIcone(icone: .link, nome: portas.count == 1 ? "Abrir no navegador (localhost:\(p))" : "Abrir no navegador") { if portas.count == 1 { m.link = PortaLocal.endereco(p) } else { portasAbertas = true } }
                        .listaPixel($portasAbertas, nome: "Abrir no navegador", largura: 180) { OpcoesRolando(quantas: portas.count) { ForEach(portas, id: \.self) { p in ItemMenu("localhost:\(p)") { portasAbertas = false; m.link = PortaLocal.endereco(p) } } } }
                }
                BotaoIcone(icone: .terminal, nome: "Abrir um terminal dentro do container") { m.entrarNoContainer(c, em: espaco) }
            }
        }.disabled(estado.ocupado != nil || projeto.ocupado)
        Group {
            if c.estado == .parado { Button("Ligar") { Task { await estado.fazer(.ligar, c) } }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)) }
            else {
                Button("Reiniciar") { perguntar(.reiniciar, c) }.buttonStyle(BotaoPixel())
                Button("Parar") { perguntar(.parar, c) }.buttonStyle(BotaoPixel())
            }
        }.fixedSize().disabled(estado.ocupado != nil || projeto.ocupado)
    }
    private func perguntar(_ a: AcaoContainer, _ c: ContainerDocker) {
        let para = a == .parar
        m.pergunta = Pergunta(titulo: para ? "Parar o container?" : "Reiniciar o container?", texto: "\(Pergunta.citar(c.nome)) \(para ? "para de responder até você ligar de novo" : "fica fora do ar por alguns segundos"). Os dados dele continuam guardados. Isso vale só para o Docker deste Mac.", fantasia: .programador, acao: para ? "Parar" : "Reiniciar", perigo: para) { [estado] in Task { await estado.fazer(a, c) } }
    }
}
extension PassoCodigo.Parte {
    /// `lido` nulo: ainda procurando.
    init(_ titulo: String, _ linhas: [LinhaCodigo], _ lido: String?) { self.init(titulo, .nenhuma, lido?.isEmpty == false ? linhas : [], recado: lido == nil ? "Lendo os registros…" : lido == "" ? "Ele ainda não escreveu nada." : nil) }
}
