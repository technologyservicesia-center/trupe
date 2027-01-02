import SwiftUI

/// Preenche o quadrado inteiro: o macOS recorta no formato dele. Com cantos próprios ou borda vazia,
/// ele encaixaria o desenho numa moldura cinza. O fundo é o claro: o escuro some num Dock escuro, e o ícone parece menor que os outros.
/// Cada ponto do bichinho tem 48 de 1024: ocupa três quartos, como os vizinhos, e cai em pontos inteiros da tela, sem grade entre eles.
@MainActor func gerar(_ destino: URL) throws {
    let arte = ZStack {
        Tema.fundo.environment(\.colorScheme, .light)
        Canvas { ctx, _ in Bichinho.pintar(Sprite.quadro(.parado, 1), .apresentador, 48, ctx, y: 192) }.frame(width: 768, height: 672)
    }.frame(width: 1024, height: 1024).environment(\.colorScheme, .dark)
    for t in [16, 32, 128, 256, 512] {
        for escala in [1, 2] {
            let r = ImageRenderer(content: arte); r.scale = CGFloat(t * escala) / 1024
            guard let img = r.cgImage, let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { fatalError("ícone") }
            try png.write(to: destino.appending(path: "icon_\(t)x\(t)\(escala == 2 ? "@2x" : "").png"))
        }
    }
}
@main struct Icone { @MainActor static func main() throws { try gerar(URL(filePath: CommandLine.arguments[1])) } }
