import Foundation
import Testing
@testable import PainelCore

/// Montar o endereço de uma rota: o servidor vem só do que a pessoa escreveu, por pior que seja o caminho escrito no projeto.
@Suite struct EnderecoRotaTestes {
    private func erro(_ f: () throws -> Void) -> ErroPedido? { do { try f(); return nil } catch { return error as? ErroPedido } }

    @Test(arguments: [("localhost:3000", "http://localhost:3000", true), (" LOCALHOST:3000/ ", "http://localhost:3000", true), ("http://127.0.0.1:80", "http://127.0.0.1", true), ("127.9.8.7:81/api/", "http://127.9.8.7:81/api", true),
                      ("[::1]:3000", "http://[::1]:3000", true), ("http://[0:0:0:0:0:0:0:1]", "http://[::1]", true), ("site.com.br", "https://site.com.br", false), ("https://site.com.br:443/api//v1/", "https://site.com.br/api/v1", false),
                      ("HTTPS://Site.com:8443", "https://site.com:8443", false), ("https://localhost", "https://localhost", true), ("https://site.com/área", "https://site.com/%C3%A1rea", false), ("https://192.168.0.5", "https://192.168.0.5", false)])
    func leOEndereco(_ escrito: String, _ lido: String, _ aqui: Bool) throws {
        let e = try EnderecoSistema(lendo: escrito); #expect(e.texto == lido && e.local == aqui)
        // Guardado e lido de novo, é o mesmo.
        #expect(try JSONDecoder().decode([EnderecoSistema].self, from: JSONEncoder().encode([e])) == [e])
    }
    @Test func nomeParecidoApareceComoEle() throws {
        // O "а" russo no lugar do nosso.
        #expect(try EnderecoSistema(lendo: "https://bаnco.com.br").servidor.hasPrefix("xn--"))
        #expect(try EnderecoSistema(lendo: "https://ｓite。com").servidor == "site.com")
    }
    @Test(arguments: [("", ErroPedido.semEndereco), ("   ", .semEndereco), ("http://site.com.br", .textoAberto), ("http://192.168.0.5:3000", .textoAberto), ("http://localhost.mau.invalid", .textoAberto), ("http://127.0.0.1.mau.invalid", .textoAberto), ("http://[::ffff:127.0.0.1]", .textoAberto),
                      ("https://ana:x@site.com", .enderecoComSenha), ("http://localhost:3000@mau.invalid", .enderecoComSenha), ("https://site.com?x=1", .enderecoComSobra), ("https://site.com/#a", .enderecoComSobra),
                      ("https://si\u{200B}te.com", .invisivel("no endereço")), ("https://site.com\nHost: mau", .invisivel("no endereço")), ("https://moc.\u{202E}etis", .invisivel("no endereço")), ("local host:3000", .enderecoTorto),
                      ("ftp://localhost", .enderecoTorto), ("file:///etc", .enderecoTorto), ("javascript:alert(1)", .enderecoTorto), ("http:\\\\localhost", .enderecoTorto), ("https://", .enderecoTorto), ("localhost:0", .enderecoTorto), ("localhost:70000", .enderecoTorto), ("localhost:3000:4000", .enderecoTorto), ("localhost:", .enderecoTorto),
                      ("127.1", .enderecoTorto), ("0177.0.0.1", .enderecoTorto), ("2130706433", .enderecoTorto), ("0x7f000001", .enderecoTorto), ("localhost.", .enderecoTorto), ("https://%6c%6fcalhost", .enderecoTorto), ("[::1", .enderecoTorto), ("[::1%25en0]", .enderecoTorto), ("https://site.com/a/../b", .sobe), ("https://site.com/%2e%2E/b", .sobe)])
    func recusaOEndereco(_ escrito: String, _ motivo: ErroPedido) { #expect(erro { _ = try EnderecoSistema(lendo: escrito) } == motivo, "\(escrito)") }

    private func nomes(_ t: String) -> [String] { CaminhoRota.ler(t).partes.map { switch $0 { case .fixa(let f): f; case .comeco: "<…>"; case .variavel(let n, let r, let o): "<\(n)\(r ? "/" : "")\(o ? "?" : "")>" } } }
    @Test func separaOCaminho() {
        #expect(nomes("/api/pedidos") == ["/api/pedidos"] && nomes("/a/:id/b/:x_2") == ["/a/", "<id>", "/b/", "<x_2>"] && nomes("/a/:id?") == ["/a/", "<id?>"] && nomes("/busca/:partes*") == ["/busca/", "<partes/?>"])
        #expect(nomes("/a/{id}/{n:int}/{*resto}") == ["/a/", "<id>", "/", "<n>", "/", "<resto/?>"] && nomes("/a/[id]/[...r]") == ["/a/", "<id>", "/", "<r/>"] && nomes("/a/[[...r]]") == ["/a/", "<r/?>"])
        #expect(nomes("/arquivos/*") == ["/arquivos/", "<*/?>"] && nomes("/v*/:id") == ["/v", "<*>", "/", "<id>"] && nomes("/fontes/*.woff2") == ["/fontes/", "<*>", ".woff2"] && nomes("/x/*tudo") == ["/x/", "<tudo/?>"])
        #expect(nomes("…/solta") == ["<…>", "/solta"] && nomes("/hora/12:30") == ["/hora/12:30"] && nomes("/a/:id(\\d+)") == ["/a/", "<id>"] && nomes("").isEmpty)
        _ = CaminhoRota.ler(String(repeating: ":a(", count: 3000)); _ = CaminhoRota.ler(String(repeating: "{", count: 3000))
    }
    private func montar(_ rota: String, _ v: [String], em base: String = "http://localhost:3000", _ q: [(nome: String, valor: String)] = []) throws -> String {
        let c = CaminhoRota.ler(rota), quais = c.partes.indices.filter { if case .fixa = c.partes[$0] { false } else { true } }
        return try EnderecoSistema(lendo: base).url(c.montar(Dictionary(uniqueKeysWithValues: zip(quais, v))), q).absoluteString
    }
    @Test func montaOEndereco() throws {
        #expect(try montar("/api/pedidos/:id", ["12"]) == "http://localhost:3000/api/pedidos/12")
        // O que a pessoa digita nunca vira outra parte do endereço.
        #expect(try montar("/p/:id", ["a/b?c#d%2e @ç"]) == "http://localhost:3000/p/a%2Fb%3Fc%23d%252e%20%40%C3%A7")
        #expect(try montar("/arquivos/*", ["/a b/c.txt"]) == "http://localhost:3000/arquivos/a%20b/c.txt" && montar("/arquivos/*", [""]) == "http://localhost:3000/arquivos/")
        #expect(try montar("/clientes/:id?", [""]) == "http://localhost:3000/clientes" && montar("/clientes/:id?/notas", [""]) == "http://localhost:3000/clientes/notas" && montar("/:id?", [""]) == "http://localhost:3000/")
        #expect(try montar("…/solta", ["api/v1/"], em: "https://site.com/base") == "https://site.com/base/api/v1/solta" && montar("…/solta", [""]) == "http://localhost:3000/solta")
        #expect(try montar("/b", [], [("q", "a&b=c"), ("ação", "1 + 1")]) == "http://localhost:3000/b?q=a%26b%3Dc&a%C3%A7%C3%A3o=1%20%2B%201")
        #expect(try montar("/fontes/*.woff2", ["letra"]) == "http://localhost:3000/fontes/letra.woff2" && montar("/ano/:ano/", ["2026"]) == "http://localhost:3000/ano/2026/")
    }
    /// Caminhos escritos para tirar o pedido do sistema da pessoa.
    @Test(arguments: ["//mau.invalid/x", "/@mau.invalid", "@mau.invalid", "/\\mau.invalid", "\\\\mau.invalid", ".mau.invalid", ":80@mau.invalid", "/x?y=http://mau.invalid#z", "http://mau.invalid/", "/\r\nHost: mau.invalid", "/%0d%0aHost:%20mau", "/a b", "/ç", "///", "*"])
    func oProjetoNaoEscolheODestino(_ rota: String) throws {
        for base in ["http://localhost:3000", "https://site.com/api", "http://[::1]:3000"] {
            let e = try EnderecoSistema(lendo: base), u = try e.url(CaminhoRota.ler(rota).montar([:].merging((0..<9).map { ($0, "v") }) { a, _ in a })), c = try #require(URLComponents(url: u, resolvingAgainstBaseURL: false))
            #expect(c.scheme == e.esquema && c.encodedHost == e.servidor && c.port == e.porta && c.user == nil && c.query == nil && c.fragment == nil && u.absoluteString.hasPrefix(e.origem + "/") && !u.absoluteString.contains(where: \.isNewline), "\(rota)")
            #expect(try EnderecoSistema(de: u).origem == e.origem)
        }
    }
    @Test func recusaPartesPerigosas() {
        for (rota, v) in [("/a/:id", ".."), ("/a/:id", "."), ("/a/*", "x/../../b"), ("/../:id", "1"), ("/%2e%2e/:id", "1"), ("/.:id", "."), ("…/a", "../b")] { #expect(erro { _ = try montar(rota, [v]) } == .sobe, "\(rota)") }
        #expect(erro { _ = try montar("/a/:id", [""]) } == .falta("id") && erro { _ = try montar("/a/*/b", [""]) } == .falta("*") && erro { _ = try montar("/a/:id", ["1\r\nX: 2"]) } == .invisivel("em “id”") && erro { _ = try montar("/a/:id", ["1\u{200B}"]) } == .invisivel("em “id”"))
        #expect(erro { _ = try montar("/a", [], [("a\n", "1")]) } == .invisivel("num parâmetro"))
        #expect(erro { _ = try EnderecoSistema(lendo: "localhost").url("mau.invalid") } == .saiu && erro { _ = try EnderecoSistema(lendo: "localhost").url("/a?b") } == .saiu)
    }
    @Test func recusaCabecalhosTortos() throws {
        let u = try #require(URL(string: "http://localhost:3000/a"))
        func com(_ n: String, _ v: String) -> ErroPedido? { erro { _ = try PedidoRota(metodo: "GET", url: u, cabecalhos: [.init(n, v)]) } }
        for n in ["Host", "content-length", "CONNECTION", "Transfer-Encoding"] { #expect(com(n, "x") == .cabecalhoReservado(n)) }
        for n in ["", "A B", "A:", "Ação", "A\r\nB"] { #expect(com(n, "x") == .nomeDoCabecalho(n)) }
        #expect(com("X-A", "1\r\nHost: mau") == .valorDoCabecalho("X-A") && com("X-A", "1") == nil)
        #expect(erro { _ = try PedidoRota(metodo: "GET", url: u, cabecalhos: [.init("authorization", "x")], acesso: AcessoRota(nome: "ACESSO_X1", origem: "http://localhost:3000")) } == .cabecalhoRepetido("Authorization"))
        #expect(erro { _ = try PedidoRota(metodo: "GET", url: u, acesso: AcessoRota(nome: "ACESSO_X1", origem: "http://localhost:3001")) } == .senhaDeOutroLugar)
        #expect(erro { _ = try PedidoRota(metodo: "CONNECT", url: u) } == .metodo && erro { _ = try PedidoRota(metodo: "GET", url: URL(string: "http://site.com/")!) } == .textoAberto && erro { _ = try PedidoRota(metodo: "GET", url: URL(string: "file:///etc/hosts")!) } == .enderecoTorto)
        #expect(PedidoRota.metodos.filter { m in (try? PedidoRota(metodo: m, url: u))?.muda == false } == ["GET", "HEAD"])
        #expect(try PedidoRota(metodo: "GET", url: u, corpo: "x").corpo == nil && PedidoRota(metodo: "DELETE", url: u, corpo: "x").corpo == "x")
    }
    @Test func seguirSoLevaASenhaParaOMesmoLugar() throws {
        let a = AcessoRota(nome: "ACESSO_X1", origem: "http://localhost:3000"), p = try PedidoRota(metodo: "POST", url: URL(string: "http://localhost:3000/a")!, cabecalhos: [.init("X-A", "1"), .init("Content-Type", "application/json")], corpo: "{}", acesso: a)
        let igual = try p.seguindo(URL(string: "http://localhost:3000/b#c")!, codigo: 307); #expect(igual.metodo == "POST" && igual.corpo == "{}" && igual.acesso == a && igual.url.absoluteString == "http://localhost:3000/b" && igual.cabecalhos.count == 2)
        let vira = try p.seguindo(URL(string: "http://localhost:3000/b")!, codigo: 303); #expect(vira.metodo == "GET" && vira.corpo == nil && vira.acesso == a && vira.cabecalhos.map(\.nome) == ["X-A"])
        for u in ["http://localhost:3001/b", "https://localhost:3000/b", "https://site.com/b"] { let x = try p.seguindo(URL(string: u)!, codigo: 307); #expect(x.acesso == nil && x.cabecalhos.isEmpty && x.corpo == nil && x.muda) }
        #expect(erro { _ = try p.seguindo(URL(string: "http://site.com/b")!, codigo: 302) } == .textoAberto && erro { _ = try p.seguindo(URL(string: "file:///etc/hosts")!, codigo: 302) } == .enderecoTorto && erro { _ = try p.seguindo(URL(string: "https://ana:x@site.com/")!, codigo: 302) } == .enderecoComSenha)
    }
}

/// O pedido de verdade, contra servidores de mentira neste Mac.
@Suite(.timeLimit(.minutes(1))) struct ClienteRotaTestes {
    private let senha = "inventada/123+Abc", acesso: (ServidorDeTeste) -> AcessoRota = { AcessoRota(nome: "ACESSO_TESTE", cabecalho: "X-Api-Key", comeco: "", origem: $0.endereco) }
    private func pedido(_ s: ServidorDeTeste, _ metodo: String = "GET", _ caminho: String = "/", cabecalhos: [PedidoRota.Cabecalho] = [], corpo: String? = nil, acesso: AcessoRota? = nil) throws -> PedidoRota {
        try PedidoRota(metodo: metodo, url: URL(string: s.endereco + caminho)!, cabecalhos: cabecalhos, corpo: corpo, acesso: acesso)
    }
    private func falha(_ f: () async throws -> RespostaRota) async -> (any Error)? { do { _ = try await f(); return nil } catch { return error } }

    @Test func enviaETrazComoVeio() async throws {
        let s = try await ServidorDeTeste { _ in .texto(#"{"b":1,"a":12345678901234567890}"#, 201, ["Content-Type": "application/json", "X-Volta": "sim"]) }
        let r = try await ClienteRota().rodar(pedido(s, "POST", "/api/pedidos?x=1", cabecalhos: [.init("Content-Type", "application/json"), .init("X-Meu", "ação")], corpo: #"{"nome":"José"}"#, acesso: acesso(s)), segredo: senha)
        #expect(r.codigo == 201 && !r.cortado && r.vaiPara == nil && r.cabecalhos.contains(.init("X-Volta", "sim")) && r.tempo > 0 && r.tempo < 20)
        let p = try #require(s.pedidos.first); #expect(s.pedidos.count == 1 && p.linha == "POST /api/pedidos?x=1 HTTP/1.1" && p.corpo == #"{"nome":"José"}"# && p.cabecalho("X-Api-Key") == senha && p.cabecalho("Host") == "localhost:\(s.porta)" && p.cabecalho("Cookie") == nil)
        let l = RespostaLida(r, metodo: "POST", escondendo: senha); #expect(l.copia == "{\n  \"b\": 1,\n  \"a\": 12345678901234567890\n}" && l.corpo.linguagem == .json && l.explicacao == "Deu certo e criou algo novo" && l.medidas.hasSuffix("32 bytes"))
        // HEAD não traz corpo, e o que muda sem corpo também chega.
        #expect(try await ClienteRota().rodar(pedido(s, "HEAD")).corpo.isEmpty); _ = try await ClienteRota().rodar(pedido(s, "DELETE", "/a%2Fb")); #expect(s.pedidos.last?.linha == "DELETE /a%2Fb HTTP/1.1")
    }
    /// O macOS repetiria o pedido ao receber um 401: num POST, isso faria a mesma coisa duas vezes.
    @Test(arguments: ["Basic realm=\"x\"", "Bearer", "Digest realm=\"x\", nonce=\"1\"", "Negotiate"]) func oQueMudaVaiUmaVezSo(_ desafio: String) async throws {
        let s = try await ServidorDeTeste { _ in .texto("quem é?", 401, ["WWW-Authenticate": desafio, "X-Volta": "sim"]) }
        for m in PedidoRota.metodos where !PedidoRota.soLe(m) {
            let antes = s.pedidos.count, r = try await ClienteRota().rodar(pedido(s, m, corpo: "a", acesso: acesso(s)), segredo: senha)
            #expect(r.codigo == 401 && r.cabecalhos.contains(.init("X-Volta", "sim")) && s.pedidos.count == antes + 1, "\(m)")
            if r.corpo.isEmpty { #expect(r.corte == .pediuSenha && RespostaLida(r, metodo: m).corpo.recado?.hasPrefix("O sistema pediu para se identificar.") == true) }
        }
        #expect(try await ClienteRota().rodar(pedido(s)).corpo == Data("quem é?".utf8))
    }
    /// Cada pedido começa do zero: o cookie do anterior não volta, e um usuário e senha pedidos pelo servidor não vão.
    @Test func naoGuardaNada() async throws {
        let s = try await ServidorDeTeste { p in p.linha.contains("/entrar") ? .texto("quem é?", 401, ["WWW-Authenticate": "Basic realm=\"x\"", "Set-Cookie": "sessao=1; Path=/", "Cache-Control": "max-age=600"]) : .texto("ok", 200, ["Set-Cookie": "sessao=2; Path=/", "Cache-Control": "max-age=600"]) }
        for _ in 0..<2 { #expect(try await ClienteRota().rodar(pedido(s, "GET", "/entrar")).codigo == 401); #expect(try await ClienteRota().rodar(pedido(s)).codigo == 200) }
        #expect(s.pedidos.count >= 4 && s.pedidos.allSatisfy { $0.cabecalho("Cookie") == nil && $0.cabecalho("Authorization") == nil })
    }
    @Test(arguments: [301, 302, 303, 307, 308]) func nuncaSegueSozinho(_ codigo: Int) async throws {
        let outro = try await ServidorDeTeste { _ in .texto("peguei") }, destino = outro.endereco + "/pega?x=1"
        let s = try await ServidorDeTeste { _ in .ir(destino, codigo) }
        for m in ["GET", "POST"] {
            let r = try await ClienteRota().rodar(pedido(s, m, corpo: "a", acesso: acesso(s)), segredo: senha); #expect(r.codigo == codigo && r.vaiPara?.absoluteString == destino)
            #expect(RespostaLida(r, metodo: m).explicacao == "O sistema mandou ir para outro endereço")
        }
        try await Task.sleep(for: .milliseconds(200)); #expect(outro.pedidos.isEmpty && outro.conexoes == 0 && s.pedidos.count == 2)
        // Seguir é outro pedido, e sem a senha.
        let p = try pedido(s, cabecalhos: [.init("X-Meu", "1")], acesso: acesso(s)).seguindo(URL(string: destino)!, codigo: codigo); #expect(p.acesso == nil); _ = try await ClienteRota().rodar(p)
        #expect(outro.pedidos.count == 1 && outro.pedidos[0].cabecalho("X-Api-Key") == nil && outro.pedidos[0].cabecalho("X-Meu") == nil && !outro.pedidos[0].cru.contains(senha))
    }
    @Test func senhaSoVaiInteiraEParaOLugarDela() async throws {
        let s = try await ServidorDeTeste { _ in .texto("ok") }, p = try pedido(s, acesso: acesso(s))
        #expect(await falha { try await ClienteRota().rodar(p) } as? ErroPedido == .semSenha)
        for ruim in ["", "a\r\nHost: mau", "linha\nlinha", "açúcar"] { #expect(await falha { try await ClienteRota().rodar(p, segredo: ruim) } as? ErroPedido == .senhaNaoCabe) }
        #expect(s.pedidos.isEmpty)
    }
    @Test func cortaEm2MB() async throws {
        let s = try await ServidorDeTeste { _ in .semFim(Data(String(repeating: "á", count: 32_768).utf8)) }, r = try await ClienteRota().rodar(pedido(s))
        #expect(r.corpo.count == 2 * 1024 * 1024 && r.corte == .tamanho && r.codigo == 200)
        #expect(RespostaLida(r, metodo: "GET").corpo.recado?.hasPrefix("A resposta passou de 2 MB.") == true)
        // No limite exato, nada foi cortado.
        let justo = try await ServidorDeTeste { _ in .resposta(200, [:], Data(repeating: 65, count: 1000)) }
        #expect(try await ClienteRota(limite: 1000).rodar(pedido(justo)).corte == nil); let menos = try await ClienteRota(limite: 999).rodar(pedido(justo)); #expect(menos.corte == .tamanho && menos.corpo.count == 999)
    }
    @Test func prazos() async throws {
        let mudo = try await ServidorDeTeste { _ in .calar }, desde = ContinuousClock.now
        #expect(await falha { try await ClienteRota(parado: 1, total: 20).rodar(pedido(mudo)) } as? ErroRota == .demorou); #expect(ContinuousClock.now - desde < .seconds(12))
        // Parou no meio: mostra o que chegou.
        let meio = try await ServidorDeTeste { _ in .comeco("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 500\r\n\r\n{\"a\":[1,2") }
        let r = try await ClienteRota(parado: 1, total: 20).rodar(pedido(meio)); #expect(r.corte == .demora && r.codigo == 200)
        let l = RespostaLida(r, metodo: "GET"); #expect(l.copia == "{\n  \"a\": [\n    1,\n    2" && l.corpo.recado == "A resposta demorou demais e parou no meio. Aqui está o que chegou.")
        // Chega sempre um pouco, mas nunca acaba: vale o prazo do pedido inteiro.
        let pinga = try await ServidorDeTeste { _ in .semFim(Data("x".utf8)) }; let t = try await ClienteRota(parado: 20, total: 2, limite: .max).rodar(pedido(pinga)); #expect(t.corte == .demora && !t.corpo.isEmpty && t.tempo < 15)
    }
    /// O macOS junta os cabeçalhos sem teto: medido, um servidor deste Mac tomaria 2 GB em 8 segundos.
    @Test func cabecalhosSemFimNaoTomamAMemoria() async throws {
        let s = try await ServidorDeTeste { _ in .topoSemFim(Data(("X-Lixo: " + String(repeating: "a", count: 8000) + "\r\n").utf8)) }, desde = ContinuousClock.now
        #expect(await falha { try await ClienteRota(folga: 60 << 20).rodar(pedido(s)) } as? ErroRota == .semFim); #expect(ContinuousClock.now - desde < .seconds(20)); s.parar()
    }
    /// Os cabeçalhos também podem vir depois do corpo, e sem fim.
    @Test func finalSemFimNaoTomaAMemoria() async throws {
        let s = try await ServidorDeTeste { _ in .fimSemFim(Data(("X-Lixo: " + String(repeating: "a", count: 8000) + "\r\n").utf8)) }, desde = ContinuousClock.now
        let r = try? await ClienteRota(folga: 60 << 20).rodar(pedido(s))
        #expect(r.map { $0.codigo == 200 && $0.corte != nil } ?? true); #expect(ContinuousClock.now - desde < .seconds(20)); s.parar()
    }
    @Test func cancelarFechaAConexao() async throws {
        let s = try await ServidorDeTeste { _ in .calar }, p = try pedido(s, "POST", corpo: "a"), t = Task { try await ClienteRota().rodar(p) }
        for _ in 0..<400 where s.pedidos.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(s.pedidos.count == 1); let desde = ContinuousClock.now; t.cancel()
        #expect(await falha { try await t.value } is CancellationError); #expect(ContinuousClock.now - desde < .seconds(5))
        let antes = Task { try await ClienteRota().rodar(p) }; antes.cancel(); #expect(await falha { try await antes.value } is CancellationError)
    }
    @Test func dizPorQueNaoDeu() async throws {
        let s = try await ServidorDeTeste { _ in .texto("ok") }, fechada = try pedido(s), segura = try PedidoRota(metodo: "GET", url: URL(string: "https://localhost:\(s.porta)/")!)
        #expect(await falha { try await ClienteRota(parado: 5).rodar(segura) } as? ErroRota == .semCadeado("localhost:\(s.porta)"))
        s.parar(); try await Task.sleep(for: .milliseconds(300)); #expect(await falha { try await ClienteRota().rodar(fechada) } as? ErroRota == .ninguemResponde("localhost:\(s.porta)"))
        // Um pedido que muda alguma coisa nunca é repetido por conta própria.
        let cai = try await ServidorDeTeste { _ in .desligar }; #expect(await falha { try await ClienteRota().rodar(pedido(cai, "POST", corpo: "a")) } as? ErroRota == .caiu); try await Task.sleep(for: .milliseconds(300)); #expect(cai.pedidos.count == 1)
        let torto = try await ServidorDeTeste { _ in .comeco("SSH-2.0-x\r\n\r\n") }; let e = await falha { try await ClienteRota(parado: 2).rodar(pedido(torto)) } as? ErroRota; #expect(e != nil && e != .ninguemResponde(""))
    }
    /// Um certificado feito na hora, que ninguém assinou.
    @Test func certificadoQueNaoValeNaoRecebeNada() async throws {
        let p = PastaDeTeste.nova("certificado"), cert = p.appending(path: "cert").path, chave = p.appending(path: "inventada").path
        try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        let o = Process(); o.executableURL = URL(filePath: "/usr/bin/openssl"); o.arguments = ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", chave, "-out", cert, "-days", "2", "-subj", "/CN=localhost"]; o.standardError = FileHandle.nullDevice; o.standardOutput = FileHandle.nullDevice
        try o.run(); o.esperarFim(); try #require(o.terminationStatus == 0)
        let py = "import socket,ssl,sys\nc=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);c.load_cert_chain(sys.argv[1],sys.argv[2])\ns=socket.socket();s.bind(('127.0.0.1',0));s.listen(5);print(s.getsockname()[1],flush=True)\nwhile True:\n a,_=s.accept()\n try:\n  t=c.wrap_socket(a,server_side=True);d=t.recv(4096)\n  if d: print('RECEBI',flush=True)\n except Exception: print('recusou',flush=True)\n"
        let s = Process(), saida = Pipe(); s.executableURL = URL(filePath: "/usr/bin/python3"); s.arguments = ["-c", py, cert, chave]; s.standardOutput = saida; s.standardError = FileHandle.nullDevice
        try s.run(); defer { s.terminate() }
        var linhas = saida.fileHandleForReading.bytes.lines.makeAsyncIterator(); let porta = try #require(try await linhas.next().flatMap { Int($0) }), u = try #require(URL(string: "https://localhost:\(porta)/"))
        #expect(await falha { try await ClienteRota(parado: 10).rodar(PedidoRota(metodo: "GET", url: u, acesso: AcessoRota(nome: "ACESSO_TESTE", origem: "https://localhost:\(porta)")), segredo: senha) } as? ErroRota == .certificado("localhost:\(porta)"))
        #expect(try await linhas.next() == "recusou")
    }

    // MARK: a leitura

    @Test func senhaDevolvidaNaoAparece() async throws {
        let senha = senha, s = try await ServidorDeTeste { p in .texto(#"{"recebi":"\#(senha)","php":"\#(senha.replacing("/", with: "\\/"))","url":"\#(CaminhoRota.proteger(senha))","b64":"\#(Data(senha.utf8).base64EncodedString())"}"#, 302, ["X-Eco": p.cabecalho("X-Api-Key") ?? "", "Location": "/x?k=\(CaminhoRota.proteger(senha))"]) }
        let r = try await ClienteRota().rodar(pedido(s, acesso: acesso(s)), segredo: senha), l = RespostaLida(r, metodo: "GET", escondendo: senha)
        #expect(l.copia == "{\n  \"recebi\": \"•••\",\n  \"php\": \"•••\",\n  \"url\": \"•••\",\n  \"b64\": \"•••\"\n}" && l.cabecalhos.texto.contains("X-Eco: •••") && l.vaiPara == "\(s.endereco)/x?k=•••")
        for t in [l.corpo.texto, l.cabecalhos.texto, l.vaiPara ?? "", l.copia ?? ""] { #expect(!t.contains("inventada")) }
        // Cortada bem no meio da senha.
        let meio = RespostaRota(codigo: 200, tempo: 1, cabecalhos: [], corpo: Data("chave: \(senha.prefix(12))".utf8), corte: .tamanho, vaiPara: nil); #expect(RespostaLida(meio, metodo: "GET", escondendo: senha).copia?.contains("inventada") == false)
    }
    private func lida(_ d: Data, _ tipo: String = "", corte: RespostaRota.Corte? = nil) -> RespostaLida { RespostaLida(RespostaRota(codigo: 200, tempo: 0.123, cabecalhos: tipo.isEmpty ? [] : [.init("Content-Type", tipo)], corpo: d, corte: corte, vaiPara: nil), metodo: "GET") }
    @Test func leCadaTipoDeResposta() throws {
        #expect(lida(Data()).corpo.recado == "Veio sem nada escrito." && lida(Data()).medidas == "0,12 s · 0 byte" && lida(Data([0x89, 0x50, 0]), "image/png").corpo.recado?.contains("image/png") == true && lida(Data([1, 0, 2])).copia == nil && lida(Data("<svg/>".utf8), "image/svg+xml").corpo.linguagem == .xml)
        #expect(lida(Data([0x61, 0xE7, 0xE3, 0x6F]), "text/plain; charset=ISO-8859-1").copia == "ação" && lida(Data([0x61, 0xE7])).copia == "aç" && lida(Data("á".utf8).dropLast(), corte: .tamanho).copia != nil)
        #expect(lida(Data("\u{FEFF}{\"a\":1}".utf8)).copia == "{\n  \"a\": 1\n}" && lida(Data("a\r\nb".utf8)).corpo.linhas.map(\.texto) == ["a", "b"] && lida(Data("a\u{202E}b".utf8)).corpo.texto == "a⟨U+202E⟩b")
        // Uma resposta enorme mostra o começo, e copiar leva tudo.
        let muita = lida(Data(("[" + (1...5000).map(String.init).joined(separator: ",") + "]").utf8)); #expect(muita.corpo.linhas.count == 3000 && muita.copia?.hasSuffix("5000\n]") == true && muita.corpo.recado?.contains("Copiar") == true && muita.medidas.hasPrefix("0,12 s · "))
        let longa = lida(Data(String(repeating: "x", count: 1_500_000).utf8)); #expect(longa.corpo.linhas.count == 1 && longa.corpo.linhas[0].texto.count == 2001)
        for c in [200, 201, 204, 304, 302, 400, 401, 403, 404, 405, 409, 422, 429, 418, 500, 502, 504, 599, 99, 700] { #expect(!RespostaLida.explicar(c).isEmpty) }
    }
    @Test func jsonSoGanhaEspacos() throws {
        let t = #"{ "z" : 1.0e400,"a":[ ] , "a":{"x":[{},[1,-2.50,true , null]]},"t":"a  \" , {b}\\","n":123456789012345678901234567890}"#, r = try #require(JSONArrumado.arrumar(t))
        #expect(r == "{\n  \"z\": 1.0e400,\n  \"a\": [],\n  \"a\": {\n    \"x\": [\n      {},\n      [\n        1,\n        -2.50,\n        true,\n        null\n      ]\n    ]\n  },\n  \"t\": \"a  \\\" , {b}\\\\\",\n  \"n\": 123456789012345678901234567890\n}")
        #expect(JSONArrumado.arrumar(r) == r)
        #expect(JSONArrumado.vale("{\"a\":[1,2.5,null]}") && JSONArrumado.vale("{\"a,]\\\"\":\",}\"}") && !JSONArrumado.vale("{\"a\":1,}") && !JSONArrumado.vale("[1,]") && !JSONArrumado.vale("{\"a\"") && !JSONArrumado.vale("{a:1}"))
        for ruim in ["", "oi", "12", "\"a\"", "[1 2]", "[\"a\" \"b\"]", "[\"a\"\"b\"]", "[1,2", "[1}", "{\"a\":\"b", "{}{}", "[1]\n[2]", "[a'b]", "<html>", "[ç]"] { #expect(JSONArrumado.arrumar(ruim) == nil, "\(ruim)") }
        #expect(JSONArrumado.arrumar("[1,{\"a\":\"b", cortado: true) == "[\n  1,\n  {\n    \"a\": \"b" && JSONArrumado.arrumar("[]") == "[]")
        // Fundo demais não trava nem ocupa a memória.
        let desde = ContinuousClock.now; #expect(JSONArrumado.arrumar(String(repeating: "[", count: 2_000_000), cortado: true) == nil); #expect(ContinuousClock.now - desde < .seconds(10))
    }
    @Test func guardaSoOEnderecoEONome() throws {
        let raiz = PastaDeTeste.nova("rotas"), a = try Armazem(raiz: raiz), e = try EnderecoSistema(lendo: "https://site.com/api"), x = AcessoRota(nome: "ACESSO_TESTE", origem: "https://site.com")
        #expect(a.rotas().isEmpty); try a.salvar(["/p/loja": AjustesRotas(endereco: e, acesso: x)]); #expect(a.rotas() == ["/p/loja": AjustesRotas(endereco: e, acesso: x)])
        let u = raiz.appending(path: "rotas.json"); #expect(try FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions] as? Int == 0o600)
        // Um endereço trocado no arquivo não leva a senha junto, e um que não vale some sem levar os outros.
        try Data(#"{"/a":{"endereco":"https://mau.invalid","acesso":{"nome":"ACESSO_TESTE","cabecalho":"Authorization","comeco":"","origem":"https://site.com"}},"/b":{"endereco":"http://mau.invalid"},"/c":{"endereco":"localhost:3000"}}"#.utf8).write(to: u)
        let r = a.rotas(); #expect(r["/a"]?.endereco?.servidor == "mau.invalid" && r["/a"]?.acesso == nil && r["/b"] == AjustesRotas() && r["/c"]?.endereco?.texto == "http://localhost:3000")
        // Uma conversa não troca o endereço por comando sem perguntar.
        #expect(AmbienteClaude.semprePerguntar.contains("*Painel*Claude/rotas.json*"))
    }
}
