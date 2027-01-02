import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O projeto inteiro no Docker, com um `docker` de mentira que anota como foi chamado. O de verdade nunca roda.
extension RolagemTestes {
    /// A loja com um Docker.app de mentira e os containers dados: (letra do id, nome, imagem, estado, situação, serviço, projeto, pasta ou nada, portas).
    private typealias Falso = (id: String, nome: String, imagem: String, estado: String, situacao: String, servico: String, projeto: String, pasta: String?, portas: String)
    private static let app: Falso = ("a", "loja-app-1", "loja-app", "running", "Up 3 hours", "app", "loja", nil, "127.0.0.1:3000->3000/tcp"), db: Falso = ("b", "loja-db-1", "postgres:16-alpine", "exited", "Exited (0) 2 days ago", "db", "loja", nil, "")
    private static let cache: Falso = ("d", "loja-cache-1", "redis:7", "running", "Up 3 hours", "cache", "loja", nil, "6379/tcp"), vizinho: Falso = ("c", "outro-web-1", "nginx", "running", "Up 5 minutes (unhealthy)", "web", "outro", "/outro", "0.0.0.0:8080->80/tcp, 0.0.0.0:8443->443/tcp")
    private func noDocker(_ l: [Falso], _ largura: Double = 960, _ altura: Double = 640, claro: Bool = temaDaRodada == .light, subir: String = "echo 'Container loja-db-1  Started'") async throws -> (ModeloPainel, EspacoProjeto, NSWindow, NSView) {
        let (m, e, w, h) = try await abrirLoja(largura, altura, claro: claro, git: false)
        try trocar(m, e, l)
        _ = try programaDaLoja(m.casa, "docker", "echo \"$@\" >> '\(m.casa.path)/docker.log'\ncase \"$*\" in\n*' up '*) \(subir);;\nlogs*) i=1; while [ $i -le 60 ]; do echo \"pedido $i recebido\"; i=$((i+1)); done;;\nps*) cat '\(m.casa.path)/ps.json';;\nexec*) echo 'dentro do container'; cat;;\nesac\n")
        let p = m.casa.appending(path: "Docker.app"); try porNaLoja(p, "Contents/Resources/cli-plugins/docker-compose", "#!/bin/sh\n"); chmod(p.path + "/Contents/Resources/cli-plugins/docker-compose", 0o755)
        e.projetoDocker.aplicativo = { p }
        e.ferramentas.atual = .containers; await e.ferramentas.olharDocker(); try await esperarLoja("os registros") { !l.contains { $0.servico == "app" } || e.ferramentas.registros != nil }
        return (m, e, w, h)
    }
    private func trocar(_ m: ModeloPainel, _ e: EspacoProjeto, _ l: [Falso]) throws {
        try porNaLoja(m.casa, "ps.json", l.map { c in #"{"ID":"\#(String(repeating: c.id, count: 64))","Names":"\#(c.nome)","Image":"\#(c.imagem)","State":"\#(c.estado)","Status":"\#(c.situacao)","Ports":"\#(c.portas)","Labels":"com.docker.compose.service=\#(c.servico),com.docker.compose.project=\#(c.projeto),com.docker.compose.project.working_dir=\#(c.pasta ?? e.pasta.path)"}"# + "\n" }.joined())
    }
    /// O que o Docker recebeu, menos as leituras de sempre.
    private func acoes(_ m: ModeloPainel) -> [String] { ((try? String(contentsOf: m.casa.appending(path: "docker.log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init).filter { !$0.hasPrefix("ps ") && !$0.hasPrefix("logs ") } }
    private func sim(_ m: ModeloPainel, _ acao: String) throws { let p = try #require(m.pergunta); #expect(p.acao == acao); m.fecharPergunta(); p.fazer() }

    @Test func projetoSobeParaEDerrubaSoComOSim() async throws {
        let (m, e, w, _) = try await noDocker([Self.vizinho]), p = e.projetoDocker, f = e.ferramentas, arq = "docker-compose.yml", pasta = e.pasta.path
        let subir = "compose -p loja -f \(m.armazem.raiz.appending(path: "docker-compose/loja.yml").path) --project-directory \(pasta) up -d"
        // Olhar não roda nada além das leituras.
        #expect(p.situacao(arq, f.docker).containers.isEmpty && acoes(m) == [])
        try await pausarLoja(600); try await clicar(w, 913, 155); try await esperarLoja("a pergunta") { m.pergunta != nil }
        // A primeira vez é vermelha, e mostra os serviços e as portas sem nenhuma senha.
        let q = try #require(m.pergunta); #expect(q.perigo && q.trecho == "app: montado pelo próprio projeto, porta 3000:3000\ndb: postgres:16-alpine\ncache: redis:7" && q.texto.contains("roda os programas deste projeto") && q.texto.contains("primeira vez") && !"\(q)".contains("inventada"))
        m.fecharPergunta(); try await pausarLoja(); #expect(acoes(m) == [] && e.terminais.isEmpty)
        // Com o sim, sobe num terminal, à vista. Num Mac ocupado, ele pode acabar entre duas olhadas.
        await m.pedirParaSubir(arq, em: e, construir: false); try sim(m, "Subir"); try await esperarLoja("o terminal") { p.subida != nil || acoes(m) == [subir] }; #expect(e.mostraTerminal && e.terminais.count == 1 && e.terminais.first?.pasta.lastPathComponent == "vazia")
        try trocar(m, e, [Self.app, Self.db, Self.cache, Self.vizinho]); try await esperarLoja("subir") { p.subida == nil }; #expect(acoes(m) == [subir] && p.recado == nil)
        await f.olharDocker(); #expect(p.situacao(arq, f.docker).nomes == ["loja"] && p.situacao(arq, f.docker).noAr.map(\.nome) == ["loja-app-1", "loja-cache-1"])
        await m.pedirParaSubir(arq, em: e, construir: true); #expect(m.pergunta?.perigo == false && m.pergunta?.texto.contains("primeira vez") == false); try sim(m, "Construir"); try await esperarLoja("construir") { acoes(m).count == 2 && p.subida == nil }; #expect(acoes(m).last == subir + " --build")
        // Parar e derrubar: a pergunta diz quem para, e só o nome do projeto vai para o Docker.
        m.pedirParaPararTudo(arq, em: e); #expect(m.pergunta?.trecho == "loja-app-1\nloja-cache-1" && m.pergunta?.texto.contains("Os 2 containers") == true); m.fecharPergunta(); try await pausarLoja(); #expect(acoes(m).count == 2)
        m.pedirParaPararTudo(arq, em: e); try sim(m, "Parar tudo"); try await esperarLoja("parar") { acoes(m).count == 3 && p.fazendo == nil }; #expect(acoes(m).last == "compose -p loja stop" && p.recado == nil)
        m.pedirParaDerrubar(arq, em: e); #expect(m.pergunta?.perigo == true && m.pergunta?.texto.contains("nasce vazio") == false); m.fecharPergunta(); try await pausarLoja(); #expect(acoes(m).count == 3)
        m.pedirParaDerrubar(arq, em: e); try sim(m, "Derrubar"); try await esperarLoja("derrubar") { acoes(m).count == 4 && p.fazendo == nil }; #expect(acoes(m).last == "compose -p loja down")
        // Remover vale para um só, pelo número dele.
        let c = try #require(p.situacao(arq, f.docker).containers.first { $0.servico == "db" }); m.pedirParaRemover(c, em: e); #expect(m.pergunta?.perigo == true); m.fecharPergunta(); try await pausarLoja(); #expect(acoes(m).count == 4)
        m.pedirParaRemover(c, em: e); try sim(m, "Remover"); try await esperarLoja("remover") { acoes(m).count == 5 && p.fazendo == nil }; #expect(acoes(m).last == "rm " + String(repeating: "b", count: 64))
        #expect(acoes(m).allSatisfy { a in !["--yes", " -v", "--rmi", "prune", "config", "inspect"].contains { a.contains($0) } })
        await fecharLoja(m, w)
    }
    @Test func composeQueAlcancaOMacNaoSobe() async throws {
        let (m, e, w, _) = try await noDocker([]), arq = "docker-compose.yml", p = e.projetoDocker
        try porNaLoja(e.pasta, arq, "services:\n  app:\n    image: x\n    privileged: true\n    volumes: [\"/var/run/docker.sock:/x\"]\n")
        for construir in [false, true] {
            await m.pedirParaSubir(arq, em: e, construir: construir)
            #expect(m.pergunta?.titulo == "A Trupe não sobe este projeto" && m.pergunta?.trecho == "O serviço “app” pede poderes de administrador (privileged, linha 4).\nO serviço “app” quer mandar no Docker deste Mac (docker.sock, linha 5)." && m.pergunta?.texto.contains("terminal") == true)
        }
        // O botão só abre um terminal comum na pasta: quem confia escreve o comando.
        try sim(m, "Abrir o terminal"); try await esperarLoja("o terminal") { e.terminais.count == 1 }; #expect(e.terminais.first?.pasta.standardizedFileURL.path == e.pasta.path && e.terminais.first?.titulo == "zsh" && p.subida == nil && acoes(m) == [])
        // Trocado depois da pergunta, o arquivo não sobe com o sim que era de outro.
        try porNaLoja(e.pasta, arq, "services:\n  app:\n    image: x\n"); await m.pedirParaSubir(arq, em: e, construir: false)
        try porNaLoja(e.pasta, arq, "services:\n  app:\n    image: x\n    ports: [\"80:80\"]\n"); try sim(m, "Subir"); try await esperarLoja("o recado") { p.recado != nil }
        #expect(p.recado == ErroDocker.composeMudou.localizedDescription && e.terminais.count == 1 && acoes(m) == [])
        await fecharLoja(m, w)
    }
    @Test func nomeIgualAoDeOutroProjetoNaoMexe() async throws {
        var outro = Self.vizinho; outro.projeto = "loja"
        let (m, e, w, _) = try await noDocker([outro]), arq = "docker-compose.yml", p = e.projetoDocker
        await m.pedirParaSubir(arq, em: e, construir: false); #expect(m.pergunta == nil && p.recado?.contains("/outro") == true)
        try trocar(m, e, [Self.app, Self.db]); await e.ferramentas.olharDocker()
        // O outro aparece entre a pergunta e o sim: os nomes são relidos na hora.
        for (pedir, acao) in [({ m.pedirParaPararTudo(arq, em: e) }, "Parar tudo"), ({ m.pedirParaDerrubar(arq, em: e) }, "Derrubar")] {
            p.recado = nil; try trocar(m, e, [Self.app, Self.db]); await e.ferramentas.olharDocker(); pedir(); try trocar(m, e, [Self.app, Self.db, outro]); try sim(m, acao); try await esperarLoja("o recado") { p.recado != nil && p.fazendo == nil }
            #expect(p.recado?.contains("/outro") == true && acoes(m) == [])
        }
        // Quem já está no Docker com outro nome continua com ele, em vez de virar um segundo projeto.
        var antigo = Self.app; antigo.projeto = "loja-velha"; try trocar(m, e, [antigo]); await e.ferramentas.olharDocker(); p.recado = nil
        await m.pedirParaSubir(arq, em: e, construir: false); try sim(m, "Subir"); try await esperarLoja("subir") { acoes(m).count == 1 && p.subida == nil }; #expect(acoes(m)[0].hasPrefix("compose -p loja-velha -f "))
        await fecharLoja(m, w)
    }
    @Test func subidaQueFalhaAvisaEBancoSemVolumeTambem() async throws {
        let (m, e, w, _) = try await noDocker([Self.app, Self.db], subir: "echo 'network web not found'; sleep 0.4; exit 1"), arq = "docker-compose.yml", p = e.projetoDocker
        await m.pedirParaSubir(arq, em: e, construir: false); try sim(m, "Subir"); try await esperarLoja("o terminal") { p.subindo }
        // Enquanto sobe, nada mais mexe no projeto.
        #expect(p.ocupado); await p.parar(arq, e.ferramentas); #expect(!acoes(m).contains { $0.hasSuffix("stop") })
        try await esperarLoja("o fim") { p.subida == nil }; #expect(p.recado?.contains("terminal") == true)
        // Fechar o terminal no meio é cancelar: não vira erro.
        await m.pedirParaSubir(arq, em: e, construir: false); try sim(m, "Subir"); try await esperarLoja("o terminal") { p.subindo }; #expect(p.recado == nil); m.fecharTerminal(try #require(e.terminais.last), de: e); try await esperarLoja("o fim") { p.subida == nil }; #expect(p.recado == nil && !p.ocupado)
        try porNaLoja(e.pasta, arq, "services:\n  db:\n    image: postgres:16-alpine\n  app:\n    image: x\n"); await e.ferramentas.olharProjeto()
        m.pedirParaDerrubar(arq, em: e); #expect(m.pergunta?.texto.contains("“db” guarda os dados só dentro do container") == true && m.pergunta?.texto.contains("nasce vazio") == true); m.fecharPergunta()
        await fecharLoja(m, w)
    }
    @Test func terminalDentroNavegadorEAoVivo() async throws {
        let (m, e, w, h) = try await noDocker([Self.app, Self.db, Self.vizinho]), f = e.ferramentas, log = m.casa.appending(path: "docker.log")
        e.projetoDocker.emUso = { true }; try await pausarLoja(500); _ = h
        func leituras() -> Int { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").components(separatedBy: "\nlogs ").count }
        var antes = leituras(); try await pausarLoja(2500); #expect(leituras() - antes <= 1)
        e.projetoDocker.aoVivo = true; antes = leituras(); try await pausarLoja(3600); #expect(leituras() - antes >= 3 && f.registros?.contains("pedido 60") == true)
        // Os botões do container, do lado do nome dele: o navegador pergunta, e o terminal abre.
        try await clicar(w, 712, 213); #expect(m.link?.absoluteString == "http://localhost:3000"); m.fecharPergunta(); try await pausarLoja()
        // Com mais de uma porta, a pessoa escolhe qual abrir.
        f.item = String(repeating: "c", count: 64); try await pausarLoja(600); try await clicar(w, 712, 213); try await pausarLoja(); #expect(m.listaAberta && m.link == nil); try await clicar(w, 400, 560); try await pausarLoja(); #expect(!m.listaAberta)
        // Num container parado não há o que acompanhar.
        f.item = "docker-compose.yml:db"; try await pausarLoja(600); antes = leituras(); try await pausarLoja(2500); #expect(leituras() - antes <= 1)
        guard case .ligado(let l)? = f.docker, let c = l.first(where: { $0.servico == "app" }) else { Issue.record("deveria estar ligado"); return }
        f.item = nil; try await pausarLoja(500); try await clicar(w, 748, 213); try await esperarLoja("o exec") { !acoes(m).isEmpty }
        #expect(acoes(m) == ["exec -it \(c.id) sh -c command -v bash >/dev/null 2>&1 && exec bash || exec sh"] && e.terminais.count == 1 && m.pergunta == nil)
        // O navegador só abre depois da pergunta de sempre, e só neste Mac.
        m.link = PortaLocal.endereco(try #require(PortaLocal.ler(c.portas).first)); #expect(m.perguntaAberta?.texto == "http://localhost:3000"); m.fecharPergunta()
        await fecharLoja(m, w)
    }
    /// Dois arquivos com um serviço de mesmo nome: o container de um não aparece como se fosse do outro.
    @Test func cadaArquivoTemOsSeusContainers() async throws {
        let (m, e, w, _) = try await noDocker([Self.app, Self.vizinho]), p = e.projetoDocker, f = e.ferramentas
        try porNaLoja(e.pasta, "deploy/compose.yml", "services:\n  app:\n    image: x\n"); await f.olharProjeto()
        #expect(p.situacao("docker-compose.yml", f.docker).noAr.count == 1 && p.situacao("deploy/compose.yml", f.docker).containers.isEmpty && p.lugar("deploy/compose.yml") == e.pasta.path + "/deploy")
        // Parar o que não está no Docker não vira um pedido sem nome.
        await p.parar("deploy/compose.yml", f); #expect(p.recado == ErroDocker.projetoDesconhecido.localizedDescription && acoes(m) == [])
        f.item = "deploy/compose.yml:app"; try await pausarLoja(700); #expect(f.registros == nil); f.item = "docker-compose.yml:app"; try await esperarLoja("os registros") { f.registros != nil }
        await fecharLoja(m, w)
    }
    @Test func oArquivoPrincipalVemPrimeiro() {
        #expect(EstadoProjetoDocker.principal(["docker-compose.override.yml", "docker-compose.yml", "deploy/compose.yml"]) == "docker-compose.yml" && EstadoProjetoDocker.principal(["docker-compose.prod.yml"]) == "docker-compose.prod.yml" && EstadoProjetoDocker.principal([]) == nil)
        #expect(EstadoProjetoDocker.comando("deploy/compose.yml") == "docker compose up -d" && EstadoProjetoDocker.comando("docker-compose.prod.yml") == "docker compose -f docker-compose.prod.yml up -d" && EstadoProjetoDocker.comando("docker-compose;rm x.yml") == "docker compose up -d")
    }

    @Test func fotosContainersEscuro960() async throws { try await fotosContainers(false, 960) }
    @Test func fotosContainersEscuro1900() async throws { try await fotosContainers(false, 1900) }
    @Test func fotosContainersClaro960() async throws { try await fotosContainers(true, 960) }
    @Test func fotosContainersClaro1900() async throws { try await fotosContainers(true, 1900) }
    private func fotosContainers(_ claro: Bool, _ l: Double) async throws {
        guard ProcessInfo.processInfo.environment["FOTOS"] != nil else { return }
        let s = "cont-\(Int(l))-\(claro ? "claro" : "escuro")", (m, e, w, h) = try await noDocker([Self.app, Self.db, Self.cache, Self.vizinho], l, l == 960 ? 640 : 1054, claro: claro, subir: "echo '[+] Running 2/3'; echo ' ✔ Container loja-db-1     Started'; echo ' ✔ Container loja-cache-1  Running'; echo ' ⠿ Container loja-app-1    Starting'; sleep 30"), f = e.ferramentas, arq = "docker-compose.yml"
        try await pausarLoja(600); try foto(h, "\(s)-1-no-ar"); e.projetoDocker.aoVivo = true; f.item = "docker-compose.yml:db"; try await pausarLoja(900); try foto(h, "\(s)-2-parado")
        f.item = String(repeating: "c", count: 64); try await pausarLoja(900); try foto(h, "\(s)-3-vizinho"); try await clicar(w, l == 960 ? 712 : 1652, 213); try await pausarLoja(500); try foto(h, "\(s)-9-portas"); try await clicar(w, 400, 560); f.item = nil
        await m.pedirParaSubir(arq, em: e, construir: false); try await pausarLoja(500); try foto(h, "\(s)-4-pergunta"); try sim(m, "Subir"); try await esperarLoja("subindo") { e.projetoDocker.subindo }; try await pausarLoja(1200); try foto(h, "\(s)-5-subindo")
        // Registros que andam: cada leitura traz linhas novas.
        e.projetoDocker.emUso = { true }; _ = try programaDaLoja(m.casa, "docker", "case \"$*\" in\nlogs*) n=$(( $(date +%s) % 1000 )); i=$((n*3)); while [ $i -le $((n*3+200)) ]; do echo \"pedido $i recebido\"; i=$((i+1)); done; echo \"ultimo $n\";;\nps*) cat '\(m.casa.path)/ps.json';;\nesac\n")
        try await pausarLoja(3500); try foto(h, "\(s)-11-ao-vivo")
        m.fecharTerminal(try #require(e.terminais.last), de: e); try await esperarLoja("o fim") { !e.projetoDocker.ocupado }
        m.pedirParaDerrubar(arq, em: e); try await pausarLoja(500); try foto(h, "\(s)-6-derrubar"); m.fecharPergunta()
        try porNaLoja(e.pasta, "deploy/compose.yml", "services:\n  app:\n    image: loja\n    privileged: true\n    network_mode: host\n    volumes: [\"/var/run/docker.sock:/x\", \"~/.ssh:/y\"]\n"); await f.olharProjeto()
        await m.pedirParaSubir("deploy/compose.yml", em: e, construir: false); try await pausarLoja(500); try foto(h, "\(s)-7-recusado"); m.fecharPergunta()
        e.projetoDocker.recado = ErroDocker.nomeDeOutro("“/Users/ana/Projetos/outra-loja”").localizedDescription; try await pausarLoja(500); try foto(h, "\(s)-8-recado"); e.projetoDocker.recado = nil
        try trocar(m, e, [Self.vizinho]); await f.olharDocker(); try porNaLoja(e.pasta, arq, "services:\n  app:\n    build: .\n    ports: [\"3000:3000\"]\n    networks: [web]\n  db:\n    image: postgres:16-alpine\nnetworks:\n  web: { external: true }\n")
        await m.pedirParaSubir(arq, em: e, construir: false); try await pausarLoja(500); try foto(h, "\(s)-12-primeira-vez"); m.fecharPergunta()
        _ = try programaDaLoja(m.casa, "docker", "exit 1\n"); await f.olharDocker(); try await pausarLoja(700); try foto(h, "\(s)-10-desligado"); await fecharLoja(m, w)
    }
}
