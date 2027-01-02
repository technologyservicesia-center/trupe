import Foundation

/// Encontra os endereços que um projeto atende lendo só os arquivos: nada é executado. Numa dúvida, deixa de fora. Demora: rode fora da thread principal.
///
/// Nos caminhos, `:nome` é um pedaço com nome e `*` é qualquer texto.
public enum RotasProjeto {
    public static let limite = 2000
    static let arquivos = 20_000, tamanho = 1024 * 1024

    /// Em ordem de caminho e método, sem repetidas. `mais` diz se havia além de um dos limites. Cancelada, volta vazia: pela metade, os caminhos sairiam errados.
    public static func ler(_ projeto: URL) -> (rotas: [RotaApi], mais: Bool) {
        let m = MapaRotas(projeto); m.listar()
        m.lerJS(); m.lerCS(); m.lerPython()
        m.lerPastas()
        let r = m.rotas()
        return Task.isCancelled ? ([], false) : r
    }

    /// Testes chamam rotas em vez de atender, e o que é gerado repete o que já está no código.
    static func interessa(_ lugar: String) -> Bool {
        let partes = lugar.lowercased().split(separator: "/"), nome = partes.last ?? ""
        guard !partes.contains(where: { $0.hasPrefix(".") }), !partes.dropLast().contains(where: { pastasDeTeste.contains(String($0)) || $0.hasSuffix(".tests") || $0.hasSuffix(".test") }) else { return false }
        if nome.hasSuffix(".py") { return !nome.hasPrefix("test_") && !nome.hasSuffix("_test.py") && !["tests.py", "conftest.py"].contains(nome) }
        if nome.hasSuffix(".cs") { return !nome.hasSuffix(".g.cs") && !nome.hasSuffix(".designer.cs") }
        guard ["js", "ts", "mjs", "cjs", "mts", "cts", "jsx", "tsx"].contains((String(nome) as NSString).pathExtension) else { return false }
        return !nome.contains(/[._-](test|spec|min|bundle|stories|d)\.\w+$/) && !nome.contains(/\.config\.\w+$/)
    }
    private static let pastasDeTeste: Set<String> = ["test", "tests", "teste", "testes", "__tests__", "__mocks__", "e2e", "spec", "specs", "cypress", "fixtures"]
}

/// Quem recebe rotas: um app, um roteador, um grupo ou um parâmetro que recebe um deles. O endereço inteiro depende de onde cada um foi encaixado.
struct NoRotas {
    struct Pai: Hashable { let no: Int, prefixo: String, troca: Bool }
    /// O começo é conhecido: nada vem antes.
    var raiz = false
    /// Falso para um parâmetro qualquer: só vale se alguém passar um roteador a ele.
    var provavel = true
    /// O prefixo que o próprio roteador declara. `troca`, em quem o encaixa, usa outro no lugar.
    var proprio = ""
    /// Django soma os pedaços como estão, sem pôr barra.
    var colado = false
    var pais: [Pai] = []
}

/// Junta o que os leitores acham e monta os caminhos no fim, quando todos os encaixes já são conhecidos.
final class MapaRotas {
    private struct Achada { let no: Int?, metodo: String?, caminho: String, lugar: String, linha: Int }
    private struct Par: Hashable { let metodo: String?, caminho: String, lugar: String }
    let projeto: URL
    private(set) var arquivos: [String: String] = [:], ordem: [String] = [], pastasDePacote: Set<String> = []
    private var nos: [NoRotas] = [], achadas: [Achada] = [], prontos: [Int: [String]] = [:]
    var mais = false
    /// Quanto já está na memória, em bytes, e até quando ler. O maior projeto daqui usa menos de um décimo disto.
    private var peso = 0
    private let prazo = ContinuousClock.now + .seconds(10)
    func pesar(_ n: Int) { peso += n }
    var semFolego: Bool { peso > 160 * 1024 * 1024 || Task.isCancelled || ContinuousClock.now > prazo }
    /// Um arquivo feito para travar o app não passa daqui.
    var cheio: Bool { achadas.count > RotasProjeto.limite * 2 || nos.count > 20_000 || semFolego }
    private func separar(_ lugar: String, _ l: Codigo.Lingua, _ b: [UInt8]) -> Codigo {
        let c = Codigo(lugar, l, b); pesar(b.count + c.n * MemoryLayout<Codigo.Peca>.stride); return c
    }

