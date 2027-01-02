import Foundation
import Testing
@testable import PainelCore

struct VideosTestes {
    let casa: URL
    init() throws {
        casa = PastaDeTeste.nova("videos")
        try FileManager.default.createDirectory(at: casa, withIntermediateDirectories: true)
    }
    func criar(_ caminho: String, _ texto: String = "x", dia: Double = 1) throws {
        let u = casa.appending(path: caminho)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(texto.utf8).write(to: u)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: dia * 86400)], ofItemAtPath: u.path)
    }

    @Test(arguments: [("19-receita-de-bolo-v3-1.25x-leve", "19-receita-de-bolo", 3, true), ("25-animacao-gato-v7-voz-mais-leve-leve", "25-animacao-gato", 7, true), ("21-passeio-completo-1.25x", "21-passeio-completo", 1, false),
                      ("01-coracao", "01-coracao", 1, false), ("festa-verao", "festa-verao", 1, false)])
    func separaVersaoDoNome(_ nome: String, _ base: String, _ versao: Int, _ leve: Bool) {
        let s = Videos.separar(nome); #expect(s.base == base && s.versao == versao && s.leve == leve)
    }
    @Test func umCartaoPorVideoNaVersaoMaisNova() throws {
        let e = "EDIT-IA-PRO/VIDEOS/LOTE/_ENTREGA/"
        for (n, d) in [("01-coracao.mp4", 1.0), ("01-coracao-leve.mp4", 1), ("02-agenda-cheia.mp4", 5), ("02-agenda-cheia-v2.mp4", 6), ("02-agenda-cheia-v2-leve.mp4", 6), ("02-agenda-cheia-v10-leve.mp4", 7), ("notas.txt", 9), (".oculto.mp4", 9)] { try criar(e + n, dia: d) }
        try criar("EDIT-IA-PRO/VIDEOS/LOTE/02-agenda/projeto.json")
        let m = Videos.modelos(casa: casa)
        #expect(m.map(\.nome) == ["Agenda cheia", "Coracao"])
        #expect(m.map(\.arquivo.lastPathComponent) == ["02-agenda-cheia-v10-leve.mp4", "01-coracao-leve.mp4"])
        #expect(m[0].projeto?.lastPathComponent == "02-agenda" && m[1].projeto == nil)
        // Excluir leva as versões e as cópias leves junto, e nada além delas.
        #expect(m[0].arquivos.map(\.lastPathComponent) == ["02-agenda-cheia-v10-leve.mp4", "02-agenda-cheia-v2-leve.mp4", "02-agenda-cheia-v2.mp4", "02-agenda-cheia.mp4"] && m[1].arquivos.map(\.lastPathComponent) == ["01-coracao-leve.mp4", "01-coracao.mp4"])
        #expect(m[0].versao.paginas == [m[0].arquivo])
        #expect(Videos.modelos(casa: casa.appending(path: "nada")).isEmpty)
    }
    /// Entre uma versão e outra o nome muda; o número do vídeo, não.
    @Test func nomeQueMudouNaoRepeteOVideo() throws {
        let e = "EDIT-IA-PRO/VIDEOS/LOTE/_ENTREGA/"
        for (n, d) in [("24-viagem-previa.mp4", 1.0), ("24-viagem.mp4", 2), ("24-viagem-historia-completa.mp4", 3), ("24-viagem-historia-completa-leve.mp4", 3), ("28-realista-AMOSTRA-v5.mp4", 4), ("28-castelo-realista.mp4", 5), ("2-outro.mp4", 1), ("sem-numero.mp4", 1), ("sem-nada.mp4", 1), ("2026-12-01-festa.mp4", 0.2), ("2026-11-01-natal.mp4", 0.1)] { try criar(e + n, dia: d) }
        try criar("EDIT-IA-PRO/VIDEOS/OUTRO/_ENTREGA/24-de-outro-lote.mp4", dia: 0.5)
        #expect(Videos.modelos(casa: casa).map(\.arquivo.lastPathComponent) == ["28-castelo-realista.mp4", "24-viagem-historia-completa-leve.mp4", "sem-numero.mp4", "sem-nada.mp4", "2-outro.mp4", "24-de-outro-lote.mp4", "2026-12-01-festa.mp4", "2026-11-01-natal.mp4"])
    }
    @Test func preparaPastaSemMexerNosOriginais() throws {
        try criar("Meu vídeo; rm -rf $HOME.MOV", "filme"); try criar("a/Logo Nova.png", "um"); try criar("b/Logo Nova.png", "dois")
        let raiz = Videos.pasta(casa: casa); #expect(raiz.path.hasSuffix("Movies/Trupe"))
        let hoje = Date(timeIntervalSince1970: 1_798_500_000)
        func novo() throws -> (pasta: URL, referencia: URL?) {
            try Videos.preparar(titulo: "Promoção de Verão: 50%!", em: raiz, modelo: nil, enviado: casa.appending(path: "Meu vídeo; rm -rf $HOME.MOV"), extras: "  Pôr a logo no fim ",
                                materiais: [casa.appending(path: "a/Logo Nova.png"), casa.appending(path: "b/Logo Nova.png")], hoje: hoje)
        }
        let n = try novo(), p = n.pasta, r = try #require(n.referencia)
        #expect(p.lastPathComponent.wholeMatch(of: /2026-12-2[0-9]-promocao-de-verao-50/) != nil && r.lastPathComponent == "referencia.mov")
        #expect(try String(contentsOf: r, encoding: .utf8) == "filme" && FileManager.default.fileExists(atPath: casa.appending(path: "Meu vídeo; rm -rf $HOME.MOV").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.appending(path: "material").path).sorted() == ["logo-nova-2.png", "logo-nova.png"])
        let t = try String(contentsOf: p.appending(path: "pedido.md"), encoding: .utf8)
        #expect(t.contains("Pôr a logo no fim") && t.contains("`material/logo-nova-2.png`") && t.contains(r.path) && !t.contains("rm -rf"))
        // Outro vídeo com o mesmo nome, no mesmo dia, ganha a própria pasta.
        #expect(try novo().pasta.lastPathComponent == p.lastPathComponent + "-2")
    }
    /// Um pedido pode vir sem referência, com imagens tiradas de um link ou com um link que não abriu.
    @Test func pedidoDizOTipoEAReferencia() throws {
        let raiz = casa.appending(path: "novos"), link = URL(string: "https://site.com/p/1")
        func ler(_ p: URL) throws -> String { try String(contentsOf: p.appending(path: "pedido.md"), encoding: .utf8) }
        let livre = try Videos.preparar(titulo: "Livre", tipo: .post, em: raiz, modelo: nil, enviado: nil, extras: "Dia do padeiro", materiais: [])
        var t = try ler(livre.pasta)
        #expect(livre.referencia == nil && t.contains("- Peça: post") && t.contains("nenhuma, siga as preferências") && t.contains("pronto/v1.png") && t.contains("Dia do padeiro"))
        try criar("veio/1.png"); try criar("veio/2.jpg"); try criar("veio/pagina.html"); try criar("veio/.oculto.png")
        let telas = try Videos.preparar(titulo: "Telas", tipo: .carrossel, em: raiz, modelo: nil, enviado: casa.appending(path: "veio"), link: link, extras: "", materiais: [])
        t = try ler(telas.pasta)
        #expect(telas.referencia?.lastPathComponent == "referencia" && t.contains("- Peça: carrossel") && t.contains("pronto/v1/") && t.contains("<https://site.com/p/1>") && !t.contains("não conseguiu abrir"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: telas.pasta.appending(path: "referencia").path).sorted() == ["1.png", "2.jpg"])
        let fechado = try Videos.preparar(titulo: "Fechado", em: raiz, modelo: nil, enviado: nil, link: link, falhou: "o site pede login", extras: "", materiais: [])
        t = try ler(fechado.pasta)
        #expect(fechado.referencia == nil && t.contains("- Peça: vídeo") && t.contains("não conseguiu abrir (o site pede login). Dê um jeito de ver") && t.contains("<https://site.com/p/1>"))
    }
    /// As conversas criadas antes do carrossel não dizem o tipo.
    @Test func pecaAntigaEVideo() throws {
        #expect(try JSONDecoder().decode(PedidoVideo.self, from: Data(#"{"referencia":"a","arquivo":"b"}"#.utf8)) == PedidoVideo(referencia: "a", arquivo: "b"))
        let p = PedidoVideo(referencia: "a", arquivo: "b", tipo: .post); #expect(try JSONDecoder().decode(PedidoVideo.self, from: JSONEncoder().encode(p)) == p)
    }
    @Test func carrosselViraUmCartaoSo() throws {
        let e = "EDIT-IA-PRO/VIDEOS/LOTE/"
        // O mesmo carrossel em dois conjuntos: vale o mais novo. A ordem é a do número, e não a do alfabeto.
        for i in 1...3 { try criar("\(e)_ENTREGA/carrosseis-antigos/gestao/\(i).png", dia: 1) }
        for i in 1...11 { try criar("\(e)_ENTREGA/27-carrosseis/gestao/\(i).png", dia: 5) }
        for i in 1...2 { try criar("\(e)_ENTREGA/27-carrosseis/agenda-cheia/\(i).jpg", dia: 4) }
        try criar("\(e)_ENTREGA/27-carrosseis/LEIAME.txt"); try criar("\(e)_ENTREGA/capas/1.png", dia: 9); try criar("\(e)27-carrosseis-html/base.html"); try criar("\(e)_ENTREGA/01-video.mp4", dia: 4.5)
        let m = Videos.modelos(casa: casa)
        #expect(m.map(\.nome) == ["Gestao", "Video", "Agenda cheia"] && m.map(\.tipo) == [.carrossel, .video, .carrossel])
        #expect(m[0].arquivos.map { $0.pathComponents.suffix(2).joined(separator: "/") } == ["27-carrosseis/gestao", "carrosseis-antigos/gestao"] && m[0].versao.paginas.count == 11)
        #expect(m[0].arquivo.path.contains("27-carrosseis/gestao") && m[0].projeto?.lastPathComponent == "27-carrosseis-html")
        #expect(Videos.paginas(m[0].arquivo).map(\.lastPathComponent) == (1...11).map { "\($0).png" })
    }
    /// Um carrossel que guarda outro dentro: excluir o de fora não pode levar o de dentro.
    @Test func carrosselComOutroDentroSoPerdeAsTelas() throws {
        let e = "EDIT-IA-PRO/VIDEOS/LOTE/_ENTREGA/fora/"
        for i in 1...2 { try criar("\(e)\(i).png", dia: 2); try criar("\(e)dentro/\(i).png", dia: 1) }
        let m = Videos.modelos(casa: casa); #expect(m.map(\.nome) == ["Fora", "Dentro"])
        #expect(m[0].arquivos.map(\.lastPathComponent) == ["1.png", "2.png"] && m[1].arquivos.map(\.lastPathComponent) == ["dentro"])
    }
    /// Um texto guardado junto das telas não vai para a Lixeira sem a pessoa saber.
    @Test func carrosselComOutroArquivoSoPerdeAsTelas() throws {
        let e = "EDIT-IA-PRO/VIDEOS/LOTE/_ENTREGA/27-rede/padaria/"; for i in 1...2 { try criar("\(e)\(i).png", dia: 2) }; try criar("\(e).DS_Store")
        #expect(Videos.modelos(casa: casa)[0].arquivos.map(\.lastPathComponent) == ["padaria"])
        let antes = Videos.modelos(casa: casa)[0]; try criar("\(e)legenda.docx"); #expect(Videos.modelos(casa: casa)[0].arquivos.map(\.lastPathComponent) == ["1.png", "2.png"] && Videos.modelos(casa: casa)[0] != antes)
    }
    /// Post é uma imagem; carrossel é uma pasta. O que for de outro tipo não conta como versão.
    @Test func versoesDeImagemEDePasta() async throws {
        for n in ["v1.png", "v2.jpg", "v3.mp4", "v4/1.png", "v4/2.png", "v5/leia.txt", "v6/1.png"] { try criar("p/pronto/\(n)", dia: 20_000); try await Task.sleep(for: .milliseconds(5)) }
        let p = casa.appending(path: "p"), c = Videos.versoes(em: p, tipo: .carrossel)
        #expect(Videos.versoes(em: p, tipo: .post).map(\.numero) == [1, 2] && Videos.versoes(em: p).map(\.numero) == [3])
        #expect(c.map(\.numero) == [4, 6] && c[0].paginas.map(\.lastPathComponent) == ["1.png", "2.png"])
        // Uma tela ainda sendo gravada segura o carrossel inteiro.
        try Data("x".utf8).write(to: p.appending(path: "pronto/v6/2.png")); #expect(Videos.versoes(em: p, tipo: .carrossel).map(\.numero) == [4])
        var foram: [String] = []
        #expect(Videos.deixarSoAFinal(Videos.versoes(em: p, tipo: .carrossel, agora: Date().addingTimeInterval(5))) { foram.append($0.lastPathComponent); try FileManager.default.removeItem(at: $0) }.map(\.numero) == [6] && foram == ["p-v4"])
        #expect(Videos.deixarSoAFinal(Videos.versoes(em: p, tipo: .post)) { foram.append($0.lastPathComponent) }.map(\.numero) == [2] && foram.last == "p-v1.png")
    }
    @Test func nomeLongoOuSemTipoNaoSome() throws {
        let h = String(repeating: "a1", count: 20)
        #expect(Videos.limpo(h + " (1)") == h && Videos.limpo(h + h) == h && Videos.limpo("???") == "video" && Videos.limpo("uma frase comprida que passa muito do limite") == "uma-frase-comprida-que-passa-muito-do")
        try criar("ok.mp4"); try criar("\(h) (1).png"); try criar("LEIAME")
        let p = try Videos.preparar(titulo: "X", em: casa.appending(path: "novos"), modelo: nil, enviado: casa.appending(path: "ok.mp4"), extras: "", materiais: [casa.appending(path: "\(h) (1).png"), casa.appending(path: "LEIAME")]).pasta
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.appending(path: "material").path).sorted() == ["\(h).png", "leiame"])
    }
    @Test func falhaNoMeioNaoDeixaPastaPelaMetade() throws {
        try criar("ok.mp4")
        let raiz = casa.appending(path: "novos")
        #expect(throws: (any Error).self) { try Videos.preparar(titulo: "X", em: raiz, modelo: nil, enviado: casa.appending(path: "ok.mp4"), extras: "", materiais: [casa.appending(path: "sumiu.png")]) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: raiz.path).isEmpty)
    }
    /// A cópia tem o nome da peça, e nada que já está em Downloads é trocado.
    @Test func baixaComONomeDaPeca() throws {
        let raiz = PastaDeTeste.nova("baixar"), fm = FileManager.default, p = raiz.appending(path: "pronto/v2"), d = raiz.appending(path: "Downloads"); defer { try? fm.removeItem(at: raiz) }
        try fm.createDirectory(at: p, withIntermediateDirectories: true); for i in 1...3 { try Data("tela \(i)".utf8).write(to: p.appending(path: "\(i).png")) }; try Data("rascunho".utf8).write(to: p.appending(path: "notas.txt"))
        let u = raiz.appending(path: "pronto/v1.MP4"); try Data("vídeo".utf8).write(to: u)
        let v = VersaoVideo(numero: 1, arquivo: u, paginas: [u], chegou: .now), c = VersaoVideo(numero: 2, arquivo: p, paginas: Videos.paginas(p), chegou: .now)
        #expect(try ["Agenda cheia", "Agenda cheia", "../a/b:c", " .\u{202E}\n", String(repeating: "é", count: 400)].map { try Videos.baixar(v, nome: $0, para: d).lastPathComponent } == ["Agenda cheia.mp4", "Agenda cheia 2.mp4", "-a-b-c.mp4", "Criação da Trupe.mp4", String(repeating: "é", count: 90) + ".mp4"])
        let x = try Videos.baixar(c, nome: "Três sinais", para: d), y = try Videos.baixar(c, nome: "Três sinais", para: d); #expect(x.lastPathComponent == "Três sinais" && y.lastPathComponent == "Três sinais 2")
        #expect(try fm.contentsOfDirectory(atPath: x.path).sorted() == ["1.png", "2.png", "3.png"] && String(contentsOf: x.appending(path: "2.png"), encoding: .utf8) == "tela 2" && fm.fileExists(atPath: u.path))
        // Uma tela que sumiu no meio não deixa uma pasta pela metade.
        try fm.removeItem(at: p.appending(path: "3.png")); let antes = try fm.contentsOfDirectory(atPath: d.path).count
        #expect(throws: (any Error).self) { try Videos.baixar(c, nome: "Outro", para: d) }; #expect(try fm.contentsOfDirectory(atPath: d.path).count == antes)
        // A pasta inteira saiu do lugar: não pode dizer que deu certo.
        #expect(throws: (any Error).self) { try Videos.baixar(VersaoVideo(numero: 2, arquivo: p, paginas: [], chegou: .now), nome: "Outro", para: d) }; #expect(try fm.contentsOfDirectory(atPath: d.path).count == antes)
    }
    @Test func soVersoesProntas() throws {
        for (n, t) in [("v1.mp4", "a"), ("v10.mp4", "a"), ("v2.mp4", "a"), ("v3.mp4", ""), ("v4.mp4.part", "a"), ("rascunho.mp4", "a"), ("v0.mp4", "a")] { try criar("p/pronto/\(n)", t) }
        try Data("a".utf8).write(to: casa.appending(path: "p/pronto/v11.mp4"))
        try FileManager.default.createSymbolicLink(at: casa.appending(path: "p/pronto/v5.mp4"), withDestinationURL: casa.appending(path: "p/pronto/v1.mp4"))
        #expect(Videos.versoes(em: casa.appending(path: "p")).map(\.numero) == [1, 10, 2])
        // Passados uns segundos sem mudar, o arquivo recém-gravado aparece.
        #expect(Videos.versoes(em: casa.appending(path: "p"), agora: Date().addingTimeInterval(5)).map(\.numero) == [1, 10, 2, 11])
    }
    /// A final é a que chegou por último, mesmo com o número errado ou com a data antiga de quando foi renderizada.
    @Test func ficaSoAQueChegouPorUltimo() async throws {
        try criar("p/pronto/v2.mp4", dia: 20_000); try await Task.sleep(for: .milliseconds(20))
        try criar("p/trabalho/x.mp4", dia: 100); try FileManager.default.moveItem(at: casa.appending(path: "p/trabalho/x.mp4"), to: casa.appending(path: "p/pronto/v1.mp4"))
        let p = casa.appending(path: "p"), v = Videos.versoes(em: p); #expect(v.map(\.numero) == [2, 1])
        // Uma versão antiga que voltou aparece, mas não leva a mais nova embora. A próxima leva as duas.
        var foram: [String] = []
        #expect(Videos.deixarSoAFinal(v) { foram.append($0.lastPathComponent) } == v && foram.isEmpty)
        try await Task.sleep(for: .milliseconds(20)); try criar("p/pronto/v3.mp4", dia: 20_000)
        #expect(Videos.deixarSoAFinal(Videos.versoes(em: p)) { foram.append($0.lastPathComponent) }.map(\.numero) == [3])
        // Na Lixeira, o nome diz de qual vídeo é; devolvido à pasta, não conta como versão.
        #expect(Set(foram) == ["p-v1.mp4", "p-v2.mp4"] && Videos.versoes(em: p).map(\.numero) == [3])
        // A Lixeira recusou: o arquivo volta para o nome dele e continua na lista.
        try await Task.sleep(for: .milliseconds(20)); try criar("p/pronto/v4.mp4", dia: 20_000); let q = Videos.versoes(em: p)
        #expect(Videos.deixarSoAFinal(q) { _ in throw CocoaError(.fileWriteNoPermission) } == q && Videos.versoes(em: p).map(\.numero) == [3, 4])
        #expect(Videos.deixarSoAFinal([]) { _ in }.isEmpty)
        // Gravar por cima do mesmo arquivo conta como versão nova.
        try Data("outro".utf8).write(to: p.appending(path: "pronto/v3.mp4"))
        #expect(Videos.versoes(em: p, agora: Date().addingTimeInterval(5)).last?.numero == 3)
        // Com o relógio que esteve adiantado, a data não vale e o número decide.
        #expect(Videos.versoes(em: p, agora: Date(timeIntervalSince1970: 30_000 * 86400 - 1e9)).last?.numero == 4)
        // Um atalho no lugar da pasta não mostra nem tira nada de outro lugar.
        try FileManager.default.createDirectory(at: casa.appending(path: "q"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: casa.appending(path: "q/pronto"), withDestinationURL: p.appending(path: "pronto"))
        #expect(Videos.versoes(em: casa.appending(path: "q")).isEmpty)
    }
    @Test func atualizaSoOAgenteQueNinguemMudou() throws {
        let p = casa.appending(path: "agentes"), u = p.appending(path: "\(Videos.agente).md"), velho = Data("texto antigo da Trupe".utf8)
        try criar("agentes/\(Videos.agente).md", "texto antigo da Trupe")
        #expect(Videos.agenteEmDia(em: p) && !Videos.agenteEmDia(em: p, anteriores: [Videos.soma(velho)]))
        try Videos.garantirAgente(em: p, anteriores: [Videos.soma(velho)])
        #expect(try String(contentsOf: u, encoding: .utf8) == Videos.instrucoes && !Videos.anteriores.contains(Videos.soma(Data(Videos.instrucoes.utf8))))
    }
    @Test func agenteECriadoUmaVezENuncaTrocado() throws {
        let p = casa.appending(path: "agentes"), u = p.appending(path: "\(Videos.agente).md")
        try Videos.garantirAgente(em: p)
        #expect(Catalogo.agentes(em: p).map(\.nome) == [Videos.agente])
        try Data("meu".utf8).write(to: u); try Videos.garantirAgente(em: p)
        #expect(try String(contentsOf: u, encoding: .utf8) == "meu")
        // Ninguém mais usa o nome do diretor; "marketing" continua livre para um agente comum.
        func rascunho(_ n: String) -> RascunhoAgente { RascunhoAgente(nome: n, descricao: "d", instrucoes: "i", podeEditar: true) }
        #expect(throws: ErroAgente.existe) { try rascunho(Videos.agente).salvar(em: casa.appending(path: "outra")) }
        try rascunho("marketing").salvar(em: p); #expect(Catalogo.agentes(em: p).map(\.nome) == ["marketing"])
        #expect(Videos.instrucoes.contains("\nname: \(Videos.agente)\n"))
    }
}
