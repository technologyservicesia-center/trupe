import PainelCore
import SwiftUI

/// O lado esquerdo da sala Código: as pastas do projeto e a busca nos arquivos.
struct ArvoreView: View {
    let espaco: EspacoProjeto
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(EspacoProjeto.Lado.allCases, id: \.self) { l in
                    let ativa = espaco.lado == l
                    Button { espaco.lado = l } label: {
                        Text(l.rawValue).font(Tema.corpo(12)).foregroundStyle(ativa ? Tema.texto : Tema.apagado).frame(maxWidth: .infinity, maxHeight: .infinity).fundoDeAba(ativa, linha: l == .arquivos, marca: false).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(l == .buscar ? "Buscar no projeto (⇧⌘F)" : "").accessibilityLabel(l.rawValue).accessibilityAddTraits(ativa ? .isSelected : [])
                }
            }.frame(height: 38).background(Tema.painel).overlay(alignment: .bottom) { Rectangle().fill(Tema.linha).frame(height: 2) }
            switch espaco.lado {
            case .arquivos: Arquivos(espaco: espaco)
            case .buscar: Buscar(espaco: espaco)
            }
        }
    }
}

private struct Arquivos: View {
    let espaco: EspacoProjeto
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(espaco.projeto.nome).font(Tema.corpo(11).weight(.semibold)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                BotaoIcone(icone: .novoArquivo, nome: "Novo arquivo") { m.codigo.nomeando = .arquivo(em: espaco.pasta) }
                BotaoIcone(icone: .novaPasta, nome: "Nova pasta") { m.codigo.nomeando = .pasta(em: espaco.pasta) }
            }.padding(.leading, 12).padding(.trailing, 4).padding(.top, 4)
            pastas
        }
    }
    private var pastas: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(espaco.linhas) { l in
                    switch l.tipo {
                    case .item(let i, let aberta): item(i, aberta, l.nivel)
                    case .recado(let t): Text(t).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).padding(.leading, recuo(l.nivel) + 16).padding(.trailing, 12).padding(.vertical, 5)
                    }
                }
            }.padding(.bottom, 8)
        }.rolagemLimpa().frame(maxHeight: .infinity)
    }
    private func recuo(_ nivel: Int) -> Double { 12 + 14 * Double(nivel) }
    private func item(_ i: ItemArvore, _ aberta: Bool, _ nivel: Int) -> some View {
        let ativo = espaco.documento?.arquivo.path == i.id
        return Button { if i.expande { espaco.alternar(i) } else if !i.pasta { m.abrirArquivo(i.url, em: espaco, sensivel: i.sensivel) } } label: {
            HStack(spacing: 8) {
                Group { if i.pasta { SetaPixel().fill(Tema.laranja).frame(width: 6, height: 9).rotationEffect(.degrees(aberta ? -90 : 180)) } else { Color.clear } }.frame(width: 8, height: 9)
                Text(i.nome).font(Tema.corpo(12)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }.padding(.leading, recuo(nivel)).padding(.trailing, 12).frame(height: 24).background(ativo ? Tema.laranja.opacity(0.18) : .clear).opacity(i.pesada ? 0.45 : 1).contentShape(Rectangle())
        }.buttonStyle(.plain).help(i.pesada ? "\(i.nome): pasta de pacotes ou de arquivos gerados" : i.pasta && i.atalho ? "\(i.nome): atalho para outra pasta, não abre aqui" : i.nome)
            .accessibilityLabel(i.pasta ? "Pasta \(i.nome)" : i.nome).accessibilityValue(i.pasta ? aberta ? "Aberta" : "Fechada" : "").accessibilityAddTraits(ativo ? .isSelected : [])
            .aoClicarComDireito { m.codigo.menuArvore = MenuArvore(item: i, ponto: $0) }
            .accessibilityAction(named: "Opções") { m.codigo.menuArvore = MenuArvore(item: i, ponto: CGPoint(x: 340, y: 200)) }
    }
}

private struct Buscar: View {
    @Bindable var espaco: EspacoProjeto
    @Environment(ModeloPainel.self) private var m
    @FocusState private var escrevendo: Bool
    private struct Grupo: Identifiable { let id: String, arquivo: URL; var linhas: [ResultadoBusca] }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                TextField("Buscar nos arquivos", text: $espaco.termo, prompt: Text("Buscar nos arquivos").foregroundStyle(Tema.apagado)).textFieldStyle(.plain).lineLimit(1).focused($escrevendo)
                if !espaco.termo.isEmpty {
                    Button { espaco.termo = "" } label: { XisPixel().fill(Tema.apagado).frame(width: 8, height: 8).padding(8).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help(espaco.procurando ? "Parar" : "Limpar").accessibilityLabel(espaco.procurando ? "Parar a busca" : "Limpar a busca")
                }
            }.padding(.leading, 10).padding(.trailing, 2).frame(height: 32).caixaPixel(Tema.painel, degrau: 3).padding(12)
            Text(recado).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(grupos) { g in
                        Text(g.id).font(Tema.corpo(11).weight(.semibold)).lineLimit(1).truncationMode(.head).padding(.horizontal, 12).frame(height: 28, alignment: .bottomLeading).padding(.bottom, 2).help(g.id)
                        ForEach(g.linhas) { r in linha(r) }
                    }
                }.padding(.bottom, 8)
            }.rolagemLimpa().frame(maxHeight: .infinity)
        }.onChange(of: espaco.focoBusca, initial: true) { _, n in if n > 0 { escrevendo = true } }
    }
    private var grupos: [Grupo] {
        var r: [Grupo] = []
        for a in espaco.achados { if r.last?.id == a.lugar { r[r.count - 1].linhas.append(a) } else { r.append(Grupo(id: a.lugar, arquivo: a.arquivo, linhas: [a])) } }
        return r
    }
    private var recado: String {
        let n = espaco.achados.count
        if espaco.termo.allSatisfy(\.isWhitespace) { return "Escreva o que procurar. Pastas de pacotes e arquivos de senha ficam de fora." }
        if espaco.procurando { return "Procurando…" }
        if n == 0 { return "Nada encontrado." }
        return espaco.mais ? "Mais de \(n) linhas. Escreva mais para achar melhor." : n == 1 ? "1 linha" : "\(n) linhas"
    }
    private func linha(_ r: ResultadoBusca) -> some View {
        Button { m.abrirArquivo(r.arquivo, em: espaco, linha: r.linha) } label: {
            HStack(spacing: 8) {
                Text("\(r.linha)").foregroundStyle(Tema.laranja).fixedSize()
                Text(r.trecho).foregroundStyle(Tema.apagado).lineLimit(1)
                Spacer(minLength: 0)
            }.font(Tema.corpo(11)).padding(.horizontal, 12).frame(height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).help(r.trecho).accessibilityLabel("Linha \(r.linha): \(r.trecho)")
    }
}
