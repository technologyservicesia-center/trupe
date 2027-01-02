import Foundation

// MARK: peças

/// Um arquivo separado em nomes, textos e sinais. Comentários ficam de fora e um texto entre aspas é uma peça só: nada dentro deles vira rota por engano.
struct Codigo {
    enum Lingua { case js, cs, py }
    struct Peca {
        enum Tipo: UInt8 { case nome, texto, molde, regex, numero, sinal }
        let tipo: Tipo
        /// O sinal. Num texto, 1 se as barras invertidas valem como estão.
        let sinal: UInt8
        let de: Int32, ate: Int32, linha: Int32
        /// Em parênteses, colchetes e chaves, onde está o outro.
        var par: Int32 = -1
    }
    /// Sinais de mais de uma letra.
    static let seta: Unicode.Scalar = "\u{1}", igual: Unicode.Scalar = "\u{2}", diferente: Unicode.Scalar = "\u{3}", ou: Unicode.Scalar = "\u{4}", e: Unicode.Scalar = "\u{5}", nulo: Unicode.Scalar = "\u{6}", espalha: Unicode.Scalar = "\u{7}"

    let lugar: String, lingua: Lingua
    private let b: [UInt8]
    let p: [Peca]
    var n: Int { p.count }

    init(_ lugar: String, _ lingua: Lingua, _ b: [UInt8]) { self.lugar = lugar; self.lingua = lingua; self.b = b; p = Self.separar(b, lingua) }

    // MARK: consulta

    func s(_ k: Int, _ c: Unicode.Scalar) -> Bool { k >= 0 && k < p.count && p[k].tipo == .sinal && UInt32(p[k].sinal) == c.value }
    func tipo(_ k: Int) -> Peca.Tipo? { k >= 0 && k < p.count ? p[k].tipo : nil }
    func cru(_ k: Int) -> String { String(decoding: b[Int(p[k].de)..<Int(p[k].ate)], as: UTF8.self) }
    func nome(_ k: Int) -> String? { tipo(k) == .nome ? cru(k) : nil }
    func e(_ k: Int, _ palavra: StaticString) -> Bool {
        guard k >= 0, k < p.count, p[k].tipo == .nome, Int(p[k].ate - p[k].de) == palavra.utf8CodeUnitCount else { return false }
        return b.withUnsafeBytes { memcmp($0.baseAddress! + Int(p[k].de), palavra.utf8Start, palavra.utf8CodeUnitCount) == 0 }
    }
    func e(_ k: Int, nome: String) -> Bool { tipo(k) == .nome && cru(k) == nome }
    func linha(_ k: Int) -> Int { k < p.count ? Int(p[k].linha) : 1 }
    /// Onde fecha o que abre em `k`, ou onde abre o que fecha ali. Sem par, o fim do arquivo.
    func par(_ k: Int) -> Int { guard k >= 0, k < p.count else { return p.count }; let x = Int(p[k].par); return x >= 0 ? x : fecha(k) ? k : p.count }
    func abre(_ k: Int) -> Bool { s(k, "(") || s(k, "[") || s(k, "{") }
    func fecha(_ k: Int) -> Bool { s(k, ")") || s(k, "]") || s(k, "}") }
    /// A próxima peça no mesmo nível.
    func pular(_ k: Int) -> Int { abre(k) ? max(k, par(k)) + 1 : k + 1 }

    /// De `a` até antes de `b`. Vazia quando não dá: num arquivo estragado, o que fecha pode vir antes do que abre.
    func faixa(_ a: Int, _ b: Int) -> Range<Int> { let x = min(max(a, 0), n); return x..<max(x, min(b, n)) }
    /// O que está entre `k` e o seu par.
    func dentro(_ k: Int) -> Range<Int> { faixa(k + 1, par(k)) }

    /// Separa por um sinal, sem entrar no que está entre parênteses.
    func partes(_ r: Range<Int>, por c: Unicode.Scalar = ",") -> [Range<Int>] {
        var l: [Range<Int>] = [], de = r.lowerBound, k = de, passos = 0
        let fim = min(r.upperBound, n)
        while k < fim, l.count < 100, passos < 4000 {
            if s(k, c) { if k > de { l.append(de..<k) }; de = k + 1 }
            k = pular(k); passos += 1
        }
        if de < fim { l.append(de..<fim) }
        return l
    }
    func argumentos(_ k: Int) -> [Range<Int>] { partes(dentro(k)) }
    /// Pula "<Tipo, Outro>", que pode vir entre o nome e os parênteses.
    func semTipos(_ k: Int) -> Int {
        guard s(k, "<") else { return k }
        var j = k, nivel = 0, passos = 0
        while j < n, passos < 200 {
            if s(j, "<") { nivel += 1 } else if s(j, ">") { nivel -= 1; if nivel == 0 { return j + 1 } } else if s(j, ";") { break }
            j = pular(j); passos += 1
        }
        return k
    }
    /// Onde termina a expressão que começa em `v`. Em C#, só no ponto e vírgula; nas outras, também na quebra de linha que não continua a conta.
    func fimDaExpressao(_ v: Int) -> Int {
        var k = v, passos = 0
        while k < n, passos < 2000 {
            if s(k, ";") || s(k, ",") || fecha(k) { return k }
            if k > v, lingua != .cs, p[k].linha > p[k - 1].linha, lingua == .py || !continua(k) { return k }
            k = pular(k); passos += 1
        }
        return min(k, n)
    }
    private func continua(_ k: Int) -> Bool {
        p[k].tipo == .sinal && !abre(k) && !s(k, "!") && !s(k, "@") || p[k - 1].tipo == .sinal && !fecha(k - 1)
    }
    /// O bloco ou a instrução que vem em `k`.
    func instrucao(_ k: Int) -> Range<Int> {
        s(k, "{") ? dentro(k) : faixa(k, fimDaExpressao(k))
    }

    // MARK: textos

    static let buraco: Character = "\u{0}"

    /// Nenhum caminho de verdade é maior; decodificar textos enormes a cada consulta travaria a leitura.
    func curta(_ k: Int) -> Bool { p[k].ate - p[k].de <= 2000 }
    func texto(_ k: Int) -> String? { tipo(k) == .texto && curta(k) ? solto(cru(k)[...], cru: p[k].sinal == 1) : nil }
    private func solto(_ t: Substring, cru: Bool) -> String {
        guard !cru, t.contains("\\") else { return String(t) }
        var r = "", escapa = false
        for c in t {
            if escapa {
                escapa = false
                switch c {
                case "n", "r", "t": r.append(" ")
                case "\\", "/", "\"", "'", "`", "$", "{": r.append(c)
                default: if lingua == .py { r.append("\\") }; r.append(c)
                }
            } else if c == "\\" { escapa = true } else { r.append(c) }
        }
        return r
    }
    /// Um texto com buracos (`${x}`, `{x}`). O que não dá para saber vira `buraco`.
    func molde(_ k: Int, _ valor: (String) -> [String]?) -> [String] {
        guard curta(k) else { return [String(Self.buraco)] }
        let t = cru(k), abre = lingua == .js ? "${" : "{"
        var r = [""], resto = t[...]
        while let a = resto.range(of: abre) {
            let antes = solto(resto[..<a.lowerBound], cru: false)
            guard let f = resto[a.upperBound...].firstIndex(of: "}") else { break }
            let dentro = resto[a.upperBound..<f].trimmingCharacters(in: .whitespaces)
            let v = dentro.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" || $0 == "." } ? valor(dentro) : nil
            r = Self.somar(r.map { $0 + antes }, v ?? [String(Self.buraco)]); resto = resto[resto.index(after: f)...]
            if r.count > 32 { return [String(Self.buraco)] }
        }
        return r.map { $0 + solto(resto, cru: false) }
    }
    static func somar(_ a: [String], _ b: [String]) -> [String] { a.flatMap { x in b.map { curto(x + $0) } } }
    /// Um nome repetido dentro de outro dobraria o texto a cada volta. A tela mostra 300 letras de um caminho.
    static func curto(_ t: String) -> String { t.utf8.count <= 600 ? t : String(t.unicodeScalars.prefix(600)) }

    // MARK: separação

    private static func letra(_ c: UInt8) -> Bool { c >= 97 && c <= 122 || c >= 65 && c <= 90 || c == 95 || c == 36 || c >= 128 }
    private static func digito(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
    /// Depois destas palavras, uma barra começa uma expressão regular; depois de um valor, divide.
    private static let antesDeRegex: Set<String> = ["return", "typeof", "case", "in", "of", "do", "else", "void", "delete", "throw", "new", "await", "yield"]

    /// Lê os bytes uma vez, da esquerda para a direita. O que não fecha não é procurado de novo: um arquivo estranho não trava a leitura.
    private static func separar(_ bytes: [UInt8], _ l: Lingua) -> [Peca] {
        var p: [Peca] = []; p.reserveCapacity(bytes.count / 5)
        bytes.withUnsafeBufferPointer { b in
            let n = b.count
            var i = 0, linha: Int32 = 1, abertos: [Int] = [], moldes = 0, semFim = 0
            // Até aqui, nesta linha, já se sabe que nada disto fecha.
            var semAspas = [0, 0], semRegex = 0
            func em(_ k: Int) -> UInt8 { k < n ? b[k] : 0 }
            func guardar(_ t: Peca.Tipo, _ de: Int, _ ate: Int, _ s: UInt8 = 0) { p.append(Peca(tipo: t, sinal: s, de: Int32(de), ate: Int32(min(ate, n)), linha: linha)) }
            func seguir(ate fim: Int) { while i < min(fim, n) { if b[i] == 10 { linha += 1 }; i += 1 } }
            func fimDaLinha(_ k: Int) -> Int { var j = k; while j < n, b[j] != 10 { j += 1 }; return j }
            /// A aspa que fecha na mesma linha.
            func fecha(_ q: UInt8, _ k: Int) -> Int? {
                var j = k
                while j < n, b[j] != 10 { if b[j] == 92 { j += 2; continue }; if b[j] == q { return j }; j += 1 }
                return nil
            }
            /// A sequência de `vezes` aspas iguais que fecha um texto de várias linhas.
            func fecha(_ q: UInt8, vezes: Int, _ k: Int, escapa: Bool) -> Int {
                var j = k
                while j < n {
                    if escapa, b[j] == 92 { j += 2; continue }
                    if b[j] == q { var f = j; while em(f) == q { f += 1 }; if f - j >= vezes { return f - vezes }; j = f } else { j += 1 }
                }
                return n
            }
            /// Um texto com `${…}`, que pode ter outros dentro.
            func fechaMolde(_ k: Int) -> Int? {
                var j = k, dentro: [UInt8] = [96]
                while j < n {
                    let c = b[j], texto = dentro.last == 96
                    if c == 92 { j += 2; continue }
                    if c == 96 { if texto { dentro.removeLast(); if dentro.isEmpty { return j } } else { dentro.append(96) } }
                    else if texto { if c == 36, em(j + 1) == 123 { dentro.append(123); j += 1 } }
                    else if c == 123 { dentro.append(123) } else if c == 125 { dentro.removeLast() }
                    else if c == 34 || c == 39, let f = fecha(c, j + 1) { j = f }
                    j += 1
                }
                return nil
            }
            /// No C#, `$"…{x}…"` numa linha só.
            func fechaBuracos(_ k: Int, dobra: Bool) -> Int? {
                var j = k, nivel = 0
                while j < n, dobra || b[j] != 10 {
                    let c = b[j]
                    if nivel == 0 {
                        if c == 92, !dobra { j += 2; continue }
                        if c == 34 { if dobra, em(j + 1) == 34 { j += 2; continue }; return j }
                        if c == 123 { if em(j + 1) == 123 { j += 2; continue }; nivel = 1 }
                    } else if c == 123 { nivel += 1 } else if c == 125 { nivel -= 1 } else if c == 34 { guard let f = fecha(34, j + 1) else { return nil }; j = f }
                    j += 1
                }
                return nil
            }
            func aspas(_ q: UInt8, de: Int, cru: Bool, molde: Bool) {
                let t = q == 34 ? 0 : 1
                if let f = i >= semAspas[t] ? fecha(q, de) : nil { guardar(molde ? .molde : .texto, de, f, cru ? 1 : 0); seguir(ate: f + 1) }
                // Um apóstrofo solto, como num texto do JSX.
                else { semAspas[t] = max(semAspas[t], fimDaLinha(i)); i = de }
            }
            func sinal(_ s: UInt8, _ tamanho: Int = 1) { guardar(.sinal, i, i + tamanho, s); i += tamanho }

            while i < n {
                let c = b[i]
                if c == 10 { linha += 1; i += 1; continue }
                if c <= 32 { i += 1; continue }
                if letra(c) || c == 35 && l == .js && i > 0 {
                    let de = i; i += 1
                    while i < n, letra(b[i]) || digito(b[i]) { i += 1 }
                    // r"…", f"…": a letra faz parte do texto.
                    if l == .py, i - de <= 2, em(i) == 34 || em(i) == 39 {
                        let marcas = b[de..<i].map { $0 | 32 }
                        if marcas.allSatisfy({ [114, 98, 117, 102].contains($0) }) { python(cru: marcas.contains(114), molde: marcas.contains(102)); continue }
                    }
                    if l == .cs, em(i) == 34 || em(i) == 64, b[de..<i].allSatisfy({ $0 == 36 }) { i = de; csharp(); continue }
                    guardar(.nome, de, i); continue
                }
                if digito(c) {
                    let de = i; i += 1
                    while i < n, letra(b[i]) || digito(b[i]) || b[i] == 46 && digito(em(i + 1)) { i += 1 }
                    guardar(.numero, de, i); continue
                }
                switch c {
                case 35: // #
                    i = fimDaLinha(i)
                case 47 where l != .py && em(i + 1) == 47: i = fimDaLinha(i)
                case 47 where l != .py && em(i + 1) == 42:
                    var j = i + 2; while j < n, !(b[j] == 42 && em(j + 1) == 47) { j += 1 }
                    seguir(ate: j + 2)
                case 47 where l == .js:
                    if i >= semRegex, podeRegex() {
                        var j = i + 1, classe = false, achou = false
                        while j < n, b[j] != 10 {
                            if b[j] == 92 { j += 2; continue }
                            if b[j] == 91 { classe = true } else if b[j] == 93 { classe = false } else if b[j] == 47, !classe { achou = true; break }
                            j += 1
                        }
                        if achou {
                            guardar(.regex, i + 1, j); i = j + 1
                            while i < n, letra(b[i]) { i += 1 }
                            continue
                        }
                        semRegex = fimDaLinha(i)
                    }
                    sinal(c)
                case 34 where l == .cs, 64 where l == .cs && (em(i + 1) == 34 || em(i + 1) == 36): csharp()
                case 34, 39: if l == .py { python(cru: false, molde: false) } else { aspas(c, de: i + 1, cru: false, molde: false) }
                case 96 where l == .js:
                    if moldes < 3, let f = fechaMolde(i + 1) { guardar(.molde, i + 1, f); seguir(ate: f + 1) } else { moldes += 1; i += 1 }
                case 40, 91, 123: abertos.append(p.count); sinal(c)
                case 41, 93, 125: sinal(c); fecharUltimo()
                case 61 where em(i + 1) == 61: sinal(2, em(i + 2) == 61 ? 3 : 2)
                case 61 where em(i + 1) == 62: sinal(1, 2)
                case 33 where em(i + 1) == 61: sinal(3, em(i + 2) == 61 ? 3 : 2)
                // "url!.pathname": aqui o "!" só acalma o TypeScript.
                case 33 where l != .py && p.last.map { Int($0.ate) == i && ($0.tipo == .nome || $0.sinal == 41 || $0.sinal == 93) } == true: i += 1
                case 124 where em(i + 1) == 124: sinal(4, 2)
                case 38 where em(i + 1) == 38: sinal(5, 2)
                case 63 where em(i + 1) == 63: sinal(6, 2)
                case 63 where em(i + 1) == 46 && !digito(em(i + 2)): if em(i + 2) == 40 || em(i + 2) == 91 { i += 2 } else { sinal(46, 2) }
                case 46 where em(i + 1) == 46 && em(i + 2) == 46: sinal(7, 3)
                default: sinal(c)
                }
            }
            for x in abertos { p[x].par = Int32(p.count) }

            func fecharUltimo() {
                let k = p.count - 1, c = p[k].sinal, abre: UInt8 = c == 41 ? 40 : c - 2
                guard let t = abertos.suffix(8).lastIndex(where: { p[$0].sinal == abre }) else { return }
                // O que ficou aberto no meio termina aqui.
                for x in abertos[(t + 1)...] { p[x].par = Int32(k) }
                p[k].par = Int32(abertos[t]); p[abertos[t]].par = Int32(k); abertos.removeSubrange(t...)
            }
            func podeRegex() -> Bool {
                guard let u = p.last else { return true }
                switch u.tipo {
                case .nome: return antesDeRegex.contains(String(decoding: b[Int(u.de)..<Int(u.ate)], as: UTF8.self))
                // "</div>" é uma marca do JSX.
                case .sinal: return ![41, 93, 125, 60].contains(u.sinal)
                default: return false
                }
            }
            func python(cru: Bool, molde: Bool) {
                let q = b[i]
                guard em(i + 1) == q, em(i + 2) == q else { return aspas(q, de: i + 1, cru: cru, molde: molde) }
                let de = i + 3, f = fecha(q, vezes: 3, de, escapa: true); guardar(molde ? .molde : .texto, de, f, cru ? 1 : 0); seguir(ate: f + 3)
            }
            func csharp() {
                var j = i, buracos = false, dobra = false
                while em(j) == 36 || em(j) == 64 { if b[j] == 36 { buracos = true } else { dobra = true }; j += 1 }
                guard em(j) == 34 else { i = j; return }
                var q = 0; while em(j + q) == 34 { q += 1 }
                if q >= 3 { let f = fecha(34, vezes: q, j + q, escapa: false); guardar(buracos ? .molde : .texto, j + q, f, 1); seguir(ate: f + q) }
                else if buracos {
                    // O de várias linhas é procurado até o fim do arquivo: depois de alguns que não fecham, para.
                    if !dobra || semFim < 8, let f = fechaBuracos(j + 1, dobra: dobra) { guardar(.molde, j + 1, f, dobra ? 1 : 0); seguir(ate: f + 1) } else { if dobra { semFim += 1 }; i = j + 1 }
                }
                else if dobra {
                    var f = j + 1; while f < n, !(b[f] == 34 && em(f + 1) != 34) { f += b[f] == 34 ? 2 : 1 }
                    guardar(.texto, j + 1, f, 1); seguir(ate: f + 1)
                } else { aspas(34, de: j + 1, cru: false, molde: false) }
            }
        }
        return p
    }
}

// MARK: o que é comum

/// Um arquivo já separado e o que ele declara. Cada linguagem sabe achar o valor de um nome.
class LeitorRotas {
    let c: Codigo
    unowned let m: MapaRotas
    /// Um nome pode valer outros, que valem outros: o total de cada consulta tem limite.
    private var passos = 0
    init(_ c: Codigo, _ m: MapaRotas) { self.c = c; self.m = m }

