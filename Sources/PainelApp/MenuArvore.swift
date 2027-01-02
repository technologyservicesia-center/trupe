import AppKit
import PainelCore
import SwiftUI

/// O menu do botão direito na árvore de arquivos: de que item e em que ponto da janela.
struct MenuArvore: Equatable { let item: ItemArvore; let ponto: CGPoint }
/// O nome que a pessoa está escrevendo, e para quê.
enum NomeArvore: Equatable {
    case arquivo(em: URL), pasta(em: URL), renomear(ItemArvore)
    var titulo: String { switch self { case .arquivo: "Novo arquivo"; case .pasta: "Nova pasta"; case .renomear: "Novo nome" } }
    var acao: String { if case .renomear = self { "Guardar" } else { "Criar" } }
}

/// As opções de um arquivo ou de uma pasta.
struct MenuArvorePixel: View {
    let menu: MenuArvore
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let i = menu.item
        if let e = m.codigo.aberto {
            MenuPixel(ponto: menu.ponto, nome: i.nome, fechar: fechar) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(i.nome).font(Tema.corpo(12).weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    Text(i.atalho ? "Atalho" : i.pasta ? "Pasta" : "Arquivo").font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                }.padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 6)
                Divisoria().padding(.bottom, 4)
                if i.expande {
                    ItemMenu("Novo arquivo aqui") { fechar(); m.codigo.nomeando = .arquivo(em: i.url) }
                    ItemMenu("Nova pasta aqui") { fechar(); m.codigo.nomeando = .pasta(em: i.url) }
                    Divisoria().padding(.vertical, 4)
                } else if !i.pasta {
                    ItemMenu("Abrir") { fechar(); m.abrirArquivo(i.url, em: e, sensivel: i.sensivel) }
                }
                ItemMenu("Renomear") { fechar(); m.codigo.nomeando = .renomear(i) }
                // A cópia de um arquivo de senha poderia ir para o Git sem querer. A de uma pasta de pacotes só ocupa espaço.
                if i.sensivel == nil, !i.pesada { ItemMenu("Duplicar") { fechar(); Task { await m.duplicar(i, em: e) } } }
                ItemMenu("Copiar o caminho") { fechar(); NSPasteboard.general.clearContents(); NSPasteboard.general.setString(e.lugar(i.url), forType: .string) }
                ItemMenu("Mostrar no Finder") { fechar(); NSWorkspace.shared.activateFileViewerSelecting([i.url]) }
                Divisoria().padding(.vertical, 4)
                ItemMenu("Mandar para a Lixeira", cor: Tema.vermelho) { fechar(); m.perguntarLixeira(i, em: e) }
            }
        } else { Color.clear.onAppear(perform: fechar) }
    }
    private func fechar() { m.codigo.menuArvore = nil }
}

/// A janelinha que pede o nome. O erro aparece nela, sem perder o que foi escrito.
struct NomearNaArvore: View {
    let alvo: NomeArvore
    @Environment(ModeloPainel.self) private var m
    @State private var nome = ""
    @State private var erro: String?
    @State private var fazendo = false
    @FocusState private var escrevendo: Bool
    private var vazio: Bool { nome.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: some View {
        PerguntaPixel(titulo: alvo.titulo, fechar: fechar) {
            TextField(alvo.titulo, text: $nome, prompt: Text(exemplo).foregroundStyle(Tema.apagado)).textFieldStyle(.plain).focused($escrevendo).onSubmit(guardar).padding(10).caixaPixel(Tema.fundo)
                .onChange(of: nome) { erro = nil }
            if let erro { Text(erro).font(Tema.corpo(12)).foregroundStyle(Tema.vermelho).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 12) {
                Text(onde).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading).help(onde)
                Button("Cancelar", action: fechar).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction)
                Button(alvo.acao, action: guardar).buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(vazio || fazendo)
            }
        }.onAppear { if case .renomear(let i) = alvo { nome = i.nome }; escrevendo = true }
    }
    private var exemplo: String { if case .pasta = alvo { "Nome da pasta" } else { "nome.txt" } }
    private var onde: String {
        guard let e = m.codigo.aberto else { return "" }
        let p = switch alvo { case .arquivo(let u), .pasta(let u): u; case .renomear(let i): i.url.deletingLastPathComponent() }
        let l = e.lugar(p); return "Em \(l.isEmpty ? e.projeto.nome : l)"
    }
    private func fechar() { if !fazendo { m.codigo.nomeando = nil } }
    private func guardar() {
        guard !vazio, !fazendo, let e = m.codigo.aberto else { return }
        fazendo = true
        Task { erro = await m.nomear(alvo, nome, em: e); fazendo = false; if erro == nil, m.codigo.nomeando == alvo { m.codigo.nomeando = nil } else { escrevendo = true } }
    }
}

