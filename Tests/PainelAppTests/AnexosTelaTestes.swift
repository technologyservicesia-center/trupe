import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Arquivos nos canais: escolher, tirar, colar, enviar e abrir de novo.
extension RolagemTestes {
    private func doc(_ m: ModeloPainel, _ nome: String, _ t: String = "conteúdo") throws -> URL {
        let d = m.casa.appending(path: "Documentos"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let u = d.appending(path: nome); try Data(t.utf8).write(to: u); return u.standardizedFileURL
    }
    @Test func anexosVaoComAMensagemEFicamNaConversa() async throws {
        let m = try modelo(canais: 2); m.logado = true; m.abertura = false; let id = m.canais[0].id; m.tela = .canal(id)
        var abertos: [(String, Bool)] = []; m.abrirFora = { abertos.append(($0.lastPathComponent, $1)) }
        let pdf = try doc(m, "Contrato da clínica.pdf"), png = m.casa.appending(path: "Documentos/antes e depois.png"); try gravarImagem(png)
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }; let e = m.estado(id)
        m.anexar([pdf, png, pdf, try doc(m, ".env")], em: id); try await Task.sleep(for: .milliseconds(500)); try foto(h, "anexos-escolhidos")
        #expect(e.anexos.map(\.lastPathComponent) == ["Contrato da clínica.pdf", "antes e depois.png"] && e.recadoAnexo?.contains("Acessos") == true)
        // Só com os arquivos, sem escrever nada, já dá para enviar.
        try await clicar(w, 890, 626); try await esperar { !e.trabalhando && e.itens.count >= 2 }
        #expect(e.anexos.isEmpty && e.recadoAnexo == nil && e.itens[0].texto.isEmpty && e.itens[0].anexos?.map(\.nome) == ["Contrato da clínica.pdf", "antes e depois.png"])
        #expect(e.itens.last?.texto.hasPrefix("Li Contrato-da-clínica.pdf (9), antes-e-depois.png (") == true && e.itens.last?.texto.hasSuffix("na pasta liberada") == true, "\(e.itens.last?.texto ?? "")")
        try await Task.sleep(for: .milliseconds(500)); try foto(h, "anexos-enviados")
        // O original pode sumir: a conversa tem a cópia. Depois de reabrir, continua lá.
        try FileManager.default.removeItem(at: pdf); let l = try #require(e.itens[0].anexos); await m.abrirAnexo(l[0], em: id); #expect(abertos.map(\.0) == ["Contrato-da-clínica.pdf"] && abertos.first?.1 == true)
        await m.abrirAnexo(l[1], em: id); #expect(m.marketing.vendo?.nome == "antes e depois.png"); try await Task.sleep(for: .milliseconds(300)); try foto(h, "anexos-imagem"); m.marketing.vendo = nil
        await m.fecharTudo(); #expect(m.armazem.historico(id).first?.anexos == l)
        // Um programa, uma planilha com macro ou um SVG nunca são abertos, só mostrados na pasta.
        for n in ["instalar.command", "contas.xlsm", "logo.svg"] { let x = try Anexos.guardar([try doc(m, n)], em: m.armazem.anexos(id)); await m.abrirAnexo(x[0], em: id); #expect(abertos.last?.0 == n && abertos.last?.1 == false) }
        m.apagar(id); try await esperar { !FileManager.default.fileExists(atPath: m.armazem.anexos(id).path) }
    }
    /// O arquivo sumiu entre a escolha e o envio: nada vai pela metade, e a pessoa não perde o que escreveu.
    @Test func falhaNoAnexoDevolveAMensagem() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id), a = try doc(m, "a.pdf"), b = try doc(m, "b.pdf")
        m.anexar([a, b], em: id); try FileManager.default.removeItem(at: b)
        let us = e.anexos; e.anexos = []; m.enviar("compare os dois", anexos: us, para: id); #expect(e.trabalhando); try await esperar { !e.trabalhando }
        #expect(e.itens.isEmpty && e.rascunho == "compare os dois" && e.anexos == [a, b] && e.recadoAnexo?.contains("“b.pdf”") == true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: m.armazem.anexos(id).path).isEmpty)
        // Parar durante a cópia também devolve.
        try Data("b".utf8).write(to: b); e.anexos = []; e.rascunho = ""; m.enviar("de novo", anexos: [a, b], para: id); m.parar(id); try await esperar { !e.trabalhando }
        #expect(e.itens.isEmpty && e.rascunho == "de novo" && e.anexos == [a, b])
        // A pasta do canal sumiu: o Claude nem abriu, então os arquivos também voltam, com o motivo na conversa.
        let c = m.canais[0]; m.canais[0] = Canal(titulo: c.titulo, agente: c.agente, pasta: "/nao/existe", modo: c.modo); let novo = m.canais[0].id, n = m.estado(novo)
        m.enviar("e agora", anexos: [a], para: novo); try await esperar { !n.trabalhando }; #expect(n.itens.map(\.tipo) == [.aviso] && n.rascunho == "e agora" && n.anexos == [a])
        #expect(try FileManager.default.contentsOfDirectory(atPath: m.armazem.anexos(novo).path).isEmpty); await m.fecharTudo()
    }
    /// Fechar o app no meio da cópia: o que a pessoa escreveu fica no histórico, e nenhum Claude é aberto.
    @Test func fecharDuranteACopiaNaoPerdeOTexto() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id), u = m.casa.appending(path: "grande.bin"); try Data(count: 80 << 20).write(to: u)
        m.enviar("veja isto", anexos: [u], para: id); #expect(e.itens.first?.anexos?.map(\.nome) == ["grande.bin"]); await m.fecharTudo()
        let h = m.armazem.historico(id); #expect(h.first?.texto == "veja isto" && e.sessao == nil && !e.enviado)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: m.armazem.anexos(id).path))?.isEmpty != false)
        m.enviar("tarde demais", para: id); #expect(!e.itens.contains { $0.texto == "tarde demais" })
    }
    /// Parar devolve na hora, sem esperar a cópia. Um turno que o Claude começou sozinho não faz a mensagem parecer enviada.
    @Test func pararNaCopiaDevolveNaHora() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id, e = m.estado(id), u = m.casa.appending(path: "grande.bin"); try Data(count: 80 << 20).write(to: u); let g = u.standardizedFileURL
        m.enviar("veja isto", anexos: [g], para: id); m.parar(id); #expect(!e.trabalhando && e.itens.isEmpty && e.rascunho == "veja isto" && e.anexos == [g])
        try await esperar { e.enviando == 0 }; #expect(e.rascunho == "veja isto" && e.anexos == [g] && (try? FileManager.default.contentsOfDirectory(atPath: m.armazem.anexos(id).path))?.isEmpty != false)
        e.rascunho = ""; e.anexos = []; let some = try doc(m, "some.pdf"); try FileManager.default.removeItem(at: some)
        m.enviar("de novo", anexos: [some], para: id); e.enviado = true; try await esperar { e.enviando == 0 }
        #expect(e.itens.isEmpty && e.rascunho == "de novo" && e.anexos == [some] && e.recadoAnexo?.contains("“some.pdf”") == true); await m.fecharTudo()
    }
    /// O cofre esperando a autorização da pessoa não prende o fechamento, e o que ela escreveu fica gravado.
    @Test func fecharNaoEsperaOCofre() async throws {
        let m = try modelo(canais: 1, cofre: CofreTeste(atraso: 12)), id = m.canais[0].id; m.acessos = [Acesso(nome: "ACESSO_X", descricao: "")]; m.canais[0].acessos = ["ACESSO_X"]
        m.enviar("texto importante", para: id); try await Task.sleep(for: .milliseconds(100)); let antes = ContinuousClock.now; await m.fecharTudo()
        #expect(ContinuousClock.now - antes < .seconds(9) && m.armazem.historico(id).first?.texto == "texto importante" && m.estado(id).sessao == nil)
    }
    /// Sair da conta não apaga o print que ainda está no campo.
    @Test func sairDaContaMantemOPrintColado() async throws {
        let p = NSPasteboard(name: .init("trupe-sair-\(UUID())")); defer { p.releaseGlobally() }
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        p.clearContents(); p.setData(r.tiffRepresentation, forType: .tiff); let m = try modelo(canais: 1), id = m.canais[0].id, a = AreaDeTransferencia.anexos(p); await m.verificarLogin()
        m.anexar(a, em: id); await m.sair(); #expect(m.estado(id).anexos.count == 1 && FileManager.default.fileExists(atPath: a[0].path)); AreaDeTransferencia.esquecer(a); await m.fecharTudo()
    }
    /// Soltar em qualquer ponto da conversa anexa, inclusive em cima do campo, que escreveria o caminho.
    @Test func soltarNoCampoAnexaEmVezDeEscrever() async throws {
        let m = try modelo(canais: 1), u = try doc(m, "contrato.pdf"); m.logado = true; m.abertura = false; let id = m.canais[0].id, e = m.estado(id); m.tela = .canal(id)
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        /// Quem o macOS escolhe: o que está mais na frente, naquele ponto, entre os que aceitam arquivo.
        func quem(_ v: NSView, _ p: NSPoint) -> NSView? {
            guard !v.isHidden, v.convert(v.bounds, to: nil).contains(p) else { return nil }
            return v.subviews.reversed().lazy.compactMap { quem($0, p) }.first ?? (v.registeredDraggedTypes.contains(.fileURL) ? v : nil)
        }
        for (x, y) in [(500.0, 46.0), (600, 300)] { #expect(quem(h, NSPoint(x: x, y: y)) is AlvoDeArquivos.Alvo, "\(x), \(y)") }
        // O clique continua chegando ao campo.
        try await clicar(w, 500, 626); try await esperar { w.firstResponder is NSTextView }
        let alvo = try #require(quem(h, NSPoint(x: 500, y: 46)) as? AlvoDeArquivos.Alvo), p = NSPasteboard(name: .init("trupe-solta-\(UUID())")); defer { p.releaseGlobally() }
        p.clearContents(); p.writeObjects([u as NSURL]); #expect(alvo.largar(p) && e.anexos == [u] && e.rascunho.isEmpty)
        // Vários recusados: todos aparecem no recado.
        e.anexos = []; m.anexar([try doc(m, ".env"), try doc(m, "senhas.xlsx"), try doc(m, "ok.pdf"), m.casa.appending(path: "Documentos")], em: id)
        #expect(e.anexos.count == 1 && e.recadoAnexo?.components(separatedBy: "\n").count == 3 && e.recadoAnexo?.contains("“senhas.xlsx”") == true)
        try await Task.sleep(for: .milliseconds(300)); try foto(h, "anexos-recusados")
        // Atrás de "Novo canal" ou de uma janelinha, a conversa não recebe nada.
        e.anexos = []; for abre in [{ m.novoCanal = $0 }, { m.configuracoes = $0 }] as [(Bool) -> Void] { abre(true); try await Task.sleep(for: .milliseconds(200)); #expect(!alvo.largar(p) && e.anexos.isEmpty); abre(false); try await Task.sleep(for: .milliseconds(200)) }
        await m.fecharTudo()
    }
    @Test func limiteDeArquivosAvisa() async throws {
        let m = try modelo(canais: 1), id = m.canais[0].id; m.anexar(try (1...23).map { try doc(m, "\($0).txt") }, em: id)
        #expect(m.estado(id).anexos.count == 20 && m.estado(id).recadoAnexo?.contains("20") == true)
    }
    /// ⌘V: arquivo do Finder e print viram anexo; texto continua sendo texto.
    @Test func colarImagemOuArquivoAnexa() async throws {
        let p = NSPasteboard(name: .init("trupe-teste-\(UUID())")); defer { p.releaseGlobally() }
        let m = try modelo(canais: 1), u = try doc(m, "planilha.xlsx"); m.logado = true; m.abertura = false; let id = m.canais[0].id; m.tela = .canal(id)
        p.clearContents(); p.setString("só texto", forType: .string); #expect(!AreaDeTransferencia.temAnexo(p) && AreaDeTransferencia.anexos(p).isEmpty)
        p.clearContents(); p.writeObjects([u as NSURL]); #expect(AreaDeTransferencia.anexos(p).map(\.lastPathComponent) == ["planilha.xlsx"])
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        p.clearContents(); p.setData(r.tiffRepresentation, forType: .tiff)
        let (w, _) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        func vigia(_ v: NSView) -> VigiaCola.Vigia? { (v as? VigiaCola.Vigia) ?? v.subviews.lazy.compactMap(vigia).first }
        let v = try #require(vigia(w.contentView!)); v.area = p; v.ligado = true
        func tecla(_ m: NSEvent.ModifierFlags) throws -> NSEvent { try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)) }
        #expect(!v.colou(try tecla([]))); #expect(v.colou(try tecla(.command)))
        let a = try #require(m.estado(id).anexos.first); #expect(a.lastPathComponent.hasPrefix("Imagem colada ") && a.pathExtension == "png" && NSImage(contentsOf: a) != nil)
        // Esquecer apaga só a imagem colada, nunca um arquivo da pessoa.
        AreaDeTransferencia.esquecer([a, u]); #expect(!FileManager.default.fileExists(atPath: a.path) && FileManager.default.fileExists(atPath: u.path))
        // Com uma janelinha por cima, a tecla é dela.
        m.novoCanal = true; try await Task.sleep(for: .milliseconds(200)); #expect(!v.colou(try tecla(.command)) && m.estado(id).anexos.count == 1); await m.fecharTudo()
    }
}