    /// Os textos que `nome`, escrito em `k`, pode valer. Nulo se não dá para saber.
    func valor(_ nome: String, _ k: Int, _ fundo: Int) -> [String]? { nil }

    /// Os textos de uma expressão: "/x", `${BASE}/x`, BASE + "/x", ["/a", "/b"]. Nulo quando nada nela é conhecido.
    func textos(_ r: Range<Int>, _ fundo: Int = 0) -> [String]? {
        passos = fundo == 0 ? 0 : passos + 1
        guard fundo < 8, passos < 300, !r.isEmpty, r.upperBound <= c.n else { return nil }
        let k = r.lowerBound
        if c.abre(k), !c.s(k, "{"), c.par(k) + 1 == r.upperBound {
            let l = c.argumentos(k).compactMap { textos($0, fundo + 1) }.flatMap { $0 }
            return l.isEmpty ? nil : Array(l.prefix(50))
        }
        if c.tipo(k) == .regex { return CaminhoRegex.ler(c.cru(k)) }
        let nada = [String(Codigo.buraco)]
        var feitos = [""]
        for parte in c.partes(r, por: "+") {
            let i = parte.lowerBound
            // "X as const": o tipo não muda o texto.
            let so = parte.count == 1 || c.e(i + 1, "as") || c.e(i + 1, "satisfies")
            let v: [String]
            switch c.tipo(i) {
            case .texto where so: v = c.texto(i).map { [$0] } ?? nada
            case .molde where so: v = c.molde(i) { self.valor($0, i, fundo + 1) }
            case .nome: v = valor(so ? c.cru(i) : parte.map { c.s($0, ".") ? "." : c.nome($0) ?? "?" }.joined(), i, fundo + 1) ?? nada
            default: v = nada
            }
            feitos = Codigo.somar(feitos, v); if feitos.count > 50 { return nil }
        }
        return feitos.allSatisfy { $0.allSatisfy { $0 == Codigo.buraco } } && feitos != [""] ? nil : feitos
    }
    /// O texto como caminho: o que não deu para saber vira "…" no começo e "*" no meio.
    static func caminho(_ t: String) -> String {
        let r = t.replacing(String(Codigo.buraco), with: "*")
        return t.first == Codigo.buraco ? "…" + r.dropFirst() : r
    }
}

// MARK: JavaScript e TypeScript

/// Um arquivo de JavaScript: o que ele declara, importa e exporta, as rotas de Express, Fastify, Hono e Koa e as de um servidor feito à mão.
final class LeitorJS: LeitorRotas {
    enum Origem {
        /// Onde começa a expressão que dá o valor.
        case valor(Int)
        /// `{ pathname } = …` e `[caminho] = …`
        case campo(String, Int), primeiro(Int)
        /// A função, a posição e, em `({ app }) =>`, o campo.
        case parametro(Int, Int, String?)
        /// Os parênteses de uma `function`.
        case funcao(Int)
        case importado(String, String)
        /// `for (const x of …)`; com `chaves`, `for (const [x] of Object.entries(…))`.
        case laco(Int, chaves: Bool)
    }
    /// Vale de `de` até `ate`. `desde` é o começo do bloco: uma função pode usar o que é declarado depois dela.
    struct Nome { let origem: Origem, de: Int, ate: Int, desde: Int }
    struct Funcao { let nomes: [(nome: String?, tipo: String?)], corpo: Range<Int>, bloco: Bool }

    private var nomes: [String: [Nome]] = [:], funcoes: [Funcao] = [], funcaoEm: [Int: Int] = [:]
    private var saidas: [String: Int] = [:], repassadas: [String: (String, String)] = [:], estrelas: [String] = []
    /// Onde começa e termina o valor de cada `const nome = …`, em ordem.
    private var valores: [(de: Int, ate: Int, nome: String)] = []
    private var vistos: [Int: Int] = [:], parametros: [Int: Int] = [:]
    private lazy var usaExpress = nomesDeModulos.contains { ["express", "koa", "fastify"].contains($0) || $0.hasPrefix("hono") }
    private var nomesDeModulos: Set<String> = []

    override init(_ c: Codigo, _ m: MapaRotas) { super.init(c, m); declarar() }

    private static let controles: Set<String> = ["if", "for", "while", "switch", "catch", "with", "return", "case", "await", "typeof"]
    private static let enfeites: Set<String> = ["public", "private", "protected", "readonly", "override", "static"]

    // MARK: declarações

    private func registrar(_ nome: String, _ o: Origem, _ de: Int, _ ate: Int, desde: Int? = nil) { nomes[nome, default: []].append(Nome(origem: o, de: de, ate: ate, desde: desde ?? de)) }

    private func declarar() {
        var blocos = [0..<c.n], classe = false, classes: Set<Int> = [], k = 0
        while k < c.n, !m.cheio {
            while blocos.count > 1, blocos.last!.upperBound <= k { blocos.removeLast() }
            let bloco = blocos.last!
            if c.s(k, "{") { if classe { classes.insert(k); classe = false }; blocos.append(k..<max(k, c.par(k))) }
            else if c.s(k, "(") { declararFuncao(k, bloco) }
            else if c.s(k, Codigo.seta), let x = c.nome(k - 1) { funcaoCurta(k, x) }
            else if c.tipo(k) == .nome, !c.s(k - 1, ".") {
                switch c.cru(k) {
                case "const", "let", "var": declaracao(k + 1, bloco)
                case "class": classe = true
                case "import": importar(k)
                case "export": exportar(k)
                case "module" where c.s(k + 1, ".") && c.e(k + 2, "exports"): exportarAntigo(k + 3)
                case "exports" where c.s(k + 1, "."): exportarAntigo(k + 1)
                case "this" where c.s(k + 1, ".") && c.s(k + 3, "="): if let x = c.nome(k + 2) { registrar("this." + x, .valor(k + 4), 0, c.n) }
                // Campo de uma classe: "router = Router()".
                case let x where classes.contains(bloco.lowerBound) && !c.s(k - 1, ","):
                    var j = k + 1; if c.s(j, ":") { while j < min(k + 20, c.n), !c.s(j, "="), !c.s(j, ";") { j += 1 } }
                    if c.s(j, "=") { registrar("this." + x, .valor(j + 1), 0, c.n) }
                default: break
                }
            }
            k += 1
        }
    }
    private func declaracao(_ de: Int, _ bloco: Range<Int>) {
        var j = de, vezes = 0
        while j < c.n, vezes < 200 {
            vezes += 1
            let alvo = j
            guard c.tipo(j) == .nome || c.s(j, "{") || c.s(j, "[") else { return }
            j = c.pular(j)
            if c.s(j, ":") { var passos = 0; while j < c.n, passos < 60, !c.s(j, "="), !c.s(j, ";"), !c.fecha(j) { j = c.pular(j); passos += 1 } }
            if c.e(j, "of") {
                // Vale dentro do laço: outro com o mesmo nome pode vir depois.
                let volta = c.s(de - 2, "(") ? c.par(de - 2) : bloco.upperBound, ate = min(bloco.upperBound, c.instrucao(volta + 1).upperBound)
                let pares = c.e(j + 1, "Object") && (c.e(j + 3, "entries") || c.e(j + 3, "keys")), valor = pares ? j + 5 : j + 1
                if let x = c.nome(alvo), !(pares && c.e(j + 3, "entries")) { registrar(x, .laco(valor, chaves: pares), alvo, ate) }
                else if c.s(alvo, "["), let x = c.nome(alvo + 1), pares { registrar(x, .laco(valor, chaves: true), alvo, ate) }
                return
            }
            guard c.s(j, "=") else { if c.s(j, ",") { j += 1; continue }; return }
            let v = j + 1, ate = c.fimDaExpressao(v)
            if let x = c.nome(alvo) { registrar(x, .valor(v), alvo, bloco.upperBound, desde: bloco.lowerBound); valores.append((v, ate, x)) }
            else if c.s(alvo, "[") { if let x = c.nome(alvo + 1) { registrar(x, .primeiro(v), alvo, bloco.upperBound) } }
            else { for (campo, x) in campos(alvo) { registrar(x, .campo(campo, v), alvo, bloco.upperBound, desde: bloco.lowerBound) } }
            guard c.s(ate, ",") else { return }
            j = ate + 1
        }
    }
    /// Os nomes de `{ a, b: c, d = 1 }`: o campo e como ele passa a se chamar.
    private func campos(_ k: Int) -> [(String, String)] {
        c.argumentos(k).compactMap { r in c.nome(r.lowerBound).map { a in (a, c.s(r.lowerBound + 1, ":") || c.e(r.lowerBound + 1, "as") ? c.nome(r.lowerBound + 2) ?? a : a) } }
    }
    /// `k` abre os parênteses. É uma função se depois deles vem "=>" ou, sem ser um `if`, "{".
    private func declararFuncao(_ k: Int, _ em: Range<Int>) {
        let f = c.par(k); guard f < c.n else { return }
        let antes = c.nome(k - 1); if let antes, Self.controles.contains(antes), !c.s(k - 2, "."), !c.s(f + 1, Codigo.seta) { return }
        var j = f + 1
        if c.s(j, ":") { // o tipo que ela devolve
            j = c.pular(j + 1); var passos = 0
            while j < c.n, passos < 40, !c.s(j, Codigo.seta), !c.s(j, "{"), !c.s(j, ";"), !c.fecha(j) { j = c.pular(j); passos += 1 }
        }
        let corpo: Range<Int>, bloco: Bool
        if c.s(j, Codigo.seta) { bloco = c.s(j + 1, "{"); corpo = c.instrucao(j + 1) }
        else if c.s(j, "{"), antes != nil || c.s(k - 1, "*") { bloco = true; corpo = c.instrucao(j) }
        else { return }
        let i = funcoes.count; var l: [(nome: String?, tipo: String?)] = []
        for (n, r) in c.argumentos(k).enumerated() {
            var a = r.lowerBound
            while let x = c.nome(a), Self.enfeites.contains(x), c.nome(a + 1) != nil { a += 1 }
            let deClasse = a > r.lowerBound
            if c.s(a, "{") { for (campo, x) in campos(a) { registrar(x, .parametro(i, n, campo), k, corpo.upperBound) }; l.append((nil, nil)); continue }
            var tipo: String?
            if let t = [a + 1, a + 2].first(where: { c.s($0, ":") }), t < r.upperBound { var x = t + 1; while c.s(x + 1, "."), c.nome(x + 2) != nil { x += 2 }; tipo = c.nome(x) }
            if let x = c.nome(a) { registrar(x, .parametro(i, n, nil), k, corpo.upperBound); if deClasse { registrar("this." + x, .parametro(i, n, nil), 0, c.n) } }
            l.append((c.nome(a), tipo))
        }
        funcoes.append(Funcao(nomes: l, corpo: corpo, bloco: bloco)); funcaoEm[k] = i
        // "function nome(": vale também antes da linha em que aparece.
        if let antes, c.e(k - 2, "function") || c.s(k - 2, "*") { registrar(antes, .funcao(k), k - 1, em.upperBound, desde: em.lowerBound) }
    }
    private func funcaoCurta(_ k: Int, _ x: String) {
        guard funcaoEm[k - 1] == nil, !c.s(k - 2, ":") else { return }
        let bloco = c.s(k + 1, "{"), corpo = c.instrucao(k + 1)
        registrar(x, .parametro(funcoes.count, 0, nil), k - 1, corpo.upperBound)
        funcaoEm[k - 1] = funcoes.count; funcoes.append(Funcao(nomes: [(x, nil)], corpo: corpo, bloco: bloco))
    }