extension ModeloPainel {
    /// Cria ou renomeia. Devolve o que deu errado, para aparecer na própria janelinha.
    func nomear(_ alvo: NomeArvore, _ nome: String, em e: EspacoProjeto) async -> String? {
        let projeto = e.pasta
        do {
            switch alvo {
            case .arquivo(let p):
                let u = try await Task.detached { try AcoesArvore.criarArquivo(nome, em: p, dentroDe: projeto) }.value
                await e.mostrarNaArvore(p)
                // Acabou de nascer vazio: não há senha para mostrar.
                if await !e.abrir(u, aceito: true) { return ErroArquivo.sumiu.localizedDescription }
            case .pasta(let p):
                let u = try await Task.detached { try AcoesArvore.criarPasta(nome, em: p, dentroDe: projeto) }.value
                await e.mostrarNaArvore(p); await e.mostrarNaArvore(u)
            case .renomear(let i):
                // Uma gravação no meio procuraria o arquivo pelo nome velho.
                while e.documentos.contains(where: { $0.salvando }) { try await Task.sleep(for: .milliseconds(20)) }
                let u = try await Task.detached { try AcoesArvore.renomear(i.url, para: nome, dentroDe: projeto) }.value
                if u != i.url { await e.mudouDeLugar(i.url, para: u) }
            }
            return nil
        } catch { return error.localizedDescription }
    }
    func duplicar(_ i: ItemArvore, em e: EspacoProjeto) async {
        let projeto = e.pasta
        do { _ = try await Task.detached { try AcoesArvore.duplicar(i.url, dentroDe: projeto) }.value }
        catch { aviso = "Não consegui duplicar \(Pergunta.citar(i.nome)). \(error.localizedDescription)" }
        await e.olharDisco()
    }
    func perguntarLixeira(_ i: ItemArvore, em e: EspacoProjeto) {
        let nome = Pergunta.citar(i.nome), dentro = e.documentos.filter { EspacoProjeto.dentro($0.arquivo, de: i.url) }, sujos = dentro.filter(\.perdeAoFechar).count
        var t = i.atalho ? "O atalho \(nome) sai do projeto. Aquilo para onde ele aponta não muda." : i.pasta ? "A pasta \(nome) sai do projeto com tudo o que há dentro." : "O arquivo \(nome) sai do projeto."
        t += " Dá para trazer de volta pela Lixeira do Mac."
        if sujos > 0 { t += sujos == 1 ? " Há um arquivo dele aberto com mudanças não salvas: a aba continua aberta com o seu texto." : " Há \(sujos) arquivos abertos com mudanças não salvas: as abas continuam abertas com o seu texto." }
        pergunta = Pergunta(titulo: "Mandar para a Lixeira?", texto: t, fantasia: .programador, destinos: [(e.lugar(i.url), "Lixeira")], corte: .head, acao: "Mandar para a Lixeira", perigo: true) { [self] in Task { await mandarParaLixeira(i, em: e) } }
    }
    func mandarParaLixeira(_ i: ItemArvore, em e: EspacoProjeto) async {
        // Decidido antes: assim que o arquivo sai, a aba dele passa a ser a única cópia, e nenhuma fecharia.
        let projeto = e.pasta, mandar = codigo.lixeira, limpas = e.documentos.filter { EspacoProjeto.dentro($0.arquivo, de: i.url) && !$0.perdeAoFechar }
        do {
            try await Task.detached { try AcoesArvore.lixeira(i.url, dentroDe: projeto, mandar: mandar) }.value
            for d in limpas where !d.sujo && e.documentos.contains(where: { $0 === d }) { e.tirar(d) }
        } catch { aviso = "Não consegui mandar \(Pergunta.citar(i.nome)) para a Lixeira. \(error.localizedDescription)" }
        await e.olharDisco()
    }
}
