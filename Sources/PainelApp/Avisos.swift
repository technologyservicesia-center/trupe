import AppKit
import PainelCore
import SwiftUI

/// Um aviso no canto da tela.
struct Aviso: Identifiable, Equatable {
    let id = UUID()
    /// A conversa da Trupe, ou o programa de fora em que o Claude Code roda.
    var conversa: UUID?
    var programa: String?
    let titulo: String, texto: String, origem: String
    let fantasia: Fantasia
    /// Está parado esperando a pessoa.
    let espera: Bool
    /// Quantos segundos ainda fica. Vazio: até a pessoa responder ou fechar.
    var resta: Double?
}

@MainActor @Observable final class EstadoAvisos {
    var lista: [Aviso] = []
    var ajustes = AjustesAvisos()
    /// Só o app de verdade põe uma janela na tela do Mac; nos testes fica vazio.
    @ObservationIgnored var janela: JanelaAvisos?
    @ObservationIgnored var laco: Task<Void, Never>?
    @ObservationIgnored var pasta: DispatchSourceFileSystemObject?
    @ObservationIgnored var mexendo: Task<Void, Never>?
    /// A pessoa usou o Mac há pouco: sem ela, o aviso espera em vez de sumir sem ser visto.
    @ObservationIgnored var presente: @MainActor () -> Bool = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 60 }
    @ObservationIgnored var abrirPrograma: @MainActor (String) -> Void = { EstadoAvisos.trazer(NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.bundleURL) }
    /// O macOS costuma ignorar um pedido de vir para a frente feito por quem está atrás; pelo caminho de abrir um programa, atende.
    static func trazer(_ u: URL?) {
        guard let u else { return }
        let c = NSWorkspace.OpenConfiguration(); c.activates = true; NSWorkspace.shared.openApplication(at: u, configuration: c)
    }
    /// Quantos aparecem de uma vez. Os outros esperam a vez deles, sem se perder.
    static let maximo = 4
    var aVista: ArraySlice<Aviso> { lista.prefix(Self.maximo) }
}

extension ModeloPainel {
    enum Motivo { case terminou, permissao, pergunta, parou, conta }

    private func olhandoPara(_ id: UUID) -> Bool { tela == .canal(id) && podeAnexar && agenda.olhando() && avisos.presente() }