    private func importar(_ k: Int) {
        var j = k + 1; if c.e(j, "type"), !c.e(j + 1, "from") { j += 1 }
        var de = j; while de < min(k + 6, c.n), !c.e(de, "from") { de = c.pular(de) }
        guard c.e(de, "from"), let modulo = c.texto(de + 1) else { return }
        nomesDeModulos.insert(modulo)
        while j < de {
            if c.s(j, "{") { for (a, x) in campos(j) { registrar(x, .importado(modulo, a), 0, c.n) } }
            else if c.s(j, "*") { if let x = c.nome(j + 2) { registrar(x, .importado(modulo, "*"), 0, c.n) }; j += 2 }
            else if let x = c.nome(j) { registrar(x, .importado(modulo, "default"), 0, c.n) }
            j = c.pular(j)
        }
    }
    private func exportar(_ k: Int) {
        var j = k + 1
        if c.e(j, "default") { saidas["default"] = j + 1; objeto(j + 1); return }
        if c.s(j, "*") {
            let apelido = c.e(j + 1, "as") ? c.nome(j + 2) : nil; if apelido != nil { j += 2 }
            if c.e(j + 1, "from"), let modulo = c.texto(j + 2) { if let apelido { repassadas[apelido] = (modulo, "*") } else { estrelas.append(modulo) } }
            return
        }
        if c.s(j, "{") {
            let f = c.par(j), modulo = c.e(f + 1, "from") ? c.texto(f + 2) : nil
            for r in c.argumentos(j) { if let a = c.nome(r.lowerBound) { let x = c.e(r.lowerBound + 1, "as") ? c.nome(r.lowerBound + 2) ?? a : a; if let modulo { repassadas[x] = (modulo, a) } else { saidas[x] = r.lowerBound } } }
            return
        }
        while let x = c.nome(j), ["async", "declare", "abstract"].contains(x) { j += 1 }
        if c.e(j, "function") { if let x = c.nome(j + 1) ?? c.nome(j + 2) { saidas[x] = j } }
        else if c.e(j, "const") || c.e(j, "let") || c.e(j, "var") {
            if let x = c.nome(j + 1) { saidas[x] = j + 1 } else if c.s(j + 1, "{") { for (_, x) in campos(j + 1) { saidas[x] = j + 1 } }
        }
    }
    /// `module.exports = …`, `module.exports.x = …` e `exports.x = …`, a partir do que vem depois de `exports`.
    private func exportarAntigo(_ k: Int) {
        if c.s(k, "=") { saidas["default"] = k + 1; objeto(k + 1) } else if c.s(k, "."), let x = c.nome(k + 1), c.s(k + 2, "=") { saidas[x] = k + 3 }
    }
    private func objeto(_ k: Int) {
        guard c.s(k, "{") else { return }
        for r in c.argumentos(k) { if let x = c.nome(r.lowerBound), saidas[x] == nil { saidas[x] = c.s(r.lowerBound + 1, ":") ? r.lowerBound + 2 : r.lowerBound } }
    }

    // MARK: nomes

    /// A declaração de `nome` que vale em `k`: a mais de dentro.
    private func achar(_ nome: String, _ k: Int) -> Nome? {
        guard let l = nomes[nome] else { return nil }
        var a = 0, f = l.count
        while a < f { let x = (a + f) / 2; if l[x].de <= k { a = x + 1 } else { f = x } }
        return l[max(0, a - 200)..<a].last { $0.ate > k } ?? l.prefix(200).first { $0.desde <= k && $0.ate > k }
    }
    private func saida(_ nome: String, _ fundo: Int) -> (LeitorJS, Int)? { var vistas: Set<String> = []; return saida(nome, fundo, &vistas) }
    /// Cada arquivo é olhado uma vez por nome: com `export *` em círculo, os caminhos se multiplicariam sem fim.
    private func saida(_ nome: String, _ fundo: Int, _ vistas: inout Set<String>) -> (LeitorJS, Int)? {
        guard fundo < 16, !m.cheio, vistas.insert(c.lugar + "\n" + nome).inserted else { return nil }
        if let k = saidas[nome] { return (self, k) }
        if let (modulo, x) = repassadas[nome] { return m.js(modulo, de: c.lugar)?.saida(x, fundo + 1, &vistas) }
        for e in estrelas.prefix(20) { if let r = m.js(e, de: c.lugar)?.saida(nome, fundo + 1, &vistas) { return r } }
        return nil
    }
    /// Onde está escrito o valor da expressão em `v`, seguindo nomes e arquivos importados. A chamada de uma função fica como está.
    private func definicao(_ v: Int, _ fundo: Int = 0, chamada: Bool = false) -> (LeitorJS, Int)? {
        guard fundo < 16, let nome = c.nome(v) else { return v < c.n ? (self, v) : nil }
        if !chamada, nome != "require" { var f = v + 1; while c.s(f, "."), c.nome(f + 1) != nil { f += 2 }; if c.s(c.semTipos(f), "(") { return (self, v) } }
        if nome == "require", c.s(v + 1, "("), let modulo = c.texto(v + 2) {
            let f = c.par(v + 1), membro = c.s(f + 1, ".") ? c.nome(f + 2) : nil
            if c.s(f + (membro == nil ? 1 : 3), "(") { return (self, v) }
            return m.js(modulo, de: c.lugar)?.saida(membro ?? "default", fundo + 1).flatMap { $0.0.definicao($0.1, fundo + 1) } ?? (self, v)
        }
        let daClasse = nome == "this", membro = c.s(v + 1, ".") ? c.nome(v + 2) : nil
        guard let d = achar(daClasse ? "this." + (membro ?? "") : nome, v) else { return (self, v) }
        return seguir(d, daClasse ? nil : membro, v, fundo)
    }
    private func seguir(_ d: Nome, _ membro: String?, _ v: Int, _ fundo: Int) -> (LeitorJS, Int)? {
        func fora(_ modulo: String, _ x: String) -> (LeitorJS, Int)? { m.js(modulo, de: c.lugar)?.saida(x, fundo + 1).flatMap { $0.0.definicao($0.1, fundo + 1) } }
        switch d.origem {
        case .valor(let i) where i != v:
            guard let membro else { return definicao(i, fundo + 1) }
            if c.e(i, "require"), let modulo = c.texto(i + 2) { return fora(modulo, membro) }
            return definicao(i, fundo + 1).flatMap { $0.0.campo(membro, $0.1, fundo + 1) }
        case .importado(let modulo, let x):
            if x == "*" { return membro.flatMap { fora(modulo, $0) } }
            // Um pacote de fora do projeto fica com o próprio nome.
            return (membro == nil ? fora(modulo, x) : fora(modulo, x).flatMap { $0.0.campo(membro!, $0.1, fundo + 1) } ?? fora(modulo, membro!)) ?? (self, v)
        case .campo(let x, let i):
            if c.e(i, "require"), let modulo = c.texto(i + 2) { return fora(modulo, x) }
            return (self, v)
        case .funcao(let k): return (self, k)
        default: return (self, v)
        }
    }
    /// O campo de um objeto escrito em `k`.
    private func campo(_ nome: String, _ k: Int, _ fundo: Int) -> (LeitorJS, Int)? {
        guard c.s(k, "{") else { return nil }
        return c.argumentos(k).first { c.e($0.lowerBound, nome: nome) }.flatMap { definicao(c.s($0.lowerBound + 1, ":") ? $0.lowerBound + 2 : $0.lowerBound, fundo) }
    }
    /// A função que a expressão em `v` cria ou nomeia.
    private func funcao(_ v: Int, _ fundo: Int = 0) -> (LeitorJS, Funcao, Int)? {
        guard fundo < 8, let (o, t0) = definicao(v, 0, chamada: true) else { return nil }
        var t = t0
        while o.c.e(t, "async") || o.c.e(t, "function") || o.c.s(t, "*") { t += 1 }
        if o.funcaoEm[t] == nil, o.c.s(t + 1, "("), o.funcaoEm[t + 1] != nil { t += 1 }
        if let i = o.funcaoEm[t] { return (o, o.funcoes[i], i) }
        // Um plugin do Fastify vem embrulhado: fp(async (app) => …).
        if let x = o.c.nome(t), ["fp", "fastifyPlugin", "plugin"].contains(x), o.c.s(t + 1, "("), let a = o.c.argumentos(t + 1).first { return o.funcao(a.lowerBound, fundo + 1) }
        return nil
    }

    private var lidos: [Int: [String]?] = [:]
    /// Lidos uma vez só. Enquanto lê, vale nulo: um nome que depende dele mesmo para aqui.
    private func textosEm(_ t: Int, _ fundo: Int) -> [String]? {
        if let r = lidos[t] { return r }
        lidos[t] = .some(nil)
        let r = textos(c.faixa(t, c.fimDaExpressao(t)), fundo); lidos[t] = .some(r); m.pesar(r?.reduce(0) { $0 + $1.utf8.count + 32 } ?? 16); return r
    }
    override func valor(_ nome: String, _ k: Int, _ fundo: Int) -> [String]? {
        guard fundo < 8 else { return nil }
        let partes = nome.split(separator: ".").map(String.init); guard let base = partes.first, let d = achar(base == "this" ? nome : base, k) else { return nil }
        if case .laco(let i, let chaves) = d.origem {
            guard let (o, t) = definicao(i) else { return nil }
            guard chaves else { return o.textosEm(t, fundo + 1) }
            let l = o.c.s(t, "{") ? o.c.argumentos(t).compactMap { o.c.s($0.lowerBound + 1, ":") ? o.c.texto($0.lowerBound) : nil } : []
            return l.isEmpty ? nil : l
        }
        guard let (o, t) = seguir(d, partes.count == 2 && base != "this" ? partes[1] : nil, k, 0), !(o === self && t == k) else { return nil }
        guard [.texto, .molde, .nome, .regex].contains(o.c.tipo(t)) || o.c.s(t, "[") else { return nil }
        return o.textosEm(t, fundo + 1)
    }

    // MARK: roteadores

    private static let dosApps: Set<String> = ["express", "fastify", "Fastify"], dosRoteadores: Set<String> = ["Router", "KoaRouter"], novosApps: Set<String> = ["Hono", "OpenAPIHono", "Koa", "Application"]
    private static let nomesProvaveis: Set<String> = ["app", "router", "rotas", "routes", "route", "server", "servidor", "fastify", "instance"]
    private static let tiposProvaveis: Set<String> = ["Express", "Application", "Router", "IRouter", "FastifyInstance", "Hono", "Koa"]

