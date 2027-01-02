import PainelCore
import SwiftUI

/// Os campos de uma linha: o que está no banco e o que a pessoa escreve por cima.
struct FormularioDaLinha: View {
    let ficha: EstadoMexerBanco.Ficha
    @Bindable var mexer: EstadoMexerBanco
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10, alignment: .top)], spacing: 10) { ForEach(ficha.era.campos) { campo($0) } }.padding(12)
        }.rolagemLimpa(Tema.fundo).frame(maxWidth: .infinity, maxHeight: .infinity).caixaPixel(Tema.fundo).disabled(mexer.fazendo != nil)
    }
    private func campo(_ c: CampoBanco) -> some View {
        let mudou = ficha.novos[c.nome] != nil, vazio = mexer.vazio(c), nome = ResumoFerramenta.visivel(c.nome).0
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(nome).fontWeight(.semibold).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                Text([c.tipo.lowercased(), c.detalhe ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).help(c.detalhe ?? "")
                Spacer(minLength: 0)
                if ficha.chave != nil, !c.obrigatorio, !c.calculado, !c.chave {
                    Button { mexer.esvaziar(c, !vazio) } label: { HStack(spacing: 6) { CaixaMarca(marcada: vazio); Text("vazio").font(Tema.corpo(11)).foregroundStyle(Tema.apagado) }.contentShape(Rectangle()) }.buttonStyle(.plain).fixedSize()
                        .help("Tira o valor deste campo (NULL)").accessibilityLabel("Deixar \(nome) vazio").accessibilityAddTraits(vazio ? .isSelected : [])
                }
            }.frame(height: 18)
            if c.calculado { fixo("O próprio banco calcula este campo.") }
            else if case .fora(let t) = c.valor { fixo(vazio ? "vazio" : "Guarda \(t).") }
            else {
                let texto = Binding(get: { mexer.texto(c) }, set: { mexer.escrever(c, $0) }), dica = Text(dica(c)).foregroundStyle(Tema.apagado)
                Group { if c.secreto { SecureField(nome, text: texto, prompt: dica) } else { TextField(nome, text: texto, prompt: dica, axis: .vertical).lineLimit(1...8) } }
                    .textFieldStyle(.plain).font(Tema.corpo(13)).padding(9).frame(minHeight: 34).caixaPixel(Tema.fundo, degrau: 3)
            }
            if let a = mexer.aviso(c) { Text(a.texto).font(Tema.corpo(11)).foregroundStyle(a.impede ? Tema.vermelho : Tema.amarelo).fixedSize(horizontal: false, vertical: true) }
        }.padding(10).caixaPixel(Tema.painel, borda: mudou ? Tema.laranja : Tema.linha, degrau: 3)
    }
    private func fixo(_ t: String) -> some View { Text(t).font(Tema.corpo(12)).foregroundStyle(Tema.apagado).lineLimit(2).padding(.vertical, 9).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading) }
    /// O que acontece com o campo se a pessoa não escrever nada.
    private func dica(_ c: CampoBanco) -> String {
        if ficha.chave != nil { return c.secreto && !mexer.vazio(c) ? "••• Escreva para trocar" : mexer.vazio(c) ? "vazio" : "em branco" }
        if let p = c.padrao { return "o banco põe \(["CURRENT_TIMESTAMP": "a data e a hora", "CURRENT_DATE": "a data", "CURRENT_TIME": "a hora"][p.uppercased()] ?? p)" }
        if c.chave, c.tipo.uppercased() == "INTEGER", !ficha.banco.noContainer { return "o banco numera sozinho" }
        return c.obrigatorio ? "obrigatório" : "vazio"
    }
}

