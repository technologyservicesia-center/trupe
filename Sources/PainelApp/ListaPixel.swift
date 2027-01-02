import SwiftUI

/// O que um botão abre logo abaixo dele, no visual da Trupe. O `Menu` e o `.popover` do SwiftUI abrem janelinhas do macOS, que não combinam com o resto.
struct ListaSuspensa {
    let botao: Anchor<CGRect>, nome: String, largura: CGFloat, fechar: () -> Void, conteudo: AnyView
}
/// Sobe até a janela (`Raiz` ou a janelinha em que o botão está), que a desenha por cima de tudo.
struct ListaNoAlto: PreferenceKey {
    static var defaultValue: ListaSuspensa? { nil }
    static func reduce(value: inout ListaSuspensa?, nextValue: () -> ListaSuspensa?) { value = value ?? nextValue() }
}

extension View {
    func listaPixel(_ aberta: Binding<Bool>, nome: String, largura: CGFloat = 260, @ViewBuilder conteudo: @escaping () -> some View) -> some View {
        modifier(AbreLista(aberta: aberta, nome: nome, largura: largura, conteudo: conteudo))
    }
    /// Onde as listas dos botões daqui de dentro aparecem.
    func mostraListas() -> some View {
        overlayPreferenceValue(ListaNoAlto.self) { l in
            if let l {
                GeometryReader { g in
                    let r = g[l.botao]
                    MenuPixel(ponto: CGPoint(x: r.minX, y: r.maxY + 6), nome: l.nome, largura: l.largura, acima: r.minY - 6, fechar: l.fechar) { l.conteudo }
                }.ignoresSafeArea()
            }
        }
    }
}

private struct AbreLista<C: View>: ViewModifier {
    @Binding var aberta: Bool
    let nome: String, largura: CGFloat
    @ViewBuilder let conteudo: () -> C
    @Environment(ModeloPainel.self) private var m
    func body(content: Content) -> some View {
        content
            .anchorPreference(key: ListaNoAlto.self, value: .bounds) { aberta ? ListaSuspensa(botao: $0, nome: nome, largura: largura, fechar: { aberta = false }, conteudo: AnyView(conteudo())) : nil }
            // Com uma lista aberta, nenhuma outra janelinha entra na frente.
            .onChange(of: aberta) { m.listaAberta = aberta }
            .onDisappear { if aberta { aberta = false; m.listaAberta = false } }
    }
}

/// Muitas opções rolam dentro da lista, em vez de passar da tela.
struct OpcoesRolando<C: View>: View {
    let quantas: Int
    @ViewBuilder let conteudo: () -> C
    var body: some View {
        ScrollView { VStack(spacing: 2) { conteudo() } }.rolagemLimpa(Tema.painel).frame(height: min(CGFloat(max(quantas, 1)) * 32 - 2, 318))
    }
}

/// Seletor em pixel art, no lugar do pop-up cinza do sistema. Quem desenha as opções chama `fechar` ao escolher.
struct SeletorPixel<Itens: View>: View {
    let rotulo: String, valor: String
    @ViewBuilder let itens: (_ fechar: @escaping () -> Void) -> Itens
    @State private var aberta = false
    var body: some View {
        Button { aberta = true } label: {
            HStack(spacing: 10) {
                Text(valor).font(Tema.corpo(12)).lineLimit(1)
                Spacer(minLength: 4)
                VStack(spacing: 0) {
                    Rectangle().frame(width: 10, height: 2); Rectangle().frame(width: 6, height: 2); Rectangle().frame(width: 2, height: 2)
                }.foregroundStyle(Tema.laranja)
            }.padding(.horizontal, 12).padding(.vertical, 9).caixaPixel(Tema.fundo, borda: aberta ? Tema.laranja : Tema.linha, degrau: 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(rotulo): \(valor)")
        .listaPixel($aberta, nome: rotulo) { itens { aberta = false } }
    }
}

/// Campo de pesquisa com o "x" que limpa.
struct CampoDeBusca: View {
    let nome: String
    @Binding var texto: String
    var foco: FocusState<Bool>.Binding
    var enviar: () -> Void = {}
    var body: some View {
        HStack(spacing: 0) {
            DesenhoIcone(icone: .lupa, ponto: 1, cor: Tema.apagado).padding(.trailing, 8).accessibilityHidden(true)
            TextField(nome, text: $texto, prompt: Text(nome).foregroundStyle(Tema.apagado)).textFieldStyle(.plain).font(Tema.corpo(12)).lineLimit(1).focused(foco).onSubmit(enviar)
                .onKeyPress(.escape) { if texto.isEmpty { foco.wrappedValue = false } else { texto = "" }; return .handled }
            if !texto.isEmpty {
                Button { texto = "" } label: { XisPixel().fill(Tema.apagado).frame(width: 8, height: 8).padding(8).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Limpar").accessibilityLabel("Limpar a pesquisa")
            }
        }.padding(.leading, 10).padding(.trailing, 2).frame(height: 32).caixaPixel(Tema.fundo, degrau: 3)
    }
}