    /// O roteador que a expressão em `v` cria, nomeia ou recebe de uma função.
    private func roteador(_ v0: Int, _ fundo: Int = 0) -> Int? {
        var v = v0
        while c.e(v, "await") || c.e(v, "new") || c.s(v, "(") && funcaoEm[v] == nil { v += 1 }
        guard fundo < 16, let nome = c.nome(v) else { return nil }
        if let r = vistos[v] { return r < 0 ? nil : r }
        vistos[v] = -1
        let r = criar(v, nome, fundo) ?? conhecido(v, nome, fundo)
        if let r { vistos[v] = r }
        return r
    }
    /// `express()`, `express.Router()`, `new Hono()`, `require("fastify")()`…
    private func criar(_ v: Int, _ nome: String, _ fundo: Int) -> Int? {
        var fim = v + 1, ultimo = nome, modulo = ""
        if nome == "require", c.s(fim, "("), let x = c.texto(v + 2) { modulo = x; fim = c.par(fim) + 1; ultimo = "default" }
        else if case .importado(let x, let nela)? = achar(nome, v)?.origem { modulo = x; if nela == "default" { ultimo = nela } }
        else if case .valor(let i)? = achar(nome, v)?.origem, c.e(i, "require"), let x = c.texto(i + 2) { modulo = x; ultimo = "default" }
        if c.s(fim, "."), let x = c.nome(fim + 1) { ultimo = x; fim += 2 }
        fim = c.semTipos(fim)
        guard c.s(fim, "("), !modulo.hasPrefix(".") else { return nil }
        let inteiro = ultimo == nome || ultimo == "default"
        let app = inteiro && (Self.dosApps.contains(nome) || ultimo == "default" && ["express", "fastify"].contains(modulo)) || Self.novosApps.contains(ultimo == "default" ? nome : ultimo)
        guard app || Self.dosRoteadores.contains(ultimo == "default" ? nome : ultimo) || inteiro && modulo.hasSuffix("router") && !modulo.contains("react") else { return nil }
        // Koa: new Router({ prefix: "/x" }).
        let no = m.novo(raiz: app, proprio: c.argumentos(fim).first.flatMap { opcao("prefix", $0.lowerBound) } ?? "")
        vistos[v] = no
        return corrente(no, c.par(fim) + 1, fundo)
    }
    private func conhecido(_ v: Int, _ nome: String, _ fundo: Int) -> Int? {
        // Os nomes ligados por ponto até a chamada, se houver.
        var fim = v + 1, base = v
        if nome == "require", c.s(fim, "(") { fim = c.par(fim) + 1 }
        while c.s(fim, "."), c.nome(fim + 1) != nil { base = fim; fim += 2 }
        fim = c.semTipos(fim)
        if c.s(fim, "(") {
            if base > v, c.e(base + 1, "basePath"), let pai = doNome(v, fundo), let p = c.argumentos(fim).first.flatMap({ textos($0) })?.first {
                let no = m.novo(); m.ligar(no, em: pai, Self.caminho(p)); vistos[v] = no; return corrente(no, c.par(fim) + 1, fundo)
            }
            // Koa: app.use(rotas.routes()).
            if base > v, let x = c.nome(base + 1), ["routes", "middleware", "withTypeProvider"].contains(x), let no = doNome(v, fundo) { return no }
            return nome == "require" && base == v ? m.js(c.texto(v + 2) ?? "", de: c.lugar)?.saida("default", 0).flatMap { $0.0.funcao($0.1) }.flatMap { $0.0.resultado($0.1, fundo + 1) } : funcao(v).flatMap { $0.0.resultado($0.1, fundo + 1) }
        }
        return doNome(v, fundo, inteiro: true)
    }
    /// O roteador de um nome, sem olhar o que vem depois dele.
    private func doNome(_ v: Int, _ fundo: Int, inteiro: Bool = false) -> Int? {
        guard let nome = c.nome(v) else { return nil }
        let daClasse = nome == "this" && c.s(v + 1, ".")
        if nome != "require", !daClasse, !inteiro || !c.s(v + 1, ".") {
            guard let d = achar(nome, v) else { return nil }
            if case .parametro(let f, let i, _) = d.origem { return parametro(f, i, nome) }
            guard let (o, t) = seguir(d, nil, v, fundo) else { return nil }
            return o === self && t == v ? nil : o.roteador(t, fundo + 1)
        }
        if daClasse {
            guard let x = c.nome(v + 2), let d = achar("this." + x, v) else { return nil }
            if case .parametro(let f, let i, _) = d.origem { return parametro(f, i, x) }
            // this.app = app.
            return seguir(d, nil, v, fundo).flatMap { $0.0 === self && $0.1 == v ? nil : $0.0.roteador($0.1, fundo + 1) }
        }
        return definicao(v, fundo).flatMap { $0.0 === self && $0.1 == v ? nil : $0.0.roteador($0.1, fundo + 1) }
    }
    private func parametro(_ f: Int, _ i: Int, _ nome: String?) -> Int {
        if let r = parametros[f * 100 + i] { return r }
        let p: (nome: String?, tipo: String?) = i < funcoes[f].nomes.count ? funcoes[f].nomes[i] : (nil, nil)
        let no = m.novo(provavel: (nome ?? p.nome).map(Self.nomesProvaveis.contains) == true || p.tipo.map(Self.tiposProvaveis.contains) == true)
        parametros[f * 100 + i] = no; return no
    }
    /// O roteador que a função devolve.
    private func resultado(_ f: Funcao, _ fundo: Int) -> Int? {
        guard f.bloco else { return roteador(f.corpo.lowerBound, fundo) }
        var k = f.corpo.lowerBound, volta: Int?, passos = 0
        while k < f.corpo.upperBound, passos < 5000 { if c.e(k, "return") { volta = k + 1 }; k = c.pular(k); passos += 1 }
        return volta.flatMap { roteador($0, fundo) }
    }
    /// O texto de um campo num objeto: { prefix: "/v1" }.
    private func opcao(_ nome: StaticString, _ k: Int) -> String? {
        guard c.s(k, "{") else { return nil }
        return c.argumentos(k).first { c.e($0.lowerBound, nome) && c.s($0.lowerBound + 1, ":") }.flatMap { textos($0.lowerBound + 2..<$0.upperBound)?.first }.map(Self.caminho)
    }

    // MARK: rotas de Express, Fastify, Hono e Koa

    /// Vazio quando aceita qualquer método.
    private static let verbos = ["get": "GET", "post": "POST", "put": "PUT", "patch": "PATCH", "delete": "DELETE", "del": "DELETE", "all": ""]
    private static let deRoteador: Set<String> = ["use", "route", "register", "basePath", "get", "post", "put", "patch", "delete", "del", "all"]

    func lerRotas() {
        for k in 0..<c.n where !m.cheio {
            if c.s(k, "(") { if !c.s(k + 1, ")") { passar(k) }; continue }
            guard c.tipo(k) == .nome, !c.s(k - 1, ".") else { continue }
            let nome = c.cru(k), ponto = nome == "this" ? k + 3 : k + 1
            if Self.dosApps.contains(nome) || Self.novosApps.contains(nome) || nome == "Router" || nome == "require" && c.texto(k + 2)?.hasPrefix(".") == false { _ = roteador(k) }
            if c.s(ponto, "."), let x = c.nome(ponto + 1), Self.deRoteador.contains(x), c.s(c.semTipos(ponto + 2), "("), let no = doNome(k, 0) { corrente(no, ponto) }
        }
    }
    /// Uma fila de chamadas sobre o mesmo roteador, a partir do ponto: `.get("/a", x).post("/b", y)`, `.route("/x").get(a).put(b)`.
    @discardableResult private func corrente(_ no0: Int, _ ponto: Int, _ fundo: Int = 0) -> Int {
        var no = no0, k = ponto, daRota: [String]?
        while c.s(k, "."), let x = c.nome(k + 1), !m.cheio {
            let a = c.semTipos(k + 2); guard c.s(a, "(") else { return no }
            let args = c.argumentos(a), linha = c.linha(k + 1)
            if let metodo = Self.verbos[x] {
                // "app.get('título')" lê um ajuste: sem caminho e sem quem responda, não é rota.
                let ps = daRota ?? (args.count > 1 ? caminhos(args[0]) : [])
                if daRota == nil || !args.isEmpty { for p in ps { m.guardar(no, metodo, p, c.lugar, linha) } }
            } else if x == "use" { encaixar(args, em: no, fundo) }
            else if x == "route" {
                if let r = args.first, c.s(r.lowerBound, "{") { objetoRota(r.lowerBound, no, linha) }
                else if args.count > 1, let filho = roteador(args[1].lowerBound, fundo + 1) { for p in caminhos(args[0]) { m.ligar(filho, em: no, p) } }
                else if args.count == 1 { daRota = caminhos(args[0]) }
            } else if x == "register", let r = args.first {
                if let (o, _, i) = funcao(r.lowerBound) { m.ligar(o.parametro(i, 0, nil), em: no, args.count > 1 ? opcao("prefix", args[1].lowerBound) ?? "" : "") }
            } else if x == "basePath", let p = args.first.flatMap({ caminhos($0) })?.first { let filho = m.novo(); m.ligar(filho, em: no, p); no = filho }
            k = c.par(a) + 1
        }
        return no
    }
    /// Os caminhos de um argumento. Vazio se ele não parece um caminho.
    private func caminhos(_ r: Range<Int>) -> [String] {
        // ":id(\\d+)": o que o pedaço aceita fica de fora.
        (textos(r) ?? []).map { Self.caminho($0).replacing(/(:\w+)\([^()]*\)/) { $0.1 } }.filter { $0.hasPrefix("/") || $0.hasPrefix("…") || $0 == "*" || $0.isEmpty }
    }
    private func encaixar(_ args: [Range<Int>], em no: Int, _ fundo: Int) {
        guard let primeiro = args.first else { return }
        let ps = caminhos(primeiro), comeca = c.tipo(primeiro.lowerBound).map { [.texto, .molde, .regex].contains($0) } == true || c.s(primeiro.lowerBound, "[")
        // Um prefixo que vem de fora, como PREFIXO, não dá para saber; já "autenticar" é só uma conferência.
        let desconhecido = args.count > 1 && !comeca && ps.isEmpty && c.nome(primeiro.lowerBound).map { $0.count > 2 && $0 == $0.uppercased() } == true
        for r in ps.isEmpty && !desconhecido ? args[...] : args.dropFirst() {
            if let filho = roteador(r.lowerBound, fundo + 1) { for p in ps.isEmpty ? [desconhecido ? "…" : ""] : ps { m.ligar(filho, em: no, p == "*" ? "" : p) } }
        }
    }
    /// Fastify: { method: "GET", url: "/x", handler }.
    private func objetoRota(_ k: Int, _ no: Int, _ linha: Int) {
        guard let u = opcao("url", k) ?? opcao("path", k), u.hasPrefix("/") || u.hasPrefix("…") || u.isEmpty else { return }
        let r = c.argumentos(k).first { c.e($0.lowerBound, "method") }
        let l = r.flatMap { textos(c.faixa($0.lowerBound + 2, $0.upperBound)) }?.map { $0.uppercased() } ?? []
        for x in l.isEmpty ? [nil] : l.map(Optional.some) { m.guardar(no, x == "*" ? nil : x, u, c.lugar, linha) }
    }
    /// Uma função que recebe um roteador põe rotas nele: `rotasDeClientes(app)`, `require("./rotas")(app)`.
    private func passar(_ k: Int) {
        guard funcaoEm[k] == nil, c.nome(k - 1) != nil || c.s(k - 1, ")") else { return }
        for (i, r) in c.argumentos(k).enumerated() where r.count == 1 || r.count == 3 && c.e(r.lowerBound, "this") {
            guard c.tipo(r.lowerBound) == .nome, let no = argumento(r.lowerBound) else { continue }
            var v = k - 1
            if c.s(v, ")") { v = c.par(v) - 1; guard c.e(v, "require"), let x = c.texto(v + 2), let (o, t) = m.js(x, de: c.lugar)?.saida("default", 0) else { return }
                if let (d, _, f) = o.funcao(t) { m.ligar(d.parametro(f, i, nil), em: no) }
                continue
            }
            while c.s(v - 1, "."), c.nome(v - 2) != nil { v -= 2 }
            if c.s(v - 1, ".") { return }
            if let (d, _, f) = funcao(v), d !== self || d.funcaoEm[k] != f { m.ligar(d.parametro(f, i, nil), em: no) }
        }
    }
    private func argumento(_ v: Int) -> Int? {
        let nome = c.e(v, "this") ? "this." + (c.nome(v + 2) ?? "") : c.cru(v); guard let d = achar(nome, v) else { return nil }
        if case .parametro(let f, let i, _) = d.origem {
            let p = funcoes[f].nomes[i]
            guard Self.nomesProvaveis.contains(nome.replacing("this.", with: "")) || p.tipo.map(Self.tiposProvaveis.contains) == true || parametros[f * 100 + i] != nil else { return nil }
        }
        return doNome(v, 0)
    }

    // MARK: servidor feito à mão

    private static let pedidos: Set<String> = ["req", "request", "_req", "_request", "requisicao", "pedido"]
    /// O que uma função recebeu: o endereço inteiro (`url`) ou só o caminho, com o que já foi tirado do começo dele.
    private enum Recebido { case endereco, caminho(String) }
    private var recebidos: [Int: Recebido] = [:], prefixosDeValor: [Int: String?] = [:], enderecos: [Int: Bool] = [:]

