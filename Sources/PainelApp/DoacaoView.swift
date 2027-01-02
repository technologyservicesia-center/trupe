import AppKit
import CoreImage.CIFilterBuiltins
import PainelCore
import SwiftUI

/// Depois do "TRUPE" e antes do app: o convite para doar. Aparece sempre, e entrar é sempre um clique ou uma tecla.
struct TelaDoacao: View {
    let pix: Pix
    var area: NSPasteboard = .general
    let entrar: () -> Void
    @Environment(\.festa) private var festa
    /// O relógio do Mac pode ser acertado com a tela aberta; este só anda para a frente.
    @State private var aberta = ContinuousClock.now
    @State private var copiado = false
    @State private var saindo = false

    var body: some View {
        ZStack {
            Tema.fundo
            Canvas { ctx, tam in Estrelas.pintar(ctx, tam, 0) }
            VStack(spacing: 28) {
                HStack(alignment: .bottom, spacing: 18) {
                    Bichinho(fantasia: .apresentador, humor: .feliz, ponto: 5, chapeu: festa?.chapeu)
                    TextoPixel("APOIE A TRUPE", ponto: 5, cor: Tema.laranja).padding(.bottom, 8)
                }
                HStack(alignment: .center, spacing: 32) {
                    CodigoQR(texto: pix.codigo)
                    VStack(alignment: .leading, spacing: 16) {
                        Text("A Trupe é de graça. Se ela ajuda você, mande um Pix do valor que quiser.").font(Tema.corpo(16).weight(.semibold))
                        Text("No app do seu banco, escolha Pix e aponte a câmera para o código. Se preferir, copie o código e cole lá.").font(Tema.corpo(13)).foregroundStyle(Tema.apagado)
                        Button(copiado ? "Código copiado" : "Copiar código Pix") { copiar() }.buttonStyle(BotaoPixel(cor: copiado ? Tema.verde : Tema.elevado, letra: copiado ? Tema.sobreCor : Tema.texto)).padding(.top, 4)
                    }.fixedSize(horizontal: false, vertical: true).frame(width: 330, alignment: .leading)
                }
                .padding(28).caixaPixel()
                Button("Entrar na Trupe") { sair() }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).keyboardShortcut(.defaultAction)
            }
        }
        .foregroundStyle(Tema.texto)
        .background { Button("Entrar na Trupe") { sair() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .opacity(saindo ? 0 : 1)
    }

    private func copiar() { area.clearContents(); copiado = area.setString(pix.codigo, forType: .string) }
    /// O Esc que pulou a animação, apertado duas vezes ou segurado, não pode pular esta tela junto.
    private func sair() {
        guard !saindo, ContinuousClock.now - aberta > .milliseconds(500) else { return }
        if let e = NSApp.currentEvent, e.type == .keyDown, e.isARepeat { return }
        withAnimation(.easeOut(duration: 0.3)) { saindo = true } completion: { entrar() }
    }
}

/// O QR code em quadradinhos inteiros, escuro no claro, com a margem que a câmera precisa.
struct CodigoQR: View {
    let texto: String
    var ponto: CGFloat = 5
    var body: some View {
        let q = Self.quadradinhos(texto), lado = CGFloat(q.count) * ponto
        Canvas { ctx, _ in
            for (y, linha) in q.enumerated() { for (x, cheio) in linha.enumerated() where cheio {
                ctx.fill(Path(CGRect(x: CGFloat(x) * ponto, y: CGFloat(y) * ponto, width: ponto, height: ponto)), with: .color(Tema.fundo))
            } }
        }
        .frame(width: lado, height: lado).padding(ponto * 4).background(Tema.texto)
        .accessibilityElement().accessibilityLabel("QR code do Pix").accessibilityAddTraits(.isImage)
    }

    static func quadradinhos(_ texto: String) -> [[Bool]] {
        let f = CIFilter.qrCodeGenerator(); f.message = Data(texto.utf8); f.correctionLevel = "M"
        guard let i = f.outputImage else { return [] }
        // O filtro já põe um quadradinho de margem em volta: ela sai aqui, e a tela põe a certa.
        let area = i.extent.insetBy(dx: 1, dy: 1), l = Int(area.width), a = Int(area.height)
        guard l > 0, a > 0 else { return [] }
        var px = [UInt8](repeating: 255, count: l * a * 4)
        CIContext(options: [.useSoftwareRenderer: true]).render(i, toBitmap: &px, rowBytes: l * 4, bounds: area, format: .RGBA8, colorSpace: nil)
        return (0..<a).map { y in (0..<l).map { x in px[(y * l + x) * 4] < 128 } }
    }
}

/// O céu da abertura. Parado quando o instante não muda.
enum Estrelas {
    static func pintar(_ ctx: GraphicsContext, _ tam: CGSize, _ t: Double) {
        for i in 0..<90 {
            let x = CGFloat((i * 197) % Int(max(tam.width, 1))), y = CGFloat((i * 131) % Int(max(tam.height, 1)))
            let brilho = (Int(t * 5) + i) % 7 == 0 ? 0.7 : 0.2
            ctx.fill(Path(CGRect(x: x, y: y, width: 3, height: 3)), with: .color(.white.opacity(brilho)))
        }
    }
}
