import Foundation

/// As linguagens que o editor sabe colorir.
public enum Linguagem: String, Sendable, CaseIterable {
    /// Só a primeira lê marcas no meio do código (JSX), e por isso fica também com `.tsx`. Em `.ts`, `<T>` é sempre um tipo.
    case javascript, typescript
    case csharp, swift, python, shell, json, html, xml, css, markdown, yaml, toml, sql
    /// Listas de nomes, como o `.gitignore`: só os comentários têm cor.
    case lista
    case nenhuma

    /// Pelo nome conhecido, pela extensão ou, sem extensão, pela primeira linha (`#!`). `inicio` pode ser o texto inteiro.
    public init(arquivo: String, inicio: String = "") {
        let nome = (arquivo as NSString).lastPathComponent.lowercased(), ext = (nome as NSString).pathExtension
        if let l = Self.nomes[nome] ?? Self.extensoes[ext] { self = l }
        else if nome.hasPrefix(".env") || nome.hasPrefix("dockerfile.") { self = .shell }
        else { self = ext.isEmpty ? Self.interprete(inicio) : .nenhuma }
    }
    /// O nome escrito num bloco de código do Markdown.
    fileprivate init(bloco: String) { self = Self.extensoes[bloco] ?? Self(rawValue: bloco) ?? ["c#": .csharp, "console": .shell, "make": .shell][bloco] ?? .nenhuma }

    private static func tabela(_ t: [Linguagem: String]) -> [String: Linguagem] {
        Dictionary(uniqueKeysWithValues: t.flatMap { l, nomes in nomes.split(separator: " ").map { (String($0), l) } })
    }
    private static let extensoes = tabela([
        .javascript: "js jsx mjs cjs tsx", .typescript: "ts mts cts", .csharp: "cs csx", .swift: "swift", .python: "py pyi pyw",
        .shell: "sh bash zsh ksh command dockerfile mk", .json: "json jsonc json5 jsonl ndjson geojson webmanifest xcstrings ipynb",
        .html: "html htm xhtml", .xml: "xml xaml axaml csproj vbproj fsproj props targets resx nuspec plist entitlements xcprivacy storyboard xib svg xsd xsl xslt rss",
        .css: "css scss", .markdown: "md markdown mdx", .yaml: "yaml yml", .toml: "toml", .sql: "sql",
    ])
    private static let nomes = tabela([
        .shell: "dockerfile containerfile makefile gnumakefile .bashrc .bash_profile .bash_aliases .profile .zshrc .zshenv .zprofile .zlogin .zlogout",
        .json: "package.resolved .babelrc .eslintrc .prettierrc .swift-format", .toml: "pipfile cargo.lock poetry.lock uv.lock .gitconfig .editorconfig",
        .lista: ".gitignore .dockerignore .npmignore .eslintignore .prettierignore .gitattributes",
    ])
    /// `#!/usr/bin/env -S python3 -u` vira `python`.
    private static func interprete(_ inicio: String) -> Linguagem {
        guard inicio.hasPrefix("#!") else { return .nenhuma }
        let partes = inicio.prefix(200).dropFirst(2).prefix { !$0.isNewline }.split(separator: " ").map { $0.split(separator: "/").last ?? "" }
        let nome = partes.first { $0 != "env" && !$0.hasPrefix("-") && !$0.contains("=") } ?? ""
        switch nome.prefix(while: { $0.isLetter || $0 == "-" }) {
        case "sh", "bash", "zsh", "dash", "ksh": return .shell
        case "python", "uv": return .python
        case "node", "bun": return .javascript
        case "deno", "tsx", "ts-node": return .typescript
        case "swift": return .swift
        default: return .nenhuma
        }
    }
}

/// Um pedaço do texto com a mesma cor. As posições são em UTF-16, como no `NSTextView`.
public struct Trecho: Sendable, Equatable {
    public enum Tipo: String, Sendable, CaseIterable {
        case palavra, texto, comentario, numero, tipo, funcao
        /// Marca ou atributo do HTML, chave de JSON, YAML ou CSS, variável do shell, `@atributo`.
        case marca
        case titulo
    }
    public let inicio: Int, tamanho: Int
    public let tipo: Tipo
    public init(inicio: Int, tamanho: Int, tipo: Tipo) { self.inicio = inicio; self.tamanho = tamanho; self.tipo = tipo }
    public var fim: Int { inicio + tamanho }
    public var faixa: NSRange { NSRange(location: inicio, length: tamanho) }
}

/// As cores do editor. Não conhece a gramática inteira de cada linguagem: numa dúvida, deixa sem cor.
public enum Realce {
    public static let limite = 1 << 20, linhaMaxima = 20_000

    /// Falso para arquivos de mais de 1 MB ou com uma linha enorme, como os gerados por programas.
    public static func cabe(_ texto: String) -> Bool { texto.utf8.count <= limite && cabe(unidades(texto)) }
    private static func cabe(_ t: [UInt16]) -> Bool {
        var comeco = 0
        for i in 0..<t.count where quebra(t[i]) { if i - comeco > linhaMaxima { return false }; comeco = i + 1 }
        return t.count - comeco <= linhaMaxima
    }
    /// Em ordem, sem sobreposição e dentro do texto. Vazio para o que não cabe ou se a tarefa for cancelada.
    public static func colorir(_ texto: String, _ l: Linguagem) -> [Trecho] {
        guard l != .nenhuma, texto.utf8.count <= limite else { return [] }
        let t = unidades(texto); guard cabe(t) else { return [] }
        var v = Varredor(t: t, n: t.count); v.ler(l)
        return Task.isCancelled ? [] : v.trechos
    }
    private static func unidades(_ texto: String) -> [UInt16] {
        let s = texto as NSString; guard s.length > 0 else { return [] }
        return [UInt16](unsafeUninitializedCapacity: s.length) { b, n in s.getCharacters(b.baseAddress!); n = s.length }
    }
}

// MARK: letras