    /// O nome guarda o pedido que chegou, e não um que o código vai fazer.
    private func ehPedido(_ nome: String, _ k: Int) -> Bool {
        if Self.pedidos.contains(nome) { return true }
        if case .parametro(let f, let i, nil)? = achar(nome, k)?.origem { return ["Request", "IncomingMessage", "NextRequest"].contains(funcoes[f].nomes[i].tipo ?? "") }
        return false
    }
    private func recebePedido(_ f: Funcao) -> Bool { f.nomes.contains { $0.nome.map(Self.pedidos.contains) == true || ["Request", "IncomingMessage"].contains($0.tipo ?? "") } }

    /// Se a expressão em `k` é o caminho do pedido, o que falta no começo dele e onde ela termina.
    private func caminhoDoPedido(_ k: Int, _ fundo: Int = 0) -> (prefixo: String, fim: Int)? {
        guard fundo < 8, let nome = c.nome(k) else { return nil }
        if ehEndereco(k, fundo) { let f = fimDoEndereco(k); return c.s(f, ".") && c.e(f + 1, "pathname") ? ("", f + 2) : nil }
        if let d = achar(nome, k), let p = prefixo(d, nome, fundo) { return (p, k + 1) }
        var antes = nome, fim = k + 1, passos = 0
        while c.s(fim, "."), let x = c.nome(fim + 1), passos < 5 {
            if x == "pathname" { return antes == "url" && passos > 0 ? ("", fim + 2) : nil }
            if x == "url", ehPedido(antes, k), !(c.s(fim + 2, ".") && c.e(fim + 3, "pathname")) { return ("", fim + 2) }
            if x == "path", ehPedido(antes, k), !usaExpress { return ("", fim + 2) }
            antes = x; fim += 2; passos += 1
        }
        return nil
    }
    /// `new URL(req.url)`, `url.parse(req.url)` ou um nome que guarda isso.
    private func ehEndereco(_ k: Int, _ fundo: Int = 0) -> Bool {
        guard fundo < 8, let nome = c.nome(k) else { return false }
        if nome == "new" { return c.e(k + 1, "URL") && c.s(k + 2, "(") && temPedido(k + 2, fundo) }
        if ["parse", "parseUrl", "parseurl"].contains(nome), c.s(k + 1, "(") { return temPedido(k + 1, fundo) }
        if c.s(k + 1, "."), c.e(k + 2, "parse"), c.s(k + 3, "("), nome.lowercased() == "url" { return temPedido(k + 3, fundo) }
        switch achar(nome, k)?.origem {
        case .valor(let i)?:
            guard i != k, c.tipo(i) == .nome, !c.s(k + 1, "(") else { return false }
            if let r = enderecos[i] { return r }
            enderecos[i] = false
            let r = ehEndereco(i, fundo + 1) && !c.s(fimDoEndereco(i), "."); enderecos[i] = r; return r
        case .parametro(let f, let i, nil)?:
            if case .endereco? = recebidos[f * 100 + i] { return true }
            let p = funcoes[f].nomes[i]
            return (p.tipo == "URL" || p.tipo == nil && ["url", "parsedUrl"].contains(nome) && c.s(k + 1, ".") && c.e(k + 2, "pathname")) && recebePedido(funcoes[f])
        default: return false
        }
    }
    private func fimDoEndereco(_ i: Int) -> Int { c.e(i, "new") ? c.par(i + 2) + 1 : c.s(i + 1, "(") ? c.par(i + 1) + 1 : c.s(i + 3, "(") ? c.par(i + 3) + 1 : i + 1 }
    private func temPedido(_ abre: Int, _ fundo: Int) -> Bool {
        guard let r = c.argumentos(abre).first else { return false }
        if c.tipo(r.lowerBound) == .molde { let t = c.curta(r.lowerBound) ? c.cru(r.lowerBound) : ""; return Self.pedidos.contains { t.contains($0 + ".url") } }
        return r.prefix(12).contains { !c.s($0 - 1, ".") && caminhoDoPedido($0, fundo + 1) != nil }
    }
    /// O que foi tirado do começo do caminho, se o nome guarda um caminho.
    private func prefixo(_ d: Nome, _ nome: String, _ fundo: Int) -> String? {
        switch d.origem {
        case .valor(let i):
            if let r = prefixosDeValor[i] { return r }
            prefixosDeValor[i] = .some(nil)
            let r = prefixoDoValor(i, fundo); prefixosDeValor[i] = .some(r); return r
        case .campo("pathname", let i): return ehEndereco(i, fundo + 1) || c.s(i + 1, ".") && c.e(i + 2, "url") ? "" : nil
        case .campo("url", let i): return c.nome(i).map { ehPedido($0, i) } == true && !c.s(i + 1, ".") ? "" : nil
        case .primeiro(let i):
            guard let (p, f) = caminhoDoPedido(i, fundo + 1), c.s(f, "."), c.e(f + 1, "split") else { return nil }
            return c.texto(f + 3) == "?" ? p : nil
        case .parametro(let f, let i, nil):
            if case .caminho(let p)? = recebidos[f * 100 + i] { return p }
            return ["pathname", "caminho", "path"].contains(nome) && recebePedido(funcoes[f]) ? "" : nil
        default: return nil
        }
    }
    private func prefixoDoValor(_ v: Int, _ fundo: Int) -> String? {
        // `${req.method} ${url.pathname}`: o método vem junto, e quem compara separa.
        if c.tipo(v) == .molde { let t = c.curta(v) ? c.cru(v) : ""; return t.contains("method}") && ["pathname}", "path}", "url}"].contains(where: t.contains) && !t.contains("//") ? "" : nil }
        var i = v
        while c.s(i, "(") || c.s(i + 1, "("), !c.e(i, "parse") { if c.s(i, "(") { i += 1; continue }
            guard let x = c.nome(i)?.lowercased(), ["decode", "normal", "limp", "clean", "strip", "trim", "string"].contains(where: x.contains) else { break }
            i += 2
        }
        guard var (p, k) = caminhoDoPedido(i, fundo + 1) else { return nil }
        for _ in 0..<8 {
            guard c.s(k, "."), let x = c.nome(k + 1), c.s(k + 2, "(") else { break }
            let a = c.argumentos(k + 2); k = c.par(k + 2) + 1
            switch x {
            case "toLowerCase", "trim", "normalize": break
            case "split": guard a.first.flatMap({ c.texto($0.lowerBound) }) == "?", c.s(k, "[") else { return nil }; k = c.par(k) + 1
            case "slice", "substring", "substr":
                guard let r = a.first else { return nil }
                if c.tipo(r.lowerBound) == .texto, c.e(r.lowerBound + 2, "length") { p += c.texto(r.lowerBound) ?? "" } else if !(r.count == 1 && c.cru(r.lowerBound) == "0") { p = "…" }
            case "replace":
                // Tirar a barra do fim não muda o começo.
                if let r = a.first, let t = c.tipo(r.lowerBound) == .regex && c.cru(r.lowerBound).hasPrefix("^") ? CaminhoRegex.ler(c.cru(r.lowerBound)).first : c.texto(r.lowerBound), a.count > 1, c.texto(a[1].lowerBound) == "" { p += t.replacing("*", with: "") }
            default: return nil
            }
        }
        // Uma comparação guarda sim ou não, e não o caminho.
        return k >= c.n || c.s(k, ";") || c.s(k, ",") || c.fecha(k) || c.s(k, Codigo.ou) || c.s(k, Codigo.nulo) || c.p[k].linha > c.p[k - 1].linha ? p : nil
    }

    private enum Jeito { case exato, comeco, regex }
    /// Uma comparação do caminho, com onde ela começa e termina.
    private struct Prova { let textos: [String], jeito: Jeito, nega: Bool, de: Int, ate: Int }
    private struct Candidata { let caminhos: [String], metodos: [String], de: Int, corpo: Range<Int>, comeco: Bool, linha: Int }

    private func prova(_ k: Int) -> Prova? {
        guard let (pre, fim) = caminhoDoPedido(k) else { return nil }
        func somar(_ l: [String]?) -> [String] { (l ?? []).map(Self.caminho).map { pre.isEmpty || $0.hasPrefix("…") ? $0 : pre + $0 } }
        let nega = c.s(k - 1, "!")
        if c.s(fim, Codigo.igual) || c.s(fim, Codigo.diferente), [.texto, .molde, .nome].contains(c.tipo(fim + 1)) {
            let ate = fim + 2; guard !c.s(ate, ".") || c.tipo(fim + 1) == .nome else { return nil }
            var f = ate; while c.tipo(fim + 1) == .nome, c.s(f, "."), c.nome(f + 1) != nil { f += 2 }
            return Prova(textos: somar(textos(fim + 1..<f)), jeito: .exato, nega: c.s(fim, Codigo.diferente), de: k, ate: f)
        }
        if c.s(fim, "."), let x = c.nome(fim + 1), c.s(fim + 2, "("), let r = c.argumentos(fim + 2).first {
            let f = c.par(fim + 2) + 1
            if x == "startsWith" {
                // Começo e fim conhecidos: startsWith("/a/") && endsWith("/b").
                var resto = "*"
                if c.s(f, Codigo.e), let (_, g) = caminhoDoPedido(f + 1), c.s(g, "."), let y = c.nome(g + 1), y == "endsWith" || y == "includes", let t = c.texto(g + 3) { resto = "*" + t + (y == "includes" ? "*" : "") }
                return Prova(textos: somar(textos(r)).map { $0 + resto }, jeito: .comeco, nega: nega, de: k, ate: f)
            }
            if x == "match" { return Prova(textos: somar(expressao(r.lowerBound)), jeito: .regex, nega: nega, de: k, ate: f) }
            return nil
        }
        if c.s(k - 1, Codigo.igual), c.tipo(k - 2) == .texto { return Prova(textos: somar(textos(k - 2..<k - 1)), jeito: .exato, nega: false, de: k - 2, ate: fim) }
        // /^\/x$/.test(caminho), ["/a", "/b"].includes(caminho) e LISTA.has(caminho).
        guard c.s(k - 1, "("), c.s(fim, ")"), let x = c.nome(k - 2), c.s(k - 3, ".") else { return nil }
        let quem = c.s(k - 4, "]") ? c.par(k - 4) : k - 4
        if x == "test" || x == "exec" { return Prova(textos: somar(expressao(quem)), jeito: .regex, nega: c.s(quem - 1, "!"), de: quem, ate: fim + 1) }
        if x == "includes" || x == "has" { return Prova(textos: somar(lista(quem)), jeito: .exato, nega: c.s(quem - 1, "!"), de: quem, ate: fim + 1) }
        return nil
    }
    /// O valor do nome em `k`, sem olhar o ponto que vem depois dele.
    private func soNome(_ k: Int) -> (LeitorJS, Int)? { c.nome(k).flatMap { achar($0, k) }.map { seguir($0, nil, k, 0) } ?? (self, k) }
    private func expressao(_ k: Int) -> [String]? {
        guard let (o, t) = soNome(k), o.c.tipo(t) == .regex else { return nil }
        return CaminhoRegex.ler(o.c.cru(t))
    }
    /// ["a", "b"], new Set(["a", "b"]) ou um nome que guarda um deles.
    private func lista(_ k: Int) -> [String]? {
        guard let (o, t0) = soNome(k) else { return nil }
        var t = t0
        if o.c.e(t, "new"), o.c.e(t + 1, "Set") { t = o.c.semTipos(t + 2) + 1 }
        return o.c.s(t, "[") ? o.textos(o.c.faixa(t, o.c.par(t) + 1)) : nil
    }

