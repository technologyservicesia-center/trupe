import AVKit
import PainelCore
import SwiftUI

/// Uma peça do Marketing: o que ficou pronto de um lado e a conversa com o diretor do outro.
struct VideoView: View {
    let id: UUID
    @Environment(ModeloPainel.self) private var m

    var body: some View {
        let e = m.estado(id), versoes = m.marketing.versoes[id] ?? []
        VStack(spacing: 0) {
            if let c = m.canal(id) { topo(c, e) }
            HStack(spacing: 0) {
                palco(versoes, e, m.canal(id)?.video?.tipo ?? .video).frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(Tema.linha).frame(width: 2)
                ConversaCorpo(id: id, margem: 16, convite: "Peça um ajuste").frame(minWidth: 360, maxWidth: 560)
            }
        }
        // A versão nova aparece sozinha, sem depender do que o diretor escreve.
        .task(id: id) { while !Task.isCancelled { await m.lerVersoes(id); try? await Task.sleep(for: .seconds(2)) } }
    }

    private func topo(_ c: Canal, _ e: EstadoCanal) -> some View {
        HStack(spacing: 12) {
            Button { m.marketing.aba = .meus; m.tela = m.salas.marketing ? .marketing : .inicio } label: {
                SetaPixel().fill(Tema.laranja).frame(width: 10, height: 14).padding(8).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Voltar para o Marketing").accessibilityLabel("Voltar para o Marketing")
            TituloPixel(c.titulo).layoutPriority(1)
            Passeio(humor: e.humor, fantasia: .diretor, chao: false).frame(minWidth: 110, maxWidth: .infinity, maxHeight: .infinity)
            SeletorPermissoes(canal: c, ocupado: e.ocupado)
        }.padding(.leading, 16).padding(.trailing, 24).topoPixel()
    }

    @ViewBuilder private func palco(_ versoes: [VersaoVideo], _ e: EstadoCanal, _ tipo: TipoPeca) -> some View {
        let defeito = !e.ocupado && m.marketing.comDefeito.contains(id)
        if let v = versoes.last {
            VStack(spacing: 14) {
                if tipo == .video { TocaVideo(versao: v).frame(maxWidth: .infinity, maxHeight: .infinity).padding(2).caixaPixel(.black) } else { Folheia(versao: v) }
                if e.ocupado { andamento(e) }
                let situacao = VStack(alignment: .leading, spacing: 3) {
                        Text("Versão \(v.numero)")
                        if defeito { Text("O ajuste novo veio com defeito. Peça ao diretor para conferir.").font(Tema.corpo(11)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true) }
                        else if versoes.count == 1, m.marketing.trocou.contains(id) { Text("A anterior foi para a Lixeira.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                let botoes = HStack(spacing: 10) {
                    Button("Ver na pasta") { m.abrirFora(v.arquivo, false) }.buttonStyle(BotaoPixel()).fixedSize()
                    Button("Baixar") { Task { await m.baixar(m.canal(id)?.titulo ?? "", v) } }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize()
                }
                // Num palco estreito, os botões descem para a linha de baixo.
                ViewThatFits(in: .horizontal) { HStack(spacing: 12) { situacao; botoes }; VStack(alignment: .leading, spacing: 10) { situacao; botoes } }
            }.padding(24)
        } else if e.ocupado {
            VStack(spacing: 14) {
                EstudioGravando().frame(maxWidth: .infinity, maxHeight: .infinity).padding(2).caixaPixel()
                andamento(e)
            }.padding(24)
        } else {
            VStack(spacing: 18) {
                Bichinho(fantasia: .diretor, ponto: 6)
                Text(defeito ? "O \(tipo.nome) veio com defeito.\nPeça ao diretor para conferir." : "O \(tipo.nome) ainda não ficou pronto.\nFale com o diretor aqui ao lado.").foregroundStyle(Tema.apagado).multilineTextAlignment(.center)
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private func andamento(_ e: EstadoCanal) -> some View {
        let espera = !e.pedidos.isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            Text(espera ? "Preciso de uma resposta sua aqui ao lado." : Self.etapa(e)).foregroundStyle(espera ? Tema.amarelo : Tema.texto).lineLimit(2, reservesSpace: true)
            BarraPixel(parte: nil).opacity(espera ? 0 : 1)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    /// O que o diretor disse por último neste pedido, em uma linha.
    static func etapa(_ e: EstadoCanal) -> String {
        let deste = e.itens[(e.itens.lastIndex { $0.tipo == .pessoa } ?? 0)...]
        let falas = [e.parcial, deste.last { $0.tipo == .claude }?.texto ?? ""]
        for f in falas {
            let linha = f.split(whereSeparator: \.isNewline).last { l in l.contains(where: \.isLetter) }
            if let linha { return String(linha.drop { "#-*> ".contains($0) }.replacing("**", with: "").replacing("`", with: "").prefix(160)) }
        }
        return "Lendo o seu pedido…"
    }
}

/// O tocador do macOS, com os botões dele.
struct TocaVideo: NSViewRepresentable {
    let versao: VersaoVideo
    /// Já começa tocando.
    var tocar = false
    final class Tocando { var versao: VersaoVideo?  }
    func makeCoordinator() -> Tocando { Tocando() }
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView(); v.controlsStyle = .inline; v.videoGravity = .resizeAspect
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) {
        // Compara a versão, e não só o caminho: o mesmo arquivo pode ter sido gravado de novo.
        guard context.coordinator.versao != versao else { return }
        context.coordinator.versao = versao; v.player?.pause(); v.player = AVPlayer(url: versao.arquivo)
        if tocar { v.player?.play() }
    }
    static func dismantleNSView(_ v: AVPlayerView, coordinator: Tocando) { v.player?.pause(); v.player = nil }
}

/// Uma peça para assistir por cima do app, sem sair de onde a pessoa está.
struct PecaVista: Equatable { let nome: String, versao: VersaoVideo, proporcao: Double }

struct VerPeca: View {
    let peca: PecaVista
    @Environment(ModeloPainel.self) private var m
    private var video: Bool { Videos.extensoes.contains(peca.versao.paginas[0].pathExtension.lowercased()) }
    var body: some View {
        GeometryReader { g in
            // A caixa acompanha o formato da peça e cabe inteira na janela.
            let setas = peca.versao.paginas.count > 1 ? 44.0 : 0, alto = max(160, g.size.height - 178 - setas), largo = max(120, min(g.size.width - 128, alto * peca.proporcao))
            ZStack {
                Tema.veu
                Button(action: fechar) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
                VStack(spacing: 16) {
                    HStack(spacing: 16) {
                        TituloPixel(peca.nome).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Baixar") { fechar(); Task { await m.baixar(peca.nome, peca.versao) } }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize()
                        Button("Fechar", action: fechar).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction).fixedSize()
                    }
                    Group {
                        if video { TocaVideo(versao: peca.versao, tocar: true).padding(2).caixaPixel(.black) } else { Folheia(versao: peca.versao) }
                    }.frame(width: largo + 4, height: min(alto, largo / peca.proporcao) + 4 + setas)
                }
                .frame(width: max(largo + 4, 340)).padding(24).caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
                .accessibilityElement(children: .contain).accessibilityLabel(peca.nome).accessibilityAddTraits(.isModal)
            }
        }.ignoresSafeArea().font(Tema.corpo()).foregroundStyle(Tema.texto).onAppear(perform: soltarTeclado)
    }
    private func fechar() { m.marketing.vendo = nil }
}

/// Uma imagem ou as telas de um carrossel, uma por vez.
struct Folheia: View {
    let versao: VersaoVideo
    @State private var atual = 0
    @State private var imagem: CGImage?
    private var n: Int { min(atual, versao.paginas.count - 1) }
    var body: some View {
        VStack(spacing: 14) {
            Color.clear
                .overlay { if let imagem { Image(decorative: imagem, scale: 1).resizable().scaledToFit() } }
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(2).caixaPixel(.black)
                .accessibilityElement().accessibilityLabel(versao.paginas.count > 1 ? "Tela \(n + 1) de \(versao.paginas.count)" : "Post pronto").accessibilityAddTraits(.isImage)
            if versao.paginas.count > 1 {
                HStack(spacing: 14) {
                    seta("Tela anterior", -1); Text("Tela \(n + 1) de \(versao.paginas.count)").monospacedDigit(); seta("Próxima tela", 1)
                }
            }
        }
        .task(id: "\(versao.paginas[n].path) \(versao.chegou.timeIntervalSince1970)") {
            let u = versao.paginas[n], i = await Task.detached { Miniatura.reduzida(u, 2000) }.value
            if !Task.isCancelled { imagem = i }
        }
    }
    private func seta(_ nome: String, _ passo: Int) -> some View {
        Button { atual = n + passo } label: { SetaPixel().fill(Tema.laranja).frame(width: 10, height: 14).scaleEffect(x: passo < 0 ? 1 : -1).padding(8).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!versao.paginas.indices.contains(n + passo)).opacity(versao.paginas.indices.contains(n + passo) ? 1 : 0.3).help(nome).accessibilityLabel(nome)
    }
}

/// Um quadro do vídeo ou a imagem, em tamanho pequeno. Fica guardado enquanto o app está aberto.
struct Miniatura: View {
    let arquivo: URL
    /// Muda quando o mesmo arquivo é gravado de novo.
    var chegou: Date?
    /// Quanto da imagem pode ficar de fora para encher o espaço. Se fosse preciso cortar mais, ela aparece inteira.
    var corte = 1.0
    private var chave: String { "\(arquivo.path) \(chegou?.timeIntervalSince1970 ?? 0)" }
    @State private var imagem: CGImage?
    private static let guardadas: NSCache<NSString, CGImage> = { let c = NSCache<NSString, CGImage>(); c.countLimit = 300; return c }()
    var body: some View {
        Color.clear
            .overlay {
                if let imagem {
                    GeometryReader { g in
                        let a = Double(imagem.width) * g.size.height, b = Double(imagem.height) * g.size.width, perde = max(a, b) > 0 ? 1 - min(a, b) / max(a, b) : 0
                        Image(decorative: imagem, scale: 1).resizable().aspectRatio(contentMode: perde <= corte ? .fill : .fit).frame(width: g.size.width, height: g.size.height)
                    }
                }
                else { Bichinho(fantasia: .diretor, ponto: 2, animado: false).opacity(0.4) }
            }
            .clipped()
            .task(id: chave) {
                imagem = Self.guardadas.object(forKey: chave as NSString)
                guard imagem == nil, let i = await Self.quadro(arquivo), !Task.isCancelled else { return }
                Self.guardadas.setObject(i, forKey: chave as NSString); imagem = i
            }
    }
    /// A versão está inteira: o vídeo toca, ou todas as imagens abrem.
    nonisolated static func abre(_ v: VersaoVideo) async -> Bool {
        for p in v.paginas { if Videos.extensoes.contains(p.pathExtension.lowercased()) ? await !toca(p) : reduzida(p, 64) == nil { return false } }
        return !v.paginas.isEmpty
    }
    nonisolated static func reduzida(_ u: URL, _ lado: Int) -> CGImage? {
        CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: lado] as CFDictionary) }
    }
    nonisolated static func toca(_ u: URL) async -> Bool {
        guard let (toca, dura) = try? await AVURLAsset(url: u).load(.isPlayable, .duration) else { return false }
        return toca && dura.seconds > 0
    }
    /// Largura dividida pela altura, já com o vídeo de pé.
    nonisolated static func proporcao(_ u: URL) async -> Double? {
        var t = CGSize.zero
        if !Videos.extensoes.contains(u.pathExtension.lowercased()) { if let i = reduzida(u, 400) { t = CGSize(width: i.width, height: i.height) } }
        else if let f = try? await AVURLAsset(url: u).loadTracks(withMediaType: .video).first, let (n, giro) = try? await f.load(.naturalSize, .preferredTransform) { t = CGRect(origin: .zero, size: n).applying(giro).size }
        return t.width > 0 && t.height > 0 ? min(4, max(0.25, t.width / t.height)) : nil
    }
    /// Perto do meio: a abertura costuma ser limpa e sairia só o fundo.
    nonisolated static func quadro(_ u: URL) async -> CGImage? {
        if !Videos.extensoes.contains(u.pathExtension.lowercased()) { return reduzida(u, 960) }
        let video = AVURLAsset(url: u), g = AVAssetImageGenerator(asset: video)
        guard let dura = try? await video.load(.duration) else { return nil }
        g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 960, height: 960)
        if let i = try? await g.image(at: CMTimeMultiplyByFloat64(dura, multiplier: 0.4)).image { return i }
        return try? await g.image(at: .zero).image
    }
}
