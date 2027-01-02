import AppKit
import PainelCore
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

extension ModeloPainel {
    /// Junta à próxima mensagem o que pode ir e diz tudo o que ficou de fora.
    func anexar(_ us: [URL], em id: UUID) {
        let e = estado(id); e.recadoAnexo = Self.juntar(us, a: &e.anexos)
    }
    /// Devolve o que ficou de fora e por quê.
    static func juntar(_ us: [URL], a lista: inout [URL]) -> String? {
        var fora: [String] = []
        for u in us.map({ AreaDeTransferencia.firmar($0).standardizedFileURL }) where !lista.contains(u) {
            if let r = Anexos.recusa(u) { fora.append(r) }
            else if lista.count >= Anexos.maximo { fora.append("Vão até \(Anexos.maximo) arquivos por mensagem."); break }
            else { lista.append(u) }
        }
        return fora.isEmpty ? nil : (fora.prefix(3) + (fora.count > 3 ? ["E mais \(fora.count - 3) não \(fora.count == 4 ? "entrou" : "entraram")."] : [])).joined(separator: "\n")
    }
    /// Um arquivo pode entrar na conversa que está à vista, e não na que ficou atrás de uma janelinha.
    var podeAnexar: Bool { !novoCanal && !algoPorCima }
    /// Imagem e vídeo abrem na Trupe; documento sem macro, no app dele. O resto só aparece na pasta: abrir poderia rodar um programa.
    func abrirAnexo(_ a: Anexo, em id: UUID) async {
        guard let u = Anexos.lugar(a, em: armazem.anexos(id)) else { aviso = "\(Pergunta.citar(a.nome)) não está mais guardado neste canal."; return }
        let t = UTType(filenameExtension: u.pathExtension) ?? .data
        if t.conforms(to: .image) && !t.conforms(to: .svg) || Videos.extensoes.contains(u.pathExtension.lowercased()) { return await ver(a.nome, VersaoVideo(numero: 1, arquivo: u, paginas: [u], chegou: .distantPast)) }
        abrirFora(u, Self.documentos.contains { t.conforms(to: $0) } && !t.identifier.lowercased().contains("macroenabled"))
    }
    private static let documentos: [UTType] = [.pdf, .rtf, .commaSeparatedText, .presentation, .spreadsheet] + ["org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc"].compactMap { UTType($0) }
}

/// O que há para anexar na área de transferência: arquivos copiados no Finder ou uma imagem, como a de um print.
@MainActor enum AreaDeTransferencia {
    nonisolated private static var coladas: URL { FileManager.default.temporaryDirectory.appending(path: "trupe-colados") }
    /// A imagem colada só existe até ser enviada ou tirada: a que vale é a cópia do canal. Arquivos da pessoa nunca são tocados.
    nonisolated static func esquecer(_ us: [URL]) {
        for u in us { let p = u.deletingLastPathComponent(); if p.deletingLastPathComponent().standardizedFileURL.path == coladas.standardizedFileURL.path { try? FileManager.default.removeItem(at: p) } }
    }
    /// A miniatura de print que flutua no canto some logo depois de solta: o arquivo dela é guardado na hora.
    static func firmar(_ u: URL) -> URL {
        guard u.path.contains("/TemporaryItems/") else { return u }
        let d = coladas.appending(path: UUID().uuidString), novo = d.appending(path: u.lastPathComponent)
        guard (try? ArquivoPrivado.pasta(d)) != nil, (try? FileManager.default.copyItem(at: u, to: novo)) != nil else { return u }
        return novo
    }
    /// O que sobrou de quando a Trupe fechou sem enviar.
    nonisolated static func esquecerTudo() { try? FileManager.default.removeItem(at: coladas) }
    /// Texto copiado continua sendo colado como texto.
    static func temAnexo(_ p: NSPasteboard) -> Bool {
        let t = p.types ?? []; return t.contains(.fileURL) || (!t.contains(.string) && (t.contains(.png) || t.contains(.tiff)))
    }
    static func anexos(_ p: NSPasteboard, agora: Date = .now) -> [URL] {
        if let us = p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !us.isEmpty { return us }
        guard temAnexo(p), let png = p.data(forType: .png) ?? p.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) else { return [] }
        let d = coladas.appending(path: UUID().uuidString), hora = agora.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits).locale(Locale(identifier: "pt_BR"))).replacing(":", with: ".")
        let u = d.appending(path: "Imagem colada \(hora).png")
        guard (try? ArquivoPrivado.pasta(d)) != nil, (try? ArquivoPrivado.gravar(png, em: u)) != nil else { return [] }
        return [u]
    }
}

/// ⌘V com um arquivo ou uma imagem copiada anexa, em vez de não fazer nada. Vale enquanto a pessoa escreve na conversa.
struct VigiaCola: NSViewRepresentable {
    let ligado: Bool, anexar: ([URL]) -> Void
    final class Vigia: NSView {
        var ligado = false
        var anexar: ([URL]) -> Void = { _ in }, area = NSPasteboard.general
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.colou(e) == true ? nil : e }
        }
        /// Verdadeiro quando a tecla já foi usada aqui.
        func colou(_ e: NSEvent) -> Bool {
            guard ligado, let window, e.window === window, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, e.charactersIgnoringModifiers?.lowercased() == "v", AreaDeTransferencia.temAnexo(area) else { return false }
            let us = AreaDeTransferencia.anexos(area); if !us.isEmpty { anexar(us) }
            return !us.isEmpty
        }
    }
    func makeNSView(context: Context) -> Vigia { Vigia() }
    func updateNSView(_ v: Vigia, context: Context) { v.anexar = anexar; v.ligado = ligado }
}

