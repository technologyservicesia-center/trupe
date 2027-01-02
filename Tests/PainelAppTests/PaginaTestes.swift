import AppKit
import ImageIO
@testable import PainelCore
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import PainelApp

/// As fotos da página do GitHub. Só rodam com PAGINA=<pasta>: pessoas, projetos e números são inventados, e nada do Mac de quem roda aparece.
extension RolagemTestes {
    private nonisolated static var pasta: String? { ProcessInfo.processInfo.environment["PAGINA"] }
    private func respirar(_ ms: Int = 500) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    /// Com o dobro de pontos, para a letra ficar nítida numa tela boa.
    private func ampliada(_ v: NSView) throws -> NSBitmapImageRep {
        let b = v.bounds.size
        let r = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width) * 2, pixelsHigh: Int(b.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        r.size = b; return try imagem(v, em: r)
    }
    private func tirar(_ v: NSView, _ nome: String) throws {
        try ampliada(v).representation(using: .png, properties: [:])!.write(to: URL(filePath: "\(try #require(Self.pasta))/\(nome).png"))
    }
    /// O elenco da página: cada conversa com seu projeto e seu personagem.
    private func elenco(_ m: ModeloPainel) {
        m.logado = true; m.abertura = false
        m.canais = [("Loja de discos", "loja", Fantasia.dj), ("Site da padaria", "padaria", .chef), ("App de receitas", "receitas", .viking), ("Gastos da casa", "gastos", .rei), ("Aulas de história", "aulas", .mago),
                    ("Viagem de férias", "viagem", .astronauta), ("Jogo da memória", "memoria", .ninja), ("Álbum da família", "album", .detetive), ("Horta no quintal", "horta", .cowboy)].enumerated().map { i, t in
            var c = Canal(titulo: t.0, agente: t.1, pasta: "/tmp/\(t.1)"); c.fantasia = t.2.rawValue; c.atualizado = Date().addingTimeInterval(Double(-i) * 4000); return c
        }
    }
    private func app(_ tela: (ModeloPainel) -> Tela, _ antes: (ModeloPainel) throws -> Void = { _ in }, tema: ColorScheme = .dark) async throws -> (ModeloPainel, NSWindow, NSView) {
        let m = try modelo(canais: 0); elenco(m); m.tela = tela(m); try antes(m); await m.lerUso()
        let (w, h) = try await janela(Raiz().environment(m), 1280, 800, tema: tema); return (m, w, h)
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaAbertura() async throws {
        let (w, h) = try await janela(Abertura(pix: nil) {}.ignoresSafeArea(), 1240, 400); defer { w.close() }; let recorte = CGRect(x: 160, y: 0, width: 920, height: h.bounds.height)
        try await respirar(200); try await apertarPular(w)
        let u = URL(filePath: "\(try #require(Self.pasta))/abertura.gif"), inicio = ContinuousClock.now; var quadros: [(CGImage, Double)] = [], antes = 0.0
        while true {
            let t = Double((ContinuousClock.now - inicio).components.attoseconds) / 1e18 + Double((ContinuousClock.now - inicio).components.seconds); if t > 2.9 { break }
            // O canto do botão Pular fica de fora.
            if let i = try ampliada(h).cgImage?.cropping(to: recorte.applying(.init(scaleX: 2, y: 2))) { quadros.append((i, max(t - antes, 0.04))); antes = t }
            try await Task.sleep(for: .milliseconds(45))
        }
        // Abre com o elenco completo: quem vê a animação parada não encontra o palco vazio.
        quadros.insert((try #require(quadros.last).0, 1.6), at: 0)
        let d = try #require(CGImageDestinationCreateWithURL(u as CFURL, UTType.gif.identifier as CFString, quadros.count, nil))
        CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (n, q) in quadros.enumerated() { CGImageDestinationAddImage(d, q.0, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: n == quadros.count - 1 ? 4 : q.1]] as CFDictionary) }
        #expect(CGImageDestinationFinalize(d) && quadros.count > 15)
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaConversas() async throws {
        for (tema, nome) in [(ColorScheme.dark, "conversa"), (.light, "tema-claro")] {
            let (m, w, h) = try await app({ .canal($0.canais[0].id) }, { m in
                let e = m.estado(m.canais[0].id), p = "~/Projetos/loja"
                e.itens = [ItemConversa(.pessoa, "O total do pedido sai errado quando tem desconto. Conserta e testa para mim?"), ItemConversa(.ferramenta, "Read", detalhe: "\(p)/src/total.ts", passo: "1"), ItemConversa(.ferramenta, "Edit", detalhe: "\(p)/src/total.ts", passo: "2"),
                           ItemConversa(.ferramenta, "Bash", detalhe: "Rodar os testes da loja", passo: "3"),
                           ItemConversa(.claude, "Achei: o desconto era tirado de cada item, e não da soma.\n\nCorrigi a conta e criei um teste para isso não voltar. Os 12 testes passaram."), ItemConversa(.pessoa, "Perfeito. Grava uma versão no Git.")]
                e.trabalhando = true; e.pedidos = [PedidoPermissao(id: "p", ferramenta: "Bash", entrada: .objeto(["command": .texto("git commit -am \"Desconto no total\""), "description": .texto("Gravar uma versão com o conserto")]), sempre: false)]
                m.estado(m.canais[1].id).trabalhando = true
            }, tema: tema)
            try await respirar(800); try tirar(h, nome); w.close(); await m.fecharTudo()
        }
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaWorld() async throws {
        let (m, w, h) = try await app({ _ in .mundo }, { m in for i in [0, 1, 2, 4, 6] { m.estado(m.canais[i].id).trabalhando = true } }); defer { w.close() }
        try await respirar(400); try await apertarPular(w); try await respirar(3500); try tirar(h, "world"); await m.fecharTudo()
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaCodigo() async throws {
        let (m, e, w, h) = try await abrirLoja(1280, 800, claro: false), f = e.ferramentas; elenco(m); await m.lerUso()
        let gente = ["Bia", "José", "Clara", "Davi", "Elisa", "Fábio", "Gabi", "Heitor", "Iara", "João", "Lia"].enumerated().map { "when \($0) then '\($1)'" }.joined(separator: " ")
        try rodarNaLoja("/usr/bin/sqlite3", ["dados/loja.db"], e.pasta, "update pedidos set cliente = case id % 11 \(gente) end, total = 35 + (id * 37) % 160;")
        let src = try #require(e.linhas.lazy.compactMap { if case .item(let i, _) = $0.tipo, i.nome == "src" { i } else { nil } }.first); e.alternar(src)
        m.abrirArquivo(e.pasta.appending(path: "src/servidor.js"), em: e); m.abrirArquivo(e.pasta.appending(path: "src/total.ts"), em: e); try await esperarLoja("o arquivo") { e.documento?.lugar == "src/total.ts" }
        m.alternarTerminal(e); try await respirar(700)
        // O zsh sem ajustes mostra o nome do Mac: aqui, só o do projeto.
        let t = try #require(e.terminalAtual); t.tela.send(txt: "PS1='loja %% '; clear\r"); try await respirar(400); t.tela.send(txt: "git log --oneline\r"); try await respirar(400); t.tela.send(txt: "ls\r"); try await respirar(700); try tirar(h, "codigo")
        m.alternarTerminal(e)
        f.atual = .git; try await esperarLoja("o git") { f.git != nil && f.diferencas != nil }; f.mudanca = "src/total.ts"; await f.lerDiferenca(); try await respirar(600); try tirar(h, "git")
        f.atual = .containers; try await esperarLoja("o docker") { f.registros != nil }; try await respirar(600); try tirar(h, "containers")
        f.atual = .banco; let u = try #require(f.retrato.arquivosBanco.first); await f.abrirBanco(u); f.tabela = "d \(u.path) pedidos"; try await esperarLoja("os dados") { f.dados != nil }; try await respirar(600); try tirar(h, "banco")
        await fecharLoja(m, w)
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaRotas() async throws {
        let s = try await ServidorDeTeste { _ in .texto(#"{"pedidos":[{"id":1,"cliente":"Bia","disco":"Samba de Verão","total":120.50,"pago":true},{"id":2,"cliente":"José","disco":"Forró das Seis","total":80,"pago":false}],"pagina":1}"#, 200, ["Content-Type": "application/json"]) }
        let (m, e, w, h) = try await abrirLoja(1280, 800, claro: false), f = e.ferramentas, r = e.rotas; elenco(m); await m.lerUso()
        f.atual = .rotas; try await esperarLoja("as rotas") { f.rotas != nil && r.chave != nil }; let g = try #require(f.rotas?.first { EstadoRotas.chave($0) == "GET /api/pedidos" }); f.rota = g.id; r.mostrar(g); r.endereco = s.endereco
        m.rodarRota(g, em: r); m.pergunta?.fazer(); m.fecharPergunta(); try await respirar(1500); r.endereco = "http://localhost:3000"; try await respirar(); try tirar(h, "rotas"); await fecharLoja(m, w)
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaMarketing() async throws {
        let (m, w, h) = try await app({ _ in .marketing }, { m in
            m.marketing.vista = 0; m.marketing.aba = .carrossel
            let cores: [Color] = [.init(red: 0.93, green: 0.38, blue: 0.30), .init(red: 0.16, green: 0.45, blue: 0.40), .init(red: 0.95, green: 0.72, blue: 0.25), .init(red: 0.24, green: 0.32, blue: 0.62), .init(red: 0.62, green: 0.30, blue: 0.52), .init(red: 0.20, green: 0.20, blue: 0.24)]
            for (i, t) in ["Pão de fermentação natural", "Cinco discos para ouvir hoje", "Como montar uma horta", "Receita de domingo", "Férias sem correria", "Aprenda história brincando", "O que plantar em janeiro", "Bolo de fubá da vó", "Vinil para iniciantes", "Mala pequena, viagem grande", "Jogos para a família", "Café coado perfeito"].enumerated() {
                for n in 1...3 {
                    let r = ImageRenderer(content: VStack(alignment: .leading, spacing: 18) {
                        Text("\(n)/3").font(.system(size: 22, weight: .bold)).opacity(0.7); Spacer(); Text(t).font(.system(size: 54, weight: .heavy)); Rectangle().frame(width: 90, height: 8); Text("Arraste para o lado").font(.system(size: 22, weight: .medium)).opacity(0.8)
                    }.foregroundStyle(i % 6 == 2 ? .black : .white).padding(44).frame(width: 540, height: 675, alignment: .leading).background(cores[i % 6].gradient))
                    let u = m.casa.appending(path: "EDIT-IA-PRO/VIDEOS/LOTE/_ENTREGA/27-carrosseis/\(t.lowercased().replacing(" ", with: "-").replacing(",", with: ""))/\(n).png"); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try NSBitmapImageRep(cgImage: #require(r.cgImage)).representation(using: .png, properties: [:])!.write(to: u)
                }
            }
        }); defer { w.close() }
        await m.prepararMac(); try await esperar { m.marketing.opcoes.count == 12 }; m.marketing.extras = "Um carrossel sobre a feira de discos de sábado, com três telas"; try await respirar(1500); try tirar(h, "marketing"); await m.fecharTudo()
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaTarefasEFaxina() async throws {
        let (m, w, h) = try await app({ _ in .tarefas }, { m in
            for (n, p, r, quando) in [("Resumo da semana", "Leia o que mudou nos projetos e escreva um resumo curto.", "loja", Repeticao.semana), ("Fechar o caixa do dia", "Some as vendas de hoje e compare com ontem.", "loja", .dia), ("Ver se o site está no ar", "Abra o site da padaria e avise se algo falhar.", "padaria", .hora),
                                      ("Ideias de post", "Sugira três posts para a padaria.", "padaria", .uteis), ("Conferir os testes", "Rode os testes e conte o que falhou.", "receitas", .dia), ("Lista de compras", "Monte a lista com as receitas da semana.", "receitas", .semana)] {
                try FileManager.default.createDirectory(at: m.pastaProjetos.appending(path: r), withIntermediateDirectories: true); #expect(m.guardarTarefa(RascunhoTarefa(nome: n, pedido: p, projeto: r, repete: quando)) == nil)
            }
        }); defer { w.close() }
        try await respirar(700); try tirar(h, "tarefas")
        m.tela = .faxina; try await respirar(900); try await apertarPular(w); func dias(_ n: Double) -> Date { Date().addingTimeInterval(-n * 86400) }
        m.faxina.achados = [(TipoLixo.instaladores, "Editor de fotos.dmg", 412, 120.0), (.instaladores, "Impressora.pkg", 96, 210), (.projetos, "receitas · node_modules", 684, 45), (.projetos, "memoria · .build", 1310, 62), (.pacotes, "Pacotes do npm", 902, 12), (.caches, "Navegador", 538, 20), (.registros, "Registros antigos", 147, 90), (.incompletos, "video-das-ferias.mp4.download", 266, 33)]
            .map { Achado(tipo: $0.0, nome: $0.1, alvo: .arquivo(m.casa.appending(path: "nao-existe/\($0.1)")), tamanho: Int64($0.2) * 1_000_000, usado: dias($0.3)) }
        try await respirar(900); try tirar(h, "faxina"); await m.fecharTudo()
    }

    @Test(.enabled(if: pasta != nil), .telaAcesa) func paginaDoacao() async throws {
        let (w, h) = try await janela(TelaDoacao(pix: #require(Doacao.pix)) {}.cenaNoturna().ignoresSafeArea(), 960, 560); defer { w.close() }; try await respirar(); try tirar(h, "doacao")
    }
}
