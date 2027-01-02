import Foundation

/// As tabelas que o código do projeto descreve. Não abre banco nenhum: só lê os arquivos em que elas são declaradas.
enum EstruturaBanco {
    static let maximo = 300, maximoColunas = 200
    /// Quanto código é lido, no total, atrás das tabelas.
    private static let orcamento = 24 * 1024 * 1024

    /// `mais` diz se ficou algo de fora por causa dos limites.
    static func ler(_ projeto: URL) -> (tabelas: [TabelaBanco], mais: Bool) {
        guard let a = ArquivosProjeto(projeto) else { return ([], false) }
        let r = ler(a); return (r.tabelas, r.mais)
    }
    /// `tipo` é o banco que essas tabelas pressupõem, quando o código diz.
    static func ler(_ a: ArquivosProjeto) -> (tabelas: [TabelaBanco], mais: Bool, tipo: String?) {
        var l = Leitura(a)
        l.base44(); l.drizzle(); l.django(); l.entity(); l.prisma()
        if l.tabelas.isEmpty { l.sql() }
        return (Array(l.tabelas.prefix(maximo)), l.mais || a.mais || l.tabelas.count > maximo, l.tipo)
    }

    private struct Leitura {
        let a: ArquivosProjeto, itens: [ArquivosProjeto.Item]
        var tabelas: [TabelaBanco] = [], mais = false, tipo: String?
        private var lidos = 0, vistas: Set<String> = []
        /// Um projeto comum leva centésimos de segundo; um feito para travar não passa muito disto.
        private let prazo = ContinuousClock.now + .seconds(3)
        init(_ a: ArquivosProjeto) { self.a = a; itens = a.itens.filter { !$0.deTeste } }

        mutating func abrir(_ i: ArquivosProjeto.Item) -> [UInt8]? {
            guard lidos < orcamento, tabelas.count <= maximo, !Task.isCancelled, ContinuousClock.now < prazo else { mais = true; return nil }
            guard let b = a.ler(i) else { return nil }
            lidos += b.count; return b
        }
        mutating func juntar(_ nome: String, _ colunas: [TabelaBanco.Coluna], _ lugar: String, _ linha: Int) {
            guard tabelas.count <= maximo, vistas.insert("\(lugar):\(nome)").inserted else { return }
            tabelas.append(TabelaBanco(nome: nome, colunas: Array(colunas.prefix(maximoColunas)), arquivo: lugar, linha: linha))
        }

        // MARK: Base44

        /// Uma entidade por arquivo, no formato JSON Schema.
        mutating func base44() {
            for i in itens where i.nome.hasSuffix(".jsonc") || i.nome.hasSuffix(".json") {
                let partes = i.lugar.split(separator: "/")
                guard partes.count >= 3, partes[partes.count - 2] == "entities", partes[partes.count - 3] == "base44", let b = abrir(i) else { continue }
                var l = LeitorYAML(CodigoLido(b, .chaves).limpo)
                guard case .mapa(let m)? = l.json(), case .mapa(let campos)? = m.valores["properties"]?.no else { continue }
                var exigidos: Set<String> = []
                if case .lista(let r)? = m.valores["required"]?.no { for x in r { if case .texto(let t) = x.no { exigidos.insert(t) } } }
                let colunas = campos.chaves.compactMap { c -> TabelaBanco.Coluna? in
                    guard let nome = valido(c) else { return nil }
                    guard case .mapa(let d)? = campos.valores[c]?.no else { return TabelaBanco.Coluna(nome, "") }
                    let formato = d.escrito("format").flatMap { ["date", "date-time", "time"].contains($0) ? $0 : nil }
                    return TabelaBanco.Coluna(nome, valido(formato ?? d.escrito("type") ?? "") ?? "", detalhe: detalhe(obrigatorio: exigidos.contains(c)))
                }
                juntar(m.escrito("name").flatMap(valido) ?? (String(partes[partes.count - 1]) as NSString).deletingPathExtension, colunas, i.lugar, 1)
            }
        }

        // MARK: Drizzle

