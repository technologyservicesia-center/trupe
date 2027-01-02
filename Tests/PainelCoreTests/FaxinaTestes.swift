import Foundation
import Testing
@testable import PainelCore

/// Tudo em uma pasta de mentira; a lixeira também é de mentira.
@Suite struct FaxinaTestes {
    let casa: URL, agora = Date()
    init() throws {
        casa = PastaDeTeste.nova("faxina", real: true)
        try FileManager.default.createDirectory(at: casa, withIntermediateDirectories: true)
    }
    /// Cria um arquivo parado há tantos dias, com as pastas dele também antigas.
    @discardableResult func criar(_ p: String, dias: Double, lidoHa: Double? = nil, bytes: Int = 9000, _ texto: String? = nil) throws -> URL {
        let u = casa.appending(path: p)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ((texto ?? (p.hasSuffix(".git/index") ? "DIRC\0\0\0\u{2}\0\0\0\0vazio" : nil)).map { Data($0.utf8) } ?? Data(repeating: 7, count: bytes)).write(to: u)
        func datar(_ x: URL, _ lido: Double) {
            let m = agora.timeIntervalSince1970 - dias * 86400, a = agora.timeIntervalSince1970 - lido * 86400
            var t = [timeval(tv_sec: Int(a), tv_usec: 0), timeval(tv_sec: Int(m), tv_usec: 0)]
            utimes(x.path, &t)
        }
        datar(u, lidoHa ?? dias)
        var pai = u.deletingLastPathComponent()
        while pai.path != casa.path { datar(pai, dias); pai = pai.deletingLastPathComponent() }
        return u
    }
    func nomes(_ a: AjustesFaxina = AjustesFaxina(), em: Date? = nil) -> [String] { Faxina(casa: casa).procurar(a, agora: em ?? agora).achados.map(\.nome) }