    /// Uma conversa da Trupe terminou ou precisa da pessoa. Quem já está olhando para ela não recebe aviso.
    func avisarNaTela(_ id: UUID, _ motivo: Motivo) {
        guard let c = canal(id), !encerrando, !saindo, !olhandoPara(id) else { return }
        guard avisos.ajustes.ligados else {
            if !NSApplication.shared.isActive { NSApplication.shared.requestUserAttention(motivo == .permissao || motivo == .pergunta ? .criticalRequest : .informationalRequest) }
            return
        }
        let texto = switch motivo {
        case .terminou: "Terminou."
        case .permissao: "Precisa da sua permissão."
        case .pergunta: "Tem uma pergunta para você."
        case .parou: "Parou antes de terminar."
        case .conta: "Precisa que você entre na conta do Claude."
        }
        mostrar(Aviso(conversa: id, titulo: c.titulo, texto: texto, origem: "Trupe", fantasia: fantasia(id), espera: motivo != .terminou, resta: motivo == .permissao || motivo == .pergunta ? nil : 8))
    }
    func avisarDeFora(_ d: Data) {
        guard avisos.ajustes.ligados, !encerrando, let a = AvisoDeFora(d) else { return }
        let origem = a.programa == "Trupe" ? "Terminal da Trupe" : a.programa.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.localizedName } ?? "Claude Code"
        mostrar(Aviso(programa: a.programa, titulo: a.projeto ?? "Claude Code", texto: a.texto, origem: origem, fantasia: .programador, espera: a.espera, resta: 12))
    }
    private func mostrar(_ a: Aviso) {
        let k = avisos
        // Um por conversa, ou por projeto de fora: o novo substitui o anterior.
        k.lista.removeAll { a.conversa != nil ? $0.conversa == a.conversa : $0.conversa == nil && $0.programa == a.programa && $0.titulo == a.titulo }
        k.lista.insert(a, at: 0)
        while k.lista.count > 20 { k.lista.remove(at: k.lista.lastIndex { !$0.espera } ?? k.lista.count - 1) }
        if a.espera, k.ajustes.som, k.janela != nil { NSSound(named: "Glass")?.play() }
        k.janela?.ajustar(k.aVista.count)
        guard k.laco == nil else { return }
        k.laco = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(500)); guard let self, self.passarAvisos(0.5) else { break } }
            self?.avisos.laco = nil
        }
    }
    /// Tira os que já foram vistos, respondidos ou passaram do tempo. Devolve se ainda há algum.
    @discardableResult func passarAvisos(_ passou: Double) -> Bool {
        let k = avisos, conta = k.presente() && k.janela?.mouseEmCima != true
        let vistos = Set(k.aVista.map(\.id)), ficam = k.lista.compactMap { a -> Aviso? in
            if let c = a.conversa {
                if canal(c) == nil || olhandoPara(c) { return nil }
                if a.resta == nil, estado(c).pedidos.isEmpty { return nil }
            }
            guard let r = a.resta, conta, vistos.contains(a.id) else { return a }
            var n = a; n.resta = r - passou; return r > passou ? n : nil
        }
        if ficam != k.lista { k.lista = ficam; k.janela?.ajustar(k.aVista.count) }
        return !ficam.isEmpty
    }
    func fecharAviso(_ a: Aviso) { avisos.lista.removeAll { $0.id == a.id }; avisos.janela?.ajustar(avisos.aVista.count) }
    func abrirAviso(_ a: Aviso) {
        fecharAviso(a)
        if a.conversa == nil, let p = a.programa, p != "Trupe" { avisos.abrirPrograma(p); return }
        if let c = a.conversa { guard canal(c) != nil else { return }; tela = .canal(c) } else if a.programa == "Trupe", salas.codigo { tela = .codigo }
        // As Configurações cobririam a conversa que ela pediu para ver.
        configuracoes = false
        guard avisos.janela != nil else { return }
        NSApplication.shared.activate(); EstadoAvisos.trazer(Bundle.main.bundleURL); Delegado.trazerJanela(NSApplication.shared.windows)
    }

    // MARK: ligar

    /// Só o app de verdade chama: os testes não mostram janela nem mexem na configuração do Claude Code.
    func ligarAvisos() {
        guard avisos.janela == nil else { return }
        avisos.janela = JanelaAvisos(self)
        receberAvisos(); if avisos.ajustes.ligados { combinarComOClaude(true, calado: true) }
    }
    var pastaAvisos: URL { armazem.raiz.appending(path: "avisos") }
    /// Olha a pasta em que o Claude Code de fora deixa os avisos dele.
    func receberAvisos() {
        guard avisos.pasta == nil, (try? ArquivoPrivado.pasta(pastaAvisos)) != nil else { return }
        // Os que chegaram com o app fechado já apareceram pelo macOS.
        for u in arquivosDeAviso() { try? FileManager.default.removeItem(at: u) }
        let f = open(pastaAvisos.path, O_EVTONLY); guard f >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: f, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.lerAvisos() } }
        s.setCancelHandler { close(f) }; s.resume(); avisos.pasta = s
    }
    private func arquivosDeAviso() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: pastaAvisos, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "aviso" }
    }
    func lerAvisos() {
        // Sem poder mostrar, deixa o arquivo lá: o roteiro mostra o aviso comum do macOS.
        guard avisos.ajustes.ligados, !encerrando else { return }
        for u in arquivosDeAviso() {
            let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), d = v?.isRegularFile == true && (v?.fileSize ?? .max) <= 70000 ? try? Data(contentsOf: u) : nil
            // Pegar o arquivo é o que diz ao roteiro que a Trupe cuidou dele.
            guard (try? FileManager.default.removeItem(at: u)) != nil, let d else { continue }
            avisarDeFora(d)
        }
    }
    func ligarAvisos(_ v: Bool) {
        var a = avisos.ajustes; a.ligados = v; guard guardar(a) else { return }
        if !v { avisos.lista = []; avisos.janela?.ajustar(0) }
        combinarComOClaude(v, calado: false)
    }
    func ligarSomDosAvisos(_ v: Bool) { var a = avisos.ajustes; a.som = v; _ = guardar(a) }
    private func guardar(_ a: AjustesAvisos) -> Bool {
        do { try armazem.salvar(a) } catch { aviso = "Não consegui salvar a sua escolha: \(error.localizedDescription)"; return false }
        avisos.ajustes = a; return true
    }
    /// Troca o aviso comum pelo da Trupe em `~/.claude/settings.json`, ou devolve o que estava lá. Um pedido por vez, na ordem dos cliques.
    private func combinarComOClaude(_ v: Bool, calado: Bool) {
        let antes = avisos.mexendo, casa = casa, pasta = pastaAvisos, armazem = armazem
        avisos.mexendo = Task {
            await antes?.value; let ajustes = avisos.ajustes, antigos = ajustes.antigos
            let r = await Task.detached { Result { v ? try GanchoAviso.ligar(casa: casa, pasta: pasta, antigos: antigos) { var a = ajustes; a.antigos = $0; try armazem.salvar(a) } : try { try GanchoAviso.desligar(casa: casa, antigos: antigos); return nil }() } }.value
            switch r {
            case .success(let g): if g != antigos { var a = avisos.ajustes; a.antigos = g; _ = guardar(a) }
            // Ao abrir o app, uma configuração que ele não entende não vira erro na cara da pessoa.
            case .failure(let e): if !calado { aviso = "Os avisos das conversas da Trupe estão \(v ? "ligados" : "desligados"), mas os do Claude Code de fora não mudaram. \(e.localizedDescription)" }
            }
        }
    }
}