private func == (c: UInt16, l: Unicode.Scalar) -> Bool { UInt32(c) == l.value }
private func != (c: UInt16, l: Unicode.Scalar) -> Bool { UInt32(c) != l.value }
private func ~= (l: Unicode.Scalar, c: UInt16) -> Bool { UInt32(c) == l.value }
private func quebra(_ c: UInt16) -> Bool { c == 10 || c == 13 }
private func espaco(_ c: UInt16) -> Bool { c == 32 || c == 9 || c == 0xA0 || c == 0xFEFF }
private func digito(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
private func maiuscula(_ c: UInt16) -> Bool { c >= 65 && c <= 90 }
/// Acentos e emojis contam como letras.
private func letra(_ c: UInt16) -> Bool {
    if c < 128 { return c >= 97 && c <= 122 || c >= 65 && c <= 90 || c == 95 }
    return c != 0xA0 && c != 0xFEFF && c != 0x2028 && c != 0x2029
}
/// O que termina uma palavra do shell.
private func cortaShell(_ c: UInt16) -> Bool {
    switch c { case ";", "|", "&", "(", ")", "<", ">", "\"", "'", "$", "`", "\\": true; default: quebra(c) || espaco(c) }
}
/// O que termina um nome de marca ou de atributo.
private func cortaMarca(_ c: UInt16) -> Bool {
    switch c { case "<", ">", "/", "=", "\"", "'": true; default: quebra(c) || espaco(c) }
}

// MARK: palavras

private struct Palavras: Sendable {
    /// `talvez` só vale quando outra coisa vem depois: em `type A`, sim; em `type = 1`, não.
    var chaves: Set<String> = [], talvez: Set<String> = [], tipos: Set<String> = []
    init(_ chaves: String = "", talvez: String = "", tipos: String = "") {
        func c(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }
        self.chaves = c(chaves); self.talvez = c(talvez); self.tipos = c(tipos)
    }
    /// Palavras da linguagem que valem por um valor: depois delas, `/` divide e `<` compara.
    static let valores = Palavras("true false null nil this self super None True False undefined base cls Self").chaves
    static let nomeiaFuncao = Palavras("func function def").chaves
    static let nomeiaTipo = Palavras("class struct enum protocol interface actor extension record").chaves

    static let js = Palavras("""
        async await break case catch class const continue debugger default delete do else enum export extends false finally for function if implements import in
        instanceof interface let new null private protected public return static super switch this throw true try typeof undefined var void while with yield
        """, talvez: "abstract as asserts declare from get global infer is keyof module namespace of override readonly satisfies set type unique",
        tipos: "any bigint boolean never number object string symbol unknown")
    static let cs = Palavras("""
        abstract as async await base break case catch checked class const continue default delegate do else enum event explicit extern false finally fixed for foreach get goto if
        implicit in init interface internal is lock nameof namespace new null operator out override params private protected public readonly ref return sealed set sizeof stackalloc
        static struct switch this throw true try typeof unchecked unsafe using var virtual volatile while yield
        """, talvez: "and ascending by descending equals file from global group into join let not on or orderby partial record required scoped select when where with",
        tipos: "bool byte char decimal double dynamic float int long nint nuint object sbyte short string uint ulong ushort void")
    static let swift = Palavras("""
        as associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough false fileprivate for func guard if import in init inout
        internal is let nil nonisolated operator precedencegroup private protocol public repeat rethrows return self Self static struct subscript super switch throw throws true try
        typealias var where while
        """, talvez: "actor any borrowing consuming convenience didSet dynamic final get indirect infix isolated lazy macro mutating nonmutating open override package postfix prefix required sending set some unowned weak willSet")
    static let python = Palavras("""
        False None True and as assert async await break class cls continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return
        self try while with yield
        """, talvez: "case match type", tipos: "bool bytearray bytes complex dict float frozenset int list object set str tuple")
    static let sql = Palavras("""
        add all alter and any as asc begin between by cascade case check collate column commit constraint create cross current_date current_timestamp database declare default delete desc
        distinct drop each else end exec exists false fetch for foreign from full function grant group having if ilike in index inner insert intersect into is join key language lateral
        left like limit natural not null offset on or order outer over partition policy primary procedure references replace returning returns revoke right rollback row rows schema
        select set table temporary then to top transaction trigger true truncate union unique update using values view when where while with within
        """, tipos: """
        bigint bigserial bit blob boolean bool bytea char character date datetime datetime2 decimal double float int integer interval json jsonb money nchar numeric nvarchar real
        serial smallint text time timestamp timestamptz tinyint uuid varchar varbinary
        """)
    static let shell = Palavras("""
        alias break case continue declare do done elif else esac eval exec exit export fi for function if local readonly return select set shift source then time trap typeset unset until while
        """)
    /// Depois destas ainda vem um comando.
    static let antesDeComando = Palavras("do elif else if then time until while").chaves
    static let declara = Palavras("alias declare export local readonly typeset ARG ENV").chaves
    static let docker = Palavras("ADD ARG CMD COPY ENTRYPOINT ENV EXPOSE FROM HEALTHCHECK LABEL ONBUILD RUN SHELL STOPSIGNAL USER VOLUME WORKDIR").chaves

    static func de(_ l: Linguagem) -> Palavras {
        switch l { case .javascript, .typescript: js; case .csharp: cs; case .swift: swift; case .python: python; case .sql: sql; default: Palavras() }
    }
}

// MARK: varredura

/// Lê o texto uma vez, da esquerda para a direita. Toda volta de um laço avança `i`, e o que não fecha não é procurado de novo: um arquivo estranho não trava a leitura.
private struct Varredor {
    let t: [UInt16]
    /// Fim do pedaço em leitura: o do texto ou, por exemplo, o de um `<script>`.
    var n: Int
    var i = 0
    var trechos: [Trecho] = []
    /// O que está aberto em volta de `i`. Uma pilha, e não funções que se chamam: há arquivos que abrem milhares sem fechar.
    var pilha: [Camada] = []
    var passos = 0, parado = false

    // O que veio logo antes de `i`, sem contar espaços.
    /// Um valor: depois dele, `/` divide e `<` compara.
    var valor = false
    /// A palavra da linguagem, se foi uma.
    var antes = ""
    /// Um tipo ou nome do C#: em `string Nome`, a segunda palavra não é outro tipo.
    var nomeAntes = false
    var sinal: UInt16 = 0
    /// O último texto lido parou num buraco (`${`), e não na aspa que fecha.
    var abriu = false
    /// Até aqui, nesta linha, já se sabe que nenhuma expressão regular fecha.
    var semRegex = 0

    init(t: [UInt16], n: Int) { self.t = t; self.n = n }

    enum Camada { case codigo(Buraco), texto(Aspas), marca(fechando: Bool), filhos }
    /// Código dentro de um texto: `${…}`, `\(…)`, `$(…)`.
    struct Buraco {
        var fecha: Unicode.Scalar, vezes = 1, abertos = 0
        /// No shell, contas e listas: ali não há comandos.
        var quieto = false
        var abre: Unicode.Scalar { fecha == "}" ? "{" : "(" }
    }
    enum Abre: Equatable {
        case nada, cifrao, comando, barra
        /// `{` repetida tantas vezes.
        case chaves(Int)
    }
    struct Aspas {
        var fim: UInt16, vezes = 1
        /// Os `#` em volta do texto no Swift.
        var cercas = 0
        var escapa = true
        /// A aspa repetida vale por uma, como no SQL.
        var dobra = false
        /// `\` no fim da linha continua na seguinte.
        var continua = false
        var linhas = false
        var buraco = Abre.nada
    }

    mutating func ler(_ l: Linguagem) {
        switch l {
        case .javascript, .typescript, .csharp, .swift, .python, .sql: codigo(l)
        case .shell: shell()
        case .json: json()
        case .html: html(xml: false)
        case .xml: html(xml: true)
        case .css: css()
        case .markdown: markdown()
        case .yaml: yaml()
        case .toml: toml()
        case .lista: lista()
        case .nenhuma: i = n
        }
    }
    /// Colore um pedaço com as regras de outra linguagem, sem deixar nada dela aberto para o resto.
    mutating func dentro(ate fim: Int, _ l: Linguagem) {
        let (n0, p0) = (n, pilha)
        n = fim; pilha = []; veio(); semRegex = 0
        ler(l)
        n = n0; pilha = p0; i = max(i, fim); veio()
    }

    // MARK: apoio

    func em(_ k: Int) -> UInt16 { k >= 0 && k < n ? t[k] : 0 }
    func fimDaLinha(_ k: Int) -> Int { var j = k; while j < n, !quebra(t[j]) { j += 1 }; return j }
    func semEspaco(_ k: Int) -> Int { var j = k; while espaco(em(j)) { j += 1 }; return j }
    func palavra(_ a: Int, _ b: Int) -> String { String(decoding: t[a..<b], as: UTF16.self) }
    /// `s` está em `k`? Com `caixa` falso, `s` vem em minúsculas.
    func igual(_ s: String, _ k: Int, caixa: Bool = true) -> Bool {
        var j = k
        for c in s.utf16 { let x = em(j); guard x == c || !caixa && maiuscula(x) && x + 32 == c else { return false }; j += 1 }
        return true
    }
    /// Onde `s` começa, ou o fim do pedaço.
    func achar(_ s: String, _ k: Int, caixa: Bool = true) -> Int {
        let c = s.utf16.first!
        var j = k; while j < n { if t[j] == c, igual(s, j, caixa: caixa) { return j }; j += 1 }
        return n
    }
    mutating func marcar(_ a: Int, _ b: Int, _ tipo: Trecho.Tipo) {
        // Garante aqui a ordem e os limites: a tela pinta sem conferir.
        let a = max(a, trechos.last?.fim ?? 0), b = min(b, n)
        if b > a { trechos.append(Trecho(inicio: a, tamanho: b - a, tipo: tipo)) }
    }
    /// Marca de `i` até `fim` e continua de lá.
    mutating func pintar(ate fim: Int, _ tipo: Trecho.Tipo) { marcar(i, fim, tipo); i = min(n, max(i + 1, fim)) }
    /// O texto que acabou de sair era uma chave.
    mutating func virouChave() { if let u = trechos.popLast() { trechos.append(Trecho(inicio: u.inicio, tamanho: u.tamanho, tipo: .marca)) } }
    mutating func parar() -> Bool {
        passos &+= 1
        if passos & 0xFFF == 0, Task.isCancelled { parado = true }
        return parado
    }
    mutating func veio(valor v: Bool = false, palavra: String = "", nome: Bool = false, sinal s: UInt16 = 0) { valor = v; antes = palavra; nomeAntes = nome; sinal = s }

    // MARK: textos e buracos

    mutating func abrir(_ a: Aspas, de: Int, pula: Int) { pilha.append(.texto(a)); i = min(n, i + pula); texto(a, de: de) }
    /// Lê o texto do topo da pilha até a aspa que fecha, até um buraco ou, se ele não passa da linha, até o fim dela. A cor começa em `de`.
    mutating func texto(_ a: Aspas, de: Int) {
        func buraco(_ v: inout Varredor, _ b: Buraco, _ pula: Int) { v.i += pula; v.marcar(de, v.i, .texto); v.pilha.append(.codigo(b)); v.veio(); v.abriu = true }
        abriu = false
        laco: while i < n {
            let c = t[i]
            if c == a.fim {
                if a.dobra, em(i + 1) == c { i += 2; continue }
                if a.vezes == 1, a.cercas == 0 { i += 1; break }
                // Com `#` em volta, a aspa que fecha é a última da fila; sem, basta contar até fechar.
                var f = i; while em(f) == c, a.cercas > 0 || f - i < a.vezes { f += 1 }
                var k = 0; while k < a.cercas, em(f + k) == "#" { k += 1 }
                if f - i >= a.vezes, k == a.cercas { i = f + k; break }
                i = f; continue
            }
            if c == "\\", a.escapa {
                var k = 1; while k <= a.cercas, em(i + k) == "#" { k += 1 }
                guard k == a.cercas + 1 else { i += 1; continue }
                let p = em(i + k)
                if p == "(", a.buraco == .barra { return buraco(&self, Buraco(fecha: ")"), k + 1) }
                if quebra(p), !a.linhas, !a.continua { i += k; continue }
                i = min(n, i + k + (p == 13 && em(i + k + 1) == 10 ? 2 : 1)); continue
            }
            if quebra(c), !a.linhas { break }
            switch a.buraco {
            case .cifrao where c == "$" && em(i + 1) == "{": return buraco(&self, Buraco(fecha: "}"), 2)
            case .comando where c == "$" && em(i + 1) == "(":
                let conta = em(i + 2) == "("
                return buraco(&self, Buraco(fecha: ")", vezes: conta ? 2 : 1, quieto: conta), conta ? 3 : 2)
            case .chaves(let vezes) where c == "{":
                var k = 1; while em(i + k) == c, vezes > 1 || k < 2 { k += 1 }
                if vezes == 1, k > 1 { i += 2; continue laco }
                if k >= vezes { return buraco(&self, Buraco(fecha: "}", vezes: vezes), k) }
                i += k
            default: i += 1
            }
        }
        marcar(de, i, .texto); pilha.removeLast(); veio(valor: true)
    }
    mutating func contar(_ c: UInt16) { if case .codigo(var b)? = pilha.last, c == b.abre { b.abertos += 1; pilha[pilha.count - 1] = .codigo(b) } }
    /// Fecha o buraco do topo e volta ao texto em volta dele. Falso, sem avançar, quando `c` fecha outra coisa.
    mutating func fechar(_ c: UInt16) -> Bool {
        guard case .codigo(var b)? = pilha.last, c == b.fecha else { return false }
        if b.abertos > 0 { b.abertos -= 1; pilha[pilha.count - 1] = .codigo(b); return false }
        let de = i; while i < n, i - de < b.vezes, t[i] == c { i += 1 }
        pilha.removeLast(); veio(valor: true); abriu = false
        if case .texto(let a)? = pilha.last { texto(a, de: de) }
        return true
    }
    /// Dentro de um texto que não passa da linha.
    var naLinha: Bool { if pilha.count > 1, case .codigo = pilha[pilha.count - 1], case .texto(let a) = pilha[pilha.count - 2] { !a.linhas } else { false } }

    // MARK: JS, C#, Swift, Python e SQL

    mutating func codigo(_ l: Linguagem) {
        let r = Palavras.de(l)
        while i < n, !parar() {
            switch pilha.last {
            case .texto(let a)?: texto(a, de: i)
            case .marca(let fechando)?: marcaJSX(fechando)
            case .filhos?: filhosJSX()
            default: passo(l, r)
            }
        }
    }
    mutating func passo(_ l: Linguagem, _ r: Palavras) {
        let c = t[i], p = em(i + 1), js = l == .javascript || l == .typescript
        if quebra(c) {
            // Quem está digitando ainda não fechou: o erro não passa desta linha.
            while naLinha { pilha.removeLast(2) }
            i += 1; return
        }
        if espaco(c) { i += 1; return }
        if letra(c) || js && c == "$" { return nome(l, r) }
        if digito(c) { numero(de: i); return veio(valor: true) }
        if comentario(l, c, p) { return }
        if let (a, pula) = aspas(l) { return abrir(a, de: i, pula: pula) }
        let era = valor, colado = i > 0 && !espaco(t[i - 1])
        veio(sinal: c)
        switch c {
        case "(", "[", "{": contar(c); i += 1
        case ")", "]", "}":
            if fechar(c) { return }
            // Em `Foo[] Nome`, o que vem depois é o nome.
            nomeAntes = l == .csharp && c == "]" && i > 0 && t[i - 1] == "["
            valor = c != "}"; i += 1
        case "/": if era || !(js || l == .swift && !espaco(p)) || !regex(fim: "/", de: i + 1) { i += 1 }
        case "<" where l == .javascript && !era && comecaJSX(): i += 1; pilha.append(.marca(fechando: false))
        case ">", "?": nomeAntes = l == .csharp && colado && t[i - 1] != "="; i += 1
        case "@", "#": arroba(l, c, p)
        case "`" where l == .swift && letra(p):
            i += 1; while letra(em(i)) || digito(em(i)) { i += 1 }
            if em(i) == c { i += 1 }
            valor = true
        default: i += 1
        }
    }
    /// `@atributo`, `#if` e `#/regex/#`.
    mutating func arroba(_ l: Linguagem, _ c: UInt16, _ p: UInt16) {
        let a = i
        if l == .swift, c == "#", p == "/", regex(fim: "/#", de: i + 2) { return }
        i += 1
        guard letra(p) else { return }
        while letra(em(i)) || digito(em(i)) || c == "@" && em(i) == "." && letra(em(i + 1)) { i += 1 }
        switch (l, c) {
        case (.csharp, "#"):
            marcar(a, i, .palavra)
            // O resto da linha é um aviso ou um título, e não código.
            if ["#region", "#endregion", "#error", "#warning", "#pragma"].contains(palavra(a, i)) { i = fimDaLinha(i) }
        case (.swift, "#"): marcar(a, i, .palavra)
        case (.csharp, _), (.sql, _), (_, "#"): valor = true
        default: marcar(a, i, .marca)
        }
    }
    mutating func comentario(_ l: Linguagem, _ c: UInt16, _ p: UInt16) -> Bool {
        let linha = switch l { case .python: c == "#"; case .sql: c == "-" && p == "-"; default: c == "/" && p == "/" }
        // Em `f"{x:#x}"` e `$"{d:dd//MM}"` não há comentário.
        if linha, !naLinha { pintar(ate: fimDaLinha(i), .comentario); return true }
        guard c == "/", p == "*", l != .python else { return false }
        if l == .swift {
            // No Swift, um comentário pode ter outro dentro.
            var j = i + 2, nivel = 1
            while j < n, nivel > 0 {
                if t[j] == "*", em(j + 1) == "/" { nivel -= 1; j += 2 } else if t[j] == "/", em(j + 1) == "*" { nivel += 1; j += 2 } else { j += 1 }
            }
            pintar(ate: j, .comentario)
        } else { pintar(ate: achar("*/", i + 2) + 2, .comentario) }
        return true
    }
    /// O texto que começa em `i` e quantas letras a abertura ocupa.
    func aspas(_ l: Linguagem, formato: Bool = false) -> (Aspas, Int)? {
        let c = t[i], aspa = c == "\"", simples = c == "'"
        switch l {
        case .javascript, .typescript:
            if c == "`" { return (Aspas(fim: c, linhas: true, buraco: .cifrao), 1) }
            return aspa || simples ? (Aspas(fim: c, continua: true), 1) : nil
        case .python:
            guard aspa || simples else { return nil }
            let tres = em(i + 1) == c && em(i + 2) == c
            return (Aspas(fim: c, vezes: tres ? 3 : 1, continua: true, linhas: tres, buraco: formato ? .chaves(1) : .nada), tres ? 3 : 1)
        case .sql: return aspa || simples || c == "`" ? (Aspas(fim: c, escapa: false, dobra: true, linhas: simples), 1) : nil
        case .swift:
            var j = i; while j < i + 8, em(j) == "#" { j += 1 }
            guard em(j) == "\"" else { return nil }
            let tres = em(j + 1) == "\"" && em(j + 2) == "\""
            return (Aspas(fim: em(j), vezes: tres ? 3 : 1, cercas: j - i, linhas: tres, buraco: .barra), j - i + (tres ? 3 : 1))
        case .csharp:
            if simples { return (Aspas(fim: c), 1) }
            var j = i, cifroes = 0, literal = false
            while j < i + 8, em(j) == "$" || em(j) == "@" { if em(j) == "$" { cifroes += 1 } else { literal = true }; j += 1 }
            guard em(j) == "\"" else { return nil }
            let fim = em(j), buraco = cifroes > 0 ? Abre.chaves(cifroes) : .nada
            var q = j; while em(q) == fim { q += 1 }
            if q - j > 2, !literal { return (Aspas(fim: fim, vezes: q - j, escapa: false, linhas: true, buraco: buraco), q - i) }
            return (Aspas(fim: fim, escapa: !literal, dobra: literal, linhas: literal, buraco: buraco), j + 1 - i)
        default: return nil
        }
    }
    /// Começa num algarismo; a cor pode começar antes, no sinal ou no ponto.
    mutating func numero(de a: Int, porcento: Bool = false) {
        let base = t[i] == "0" && letra(em(i + 1)) && em(i + 1) != "e" && em(i + 1) != "E"
        while i < n {
            let c = t[i]
            if c < 128, letra(c) || digito(c) {
                i += 1
                if !base, c == "e" || c == "E", em(i) == "+" || em(i) == "-", digito(em(i + 1)) { i += 1 }
            } else if c == ".", !base, digito(em(i + 1)) { i += 1 } else { break }
        }
        if porcento, em(i) == "%" { i += 1 }
        marcar(a, i, .numero)
    }
    /// Uma expressão regular cabe na linha. Sem fechar, era só uma divisão.
    mutating func regex(fim: String, de: Int) -> Bool {
        guard i >= semRegex else { return false }
        var j = de, classe = false
        while j < n, !quebra(t[j]) {
            let c = t[j]
            if c == "\\", j + 1 < n, !quebra(t[j + 1]) { j += 2; continue }
            if c == "[" { classe = true } else if c == "]" { classe = false }
            else if c == "/", !classe, igual(fim, j) {
                j += fim.utf16.count; while em(j) < 128, letra(em(j)) { j += 1 }
                pintar(ate: j, .texto); veio(valor: true); return true
            }
            j += 1
        }
        semRegex = j; return false
    }
    mutating func nome(_ l: Linguagem, _ r: Palavras) {
        let a = i, js = l == .javascript || l == .typescript
        while i < n, letra(t[i]) || digito(t[i]) || js && t[i] == "$" { i += 1 }
        // Nenhuma palavra das linguagens é maior que isto.
        let s = i - a <= 16 ? palavra(a, i) : "", k = l == .sql ? s.lowercased() : s
        if l == .python, i - a <= 2, em(i) == "\"" || em(i) == "'", ["r", "b", "u", "f", "t", "rb", "br", "rf", "fr", "rt", "tr"].contains(s.lowercased()),
           let (x, pula) = aspas(l, formato: s.lowercased().contains { $0 == "f" || $0 == "t" }) { return abrir(x, de: a, pula: pula) }
        let j = semEspaco(i), p = em(j), chama = em(i) == "(", era = antes, nomeado = nomeAntes, s0 = sinal
        veio(valor: true, nome: true)
        if a > 0, t[a - 1] == ".", !(a > 1 && t[a - 2] == ".") { if chama { marcar(a, i, .funcao) }; return }
        // `for:` e `in:` são nomes de argumentos ou de campos.
        let rotulo = em(i) == ":" && l != .python && l != .sql && k != "default" && !Palavras.valores.contains(k)
        if !rotulo, r.chaves.contains(k) || r.talvez.contains(k) && segue(j, colado: j == i) {
            marcar(a, i, .palavra); return veio(valor: Palavras.valores.contains(k), palavra: k)
        }
        if r.tipos.contains(k), !js || pedeTipo(s0) || ["as", "is", "extends", "keyof"].contains(era) { return marcar(a, i, .tipo) }
        if Palavras.nomeiaFuncao.contains(era) { return marcar(a, i, .funcao) }
        if Palavras.nomeiaTipo.contains(era) { return marcar(a, i, .tipo) }
        guard l != .sql, maiuscula(t[a]) else { if chama { marcar(a, i, .funcao) }; return }
        if l == .csharp {
            if chama { return marcar(a, i, era == "new" ? .tipo : .funcao) }
            // Uma propriedade também começa com maiúscula: só é tipo onde um tipo cabe.
            if nomeado || operador(p) && !["is", "as", "using", "namespace", "new"].contains(era) { return }
        }
        // `TAMANHO_MAXIMO` é um valor fixo.
        if !(s.contains("_") && s == s.uppercased()) { marcar(a, i, .tipo) }
    }
    func pedeTipo(_ c: UInt16) -> Bool { switch c { case ":", "<", "|", "&", "=", ",": true; default: false } }
    func operador(_ c: UInt16) -> Bool { switch c { case ";", "=", "+", "-", "*", "/", "%", "!", "&", "|": true; default: false } }
    /// Vem mais alguma coisa que faz da palavra anterior uma da linguagem?
    func segue(_ j: Int, colado: Bool) -> Bool {
        let c = em(j)
        if c == "{" { return true }
        if colado || j >= n { return false }
        switch c { case "\"", "'", "`", "[", "(", "*", "-", "@", "#", "$": return true; default: return letra(c) || digito(c) }
    }

    // MARK: JSX

    func comecaJSX() -> Bool {
        if em(i + 1) == ">" { return true }
        guard letra(em(i + 1)) else { return false }
        var j = i + 1; while j < n, !cortaMarca(t[j]), t[j] != "," { j += 1 }
        // `<T,>(x)` e `<T extends U>(x)` são tipos.
        return em(j) != "," && !igual("extends ", semEspaco(j))
    }
    mutating func marcaJSX(_ fechando: Bool) {
        let c = t[i], p = em(i + 1)
        switch c {
        case ">":
            i += 1; pilha.removeLast()
            if fechando { veio(valor: true) } else { pilha.append(.filhos) }
        case "/":
            if p == ">" { i += 2; pilha.removeLast(); veio(valor: true) } else if !comentario(.javascript, c, p) { i += 1 }
        case "\"", "'": abrir(Aspas(fim: c, escapa: false, linhas: true), de: i, pula: 1)
        case "{": i += 1; pilha.append(.codigo(Buraco(fecha: "}"))); veio()
        default:
            let a = i; i += 1
            guard letra(c) else { return }
            while i < n, !cortaMarca(t[i]), t[i] != "{" { i += 1 }
            marcar(a, i, .marca)
        }
    }
    mutating func filhosJSX() {
        while i < n, t[i] != "<", t[i] != "{" { i += 1 }
        guard i < n else { return }
        let p = em(i + 1)
        if t[i] == "{" { pilha.append(.codigo(Buraco(fecha: "}"))); veio() }
        else if p == "/" { i += 1; pilha[pilha.count - 1] = .marca(fechando: true) }
        else if letra(p) || p == ">" { pilha.append(.marca(fechando: false)) }
        i += 1
    }

    // MARK: shell

    /// Também serve ao Dockerfile e ao Makefile.
    mutating func shell() {
        // `comando`: a próxima palavra é um comando. `atribui`: veio `X=` nesta altura da pilha e, depois do valor, ainda pode vir um. `laco`: falta o `in` do `for` ou do `case`.
        var comando = true, atribui = -1, declara = false, laco = false, funcao = false
        var embutidos: [(fim: [UInt16], recuo: Bool)] = []
        while i < n, !parar() {
            let c = t[i], p = em(i + 1)
            var quieto = false
            if case .codigo(let b)? = pilha.last { quieto = b.quieto }
            if quebra(c) {
                i = min(n, i + (c == 13 && p == 10 ? 2 : 1))
                for (k, e) in embutidos.enumerated() {
                    if k > 0 { i = min(n, i + (em(i) == 13 && em(i + 1) == 10 ? 2 : 1)) }
                    embutido(e.fim, recuo: e.recuo)
                }
                embutidos = []; comando = true; atribui = -1; declara = false; laco = false
                continue
            }
            if espaco(c) { i += 1; if atribui == pilha.count { comando = true; atribui = -1 }; continue }
            switch c {
            case "\\":
                if quebra(p) { i += p == 13 && em(i + 2) == 10 ? 3 : 2 } else { i += p >= 0xD800 && p < 0xDC00 ? 3 : 2; comando = false }
                i = min(n, i)
            case "#" where i == 0 || cortaShell(t[i - 1]): pintar(ate: fimDaLinha(i), .comentario)
            case "'": abrir(Aspas(fim: c, escapa: false, linhas: true), de: i, pula: 1); comando = false
            case "\"": abrir(Aspas(fim: c, linhas: true, buraco: .comando), de: i, pula: 1); comando = abriu
            case "$" where p == "(":
                let conta = em(i + 2) == "("
                i += conta ? 3 : 2; pilha.append(.codigo(Buraco(fecha: ")", vezes: conta ? 2 : 1, quieto: conta))); comando = true
            case "$" where p == "'": abrir(Aspas(fim: p, linhas: true), de: i, pula: 2); comando = false
            case "$": variavel(p); comando = false
            case "<" where p == "<":
                if em(i + 2) == "<" { i += 3 } else if quieto { i += 2 } else if let e = anuncio() { embutidos.append(e) }
            case "<", ">": i += p == "&" || p == ">" || p == "|" ? 2 : 1
            case "&" where p == ">": i += 2
            case ";", "|", "&", "`": i += 1; comando = true; atribui = -1; declara = false; laco = false
            case "(":
                if p == "(", comando || laco, !quieto { i += 2; pilha.append(.codigo(Buraco(fecha: ")", vezes: 2, quieto: true))) }
                else { contar(c); i += 1; comando = true }
            case ")": if fechar(c) { comando = abriu } else { i += 1; comando = true }
            case "{" where i + 1 >= n || cortaShell(p), "}" where comando: i += 1; comando = true
            default:
                let a = i, pode = (comando || declara) && !quieto
                var simples = letra(c); i += 1
                while i < n, !cortaShell(t[i]), !(simples && pode && atribuicao(i) > 0) { if !letra(t[i]), !digito(t[i]) { simples = false }; i += 1 }
                if simples, pode, atribuicao(i) > 0 {
                    marcar(a, i, .marca); i += atribuicao(i); atribui = comando ? pilha.count : -1; comando = false
                    if em(i) == "(" { i += 1; pilha.append(.codigo(Buraco(fecha: ")", quieto: true))) }
                    continue
                }
                let s = i - a <= 16 ? palavra(a, i) : ""
                guard comando, !quieto else {
                    if laco, s == "in" { marcar(a, i, .palavra); laco = false } else if funcao { marcar(a, i, .funcao); funcao = false }
                    else if digito(c), (a..<i).allSatisfy({ digito(t[$0]) }) { marcar(a, i, .numero) }
                    continue
                }
                comando = false
                if Palavras.shell.chaves.contains(s) || Palavras.docker.contains(s) && espaco(em(i)) {
                    marcar(a, i, .palavra)
                    comando = Palavras.antesDeComando.contains(s) || s == "RUN"; declara = Palavras.declara.contains(s)
                    laco = s == "for" || s == "case" || s == "select"; funcao = s == "function"
                } else if s == "!" { comando = true }
                // `alvo:` do Makefile.
                else if t[i - 1] == ":", a == 0 || quebra(t[a - 1]) { marcar(a, i - 1, .marca) }
                // `VALOR := x` do Makefile.
                else if simples, espaco(em(i)), atribuicao(semEspaco(i)) > 0 { marcar(a, i, .marca) }
                // `opcao)` do `case`.
                else if em(i) == ")", pilha.isEmpty { continue }
                else if letra(c) || c == "/" || c == "." || c == "~" { marcar(a, i, .funcao) }
            }
        }
    }
    /// O tamanho de `=`, `+=`, `:=` ou `?=` em `k`, ou zero.
    func atribuicao(_ k: Int) -> Int {
        switch em(k) { case "=": 1; case "+", ":", "?": em(k + 1) == "=" ? 2 : 0; default: 0 }
    }
    mutating func variavel(_ p: UInt16) {
        var j = i + 1
        if p == "{" {
            var nivel = 1; j += 1
            while j < n, nivel > 0, !quebra(t[j]) {
                if t[j] == "\\", j + 1 < n, !quebra(t[j + 1]) { j += 1 } else if t[j] == "{" { nivel += 1 } else if t[j] == "}" { nivel -= 1 }
                j += 1
            }
        } else {
            switch p { case "@", "*", "#", "?", "$", "!", "-": j += 1; default: if digito(p) { j += 1 } else { while letra(em(j)) || digito(em(j)) { j += 1 } } }
            if j == i + 1 { i = j; return }
        }
        pintar(ate: j, .marca)
    }
    /// `<<FIM`, `<<-FIM` ou `<<'FIM'`: o texto começa na linha seguinte.
    mutating func anuncio() -> (fim: [UInt16], recuo: Bool)? {
        var j = i + 2; let recuo = em(j) == "-"; if recuo { j += 1 }
        j = semEspaco(j)
        let de = j, q = em(j), aspa = q == "'" || q == "\""
        if aspa || q == "\\" { j += 1 }
        let a = j; while letra(em(j)) || digito(em(j)) || em(j) == "-" || em(j) == "." { j += 1 }
        guard letra(em(a)), !aspa || em(j) == q else { i += 2; return nil }
        i = de; pintar(ate: aspa ? j + 1 : j, .texto)
        return (Array(t[a..<j]), recuo)
    }
    mutating func embutido(_ fim: [UInt16], recuo: Bool) {
        let a = i
        while i < n {
            var j = i; if recuo { while em(j) == 9 { j += 1 } }
            let f = fimDaLinha(i)
            if f - j == fim.count, t[j..<f].elementsEqual(fim) { i = f; break }
            i = min(n, f + 1)
        }
        marcar(a, i, .texto)
    }

    // MARK: HTML e XML

    mutating func html(xml: Bool) {
        while i < n, !parar() {
            let p = em(i + 1)
            if t[i] != "<" { i += 1 }
            else if igual("<!--", i) { pintar(ate: achar("-->", i + 4) + 3, .comentario) }
            else if igual("<![CDATA[", i) { i = min(n, achar("]]>", i) + 3) }
            else if letra(p) || p == "/" || p == "!" || p == "?" {
                let (nome, tipo) = marcaHTML()
                // No XAML, `<Style>` é uma marca comum.
                guard !xml, nome == "script" || nome == "style" else { continue }
                dentro(ate: achar("</" + nome, i, caixa: false), nome == "style" ? .css : Self.roteiro(tipo.lowercased().trimmingCharacters(in: ["\"", "'", " "])))
            } else { i += 1 }
        }
    }
    /// A linguagem de um `<script>`, pelo atributo `type`.
    static func roteiro(_ tipo: String) -> Linguagem {
        func tem(_ s: String...) -> Bool { s.contains { tipo.contains($0) } }
        if tem("json", "importmap") { return .json }
        if tem("babel", "jsx") { return .javascript }
        return tipo.isEmpty || tem("javascript", "module", "typescript", "ecmascript") ? .typescript : .nenhuma
    }
    /// Lê de `<` a `>`. Devolve o nome de uma marca que abre e o valor do atributo `type`.
    mutating func marcaHTML() -> (nome: String, tipo: String) {
        let p = em(i + 1), abre = letra(p); i += abre ? 1 : 2
        let a = i; while i < n, !cortaMarca(t[i]) { i += 1 }
        marcar(a, i, p == "!" || p == "?" ? .palavra : .marca)
        let nome = abre && i - a <= 16 ? palavra(a, i).lowercased() : ""
        var atributo = "", tipo = "", falta = false
        while i < n, !parar() {
            let c = t[i], de = i
            if c == ">" { i += 1; break }
            // A marca de antes ficou sem fechar.
            if c == "<" { break }
            if espaco(c) || quebra(c) { i += 1; continue }
            if c == "=" { falta = true; i += 1; continue }
            if c == "\"" || c == "'" { abrir(Aspas(fim: c, escapa: false, linhas: true), de: i, pula: 1) }
            else if falta { while i < n, t[i] != ">", !espaco(t[i]), !quebra(t[i]) { i += 1 }; marcar(de, i, .texto) }
            else if c == "/" || c == "?" { i += 1; continue }
            else {
                while i < n, !cortaMarca(t[i]) { i += 1 }
                marcar(de, i, .marca); atributo = i - de == 4 ? palavra(de, i).lowercased() : ""; continue
            }
            if falta, atributo == "type", i - de < 80 { tipo = palavra(de, i) }
            falta = false
        }
        return (nome, tipo)
    }

    // MARK: CSS e SCSS

    mutating func css() {
        // Cada trecho entre `;`, `{` e `}` é um seletor (termina em `{`), uma regra (`@media`) ou uma propriedade.
        var comeco = true, seletor = false, regra = false, depois = false, declara = false
        while i < n, !parar() {
            let c = t[i], p = em(i + 1), a = i
            if c == "/", p == "*" { pintar(ate: achar("*/", i + 2) + 2, .comentario); continue }
            if c == "/", p == "/" { pintar(ate: fimDaLinha(i), .comentario); continue }
            if espaco(c) || quebra(c) { i += 1; continue }
            if comeco { comeco = false; depois = false; declara = false; regra = c == "@"; seletor = !regra && abreBloco() }
            switch c {
            case "#" where p == "{": while i < n, t[i] != "}", !quebra(t[i]) { i += 1 }; if em(i) == "}" { i += 1 }
            case ";", "{", "}": comeco = true; i += 1
            case "\"", "'": abrir(Aspas(fim: c, continua: true), de: i, pula: 1)
            case ":" where !seletor: depois = true; i += 1
            case ":" where p == ":" || letra(p): i += p == ":" ? 2 : 1; nomeCSS(); marcar(a, i, .palavra)
            case "!": i += 1; nomeCSS(); if i > a + 1 { marcar(a, i, .palavra) }
            case "@": i += 1; nomeCSS(); marcar(a, i, .palavra); declara = ["@include", "@mixin", "@function"].contains(palavra(a, i))
            case "." where digito(p), "-" where digito(p): i += 1; numero(de: a, porcento: true)
            case _ where digito(c): numero(de: a, porcento: true)
            case ".", "#", "%":
                i += 1; nomeCSS()
                if i > a + 1 { if seletor { marcar(a, i, .tipo) } else if c == "#", depois || regra { marcar(a, i, .numero) } }
            default:
                nomeCSS()
                if i == a { i += 1 }
                else if em(i) == "(" , !seletor {
                    marcar(a, i, .funcao); let e = semEspaco(i + 1)
                    if igual("url", a, caixa: false), i - a == 3, em(e) != "\"", em(e) != "'" { i += 1; var j = i; while j < n, t[j] != ")", !quebra(t[j]) { j += 1 }; if j > i { pintar(ate: j, .texto) } }
                } else if declara { marcar(a, i, .funcao); declara = false }
                else if seletor { marcar(a, i, .tipo) }
                else if !depois, !regra { marcar(a, i, .marca) }
            }
        }
    }
    mutating func nomeCSS() { while i < n, letra(t[i]) || digito(t[i]) || t[i] == "-" || t[i] == "$" || t[i] == "\\" { i = min(n, i + (t[i] == "\\" ? 2 : 1)) } }
    /// O pedaço que começa em `i` termina em `{`?
    func abreBloco() -> Bool {
        var j = i
        while j < n {
            switch t[j] {
            case "#" where em(j + 1) == "{": while j < n, t[j] != "}", !quebra(t[j]) { j += 1 }
            case "{": return true
            case ";", "}": return false
            default: j += 1; continue
            }
            j += 1
        }
        return false
    }

    // MARK: JSON, YAML, TOML e listas

    mutating func json() {
        while i < n, !parar() {
            let c = t[i], a = i
            if c == "\"" || c == "'" {
                abrir(Aspas(fim: c), de: i, pula: 1)
                var j = i; while espaco(em(j)) || quebra(em(j)) { j += 1 }
                if em(j) == ":" { virouChave() }
            } else if digito(c) || c == "-" && digito(em(i + 1)) { if c == "-" { i += 1 }; numero(de: a) }
            else if letra(c) {
                while letra(em(i)) || digito(em(i)) { i += 1 }
                if ["true", "false", "null"].contains(palavra(a, i)) { marcar(a, i, .palavra) }
            } else if !comentario(.json, c, em(i + 1)) { i += 1 }
        }
    }
    mutating func yaml() {
        var fluxo = 0
        while i < n, !parar() {
            let linha = i; i = semEspaco(i)
            // Um bloco (`|`) vai até uma linha que não seja mais recuada que isto.
            var recuo = i - linha, chave = false
            while em(i) == "-", i + 1 >= n || espaco(em(i + 1)) || quebra(em(i + 1)) { recuo = i - linha; i = semEspaco(i + 1) }
            while i < n, !quebra(t[i]) {
                let c = t[i], a = i
                switch c {
                case "#" where i == linha || espaco(t[i - 1]): pintar(ate: fimDaLinha(i), .comentario)
                case "\"", "'":
                    abrir(Aspas(fim: c, escapa: c == "\"", dobra: c == "'", linhas: true), de: i, pula: 1)
                    if em(i) == ":", !chave || fluxo > 0 { virouChave(); chave = true; recuo = a - linha; i += 1 }
                case "{", "[": fluxo += 1; i += 1
                case "}", "]": fluxo = max(0, fluxo - 1); i += 1
                case "&", "*", "!": i += 1; while i < n, !espaco(t[i]), !quebra(t[i]), t[i] != ",", t[i] != "]" { i += 1 }; marcar(a, i, .tipo)
                case "|", ">": if !blocoYAML(recuo) { i += 1 }
                case _ where espaco(c), ",": i += 1
                default:
                    while i < n, !quebra(t[i]) {
                        let c = t[i], p = em(i + 1)
                        if c == ":", !chave || fluxo > 0, i + 1 >= n || espaco(p) || quebra(p) { break }
                        if c == "#", i > a, espaco(t[i - 1]) { break }
                        if fluxo > 0, c == "," || c == "]" || c == "}" { break }
                        i += 1
                    }
                    if em(i) == ":", i > a || c == ":", i + 1 >= n || espaco(em(i + 1)) || quebra(em(i + 1)), !chave || fluxo > 0 {
                        marcar(a, i, .marca); chave = true; recuo = a - linha; i += 1
                    } else { solto(a, i, extras: ["yes", "no", "on", "off", "~", "null"]) }
                }
            }
            i = min(n, i + 1)
        }
    }
    /// Um valor sem aspas: número, data, verdadeiro ou falso.
    mutating func solto(_ a: Int, _ b: Int, extras: Set<String> = []) {
        var b = b; while b > a, espaco(t[b - 1]) { b -= 1 }
        guard b > a, b - a <= 40 else { return }
        let s = palavra(a, b).lowercased()
        if s == "true" || s == "false" || extras.contains(s) { return marcar(a, b, .palavra) }
        let x = t[a] == "-" || t[a] == "+" || t[a] == "." ? a + 1 : a
        guard x < b, digito(t[x]) else { return }
        let base = t[x] == "0" && x + 1 < b && letra(t[x + 1])
        for k in x..<b {
            switch t[k] { case ".", "_", "-", "+", ":", "e", "E", "T", "Z": continue; default: if digito(t[k]) || base && t[k] < 128 && letra(t[k]) { continue }; return }
        }
        marcar(a, b, .numero)
    }
    mutating func blocoYAML(_ recuo: Int) -> Bool {
        var j = i + 1; while em(j) == "-" || em(j) == "+" || digito(em(j)) { j += 1 }
        j = semEspaco(j)
        guard j >= n || quebra(t[j]) || t[j] == "#" else { return false }
        i = j; if em(i) == "#" { pintar(ate: fimDaLinha(i), .comentario) }
        if i < n { i += 1 }
        let a = i; var fim = i
        while i < n {
            let f = fimDaLinha(i), c = semEspaco(i)
            if c < f { if c - i <= recuo { break }; fim = f }
            i = min(n, f + 1)
        }
        marcar(a, fim, .texto)
        // Quem chamou ainda vai pular a quebra desta linha.
        if quebra(t[i - 1]) { i -= 1 }
        return true
    }
    mutating func toml() {
        var comeco = true
        while i < n, !parar() {
            let c = t[i], a = i, era = comeco
            if quebra(c) { comeco = true; i += 1; continue }
            if espaco(c) { i += 1; continue }
            comeco = false
            if c == "#" || era && c == ";" { pintar(ate: fimDaLinha(i), .comentario) }
            else if c == "[", era, let f = cabecalho() { pintar(ate: f, .titulo) }
            else if c == "\"" || c == "'" {
                let tres = em(i + 1) == c && em(i + 2) == c
                abrir(Aspas(fim: c, vezes: tres ? 3 : 1, escapa: c == "\"", linhas: tres), de: i, pula: tres ? 3 : 1)
                if em(semEspaco(i)) == "=" { virouChave() }
            } else {
                while i < n, letra(t[i]) || digito(t[i]) || t[i] == "-" || t[i] == "_" || t[i] == "." || t[i] == "+" || t[i] == ":" { i += 1 }
                if i == a { i += 1 } else if em(semEspaco(i)) == "=" { marcar(a, i, .marca) } else { solto(a, i) }
            }
        }
    }
    /// O fim de `[tabela]` ou `[[lista]]`. Uma lista de valores também pode começar a linha.
    func cabecalho() -> Int? {
        var j = i + 1; if em(j) == "[" { j += 1 }
        j = semEspaco(j); guard letra(em(j)) || em(j) == "*" else { return nil }
        while j < n, t[j] != "]", t[j] != ",", !quebra(t[j]) { j += 1 }
        guard em(j) == "]" else { return nil }
        while em(j) == "]" { j += 1 }
        let d = semEspaco(j); return d >= n || quebra(t[d]) || t[d] == "#" ? j : nil
    }
    mutating func lista() {
        while i < n, !parar() {
            let f = fimDaLinha(i)
            if t[i] == "#" { marcar(i, f, .comentario) } else if t[i] == "!" { marcar(i, i + 1, .palavra) }
            i = min(n, f + 1)
        }
    }

    // MARK: Markdown

    mutating func markdown() {
        if i == 0, igual("---", 0), quebra(em(3)) {
            var j = fimDaLinha(0) + 1; while j < n, !(igual("---", j) && fimDaLinha(j) == j + 3) { j = fimDaLinha(j) + 1 }
            if j < n { i = 4; dentro(ate: j, .yaml); i = j + 3 }
        }
        while i < n, !parar() {
            if quebra(t[i]) { i += 1; continue }
            var j = semEspaco(i); while em(j) == ">" { marcar(j, j + 1, .marca); j = semEspaco(j + 1) }
            let c = em(j), fim = fimDaLinha(j); i = j
            var k = j; while em(k) == c, k < fim { k += 1 }
            switch c {
            case "~" where k - j > 2: bloco(c, k - j, k, fim)
            case "`" where k - j > 2 && !t[k..<fim].contains(c): bloco(c, k - j, k, fim)
            case "#" where k - j <= 6 && (k == fim || espaco(t[k])): pintar(ate: fim, .titulo)
            case "-" where espaco(em(j + 1)), "*" where espaco(em(j + 1)), "+" where espaco(em(j + 1)): pintar(ate: j + 1, .marca); corrido(fim)
            default:
                k = j; while digito(em(k)), k < j + 9 { k += 1 }
                if k > j, em(k) == "." || em(k) == ")", espaco(em(k + 1)) { pintar(ate: k + 1, .marca) }
                corrido(fim)
            }
        }
    }
    /// Um bloco de código, com as cores da linguagem dele. Sem fechar, vai até o fim do texto.
    mutating func bloco(_ c: UInt16, _ cerca: Int, _ k: Int, _ fim: Int) {
        let a = semEspaco(k); var b = a; while b < fim, !espaco(t[b]) { b += 1 }
        let l = b - a <= 20 ? Linguagem(bloco: palavra(a, b).lowercased()) : .nenhuma
        pintar(ate: fim, .marca); i = min(n, fim + 1)
        var j = i, fecha = n, depois = n
        while j < n {
            let f = fimDaLinha(j), x = semEspaco(j); var y = x; while em(y) == c { y += 1 }
            if y - x >= cerca, semEspaco(y) >= f { fecha = x; depois = f; break }
            j = f + 1
        }
        // Um Markdown dentro de outro poderia ter outro dentro, sem fim.
        if l == .nenhuma || l == .markdown { marcar(i, fecha, .texto); i = fecha } else { dentro(ate: fecha, l) }
        marcar(fecha, depois, .marca); i = depois
    }
    /// O resto de uma linha comum: código, endereços e comentários.
    mutating func corrido(_ fim: Int) {
        while i < fim {
            switch t[i] {
            case "\\": i = min(fim, i + 2)
            case "`":
                var k = i; while k < fim, t[k] == "`" { k += 1 }
                let vezes = k - i; var j = k, achou = false
                while j < fim, !achou { let x = j; while j < fim, t[j] == "`" { j += 1 }; if j - x == vezes { achou = true } else if j == x { j += 1 } }
                if achou { pintar(ate: j, .texto) } else { i = k }
            case "<" where igual("<!--", i): pintar(ate: achar("-->", i + 4) + 3, .comentario)
            case "]" where em(i + 1) == "(": i += 2; let a = i; while i < fim, t[i] != ")", !espaco(t[i]) { i += 1 }; marcar(a, i, .marca)
            case "h" where (i == 0 || !letra(t[i - 1])) && (igual("https://", i) || igual("http://", i)):
                let a = i
                endereco: while i < fim { switch t[i] { case ")", ">", "\"", "'", "`", "]", "|": break endereco; default: if espaco(t[i]) { break endereco }; i += 1 } }
                marcar(a, i, .marca)
            default: i += 1
            }
        }
    }
}
