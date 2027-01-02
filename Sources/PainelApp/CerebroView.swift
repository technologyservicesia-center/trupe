import PainelCore
import SwiftUI

struct CerebroView: View {
    @Environment(ModeloPainel.self) private var m
    // Ficam no modelo para a edição não se perder ao trocar de tela.
    private var lida: NotaLida? { get { m.regrasLida } nonmutating set { m.regrasLida = newValue } }
    private var texto: String { get { m.regrasTexto } nonmutating set { m.regrasTexto = newValue } }
    private enum Aba: String, CaseIterable { case regras = "Regras fixas", acessos = "Acessos" }
    @State private var aba = Aba.regras
    @State private var conflito: NotaLida?
    @State private var recado: String?
    @State private var busca = ""
    @State private var pagina = 0
    @State private var entrando = true
    @FocusState private var escrevendo: Bool
    @Environment(\.accessibilityReduceMotion) private var semMovimento

    var body: some View {
        VStack(spacing: 0) {
        HStack(spacing: 14) {
            Bichinho(fantasia: .policial, ponto: 3)
            TituloPixel("Cérebro e acessos").frame(maxWidth: .infinity, alignment: .leading)
            Button("Abrir no Obsidian", action: abrirObsidian).buttonStyle(BotaoPixel())
        }.padding(.horizontal, 24).topoPixel()
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ForEach(Aba.allCases, id: \.self) { a in AbaPixel(a.rawValue, ativa: aba == a) { aba = a; recado = nil } }
                Spacer()
                if aba == .regras, conflito == nil {
                    Button("Salvar regras", action: salvar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
                        .disabled(lida == nil || texto == lida?.texto).keyboardShortcut("s")
                }
            }
            if let recado { Text(recado).foregroundStyle(Tema.amarelo) }
            switch aba {
            case .regras: regras
            case .acessos: acessos
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: m.acessoSalvo) {
            guard let salvo = m.acessoSalvo else { return }
            m.acessoSalvo = nil
            busca = ""; pagina = ListaAcessos.pagina(de: salvo, em: m.acessos)
            recado = "Guardado. Agora libere em cada canal que precisar."
        }
        .onChange(of: m.verChaves) {
            guard !m.verChaves, m.chavesImportadas > 0 else { return }
            busca = ""; pagina = 0
            recado = "\(ImportarChavesModal.chaves(m.chavesImportadas)) no cofre. Agora libere em cada conversa que precisar, no botão Senhas."
        }
        // Com o cofre por cima, o que se digita não pode cair nas regras. Só desligar não tira o cursor do editor.
        .disabled(entrando && !semMovimento)
        .overlay { if entrando, !semMovimento { CofreAbrindo { withAnimation(.easeOut(duration: 0.25)) { entrando = false } }.id(m.visitas) } }
        .onChange(of: m.visitas) { entrando = true; escrevendo = false }
        .onAppear { if lida == nil || texto == lida?.texto { carregar() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Voltou do Obsidian: atualiza sozinho se não havia nada por salvar aqui.
            if texto == lida?.texto { carregar() }
        }
    }

    private var regras: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Valem para todos os canais, a partir da próxima mensagem.").foregroundStyle(Tema.apagado)
            TextEditor(text: Bindable(m).regrasTexto).focused($escrevendo).rolagemLimpa(Tema.painel, editor: true).scrollContentBackground(.hidden).font(Tema.corpo(13)).frame(maxWidth: .infinity, maxHeight: .infinity).padding(10).caixaPixel().disabled(lida == nil)
            if let c = conflito {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Esta nota mudou no Obsidian. A versão de lá é:").foregroundStyle(Tema.amarelo)
                    ScrollView { Text(c.texto).font(Tema.corpo(12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.rolagemLimpa(Tema.painel).frame(maxHeight: 160)
                    HStack {
                        Button("Usar a do Obsidian") { lida = c; texto = c.texto; conflito = nil }.buttonStyle(BotaoPixel())
                        Button("Ficar com a minha") { lida = c; conflito = nil; salvar() }.buttonStyle(BotaoPixel())
                    }
                }.padding(14).caixaPixel(borda: Tema.amarelo)
            }
        }
    }

    private var acessos: some View {
        let lista = ListaAcessos(m.acessos, busca: busca, pagina: pagina)
        return VStack(alignment: .leading, spacing: 12) {
            Text("A senha fica no cofre do macOS. No Obsidian aparece só o nome e para que serve.").foregroundStyle(Tema.apagado)
            HStack(spacing: 14) {
                TextField("Pesquisar acesso", text: Binding(get: { busca }, set: { if $0 != busca { busca = $0; pagina = 0 } })).textFieldStyle(.plain).padding(10).caixaPixel(Tema.painel)
                Button("Importar chaves") { recado = nil; m.chavesImportadas = 0; m.verChaves = true }.buttonStyle(BotaoPixel())
                Button("+ Adicionar") { recado = nil; m.formularioAcesso = .novo }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor))
            }
            if lista.total == 0 {
                VStack(spacing: 14) {
                    Bichinho(fantasia: .policial, ponto: 4)
                    Text(m.acessos.isEmpty ? "Nenhum acesso guardado ainda." : "Nada encontrado para essa pesquisa.").foregroundStyle(Tema.apagado)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 8) { ForEach(lista.itens) { linha($0) } }.padding(2)
                }.rolagemLimpa().frame(maxHeight: .infinity)
                RodapePaginas(texto: lista.total == 1 ? "1 acesso" : "\(lista.total) acessos", pagina: lista.pagina, paginas: lista.paginas) { pagina = $0 }
            }
        }
    }

    private func linha(_ a: Acesso) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.nome).lineLimit(1)
                Text(a.descricao.isEmpty ? "Sem descrição" : a.descricao).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text("••••••••").foregroundStyle(Tema.apagado).accessibilityHidden(true)
            Button("Trocar") { recado = nil; m.formularioAcesso = .trocar(a) }.buttonStyle(BotaoPixel())
            Button("Apagar") {
                m.pergunta = Pergunta(titulo: "Apagar a senha?", texto: "\(a.nome) sai do cofre do macOS e não dá para recuperar.", fantasia: .policial, acao: "Apagar", perigo: true) { Task { recado = await m.apagarAcesso(a) } }
            }.buttonStyle(BotaoPixel())
        }.padding(.horizontal, 12).padding(.vertical, 8).caixaPixel()
    }

    private func carregar() {
        do { let n = try m.notas.lerRegras(); lida = n; texto = n.texto; conflito = nil } catch { lida = nil; recado = error.localizedDescription }
    }
    private func salvar() {
        guard let l = lida else { return }
        do { lida = try m.notas.salvarRegras(texto, lida: l); recado = "Regras salvas." }
        catch ErroNota.conflito(let atual) { conflito = atual }
        catch { recado = error.localizedDescription }
    }
    private func abrirObsidian() {
        #if DEBUG
        // O Obsidian de verdade mostraria as notas reais.
        if ProcessInfo.processInfo.environment["PAINEL_DEMO"] != nil { recado = "No app de verdade, esta nota abre no Obsidian."; return }
        #endif
        var c = URLComponents(); c.scheme = "obsidian"; c.host = "open"
        c.queryItems = [URLQueryItem(name: "path", value: m.notas.regras.path)]
        if let u = c.url { NSWorkspace.shared.open(u) }
    }
}