    /// Passa pelo arquivo uma vez. `pilha` guarda o que está aberto em volta e o método que já foi conferido ali.
    func lerServidor() {
        guard c.p.indices.contains(where: { c.e($0, "pathname") || c.e($0, "url") || c.e($0, "path") }), !ehServiceWorker, !c.lugar.contains(/(^|\/)middleware\.\w+$/) else { return }
        for _ in 0..<2 { ligarPedidos() }
        struct Aberto { let k: Int; var metodos: [String] }
        var pilha: [Aberto] = [], achadas: [Candidata] = [], iv = 0, provas = 0, ses: [Int] = []
        for k in 0..<c.n { if c.e(k, "if"), c.s(k + 1, "(") { ses.append(k + 1) } }
        for k in 0..<c.n {
            while iv < valores.count, valores[iv].de <= k { iv += 1 }
            if c.abre(k) {
                var l = pilha.last?.metodos ?? []
                if c.s(k, "{"), c.s(k - 1, ")") {
                    let a = c.par(k - 1)
                    if c.e(a - 1, "if") { let x = metodos(c.dentro(a)).sim; if !x.isEmpty, c.partes(c.dentro(a), por: Codigo.ou).count == 1 || x.count > 1 { l = x } }
                }
                pilha.append(Aberto(k: k, metodos: l)); continue
            }
            if c.fecha(k) { while let a = pilha.last, c.par(a.k) <= k { pilha.removeLast() }; continue }
            if c.e(k, "case"), let i = pilha.indices.last, c.s(pilha[i].k, "{"), c.s(k + 2, ":") { casoDeMetodo(k, pilha[i].k).map { pilha[i].metodos = $0 } }
            // "if (req.method !== 'POST') return …": dali em diante, só POST.
            if c.e(k, "if"), c.s(k + 1, "("), let i = pilha.indices.last {
                let cond = c.dentro(k + 1), corpo = c.instrucao(cond.upperBound + 1)
                if cond.count < 40, !cond.contains(where: { caminhoDoPedido($0) != nil && !c.s($0 - 1, ".") }) { let x = metodos(cond); if x.sim.isEmpty, !x.nao.isEmpty, tem(corpo, "405") || tem(corpo, "404") { pilha[i].metodos = Self.limpar(x.nao) } }
            }
            guard c.tipo(k) == .nome, !c.s(k - 1, ".") else {
                // Tabela de rotas: { "GET /clientes": listar }.
                if c.tipo(k) == .texto, c.s(k + 1, ":"), pilha.last.map({ c.s($0.k, "{") }) == true, let (x, p) = Self.comMetodo(c.texto(k) ?? "") { achadas.append(Candidata(caminhos: [p], metodos: [x], de: k, corpo: k..<k, comeco: false, linha: c.linha(k))) }
                continue
            }
            if c.e(k, "URLPattern"), c.s(k + 1, "("), let r = c.argumentos(k + 1).first, let p = opcao("pathname", r.lowerBound) { achadas.append(Candidata(caminhos: [p], metodos: [], de: k, corpo: k..<k, comeco: false, linha: c.linha(k))); continue }
            // Depois de "?", a comparação já depende de outra coisa.
            guard let t = prova(k), !t.textos.isEmpty, !c.s(t.de - 1, "?") else {
                if c.s(k - 1, "("), c.e(k - 2, "switch"), let (pre, f) = caminhoDoPedido(k), c.s(f, ")"), c.s(f + 1, "{") { achadas += casos(f + 1, pre, pilha.last?.metodos ?? []) }
                continue
            }
            provas += 1; if provas > 4000 { m.mais = true; break }
            let chave = pilha.last { c.s($0.k, "{") }?.k ?? -1
            // Na condição de um `if`: a dos parênteses mais próximos.
            var dentro: Int?, nega = t.nega
            for a in pilha.reversed().prefix(12) { guard c.s(a.k, "(") else { break }; if c.e(a.k - 1, "if") { dentro = a.k; break }; if c.s(a.k - 1, "!") { nega = true } }
            let doBloco = pilha.last { c.s($0.k, "{") }?.metodos ?? []
            if let dentro { doSe(t, dentro, t.de, nega, doBloco).map { achadas.append($0) } }
            else if nega { continue }
            else if c.s(t.ate, "?") {
                // "x === '/' ? '/index.html' : x" só troca o endereço de um arquivo.
                let f = c.fimDaExpressao(t.ate + 1); if c.tipo(t.ate + 1) != .texto, c.faixa(t.ate + 1, f).prefix(40).contains(where: { c.s($0, "(") }) { achadas.append(candidata(t, doBloco, k..<k)) }
            } else if iv > 0, k < valores[iv - 1].ate, valores[iv - 1].de > chave {
                // const m = caminho.match(…): vale o `if` que usa o nome.
                let v = valores[iv - 1]; var i = busca(ses, v.ate), vezes = 0, achou = false
                while i < ses.count, vezes < 30, ses[i] < (chave < 0 ? c.n : c.par(chave)) {
                    let a = ses[i]; i += 1; vezes += 1
                    guard let u = c.dentro(a).prefix(200).first(where: { c.e($0, nome: v.nome) && !c.s($0 - 1, ".") }) else { continue }
                    achou = true
                    if c.s(u - 1, "!") { achadas.append(candidata(t, doBloco, k..<k)) } else { doSe(t, a, u, false, doBloco).map { achadas.append($0) } }
                    break
                }
                if !achou, t.jeito == .regex { achadas.append(candidata(t, doBloco, k..<k)) }
            }
        }
        // "/api/*" que só abre caminho para outras comparações dentro dele não é uma rota.
        let onde = achadas.map(\.de).sorted()
        for a in achadas where !(a.comeco && a.corpo.count > 1 && { let i = busca(onde, a.corpo.lowerBound); return i < onde.count && onde[i] < a.corpo.upperBound }()) {
            for p in a.caminhos {
                let (junto, caminho) = Self.comMetodo(p).map { ($0.0 as String?, $0.1) } ?? (nil, p)
                guard caminho.hasPrefix("/") || caminho.hasPrefix("…/") else { continue }
                for x in junto.map({ [$0] }) ?? (a.metodos.isEmpty ? [nil] : a.metodos.map(Optional.some)) { m.guardar(nil, x, caminho, c.lugar, a.linha) }
            }
        }
    }
    private func busca(_ l: [Int], _ x: Int) -> Int { var a = 0, f = l.count; while a < f { let i = (a + f) / 2; if l[i] < x { a = i + 1 } else { f = i } }; return a }
    private func candidata(_ t: Prova, _ metodos: [String], _ corpo: Range<Int>) -> Candidata { Candidata(caminhos: t.textos, metodos: metodos, de: t.de, corpo: corpo, comeco: t.jeito == .comeco, linha: c.linha(t.de)) }

    /// `abre` são os parênteses do `if`, e `k`, onde o caminho aparece neles.
    private func doSe(_ t: Prova, _ abre: Int, _ k: Int, _ nega: Bool, _ doBloco: [String]) -> Candidata? {
        let f = c.par(abre), cond = c.dentro(abre), corpo = c.instrucao(f + 1)
        if nega {
            // "if (caminho !== '/gancho') return 404": o servidor só atende esse.
            guard t.jeito == .exato, tem(corpo, "404") else { return nil }
            return candidata(t, Self.limpar(metodos(cond).nao) + (metodos(cond).nao.isEmpty ? doBloco : []), k..<k)
        }
        guard responde(corpo) else { return nil }
        let parte = c.partes(cond, por: Codigo.ou).first { $0.contains(k) } ?? cond
        var l = metodos(parte).sim
        if l == ["OPTIONS"] || l == ["HEAD"] { return nil }
        if l.isEmpty { l = doBloco }
        if l.isEmpty { l = metodosDoCorpo(corpo) }
        return candidata(t, l, corpo)
    }
    /// O bloco devolve alguma coisa a quem pediu, e não só uma recusa ou um ajuste de cabeçalho.
    private func responde(_ r: Range<Int>) -> Bool {
        var voltas = 0, uteis = 0, usa = false
        for k in r.prefix(3000) where c.tipo(k) == .nome && !c.s(k - 1, ".") {
            switch c.cru(k) {
            case "return", "throw":
                voltas += 1; if !["null", "true", "false", "undefined", "next"].contains(c.nome(k + 1) ?? ""), !c.s(k + 1, ";"), !c.fecha(k + 1) { uteis += 1 }
            case "res", "response", "Response", "reply", "resposta", "req", "request", "ctx", "socket": usa = true
            case "if", "switch": voltas += 2
            default: break
            }
            if voltas > 1, uteis > 0 || usa { return true }
        }
        return (uteis > 0 || usa) && !tem(r, "404")
    }
    private func tem(_ r: Range<Int>, _ numero: String) -> Bool { r.prefix(3000).contains { c.tipo($0) == .numero && c.cru($0) == numero } }

    /// `switch (caminho)`: um caso pode ter vários nomes seguidos, com o mesmo corpo.
    private func casos(_ abre: Int, _ pre: String, _ doBloco: [String]) -> [Candidata] {
        var r: [Candidata] = [], abertos: [(String, Int)] = [], k = abre + 1, corpo = k
        let fim = min(c.n, c.par(abre))
        func fechar(_ ate: Int) {
            guard ate > corpo else { return }
            let l = doBloco.isEmpty ? metodosDoCorpo(c.s(corpo, "{") ? c.dentro(corpo) : c.faixa(corpo, ate)) : doBloco
            for (t, i) in abertos { r.append(Candidata(caminhos: [pre + t], metodos: l, de: i, corpo: i..<i, comeco: false, linha: c.linha(i))) }
            abertos = []
        }
        while k < fim, r.count < 1000 {
            if c.e(k, "case") || c.e(k, "default") && c.s(k + 1, ":") {
                fechar(k)
                if c.s(k + 2, ":"), let t = textos(k + 1..<k + 2) { abertos += t.map { (Self.caminho($0), k) } }
                while k < fim, !c.s(k, ":") { k = c.pular(k) }
                corpo = k + 1
            }
            k = c.pular(k)
        }
        fechar(fim)
        return r
    }

    /// Uma função do mesmo arquivo que recebe o endereço ou o caminho do pedido: `ias(req, url, caminho)`.
    private func ligarPedidos() {
        for k in 0..<c.n where c.s(k, "(") && funcaoEm[k] == nil && !c.s(k - 2, ".") {
            guard let nome = c.nome(k - 1), case .funcao(let p)? = achar(nome, k)?.origem, let f = funcaoEm[p] else { continue }
            for (i, r) in c.argumentos(k).enumerated().prefix(20) where recebidos[f * 100 + i] == nil {
                if r.count == 1, ehEndereco(r.lowerBound) { recebidos[f * 100 + i] = .endereco }
                else if r.count < 8, let (x, ate) = caminhoDoPedido(r.lowerBound), ate == r.upperBound { recebidos[f * 100 + i] = .caminho(x) }
            }
        }
        prefixosDeValor = [:]; enderecos = [:]
    }
    /// Roda no navegador e olha os pedidos que saem da página.
    private var ehServiceWorker: Bool {
        var espera = false, ouve = false
        for k in 0..<c.n where c.tipo(k) == .nome { if c.e(k, "skipWaiting") || c.e(k, "clients") && c.e(k + 2, "claim") || c.e(k, "caches") { espera = true } else if c.e(k, "addEventListener") { ouve = true } }
        return espera && ouve
    }

    // MARK: métodos

    private static let metodosHttp: Set<String> = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]
    /// "GET /clientes" vem com o método junto.
    private static func comMetodo(_ t: String) -> (String, String)? {
        guard let i = t.firstIndex(of: " "), metodosHttp.contains(String(t[..<i])), t[i...].hasPrefix(" /"), !t[i...].dropFirst().contains(" ") else { return nil }
        return (String(t[..<i]), String(t[i...].dropFirst()))
    }
    /// Quem aceita GET aceita HEAD, e OPTIONS é só a conferência do navegador.
    private static func limpar(_ l: [String]) -> [String] {
        var r: [String] = []; for x in l where !r.contains(x) { r.append(x) }
        let uteis = r.filter { $0 != "OPTIONS" && $0 != "HEAD" }; return uteis.isEmpty ? r : uteis
    }
    /// A peça termina uma leitura do método do pedido?
    private func ehMetodo(_ k0: Int, _ fundo: Int = 0) -> Bool {
        var k = k0; if c.s(k, ")"), c.par(k) == k - 1, c.e(k - 2, "toUpperCase") { k -= 4 }
        guard fundo < 4, let nome = c.nome(k) else { return false }
        if nome == "method" { return true }
        guard !c.s(k - 1, "."), let d = achar(nome, k) else { return false }
        switch d.origem {
        case .campo("method", _), .parametro(_, _, "method"): return true
        case .parametro: return nome == "metodo"
        case .valor(let i) where i != k: var f = i; while c.s(f + 1, "."), c.nome(f + 2) != nil { f += 2; if c.e(f, "method") { return true } }; return false
        default: return false
        }
    }
    /// Os métodos aceitos e os recusados que um trecho compara com o do pedido.
    private func metodos(_ r: Range<Int>, corpo: Bool = false) -> (sim: [String], nao: [String]) {
        var sim: [String] = [], nao: [String] = [], k = r.lowerBound, passos = 0
        func http(_ i: Int) -> String? { c.texto(i).map { $0.uppercased() }.flatMap { Self.metodosHttp.contains($0) ? $0 : nil } }
        while k < min(r.upperBound, c.n), passos < 1500 {
            passos += 1
            // No corpo, "nome === 'x' && método === 'GET'" vale só para aquele caso.
            if corpo, c.e(k, "if"), c.s(k + 1, "("), c.partes(c.dentro(k + 1), por: Codigo.e).count > 1, !c.dentro(k + 1).contains(where: { c.s($0, Codigo.diferente) }) { k = c.par(k + 1) + 1; continue }
            if c.s(k, Codigo.igual) || c.s(k, Codigo.diferente) {
                if let x = http(k + 1), ehMetodo(k - 1) { if c.s(k, Codigo.igual) { sim.append(x) } else { nao.append(x) } }
                else if let x = http(k - 1), (k + 1...k + 5).contains(where: { ehMetodo($0) }) { if c.s(k, Codigo.igual) { sim.append(x) } else { nao.append(x) } }
            } else if c.s(k + 1, "("), c.e(k, "includes") || c.e(k, "has"), c.s(k - 1, "."), ehMetodo(c.par(k + 1) - 1) {
                let i = c.s(k - 2, "]") ? c.par(k - 2) : k - 2, l = (lista(i) ?? []).filter(Self.metodosHttp.contains)
                if c.s(i - 1, "!") { nao += l } else { sim += l }
            } else if !corpo, let nome = c.nome(k), !c.s(k - 1, "."), !c.s(k + 1, "."), !c.s(k + 1, "("), r.count < 60, case .valor(let i)? = achar(nome, k)?.origem, i > k || i + 1 < k {
                // const ler = ["GET", "HEAD"].includes(req.method)
                let v = c.faixa(i, c.fimDaExpressao(i)); if v.count < 20, !v.contains(k) { let x = metodos(v, corpo: true); if c.s(k - 1, "!") { nao += x.sim } else { sim += x.sim } }
            }
            if corpo, c.s(k, "{") {
                if c.s(k - 1, ")"), c.e(c.par(k - 1) - 1, "switch"), ehMetodo(k - 2) { var j = k + 1; while j < min(c.par(k), c.n), passos < 1500 { if c.e(j, "case"), let x = http(j + 1) { sim.append(x) }; j = c.pular(j); passos += 1 } }
                k = c.pular(k)
            } else { k += 1 }
        }
        return (Self.limpar(sim), nao)
    }
    /// Os métodos que o corpo atende, quando ele recusa os outros ou separa mais de um.
    private func metodosDoCorpo(_ r: Range<Int>) -> [String] {
        let (sim, nao) = metodos(r, corpo: true)
        if !nao.isEmpty, tem(r, "405") { return Self.limpar(nao) }
        let uteis = sim.filter { $0 != "OPTIONS" && $0 != "HEAD" }
        return uteis.count > 1 || uteis.count == 1 && tem(r, "405") ? uteis : []
    }
    private func casoDeMetodo(_ k: Int, _ abre: Int) -> [String]? {
        guard c.s(abre - 1, ")"), c.e(c.par(abre - 1) - 1, "switch"), ehMetodo(abre - 2), let x = c.texto(k + 1), Self.metodosHttp.contains(x) else { return nil }
        return [x]
    }

