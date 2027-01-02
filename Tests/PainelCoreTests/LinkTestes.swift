import Foundation
import Testing
@testable import PainelCore

struct LinkTestes {
    let casa: URL
    init() throws {
        casa = PastaDeTeste.nova("link")
        try FileManager.default.createDirectory(at: casa.appending(path: "falsos"), withIntermediateDirectories: true)
        try LinkVideo.gravarRoteiros(casa: casa)
        try navegador("exit 1")
    }
    func roteiro(_ u: URL, _ corpo: String) throws {
        try Data("#!/bin/bash\n\(corpo)\n".utf8).write(to: u); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
    }
    /// Um yt-dlp de mentira: anota os argumentos e grava onde mandaram.
    func programa(_ corpo: String) throws {
        try roteiro(LinkVideo.pasta(casa: casa).appending(path: "yt-dlp-\(LinkVideo.versao)"), "printf '%s\\n' \"$@\" > \"$HOME/args\"\nwhile [ $# -gt 0 ]; do [ \"$1\" = -P ] && D=\"$2\"; shift; done\n\(corpo)")
    }
    /// O navegador de mentira: recebe o roteiro, o link e a pasta.
    func navegador(_ corpo: String) throws { try roteiro(casa.appending(path: "falsos/node"), "printf '%s\\n' \"$@\" > \"$HOME/navegou\"\nD=\"$3\"\n\(corpo)") }
    func existe(_ n: String) -> Bool { FileManager.default.fileExists(atPath: casa.appending(path: n).path) }
    func baixar(_ link: String = "https://site.com/v/1", limite: Duration = .seconds(20)) async throws -> URL {
        try await LinkVideo.baixar(try #require(LinkVideo.endereco(link)), para: casa.appending(path: "novo"), casa: casa, ambiente: ["HOME": casa.path, "PATH": casa.appending(path: "falsos").path + ":/usr/bin:/bin"], limite: limite)
    }

    @Test(arguments: [("https://www.instagram.com/reel/abc/?igsh=x", "https://www.instagram.com/reel/abc/?igsh=x"), ("  youtu.be/abc \n", "https://youtu.be/abc"), ("HTTP://site.com/a.mp4", "HTTP://site.com/a.mp4"),
                      ("Olha esse vídeo! https://vm.tiktok.com/ZM1/ enviado do TikTok", "https://vm.tiktok.com/ZM1/"), ("(veja em https://youtu.be/abc).", "https://youtu.be/abc")])
    func aceitaOQueOsAplicativosCopiam(_ texto: String, _ link: String) { #expect(LinkVideo.endereco(texto)?.absoluteString == link) }
    @Test(arguments: ["", "   ", "um texto qualquer", "video", "file:///etc/passwd", "javascript:alert(1)", "ftp://site.com/a.mp4", "https://ana:senha@site.com/v", "https://", "http://127.0.0.1:8080/x", "http://192.168.0.1/", "http://127.1/", "http://0x7f.0x1/", "http://[::ffff:127.0.0.1]/", "http://nas.local/v.mp4", "localhost:3000", "https://site..com/"])
    func recusaOQueNaoELink(_ texto: String) { #expect(LinkVideo.endereco(texto) == nil) }

    @Test func linkNaoFechaOComandoDoDiretor() { #expect(LinkVideo.endereco("https://site.com/v'$(touch x)'")?.absoluteString.contains("'") != true && LinkVideo.endereco("https://site.com/d'ouro")?.absoluteString == "https://site.com/d%27ouro") }
    /// Os endereços normais continuam valendo no roteiro, que confere de novo.
    @Test(arguments: ["https://www.instagram.com/reel/abc/?igsh=x", "HTTP://Site.com.br:8080/v", "https://xn--clnica-5va.com/a", "https://clínica.com/a", "https://site.com/a%20b?x=[1]"]) func roteiroAceitaSites(_ link: String) async throws {
        try programa("echo filme > \"$D/video.mp4\""); try FileManager.default.createDirectory(at: casa.appending(path: "novo/.baixando-velho"), withIntermediateDirectories: true)
        _ = try await Executor.rodar(URL(filePath: "/bin/bash"), [LinkVideo.pasta(casa: casa).appending(path: "ver-link").path, link, casa.appending(path: "novo").path], ambiente: ["HOME": casa.path, "PATH": "/usr/bin:/bin"], pasta: casa, limite: .seconds(10))
        // A sobra de uma vez interrompida some.
        #expect(try FileManager.default.contentsOfDirectory(atPath: casa.appending(path: "novo").path) == ["video.mp4"])
    }
    @Test(arguments: [("Quero nesse estilo https://youtu.be/abc, mais curto", "https://youtu.be/abc"), ("https://site.com/v", "https://site.com/v")])
    func achaOLinkNoMeioDoPedido(_ texto: String, _ link: String) { #expect(LinkVideo.noTexto(texto)?.absoluteString == link) }
    @Test(arguments: ["", "Promoção promo.verão com 50% de desconto", "fale em clinica.com.br", "veja http://192.168.0.1/x"]) func pedidoSemLinkNaoAbreNada(_ texto: String) { #expect(LinkVideo.noTexto(texto) == nil) }

    @Test func baixaSoOVideoPedido() async throws {
        try programa("echo filme > \"$D/video.mp4\"; echo capa > \"$D/video.jpg\"; echo x > \"$D/outro.mp4.part\"")
        let v = try await baixar("https://site.com/v?a=1&b=$(touch${IFS}invadiu);x")
        // Só o vídeo sai da pasta temporária, que some.
        #expect(v.lastPathComponent == "video.mp4")
        #expect(try FileManager.default.contentsOfDirectory(atPath: casa.appending(path: "novo").path) == ["video.mp4"])
        let args = try String(contentsOf: casa.appending(path: "args"), encoding: .utf8).split(separator: "\n").map(String.init)
        // O link é o último argumento, depois do "--", e nada dentro dele é executado.
        #expect(args.dropLast().last == "--" && args.last?.hasPrefix("https://site.com/v?a=1") == true && args.contains("--ignore-config") && args.contains("--no-plugin-dirs"))
        #expect(!args.contains { $0.contains("cookies") || $0.contains("exec") } && !existe("navegou") && !existe("invadiu"))
    }
    /// O site não liberou o vídeo: a Trupe abre a página e fotografa.
    @Test func semVideoVemOQueApareceNaPagina() async throws {
        try programa("echo 'ERROR: login required'; exit 1"); try navegador("echo um > \"$D/01.jpg\"; echo dois > \"$D/02.jpg\"; echo TRUPE_TELAS 2")
        let v = try await baixar()
        #expect(v.lastPathComponent == "novo")
        #expect(try FileManager.default.contentsOfDirectory(atPath: v.path).sorted() == ["01.jpg", "02.jpg"])
        let args = try String(contentsOf: casa.appending(path: "navegou"), encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(args.first?.hasSuffix("/navegador.mjs") == true && args[1] == "https://site.com/v/1")
    }
    /// O diretor chama o roteiro direto, com o que a pessoa colou na conversa.
    @Test(arguments: ["http://127.0.0.1:8080/x", "http://192.168.0.1/", "http://roteador.local/", "https://ana:senha@site.com/v", "file:///etc/passwd", "--exec=touch x", "http://localhost/", "http://[::1]/", "http://0x7f.0x1/", "https://site.com.local:80/a", "http://127.0.0.1\\.site.com/", "http://localhost\\.a.com/", "http://NAS.LOCAL/", "http://a b.com/", "http://%31.com/", ""])
    func roteiroRecusaOQueNaoESite(_ link: String) async throws {
        try programa("echo filme > \"$D/video.mp4\"")
        let d = try? await Executor.rodar(URL(filePath: "/bin/bash"), [LinkVideo.pasta(casa: casa).appending(path: "ver-link").path, link, casa.appending(path: "novo").path], ambiente: ["HOME": casa.path, "PATH": "/usr/bin:/bin"], pasta: casa, limite: .seconds(10))
        #expect(!existe("args") && !existe("navegou") && !existe("novo"), "\(String(decoding: d ?? Data(), as: UTF8.self))")
    }
    @Test(arguments: [("ERROR: [Instagram] x: Requested content is not available, rate-limit reached or login required", ErroLink.fechado), ("ERROR: Unsupported URL: https://x.com/", .semVideo),
                      ("ERROR: [generic] Unable to download webpage: Failed to resolve 'x'", .internet), ("[download] v does not pass filter (!is_live & duration<?1800), skipping ..", .longo),
                      ("[download] File is larger than max-filesize (2 bytes > 1 bytes). Aborting.", .longo), ("OSError: [Errno 28] No space left on device", .espaco), ("ERROR: unable to write data: [Errno 27] File too large", .longo), ("ERROR: You have requested merging of multiple formats but ffmpeg is not installed.", .falta), ("ERROR: This video is unavailable", .recusado), ("", .recusado)])
    func explicaPorQueNaoDeu(_ saida: String, _ erro: ErroLink) async throws {
        try programa("echo \"\(saida.replacing("\"", with: ""))\"; exit 1")
        await #expect(throws: erro) { try await baixar() }
        #expect(erro.errorDescription?.isEmpty == false)
    }
    /// Um site que não diz o tamanho não enche o disco.
    @Test func arquivoSemFimPara() async throws {
        try programa("ulimit -f > \"$HOME/teto\"; echo filme > \"$D/video.mp4\""); _ = try await baixar()
        #expect(try String(contentsOf: casa.appending(path: "teto"), encoding: .utf8) == "\(LinkVideo.teto)\n")
        // O limite vale para quem o roteiro chama: passou dele, a gravação para.
        let d = try await Executor.rodar(URL(filePath: "/bin/bash"), ["-c", "ulimit -f 8; yes > \"$F\"; true"], ambiente: ["F": casa.appending(path: "grande").path, "PATH": "/usr/bin:/bin"], pasta: casa, limite: .seconds(10))
        #expect(d.isEmpty)
        #expect(try FileManager.default.attributesOfItem(atPath: casa.appending(path: "grande").path)[.size] as? Int == 8192)
    }
    @Test(arguments: [("https://www.instagram.com/reel/a", "Instagram"), ("https://youtu.be/a", "YouTube"), ("https://vm.tiktok.com/a", "TikTok"), ("https://www.site.com.br/a", "site.com.br"), ("https://falsoinstagram.com/a", "falsoinstagram.com")])
    func dizDeOndeVeio(_ link: String, _ site: String) throws { #expect(LinkVideo.site(try #require(LinkVideo.endereco(link))) == site) }
    @Test func videoComErroNaoVale() async throws {
        try programa("echo meio > \"$D/video.mp4\"; echo 'ERROR: conversão falhou'; exit 1")
        await #expect(throws: ErroLink.recusado) { try await baixar() }
        try programa("sleep 20"); await #expect(throws: ErroLink.demorou) { try await baixar(limite: .milliseconds(300)) }
    }
    /// Baixa de verdade: LINK_REAL="https://..." swift test --filter baixaLinkDeVerdade
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LINK_REAL"] != nil)) func baixaLinkDeVerdade() async throws {
        // Uma casa de teste com o programa de verdade, que já pode estar em LINK_CASA.
        let real = ProcessInfo.processInfo.environment["LINK_CASA"].map { URL(filePath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser
        try LinkVideo.gravarRoteiros(casa: casa)
        try FileManager.default.copyItem(at: LinkVideo.pasta(casa: real).appending(path: "yt-dlp-\(LinkVideo.versao)"), to: LinkVideo.pasta(casa: casa).appending(path: "yt-dlp-\(LinkVideo.versao)"))
        let v = AmbienteClaude.variaveis(casa: FileManager.default.homeDirectoryForCurrentUser, usuario: NSUserName())
        for l in ProcessInfo.processInfo.environment["LINK_REAL"]!.split(separator: " ") {
            let ini = Date(), pasta = casa.appending(path: "r\(UUID())")
            do {
                let u = try await LinkVideo.baixar(try #require(LinkVideo.endereco(String(l))), para: pasta, casa: casa, ambiente: v)
                print("REAL ok:", l, "→", u.path, try FileManager.default.contentsOfDirectory(atPath: pasta.path).count, "arquivos,", Int(Date().timeIntervalSince(ini)), "s")
            } catch { print("REAL não:", l, "→", error.localizedDescription, Int(Date().timeIntervalSince(ini)), "s") }
        }
    }
}
