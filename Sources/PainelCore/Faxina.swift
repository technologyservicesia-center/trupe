import Foundation

/// O que a faxina sabe procurar. Fora destes lugares ela não olha nem mexe.
public enum TipoLixo: String, Codable, Sendable, CaseIterable, Identifiable {
    case caches, apps, pacotes, projetos, xcode, registros, temporarios, copias, instaladores, incompletos, baixados, conversas
    /// Os que existiam antes de a faxineira aprender os outros: quem já tinha escolhido ganha os novos ligados.
    static let antigos: Set<TipoLixo> = [.caches, .registros, .instaladores, .incompletos, .xcode, .pacotes, .conversas]
    /// O que se refaz sozinho ou se baixa de novo: aparece mesmo se foi usado há pouco, só que desmarcado.
    var refaz: Bool { [.caches, .apps, .pacotes, .projetos, .xcode, .registros, .copias].contains(self) }
    public var id: String { rawValue }
    public var nome: String {
        switch self {
        case .caches: "Temporários dos apps"
        case .apps: "Sobras dentro dos apps"
        case .projetos: "Montagens de projetos"
        case .temporarios: "Arquivos provisórios"
        case .copias: "Cópias antigas da Trupe"
        case .baixados: "Baixados e esquecidos"
        case .registros: "Registros antigos"
        case .instaladores: "Instaladores baixados"
        case .incompletos: "Downloads pela metade"
        case .xcode: "Sobras do Xcode"
        case .pacotes: "Pacotes de programação"
        case .conversas: "Conversas paradas"
        }
    }
    public var explicacao: String {
        switch self {
        case .caches: "Cópias que os apps guardam para abrir mais rápido. Quase sempre eles refazem sozinhos."
        case .apps: "Temporários que alguns apps guardam junto com os dados. Os seus dados ficam."
        case .projetos: "Peças que o projeto baixa ou monta de novo. O seu código fica."
        case .temporarios: "Deixados por programas e já parados."
        case .copias: "Versões e dados de antes de cada troca. As duas últimas ficam."
        case .baixados: "Outros arquivos de Downloads. São seus: confira um por um antes de marcar."
        case .registros: "Anotações de funcionamento dos apps, que só servem para investigar erros."
        case .instaladores: "Arquivos .dmg, .pkg e .xip em Downloads. Confira os .dmg antes de marcar."
        case .incompletos: "Downloads que pararam no meio."
        case .xcode: "Arquivos de montagem de projetos. O Xcode refaz quando abrir o projeto."
        case .pacotes: "Cópias de pacotes, como npm, Python e C#. São baixadas de novo se precisar."
        case .conversas: "Saem do menu e ficam em Arquivadas. Dá para trazer de volta."
        }
    }
}

public struct AjustesFaxina: Codable, Sendable, Equatable {
    /// Procura de tempos em tempos. Limpar, só com o ok da pessoa.
    public var sozinha = true
    public var cada = 7
    public var diasArquivos = 30
    public var diasConversas = 30
    public var tipos = Set(TipoLixo.allCases)
    /// Os tipos que existiam quando a pessoa escolheu. Vazio nos ajustes de versões antigas.
    var conhecidos: Set<TipoLixo>? = Set(TipoLixo.allCases)
    public var ultima: Date?
    /// Com qual montagem do app a última busca foi feita.
    public var versao: String?
    public init() {}
    /// O que a faxineira aprendeu depois já vem ligado.
    func atualizados() -> AjustesFaxina {
        var a = self; a.tipos.formUnion(Set(TipoLixo.allCases).subtracting(conhecidos ?? TipoLixo.antigos)); a.conhecidos = Set(TipoLixo.allCases); return a
    }

    public func corte(_ t: TipoLixo, _ agora: Date) -> Date { agora.addingTimeInterval(-86400 * Double(t == .conversas ? diasConversas : diasArquivos)) }
    /// A primeira busca é sempre da pessoa, também depois de trocar o app: é nela que o macOS pede acesso às pastas.
    public func naHora(_ agora: Date, versao: String) -> Bool { sozinha && self.versao == versao && ultima.map { agora.timeIntervalSince($0) >= 86400 * Double(cada) } ?? false }
}