    // MARK: funções por pasta e Next

    /// A linha e os métodos de uma função que responde sozinha: `Deno.serve(async (req) => …)` ou `export default`.
    func funcaoServida() -> (linha: Int, metodos: [String?]) {
        let serve = c.p.indices.first { c.e($0, "serve") && c.s($0 + 1, "(") }, k = serve ?? saidas["default"] ?? 0
        let f = funcaoDe(serve.map { c.argumentos($0 + 1).last?.lowerBound ?? k } ?? k), l = f.map { $0.0.metodosDoCorpo($0.1.corpo) } ?? []
        return (c.linha(k), l.isEmpty ? [nil] : l)
    }
    /// A função em `v`, mesmo embrulhada em outra: comRegistro("nome", async (req) => …).
    private func funcaoDe(_ v: Int) -> (LeitorJS, Funcao)? {
        if let (o, f, _) = funcao(v) { if c.s(v + 1, "("), c.nome(v) != nil, funcaoEm[v + 1] == nil, !c.e(v, "async"), !c.e(v, "function") {} else { return (o, f) } }
        return c.nome(v) != nil && c.s(v + 1, "(") ? c.argumentos(v + 1).last.flatMap { a in funcao(a.lowerBound).map { ($0.0, $0.1) } } : nil
    }
    func metodosExportados() -> [(String?, Int)] {
        (saidas.map { ($0.key, $0.value) } + repassadas.map { ($0.key, 0) }).filter { Self.metodosHttp.contains($0.0) && $0.0 != "OPTIONS" && $0.0 != "HEAD" }.map { ($0.0, c.linha($0.1)) }
    }
    func paginaDeApi() -> [(String?, Int)] {
        guard let k = saidas["default"] else { return [] }
        let l = funcaoDe(k).map { $0.0.metodosDoCorpo($0.1.corpo) } ?? []
        return l.isEmpty ? [(nil, c.linha(k))] : l.map { ($0, c.linha(k)) }
    }
}

// MARK: C#

/// ASP.NET: `MapGet` e irmãos, com os grupos somados até por métodos de outros arquivos, e os atributos dos controles.
final class LeitorCS: LeitorRotas {
    struct Classe { let nome: String, base: String?, rotas: [String]; let de: Int, ate: Int }
    struct Metodo { let nome: String, classe: String, parametros: [(nome: String, tipo: String)], extensao: Bool, corpo: Range<Int>; let arquivo: LeitorCS; let nos: [Int] }
    private var classes: [Classe] = [], metodos: [Metodo] = [], grupos: [String: [(v: Int, ate: Int)]] = [:], vistos: [Int: Int] = [:]
    private var raizes: [String: Int] = [:]

    private static let construtores: Set<String> = ["IEndpointRouteBuilder", "RouteGroupBuilder", "WebApplication"]
    /// Vazio quando aceita qualquer método.
    private static let verbos = ["MapGet": "GET", "MapPost": "POST", "MapPut": "PUT", "MapDelete": "DELETE", "MapPatch": "PATCH", "MapMethods": "", "MapHub": "", "MapHealthChecks": "", "Map": ""]
    private static let atributos: [String: String] = ["HttpGet": "GET", "HttpPost": "POST", "HttpPut": "PUT", "HttpDelete": "DELETE", "HttpPatch": "PATCH"]

    /// Primeiro em todos os arquivos: um método pode ser chamado antes de aparecer.
    func declarar() {
        var blocos: [Int] = [c.n]
        for k in 0..<c.n where !m.cheio {
            while blocos.count > 1, blocos.last! <= k { blocos.removeLast() }
            if c.s(k, "{") { blocos.append(c.par(k)); continue }
            if c.e(k, "class") || c.e(k, "record"), let nome = c.nome(k + 1) {
                var j = c.semTipos(k + 2); if c.s(j, "(") { j = c.par(j) + 1 }
                let base = c.s(j, ":") ? c.nome(j + 1) : nil
                var passos = 0; while j < c.n, passos < 100, !c.s(j, "{"), !c.s(j, ";") { j = c.pular(j); passos += 1 }
                let x = Classe(nome: nome, base: base, rotas: atributosAntes(k).filter { $0.nome == "Route" }.compactMap(\.texto), de: j, ate: c.s(j, "{") ? c.par(j) : j)
                classes.append(x); m.guardar(x)
            } else if c.e(k, "string"), c.e(k - 1, "const"), let nome = c.nome(k + 1), c.s(k + 2, "="), let t = c.texto(k + 3) {
                m.guardar(nome, texto: t); if let x = classe(k) { m.guardar(x.nome + "." + nome, texto: t) }
            } else if c.s(k, "("), let nome = c.nome(k - 1), c.tipo(k - 2) == .nome || c.s(k - 2, ">") { metodo(k, nome) }
            else if c.s(k, "="), let nome = c.nome(k - 1) {
                let v = k + 1, fim = min(c.fimDaExpressao(v), v + 60)
                if (v..<fim).contains(where: { c.e($0, "MapGroup") }) || c.e(k - 2, "WebApplication") { grupos[nome, default: []].append((v, blocos.last!)) }
                else if (v..<fim).contains(where: { c.e($0, "Build") && c.s($0 + 1, "(") }) { raizes[nome] = raizes[nome] ?? m.novo(raiz: true) }
            }
        }
    }
    private func metodo(_ k: Int, _ nome: String) {
        let f = c.par(k), corpo: Range<Int>
        if c.s(f + 1, "{") { corpo = c.instrucao(f + 1) } else if c.s(f + 1, Codigo.seta) { corpo = c.instrucao(f + 2) } else { return }
        var l: [(nome: String, tipo: String)] = [], extensao = false
        for r in c.argumentos(k) {
            var a = r.lowerBound; if c.e(a, "this") { extensao = true; a += 1 }
            let fim = r.first { c.s($0, "=") } ?? r.upperBound; l.append((c.nome(fim - 1) ?? "", c.nome(a) ?? ""))
        }
        guard l.contains(where: { Self.construtores.contains($0.tipo) }) else { return }
        let x = Metodo(nome: nome, classe: classe(k)?.nome ?? "", parametros: l, extensao: extensao, corpo: corpo, arquivo: self, nos: l.map { _ in m.novo() })
        metodos.append(x); m.guardar(x)
    }
    private func classe(_ k: Int) -> Classe? { classes.last { $0.de <= k && k < $0.ate } ?? classes.last { $0.de < k } }

    override func valor(_ nome: String, _ k: Int, _ fundo: Int) -> [String]? { (classe(k).flatMap { m.textosCS[$0.nome + "." + nome] } ?? m.textosCS[nome]).map { [$0] } }

    // MARK: MapGet, MapGroup

    /// O grupo que a expressão em `v` usa: `app`, `app.MapGroup("/x")…` ou, dentro de uma chamada, `ComFiltro(g.MapGroup("/y"))`.
    private func grupo(_ v: Int, ate: Int, _ fundo: Int = 0) -> Int? {
        guard fundo < 16, v < ate else { return nil }
        if let r = vistos[v] { return r }
        guard let j = (v..<min(ate, v + 60)).first(where: { c.e($0, "MapGroup") && c.s($0 + 1, "(") }) else { return c.nome(v).flatMap { doNome($0, v, fundo) } }
        guard c.s(j - 1, "."), let nome = c.nome(j - 2), let pai = doNome(nome, j - 2, fundo) else { return nil }
        var no = pai, x = j
        // Um grupo dentro do outro na mesma linha, com ajustes no meio.
        while c.s(x + 1, "("), x < ate {
            if c.e(x, "MapGroup") { let filho = m.novo(); for p in caminhos(x + 1) ?? ["…"] { m.ligar(filho, em: no, p) }; no = filho }
            let f = c.par(x + 1); guard c.s(f + 1, "."), c.nome(f + 2) != nil else { break }
            if Self.verbos[c.cru(f + 2)] != nil { break }
            x = f + 2
        }
        vistos[v] = no; return no
    }
    private func doNome(_ nome: String, _ k: Int, _ fundo: Int) -> Int? {
        if let g = grupos[nome]?.last(where: { $0.v <= k && k < $0.ate }), g.v != k {
            if let r = vistos[g.v] { return r }
            return grupo(g.v, ate: c.fimDaExpressao(g.v), fundo + 1) ?? raiz(nome)
        }
        if let x = metodos.last(where: { $0.corpo.contains(k) }), let i = x.parametros.firstIndex(where: { $0.nome == nome && Self.construtores.contains($0.tipo) }) { return x.nos[i] }
        return raizes[nome] ?? (["app", "endpoints"].contains(nome) ? raiz(nome) : nil)
    }
    private func raiz(_ nome: String) -> Int { if let r = raizes[nome] { return r }; let r = m.novo(raiz: true); raizes[nome] = r; return r }
    private func caminhos(_ k: Int) -> [String]? {
        c.argumentos(k).first.flatMap { textos($0) }?.map { Self.parametros(Self.caminho($0)) }
    }
    /// "{id:int}" vira ":id" e "{*resto}", "*".
    static func parametros(_ t: String) -> String {
        t.replacing(/\{\*{1,2}[^{}]*\}/, with: "*").replacing(/\{(\w+)[^{}?]*(\??)\}/) { ":\($0.1)\($0.2)" }
    }

    func lerRotas() {
        for k in 0..<c.n where !m.cheio && c.tipo(k) == .nome {
            let nome = c.cru(k), a = c.semTipos(k + 1)
            guard c.s(a, "(") else { continue }
            if let metodo = Self.verbos[nome], c.s(k - 1, "."), let no = antes(k - 1), let ps = caminhos(a) {
                if nome == "Map", c.argumentos(a).count < 2 { continue }
                let l = nome == "MapMethods" ? c.argumentos(a).dropFirst().first.flatMap { r in r.first { c.s($0, "[") || c.s($0, "{") }.map { c.argumentos($0).compactMap { c.texto($0.lowerBound)?.uppercased() } } } ?? [] : []
                for p in ps { for x in l.isEmpty ? [metodo] : l.map(Optional.some) { m.guardar(no, x, p, c.lugar, c.linha(k)) } }
            } else if nome.count > 2, let l = m.metodosCS[nome] { passar(k, a, l) }
        }
    }
    /// Quem recebe a chamada, a partir do ponto: um nome ou `app.MapGroup("/x")`.
    private func antes(_ ponto: Int) -> Int? {
        if let nome = c.nome(ponto - 1) { return c.s(ponto - 2, ".") ? nil : doNome(nome, ponto - 1, 0) }
        var v = ponto - 1, passos = 0
        while c.s(v, ")"), passos < 12, c.nome(c.par(v) - 1) != nil { v = c.par(v) - 2; guard c.s(v, ".") else { return nil }; v -= 1; passos += 1 }
        return c.nome(v) != nil ? grupo(v, ate: ponto) : nil
    }
    /// `MapClientes(grupo)`, `Clientes.Map(grupo)` ou `app.MapClientes()`: o grupo entra no método chamado.
    private func passar(_ k: Int, _ a: Int, _ l: [Metodo]) {
        guard !metodos.contains(where: { $0.corpo.lowerBound > a && $0.corpo.lowerBound <= c.par(a) + 3 }) else { return }
        let quem = c.s(k - 1, ".") ? c.nome(k - 2) : nil, args = c.argumentos(a)
        if c.s(k - 1, "."), quem.map({ q in l.contains { $0.classe == q } }) != true {
            // Método de extensão: quem está antes do ponto é o primeiro parâmetro.
            if let x = l.first(where: { $0.extensao && $0.parametros.count > args.count }), let no = antes(k - 1) { m.ligar(x.nos[0], em: no) }
            return
        }
        let dona = quem ?? classe(k)?.nome
        guard let x = l.first(where: { $0.classe == dona }) ?? (quem == nil && l.count == 1 ? l[0] : nil) else { return }
        for (i, r) in args.enumerated() where i < x.parametros.count && Self.construtores.contains(x.parametros[i].tipo) { if let no = grupo(r.lowerBound, ate: r.upperBound) { m.ligar(x.nos[i], em: no) } }
    }

    // MARK: controles

