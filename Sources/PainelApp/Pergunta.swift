import AppKit
import PainelCore
import SwiftUI

/// Uma pergunta ou um aviso por cima do app. É a única janelinha de confirmação da Trupe: nada de `.alert`, `.confirmationDialog` ou `NSAlert`.
struct Pergunta {
    let titulo: String
    let texto: String
    /// Um texto para conferir antes de responder. Aparece inteiro, numa caixa que rola.
    var trecho: String?
    var fantasia = Fantasia.apresentador
    /// O que vai acontecer com o quê: "13 conversas" → "Arquivadas".
    var destinos: [(o: String, para: String)] = []
    /// Onde cortar um nome comprido.
    var corte = Text.TruncationMode.middle
    let acao: String
    /// Uma terceira saída, que perde alguma coisa: botão vermelho, sem tecla.
    var outra: (nome: String, fazer: @MainActor () -> Void)?
    /// Não dá para voltar atrás: botão vermelho, e o Enter não confirma.
    var perigo = false
    /// Um aviso só tem o botão de fechar.
    var aviso = false
    /// O nome do botão que só fecha.
    var fechar = "Cancelar"
    var fazer: @MainActor () -> Void = {}
}

extension Pergunta {
    /// Um nome escrito por alguém entre aspas, curto e sem poder fechá-las: a frase da pergunta continua sendo da Trupe.
    static func citar(_ t: String, _ limite: Int = 80) -> String {
        let l = String(Canal.nome(t).filter { !"“”„‟\"＂".contains($0) }); return "“\(l.prefix(limite))\(l.count > limite ? "…" : "")”"
    }
}

extension ModeloPainel {
    /// A que está na tela. Uma por vez: a próxima aparece quando esta fecha.
    var perguntaAberta: Pergunta? {
        if let p = fechamento ?? pergunta { return p }
        if let c = apagando {
            let nome = c.video?.tipo.nome ?? "canal"
            return Pergunta(titulo: "Apagar o \(nome)?", texto: c.video == nil ? "\(Pergunta.citar(c.titulo)) some deste painel com as cópias dos arquivos que você anexou, e não dá para recuperar. Os arquivos do projeto não mudam."
                                : "\(Pergunta.citar(c.titulo)) sai da Trupe com a conversa e não dá para recuperar por aqui. O \(nome) pronto e as cópias dos arquivos que você juntou no pedido continuam na pasta. Os que você anexou na conversa saem com ela.",
                            fantasia: fantasia(c.id), acao: "Apagar", perigo: true) { [self] in apagar(c.id) }
        }
        // No endereço, o dono do site é o fim do nome: o corte vai no começo.
        if let u = link { return Pergunta(titulo: "Abrir este endereço?", texto: u.absoluteString, destinos: u.host(percentEncoded: true).map { [($0, "Navegador")] } ?? [], corte: .head, acao: "Abrir") { NSWorkspace.shared.open(u) } }
        if confirmarSaida {
            return Pergunta(titulo: "Sair da conta do Claude?", texto: "A conta é a mesma do Claude Code neste Mac: o terminal e o VS Code também vão pedir login. Suas conversas, regras e senhas continuam guardadas aqui.", acao: "Sair") { [self] in Task { await sair() } }
        }
        return aviso.map { Pergunta(titulo: "Atenção", texto: $0, acao: "Entendi", aviso: true) }
    }
    func fecharPergunta() {
        if fechamento != nil { fechamento = nil } else if pergunta != nil { pergunta = nil } else if apagando != nil { apagando = nil } else if link != nil { link = nil } else if confirmarSaida { confirmarSaida = false } else { aviso = nil }
    }
}

struct PerguntaView: View {
    let p: Pergunta
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        // Um aviso só sai com "Entendi": quem volta para a Trupe clicando na janela não o perde sem ler.
        PerguntaPixel(titulo: p.titulo, fantasia: p.fantasia, fora: !p.aviso, fechar: m.fecharPergunta) {
            Text(p.texto).lineLimit(12).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
            if !p.destinos.isEmpty {
                VStack(spacing: 6) {
                    ForEach(p.destinos, id: \.o) { d in
                        HStack(spacing: 10) {
                            Text(d.o).lineLimit(1).truncationMode(p.corte).frame(maxWidth: .infinity, alignment: .leading)
                            SetaPixel().fill(Tema.laranja).frame(width: 7, height: 10).scaleEffect(x: -1)
                            Text(d.para).foregroundStyle(Tema.laranja)
                        }.font(Tema.corpo(12)).padding(.horizontal, 12).padding(.vertical, 9).caixaPixel(Tema.fundo, degrau: 3)
                    }
                }
            }
            if let t = p.trecho {
                ScrollView { Text(t).font(Tema.corpo(12)).frame(maxWidth: .infinity, alignment: .leading).padding(12) }
                    .rolagemLimpa().frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true).caixaPixel(Tema.fundo, degrau: 3)
            }
            HStack(spacing: 12) {
                if !p.aviso { Button(p.fechar, action: m.fecharPergunta).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction) }
                if let o = p.outra { Button(o.nome) { m.fecharPergunta(); o.fazer() }.buttonStyle(BotaoPixel(cor: Tema.vermelho, letra: Tema.sobreCor)) }
                let b = Button(p.acao) { m.fecharPergunta(); p.fazer() }.buttonStyle(BotaoPixel(cor: p.perigo ? Tema.vermelho : Tema.laranja, letra: Tema.sobreCor))
                if p.perigo { b } else { b.keyboardShortcut(.defaultAction) }
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
        }.onAppear(perform: soltarTeclado)
    }
}
