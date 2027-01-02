import AppKit
import PainelCore
import SwiftUI

/// Abertura: uma historinha diferente a cada vez; no fim ou ao pular, a tela da Trupe; e, antes de entrar, o convite para doar.
struct Abertura: View {
    var pix = Doacao.pix
    var area: NSPasteboard = .general
    let terminar: () -> Void
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    @AppStorage("historinhas") private var historinhas = true
    @State private var historia: Historia?
    @State private var naTrupe = false
    @State private var naDoacao = false

    var body: some View {
        ZStack {
            Tema.fundo
            if naDoacao, let pix { TelaDoacao(pix: pix, area: area, entrar: terminar).transition(.opacity) }
            else if naTrupe { TelaTrupe { if pix == nil { terminar() } else { withAnimation(.easeOut(duration: 0.25)) { naDoacao = true } } } }
            else if let historia { TelaHistoria(historia: historia) { withAnimation(.easeOut(duration: 0.25)) { naTrupe = true } }.transition(.opacity) }
        }
        .onAppear { if semMovimento || !historinhas { naTrupe = true } else if historia == nil { historia = Historia.sortear() } }
        .cenaNoturna()
    }
}

private struct TelaHistoria: View {
    let historia: Historia
    let acabar: () -> Void
    @State private var inicio = Date()

    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 24)) { linha in
                QuadroHistoria(historia: historia, t: min(max(linha.date.timeIntervalSince(inicio), 0), historia.duracao), tamanho: g.size)
            }
        }
        .botaoPular(acao: acabar)
        .task {
            try? await Task.sleep(for: .seconds(historia.duracao))
            if !Task.isCancelled { acabar() }
        }
    }
}

/// Um instante da historinha: cena, título no começo e legenda embaixo.
struct QuadroHistoria: View {
    let historia: Historia
    let t: Double
    let tamanho: CGSize

    var body: some View {
        let ponto = Palco.ponto(tamanho)
        ZStack {
            Canvas { ctx, tam in historia.cena(Palco(ctx, tam), t) }
            TextoPixel(historia.titulo, ponto: max(2, (ponto * 0.45).rounded()), cor: Tema.laranja)
                .padding(.horizontal, 16).padding(.vertical, 8).background(FormaPixel(degrau: 3).fill(.black.opacity(0.65)))
                .opacity(leva(t, 0, 0.3, 0, 1) * leva(t, 1.9, 2.3, 1, 0))
                .position(x: tamanho.width / 2, y: tamanho.height * 0.16)
            Text(historia.legenda(t)).font(Tema.corpo(max(14, ponto * 1.7)).weight(.semibold)).foregroundStyle(Tema.texto)
                .multilineTextAlignment(.center).padding(.horizontal, 14).padding(.vertical, 8)
                .background(FormaPixel(degrau: 3).fill(.black.opacity(historia.legenda(t).isEmpty ? 0 : 0.65)))
                .frame(maxWidth: max(tamanho.width - 260, 0))
                .position(x: tamanho.width / 2, y: tamanho.height / 2 + (56.5 - Palco.altura / 2) * ponto)
        }
    }
}

/// O bichinho entra correndo, ganha a cartola, o nome cai letra por letra e a trupe aparece.
private struct TelaTrupe: View {
    let terminar: () -> Void
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    @State private var inicio = Date()
    @State private var saindo = false
    @Environment(\.festa) private var festa
    private let elenco: [Fantasia] = Array(Fantasia.sorteaveis.shuffled().prefix(4))
    private let p: CGFloat = 10

    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 30)) { linha in
                let t = semMovimento ? 10 : linha.date.timeIntervalSince(inicio)
                let meio = g.size.width / 2, chao = g.size.height * 0.56
                ZStack {
                    Tema.fundo
                    Canvas { ctx, tam in
                        Estrelas.pintar(ctx, tam, t)
                        let largura = tam.width * min(t / 0.6, 1)
                        var x: CGFloat = 0
                        while x < largura {
                            ctx.fill(Path(CGRect(x: x, y: chao, width: 18, height: 6)), with: .color(Tema.linha)); x += 24
                        }
                    }
                    ForEach(Array(elenco.enumerated()), id: \.offset) { i, f in
                        let q = progresso(t, 2.0 + Double(i) * 0.12, 0.3)
                        let lado: CGFloat = i < 2 ? -1 : 1, casa: CGFloat = i % 2 == 0 ? 150 : 250
                        Bichinho(fantasia: f, humor: .feliz, ponto: 5, chapeu: festa?.chapeu)
                            .scaleEffect(degraus(q, 5), anchor: .bottom).opacity(q > 0 ? 1 : 0)
                            .position(x: meio + lado * casa, y: chao - 40)
                    }
                    let chegada = progresso(t, 0.1, 1.0)
                    if t < 1.5 {
                        Bichinho(humor: t < 1.1 ? .andando : .parado, ponto: p)
                            .position(x: (((-100) + (meio + 100) * chegada) / p).rounded() * p, y: chao - 6 * p)
                        if t > 1.05 {
                            Cartola(ponto: p).position(x: (meio / p).rounded() * p, y: chao - 12 * p - (1 - quique(progresso(t, 1.05, 0.45))) * 260)
                        }
                    } else {
                        Bichinho(fantasia: .apresentador, humor: .feliz, ponto: p, chapeu: festa?.chapeu).position(x: (meio / p).rounded() * p, y: chao - 8 * p)
                    }
                    HStack(spacing: 10) {
                        ForEach(Array("TRUPE".enumerated()), id: \.offset) { i, c in
                            let q = progresso(t, 1.5 + Double(i) * 0.09, 0.4)
                            TextoPixel(String(c), ponto: 9, cor: Tema.laranja).opacity(q > 0 ? 1 : 0).offset(y: -(1 - quique(q)) * 180)
                        }
                    }.position(x: meio, y: chao + 90)
                    if let festa { TextoPixel(festa.saudacao, ponto: 3, cor: Tema.amarelo).opacity(progresso(t, 2.1, 0.3)).position(x: meio, y: chao + 160); EnfeitesNoAr() }
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Trupe").accessibilityAddTraits(.isImage)
        .contentShape(Rectangle())
        .onTapGesture(perform: pular)
        .botaoPular(acao: pular)
        .opacity(saindo ? 0 : 1)
        .task { try? await Task.sleep(for: .seconds(semMovimento ? 1 : 3.4)); sair() }
    }

    /// O segundo clique de um clique duplo em "Pular", na historinha, não pode pular a Trupe também.
    private func pular() { if Date().timeIntervalSince(inicio) > 0.5 { sair() } }
    private func sair() {
        guard !saindo else { return }
        withAnimation(.easeOut(duration: 0.3)) { saindo = true } completion: { terminar() }
    }
    private func progresso(_ t: Double, _ de: Double, _ dura: Double) -> CGFloat { min(max((t - de) / dura, 0), 1) }
    private func degraus(_ v: CGFloat, _ n: CGFloat) -> CGFloat { max((v * n).rounded() / n, 0.01) }
    /// Cai, bate no chão e quica uma vez.
    private func quique(_ v: CGFloat) -> CGFloat {
        if v < 0.6 { return (v / 0.6) * (v / 0.6) }
        let u = (v - 0.8) / 0.2
        return 1 - 0.14 * (1 - u * u)
    }
}

private struct Cartola: View {
    let ponto: CGFloat
    var body: some View {
        Canvas { ctx, _ in Bichinho.pintar(Fantasia.apresentador.chapeu, nil, ponto, ctx, y: 0) }.frame(width: 16 * ponto, height: 4 * ponto)
    }
}
