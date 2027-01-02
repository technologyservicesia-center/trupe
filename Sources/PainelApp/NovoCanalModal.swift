import PainelCore
import SwiftUI

struct NovoCanalModal: View {
    @Environment(ModeloPainel.self) private var m
    @State private var texto = ""
    @State private var rota: Rota?
    @State private var buscando: Task<Void, Never>?
    @State private var escolha = "geral"
    @State private var indicado = "geral"
    @State private var verAcessos = false
    @State private var projeto = ""
    @State private var titulo = ""
    @State private var acessos: [String] = []
    @State private var rascunho = RascunhoAgente(nome: "", descricao: "", instrucoes: "", podeEditar: false)
    @State private var erro: String?
    /// O Claude está melhorando o rascunho do agente. Se a pessoa mexer nele antes, vale o dela.
    @State private var montando: Task<Void, Never>?
    @State private var proposto: RascunhoAgente?
    /// A pessoa escolheu o projeto: outra indicação não troca.
    @State private var meuProjeto = false
    @State private var anexos: [URL] = []
    @State private var recado: String?
    @State private var altoAnexos: CGFloat = 44
    @State private var soltando = false
    @FocusState private var foco: Bool

    var body: some View {
        ZStack {
            Tema.veu.ignoresSafeArea().onTapGesture { if texto.isEmpty && anexos.isEmpty { fechar() } }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    TextoPixel("Novo canal", ponto: 3)
                    Spacer()
                    Button("Fechar", action: largar).buttonStyle(BotaoPixel()).keyboardShortcut(m.listaAberta || m.perguntando ? nil : .cancelAction)
                }
                if rota == nil { pedido } else { recomendacao }
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
            // Sempre quadrada: encolhe por igual se a janela for baixa.
            .aspectRatio(1, contentMode: .fit).frame(maxWidth: 620, maxHeight: 620)
            .font(Tema.corpo()).foregroundStyle(Tema.texto).padding(40)
        }
        .overlay { AlvoDeArquivos(pode: podeAnexar, emCima: { soltando = $0 }, soltar: anexar).accessibilityHidden(true) }
        .background { VigiaCola(ligado: podeAnexar, anexar: anexar) }
        .mostraListas()
        .onAppear { foco = true }
    }

    private var pedido: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("O que você precisa?")
            TextField("Ex.: o Financeiro está mostrando o total errado", text: $texto, axis: .vertical)
                .textFieldStyle(.plain).font(Tema.corpo(14)).lineLimit(1...14).focused($foco).onSubmit(buscar)
                .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).caixaPixel(Tema.fundo, borda: soltando ? Tema.laranja : Tema.linha)
                .contentShape(Rectangle()).onTapGesture { foco = true }.disabled(buscando != nil)
            AnexosEscolhidos(anexos: $anexos, recado: $recado, alto: $altoAnexos).disabled(buscando != nil)
            Passeio(humor: buscando == nil ? .andando : .pensando).frame(height: 56)
            HStack(spacing: 12) {
                BotaoIcone(icone: .clipe, nome: "Anexar arquivos", acao: escolherArquivos).disabled(buscando != nil)
                Text(soltando ? "Solte os arquivos aqui." : aviso).font(Tema.corpo(12)).foregroundStyle(Tema.apagado)
                Spacer()
                Button("Ver indicação", action: buscar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
                    .disabled(limpo.isEmpty || buscando != nil)
            }
        }
    }

    private var recomendacao: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Quem pediu um agente novo já sabe quem vai cuidar: o espaço fica para escrever.
            if escolha != "criar" || indicado == "criar" { HStack(spacing: 16) {
                Bichinho(humor: .feliz, ponto: 4)
                VStack(alignment: .leading, spacing: 6) {
                    Text(resumo).font(Tema.corpo(14).weight(.semibold)).lineLimit(2)
                    Text(rota?.motivo ?? "").foregroundStyle(Tema.apagado).lineLimit(3)
                    if rota?.porIA == false {
                        Text("Indicação simples, feita sem a IA.").font(Tema.corpo(11)).foregroundStyle(Tema.amarelo)
                    }
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(Tema.elevado) }

            HStack {
                Text(escolha == "criar" ? "Como vai ser o agente" : "Quem vai cuidar").foregroundStyle(Tema.apagado)
                Spacer()
                if escolha == "criar" { Button("Escolher outro") { montando?.cancel(); montando = nil; escolha = indicado == "criar" ? "geral" : indicado; erro = nil }.buttonStyle(BotaoPixel()) }
                else { Button("+ Novo agente", action: criarAgente).buttonStyle(BotaoPixel()) }
            }
            if escolha == "criar" { editorAgente } else { lista }

            if canalEscolhido == nil {
                HStack(spacing: 12) {
                    Text("Projeto").foregroundStyle(Tema.apagado)
                    SeletorPixel(rotulo: "Projeto", valor: m.projetos.first { $0.pasta == projeto }?.nome ?? "Nenhum em especial") { fechar in
                        OpcoesRolando(quantas: m.projetos.count + 1) {
                            ItemMenu("Nenhum em especial", marcado: projeto.isEmpty) { projeto = ""; meuProjeto = true; fechar() }
                            ForEach(m.projetos) { p in ItemMenu(p.nome, marcado: p.pasta == projeto) { projeto = p.pasta; meuProjeto = true; fechar() } }
                        }
                    }
                    if !m.acessos.isEmpty {
                        Button("Senhas: \(acessos.count)") { verAcessos = true }.buttonStyle(BotaoPixel())
                            .listaPixel($verAcessos, nome: "senhas", largura: 400) { BalaoAcessos(escolhidos: $acessos) }
                    }
                }
            }
            if let r = erro ?? recado { Text(r).foregroundStyle(erro == nil ? Tema.amarelo : Tema.vermelho).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 12) {
                Button("Voltar") { montando?.cancel(); montando = nil; rota = nil; erro = nil; foco = true }.buttonStyle(BotaoPixel())
                BotaoIcone(icone: .clipe, nome: "Anexar arquivos", acao: escolherArquivos)
                Text(anexos.isEmpty ? "" : anexos.count == 1 ? "1 arquivo vai junto" : "\(anexos.count) arquivos vão junto").font(Tema.corpo(12)).foregroundStyle(Tema.apagado).frame(maxWidth: .infinity, alignment: .leading)
                Button(botao, action: confirmar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).keyboardShortcut(m.listaAberta || m.perguntando ? nil : .defaultAction)
            }
        }
    }

    private var lista: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(OpcaoCuidador.lista(indicado: indicado, agentes: m.agentesDeConversa, canais: m.conversas)) { o in
                    LinhaCuidador(opcao: o, fantasia: m.canais.first { "canal:\($0.id)" == o.id }.map { m.fantasia($0.id) },
                                  indicado: o.id == indicado, escolhido: o.id == escolha) { escolha = o.id; erro = nil }
                }
            }.padding(8)
        }.rolagemLimpa().frame(maxWidth: .infinity, maxHeight: .infinity).caixaPixel(Tema.fundo)
    }

    private var editorAgente: some View {
        VStack(alignment: .leading, spacing: 10) {
            campo("Nome") { TextField("Ex.: sistema de agenda", text: $rascunho.nome) }
            campo("Quando usar") { TextField("Ex.: use para o sistema de agenda da clínica", text: $rascunho.descricao, axis: .vertical).lineLimit(1...3) }
            HStack {
                Text("Como ele trabalha").foregroundStyle(Tema.apagado)
                Spacer()
                if montando != nil { Bichinho(humor: .pensando, ponto: 1.5); Text("O Claude está melhorando o texto").font(Tema.corpo(11)).foregroundStyle(Tema.apagado) }
            }.frame(height: 24)
            TextEditor(text: $rascunho.instrucoes).rolagemLimpa(editor: true).scrollContentBackground(.hidden).font(Tema.corpo(12)).frame(maxHeight: .infinity).padding(6).caixaPixel(Tema.fundo)
            Toggle("Pode mudar arquivos e rodar comandos", isOn: $rascunho.podeEditar)
        }.frame(maxHeight: .infinity)
    }
    private func campo(_ nome: String, @ViewBuilder _ texto: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(nome).foregroundStyle(Tema.apagado).frame(width: 96, alignment: .leading)
            texto().textFieldStyle(.plain).padding(9).caixaPixel(Tema.fundo).accessibilityLabel(nome)
        }
    }
    /// O rascunho aparece na hora, com o que a pessoa já disse. O do Claude entra no lugar se ela ainda não tiver mexido.
    private func criarAgente() {
        erro = nil; escolha = "criar"; if indicado == "criar" { return }
        // Já tinha escrito um: continua de onde parou.
        if !mexeu { rascunho = .inicial(pedido: limpo, titulo: titulo, projeto: projeto, usados: Set(m.agentes.map(\.nome))); proposto = rascunho } else { return }
        montando = Task {
            let r = await m.escreverAgente(limpo, projeto: projeto)
            guard !Task.isCancelled else { return }
            if let r, rascunho == proposto { rascunho = r; proposto = r }
            montando = nil
        }
    }
    private var mexeu: Bool { proposto != nil && rascunho != proposto }
    private var podeAnexar: Bool { buscando == nil && !m.algoPorCima }
    private func escolherArquivos() { anexar(Escolher.arquivos("Escolha os arquivos para o Claude ler", tipos: [], varios: true)) }
    private func anexar(_ us: [URL]) {
        guard !us.isEmpty, podeAnexar else { return }
        recado = ModeloPainel.juntar(us, a: &anexos); if rota == nil { foco = true }
    }

    private var aviso: String {
        if let p = m.preferido { return buscando == nil ? "Vai para o \(p). Você confirma antes de abrir." : "Preparando o canal…" }
        return buscando == nil ? "Eu indico o agente. Você confirma antes de abrir." : "Vendo quem é o mais indicado…"
    }
    private var limpo: String { texto.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canalEscolhido: UUID? { escolha.hasPrefix("canal:") ? UUID(uuidString: String(escolha.dropFirst(6))) : nil }
    private var resumo: String {
        switch rota?.destino {
        case .agente(let n): m.preferido == n ? "Vai para o agente \(n)." : "Indico o agente \(n)."
        case .canal(let id): "Melhor continuar em “\(m.canal(id)?.titulo ?? "")”."
        case .criar(let r): "Melhor criar um agente novo: \(r.nome)."
        default: "Indico o Claude geral."
        }
    }
    private var botao: String { canalEscolhido != nil ? "Enviar neste canal" : escolha == "criar" ? "Criar agente e abrir" : "Abrir canal" }

    private func buscar() {
        guard !limpo.isEmpty, buscando == nil else { return }
        let t = limpo, nomes = anexos.map { Canal.nome($0.lastPathComponent) }
        buscando = Task {
            let r = await m.rotear(t, arquivos: nomes)
            guard !Task.isCancelled else { return }
            switch r.destino {
            case .geral: escolha = "geral"
            case .agente(let n): escolha = "agente:" + n
            case .canal(let id): escolha = "canal:\(id)"
            case .criar(let d): escolha = "criar"; if !mexeu { rascunho = d; proposto = d }
            }
            indicado = escolha; if !meuProjeto { projeto = r.projeto ?? "" }; titulo = r.titulo; rota = r; buscando = nil
        }
    }
    private func confirmar() {
        erro = nil
        if let id = canalEscolhido {
            m.tela = .canal(id); m.enviar(limpo, anexos: anexos, para: id); anexos = []; fechar(); return
        }
        var agente: String?
        if escolha == "criar" {
            let r = rascunho.pronto(projeto: projeto)
            do { try r.salvar(em: m.pastaAgentes); agente = r.nome; m.recarregar() }
            catch { erro = error.localizedDescription; return }
        } else if escolha.hasPrefix("agente:") { agente = String(escolha.dropFirst(7)) }
        let pasta = projeto.isEmpty ? m.pastaProjetos : m.pastaProjetos.appending(path: projeto)
        m.abrir(Canal(titulo: titulo, agente: agente, pasta: pasta.path, acessos: acessos, modo: m.modoPadrao), mensagem: limpo, anexos: anexos)
        anexos = []; fechar()
    }
    /// O que a pessoa escreveu para o agente não se perde num clique ou num Esc.
    private func largar() {
        guard mexeu else { return fechar() }
        m.pergunta = Pergunta(titulo: "Descartar este agente?", texto: "O que você escreveu para ele se perde.", acao: "Descartar", perigo: true) { fechar() }
    }
    private func fechar() { buscando?.cancel(); montando?.cancel(); AreaDeTransferencia.esquecer(anexos); m.novoCanal = false; m.preferido = nil }
}