/// O lugar de escrever SQL. O que só lê mostra o resultado; o que muda é contado e perguntado antes.
struct ConsultaDoBanco: View {
    let espaco: EspacoProjeto, banco: URL, ajuda: String
    @Environment(ModeloPainel.self) private var m
    private var mexer: EstadoMexerBanco { espaco.mexerBanco }
    var body: some View {
        let sql = Binding(get: { mexer.sql[banco] ?? "" }, set: { mexer.sql[banco] = $0 })
        GeometryReader { g in
            VStack(spacing: 12) {
                VStack(spacing: 8) {
                    TextEditor(text: sql).rolagemLimpa(Tema.painel, editor: true).scrollContentBackground(.hidden).font(Tema.corpo(13)).accessibilityLabel("Consulta em SQL")
                        .overlay(alignment: .topLeading) { if sql.wrappedValue.isEmpty { Text("SELECT * FROM …").font(Tema.corpo(13)).foregroundStyle(Tema.apagado).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) } }
                    HStack(spacing: 10) {
                        Text("As senhas não aparecem.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        if mexer.rodando { Button("Parar") { m.pararConsulta(espaco) }.buttonStyle(BotaoPixel()).fixedSize() }
                        Button("Rodar") { m.rodarConsulta(espaco, banco) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize().keyboardShortcut(.return, modifiers: .command).help("⌘Return")
                            .disabled(mexer.fazendo != nil || sql.wrappedValue.allSatisfy(\.isWhitespace))
                    }
                }.padding(10).frame(height: min(max(g.size.height * 0.36, 130), 300)).caixaPixel()
                resultado
            }
        }
    }
    @ViewBuilder private var resultado: some View {
        if let (b, r) = mexer.resposta, b == banco {
            let n = r.pagina.linhas.count, por = ConsultaSQLite.porPagina, de = min(mexer.paginaResposta * por, n), nomes = Locale(identifier: "pt_BR")
            if r.comandos > 1 { Text("São \(r.comandos) comandos: este é o resultado do último.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
            TabelaDeDados(dados: PaginaBanco(colunas: r.pagina.colunas, linhas: Array(r.pagina.linhas[de..<min(de + por, n)]), total: n), pagina: mexer.paginaResposta, vazia: "A consulta rodou e não trouxe nenhuma linha.",
                          conta: r.mais ? "As primeiras \(n.formatted(.number.locale(nomes))) linhas" : nil) { mexer.paginaResposta = $0 }
        } else { Text(ajuda).foregroundStyle(Tema.apagado).multilineTextAlignment(.center).frame(maxWidth: 420).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).caixaPixel(Tema.fundo) }
    }
}

/// As cópias que a Trupe guardou deste banco, da mais nova para a mais antiga.
struct CopiasDoBanco: View {
    let espaco: EspacoProjeto, banco: URL
    @Environment(ModeloPainel.self) private var m
    private var mexer: EstadoMexerBanco { espaco.mexerBanco }
    var body: some View {
        let l = mexer.copias[banco] ?? []
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text("Antes da primeira mudança, e de novo se outro programa mexer no banco, a Trupe guarda uma cópia dele. Ficam as 5 últimas, só neste Mac.").font(Tema.corpo(12)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if !l.isEmpty { BotaoIcone(icone: .lixeira, nome: "Apagar as cópias") { m.apagarCopias(espaco, banco) } }
            }
            Group {
                if l.isEmpty { Text("Ainda não há nenhuma cópia deste banco.").foregroundStyle(Tema.apagado).multilineTextAlignment(.center).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(l) { c in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.quando).lineLimit(1)
                                        Text("\(GitView.quando(c.data)) · \(c.tamanho.formatted(.byteCount(style: .file).locale(Locale(identifier: "pt_BR"))))").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    BotaoIcone(icone: .voltar, nome: "Voltar como estava") { m.voltarComoEstava(espaco, banco, c) }
                                }.padding(.horizontal, 12).frame(height: 52).caixaPixel(degrau: 3)
                            }
                        }.padding(12)
                    }.rolagemLimpa(Tema.fundo).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.caixaPixel(Tema.fundo)
        }.disabled(mexer.fazendo != nil).task(id: banco) { await mexer.lerCopias(banco) }
    }
}