    /// O endereço guardado na lista não pode responder com a data da hora da busca.
    @Test func arquivoSoltoQueMudouDepoisDaBuscaFica() throws {
        let u = try criar("Library/Caches/solto.db", dias: 60), f = Faxina(casa: casa), lista = f.procurar(AjustesFaxina(), agora: agora).achados
        #expect(lista.map(\.nome) == ["solto.db"])
        try Data("mudou".utf8).write(to: u)
        #expect(f.limpar(lista) { _ in }.isEmpty)
    }
    @Test func achaSoOQueEstaParadoNosLugaresConhecidos() throws {
        try criar("Library/Caches/com.loja.app/a/b.db", dias: 60)
        try criar("Library/Caches/com.usado.app/velho.db", dias: 60); try criar("Library/Caches/com.usado.app/novo.db", dias: 1)
        try criar("Library/Caches/com.lido.app/x.db", dias: 60, lidoHa: 2)
        for p in ["com.apple.Safari", "com.anthropic.claudefordesktop", "claude-cli-nodejs", "GeoServices", "familycircled", "JetBrains", "pypoetry", "ms-playwright", ".escondido"] { try criar("Library/Caches/\(p)/x", dias: 300) }
        try criar("Library/Logs/App/registro.log", dias: 60)
        try criar("Library/Developer/Xcode/DerivedData/Projeto-abc/i.o", dias: 60)
        try criar(".npm/_cacache/x/y", dias: 60); try criar(".npm/importante", dias: 300)
        try criar("Documents/contrato.dmg", dias: 300); try criar("Library/Application Support/App/dados", dias: 300)
        #expect(nomes() == ["com.loja.app", "npm", "Projeto-abc", "App"])
        var a = AjustesFaxina(); a.diasArquivos = 90
        #expect(nomes(a).isEmpty)
        a.diasArquivos = 30; a.tipos = [.registros]
        #expect(nomes(a) == ["App"])
    }
    @Test func emDownloadsSoInstaladorESobra() throws {
        // O que conta é o dia em que o arquivo chegou à pasta, e aqui todos acabaram de chegar.
        for n in ["Programa.dmg", "Pacote.PKG", "video.mp4", "contrato.pdf", "filme.crdownload", "planilha.xlsx"] { try criar("Downloads/\(n)", dias: 400) }
        // Pasta com nome de instalador guarda documentos; a do Safari é mesmo um download parado.
        try criar("Downloads/Contratos.pkg/contrato.pdf", dias: 400); try criar("Downloads/Livro.part/capitulo.docx", dias: 400); try criar("Downloads/musica.mp3.download/musica.mp3", dias: 400)
        #expect(nomes().isEmpty)
        let achados = Faxina(casa: casa).procurar(AjustesFaxina(), agora: agora.addingTimeInterval(40 * 86400)).achados
        #expect(achados.map(\.nome) == ["Pacote.PKG", "Programa.dmg", "filme.crdownload", "musica.mp3.download", "contrato.pdf", "planilha.xlsx", "video.mp4"])
        #expect(achados.filter(\.conferir).map(\.nome) == ["Programa.dmg", "contrato.pdf", "planilha.xlsx", "video.mp4"])
    }
    @Test func naoSegueAtalhos() throws {
        let fora = try criar("Fotos/x.jpg", dias: 300).deletingLastPathComponent()
        try criar("Library/Caches/com.loja.app/x", dias: 60)
        try FileManager.default.createSymbolicLink(at: casa.appending(path: "Library/Caches/com.atalho.app"), withDestinationURL: fora)
        #expect(nomes() == ["com.loja.app"])
        // A pasta inteira trocada por atalho também não vale.
        try FileManager.default.createDirectory(at: casa.appending(path: "Library/Developer/Xcode"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: casa.appending(path: "Library/Developer/Xcode/DerivedData"), withDestinationURL: casa.appending(path: "Fotos"))
        #expect(nomes() == ["com.loja.app"])
    }
    @Test func atalhoNoMeioDoCaminhoTambemNaoVale() throws {
        try criar("Externo/Xcode/DerivedData/Projeto/x.o", dias: 60)
        try FileManager.default.createDirectory(at: casa.appending(path: "Library"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: casa.appending(path: "Library/Developer"), withDestinationURL: casa.appending(path: "Externo"))
        #expect(nomes().isEmpty)
    }
    @Test func appAbertoFicaDeFora() throws {
        for p in ["com.loja.app", "com.loja.app.ShipIt", "com.loja.apple2", "com.loja.outro"] { try criar("Library/Caches/\(p)/x", dias: 60) }
        try criar("Library/Developer/Xcode/DerivedData/Aberto/Loja.app/x", dias: 60); try criar("Library/Developer/Xcode/DerivedData/Fechado/Loja.app/x", dias: 60)
        let f = Faxina(casa: casa, abertos: ["com.loja.app", casa.appending(path: "Library/Developer/Xcode/DerivedData/Aberto/Loja.app").path])
        let lista = f.procurar(AjustesFaxina(), agora: agora).achados
        #expect(lista.map(\.nome) == ["com.loja.outro", "Fechado"])
        // Aberto depois da busca: também não sai.
        #expect(Faxina(casa: casa, abertos: ["com.loja.outro"]).limpar(lista) { _ in }.map(\.nome) == ["Fechado"])
    }
    @Test func pastaSemPermissaoEAvisadaENaoEntraPelaMetade() throws {
        try criar("Library/Caches/com.loja.app/fechada/x", dias: 60)
        let fechada = casa.appending(path: "Library/Caches/com.loja.app/fechada"), logs = casa.appending(path: "Library/Logs")
        try criar("Library/Logs/App/x", dias: 60)
        chmod(fechada.path, 0); chmod(logs.path, 0); defer { chmod(fechada.path, 0o700); chmod(logs.path, 0o700) }
        let b = Faxina(casa: casa).procurar(AjustesFaxina(), agora: agora)
        #expect(b.achados.isEmpty && b.semAcesso == [.registros])
    }
    @Test func limparConfereDeNovoESoMoveOQueVeioDaBusca() throws {
        let a = try criar("Library/Caches/com.a.app/x", dias: 60), b = try criar("Library/Caches/com.b.app/x", dias: 60)
        let fora = try criar("Documents/contrato.pdf", dias: 300), f = Faxina(casa: casa)
        let lista = f.procurar(AjustesFaxina(), agora: agora).achados
        #expect(lista.map(\.nome) == ["com.a.app", "com.b.app"])
        // Voltou a ser usado entre a busca e o ok.
        try Data("novo".utf8).write(to: b)
        let intruso = Achado(tipo: .caches, nome: "contrato", alvo: .arquivo(fora), tamanho: 1, usado: agora.addingTimeInterval(-300 * 86400))
        var movidos: [URL] = []
        let feitos = f.limpar(lista + [intruso]) { movidos.append($0) }
        #expect(feitos.map(\.nome) == ["com.a.app"] && movidos.map(\.path) == [a.deletingLastPathComponent().path])
        // Se a Lixeira recusar, o item não conta como limpo.
        #expect(f.limpar([lista[0]]) { _ in throw CocoaError(.fileWriteNoPermission) }.isEmpty)
    }
    /// O que se refaz sozinho aparece mesmo usado há pouco, mas só sai se a pessoa marcar. Coisa pequena em uso não enche a lista.
    @Test func oQueSeRefazApareceDesmarcado() throws {
func grande(_ c: String, dias: Double) throws { try criar(c, dias: dias, bytes: 6_000_000) }
        try grande("Library/Caches/Homebrew/a.tar", dias: 1); try criar("Library/Caches/pouco/a", dias: 1); try grande(".npm/_cacache/x", dias: 2); try grande(".nuget/packages/x", dias: 1)
        try grande("Library/Application Support/Riot Client/Cache/x", dias: 1); try criar("Library/Application Support/Riot Client/Config/dados", dias: 90); try criar("Library/Application Support/Claude/Cache/x", dias: 90)
        try grande("Library/Logs/Zed/x.log", dias: 1); try criar("Library/Application Support/Trancado/Cache/x", dias: 90); chmod(casa.appending(path: "Library/Application Support/Trancado").path, 0); try criar("Library/Logs/DiagnosticReports/x.ips", dias: 90)
        let l = Faxina(casa: casa).procurar(AjustesFaxina(), agora: agora).achados
        #expect(Set(l.map(\.nome)) == ["Homebrew", "npm", "NuGet (C#)", "Riot Client · Cache", "Zed", "x.ips"])
        #expect(Set(l.filter { !$0.recente }.map(\.nome)) == ["x.ips"] && l.allSatisfy { !$0.conferir })
        // Com o app aberto, o que é dele nem aparece; se for muito, a tela conta.
        let f = Faxina(casa: casa, abertos: ["/Applications/Riot Client.app", "com.riot.client"]); #expect(!f.procurar(AjustesFaxina(), agora: agora).achados.contains { $0.nome.contains("Riot") })
        #expect(f.limpar(l.filter { $0.nome.contains("Riot") }, lixeira: { _ in }).isEmpty && Faxina(casa: casa).limpar(l, lixeira: { _ in }).count == l.count)
    }
    /// As peças de um projeto só entram se dá para remontar e se o Git dele já as ignora.
    @Test func montagensDeProjetos() throws {
        try criar("Projetos/loja/package.json", dias: 90); try criar("Projetos/loja/package-lock.json", dias: 90); try criar("Projetos/loja/node_modules/a/i.js", dias: 90); try criar("Projetos/loja/.gitignore", dias: 90, "# x\nnode_modules/\n"); try criar("Projetos/loja/.git/index", dias: 90)
        // Sem a lista exata de versões, sem o Git ignorar, com exceção ou publicado: fica.
        try criar("Projetos/sem-lista/package.json", dias: 90); try criar("Projetos/sem-lista/node_modules/a", dias: 90)
        try criar("Projetos/guardado/package.json", dias: 90); try criar("Projetos/guardado/yarn.lock", dias: 90); try criar("Projetos/guardado/node_modules/a", dias: 90); try criar("Projetos/guardado/.git/index", dias: 90)
        try criar("Projetos/excecao/package.json", dias: 90); try criar("Projetos/excecao/yarn.lock", dias: 90); try criar("Projetos/excecao/node_modules/a", dias: 90); try criar("Projetos/excecao/.gitignore", dias: 90, "node_modules\n!node_modules/meu\n")
            ; try criar("Projetos/excecao/.git/index", dias: 90)
        try criar("Projetos/conta/.gitignore", dias: 90, "[Bb]in/\n**/[Oo]bj/\n"); try criar("Projetos/conta/.git/index", dias: 90)
        for a in ["Api", "Tela"] { try criar("Projetos/conta/src/\(a)/\(a).csproj", dias: 90); try criar("Projetos/conta/src/\(a)/bin/\(a == "Api" ? "Debug" : "Release/publish")/x.dll", dias: 90); try criar("Projetos/conta/src/\(a)/obj/x", dias: 90) }
        // Veio pronto e sem Git: o programa montado pode ser tudo o que a pessoa tem. As outras peças se refazem.
        try criar("Projetos/recebido/App.csproj", dias: 90); try criar("Projetos/recebido/bin/Release/App.exe", dias: 90); try criar("Projetos/recebido/obj/x", dias: 90)
        // "/bin" só vale na raiz; uma exceção em outra pasta também guarda; um Git de dentro tem as próprias regras; e o que já foi gravado no Git fica.
        try criar("Projetos/preso/.gitignore", dias: 90, "/bin/\nobj/\n"); try criar("Projetos/preso/.git/index", dias: 90); try criar("Projetos/preso/sub/A.csproj", dias: 90); try criar("Projetos/preso/sub/bin/x", dias: 90)
        try criar("Projetos/ferramentas/.gitignore", dias: 90, "bin/\n!tools/bin/\n"); try criar("Projetos/ferramentas/.git/index", dias: 90); try criar("Projetos/ferramentas/tools/A.csproj", dias: 90); try criar("Projetos/ferramentas/tools/bin/x", dias: 90)
        try criar("Projetos/fora/.gitignore", dias: 90, "bin/\n"); try criar("Projetos/fora/.git/index", dias: 90); try criar("Projetos/fora/dentro/.git/index", dias: 90); try criar("Projetos/fora/dentro/A.csproj", dias: 90); try criar("Projetos/fora/dentro/bin/x", dias: 90)
        try criar("Projetos/gravado/.gitignore", dias: 90, "bin/\n"); try criar("Projetos/gravado/.git/index", dias: 90, "DIRC\0\0\0\u{2}........api/bin/x.dll"); try criar("Projetos/gravado/api/A.csproj", dias: 90); try criar("Projetos/gravado/api/bin/x.dll", dias: 90)
        func l(_ em: Date) -> [Achado] { Faxina(casa: casa).procurar(AjustesFaxina(), agora: em).achados }
        let a = l(agora); #expect(Set(a.map(\.nome)) == ["loja · node_modules", "conta/src/Api · bin", "conta/src/Api · obj", "conta/src/Tela · obj", "recebido · obj"] && a.allSatisfy { !$0.recente && $0.tipo == .projetos })
        // Mexeu no código depois da busca: as peças ficam.
        try criar("Projetos/loja/index.js", dias: 1); #expect(Set(Faxina(casa: casa).limpar(a, lixeira: { _ in }).map(\.nome)) == ["conta/src/Api · bin", "conta/src/Api · obj", "conta/src/Tela · obj", "recebido · obj"])
        // Com um programa trabalhando no projeto, nada dele sai, e a tela diz de qual se trata.
        #expect(Faxina(casa: casa, trabalhando: ["conta"]).limpar(a, lixeira: { _ in }).map(\.nome) == ["recebido · obj"])
    }
    /// O programa em C# guarda ao lado dele o que a pessoa fez: banco, instalador e o que mudou há pouco não são sobra de montagem.
    @Test func programaMontadoComDadosFica() throws {
        for (n, extra) in [("banco", "Debug/net8.0/clientes.db"), ("instalador", "Release/Setup-cliente.msi"), ("planilha", "Debug/relatorio.XLSX"), ("limpo", "Debug/App.dll")] {
            try criar("Projetos/\(n)/.gitignore", dias: 90, "bin/\nobj/\n"); try criar("Projetos/\(n)/.git/index", dias: 90); try criar("Projetos/\(n)/App.csproj", dias: 90)
            try criar("Projetos/\(n)/bin/Debug/App.exe", dias: 90, bytes: 6_000_000); try criar("Projetos/\(n)/bin/\(extra)", dias: 90)
        }
        let f = Faxina(casa: casa), a = f.procurar(AjustesFaxina(), agora: agora).achados; #expect(a.map(\.nome) == ["limpo · bin"] && a.allSatisfy { !$0.recente })
        // Algo gravado ali depois da busca também segura.
        try criar("Projetos/limpo/bin/Debug/ajustes.json", dias: 0.1); #expect(f.limpar(a, lixeira: { _ in }).isEmpty && f.procurar(AjustesFaxina(), agora: agora).achados.map(\.recente) == [true])
    }
    /// Um robô com hora marcada está parado agora, mas falharia calado de madrugada. O agendamento pode citar o projeto, a pasta dele ou um roteiro que entra nela.
    @Test func projetoComHoraMarcadaConta() throws {
        for n in ["robo", "pasta", "roteiro", "cron", "parado"] { try FileManager.default.createDirectory(at: casa.appending(path: "Projetos/\(n)"), withIntermediateDirectories: true) }
        func agendar(_ n: String, _ v: [String: Any]) throws { try criar("Library/LaunchAgents/\(n).plist", dias: 1); try PropertyListSerialization.data(fromPropertyList: v, format: .xml, options: 0).write(to: casa.appending(path: "Library/LaunchAgents/\(n).plist")) }
        try agendar("a", ["Label": "a", "ProgramArguments": ["/usr/bin/node", casa.path + "/Projetos/robo/index.js"]]); try agendar("b", ["Label": "b", "WorkingDirectory": casa.path + "/Projetos/pasta", "StartInterval": 3600])
        try criar("bin/noite.sh", dias: 90, "#!/bin/sh\ncd ~/Projetos/roteiro && node index.js\n"); try agendar("c", ["Label": "c", "ProgramArguments": ["/bin/sh", "-c", casa.path + "/bin/noite.sh"]]); try criar("Library/LaunchAgents/quebrado.plist", dias: 1, "<x")
        #expect(ProjetosEmUso.marcados(casa: casa, cron: "0 3 * * * cd $HOME/Projetos/cron && ./rodar\n") == ["robo", "pasta", "roteiro", "cron"])
        #expect(ProjetosEmUso.marcados(casa: casa.appending(path: "nada"), cron: "Projetos/x").isEmpty)
    }
    /// A lixeira de verdade tira a pasta do lugar: isso não pode fazer a peça seguinte do mesmo projeto parecer em uso.
    @Test func umaPecaNaoSeguraAOutra() throws {
        try criar("Projetos/site/package.json", dias: 90); try criar("Projetos/site/yarn.lock", dias: 90); try criar("Projetos/site/node_modules/a", dias: 90)
        try criar("Projetos/site/web/package.json", dias: 90); try criar("Projetos/site/web/.next/a", dias: 90, bytes: 9000)
        let f = Faxina(casa: casa), l = f.procurar(AjustesFaxina(), agora: agora).achados.sorted { $0.nome > $1.nome }, fora = casa.appending(path: "fora"); try FileManager.default.createDirectory(at: fora, withIntermediateDirectories: true)
        #expect(l.map(\.nome) == ["site/web · .next", "site · node_modules"])
        #expect(f.limpar(l) { try FileManager.default.moveItem(at: $0, to: fora.appending(path: UUID().uuidString)) }.count == 2)
    }
    /// Código parado, mas as peças acabaram de ser instaladas: vêm desmarcadas, e reinstalar depois da busca também segura.
    @Test func pecaInstaladaAgoraNaoEstaParada() throws {
        try criar("Projetos/site/package.json", dias: 90); try criar("Projetos/site/package-lock.json", dias: 90); try criar("Projetos/site/node_modules/a", dias: 90, bytes: 6_000_000); try criar("Projetos/site/node_modules/.package-lock.json", dias: 90)
        let f = Faxina(casa: casa), a = f.procurar(AjustesFaxina(), agora: agora).achados; #expect(a.map(\.recente) == [false])
        try criar("Projetos/site/node_modules/.package-lock.json", dias: 0.1); #expect(f.limpar(a, lixeira: { _ in }).isEmpty && f.procurar(AjustesFaxina(), agora: agora).achados.map(\.recente) == [true])
    }
    /// Um programa ligado de verdade na pasta do projeto: pela pasta em que trabalha ou pelo arquivo que roda.
    @Test func projetoRodandoEVisto() async throws {
        for n in ["aqui", "escrito", "parado"] { try FileManager.default.createDirectory(at: casa.appending(path: "Projetos/\(n)"), withIntermediateDirectories: true) }
        let raiz = URL(filePath: casa.resolvingSymlinksInPath().path), real = raiz.path.hasPrefix("/private") ? raiz : URL(filePath: "/private" + raiz.path)
        let a = Process(), b = Process(); a.executableURL = URL(filePath: "/bin/sleep"); a.arguments = ["20"]; a.currentDirectoryURL = real.appending(path: "Projetos/aqui")
        b.executableURL = URL(filePath: "/bin/sh"); b.arguments = ["-c", "sleep 20; :", real.path + "/Projetos/escrito/servidor.js"]; b.currentDirectoryURL = URL(filePath: "/")
        try a.run(); try b.run(); defer { a.terminate(); b.terminate() }
        try await Task.sleep(for: .milliseconds(300)); #expect(await ProjetosEmUso.agora(casa: real) == ["aqui", "escrito"])
    }
    /// Das cópias da Trupe, as duas últimas ficam. O que está na pasta de provisórios só sai parado.
    @Test func copiasEProvisorios() throws {
        for (i, n) in ["2026-12-01-1000", "2026-12-02-1000", "2026-12-03-1000", "minha pasta"].enumerated() { try criar("Library/Application Support/Trupe - copias/\(n)/dados", dias: 90 - Double(i)) }
        let t = casa.appending(path: "provisorios"); try criar("provisorios/velho/x", dias: 90); try criar("provisorios/novo/x", dias: 1); try criar("provisorios/com.apple.x/x", dias: 90)
        let l = Faxina(casa: casa, provisorios: t).procurar(AjustesFaxina(), agora: agora).achados
        #expect(l.filter { $0.tipo == .copias }.map(\.nome) == ["2026-12-01-1000"] && l.filter { $0.tipo == .temporarios }.isEmpty)
        // "velho" chegou agora, com data antiga, como num zip aberto há pouco: só conta como parado depois do prazo.
        let depois = Date().addingTimeInterval(40 * 86400), m = Faxina(casa: casa, provisorios: t).procurar(AjustesFaxina(), agora: depois).achados; #expect(Set(m.filter { $0.tipo == .temporarios }.map(\.nome)) == ["novo", "velho"])
        #expect(Faxina(casa: casa, abertos: ["/Applications/Velho.app"], provisorios: t).procurar(AjustesFaxina(), agora: depois).achados.filter { $0.tipo == .temporarios }.map(\.nome) == ["novo"])
    }
    /// Quem já tinha escolhido o que procurar ganha os tipos novos ligados, sem perder o que desligou.
    @Test func ajustesAntigosGanhamOsTiposNovos() throws {
        let z = try Armazem(raiz: casa.appending(path: "dados")); try Data(#"{"cada":7,"sozinha":true,"diasConversas":30,"diasArquivos":60,"tipos":["xcode","caches"]}"#.utf8).write(to: z.raiz.appending(path: "faxina.json"))
        var a = z.faxina(); #expect(a.diasArquivos == 60 && a.tipos.isSuperset(of: [.xcode, .caches, .apps, .projetos, .baixados]) && a.tipos.isDisjoint(with: [.pacotes, .registros, .conversas]))
        a.tipos.remove(.projetos); try z.salvar(a); #expect(z.faxina() == a)
    }
    /// Uma olhada de verdade neste Mac, sem mover nada: FAXINA_REAL=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FAXINA_REAL"] != nil)) func olhadaDeVerdade() {
        let agora = Date(), b = Faxina(casa: FileManager.default.homeDirectoryForCurrentUser, provisorios: FileManager.default.temporaryDirectory).procurar(AjustesFaxina(), agora: agora)
        print("REAL em \(Int(Date().timeIntervalSince(agora))) s · sem acesso: \(b.semAcesso.map(\.nome))")
        for t in TipoLixo.allCases { let l = b.achados.filter { $0.tipo == t }; print("REAL \(t.nome): \(l.count) itens, \(l.reduce(0) { $0 + $1.tamanho } / 1_000_000) MB, marcados \(l.filter { !$0.conferir && !$0.recente }.reduce(0) { $0 + $1.tamanho } / 1_000_000) MB"); for a in l.sorted(by: { $0.tamanho > $1.tamanho }).prefix(6) { print("REAL    \(a.conferir ? "[?]" : a.recente ? "[ ]" : "[x]") \(a.nome) \(a.tamanho / 1_000_000) MB") } }
    }

    @Test func procuraSozinhaSoDepoisDaPrimeiraVez() {
        var a = AjustesFaxina(); a.cada = 7
        a.versao = "1"; #expect(!a.naHora(agora, versao: "1"))
        a.ultima = agora.addingTimeInterval(-6 * 86400); #expect(!a.naHora(agora, versao: "1"))
        a.ultima = agora.addingTimeInterval(-7 * 86400); #expect(a.naHora(agora, versao: "1"))
        // App trocado: o macOS pediria acesso de novo, então espera a pessoa clicar.
        #expect(!a.naHora(agora, versao: "2"))
        a.sozinha = false; #expect(!a.naHora(agora, versao: "1"))
    }
    @Test func ajustesFicamGuardados() throws {
        let z = try Armazem(raiz: casa.appending(path: "dados"))
        #expect(z.faxina() == AjustesFaxina())
        var a = AjustesFaxina(); a.diasArquivos = 90; a.tipos = [.caches]; a.ultima = Date(timeIntervalSince1970: 1000)
        try z.salvar(a); #expect(z.faxina() == a)
    }
}

@Suite struct UsoTestes {
    let agora = Date(timeIntervalSince1970: 1_800_000_000)
    @Test func leAResposta() throws {
        let t = #"{"type":"system"}"# + "\n" + #"{"type":"control_response","response":{"subtype":"success","request_id":"uso","response":{"rate_limits":{"five_hour":{"utilization":37.6,"resets_at":"2099-01-01T01:00:00+00:00"},"seven_day":{"utilization":12,"resets_at":"2099-01-01T01:00:00.123456+00:00"}}}}}"# + "\n"
        let u = try #require(UsoClaude.ler(Data(t.utf8)))
        #expect(u.sessao.resta(agora) == 62 && u.semana?.resta(agora) == 88 && u.sessao.renova != nil && u.semana?.renova != nil)
    }
    @Test(arguments: ["", "lixo", #"{"type":"control_response","response":{"response":{}}}"#, #"{"response":{"response":{"rate_limits":{"five_hour":null}}}}"#])
    func semLimiteNaoMostra(_ t: String) { #expect(UsoClaude.ler(Data(t.utf8)) == nil) }
    @Test func voltaCheiaDepoisDeRenovar() {
        #expect(UsoClaude.Janela(usado: 95, renova: agora).resta(agora) == 100)
        #expect(UsoClaude.Janela(usado: 140, renova: nil).resta(agora) == 0 && UsoClaude.Janela(usado: -3, renova: nil).resta(agora) == 100)
    }
    @Test func nomesSemEmoji() {
        #expect(Canal.nome("🪟 Livros e  Discos") == "Livros e Discos")
        #expect(Canal.nome("Top 10 # 2ª via ❤️ 👩🏽‍💻") == "Top 10 # 2ª via" && Canal.nome("🧹") == "Conversa")
        // Um caractere invisível inverteria a frase em volta do título.
        #expect(Canal.nome("Plano\u{202E} de\u{200B} aula\nnovo\u{7}") == "Plano de aula novo")
        #expect(Canal(titulo: "🟧 Loja", agente: nil, pasta: "/tmp").titulo == "Loja")
    }
}