        mutating func drizzle() {
            // Sem o Drizzle no projeto, não vale abrir todo o código atrás dele.
            guard itens.contains(where: { $0.nome.hasPrefix("drizzle.config.") }) || itens.contains(where: { $0.nome == "package.json" && (a.ler($0)?.tem(Array("\"drizzle-orm\"".utf8)) ?? false) }) else { return }
            let funcoes = [("pgTable", "PostgreSQL"), ("sqliteTable", "SQLite"), ("mysqlTable", "MySQL")]
            struct Achada { let nome: String, lugar: String, linha: Int, colunas: [(nome: String, tipo: String, chave: Bool, obrigatoria: Bool, liga: String?)] }
            var achadas: [Achada] = [], variaveis: [String: String] = [:], copias = 0
            for i in itens where [".ts", ".mts", ".js", ".mjs"].contains(where: i.nome.hasSuffix) {
                guard let b = abrir(i), funcoes.contains(where: { b.tem(Array($0.0.utf8)) }) else { continue }
                let c = CodigoLido(b, .chaves)
                for (funcao, banco) in funcoes {
                    for p in c.palavras(funcao) {
                        guard achadas.count <= maximo else { mais = true; break }
                        guard let abre = c.depois(p + funcao.utf8.count), c.nu[abre] == 40, let fecha = c.par(abre) else { continue }
                        let partes = c.separar((abre + 1)..<fecha)
                        guard partes.count >= 2, let nome = c.entreAspas(partes[0]).flatMap(valido), let chaves = c.primeira(123, em: partes[1]), let fim = c.par(chaves) else { continue }
                        if let v = c.texto(max(0, p - 200)..<p).firstMatch(of: /([A-Za-z_$][\w$]{0,80})\s{0,10}(?::[^=]{0,80})?=\s{0,20}$/) { variaveis[String(v.1)] = nome }
                        var colunas: [(nome: String, tipo: String, chave: Bool, obrigatoria: Bool, liga: String?)] = []
                        func ler(_ r: Range<Int>, copiar: Bool) {
                            for x in c.separar(r).prefix(maximoColunas) {
                                let t = c.texto(x)
                                // "...datas" traz as colunas de um objeto do mesmo arquivo.
                                if copiar, copias < 100, let m = t.wholeMatch(of: /\.\.\.([A-Za-z_$][\w$]{0,80})/) {
                                    copias += 1
                                    for q in c.palavras(String(m.1)) { if let igual = c.depois(q + m.1.utf8.count), c.nu[igual] == 61, let abre = c.depois(igual + 1), c.nu[abre] == 123, let f = c.par(abre) { ler((abre + 1)..<f, copiar: false); break } }
                                    continue
                                }
                                guard let m = t.prefixMatch(of: /["']?([\w$]{1,80})["']?\s{0,10}:\s{0,40}(?:[\w$]{1,40}\.)?([A-Za-z]\w{0,60})\s{0,10}\(/) else { continue }
                                let nu = c.nua(x), abre = c.primeira(40, em: x)
                                let escrito = abre.flatMap { a in c.par(a).flatMap { c.separar((a + 1)..<$0).first } }.flatMap(c.entreAspas).flatMap(valido)
                                let liga = nu.firstMatch(of: /\.references\s{0,10}\([^=]{0,60}=>\s{0,40}([\w$]{1,80})\s{0,40}\./).map { String($0.1) }
                                colunas.append((escrito ?? String(m.1), String(m.2), nu.contains(".primaryKey("), nu.contains(".notNull("), liga))
                            }
                        }
                        ler((chaves + 1)..<fim, copiar: true)
                        tipo = tipo ?? banco
                        achadas.append(Achada(nome: nome, lugar: i.lugar, linha: c.linha(p), colunas: colunas))
                    }
                }
            }
            for t in achadas { juntar(t.nome, t.colunas.map { .init($0.nome, $0.tipo, detalhe: detalhe(chave: $0.chave, obrigatorio: $0.obrigatoria, liga: $0.liga.map { variaveis[$0] ?? $0 })) }, t.lugar, t.linha) }
        }

        // MARK: Django

        mutating func django() {
            struct Modelo { let nome: String, bases: [String], colunas: [TabelaBanco.Coluna], modelo: Bool, fora: Bool, abstrato: Bool, lugar: String, linha: Int }
            var modelos: [Modelo] = []
            for i in itens where i.nome == "models.py" || i.nome.hasSuffix(".py") && ("/" + i.lugar.lowercased()).contains("/models/") {
                guard let b = abrir(i) else { continue }
                let c = CodigoLido(b, .python)
                for p in c.palavras("class") where p == 0 || c.nu[p - 1] == 10 {
                    guard modelos.count <= maximo else { mais = true; break }
                    guard let nome = c.palavra(c.depois(p + 5) ?? p), let q = c.depois(nome.upperBound), c.nu[q] == 40, let f = c.par(q) else { continue }
                    let bases = c.separar((q + 1)..<f).map { c.texto($0) }
                    // O corpo vai até a próxima linha que começa na margem.
                    var fim = f, colunas: [TabelaBanco.Coluna] = [], recuo: Int?, abstrato = false, fora = false
                    while let n = c.nu[fim...].firstIndex(of: 10) { fim = n + 1; if fim >= c.nu.count { break }; if ![32, 9, 10, 13].contains(c.nu[fim]) { break } }
                    var l = c.nu[f..<fim].firstIndex(of: 10).map { $0 + 1 } ?? fim
                    while l < fim {
                        let proxima = c.nu[l..<fim].firstIndex(of: 10).map { $0 + 1 } ?? fim
                        let comeco = c.nu[l..<proxima].firstIndex { ![32, 9, 10, 13].contains($0) }
                        guard let comeco else { l = proxima; continue }
                        if recuo == nil { recuo = comeco - l }
                        let t = c.texto(comeco..<min(proxima, comeco + 200))
                        if comeco - l > recuo! {
                            if t.wholeMatch(of: /abstract\s{0,5}=\s{0,5}True/) != nil { abstrato = true } else if t.wholeMatch(of: /(?:proxy\s{0,5}=\s{0,5}True|managed\s{0,5}=\s{0,5}False)/) != nil { fora = true }
                        } else if let m = t.prefixMatch(of: /([A-Za-z_]\w{0,80})\s{0,5}(?::[^=]{1,80})?=\s{0,5}(?:\w{1,40}\.)?([A-Z]\w{0,60}(?:Field|Key))\s{0,5}\(/), let abre = c.nu[comeco..<proxima].firstIndex(of: 40), let fecha = c.par(abre) {
                            let args = c.separar((abre + 1)..<fecha).prefix(40).map { c.texto($0) }
                            func diz(_ a: String) -> Bool { args.contains { $0.filter { $0 != " " } == a } }
                            var liga: String?
                            if ["ForeignKey", "OneToOneField", "ManyToManyField"].contains(m.2) {
                                let alvo = args.first { !$0.contains("=") } ?? args.first { $0.hasPrefix("to=") }.map { String($0.dropFirst(3)) } ?? ""
                                let limpo = alvo.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                                liga = limpo == "self" ? nome.nome : limpo.hasSuffix("AUTH_USER_MODEL") ? "usuários" : limpo.split(separator: ".").last.flatMap { valido(String($0)) }
                            }
                            let livre = diz("null=True") || diz("blank=True") || diz("auto_now=True") || diz("auto_now_add=True") || m.2 == "ManyToManyField"
                            colunas.append(.init(String(m.1), String(m.2), detalhe: detalhe(chave: diz("primary_key=True"), obrigatorio: !livre, liga: liga)))
                            // O parêntese pode fechar depois da classe: Python aceita uma linha na margem dentro dele.
                            l = fecha < fim ? c.nu[fecha..<fim].firstIndex(of: 10).map { $0 + 1 } ?? fim : fim; continue
                        }
                        l = proxima
                    }
                    modelos.append(Modelo(nome: nome.nome, bases: bases, colunas: colunas, modelo: bases.contains { $0 == "models.Model" || $0 == "Model" }, fora: fora, abstrato: abstrato, lugar: i.lugar, linha: c.linha(p)))
                }
            }
            let porNome = Dictionary(modelos.map { ($0.nome, $0) }, uniquingKeysWith: { a, _ in a })
            /// As colunas de uma base abstrata entram em quem a usa. Cada base conta uma vez: uma que herda de si mesma oito vezes as multiplicaria sem fim.
            func herdar(_ m: Modelo, _ fundo: Int, _ vistas: inout Set<String>, _ r: inout [TabelaBanco.Coluna]) {
                guard fundo <= 4 else { return }
                for b in m.bases.prefix(8) where r.count < maximoColunas {
                    guard let x = porNome[b], x.abstrato, vistas.insert(b).inserted else { continue }
                    herdar(x, fundo + 1, &vistas, &r); r += x.colunas.prefix(max(0, maximoColunas - r.count))
                }
            }
            for m in modelos where !m.abstrato && !m.fora {
                var vistas: Set<String> = [], colunas: [TabelaBanco.Coluna] = []
                herdar(m, 0, &vistas, &colunas); colunas += m.colunas.prefix(max(0, maximoColunas - colunas.count))
                if m.modelo || !colunas.isEmpty { juntar(m.nome, colunas, m.lugar, m.linha) }
            }
        }

        // MARK: Entity Framework

        mutating func entity() {
            struct Propriedade { let nome: String, tipo: String, chave: Bool, fora: Bool }
            struct Classe { let nome: String, base: String?, propriedades: [Propriedade], lugar: String, linha: Int }
            var conjuntos: [(tipo: String, nome: String, lugar: String, linha: Int)] = [], fontes: [(ArquivosProjeto.Item, [UInt8])] = []
            for i in itens where i.nome.hasSuffix(".cs") && !i.lugar.contains("/Migrations/") {
                guard let b = abrir(i) else { continue }
                fontes.append((i, b))
                guard b.tem(Array("DbSet<".utf8)) else { continue }
                let c = CodigoLido(b, .chaves)
                for p in c.palavras("DbSet") {
                    guard conjuntos.count <= maximo else { mais = true; break }
                    // "public DbSet<Cliente> Clientes { get; set; }" ou "=> Set<Cliente>()".
                    guard let m = c.nua(p..<min(p + 300, c.nu.count)).prefixMatch(of: /DbSet\s{0,5}<\s{0,5}(?:\w{1,80}\.){0,8}(\w{1,100})\s{0,5}\??>\??\s{1,20}(\w{1,100})\s{0,40}(?:\{|=)/) else { continue }
                    if !conjuntos.contains(where: { $0.tipo == m.1 }) { conjuntos.append((String(m.1), String(m.2), i.lugar, c.linha(p))) }
                }
            }
            guard !conjuntos.isEmpty else { return }
            let tabelaDe = Dictionary(conjuntos.map { ($0.tipo, $0.nome) }, uniquingKeysWith: { a, _ in a })
            var classes: [String: [Classe]] = [:], quantas = 0
            for (i, b) in fontes where b.tem(Array("class ".utf8)) || b.tem(Array("record ".utf8)) {
                if Task.isCancelled { mais = true; return }
                let c = CodigoLido(b, .chaves)
                for p in c.palavras("class") + c.palavras("record") {
                    guard quantas < 5000 else { mais = true; break }
                    guard let nome = c.palavra(c.depois(p + (c.nu[p] == 99 ? 5 : 6)) ?? p), let abre = c.nu[nome.upperBound..<min(nome.upperBound + 2000, c.nu.count)].firstIndex(where: { $0 == 123 || $0 == 59 }), c.nu[abre] == 123, let fim = c.par(abre) else { continue }
                    let base = c.nua(nome.upperBound..<min(abre, nome.upperBound + 300)).firstMatch(of: /:\s{0,20}(?:\w{1,80}\.){0,8}(\w{1,100})/).map { String($0.1) }
                    var props: [Propriedade] = [], de = abre + 1, q = de
                    while q < fim {
                        switch c.nu[q] {
                        case 40, 91: q = (c.par(q) ?? fim) + 1
                        case 59: q += 1; de = q
                        case 123:
                            let f = c.par(q) ?? fim, corpo = c.nua((q + 1)..<max(q + 1, min(f, q + 300)))
                            if corpo.contains("get"), corpo.contains("set") || corpo.contains("init"), let x = propriedade(c, de..<q) { props.append(Propriedade(nome: x.nome, tipo: x.tipo, chave: x.chave, fora: x.fora)) }
                            q = f + 1; de = q
                            // Valor inicial: "{ get; set; } = "";".
                            if let n = c.depois(q), n < fim, c.nu[n] == 61 { while q < fim, c.nu[q] != 59 { q = [40, 91, 123].contains(c.nu[q]) ? (c.par(q) ?? fim) + 1 : q + 1 }; q += 1; de = q }
                        default: q += 1
                        }
                    }
                    quantas += 1
                    classes[nome.nome, default: []].append(Classe(nome: nome.nome, base: base, propriedades: props, lugar: i.lugar, linha: c.linha(p)))
                }
            }
            for s in conjuntos {
                // O mesmo nome pode existir no contrato da API: vale a classe mais perto do contexto.
                func perto(_ c: Classe) -> Int { zip(c.lugar.split(separator: "/"), s.lugar.split(separator: "/")).prefix { $0 == $1 }.count }
                func escolher(_ nome: String) -> Classe? { classes[nome]?.max { perto($0) < perto($1) } }
                guard let classe = escolher(s.tipo) else { juntar(s.nome, [], s.lugar, s.linha); continue }
                var props = classe.propriedades, base = classe.base, vistas: Set<String> = [classe.nome]
                while let b = base, vistas.insert(b).inserted, vistas.count < 6, let x = escolher(b) { props = x.propriedades + props; base = x.base }
                props.removeAll(where: \.fora)
                func alvo(_ p: Propriedade) -> String? { tabelaDe[p.tipo.replacingOccurrences(of: "?", with: "")] }
                /// Uma propriedade do tipo de outra tabela não é coluna: a coluna é a que guarda o número dela.
                let ligacoes = Dictionary(props.compactMap { p in alvo(p).map { (p.nome + "Id", $0) } }, uniquingKeysWith: { a, _ in a })
                let colunas = props.filter { p in
                    alvo(p) == nil && p.tipo.wholeMatch(of: /\w{1,40}<\s{0,3}(\w{1,100})\s{0,3}>\??/).map { tabelaDe[String($0.1)] == nil } ?? true
                }.map { p in
                    TabelaBanco.Coluna(p.nome, p.tipo.replacingOccurrences(of: "?", with: ""), detalhe: detalhe(chave: p.chave || p.nome == "Id" || p.nome == s.tipo + "Id", obrigatorio: !p.tipo.hasSuffix("?"), liga: ligacoes[p.nome] ?? (p.nome.hasSuffix("Id") ? tabelaDe[String(p.nome.dropLast(2))] : nil)))
                }
                juntar(s.nome, colunas, classe.lugar, classe.linha)
            }
        }
        /// O que vem antes de `{ get; set; }`: atributos, modificadores, tipo e nome.
        private func propriedade(_ c: CodigoLido, _ r: Range<Int>) -> (nome: String, tipo: String, chave: Bool, fora: Bool)? {
            var q = r.lowerBound, atributos = ""
            while let n = c.depois(q), n < r.upperBound, c.nu[n] == 91, let f = c.par(n), f < r.upperBound { atributos += c.nua(n..<(f + 1)); q = f + 1 }
            var partes = c.nua(q..<r.upperBound).split { $0.isWhitespace }.map(String.init)
            let modificadores: Set<String> = ["public", "required", "virtual", "override", "new", "sealed", "abstract", "partial"], ditos = Set(partes.prefix { modificadores.contains($0) })
            partes.removeFirst(partes.prefix { modificadores.contains($0) }.count)
            guard ditos.contains("public"), partes.count >= 2, let nome = partes.last, nome.wholeMatch(of: /\w{1,100}/) != nil else { return nil }
            let tipo = partes.dropLast().joined(separator: " ")
            guard tipo.wholeMatch(of: /[\w.<>,\[\]? ]{1,100}/) != nil, partes.first != "static" else { return nil }
            return (nome, tipo, atributos.contains(/\[\s{0,5}Key\b/), atributos.contains("NotMapped"))
        }

        // MARK: Prisma

        mutating func prisma() {
            for i in itens where i.nome.hasSuffix(".prisma") {
                guard let b = abrir(i) else { continue }
                let c = CodigoLido(b, .chaves)
                if tipo == nil, let p = c.palavras("datasource").first, let abre = c.primeira(123, em: p..<c.nu.count), let f = c.par(abre),
                   let m = c.texto(abre..<f, ate: 2000).firstMatch(of: /provider\s{0,20}=\s{0,20}"(\w{1,30})"/) {
                    tipo = ["postgresql": "PostgreSQL", "postgres": "PostgreSQL", "mysql": "MySQL", "sqlite": "SQLite", "sqlserver": "SQL Server", "mongodb": "MongoDB", "cockroachdb": "CockroachDB"][String(m.1)]
                }
                // Um modelo não fica dentro de outro.
                var passou = 0
                let modelos = c.palavras("model").compactMap { p -> (String, Int, Range<Int>)? in
                    guard p >= passou, let nome = c.palavra(c.depois(p + 5) ?? p), let abre = c.depois(nome.upperBound), c.nu[abre] == 123, let f = c.par(abre) else { return nil }
                    passou = f; return (nome.nome, c.linha(p), (abre + 1)..<f)
                }
                let nomes = Set(modelos.map(\.0))
                for (nome, linha, r) in modelos.prefix(maximo + 1) {
                    var campos: [(nome: String, tipo: String, resto: String)] = [], ligacoes: [String: String] = [:]
                    for l in c.nu[r].split(separator: 10, maxSplits: 1000).prefix(1000) {
                        guard let m = String(decoding: l.prefix(500), as: UTF8.self).trimmingCharacters(in: .whitespaces).wholeMatch(of: /(\w{1,80})\s{1,60}(\w{1,80}(?:\[\])?\??)(.{0,400})/) else { continue }
                        let base = String(m.2).replacingOccurrences(of: "?", with: "").replacingOccurrences(of: "[]", with: "")
                        if nomes.contains(base) {
                            if let f = m.3.firstMatch(of: /fields:\s{0,5}\[\s{0,5}(\w{1,80})\s{0,5}\]/) { ligacoes[String(f.1)] = base }
                        } else { campos.append((String(m.1), String(m.2), String(m.3))) }
                    }
                    juntar(nome, campos.map { .init($0.nome, $0.tipo.replacingOccurrences(of: "?", with: ""), detalhe: detalhe(chave: $0.resto.contains(/@id\b/), obrigatorio: !$0.tipo.hasSuffix("?"), liga: ligacoes[$0.nome])) }, i.lugar, linha)
                }
            }
        }

        // MARK: SQL

        /// Primeiro os arquivos `.sql`; sem nenhum, o SQL escrito dentro do código.
        mutating func sql() {
            var nomes: Set<String> = []
            for i in itens where i.nome.hasSuffix(".sql") {
                guard let b = abrir(i) else { continue }
                let c = CodigoLido(b, .sql)
                for p in c.palavras("create", semCaixa: true) { if let t = tabela(c, p), nomes.insert(t.nome.lowercased()).inserted { juntar(t.nome, t.colunas, i.lugar, c.linha(p)) } }
            }
            guard tabelas.isEmpty else { return }
            let extensoes: Set<String> = ["js", "mjs", "cjs", "ts", "mts", "py", "go", "rb", "php", "cs", "java", "kt", "rs", "swift"]
            var tentativas = 0
            for i in itens where extensoes.contains((i.nome as NSString).pathExtension) {
                guard let b = abrir(i) else { continue }
                let menor = b.map { (65...90).contains($0) ? $0 + 32 : $0 }
                var de = 0, linha = 1, contado = 0
                while tabelas.count <= maximo, let p = menor.achar(Array("create table".utf8), de: de) {
                    de = p + 12; tentativas += 1
                    guard tentativas <= maximo * 2 else { mais = true; return }
                    let perto = menor[max(0, p - 200)..<p], antes = String(decoding: perto[(perto.lastIndex(of: 10).map { $0 + 1 } ?? perto.startIndex)...], as: UTF8.self).trimmingCharacters(in: .whitespaces)
                    if ["//", "*", "/*", "#", "--"].contains(where: antes.hasPrefix) { continue }
                    // Só um pedaço: o resto do arquivo é outra linguagem, com outras aspas.
                    let c = CodigoLido(Array(b[p..<min(p + 16_384, b.count)]), .sql)
                    guard let t = tabela(c, 0), nomes.insert(t.nome.lowercased()).inserted else { continue }
                    for x in b[contado..<p] where x == 10 { linha += 1 }
                    contado = p
                    juntar(t.nome, t.colunas, i.lugar, linha)
                    if tipo == nil { tipo = menor.tem(Array("sqlite".utf8)) ? "SQLite" : nil }
                }
            }
        }
        /// `p` é onde está o "create".
        private func tabela(_ c: CodigoLido, _ p: Int) -> (nome: String, colunas: [TabelaBanco.Coluna])? {
            var q = p + 6, palavras = 0
            while palavras < 5, let n = c.depois(q), let w = c.palavra(n) {
                q = w.upperBound; palavras += 1
                let k = w.nome.lowercased()
                if k == "table" { break }
                // Tabela temporária não fica no banco, e a virtual é de um módulo.
                guard ["or", "replace", "global", "unlogged"].contains(k) else { return nil }
            }
            // O nome pode ter o esquema antes: "public"."clientes".
            guard let inicio = c.depois(q), let abre = c.primeira(40, em: inicio..<min(inicio + 400, c.nu.count)), let fecha = c.par(abre) else { return nil }
            var nomes = Self.pecas(c.texto(inicio..<abre)); if nomes.prefix(3).map({ $0.lowercased() }) == ["if", "not", "exists"] { nomes.removeFirst(3) }
            guard nomes.count == 1 || nomes.count == 3 && nomes[1] == ".", let nome = nomes.last.flatMap(Self.semAspas) else { return nil }

            var colunas: [(nome: String, tipo: String, chave: Bool, obrigatoria: Bool, liga: String?)] = [], chaves: Set<String> = [], ligacoes: [String: String] = [:]
            for r in c.separar((abre + 1)..<fecha).prefix(maximoColunas * 2) {
                let t = Self.pecas(c.nua(r)), k = t.map { $0.lowercased() }
                guard let primeira = t.first else { continue }
                if Self.restricao(k) {
                    func entre(_ i: Int) -> [String] { i < t.count && t[i].hasPrefix("(") ? t[i].dropFirst().dropLast().split(separator: ",").compactMap { Self.semAspas($0.trimmingCharacters(in: .whitespaces))?.lowercased() } : [] }
                    if let i = k.firstIndex(of: "primary") { chaves.formUnion(entre(i + 2)) }
                    if let i = k.firstIndex(of: "foreign"), let ref = k.firstIndex(of: "references"), let alvo = Self.alvo(t, ref) {
                        // Numa ligação de várias colunas, a que aponta para o registro é a do "id"; as outras só o prendem à mesma conta.
                        let daqui = entre(i + 2), la = entre(ref + 1 + alvo.pecas)
                        for (n, x) in daqui.enumerated() where daqui.count == 1 || n < la.count && la[n] == "id" { ligacoes[x] = alvo.nome }
                    }
                    continue
                }
                guard let nome = Self.semAspas(primeira) else { continue }
                let fim = k.indices.dropFirst().first { Self.depoisDoTipo.contains(k[$0]) || k[$0] == "character" && $0 + 1 < k.count && k[$0 + 1] == "set" } ?? k.count
                var tipo = ""
                for x in t[1..<fim] { if x.hasPrefix("(") || x.hasPrefix("[") { if !x.contains("'") { tipo += x } } else { tipo += (tipo.isEmpty ? "" : " ") + x } }
                guard tipo.isEmpty || tipo.wholeMatch(of: /[\p{L}"][\w\s().,\[\]"]{0,79}/) != nil else { continue }
                colunas.append((nome, tipo, k.contains("primary"), zip(k, k.dropFirst()).contains { $0 == ("not", "null") }, k.firstIndex(of: "references").flatMap { Self.alvo(t, $0)?.nome }))
            }
            guard !colunas.isEmpty else { return nil }
            return (nome, colunas.map { x in let n = x.nome.lowercased(); return .init(x.nome, x.tipo, detalhe: detalhe(chave: x.chave || chaves.contains(n), obrigatorio: x.obrigatoria, liga: x.liga ?? ligacoes[n])) })
        }
        private static let depoisDoTipo: Set<String> = ["not", "null", "primary", "references", "default", "unique", "check", "collate", "generated", "constraint", "autoincrement", "auto_increment", "comment", "on", "as", "identity", "encode", "key", "invisible", "virtual", "stored"]
        /// "PRIMARY KEY (a, b)" não é coluna, mas "key TEXT" é.
        private static func restricao(_ k: [String]) -> Bool {
            switch k[0] {
            case "constraint": true
            case "primary", "foreign": k.count > 1 && k[1] == "key"
            case "check", "unique", "exclude": k.count > 1 && (k[1].hasPrefix("(") || ["key", "index", "using", "nulls"].contains(k[1]) || k.count > 2 && k[2].hasPrefix("(") && !tipos.contains(k[1]))
            case "key", "index", "fulltext", "spatial": k.count > 1 && (k[1].hasPrefix("(") || !tipos.contains(k[1]) && k.contains { $0.hasPrefix("(") })
            case "like", "period": k.count > 1 && !tipos.contains(k[1])
            default: false
            }
        }
        private static let tipos: Set<String> = ["text", "varchar", "char", "character", "nvarchar", "int", "integer", "bigint", "smallint", "tinyint", "blob", "bytea", "uuid", "boolean", "bool", "date", "time", "timestamp", "timestamptz", "datetime", "numeric", "decimal", "real", "float", "double", "json", "jsonb", "varbinary", "binary", "serial", "bigserial"]
        /// Para onde vai o "references", e em quantas peças isso está escrito.
        private static func alvo(_ t: [String], _ ref: Int) -> (nome: String, pecas: Int)? {
            guard ref + 1 < t.count else { return nil }
            let comEsquema = ref + 3 < t.count && t[ref + 2] == "."
            return semAspas(t[ref + (comEsquema ? 3 : 1)]).map { ($0, comEsquema ? 3 : 1) }
        }
        private static func semAspas(_ t: String) -> String? {
            guard let c = t.first else { return nil }
            return valido("\"`[".contains(c) ? String(t.dropFirst().dropLast()) : t)
        }
        /// Palavras, nomes entre aspas, parênteses inteiros e sinais soltos.
        private static func pecas(_ t: String) -> [String] {
            var r: [String] = [], b = Array(t.utf8)[...]
            while let c = b.first, r.count < 60 {
                if c <= 32 { b = b.dropFirst(); continue }
                var n = 1
                if CodigoLido.deNome(c) { n = b.prefix(while: CodigoLido.deNome).count }
                else if c == 34 || c == 96 { n = (b.dropFirst().firstIndex(of: c).map { $0 - b.startIndex } ?? b.count - 1) + 1 }
                else if c == 40 || c == 91 {
                    var abertas = 0; n = b.count
                    for (i, x) in b.enumerated() { if x == c { abertas += 1 } else if x == (c == 40 ? 41 : 93) { abertas -= 1; if abertas == 0 { n = i + 1; break } } }
                }
                r.append(String(decoding: b.prefix(n), as: UTF8.self)); b = b.dropFirst(n)
            }
            return r
        }
    }

    private static func detalhe(chave: Bool = false, obrigatorio: Bool = false, liga: String? = nil) -> String? {
        let r = [chave ? "chave" : obrigatorio ? "obrigatório" : nil, liga.map { "liga em \($0)" }].compactMap { $0 }
        return r.isEmpty ? nil : r.joined(separator: ", ")
    }
    /// Um nome que dá para mostrar: o que vem de um projeto baixado pode ter de tudo.
    private static func valido(_ t: String) -> String? { t.wholeMatch(of: /[\p{L}\p{N}_$][\p{L}\p{N}_$ .\-]{0,99}/) == nil ? nil : t }
}

/// Um código sem comentários e com os textos apagados, para achar nomes e o par de cada parêntese sem entender a linguagem inteira.
struct CodigoLido {
    /// `chaves` serve para JavaScript, TypeScript, C#, Prisma e JSON com comentários.
    enum Estilo { case chaves, python, sql }
    /// `limpo` só perde os comentários; `nu` perde também o que está entre aspas. Os dois têm o tamanho e as linhas do original.
    private(set) var limpo: [UInt8], nu: [UInt8]
    private var pares: [Int32], quebras: [Int] = []

    init(_ b: [UInt8], _ estilo: Estilo) {
        limpo = b; nu = b; pares = [Int32](repeating: -1, count: b.count)
        let n = b.count; var i = 0, abertos: [Int] = []
        func apagar(_ r: Range<Int>, _ v: inout [UInt8]) { for j in r where v[j] != 10 { v[j] = 32 } }
        func ate(_ t: [UInt8], _ de: Int) -> Int { b.achar(t, de: de) ?? n }
        while i < n {
            let c = b[i], d = i + 1 < n ? b[i + 1] : 0
            if estilo == .chaves && c == 47 && d == 47 || estilo == .python && c == 35 || estilo == .sql && c == 45 && d == 45 {
                let f = ate([10], i); apagar(i..<f, &limpo); apagar(i..<f, &nu); i = f
            } else if estilo != .python, c == 47, d == 42 {
                let f = min(n, ate([42, 47], i + 2) + 2); apagar(i..<f, &limpo); apagar(i..<f, &nu); i = f
            } else if estilo == .sql, c == 36, let f = Self.cifrao(b, i) {
                // $$ corpo de uma função $$
                let marca = Array(b[i..<f]), g = ate(marca, f); apagar(f..<g, &nu); i = min(n, g + marca.count)
            } else if c == 39 || estilo != .sql && c == 34 || estilo == .chaves && c == 96 {
                let tres = estilo != .sql && c != 96 && d == c && i + 2 < n && b[i + 2] == c && (estilo == .python || c == 34)
                if tres {
                    let f = ate([c, c, c], i + 3); apagar(min(i + 3, f)..<f, &nu); i = min(n, f + 3); continue
                }
                var j = i + 1
                // Aspas que não fecham na mesma linha eram outra coisa: um apóstrofo, uma expressão regular.
                while j < n, b[j] != c, !(b[j] == 10 && c != 96 && estilo != .sql) { j += b[j] == 92 && estilo != .sql ? 2 : 1 }
                j = min(j, n); apagar((i + 1)..<max(i + 1, j), &nu); i = j < n && b[j] == 10 && c != 96 && estilo != .sql ? j : j + 1
            } else if estilo == .sql, c == 34 || c == 96 {
                let f = b[(i + 1)...].firstIndex { $0 == c || $0 == 10 } ?? n; i = f + 1
            } else {
                if c == 40 || c == 91 || c == 123 { abertos.append(i) }
                else if c == 41 || c == 93 || c == 125 {
                    let abre: UInt8 = c == 41 ? 40 : c == 93 ? 91 : 123
                    // Um que sobrou aberto não pode desfazer o par dos de fora.
                    if let k = abertos.suffix(200).lastIndex(where: { b[$0] == abre }) { pares[abertos[k]] = Int32(i); abertos.removeSubrange(k...) }
                }
                i += 1
            }
        }
        for (i, x) in b.enumerated() where x == 10 { quebras.append(i) }
    }
    private static func cifrao(_ b: [UInt8], _ i: Int) -> Int? {
        var j = i + 1
        while j < b.count, j - i < 40, deNome(b[j]), b[j] != 36 { j += 1 }
        return j < b.count && b[j] == 36 ? j + 1 : nil
    }

    static func deNome(_ c: UInt8) -> Bool { (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || c == 95 || c == 36 || c >= 128 }
    /// A primeira linha é 1.
    func linha(_ p: Int) -> Int {
        var a = 0, b = quebras.count
        while a < b { let m = (a + b) / 2; if quebras[m] < p { a = m + 1 } else { b = m } }
        return a + 1
    }
    /// Onde fecha o que abre em `p`.
    func par(_ p: Int) -> Int? { nu.indices.contains(p) && pares[p] > 0 ? Int(pares[p]) : nil }
    /// O primeiro caractere que não é espaço a partir de `p`.
    func depois(_ p: Int) -> Int? {
        var i = max(0, p)
        while i < nu.count, nu[i] <= 32 { i += 1 }
        return i < nu.count ? i : nil
    }
    func palavra(_ p: Int) -> (nome: String, upperBound: Int)? {
        var f = p
        while f < nu.count, Self.deNome(nu[f]), f - p <= 120 { f += 1 }
        return f > p && f - p <= 120 ? (String(decoding: nu[p..<f], as: UTF8.self), f) : nil
    }
    /// Onde a palavra aparece inteira, fora de textos e comentários.
    func palavras(_ t: String, semCaixa: Bool = false) -> [Int] {
        let a = Array(t.utf8), fonte = semCaixa ? nu.map { (65...90).contains($0) ? $0 + 32 : $0 } : nu
        var r: [Int] = [], de = 0
        while r.count < 5000, let p = fonte.achar(a, de: de) {
            de = p + a.count
            if p == 0 || !Self.deNome(fonte[p - 1]), de == fonte.count || !Self.deNome(fonte[de]) { r.append(p) }
        }
        return r
    }
    /// O primeiro `c` do trecho, fora de textos.
    func primeira(_ c: UInt8, em r: Range<Int>) -> Int? { nu[r].firstIndex(of: c) }
    /// Divide nas vírgulas que não estão dentro de outro parêntese.
    func separar(_ r: Range<Int>) -> [Range<Int>] {
        var partes: [Range<Int>] = [], de = r.lowerBound, i = de
        while i < r.upperBound {
            if nu[i] == 44 { partes.append(de..<i); de = i + 1; i = de } else { i = max(i, par(i) ?? i) + 1 }
        }
        if de < r.upperBound { partes.append(de..<r.upperBound) }
        return partes.filter { p in limpo[p].contains { $0 > 32 } }
    }
    func texto(_ r: Range<Int>, ate limite: Int = 600) -> String { Self.aparar(limpo[r], limite) }
    func nua(_ r: Range<Int>, ate limite: Int = 1200) -> String { Self.aparar(nu[r], limite) }
    private static func aparar(_ s: ArraySlice<UInt8>, _ limite: Int) -> String { String(decoding: s.drop { $0 <= 32 }.prefix(limite), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    /// O texto de um trecho que é só um nome entre aspas.
    func entreAspas(_ r: Range<Int>) -> String? {
        let t = texto(r)
        guard let c = t.first, "\"'`".contains(c), t.count > 2, t.last == c else { return nil }
        let d = String(t.dropFirst().dropLast()); return d.contains(c) ? nil : d
    }
}
