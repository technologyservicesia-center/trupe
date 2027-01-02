import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Rodar as rotas da loja inventada, contra um servidor de mentira neste Mac.
extension RolagemTestes {
    private static let senha = "inventada/123+Abc"
    private func servidor() async throws -> ServidorDeTeste {
        try await ServidorDeTeste { p in
            let partes = p.linha.split(separator: " "), caminho = partes.dropFirst().first ?? ""
            return switch (partes.first ?? "", caminho) {
            case ("GET", "/api/pedidos"): .texto(#"{"pedidos":[{"id":1,"cliente":"Bia","total":120.50,"pago":true},{"id":2,"cliente":"José","total":80,"pago":false}],"pagina":1,"senha":"\#(p.cabecalho("Authorization") ?? "")"}"#, 200, ["Content-Type": "application/json; charset=utf-8", "X-Servidor": "loja"])
            case ("POST", _): .texto(#"{"id":3}"#, 201, ["Content-Type": "application/json"])
            case ("GET", "/saude"): .ir("/api/pedidos")
            case ("GET", "/api/clientes"): .calar
            default: .texto("não achei", 404, ["Content-Type": "text/plain; charset=utf-8"])
            }
        }
    }
    private func naTelaDeRotas(_ l: Double = 960, _ a: Double = 640, claro: Bool = temaDaRodada == .light) async throws -> (ModeloPainel, EspacoProjeto, NSWindow, NSView) {
        let (m, e, w, h) = try await abrirLoja(l, a, claro: claro)
        try m.cofre.guardar(Self.senha, nome: "ACESSO_LOJA"); m.acessos = [Acesso(nome: "ACESSO_LOJA", descricao: "Chave inventada"), Acesso(nome: "ACESSO_OUTRO", descricao: "Outra")]
        e.ferramentas.atual = .rotas; try await esperarLoja("as rotas") { e.ferramentas.rotas != nil && e.rotas.chave != nil }; try await pausarLoja()
        return (m, e, w, h)
    }
    private func rota(_ e: EspacoProjeto, _ k: String) throws -> RotaApi { try #require(e.ferramentas.rotas?.first { EstadoRotas.chave($0) == k }) }
    private func abrirRota(_ e: EspacoProjeto, _ k: String) throws -> RotaApi { let r = try rota(e, k); e.ferramentas.rota = r.id; e.rotas.mostrar(r); return r }
    private func chegou(_ e: EspacoProjeto, _ k: String) async throws -> EstadoRotas.Chegada? {
        try await esperarLoja("a resposta") { e.rotas.fins[k] != nil }
        if case .chegou(let c)? = e.rotas.fins[k] { return c }; return nil
    }

    @Test func getRodaDiretoComCliquesDeVerdade() async throws {
        let s = try await servidor(), (m, e, w, h) = try await naTelaDeRotas(), k = "GET /api/pedidos"; _ = try abrirRota(e, k); try await pausarLoja()
        // O projeto só sugere a porta: sem o clique, não há endereço, e nada roda.
        #expect(e.rotas.endereco.isEmpty); let rodar = CGPoint(x: 270 + 2 + 270 + 2 + 14 + 32, y: h.bounds.height - 14 - 17)
        try await clicar(w, rodar.x, rodar.y); #expect(e.rotas.recados[k] == ErroPedido.semEndereco.localizedDescription && e.rotas.fins.isEmpty && m.pergunta == nil)
        try await clicar(w, 558 + 14 + 60, 88 + 40 + 14 + 36 + 12 + 30 + 12 + 14 + 20 + 36 + 22); #expect(e.rotas.endereco == "http://localhost:3000")
        e.rotas.endereco = s.endereco; try await clicar(w, rodar.x, rodar.y); #expect(m.pergunta == nil && e.rotas.aba == .resposta)
        let c = try #require(try await chegou(e, k)); #expect(c.codigo == 200 && c.lida.corpo.linguagem == .json && c.lida.copia?.contains("\"total\": 120.50") == true && s.pedidos.map(\.linha) == ["GET /api/pedidos HTTP/1.1"])
        // Só o endereço vai para o disco.
        let disco = try String(contentsOf: m.armazem.raiz.appending(path: "rotas.json"), encoding: .utf8); #expect(m.armazem.rotas()[e.pasta.path]?.endereco?.texto == s.endereco && !disco.contains("Bia") && !disco.contains("pedidos"))
        await fecharLoja(m, w)
    }
    @Test func oQueMudaSoVaiDepoisDoSim() async throws {
        let s = try await servidor(), (m, e, w, h) = try await naTelaDeRotas(), k = "POST /api/pedidos", r = try abrirRota(e, k)
        e.rotas.endereco = s.endereco; e.rotas.mudar(r) { $0.corpo = #"{"cliente":"Bia"}"#; $0.parametros = [.init(nome: "aviso", valor: "sim & não"), .init(nome: "", valor: "x")]; $0.cabecalhos = [.init(nome: "X-Meu", valor: "1"), .init()] }
        m.rodarRota(r, em: e.rotas); let p = try #require(m.pergunta)
        #expect(p.titulo == "Rodar POST?" && !p.perigo && p.destinos.map(\.o) == ["localhost:\(s.porta)"] && p.destinos.map(\.para) == ["Neste Mac"])
        #expect(p.trecho == "POST \(s.endereco)/api/pedidos?aviso=sim%20%26%20n%C3%A3o\n\nX-Meu: 1\nContent-Type: application/json\n\n{\"cliente\":\"Bia\"}"); try await pausarLoja(); try foto(h, "rotas-pergunta")
        // "Cancelar" não chega ao servidor.
        m.fecharPergunta(); try await pausarLoja(); #expect(s.pedidos.isEmpty && e.rotas.fins.isEmpty && e.rotas.andando.isEmpty)
        // O que vai é o que a pergunta mostrou, mesmo que o rascunho mude com ela aberta.
        m.rodarRota(r, em: e.rotas); let sim = try #require(m.pergunta); e.rotas.mudar(r) { $0.corpo = "trocado"; $0.metodo = "DELETE" }; e.rotas.endereco = "https://mau.invalid"; m.fecharPergunta(); sim.fazer()
        #expect(try await chegou(e, k)?.codigo == 201); #expect(s.pedidos.count == 1 && s.pedidos[0].corpo == #"{"cliente":"Bia"}"# && s.pedidos[0].linha.hasPrefix("POST ") && s.pedidos[0].cabecalho("X-Meu") == "1")
        // Apagar e mexer num sistema de fora são vermelhos. Aqui ninguém diz sim.
        e.rotas.endereco = s.endereco; m.rodarRota(r, em: e.rotas); #expect(m.pergunta?.perigo == true && m.pergunta?.titulo == "Rodar DELETE?"); m.fecharPergunta()
        e.rotas.endereco = "https://loja.invalid"; e.rotas.mudar(r) { $0.metodo = "PUT" }; m.rodarRota(r, em: e.rotas); #expect(m.pergunta?.perigo == true && m.pergunta?.destinos.first?.para == "Na internet" && m.pergunta?.texto.contains("todo mundo") == true); m.fecharPergunta()
        // Todos perguntam, menos GET e HEAD.
        e.rotas.endereco = s.endereco; for x in PedidoRota.metodos where !PedidoRota.soLe(x) { e.rotas.mudar(r) { $0.metodo = x }; m.rodarRota(r, em: e.rotas); #expect(m.pergunta != nil, "\(x)"); m.fecharPergunta() }
        #expect(s.pedidos.count == 1); await fecharLoja(m, w)
    }
    @Test func senhaPerguntaNaPrimeiraVezEFicaPresaAoEndereco() async throws {
        let s = try await servidor(), outro = try await servidor(), (m, e, w, _) = try await naTelaDeRotas(), k = "GET /api/pedidos", r = try abrirRota(e, k)
        e.rotas.escolher("ACESSO_LOJA"); #expect(e.rotas.acesso == nil)
        e.rotas.endereco = s.endereco; e.rotas.escolher("ACESSO_LOJA"); #expect(e.rotas.acesso == AcessoRota(nome: "ACESSO_LOJA", origem: s.endereco))
        m.rodarRota(r, em: e.rotas); let p = try #require(m.pergunta); #expect(p.titulo == "Enviar a senha?" && p.texto.contains("ACESSO_LOJA") && p.trecho?.contains("Authorization: Bearer ••• (ACESSO_LOJA)") == true && p.trecho?.contains("inventada") == false)
        m.fecharPergunta(); try await pausarLoja(); #expect(s.pedidos.isEmpty)
        m.rodarRota(r, em: e.rotas); m.pergunta?.fazer(); m.fecharPergunta(); let c = try #require(try await chegou(e, k))
        // Chega inteira ao servidor, que a devolve, e a tela não a mostra.
        #expect(s.pedidos.first?.cabecalho("Authorization") == "Bearer " + Self.senha && c.lida.copia?.contains("\"senha\": \"Bearer •••\"") == true && !"\(c.lida)".contains("inventada"))
        // Da segunda vez vai direto.
        m.rodarRota(r, em: e.rotas); #expect(m.pergunta == nil); _ = try await chegou(e, k); #expect(s.pedidos.count == 2)
        for u in try FileManager.default.subpathsOfDirectory(atPath: m.armazem.raiz.path).map({ m.armazem.raiz.appending(path: $0) }) where (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { #expect(try Data(contentsOf: u).range(of: Data("inventada".utf8)) == nil, "\(u.lastPathComponent)") }
        #expect(m.armazem.rotas()[e.pasta.path]?.acesso?.nome == "ACESSO_LOJA")
        // Outro endereço, outra escolha: a senha sai, e o pedido vai sem ela.
        e.rotas.endereco = outro.endereco; #expect(e.rotas.acesso == nil && e.rotas.senhaSaiu); m.rodarRota(r, em: e.rotas); #expect(m.pergunta == nil); _ = try await chegou(e, k); #expect(outro.pedidos.count == 1 && outro.pedidos[0].cabecalho("Authorization") == nil)
        // Uma senha apagada do cofre não vai como se estivesse vazia.
        e.rotas.escolher("ACESSO_OUTRO"); m.rodarRota(r, em: e.rotas); m.pergunta?.fazer(); m.fecharPergunta(); #expect(try await chegou(e, k) == nil); #expect(outro.pedidos.count == 1)
        if case .falhou(let t)? = e.rotas.fins[k] { #expect(t == ErroPedido.semSenha.localizedDescription) }
        await fecharLoja(m, w)
    }
    @Test func seguirECancelarSaoDaPessoa() async throws {
        let s = try await servidor(), (m, e, w, h) = try await naTelaDeRotas(), k = "GET /saude", r = try abrirRota(e, k)
        e.rotas.endereco = s.endereco; m.rodarRota(r, em: e.rotas); let c = try #require(try await chegou(e, k)); #expect(c.codigo == 302 && c.lida.vaiPara == s.endereco + "/api/pedidos" && s.pedidos.count == 1); try await pausarLoja(); try foto(h, "rotas-seguir")
        m.seguirRota(k, em: e.rotas); try await esperarLoja("seguir") { if case .chegou(let x)? = e.rotas.fins[k] { x.codigo == 200 } else { false } }; #expect(s.pedidos.map(\.linha) == ["GET /saude HTTP/1.1", "GET /api/pedidos HTTP/1.1"])
        let lenta = try abrirRota(e, "GET /api/clientes"), n = "GET /api/clientes"; m.rodarRota(lenta, em: e.rotas); try await esperarLoja("o pedido") { s.pedidos.count == 3 }; #expect(e.rotas.andando[n] != nil && e.rotas.aba == .resposta); try await pausarLoja(); try foto(h, "rotas-esperando")
        // Outro clique em rodar não manda de novo.
        m.rodarRota(lenta, em: e.rotas); try await clicar(w, 590, h.bounds.height - 14 - 17); #expect(try await chegou(e, n) == nil); #expect(e.rotas.andando.isEmpty && s.pedidos.count == 3)
        if case .falhou(let t)? = e.rotas.fins[n] { #expect(t == "Você cancelou.") }
        await fecharLoja(m, w)
    }
    /// Um sistema que devolve a senha dentro do endereço: seguir a entregaria a outro site e a mostraria na tela.
    @Test func senhaNoEnderecoNaoSegue() async throws {
        let outro = try await servidor(), s = try await ServidorDeTeste { [outro] p in .ir("\(outro.endereco)/x?k=" + String((p.cabecalho("Authorization") ?? "").dropFirst(7))) }, (m, e, w, _) = try await naTelaDeRotas(), k = "GET /api/pedidos", r = try abrirRota(e, k)
        try m.cofre.guardar(Self.senha, nome: "ACESSO_LOJA"); m.acessos = [Acesso(nome: "ACESSO_LOJA", descricao: "Chave inventada")]; e.rotas.endereco = s.endereco; e.rotas.escolher("ACESSO_LOJA")
        m.rodarRota(r, em: e.rotas); let p = try #require(m.pergunta); #expect(p.perigo && p.texto.contains("passa a conhecê-la")); m.fecharPergunta(); p.fazer(); let c = try #require(try await chegou(e, k)); #expect(c.senhaNoEndereco && c.lida.vaiPara?.contains(Self.senha) == false)
        m.seguirRota(k, em: e.rotas); try await pausarLoja(); #expect(m.aviso?.contains("não segue") == true && outro.pedidos.isEmpty && e.rotas.andando.isEmpty); await fecharLoja(m, w)
    }
    @Test func senhaDisfarcadaNoEndereco() {
        let s = "in/ve+nta da9"
        for t in ["k=in/ve+nta%20da9", "k=in%2fve%2bnta%20da9", "k=in%2Fve%2Bnta+da9&nome=caf%E9", "x=%E9&k=%69n%2Fve%2Bnta%20da9", "next=https%3A%2F%2Fa.com%2F%3Ft%3Din%252Fve%252Bnta%2520da9"] { #expect(ModeloPainel.leva(URL(string: "http://localhost:1/?" + t), s), "\(t)") }
        for t in ["k=1", "x=%E9", "x=100%25"] { #expect(!ModeloPainel.leva(URL(string: "http://localhost:1/?" + t), s), "\(t)") }
    }
    @Test func oDigitadoSobreviveAsMudancasNoCodigo() async throws {
        let (m, e, w, _) = try await naTelaDeRotas(), k = "GET /api/pedidos/:id", f = e.ferramentas, r = try abrirRota(e, k); e.rotas.endereco = "localhost:3000"
        m.rodarRota(r, em: e.rotas); #expect(e.rotas.recados[k] == ErroPedido.falta("id").localizedDescription); e.rotas.mudar(r) { $0.valores[1] = "a/b" }; #expect(e.rotas.recados[k] == nil && (try? e.rotas.url(r).absoluteString) == "http://localhost:3000/api/pedidos/a%2Fb")
        // O Claude pôs linhas no alto do arquivo e uma rota nova: a rota à mostra e o que foi digitado continuam.
        let u = e.pasta.appending(path: "src/servidor.js"), t = try String(contentsOf: u, encoding: .utf8); try Data(("// nova\n// nova\n" + t + "app.get('/a', (q, s) => s.send('a'))\n").utf8).write(to: u)
        await f.lerRotas(); try await pausarLoja(); let nova = try rota(e, k); #expect(nova.linha == r.linha + 2 && f.rotas?.first?.caminho == "/a" && f.rota == nova.id && e.rotas.chave == k && e.rotas.rascunho(nova).valores[1] == "a/b")
        await fecharLoja(m, w)
    }
    /// O que ficou guardado de outra vez: vale o endereço, e a senha só com ele e se ainda existir.
    @Test func lembraOEndereco() async throws {
        let m = try modelo(canais: 0), p = URL(filePath: "/p/loja"), q = URL(filePath: "/p/outra"), s = try EnderecoSistema(lendo: "https://loja.invalid"); m.acessos = [Acesso(nome: "ACESSO_LOJA", descricao: "x")]
        try m.armazem.salvar([p.path: AjustesRotas(endereco: s, acesso: AcessoRota(nome: "ACESSO_LOJA", origem: s.origem)), q.path: AjustesRotas(endereco: s, acesso: AcessoRota(nome: "ACESSO_SUMIU", origem: s.origem))])
        let a = EstadoRotas(p, m.motoresDoCodigo), b = EstadoRotas(q, m.motoresDoCodigo); m.lembrarRotas(a); m.lembrarRotas(b)
        #expect(a.endereco == s.texto && a.acesso?.nome == "ACESSO_LOJA" && b.endereco == s.texto && b.acesso == nil)
        // Meio endereço não apaga o que estava guardado; o campo vazio, sim.
        a.endereco = "https://"; m.guardarRotas(a); #expect(m.armazem.rotas()[p.path]?.endereco == s); a.endereco = ""; m.guardarRotas(a); #expect(m.armazem.rotas()[p.path] == AjustesRotas() && m.armazem.rotas()[q.path]?.endereco == s)
    }

    // MARK: fotos

    @Test func fotosRotasEscuro960() async throws { try await fotosDasRotas(false, 960) }
    @Test func fotosRotasEscuro1900() async throws { try await fotosDasRotas(false, 1900) }
    @Test func fotosRotasClaro960() async throws { try await fotosDasRotas(true, 960) }
    @Test func fotosRotasClaro1900() async throws { try await fotosDasRotas(true, 1900) }
    private func fotosDasRotas(_ claro: Bool, _ l: Double) async throws {
        guard ProcessInfo.processInfo.environment["FOTOS"] != nil else { return }
        let n = "rotas-\(Int(l))-\(claro ? "claro" : "escuro")", s = try await servidor(), (m, e, w, h) = try await naTelaDeRotas(l, l == 960 ? 640 : 1054, claro: claro), t = e.rotas
        let tirar = { (x: String) in try await self.pausarLoja(500); try self.foto(h, "\(n)-\(x)") }
        _ = try abrirRota(e, "GET /api/pedidos"); try await tirar("1-vazia")
        t.endereco = s.endereco; t.escolher("ACESSO_LOJA"); let g = try rota(e, "GET /api/pedidos"); t.mudar(g) { $0.parametros = [.init(nome: "pagina", valor: "1")] }; try await tirar("2-pedido")
        t.mudar(g) { $0.parametros = [] }; m.rodarRota(g, em: t); m.pergunta?.fazer(); m.fecharPergunta(); _ = try await chegou(e, "GET /api/pedidos"); try await tirar("3-resposta")
        t.aba = .rodar; let p = try abrirRota(e, "PUT /api/pedidos/:id"); t.mudar(p) { $0.valores[1] = "12"; $0.corpo = "{\n  \"cliente\": \"Bia\",\n  \"total\": 120.50,\n}" }; try await tirar("4-corpo")
        t.endereco = "https://loja.exemplo.invalid"; m.rodarRota(p, em: t); try await tirar("5-pergunta"); m.fecharPergunta()
        t.endereco = "http://loja.exemplo.invalid"; try await tirar("6-recusado"); t.aba = .codigo; try await tirar("7-codigo")
        await fecharLoja(m, w)
    }
}