    init(_ projeto: URL) { self.projeto = projeto }

    // MARK: arquivos

    func listar() {
        var vistos = 0
        BuscaProjeto(projeto: projeto).percorrer { i, lugar in
            vistos += 1
            if vistos > RotasProjeto.arquivos { mais = true; return false }
            if i.nome == "package.json" { pastasDePacote.insert(Self.pasta(lugar)) }
            if RotasProjeto.interessa(lugar) { arquivos[lugar] = i.url.path; ordem.append(lugar) }
            return true
        }
    }
    static func pasta(_ lugar: String) -> String { lugar.lastIndex(of: "/").map { String(lugar[..<$0]) } ?? "" }

    /// Os bytes em UTF-8. Nulo para o que não é texto, é grande demais ou foi gerado por um programa numa linha só.
    func ler(_ lugar: String) -> [UInt8]? {
        guard !semFolego, let caminho = arquivos[lugar] else { return nil }
        let d: Data
        do { d = try ArquivoTexto.ler(caminho, ate: RotasProjeto.tamanho) }
        catch { if case ErroArquivo.grande = error { mais = true }; return nil }
        var b = [UInt8](d)
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { b.removeFirst(3) }
        else if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) { guard let (t, _) = try? ArquivoTexto.decodificar(d) else { return nil }; b = Array(t.utf8) }
        var comeco = 0
        while comeco < b.count {
            let fim = b[comeco...].firstIndex(of: 10) ?? b.count
            if fim - comeco > Realce.linhaMaxima { return nil }
            comeco = fim + 1
        }
        return b.contains(0) ? nil : b
    }
    /// Separar as peças é o que mais demora: só os arquivos com uma destas palavras passam por isso.
    static func tem(_ b: [UInt8], _ palavras: [String]) -> Bool {
        b.withUnsafeBytes { t in palavras.contains { p in var p = p; return p.withUTF8 { memmem(t.baseAddress ?? UnsafeRawPointer($0.baseAddress!), t.count, $0.baseAddress!, $0.count) != nil } } }
    }

    // MARK: montagem

    func novo(raiz: Bool = false, provavel: Bool = true, proprio: String = "", colado: Bool = false) -> Int {
        nos.append(NoRotas(raiz: raiz, provavel: provavel, proprio: proprio, colado: colado)); return nos.count - 1
    }
    func ligar(_ filho: Int, em pai: Int, _ prefixo: String = "", troca: Bool = false) {
        let p = NoRotas.Pai(no: pai, prefixo: prefixo, troca: troca)
        if filho != pai, nos[filho].pais.count < 40, !nos[filho].pais.contains(p) { nos[filho].pais.append(p) }
    }
    /// Sem `no`, o caminho já está inteiro.
    func guardar(_ no: Int?, _ metodo: String?, _ caminho: String, _ lugar: String, _ linha: Int) {
        if !cheio { achadas.append(Achada(no: no, metodo: metodo == "" ? nil : metodo, caminho: caminho, lugar: lugar, linha: linha)) }
    }
    /// Os caminhos inteiros já conhecidos de um arquivo só valem no fim: usado para saber por onde o servidor atende as funções.
    func soltas() -> [String] { achadas.filter { $0.no == nil }.map(\.caminho) }

    private func prefixos(_ i: Int, _ fundo: Int = 0) -> [String] {
        if let r = prontos[i] { return r }
        let n = nos[i]
        guard fundo < 60, !semFolego else { return ["…"] }
        // Um roteador dentro dele mesmo não soma nada.
        prontos[i] = []
        var r: [String] = []
        for p in n.pais where r.count < 20 {
            for c in prefixos(p.no, fundo + 1) where r.count < 20 { let t = Self.juntar(Self.juntar(c, p.prefixo, n.colado), p.troca ? "" : n.proprio, n.colado); if !r.contains(t) { r.append(t) } }
        }
        if r.isEmpty, n.raiz ? n.pais.isEmpty : n.provavel { r = [Self.juntar(n.raiz ? "" : n.colado ? "…/" : "…", n.proprio, n.colado)] }
        pesar(r.reduce(0) { $0 + $1.utf8.count + 32 }); prontos[i] = r; return r
    }
    static func juntar(_ a: String, _ b: String, _ colado: Bool) -> String {
        Codigo.curto(colado || b.isEmpty || b.hasPrefix("/") || a.isEmpty && b.hasPrefix("…") ? a + b : a + "/" + b)
    }
    /// Uma barra só entre os pedaços e nenhuma sobrando no fim, a não ser no Django, em que ela faz parte do endereço.
    static func arrumar(_ c: String, barraNoFim: Bool = false) -> String {
        var r = "", antes: Character = " "
        for x in c.prefix(300) where !(x == "/" && antes == "/") && !(x == "*" && antes == "*") && !x.isNewline { r.append(x); antes = x }
        if !r.hasPrefix("/"), !r.hasPrefix("…") { r = "/" + r }
        if r.hasPrefix("…"), !r.hasPrefix("…/") { r = "…/" + r.dropFirst() }
        if !barraNoFim, r.count > 1, r.hasSuffix("/"), r != "…/" { r.removeLast() }
        return r
    }

    func rotas() -> (rotas: [RotaApi], mais: Bool) {
        var vistas: [Par: Int] = [:], r: [RotaApi] = []
        for a in achadas {
            let colado = a.no.map { nos[$0].colado } ?? false
            for p in a.no.map({ prefixos($0) }) ?? [""] {
                let c = Self.arrumar(Self.juntar(p, a.caminho, colado), barraNoFim: colado), chave = Par(metodo: a.metodo, caminho: c, lugar: a.lugar)
                if let i = vistas[chave] {
                    if a.linha < r[i].linha { r[i] = RotaApi(metodo: a.metodo, caminho: c, arquivo: a.lugar, linha: a.linha) }
                } else { vistas[chave] = r.count; r.append(RotaApi(metodo: a.metodo, caminho: c, arquivo: a.lugar, linha: a.linha)) }
            }
        }
        r.sort { ($0.caminho, $0.metodo ?? "", $0.arquivo, $0.linha) < ($1.caminho, $1.metodo ?? "", $1.arquivo, $1.linha) }
        return (Array(r.prefix(RotasProjeto.limite)), mais || cheio || r.count > RotasProjeto.limite)
    }

    // MARK: JavaScript e TypeScript

    private var modulos: [String: LeitorJS?] = [:], porLer: [LeitorJS] = []

    func js(_ lugar: String) -> LeitorJS? {
        if let m = modulos[lugar] { return m }
        modulos[lugar] = .some(nil)
        guard let b = ler(lugar) else { return nil }
        let m = LeitorJS(separar(lugar, .js, b), self)
        modulos[lugar] = m; porLer.append(m); return m
    }
    /// Só caminhos do próprio projeto: "./rotas.js", "../x" e o atalho "@/x".
    func js(_ nome: String, de lugar: String) -> LeitorJS? {
        var partes: [Substring]
        if nome.hasPrefix(".") { partes = Self.pasta(lugar).split(separator: "/") }
        else if nome.hasPrefix("@/") || nome.hasPrefix("~/") {
            let p = lugar.split(separator: "/"); partes = p.lastIndex(of: "src").map { Array(p[...$0]) } ?? []
        } else { return nil }
        for p in nome.split(separator: "/") where p != "." && p != "@" && p != "~" { if p == ".." { if partes.isEmpty { return nil }; partes.removeLast() } else { partes.append(p) } }
        let base = partes.joined(separator: "/"), semFim = base.replacing(/\.[cm]?jsx?$/, with: "")
        let fins = ["ts", "js", "mjs", "cjs", "tsx", "jsx", "mts", "cts"]
        for c in [base] + fins.map({ "\(base).\($0)" }) + fins.map({ base.isEmpty ? "index.\($0)" : "\(base)/index.\($0)" }) + (semFim == base ? [] : fins.map { "\(semFim).\($0)" }) where arquivos[c] != nil { return js(c) }
        return nil
    }
    func lerJS() {
        let palavras = ["pathname", "express", "astify", "Hono", "Router", "req.url", "request.url", "req.path", "request.path", "app.", "router.", "server."]
        for l in ordem where !l.hasSuffix(".py") && !l.hasSuffix(".cs") {
            if cheio { return }
            autoreleasepool { if modulos[l] == nil, let b = ler(l), Self.tem(b, palavras) { let m = LeitorJS(separar(l, .js, b), self); modulos[l] = m; porLer.append(m) } }
        }
        // Um arquivo pode puxar outros.
        while let m = porLer.popLast(), !cheio { m.lerRotas(); m.lerServidor() }
    }

    // MARK: C#

    private(set) var classesCS: [String: LeitorCS.Classe] = [:], metodosCS: [String: [LeitorCS.Metodo]] = [:], textosCS: [String: String] = [:]
    func guardar(_ c: LeitorCS.Classe) { classesCS[c.nome] = c }
    func guardar(_ m: LeitorCS.Metodo) { metodosCS[m.nome, default: []].append(m) }
    func guardar(_ nome: String, texto: String) { textosCS[nome] = texto }
    func lerCS() {
        var l: [LeitorCS] = []
        for lugar in ordem where lugar.hasSuffix(".cs") {
            if cheio { return }
            autoreleasepool { if let b = ler(lugar), Self.tem(b, ["Map", "[Http", "[Route", "const string"]) { l.append(LeitorCS(separar(lugar, .cs, b), self)) } }
        }
        for x in l where !cheio { x.declarar() }
        for x in l where !cheio { x.lerRotas(); x.lerControles() }
    }

    // MARK: Python

    private var modulosPy: [String: LeitorPy?] = [:]
    func py(_ lugar: String) -> LeitorPy? {
        if let m = modulosPy[lugar] { return m }
        modulosPy[lugar] = .some(nil)
        guard let b = ler(lugar) else { return nil }
        let m = LeitorPy(separar(lugar, .py, b), self); modulosPy[lugar] = m; return m
    }
    /// "pacote.rotas" a partir da pasta do arquivo ou de uma acima dela. Cada ponto no começo sobe uma pasta.
    func py(_ nome: String, de lugar: String) -> LeitorPy? {
        let pontos = nome.prefix { $0 == "." }.count, partes = nome.split(separator: ".")
        var pasta = Self.pasta(lugar).split(separator: "/")
        if pontos > 1 { pasta.removeLast(min(pontos - 1, pasta.count)) }
        while true {
            let base = (pasta + partes).joined(separator: "/")
            for c in ["\(base).py", base.isEmpty ? "__init__.py" : "\(base)/__init__.py"] where arquivos[c] != nil { return py(c) }
            if pontos > 0 || pasta.isEmpty { return nil }
            pasta.removeLast()
        }
    }
    func lerPython() {
        var l: [LeitorPy] = []
        for lugar in ordem where lugar.hasSuffix(".py") {
            if cheio { return }
            autoreleasepool { if let b = ler(lugar), Self.tem(b, ["urlpatterns", "FastAPI", "APIRouter", "Flask", "Blueprint"]), let m = py(lugar) { l.append(m) } }
        }
        for x in l where !cheio { x.lerDecoradores(); x.lerDjango() }
        // Django: quem ninguém inclui é o começo de tudo, se for o único ou se estiver ao lado das configurações.
        let sozinhos = l.compactMap { x in x.django.flatMap { nos[$0].pais.isEmpty ? (x.c.lugar, $0) : nil } }
        for (lugar, no) in sozinhos where sozinhos.count == 1 || ["settings.py", "settings/__init__.py", "settings/base.py"].contains(where: { arquivos[Self.pasta(lugar) + "/" + $0] != nil }) { nos[no].raiz = true; nos[no].proprio = "/" }
    }

    // MARK: rotas pelo nome da pasta

    func lerPastas() {
        // Quando o servidor do projeto atende as funções, o endereço é o dele; o mais curto é o que as pessoas usam.
        let servidas = soltas().filter { $0.hasSuffix("/functions/*") && !$0.hasPrefix("…") }.min { $0.count < $1.count }
        for l in ordem where !l.hasSuffix(".py") && !l.hasSuffix(".cs") {
            if cheio { return }
            let partes = l.split(separator: "/").map(String.init), nome = partes.last!.prefix { $0 != "." }
            if partes.count >= 3, partes[partes.count - 3] == "functions", nome == "entry" || nome == "index", !partes[partes.count - 2].hasPrefix("_") { funcao(l, partes, servidas) }
            else if nome == "route" { if let p = depois(de: "app", partes) { next(l, p.dropLast()) } }
            else if let p = depois(de: "pages", partes), p.first == "api" { next(l, nome == "index" ? p.dropLast() : p.dropLast() + [String(nome)], paginas: true) }
        }
    }
    private func funcao(_ l: String, _ partes: [String], _ servidas: String?) {
        let nome = partes[partes.count - 2], dona = partes.count > 3 ? partes[partes.count - 4] : ""
        guard let b = ler(l), ["base44", "supabase"].contains(dona) || Self.tem(b, ["Deno.serve", "serve("]) else { return }
        guard Self.tem(b, ["serve", "export default"]), let m = js(l) else { return }
        // O Supabase atende sempre no mesmo lugar.
        let base = dona == "supabase" ? "/functions/v1/" : servidas.map { String($0.dropLast()) } ?? "…/"
        let (linha, metodos) = m.funcaoServida()
        for x in metodos { guardar(nil, x, base + nome, l, linha) }
    }
    /// O que vem depois da pasta de rotas do Next, que fica na raiz de um pacote ou no `src` dela.
    private func depois(de pasta: String, _ partes: [String]) -> [String]? {
        for (i, p) in partes.enumerated().dropLast() where p == pasta {
            let acima = partes[..<i], dono = acima.last == "src" ? acima.dropLast() : acima
            if pastasDePacote.contains(dono.joined(separator: "/")) { return Array(partes[(i + 1)...]) }
        }
        return nil
    }
    private func next(_ l: String, _ pastas: some Sequence<String>, paginas: Bool = false) {
        var caminho = ""
        for p in pastas {
            if p.hasPrefix("_"), !paginas { return }
            if !paginas, p.hasPrefix("@") || p.hasPrefix("(") { continue }
            let nome = p.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            caminho += "/" + (nome.count == p.count ? p : nome.hasPrefix("...") ? ":\(nome.dropFirst(3))*" : ":\(nome)")
        }
        guard let m = js(l) else { return }
        for (metodo, linha) in paginas ? m.paginaDeApi() : m.metodosExportados() { guardar(nil, metodo, caminho, l, linha) }
    }
}