/// O fim de toda lista com páginas: quantos são e os botões de ir e voltar.
struct RodapePaginas: View {
    let texto: String, pagina: Int, paginas: Int, ir: (Int) -> Void
    var body: some View {
        // Numa coluna estreita, "2 de 5" no lugar de "Página 2 de 5", e sem a contagem.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { contagem; Spacer(minLength: 14); botoes("Página \(pagina + 1) de \(paginas)") }
            HStack(spacing: 14) { Spacer(minLength: 0); botoes("\(pagina + 1) de \(paginas)") }
        }
    }
    private var contagem: some View { Text(texto).foregroundStyle(Tema.apagado).lineLimit(1) }
    @ViewBuilder private func botoes(_ onde: String) -> some View {
        Button("Anterior") { ir(pagina - 1) }.buttonStyle(BotaoPixel()).disabled(pagina == 0).fixedSize()
        Text(onde).lineLimit(1).fixedSize().accessibilityLabel("Página \(pagina + 1) de \(paginas)")
        Button("Próxima") { ir(pagina + 1) }.buttonStyle(BotaoPixel()).disabled(pagina + 1 >= paginas).fixedSize()
    }
}

/// Aba de uma tela, com a letra de pixel.
struct AbaPixel: View {
    let nome: String, ativa: Bool, acao: () -> Void
    init(_ nome: String, ativa: Bool, acao: @escaping () -> Void) { self.nome = nome; self.ativa = ativa; self.acao = acao }
    var body: some View {
        Button(action: acao) {
            TextoPixel(nome, ponto: 2, cor: ativa ? Tema.sobreCor : Tema.apagado).padding(.horizontal, 16).padding(.vertical, 6)
                .background(FormaPixel(degrau: 3).fill(ativa ? Tema.laranja : Tema.painel))
                .overlay(FormaPixel(degrau: 3).stroke(ativa ? Tema.laranja : Tema.linha, lineWidth: 2))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(nome).accessibilityAddTraits(ativa ? .isSelected : [])
    }
}
