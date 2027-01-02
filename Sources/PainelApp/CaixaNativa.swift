import AppKit
import SwiftUI

/// Marca quem recebe o teclado sem ser NSText. `soltarTeclado()` solta os dois.
@MainActor protocol CampoDeTexto: NSView {}

/// Mostra uma NSView que continua viva ao trocar de tela: quem a guarda é o dono dela, e a caixa só a empresta.
/// Com uma janelinha por cima, solta o teclado e não o aceita. Quando ela sai, devolve a quem o tinha.
struct CaixaNativa: NSViewRepresentable {
    let vista: NSView
    @Environment(\.isEnabled) private var ligada

    final class Caixa: NSView {
        var ligada = true { didSet { if ligada != oldValue { if ligada { devolver() } else { soltar() } } } }
        /// Quem estava com o teclado quando a janelinha abriu.
        fileprivate weak var tinha: NSView?
        var vista: NSView? {
            didSet {
                guard vista !== oldValue else { return }
                // Ela já pode estar em outra caixa: a tela nova monta antes de a velha sair.
                if oldValue?.superview === self { oldValue?.removeFromSuperview() }
                if let vista { addSubview(vista); ajustar() }
            }
        }
        override func resizeSubviews(withOldSize _: NSSize) { ajustar() }
        /// Sem tamanho ainda, a vista fica como estava: encolher até zero desmancharia as linhas do terminal.
        private func ajustar() { if vista?.superview === self, !bounds.isEmpty { vista?.frame = bounds } }
        override func hitTest(_ p: NSPoint) -> NSView? { ligada ? super.hitTest(p) : nil }
        private func soltar() { if let j = window, let v = j.firstResponder as? NSView, v.isDescendant(of: self) { tinha = v; j.makeFirstResponder(nil) } }
        /// Só se ninguém mais ficou com ele. Depois do desenho: a janelinha ainda está saindo.
        private func devolver() {
            guard let v = tinha else { return }
            tinha = nil
            DispatchQueue.main.async { [weak self, weak v] in
                guard let self, let v, ligada, let j = window, v.isDescendant(of: self), j.firstResponder === j else { return }
                j.makeFirstResponder(v)
            }
        }
    }

    /// `soltarTeclado()` pode chegar antes de a caixa saber da janelinha.
    static func lembrar(_ r: NSResponder?) { if let v = r as? NSView { v.caixa?.tinha = v } }

    func makeNSView(context: Context) -> Caixa { Caixa() }
    func updateNSView(_ c: Caixa, context: Context) { c.vista = vista; c.ligada = ligada }
    static func dismantleNSView(_ c: Caixa, coordinator: ()) { c.vista = nil }
}

extension NSView {
    /// Falso com uma janelinha por cima da caixa onde esta vista está.
    var caixaLigada: Bool { caixa?.ligada ?? true }
    fileprivate var caixa: CaixaNativa.Caixa? { sequence(first: self) { $0.superview }.lazy.compactMap { $0 as? CaixaNativa.Caixa }.first }
}