/// Recebe os arquivos arrastados para a conversa. Fica por cima de tudo porque o campo de texto, se recebesse, escreveria o
/// caminho em vez de anexar. O clique passa direto.
struct AlvoDeArquivos: NSViewRepresentable {
    let pode: Bool, emCima: (Bool) -> Void, soltar: ([URL]) -> Void
    final class Alvo: NSView {
        var pode = false, emCima: (Bool) -> Void = { _ in }, soltar: ([URL]) -> Void = { _ in }
        override init(frame f: NSRect) { super.init(frame: f); registerForDraggedTypes([.fileURL]) }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func draggingEntered(_ s: any NSDraggingInfo) -> NSDragOperation { emCima(pode); return pode ? .copy : [] }
        override func draggingUpdated(_ s: any NSDraggingInfo) -> NSDragOperation { pode ? .copy : [] }
        override func draggingExited(_ s: (any NSDraggingInfo)?) { emCima(false) }
        override func draggingEnded(_ s: any NSDraggingInfo) { emCima(false) }
        override func performDragOperation(_ s: any NSDraggingInfo) -> Bool { largar(s.draggingPasteboard) }
        func largar(_ p: NSPasteboard) -> Bool {
            guard pode, let us = p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !us.isEmpty else { return false }
            soltar(us); return true
        }
    }
    func makeNSView(context: Context) -> Alvo { Alvo() }
    func updateNSView(_ v: Alvo, context: Context) { v.pode = pode; v.emCima = emCima; v.soltar = soltar }
}

/// Um arquivo com a miniatura e o nome. Com `tirar`, ainda não foi enviado; com `abrir`, já está na conversa.
struct FichaAnexo: View {
    /// Sem `arquivo`, a cópia não está mais lá: fica só o nome.
    let nome: String, arquivo: URL?
    var tirar: (() -> Void)?
    var abrir: (() -> Void)?
    @State private var emCima = false
    var body: some View {
        HStack(spacing: 8) {
            MiniAnexo(arquivo: arquivo)
            Text(nome).font(Tema.corpo(12)).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            if let tirar {
                Button(action: tirar) { XisPixel().fill(Tema.apagado).frame(width: 10, height: 10).padding(6).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Tirar").accessibilityLabel("Tirar \(nome)")
            }
        }
        .padding(.leading, 6).padding(.trailing, tirar == nil ? 10 : 4).frame(height: 40).caixaPixel(Tema.painel, borda: emCima && abrir != nil ? Tema.laranja : Tema.linha, degrau: 3)
        .help(nome).contentShape(Rectangle())
        .modifier(Abre(acao: abrir, nome: nome, emCima: $emCima))
    }
    private struct Abre: ViewModifier {
        let acao: (() -> Void)?, nome: String
        @Binding var emCima: Bool
        func body(content: Content) -> some View {
            if let acao { Button(action: acao) { content }.buttonStyle(.plain).onHover { emCima = $0 }.pointerStyle(.link).accessibilityLabel("Abrir \(nome)") } else { content }
        }
    }
}

/// Os arquivos que vão na próxima mensagem, com o aviso sobre eles e o que foi recusado.
struct AnexosEscolhidos: View {
    @Binding var anexos: [URL]
    @Binding var recado: String?
    @Binding var alto: CGFloat
    var body: some View {
        if !anexos.isEmpty {
            // Até três linhas de arquivos; com mais, rola.
            ScrollView { grade.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alto = $0 } }.rolagemLimpa(Tema.painel).frame(height: min(max(alto, 44), 140))
            Text("O Claude lê o que você anexar, e uma cópia fica guardada até você apagar a conversa. Não ponha dados de paciente.").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true).padding(.leading, 6)
        }
        if let recado { Text(recado).font(Tema.corpo(12)).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true).padding(.leading, 6) }
    }
    private var grade: some View {
        GradeAnexos { ForEach(anexos, id: \.self) { u in FichaAnexo(nome: Canal.nome(u.lastPathComponent), arquivo: u, tirar: { anexos.removeAll { $0 == u }; recado = nil; AreaDeTransferencia.esquecer([u]) }) } }.padding(2)
    }
}

/// A miniatura que o macOS faz de qualquer documento; enquanto ela não vem, uma folha.
private struct MiniAnexo: View {
    let arquivo: URL?
    @State private var imagem: CGImage?
    var body: some View {
        Color.clear.frame(width: 28, height: 28)
            .overlay { if let imagem { Image(decorative: imagem, scale: 1).resizable().scaledToFill() } else { DesenhoIcone(icone: .papel, ponto: 2, cor: Tema.apagado) } }
            .clipped()
            .task(id: arquivo) {
                guard let arquivo else { return }
                let p = QLThumbnailGenerator.Request(fileAt: arquivo, size: CGSize(width: 28, height: 28), scale: 2, representationTypes: .thumbnail)
                imagem = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: p).cgImage
            }
    }
}

/// Os arquivos lado a lado, quantos couberem na linha.
struct GradeAnexos<Conteudo: View>: View {
    @ViewBuilder let conteudo: () -> Conteudo
    var body: some View { LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], alignment: .leading, spacing: 8, content: conteudo) }
}