// MARK: expressões regulares

/// Lê uma expressão regular como caminho: "^\/api\/apps\/([^/]+)\/(.+)$" vira "/api/apps/*/*". Devolve vários quando ela aceita poucos endereços certos.
struct CaminhoRegex {
    private let l: [Unicode.Scalar]
    private var i = 0
    private static let maximo = 24

    /// `relativa`: um pedaço do Django, que não começa por barra nem precisa de "^".
    static func ler(_ fonte: String, relativa: Bool = false) -> [String] {
        guard fonte.utf8.count <= 500 else { return [] }
        var r = CaminhoRegex(l: Array(fonte.unicodeScalars))
        let inteira = fonte.hasSuffix("$") || fonte.hasSuffix("$)") || fonte.hasSuffix("\\Z"), comeco = fonte.hasPrefix("^") || relativa ? "" : "…"
        var todos: [String] = []
        for c in r.alternativas(0) {
            let c = comeco + (inteira || c.hasSuffix("*") ? c : c + "*").replacing(/\*{2,}/, with: "*")
            if relativa || c.hasPrefix("/") || c.hasPrefix("…/"), !todos.contains(c) { todos.append(c) }
        }
        return todos
    }
    private init(l: [Unicode.Scalar]) { self.l = l }

    private mutating func alternativas(_ fundo: Int) -> [String] {
        var todas: [String] = [], atual = [""]
        while i < l.count, l[i] != ")" {
            if l[i] == "|" { i += 1; todas += atual; atual = [""]; continue }
            let p = quantas(pedaco(fundo))
            let novos = atual.flatMap { a in p.map { a + $0 } }
            atual = novos.count > Self.maximo ? atual.map { $0 + "*" } : novos
        }
        todas += atual
        return todas.count > Self.maximo ? ["*"] : todas
    }
    private mutating func pedaco(_ fundo: Int) -> [String] {
        let c = l[i]; i += 1
        switch c {
        case "^", "$": return [""]
        case ".": return ["*"]
        case "\\":
            guard i < l.count else { return [""] }
            let e = l[i]; i += 1
            if "bBAZz".unicodeScalars.contains(e) { return [""] }
            return ("dDwWsSpP".unicodeScalars.contains(e) || e.value >= 48 && e.value < 58) ? ["*"] : [String(e)]
        case "[":
            let de = i; if i < l.count, l[i] == "^" { i += 1 }; if i < l.count, l[i] == "]" { i += 1 }
            while i < l.count, l[i] != "]" { i += l[i] == "\\" ? 2 : 1 }
            i = min(i, l.count); let dentro = l[de..<i]; i = min(i + 1, l.count)
            return dentro.count == 1 ? [String(dentro.first!)] : ["*"]
        case "(":
            var nome: String?, olha = false
            if i + 1 < l.count, l[i] == "?" {
                i += 1; if l[i] == "P" { i += 1 }
                if i + 1 < l.count, l[i] == "<", l[i + 1] != "=", l[i + 1] != "!" {
                    let de = i + 1; while i < l.count, l[i] != ">" { i += 1 }
                    nome = String(String.UnicodeScalarView(l[min(de, i)..<i])); i += 1
                } else { olha = i < l.count && l[i] != ":"; i += i < l.count && l[i] == "<" ? 2 : 1 }
            }
            guard fundo < 20 else { i = l.count; return ["*"] }
            let r = i < l.count ? alternativas(fundo + 1) : [""]; i += 1
            return olha ? [""] : nome.map { [":\($0)"] } ?? r
        default: return [String(c)]
        }
    }
    private mutating func quantas(_ p: [String]) -> [String] {
        guard i < l.count else { return p }
        let solto = p.contains { $0.contains("*") }, nomeado = p.first?.hasPrefix(":") == true
        var r = p
        switch l[i] {
        // A barra do fim costuma ser opcional: não vale por outro endereço.
        case "?": r = p == ["/"] ? [""] : nomeado ? p : solto ? ["*"] : [""] + p
        case "*": r = p == ["/"] ? [""] : ["*"]
        case "+": r = solto ? ["*"] : p
        case "{": while i < l.count, l[i] != "}" { i += 1 }; r = nomeado ? p : ["*"]
        default: return p
        }
        i += 1; if i < l.count, l[i] == "?" { i += 1 }
        return r
    }
}