public struct Achado: Sendable, Equatable, Identifiable {
    public enum Alvo: Sendable, Equatable { case arquivo(URL), canal(UUID) }
    public let tipo: TipoLixo, nome: String, alvo: Alvo, tamanho: Int64
    /// Última mudança de que se tem notícia.
    public let usado: Date
    /// Usado há menos tempo do que a pessoa escolheu.
    public let recente: Bool
    public init(tipo: TipoLixo, nome: String, alvo: Alvo, tamanho: Int64, usado: Date, recente: Bool = false) {
        self.tipo = tipo; self.nome = nome; self.alvo = alvo; self.tamanho = tamanho; self.usado = usado; self.recente = recente
    }
    /// Só entra marcado um por um: o que é da pessoa e o .dmg, que também pode ser um disco ou backup.
    public var conferir: Bool { tipo == .baixados || tipo == .instaladores && nome.lowercased().hasSuffix(".dmg") }
    public var id: String { switch alvo { case .arquivo(let u): u.path; case .canal(let c): c.uuidString } }
}

/// Procura arquivos sem uso em pastas conhecidas e os leva para a Lixeira. Nunca apaga de vez.
public struct Faxina: Sendable {
    public struct Busca: Sendable { public var achados: [Achado] = [], semAcesso: [TipoLixo] = []
        /// O que é grande e ficou de fora porque o app está aberto, ou porque o projeto está rodando.
        public var abertos: [String] = []
    }
    public let casa: URL
    /// Identificadores e endereços dos apps abertos agora: o que é deles fica de fora.
    public let abertos: Set<String>
    /// A pasta de arquivos provisórios da pessoa.
    let provisorios: URL?
    /// As pastas de `Projetos` com algum programa trabalhando agora (`ProjetosEmUso`).
    let trabalhando: Set<String>
    public init(casa: URL, abertos: Set<String> = [], provisorios: URL? = nil, trabalhando: Set<String> = []) { self.casa = casa; self.abertos = abertos; self.provisorios = provisorios; self.trabalhando = trabalhando }