// MARK: a janela no canto da tela

/// Fica por cima dos outros programas, sem tirar o teclado de onde a pessoa está escrevendo.
@MainActor final class JanelaAvisos {
    private let painel: NSPanel, miolo: NSView
    init(_ m: ModeloPainel) {
        painel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        painel.level = .statusBar; painel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        painel.isOpaque = false; painel.backgroundColor = .clear; painel.hasShadow = true; painel.hidesOnDeactivate = false
        painel.becomesKeyOnlyIfNeeded = true; painel.isReleasedWhenClosed = false; painel.isExcludedFromWindowsMenu = true
        miolo = PrimeiroClique(rootView: AnyView(PilhaAvisos().environment(m))); painel.contentView = miolo
    }
    var mouseEmCima: Bool { painel.isVisible && painel.frame.contains(NSEvent.mouseLocation) }
    func ajustar(_ n: Int) {
        guard n > 0 else { painel.orderOut(nil); return }
        painel.appearance = NSAppearance(named: UserDefaults.standard.string(forKey: Aparencia.chave) == Aparencia.claro.rawValue ? .aqua : .darkAqua)
        // Na tela em que a pessoa está, que é onde está o mouse.
        let livre = (painel.isVisible ? painel.screen : NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        let t = PilhaAvisos.tamanho(n)
        painel.setFrame(NSRect(x: livre.maxX - t.width - 12, y: livre.maxY - t.height - 12, width: t.width, height: t.height), display: true)
        painel.orderFrontRegardless(); painel.invalidateShadow()
    }
}
/// Um clique basta, mesmo com outro programa na frente.
final class PrimeiroClique: NSHostingView<AnyView> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

struct PilhaAvisos: View {
    @Environment(ModeloPainel.self) private var m
    static let largura: CGFloat = 400, altura: CGFloat = 92, espaco: CGFloat = 10
    static func tamanho(_ n: Int) -> CGSize { CGSize(width: largura, height: CGFloat(n) * altura + CGFloat(max(0, n - 1)) * espaco) }
    var body: some View {
        VStack(spacing: Self.espaco) { ForEach(m.avisos.aVista) { CartaoAviso(aviso: $0).frame(width: Self.largura, height: Self.altura) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).font(Tema.corpo()).foregroundStyle(Tema.texto)
    }
}
struct CartaoAviso: View {
    @Environment(ModeloPainel.self) private var m
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    let aviso: Aviso
    @State private var chegou = false
    var body: some View {
        Button { m.abrirAviso(aviso) } label: {
            HStack(spacing: 14) {
                Bichinho(fantasia: aviso.fantasia, humor: aviso.espera ? .chamando : .feliz, ponto: 3)
                VStack(alignment: .leading, spacing: 6) {
                    Text(aviso.origem).font(Tema.corpo(10)).foregroundStyle(Tema.apagado).lineLimit(1)
                    TituloPixel(aviso.titulo).frame(maxWidth: .infinity, alignment: .leading)
                    Text(aviso.texto).font(Tema.corpo(12)).lineLimit(1)
                }
            }
            .padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            .caixaPixel(Tema.painel, borda: aviso.espera ? Tema.amarelo : Tema.laranja, degrau: 5)
        }
        .buttonStyle(.plain).help("Abrir").accessibilityLabel("\(aviso.origem), \(aviso.titulo). \(aviso.texto)")
        .overlay(alignment: .topTrailing) {
            Button { m.fecharAviso(aviso) } label: { XisPixel().fill(Tema.apagado).frame(width: 10, height: 10).frame(width: 30, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain).help("Fechar").accessibilityLabel("Fechar aviso").padding(4)
        }
        .opacity(chegou ? 1 : 0).offset(x: chegou || semMovimento ? 0 : 60)
        .onAppear { withAnimation(.easeOut(duration: 0.25)) { chegou = true } }
    }
}
