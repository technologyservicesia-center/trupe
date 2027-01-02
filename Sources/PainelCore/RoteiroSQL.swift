import Foundation

/// O que a pessoa escreveu na consulta, repartido em comandos. O `sqlite3` lê a entrada por linhas, e isso traz duas armadilhas: uma linha começada por
/// ponto é um comando dele, e não do banco, e numa linha com vários comandos ele segue para o próximo mesmo depois de um erro.
struct RoteiroSQL: Sendable {
    struct Comando: Sendable, Equatable {
        let texto: String, linha: Int
        /// Onde ele começa em `texto` do roteiro, em bytes.
        var inicio = 0
    }
    enum Peca: Sendable, Equatable { case nome(String), sinal(UInt8), texto(String) }
    /// Cada banco fecha aspas e comentários do seu jeito. Ler com a regra de outro esconderia um segundo comando.
    enum Lingua: Sendable { case sqlite, postgres, mysql }
    let comandos: [Comando]
    /// Os nomes e os sinais, sem comentários nem espaços. No SQLite, o que está entre aspas simples também conta como nome: ele aceita os dois jeitos.
    let pecas: [Peca]
    /// Onde cada peça acaba, em bytes de `texto`.
    let fins: [Int]
    /// O que vai para o banco: o que a pessoa escreveu, com as quebras de linha todas iguais.
    let texto: String
    let linhas: Int
    static let limite = 100_000