    /// Do sistema, do próprio Claude, ou de programas que guardam ali algo que não se refaz sozinho.
    static func protegido(_ nome: String) -> Bool {
        let n = nome.lowercased()
        return n.hasPrefix(".") || n.contains("apple") || n.contains("claude") || n.contains("anthropic") || n.contains("painel") || n.contains("trupe")
            || ["cloudkit", "familycircle", "gamekit", "geoservices", "passkit", "metadata", "askpermissiond", "familycircled", "diagnosticreports", "crashreporter",
                "jetbrains", "pypoetry", "virtualenv", "ms-playwright"].contains(n)
    }
    private struct Lugar { let pasta: URL, serve: (String) -> Bool; var nome: (String) -> String = { $0 } }
    /// Uma linha por programa: onde ele guarda as cópias que baixa de novo. O do Maven fica de fora: também guarda o que foi posto ali à mão.
    private static let depositos: [(caminho: String, nome: String)] = [
        (".npm/_cacache", "npm"), (".cache/uv", "uv (Python)"), (".nuget/packages", "NuGet (C#)"), (".gradle/caches", "Gradle"), (".pnpm-store", "pnpm"),
        ("Library/pnpm/store", "pnpm"), (".yarn/berry/cache", "Yarn"), (".bun/install/cache", "Bun"), ("go/pkg/mod", "Go"), (".cargo/registry", "Cargo (Rust)"), (".pub-cache", "Dart e Flutter"), (".cocoapods/repos", "CocoaPods"),
    ]
    private static let sobras: Set<String> = ["Cache", "Code Cache", "CachedData", "GPUCache", "CachedExtensionVSIXs", "logs"]
    private func lugares(_ t: TipoLixo) -> [Lugar] {
        func em(_ c: String, _ serve: @escaping (String) -> Bool) -> Lugar { Lugar(pasta: casa.appending(path: c), serve: serve) }
        func fim(_ n: String) -> String { (n as NSString).pathExtension.lowercased() }
        let instalador: Set<String> = ["dmg", "pkg", "xip"], metade: Set<String> = ["crdownload", "download", "part", "partial"]
        switch t {
        case .caches: return [em("Library/Caches") { !Self.protegido($0) }]
        case .registros: return [em("Library/Logs") { !Self.protegido($0) }, em("Library/Logs/DiagnosticReports") { ["ips", "crash", "diag", "spin", "hang"].contains(fim($0)) }]
        case .instaladores: return [em("Downloads") { instalador.contains(fim($0)) }]
        case .incompletos: return [em("Downloads") { metade.contains(fim($0)) }]
        case .baixados: return [em("Downloads") { !$0.hasPrefix(".") && !instalador.contains(fim($0)) && !metade.contains(fim($0)) }]
        case .xcode: return [em("Library/Developer/Xcode/DerivedData") { !$0.hasPrefix(".") }, em("Library/Developer/Xcode/iOS DeviceSupport") { !$0.hasPrefix(".") }, em("Library/Developer/CoreSimulator") { $0 == "Caches" }]
        case .pacotes: return Self.depositos.map { d in let c = d.caminho as NSString, n = d.nome; return Lugar(pasta: casa.appending(path: c.deletingLastPathComponent), serve: { $0 == c.lastPathComponent }, nome: { _ in n }) }
        case .apps:
            let p = casa.appending(path: "Library/Application Support")
            return ((try? FileManager.default.contentsOfDirectory(atPath: p.path)) ?? []).sorted().filter { !Self.protegido($0) }.map { a in Lugar(pasta: p.appending(path: a), serve: Self.sobras.contains, nome: { "\(a) · \($0)" }) }
        case .temporarios: return provisorios.map { [Lugar(pasta: $0, serve: { !Self.protegido($0) })] } ?? []
        case .copias:
            // As duas mais novas ficam: são a volta atrás.
            let p = casa.appending(path: "Library/Application Support/Trupe - copias"), velhas = Set(((try? FileManager.default.contentsOfDirectory(atPath: p.path)) ?? []).filter { $0.wholeMatch(of: /\d{4}-\d\d-\d\d-\d{4}/) != nil }.sorted().dropLast(2))
            return [Lugar(pasta: p, serve: velhas.contains)]
        case .projetos: return montagens().map { m in Lugar(pasta: m.deletingLastPathComponent(), serve: { $0 == m.lastPathComponent }, nome: { "\(m.deletingLastPathComponent().path.dropFirst(casa.path.count + 10)) · \($0)" }) }
        case .conversas: return []
        }
    }
    /// Só o primeiro nível de cada pasta. `nil` quando a pasta existe e não pode ser lida.
    private func candidatos(_ t: TipoLixo) -> [(u: URL, nome: String, aberto: Bool)]? {
        var l: [(URL, String, Bool)] = []
        for x in lugares(t) {
            let p = x.pasta
            guard let v = try? p.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else { continue }
            // Um atalho em qualquer parte do caminho levaria a faxina para outro lugar.
            let base = t == .temporarios ? p : casa, real = base.resolvingSymlinksInPath().path + p.path.dropFirst(base.path.count)
            guard v.isSymbolicLink != true, v.isDirectory == true, p.resolvingSymlinksInPath().path == real else { continue }
            guard let nomes = try? FileManager.default.contentsOfDirectory(atPath: p.path) else {
                // A pasta trancada de um app não esconde as dos outros.
                if t == .apps || t == .pacotes || t == .projetos { continue }; return nil
            }
            l += nomes.filter(x.serve).sorted().map { n in let u = p.appending(path: n); return (u, x.nome(n), emUso(u, t, x.nome(n))) }
        }
        return l
    }
    private func emUso(_ u: URL, _ t: TipoLixo, _ nome: String) -> Bool {
        if abertos.contains(where: { $0.hasPrefix(u.path + "/") }) { return true }
        if t == .projetos { return trabalhando.contains(Self.projeto(nome)) }
        guard t == .caches || t == .apps || t == .temporarios else { return false }
        let pasta = t == .apps ? nome.components(separatedBy: " · ")[0] : nome
        if abertos.contains(where: { pasta == $0 || pasta.hasPrefix($0 + ".") }) { return true }
        // "Google" é do Chrome, e "Docker Desktop", do Docker: na dúvida, conta como aberto.
        guard t == .apps || !pasta.contains(".") else { return false }
        // Nome curto, como "Arc" ou "Zed", só vale inteiro: solto, ele está dentro de muitos outros.
        if abertos.contains(where: { $0.lowercased().hasSuffix("/\(pasta.lowercased()).app") }) { return true }
        let palavras = pasta.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 3 }
        return abertos.contains { a in let a = a.lowercased(); return palavras.contains { a.contains($0) } }
    }

    // MARK: projetos

    /// "loja/web · node_modules" é do projeto "loja".
    static func projeto(_ nome: String) -> String { String(nome.components(separatedBy: " · ")[0].split(separator: "/").first ?? "") }

    /// O que cada linguagem monta de novo, e o arquivo do lado que prova que é isso mesmo.
    private static func remonta(_ nome: String, ao lado: Set<String>) -> Bool {
        let csharp = lado.contains { $0.hasSuffix(".csproj") }
        return switch nome {
        case "node_modules": lado.contains("package.json") && !lado.isDisjoint(with: ["package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb"])
        case ".next": lado.contains("package.json")
        case ".build": lado.contains("Package.swift")
        case "target": lado.contains("Cargo.toml")
        case "obj", "bin": csharp
        default: false
        }
    }
    private static let pesadas: Set<String> = ["node_modules", ".next", ".build", "target", "obj", "bin", ".git", "dist", "build", ".venv"]
    /// As pastas remontáveis em Projetos, até quatro níveis. Num projeto com Git, só as que ele ignora e em que não guardou nada: o resto pode ser a única cópia.
    /// Sem Git, `bin` fica: num projeto que veio pronto, o programa montado pode ser tudo o que a pessoa tem.
    private func montagens() -> [URL] {
        var l: [URL] = []; let fm = FileManager.default
        func pasta(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])).map { $0.isDirectory == true && $0.isSymbolicLink != true } ?? false }
        func olhar(_ u: URL, _ fundo: Int, _ deCima: Set<String>, _ gitDeCima: URL?) {
            guard !Task.isCancelled, let nomes = try? fm.contentsOfDirectory(atPath: u.path) else { return }
            // Um Git dentro de outro tem as próprias regras.
            let lado = Set(nomes), proprio = lado.contains(".git"), git = proprio ? u : gitDeCima
            let regras = lado.contains(".gitignore") ? Self.ignorados(u.appending(path: ".gitignore")) : Ignorados()
            let herda = (proprio ? [] : deCima).subtracting(regras.guarda).union(regras.todos), aqui = herda.union(regras.soAqui)
            for n in nomes.sorted() where pasta(u.appending(path: n)) {
                let p = u.appending(path: n)
                if Self.remonta(n, ao: lado) {
                    let sai = git.map { aqui.contains(n) && !Self.guardaNoGit($0, p) } ?? (n != "bin")
                    if fundo > 0, sai, n != "bin" || !Self.temAlgoSeu(p) { l.append(p) }
                } else if fundo < 5, !Self.pesadas.contains(n), !n.hasPrefix(".") { olhar(p, fundo + 1, herda, git) }
            }
        }
        olhar(casa.appending(path: "Projetos"), 0, [], nil); return l
    }
    /// O que um .gitignore diz de pastas com nome simples. `soAqui`: escrito como "/bin", que não vale para as pastas de dentro. `guarda`: o que uma exceção protege.
    struct Ignorados: Equatable { var todos: Set<String> = [], soAqui: Set<String> = [], guarda: Set<String> = [] }
    /// Entende os nomes simples, também escritos como "[Bb]in/" ou "**/obj/". O que não entende não conta como ignorado, e a pasta fica.
    static func ignorados(_ u: URL) -> Ignorados {
        guard let t = try? String(contentsOf: u, encoding: .utf8), t.utf8.count < 200_000 else { return Ignorados(guarda: pesadas) }
        var r = Ignorados()
        for l in t.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !l.isEmpty && !l.hasPrefix("#") {
            let simples = l.replacing(/\[(\w)\w\]/) { $0.output.1.lowercased() }
            // Uma exceção com o nome em qualquer parte do caminho: há algo ali que o projeto guarda.
            if simples.hasPrefix("!") { r.guarda.formUnion(simples.dropFirst().split(separator: "/").map(String.init)); if simples.contains("*") { r.guarda.formUnion(pesadas.filter { simples.contains($0) }) }; continue }
            var n = simples[...]; if n.hasSuffix("/") { n.removeLast() }
            let preso = n.hasPrefix("/"); if preso { n.removeFirst() }
            while n.hasPrefix("**/") { n.removeFirst(3) }
            if !n.isEmpty, !n.contains("/") { if preso { r.soAqui.insert(String(n)) } else { r.todos.insert(String(n)) } }
        }
        r.todos.subtract(r.guarda); r.soAqui.subtract(r.guarda); return r
    }
    /// O Git tem algum arquivo dali, mesmo com a pasta ignorada? Procura o caminho na lista dele. Na dúvida, diz que sim.
    private static func guardaNoGit(_ raiz: URL, _ p: URL) -> Bool {
        let lugar = raiz.appending(path: ".git/index")
        guard FileManager.default.fileExists(atPath: lugar.path) else { return !FileManager.default.fileExists(atPath: raiz.appending(path: ".git/HEAD").path) }
        // A versão 4 da lista encurta os caminhos, e não dá para procurar neles.
        guard let d = try? Data(contentsOf: lugar, options: .mappedIfSafe), d.count > 12, d.prefix(4) == Data("DIRC".utf8), d[7] < 4 else { return true }
        return d.range(of: Data((p.path.dropFirst(raiz.path.count + 1) + "/").utf8)) != nil
    }
    /// O que não se monta de novo. Um programa guarda ao lado dele o banco e o que a pessoa gerou, e o publicado pode ser a única cópia do que foi entregue.
    private static let naoRemonta: Set<String> = ["db", "db3", "sqlite", "sqlite3", "mdf", "ldf", "sdf", "accdb", "mdb", "bak", "dump", "sql", "csv", "xls", "xlsx", "doc", "docx", "pdf",
                                                  "zip", "7z", "rar", "msi", "msix", "msixbundle", "appx", "nupkg", "pfx", "p12", "pem", "key"]
    private static func temAlgoSeu(_ u: URL) -> Bool {
        guard let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil) else { return true }
        for case let x as URL in e where x.lastPathComponent.lowercased() == "publish" || naoRemonta.contains(x.pathExtension.lowercased()) { return true }
        return false
    }
    /// A última mudança no código do projeto ou nas próprias peças. Nulo quando é grande demais para conferir. As datas das pastas não contam: tirar
    /// uma peça muda a pasta em que ela estava, e a seguinte pareceria em uso.
    private func mexido(_ montagem: URL) -> Date? {
        let p = montagem.deletingLastPathComponent(); var d = Date.distantPast, vistos = 0
        func data(_ u: URL) { var u = u; u.removeAllCachedResourceValues(); if let m = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate { d = max(d, m) } }
        // O programa grava ao lado dele: arquivo novo ali é uso, mesmo com o código parado.
        if montagem.lastPathComponent == "bin" {
            guard let e = FileManager.default.enumerator(at: montagem, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey]) else { return nil }
            for case let x as URL in e {
                vistos += 1; if vistos > 60_000 || Task.isCancelled { return nil }
                if (try? x.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true { data(x) }
            }
        }
        // Instalar ou montar de novo mexe aqui, mesmo com o código parado.
        data(montagem); for n in [".package-lock.json", ".yarn-state.yml", ".modules.yaml", "BUILD_ID"] { data(montagem.appending(path: n)) }
        // Um projeto dentro de outro usa o Git do de cima.
        var g = p; while g.path.count > casa.path.count + 9 { data(g.appending(path: ".git/index")); data(g.appending(path: ".git/logs/HEAD")); g.deleteLastPathComponent() }
        guard let e = FileManager.default.enumerator(at: p, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey]) else { return nil }
        for case let x as URL in e {
            if Self.pesadas.contains(x.lastPathComponent) { e.skipDescendants(); continue }
            vistos += 1; if vistos > 60_000 || Task.isCancelled { return nil }
            if (try? x.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true { data(x) }
        }
        return d
    }

    /// Tamanho e último uso, ou `nil` se é atalho, não pode ser visto por inteiro ou tem algo recente. Sem `corte`, o recente também vale.
    private func medir(_ u: URL, _ t: TipoLixo, antesDe corte: Date?) -> (tamanho: Int64, usado: Date)? {
        let chaves: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .totalFileAllocatedSizeKey, .contentModificationDateKey, .contentAccessDateKey, .addedToDirectoryDateKey]
        var total: Int64 = 0, usado = Date.distantPast
        // O endereço que veio da busca guarda as datas daquela hora; aqui valem as de agora.
        var u = u; u.removeAllCachedResourceValues()
        func soma(_ x: URL, raiz: Bool) -> Bool {
            guard let v = try? x.resourceValues(forKeys: Set(chaves)), let mudou = v.contentModificationDate else { return false }
            if raiz, v.isSymbolicLink == true { return false }
            // Em Downloads, pasta com nome de instalador pode ter documentos; só a do Safari (.download) é mesmo um download.
            if raiz, t == .instaladores || t == .incompletos, v.isDirectory == true, x.pathExtension.lowercased() != "download" { return false }
            if t != .projetos { usado = max(usado, mudou) }
            // O arquivo baixado guarda a data de quando foi criado no site; vale o dia em que chegou aqui.
            // O mesmo com o que um programa copiou ou tirou de um zip para a pasta de provisórios.
            if raiz, t == .instaladores || t == .incompletos || t == .baixados || t == .temporarios, let chegou = v.addedToDirectoryDate { usado = max(usado, chegou) }
            // Um arquivo pode ser só lido, sem nunca mudar. O macOS nem sempre anota a leitura, por isso a tela fala em mudança.
            if t == .caches || t == .apps || t == .xcode || t == .pacotes || t == .baixados, v.isDirectory != true, let lido = v.contentAccessDate { usado = max(usado, lido) }
            total += Int64(v.totalFileAllocatedSize ?? 0)
            return corte.map { usado < $0 } ?? true
        }
        if t == .projetos { guard let m = mexido(u) else { return nil }; usado = m; if let corte, usado >= corte { return nil } }
        guard soma(u, raiz: true) else { return nil }
        var completo = true
        // Um arquivo solto não tem o que percorrer.
        if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
           let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: chaves, errorHandler: { _, _ in completo = false; return false }) {
            for case let x as URL in e where !soma(x, raiz: false) || Task.isCancelled { return nil }
        }
        return completo ? (total, usado) : nil
    }

    public func procurar(_ a: AjustesFaxina, agora: Date) -> Busca {
        var b = Busca()
        for t in TipoLixo.allCases where a.tipos.contains(t) && t != .conversas {
            guard let lista = candidatos(t) else { b.semAcesso.append(t); continue }
            for x in lista {
                let corte = a.corte(t, agora)
                guard !Task.isCancelled, let m = medir(x.u, t, antesDe: t.refaz ? nil : corte), m.tamanho > 0 else { continue }
                // Um app aberto escreve ali o tempo todo. Se é muito, vale contar.
                if x.aberto { if m.tamanho > 50_000_000 { b.abertos.append(t == .projetos ? "o projeto \(Self.projeto(x.nome))" : x.nome) }; continue }
                let recente = m.usado >= corte
                // Coisa pequena e em uso só encheria a lista.
                if recente, m.tamanho < 5_000_000 { continue }
                b.achados.append(Achado(tipo: t, nome: x.nome, alvo: .arquivo(x.u), tamanho: m.tamanho, usado: m.usado, recente: recente))
            }
        }
        return b
    }

    /// Confere de novo cada item antes de mover: entre a busca e o ok, ele pode ter voltado a ser usado.
    public func limpar(_ lista: [Achado], lixeira: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> [Achado] {
        var vistos: [TipoLixo: Set<String>] = [:]
        return lista.filter { a in
            guard case .arquivo(let u) = a.alvo else { return false }
            let podem = vistos[a.tipo] ?? Set((candidatos(a.tipo) ?? []).filter { !$0.aberto }.map(\.u.path)); vistos[a.tipo] = podem
            guard podem.contains(u.path),
                  let m = medir(u, a.tipo, antesDe: a.usado.addingTimeInterval(1)), m.usado == a.usado else { return false }
            return (try? lixeira(u)) != nil
        }
    }
}