    private struct Atributo { let nome: String, texto: String?, k: Int }
    /// `k` abre colchetes de atributo, e não de uma lista ou de um índice.
    private func ehAtributo(_ k: Int) -> Bool { c.s(k, "[") && c.nome(k + 1) != nil && (k == 0 || c.s(k - 1, "{") || c.s(k - 1, "}") || c.s(k - 1, ";") || c.s(k - 1, "]")) }
    private func ler(_ k: Int) -> [Atributo] {
        c.argumentos(k).compactMap { r in
            guard let nome = c.nome(r.lowerBound) else { return nil }
            let a = c.s(r.lowerBound + 1, "(") ? c.argumentos(r.lowerBound + 1).first : nil
            return Atributo(nome: nome, texto: a.flatMap { c.s($0.lowerBound + 1, "=") ? nil : textos($0)?.first }.map { Self.parametros(Self.caminho($0)) }, k: r.lowerBound)
        }
    }
    private func atributosAntes(_ k: Int) -> [Atributo] {
        var j = k - 1; while let x = c.nome(j), ["public", "internal", "abstract", "sealed", "partial", "static", "private", "protected"].contains(x) { j -= 1 }
        var r: [Atributo] = []; while c.s(j, "]"), r.count < 30 { let a = c.par(j); guard a < j else { break }; r += ler(a); j = a - 1 }
        return r
    }
    func lerControles() {
        var k = 0
        while k < c.n, !m.cheio {
            guard ehAtributo(k) else { k += 1; continue }
            var l: [Atributo] = []; while c.s(k, "[") { l += ler(k); k = max(k, c.par(k)) + 1 }
            let verbos = l.filter { Self.atributos[$0.nome] != nil }, rotas = l.filter { $0.nome == "Route" }.compactMap(\.texto)
            var j = k, passos = 0; while j < c.n, passos < 40, !c.s(j, "("), !c.s(j, "{"), !c.s(j, ";"), !c.e(j, "class") { j = c.s(j, "<") ? max(j + 1, c.semTipos(j)) : j + 1; passos += 1 }
            guard c.s(j, "("), let acao = c.nome(j - 1), !verbos.isEmpty || !rotas.isEmpty, let dona = classe(k) else { continue }
            var base = dona.rotas, acima = dona.base, vezes = 0
            // A rota pode estar na classe de que esta herda.
            while base.isEmpty, vezes < 5, let x = acima.flatMap({ m.classesCS[$0] }) { base = x.rotas; acima = x.base; vezes += 1 }
            let controle = dona.nome.hasSuffix("Controller") ? String(dona.nome.dropLast(10)) : dona.nome
            for b in base.isEmpty ? [""] : base {
                for v in verbos.isEmpty ? [nil] : verbos.map(Optional.some) {
                    for t in v?.texto.map({ [$0] }) ?? (rotas.isEmpty ? [""] : rotas) {
                        // Começando por barra, a rota do método deixa a da classe de lado.
                        let inteiro = t.hasPrefix("/") || t.hasPrefix("~/") ? t.replacing("~/", with: "/") : MapaRotas.juntar(b, t, false)
                        m.guardar(nil, v.flatMap { Self.atributos[$0.nome] }, inteiro.replacing("[controller]", with: controle).replacing("[action]", with: acao), c.lugar, c.linha(v?.k ?? l[0].k))
                    }
                }
            }
        }
    }
}

// MARK: Python

/// Django, FastAPI e Flask.
final class LeitorPy: LeitorRotas {
    private enum Nome { case valor(Int), importado(String, String) }
    private var nomes: [String: Nome] = [:], vistos: [Int: Int] = [:], listas: [String: Int] = [:]
    /// Quem guarda o `urlpatterns` deste arquivo.
    private(set) var django: Int?

    override init(_ c: Codigo, _ m: MapaRotas) {
        super.init(c, m)
        for k in 0..<c.n where c.tipo(k) == .nome {
            if k == 0 || c.linha(k - 1) != c.linha(k) {
                // "rotas: APIRouter = APIRouter()" diz o tipo antes do valor.
                var j = k + 1; if c.s(j, ":") { while j < min(k + 12, c.n), !c.s(j, "="), c.linha(j) == c.linha(k) { j += 1 } }
                if c.s(j, "="), c.linha(j) == c.linha(k) { nomes[c.cru(k)] = .valor(j + 1) }
            }
            if c.e(k, "import") { importar(k) }
        }
        if case .valor? = nomes["urlpatterns"] { django = m.novo(colado: true); listas["urlpatterns"] = django }
    }
    /// `from a.b import c as d, e` e `import a.b as c`.
    private func importar(_ k: Int) {
        var j = k - 1; while j >= 0, c.linha(j) == c.linha(k), !c.e(j, "from") { j -= 1 }
        if c.e(j, "from"), c.linha(j) == c.linha(k) {
            let modulo = (j + 1..<k).map { c.s($0, ".") ? "." : c.s($0, "\u{7}") ? "..." : c.nome($0) ?? "" }.joined()
            let r = c.s(k + 1, "(") ? c.dentro(k + 1) : c.faixa(k + 1, fimDaLinha(k))
            for x in c.partes(r) { if let a = c.nome(x.lowerBound) { nomes[c.e(x.lowerBound + 1, "as") ? c.nome(x.lowerBound + 2) ?? a : a] = .importado(modulo, a) } }
        } else {
            for x in c.partes(c.faixa(k + 1, fimDaLinha(k))) {
                let fim = x.first { c.e($0, "as") } ?? x.upperBound, modulo = (x.lowerBound..<fim).map { c.s($0, ".") ? "." : c.nome($0) ?? "" }.joined()
                nomes[c.nome(fim + 1).flatMap { fim < x.upperBound ? $0 : nil } ?? modulo] = .importado(modulo, "")
            }
        }
    }
    private func fimDaLinha(_ k: Int) -> Int { var j = k; while j < c.n, c.linha(j) == c.linha(k) { j += 1 }; return j }

    override func valor(_ nome: String, _ k: Int, _ fundo: Int) -> [String]? {
        guard fundo < 8 else { return nil }
        switch nomes[nome] {
        case .valor(let i)? where i != k: return [.texto, .molde, .nome].contains(c.tipo(i)) ? textos(c.faixa(i, c.fimDaExpressao(i)), fundo + 1) : nil
        case .importado(let modulo, let x)? where !x.isEmpty: return m.py(modulo, de: c.lugar).flatMap { $0 === self ? nil : $0.valor(x, -1, fundo + 1) }
        default: return nil
        }
    }
    private func opcao(_ nome: StaticString, _ args: [Range<Int>]) -> Range<Int>? {
        args.first { c.e($0.lowerBound, nome) && c.s($0.lowerBound + 1, "=") }.map { $0.lowerBound + 2..<$0.upperBound }
    }

    // MARK: FastAPI e Flask

    private static let verbos: Set<String> = ["get", "post", "put", "patch", "delete"]

    /// O app ou roteador que a expressão em `v` cria ou nomeia: `rotas`, `clientes.router`.
    private func roteador(_ v: Int, _ fundo: Int = 0) -> Int? {
        guard fundo < 12, let nome = c.nome(v) else { return nil }
        var fim = v + 1, partes = [nome]; while c.s(fim, "."), let x = c.nome(fim + 1), partes.count < 8 { partes.append(x); fim += 2 }
        if c.s(fim, "(") {
            if let r = vistos[v] { return r }
            let args = c.argumentos(fim), no: Int
            func proprio(_ o: StaticString) -> String { opcao(o, args).map { textos($0)?.first.map(Self.caminho) ?? "…" } ?? "" }
            switch partes.last! {
            case "FastAPI", "Flask": no = m.novo(raiz: true)
            case "APIRouter": no = m.novo(proprio: proprio("prefix"))
            case "Blueprint": no = m.novo(proprio: proprio("url_prefix"))
            default: return nil
            }
            vistos[v] = no; return no
        }
        return doNome(partes, fundo)
    }
    private func doNome(_ partes: [String], _ fundo: Int) -> Int? {
        guard fundo < 12, let nome = partes.first else { return nil }
        switch nomes[nome] {
        case .valor(let i)?: return partes.count == 1 ? roteador(i, fundo + 1) : nil
        case .importado(let modulo, let x)?:
            // "from rotas import clientes": pode ser um nome do arquivo ou outro arquivo da pasta.
            if !x.isEmpty, let o = m.py(modulo, de: c.lugar), o !== self, let r = o.doNome([x] + partes.dropFirst(), fundo + 1) { return r }
            guard partes.count > 1, let o = m.py(x.isEmpty ? modulo : modulo.hasSuffix(".") ? modulo + x : modulo + "." + x, de: c.lugar), o !== self else { return nil }
            return o.doNome(Array(partes.dropFirst()), fundo + 1)
        default:
            // "import app.rotas.clientes" e depois o nome inteiro.
            guard partes.count > 2 else { return nil }
            for i in stride(from: partes.count - 1, to: 1, by: -1) { if case .importado(let modulo, "")? = nomes[partes[..<i].joined(separator: ".")], let o = m.py(modulo, de: c.lugar) { return o.doNome(Array(partes[i...]), fundo + 1) } }
            return nil
        }
    }

    func lerDecoradores() {
        for k in 0..<c.n where !m.cheio {
            if c.s(k, "@"), c.nome(k + 1) != nil {
                var j = k + 1; while c.s(j + 1, "."), c.nome(j + 2) != nil { j += 2 }
                guard j > k + 1, c.s(j + 1, "("), let nome = c.nome(j) else { continue }
                let args = c.argumentos(j + 1), sao = Self.verbos.contains(nome)
                guard sao || ["route", "api_route", "websocket"].contains(nome), let p = opcao("path", args) ?? opcao("rule", args) ?? args.first, let ps = textos(p), let no = roteadorAte(k + 1, j - 1) else { continue }
                let l = opcao("methods", args).flatMap { textos($0) }?.map { $0.uppercased() } ?? (nome == "websocket" ? [] : [sao ? nome.uppercased() : "GET"])
                for t in ps { for x in l.isEmpty ? [nil] : l.map(Optional.some) { m.guardar(no, x, Self.parametros(Self.caminho(t)), c.lugar, c.linha(k)) } }
            } else if c.s(k + 1, "("), c.s(k - 1, "."), c.e(k, "include_router") || c.e(k, "register_blueprint"), let r = c.argumentos(k + 1).first {
                var v = k - 2; while c.s(v - 1, "."), c.nome(v - 2) != nil { v -= 2 }
                guard let pai = roteadorAte(v, k - 1), let filho = roteador(r.lowerBound) else { continue }
                let flask = c.e(k, "register_blueprint"), o = opcao(flask ? "url_prefix" : "prefix", c.argumentos(k + 1))
                // No Flask, o prefixo de quem registra fica no lugar do que o blueprint declara.
                m.ligar(filho, em: pai, o.map { textos($0)?.first.map(Self.caminho) ?? "…" } ?? "", troca: flask && o != nil)
            }
        }
    }
    /// Os nomes de `v` até o ponto em `fim`, sem o que vem depois.
    private func roteadorAte(_ v: Int, _ fim: Int) -> Int? { doNome(c.faixa(v, fim).compactMap { c.nome($0) }, 0) }
    /// "{id:path}" e "<int:id>" viram ":id".
    static func parametros(_ t: String) -> String {
        t.replacing(/\{(\w+)[^{}]*\}/) { ":\($0.1)" }.replacing(/<(?:[^<>:]*:)?(\w+)>/) { ":\($0.1)" }
    }

    // MARK: Django

    func lerDjango() {
        guard django != nil else { return }
        // Primeiro o que cada lista do arquivo tem; uma lista só vale se alguém a incluir.
        for k in 0..<c.n where !m.cheio && c.tipo(k) == .nome && c.linha(max(0, k - 1)) != c.linha(k) || k == 0 {
            let soma = c.s(k + 1, "+") && c.s(k + 2, "="), v = k + (soma ? 3 : 2)
            guard c.s(v - 1, "="), v < c.n else { continue }
            let nome = c.cru(k), fim = c.fimDaExpressao(v)
            guard nome == "urlpatterns" || c.s(v, "[") && (c.e(v + 1, "path") || c.e(v + 1, "re_path") || c.e(v + 1, "url")) else { continue }
            padroes(c.faixa(v, fim), lista(nome), "", 0)
        }
    }
    private func lista(_ nome: String) -> Int { if let r = listas[nome] { return r }; let r = m.novo(provavel: false, colado: true); listas[nome] = r; return r }

    private func padroes(_ r: Range<Int>, _ no: Int, _ antes: String, _ fundo: Int) {
        guard fundo < 10 else { return }
        var k = r.lowerBound
        while k < min(r.upperBound, c.n), !m.cheio {
            guard let nome = c.nome(k), c.s(k + 1, "(") else { k += 1; continue }
            guard ["path", "re_path", "url"].contains(nome), !c.s(k - 1, ".") else { k += c.s(k - 1, ".") ? 2 : 1; continue }
            let args = c.argumentos(k + 1), regex = nome != "path"
            defer { k = c.par(k + 1) + 1 }
            guard args.count > 1, let t = textos(opcao("route", args) ?? args[0])?.first else { continue }
            for p in regex ? CaminhoRegex.ler(t, relativa: true) : [Self.parametros(Self.caminho(t))] {
                if c.e(args[1].lowerBound, "include"), c.s(args[1].lowerBound + 1, "(") { incluir(args[1].lowerBound + 1, no, antes + (regex && p.hasSuffix("*") ? String(p.dropLast()) : p), fundo) }
                else { m.guardar(no, nil, antes + p, c.lugar, c.linha(k)) }
            }
        }
    }
    /// include("clientes.urls"), include(("clientes.urls", "clientes")), include(lista) e include([path(…)]).
    private func incluir(_ k: Int, _ no: Int, _ prefixo: String, _ fundo: Int) {
        guard var a = c.argumentos(k).first else { return }
        if c.s(a.lowerBound, "("), let x = c.argumentos(a.lowerBound).first { a = x }
        let v = a.lowerBound
        if let modulo = c.texto(v) { if let o = m.py(modulo, de: c.lugar), let filho = o.django { m.ligar(filho, em: no, prefixo) } }
        else if c.s(v, "[") { padroes(c.faixa(v, c.par(v) + 1), no, prefixo, fundo + 1) }
        else if let nome = c.nome(v), a.count == 1 {
            if case .importado(let modulo, let x)? = nomes[nome] {
                if let o = m.py(modulo.hasSuffix(".") ? modulo + x : modulo + "." + x, de: c.lugar), let filho = o.django { m.ligar(filho, em: no, prefixo) }
                else if let o = m.py(modulo, de: c.lugar) { m.ligar(o.lista(x), em: no, prefixo) }
            } else { m.ligar(lista(nome), em: no, prefixo) }
        }
    }
}