    init(_ t: String, _ lingua: Lingua = .sqlite) throws {
        // Para o Postgres, um CR sozinho também acaba com um comentário.
        let t = lingua == .sqlite ? t : t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"), b = Array(t.utf8)
        guard b.count <= Self.limite else { throw ErroBanco.recusou("Esta consulta é comprida demais para rodar aqui.") }
        // Os outros caracteres de controle contam como espaço para um programa e não para outro.
        guard !b.contains(0), lingua == .sqlite || !b.contains(where: { $0 < 32 && $0 != 9 && $0 != 10 || $0 == 127 }) else { throw ErroBanco.recusou("A consulta tem um caractere invisível que o banco não aceita.") }
        var i = 0, linha = 1, inicio: (byte: Int, linha: Int)?, comandos: [Comando] = [], pecas: [Peca] = [], fins: [Int] = [], comBarra = false
        func proximo(_ n: Int = 1) -> UInt8? { i + n < b.count ? b[i + n] : nil }
        func fechar() { if let c = inicio { comandos.append(Comando(texto: String(decoding: b[c.byte..<i], as: UTF8.self), linha: c.linha, inicio: c.byte)) }; inicio = nil }
        while i < b.count {
            let c = b[i]
            switch c {
            case 10: linha += 1; i += 1
            case 9, 12, 13, 32: i += 1
            // No MySQL, "5--3" é uma conta: o comentário pede um espaço depois.
            case 45 where proximo() == 45 && (lingua != .mysql || proximo(2).map { $0 <= 32 } ?? true): while i < b.count, b[i] != 10 { i += 1 }
            case 35 where lingua == .mysql: while i < b.count, b[i] != 10 { i += 1 }
            case 92 where lingua != .sqlite: throw ErroBanco.recusou("Os comandos com barra invertida, como \\d, são de outro programa e não valem aqui. Escreva só SQL.")
            case 47 where proximo() == 42:
                if lingua == .mysql, proximo(2) == 33 || proximo(2) == 77 && proximo(3) == 33 { throw ErroBanco.recusou("Tire o comentário que começa com /*!: este banco roda o que está dentro dele.") }
                i += 2; var fundo = 1; let abriu = i
                while i < b.count, fundo > 0 {
                    if b[i] == 42, proximo() == 47 { fundo -= 1; i += 2 }
                    // Só o Postgres aceita um comentário dentro do outro.
                    else if lingua == .postgres, b[i] == 47, proximo() == 42 { fundo += 1; i += 2 }
                    else if lingua == .mysql, i > abriu, b[i] == 47, proximo() == 42 { throw ErroBanco.recusou("Tire o /* que está dentro de outro comentário.") }
                    else { if b[i] == 10 { linha += 1 }; i += 1 }
                }
                guard fundo == 0 else { throw ErroBanco.recusou("Falta fechar um comentário: ele começa em /* e termina em */.") }
            case 59: fechar(); i += 1; comBarra = false
            default:
                if inicio == nil {
                    guard lingua != .sqlite || c != 46 && c != 35 else { throw ErroBanco.recusou("Os comandos que começam com ponto, como .shell, são de outro programa e não valem aqui. Escreva só SQL.") }
                    inicio = (i, linha)
                }
                defer { while fins.count < pecas.count { fins.append(i) } }
                if let fim: UInt8 = [39: 39, 34: 34, 96: lingua == .postgres ? nil : 96, 91: lingua == .sqlite ? 93 : nil][c] ?? nil {
                    let comeco = i + 1, daqui = linha
                    if lingua == .postgres, i > 1, b[i - 1] == 38, b[i - 2] | 32 == 117 { throw ErroBanco.recusou("Escreva os nomes e os textos do jeito comum, sem U& antes da aspa.") }
                    // Com barra, a aspa seguinte faz parte do texto: sempre no MySQL, e no Postgres só em E'…'.
                    let escapa = lingua == .mysql && c != 96 || lingua == .postgres && c == 39 && i > 0 && b[i - 1] | 32 == 101 && (i < 2 || !Self.deNome(b[i - 2]))
                    if comBarra, c == 39 { throw ErroBanco.recusou("Escreva num pedaço só o texto que começa com E antes da aspa.") }
                    comBarra = escapa && lingua == .postgres; i += 1
                    // Duas aspas seguidas são uma aspa dentro do texto. O colchete não tem isso.
                    while i < b.count, b[i] != fim || fim != 93 && proximo() == fim {
                        if escapa, b[i] == 92 { if proximo() == 10 { linha += 1 }; i += 2; continue }
                        if b[i] == 10 { linha += 1 }; i += b[i] == fim ? 2 : 1
                    }
                    guard i < b.count else { throw ErroBanco.recusou("Falta fechar uma aspa ou um colchete que começou na linha \(daqui).") }
                    let texto = lingua != .sqlite && (c == 39 || lingua == .mysql && c == 34)
                    let dentro = String(decoding: b[comeco..<i], as: UTF8.self)
                    pecas.append(texto ? .texto(dentro) : .nome(dentro.lowercased())); i += 1
                } else if lingua == .postgres, c == 36, let marca = Self.cifrao(b, i) {
                    // $$ … $$ ou $nome$ … $nome$: nada lá dentro fecha o texto, nem uma aspa.
                    let daqui = linha; i += marca.count; let comeco = i; comBarra = false
                    while i < b.count, !b[i...].starts(with: marca) { if b[i] == 10 { linha += 1 }; i += 1 }
                    guard i < b.count else { throw ErroBanco.recusou("Falta fechar o texto que começou com \(String(decoding: marca, as: UTF8.self)) na linha \(daqui).") }
                    pecas.append(.texto(String(decoding: b[comeco..<i], as: UTF8.self))); i += marca.count
                } else if Self.deNome(c) {
                    if lingua == .mysql, c == 36 { throw ErroBanco.recusou("Escreva entre crases o nome que começa com $.") }
                    // Depois de um número, o $ já é outra coisa para o Postgres.
                    let comeco = i, numero = lingua == .postgres && (48...57).contains(c); while i < b.count, Self.deNome(b[i]), !(numero && b[i] == 36) { i += 1 }
                    comBarra = false
                    pecas.append(.nome(String(decoding: b[comeco..<i], as: UTF8.self).lowercased()))
                } else { pecas.append(.sinal(c)); i += 1; comBarra = false }
            }
        }
        fechar()
        guard !comandos.isEmpty else { throw ErroBanco.recusou("Escreva uma consulta antes de rodar.") }
        self.comandos = comandos; self.pecas = pecas; self.fins = fins; texto = t; linhas = linha
    }
    private static func deNome(_ c: UInt8) -> Bool { (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || c == 95 || c == 36 || c >= 128 }

    private static func cifrao(_ b: [UInt8], _ i: Int) -> [UInt8]? {
        var j = i + 1; while j < b.count, b[j] != 36, deNome(b[j]) { j += 1 }
        return j < b.count && b[j] == 36 && (j == i + 1 || !(48...57).contains(b[i + 1])) ? Array(b[i...j]) : nil
    }
    /// A primeira palavra de cada comando, que diz o que ele faz.
    var verbos: [String] { comandos.map { $0.texto.drop { $0 == "(" || $0.isWhitespace }.prefix { $0.isASCII && $0.isLetter }.lowercased() } }

    var nomes: Set<String> { Set(pecas.compactMap { if case .nome(let n) = $0 { n } else { nil } }) }
    /// Os nomes seguidos de um parêntese, e o que vem depois do ponto em `(1).nome`: para o Postgres, também é chamar a função.
    var funcoes: Set<String> {
        Set(pecas.indices.compactMap { i in
            guard case .nome(let n) = pecas[i] else { return nil }
            if i + 1 < pecas.count, pecas[i + 1] == .sinal(40) { return n }
            guard i > 1, pecas[i - 1] == .sinal(46) else { return nil }
            if case .nome = pecas[i - 2] { return nil }; return n
        })
    }
    func pecas(de c: Comando) -> [Peca] { let fim = c.inicio + c.texto.utf8.count; return zip(pecas, fins).filter { $1 > c.inicio && $1 <= fim }.map(\.0) }
    /// A primeira coluna escondida que serve para filtrar, juntar, ordenar ou tirar repetidas. Só mostrar não conta, nem perguntar se está vazia.
    /// `esconde` recebe o que vem antes do ponto, quando há, e o nome da coluna.
    func compara(_ esconde: (String?, String) -> Bool) -> String? {
        var niveis = [false], soNoParentese = false
        func peca(_ i: Int) -> Peca? { pecas.indices.contains(i) ? pecas[i] : nil }
        for (i, p) in pecas.enumerated() {
            let ultimo = niveis.count - 1
            switch p {
            case .sinal(40): niveis.append(niveis[ultimo] || soNoParentese); soNoParentese = false
            case .sinal(41): if ultimo > 0 { niveis.removeLast() }
            case .nome(let n):
                // Depois de um ponto, uma palavra dessas é só o nome de uma coluna. Antes de um, o da tabela.
                let doPonto = peca(i - 1) == .sinal(46), solta = !doPonto
                // Em `DISTINCT ON (a) a, b`, só o que está no parêntese compara.
                if solta, n == "distinct", peca(i + 1) == .nome("on") || peca(i - 1) == .nome("is") || peca(i - 1) == .nome("not") { continue }
                if solta, n == "on", peca(i - 1) == .nome("distinct") { soNoParentese = true; continue }
                if solta, ["where", "on", "using", "by", "having", "distinct", "when"].contains(n) { niveis[ultimo] = true }
                // `CASE cpf WHEN '1'` compara antes do primeiro WHEN.
                else if solta, n == "case" { niveis.append(true) }
                else if solta, ultimo > 0, n == "then" || n == "else" { niveis[ultimo] = niveis[ultimo - 1] }
                else if solta, ultimo > 0, n == "end" { niveis.removeLast() }
                // Menos em `IS DISTINCT FROM`, que compara.
                else if solta, ["select", "from", "join", "limit", "union"].contains(n), n != "from" || peca(i - 1) != .nome("distinct") { niveis[ultimo] = false }
                else if niveis[ultimo], peca(i + 1) != .sinal(46) {
                    let vazia = peca(i + 1) == .nome("is") && (peca(i + 2) == .nome("null") || peca(i + 2) == .nome("not") && peca(i + 3) == .nome("null"))
                    var dono: String?; if doPonto, case .nome(let d)? = peca(i - 2) { dono = d }
                    if !vazia, esconde(dono, n) { return n }
                }
            default: break
            }
        }
        return nil
    }

    /// `main.clientes`, de qualquer jeito que se escreva: passaria por cima do que esconde as senhas.
    func citaPorInteiro(_ tabelas: Set<String>) -> Bool {
        pecas.indices.dropLast(2).contains { i in
            guard pecas[i] == .nome("main"), pecas[i + 1] == .sinal(46), case .nome(let n) = pecas[i + 2] else { return false }
            return tabelas.contains(n)
        }
    }
    /// `INSERT OR REPLACE` e `REPLACE INTO`. A função `replace(…)`, que só troca letras, não conta.
    var trocaRepetidas: Bool { pecas.indices.dropLast().contains { pecas[$0] == .nome("or") && pecas[$0 + 1] == .nome("replace") || pecas[$0] == .nome("replace") && pecas[$0 + 1] == .nome("into") } }
    /// O `END` também fecha a transação, menos o que termina o corpo de um gatilho.
    var fechaTransacao: Bool {
        var noGatilho = false
        for c in comandos {
            let n = c.texto.prefix { $0.isASCII && $0.isLetter }.uppercased()
            if noGatilho { if n == "END" { noGatilho = false }; continue }
            if ["BEGIN", "COMMIT", "ROLLBACK", "END"].contains(n) { return true }
            noGatilho = c.texto.prefixMatch(of: /(?i)create\s+(temp\s+|temporary\s+)?trigger\s/) != nil
        }
        return false
    }
    /// Cada comando nas próprias linhas, e o fechamento depois de uma quebra, porque o comando pode terminar num comentário.
    /// `linhas` diz onde cada um ficou, para o erro falar da linha que a pessoa vê.
    static func escrever(_ c: [Comando], depois prologo: String) -> (texto: String, linhas: [(aqui: Int, pessoa: Int)]) {
        var t = prologo, onde: [(Int, Int)] = [], n = prologo.utf8.count { $0 == 10 } + 1
        for x in c { onde.append((n, x.linha)); t += x.texto + "\n;\n"; n += x.texto.utf8.count { $0 == 10 } + 2 }
        return (t, onde)
    }
}

/// A saída do modo `quote` do `sqlite3`: diz o que é texto, número, vazio ou arquivo, o que o JSON dele não separa.
enum SaidaSQL {
    /// A primeira linha tem os nomes. Nulo quando não está nesse formato, como a do `EXPLAIN`. Se a saída foi cortada, a última linha fica de fora.
    static func ler(_ d: Data, cortada: Bool = false, letras: Int = ConsultaSQLite.letras) -> [[String?]]? {
        let b = [UInt8](d); var i = 0, linhas: [[String?]] = [], atual: [String?] = []
        /// Para na aspa que fecha.
        func texto() -> [UInt8]? {
            var r: [UInt8] = []; i += 1
            while i < b.count {
                if b[i] == 39 { if i + 1 < b.count, b[i + 1] == 39 { r.append(39); i += 2; continue }; i += 1; return r }
                r.append(b[i]); i += 1
            }
            return nil
        }
        func curto(_ t: String) -> String { t.unicodeScalars.count > letras ? String(String.UnicodeScalarView(t.unicodeScalars.prefix(letras))) + "…" : t }
        while i < b.count {
            let v: String?
            if b[i] == 39 { guard let t = texto() else { return cortada ? linhas : nil }; v = curto(String(decoding: t, as: UTF8.self)) }
            else if b[i] == 120 || b[i] == 88, i + 1 < b.count, b[i + 1] == 39 { i += 1; guard let t = texto() else { return cortada ? linhas : nil }; v = "(\(t.count / 2) bytes)" }
            else if b[i...].starts(with: Array("unistr('".utf8)) {
                i += 7; guard let t = texto() else { return cortada ? linhas : nil }
                guard i < b.count, b[i] == 41 else { return cortada ? linhas : nil }
                i += 1; v = curto(semCodigos(t))
            } else {
                let comeco = i; while i < b.count, b[i] != 44, b[i] != 10 { i += 1 }
                let t = String(decoding: b[comeco..<i], as: UTF8.self)
                guard t == "NULL" || t.wholeMatch(of: /[-+]?(Inf|NaN|[0-9][0-9.e+\-]*)/) != nil else { return cortada ? linhas : nil }
                v = t == "NULL" ? nil : t
            }
            atual.append(v)
            guard i < b.count else { return cortada ? linhas : nil }
            if b[i] == 10 { if let n = linhas.first?.count, n != atual.count { return nil }; linhas.append(atual); atual = [] } else if b[i] != 44 { return nil }
            i += 1
        }
        return linhas
    }
    /// `\u000a` e `\\`, como o programa escreve os caracteres de controle.
    private static func semCodigos(_ t: [UInt8]) -> String {
        var r: [UInt8] = [], i = 0
        while i < t.count {
            guard t[i] == 92, i + 1 < t.count else { r.append(t[i]); i += 1; continue }
            if t[i + 1] == 92 { r.append(92); i += 2; continue }
            let (salto, n) = t[i + 1] == 117 ? (2, 4) : t[i + 1] == 85 ? (2, 8) : t[i + 1] == 43 ? (2, 6) : (1, 4)
            guard i + salto + n <= t.count, let v = UInt32(String(decoding: t[(i + salto)..<(i + salto + n)], as: UTF8.self), radix: 16), let s = UnicodeScalar(v) else { r.append(t[i]); i += 1; continue }
            r += Array(String(s).utf8); i += salto + n
        }
        return String(decoding: r, as: UTF8.self)
    }
}
