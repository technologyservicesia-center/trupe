import Foundation

/// Uma coluna de uma linha, para o formulário.
public struct CampoBanco: Sendable, Equatable, Identifiable {
    public enum Valor: Sendable, Equatable {
        case vazio, texto(String), numero(String)
        /// Existe, mas não dá para mudar por aqui: "um arquivo de 3 bytes".
        case fora(String)
        /// Uma senha guardada: dá para trocar, não para ver.
        case oculto
    }
    public var id: String { nome }
    public let nome: String, tipo: String, detalhe: String?, valor: Valor
    /// `calculado`: o próprio banco preenche. `padrao`: o que ele põe quando nada é escrito.
    public let chave: Bool, obrigatorio: Bool, calculado: Bool, secreto: Bool, padrao: String?
    /// A coluna foi criada para guardar números.
    public let numerica: Bool
    /// A regra do próprio SQLite, pelo nome do tipo. Datas também entram em "numeric", mas são texto: ficam de fora.
    static func guardaNumero(_ tipo: String) -> Bool {
        let t = tipo.uppercased()
        if t.contains("INT") { return true }
        if ["CHAR", "CLOB", "TEXT", "BLOB"].contains(where: t.contains) { return false }
        return ["REAL", "FLOA", "DOUB", "NUMERIC", "DECIMAL"].contains(where: t.contains)
    }
}
/// A linha inteira como estava no banco. `marca` muda se qualquer coluna mudar, mesmo as que não aparecem.
public struct LinhaBanco: Sendable, Equatable {
    public let campos: [CampoBanco], marca: String
    /// O que a pessoa precisa saber antes de gravar nesta tabela.
    public var aviso: String?
}

/// O que o formulário pede a um banco, seja um arquivo do projeto ou um container.
public protocol LinhasDoBanco: Sendable {
    /// Uma linha nova, ainda sem nenhum valor.
    func modelo(_ tabela: String) async throws -> LinhaBanco
    func linha(_ tabela: String, _ chave: String) async throws -> LinhaBanco
    func incluir(_ tabela: String, _ valores: [String: String?], esperadas: Int) async throws -> String
    func alterar(_ tabela: String, _ chave: String, era: LinhaBanco, para: [String: String?], esperadas: Int) async throws
    func excluir(_ tabela: String, _ chave: String, era: LinhaBanco, esperadas: Int) async throws
}

/// O resultado de uma consulta que só lê. Com vários comandos, é o do último.
public struct RespostaSQL: Sendable, Equatable { public let pagina: PaginaBanco, mais: Bool, comandos: Int }
/// O que uma consulta mudaria, medido numa cópia que já foi apagada.
public struct EfeitoSQL: Sendable, Equatable {
    public struct Tabela: Sendable, Equatable { public let nome: String, linhas: Int }
    /// `linhas` conta também as que o banco muda sozinho, por ligação ou gatilho. `grava` é falso quando nada mudaria.
    public let linhas: Int, estrutura: Bool, grava: Bool, saem: [Tabela], entram: [String]
    /// Pede para trocar a linha que repetir um valor: a antiga sai sem ser contada.
    public var troca = false
    /// As tabelas que ficam com menos linhas, e quantas. Uma linha trocada por outra (`REPLACE`) o SQLite tira sem contar.
    public var menos: [Tabela] = []
    /// Como as tabelas ficariam, resumido. Na segunda vez, tem de dar no mesmo.
    var resumo: String?
    /// Parte do que foi pedido já foi feita e não se desfaz: com o sim, será feita de novo.
    public var naHora = false
}
public enum Ensaio: Sendable, Equatable { case leitura(RespostaSQL), muda(EfeitoSQL) }

/// Muda os dados de um banco SQLite do projeto. Quem chama já perguntou à pessoa e já fez a cópia (`CopiaBanco`).
/// Nada do que ela digita vira comando: os valores vão em hexadecimal, e os nomes saem da lista que o próprio banco devolveu.
public struct GravacaoSQLite: LinhasDoBanco {
    let consulta: ConsultaSQLite, copias: URL
    /// Quanto cabe ainda no disco de uma pasta. Os testes trocam.
    let livre: @Sendable (URL) -> Int64
    static let maximoLinhas = 1000, maximoLetras = 20_000

    /// `pasta` deve ser uma pasta vazia, e `copias`, a das cópias na pasta de dados do app: nunca as do projeto.
    public init(arquivo: URL, dentroDe projeto: URL, pasta: URL, copias: URL) { self.init(ConsultaSQLite(arquivo: arquivo, dentroDe: projeto, pasta: pasta), copias) }
    init(_ consulta: ConsultaSQLite, _ copias: URL, livre: @escaping @Sendable (URL) -> Int64 = Self.livreNoDisco) { self.consulta = consulta; self.copias = copias; self.livre = livre }

    /// O arquivo está em modo WAL e tem gravações ao lado dele: dois sistemas que não enxergam as travas um do outro poderiam estragá-lo.
    public var comWAL: Bool {
        var s = stat(); guard let c = try? ArquivoTexto.real(consulta.arquivo, dentroDe: consulta.projeto) else { return false }
        return lstat(c + "-wal", &s) == 0
    }

    // MARK: uma linha

    /// Uma linha nova, ainda sem nenhum valor.
    public func modelo(_ tabela: String) async throws -> LinhaBanco {
        let (banco, lugar) = try consulta.abrir(), t = try await achar(tabela, banco, lugar)
        return LinhaBanco(campos: t.tabela.colunas.indices.map { Self.campo(t, $0, .vazio) }, marca: "")
    }
    /// A linha com os textos inteiros. `chave` é o número interno, de `PaginaBanco.chaves`.
    public func linha(_ tabela: String, _ chave: String) async throws -> LinhaBanco {
        let (banco, lugar) = try consulta.abrir(), t = try await achar(tabela, banco, lugar), onde = try Self.onde(t, chave), l = Self.maximoLetras
        let campos = t.tabela.colunas.enumerated().flatMap { i, c -> [String] in
            let n = ConsultaSQLite.nome(c.nome)
            guard !ConsultaSQLite.esconde(c, entre: t.tabela.colunas) else { return ["typeof(\(n)) AS t\(i)"] }
            // Um texto com byte zero sairia cortado, e gravá-lo de volta perderia o resto.
            return ["CASE WHEN typeof(\(n)) = 'text' AND instr(CAST(\(n) AS BLOB), x'00') THEN 'blob' ELSE typeof(\(n)) END AS t\(i)", "CASE typeof(\(n)) WHEN 'blob' THEN NULL ELSE substr(CAST(\(n) AS TEXT), 1, \(l + 1)) END AS v\(i)", "CAST(length(CAST(\(n) AS BLOB)) AS TEXT) AS n\(i)"]
        }
        guard let r = try await consulta.rodar(banco, "SELECT \(Self.marca(t)) AS marca, \(campos.joined(separator: ", ")) FROM \(ConsultaSQLite.nome(tabela)) WHERE \(onde);", como: [[String: String?]].self)?.first else { throw ErroBanco.mudou }
        return LinhaBanco(campos: t.tabela.colunas.indices.map { i in
            let tipo = (r["t\(i)"] ?? nil) ?? "null", v = (r["v\(i)"] ?? nil) ?? "", bytes = Int((r["n\(i)"] ?? nil) ?? "") ?? 0
            let valor: CampoBanco.Valor = switch tipo {
            case "null": .vazio
            case _ where ConsultaSQLite.esconde(t.tabela.colunas[i], entre: t.tabela.colunas): .oculto
            case "blob": .fora("um arquivo de \(bytes == 1 ? "1 byte" : "\(bytes) bytes")")
            case "text": v.unicodeScalars.count > l ? .fora("um texto comprido demais para mudar aqui") : v.unicodeScalars.contains("\u{FFFD}") ? .fora("um texto com letras que não abrem aqui") : .texto(v)
            default: .numero(v)
            }
            return Self.campo(t, i, valor)
        }, marca: (r["marca"] ?? nil) ?? "")
    }
    /// Só as colunas escritas; as outras ficam com o que o banco põe sozinho. Devolve o número interno da linha nova.
    @discardableResult public func incluir(_ tabela: String, _ valores: [String: String?], esperadas: Int = 1) async throws -> String {
        let (banco, t) = try await gravavel(tabela), v = try Self.escritos(t, valores), nome = ConsultaSQLite.nome(tabela), ou = try await semTrocar(tabela)
        return try await transacao(banco, v.isEmpty ? "INSERT \(ou)INTO main.\(nome) DEFAULT VALUES" : "INSERT \(ou)INTO main.\(nome)(\(v.map(\.nome).joined(separator: ", "))) VALUES (\(v.map(\.valor).joined(separator: ", ")))", esperadas).numero
    }
    /// Uma tabela pode mandar trocar a linha repetida (`ON CONFLICT REPLACE`), e o SQLite apagaria a outra sem contar nem avisar.
    /// Só nela: escrito no comando, o `OR ABORT` vale também dentro dos gatilhos, e quebraria os que trocam de propósito.
    private func semTrocar(_ tabela: String) async throws -> String {
        struct Quantas: Decodable { let n: Int }
        let t = tabela.replacingOccurrences(of: "'", with: "''")
        return try await consulta.rodar(consulta.abrir().banco, "SELECT count(*) AS n FROM main.sqlite_schema WHERE type = 'table' AND name = '\(t)' AND sql LIKE '%conflict%';", como: [Quantas].self)?.first?.n == 0 ? "" : "OR ABORT "
    }
    /// `era` é a linha como a pessoa viu. Se mudou por fora, nada é gravado.
    public func alterar(_ tabela: String, _ chave: String, era: LinhaBanco, para: [String: String?], esperadas: Int = 1) async throws {
        let (banco, t) = try await gravavel(tabela), v = try Self.escritos(t, para, era), onde = try Self.onde(t, chave, era)
        guard !v.isEmpty else { return }
        _ = try await transacao(banco, "UPDATE \(try await semTrocar(tabela))main.\(ConsultaSQLite.nome(tabela)) SET \(v.map { "\($0.nome) = \($0.valor)" }.joined(separator: ", ")) WHERE \(onde)", esperadas)
    }
    public func excluir(_ tabela: String, _ chave: String, era: LinhaBanco, esperadas: Int = 1) async throws {
        let (banco, t) = try await gravavel(tabela), onde = try Self.onde(t, chave, era)
        _ = try await transacao(banco, "DELETE FROM main.\(ConsultaSQLite.nome(tabela)) WHERE \(onde)", esperadas)
    }

    private func gravavel(_ tabela: String) async throws -> (String, ConsultaSQLite.Achada) {
        let (gravar, lugar) = try consulta.abrir(gravando: true)
        return (gravar, try await achar(tabela, consulta.abrir().banco, lugar))
    }
    private func achar(_ tabela: String, _ banco: String, _ lugar: String) async throws -> ConsultaSQLite.Achada {
        guard let t = try await consulta.listar(banco, lugar).first(where: { $0.tabela.nome == tabela }) else { throw ErroBanco.semTabela }
        return t
    }
    private static func campo(_ t: ConsultaSQLite.Achada, _ i: Int, _ v: CampoBanco.Valor) -> CampoBanco {
        let c = t.tabela.colunas[i], d = t.detalhes[i], secreto = ConsultaSQLite.esconde(c, entre: t.tabela.colunas)
        return CampoBanco(nome: c.nome, tipo: c.tipo, detalhe: c.detalhe, valor: v, chave: d.chave, obrigatorio: d.obrigatoria, calculado: d.calculada, secreto: secreto, padrao: secreto ? d.padrao.map { _ in ConsultaSQLite.oculto } : d.padrao, numerica: CampoBanco.guardaNumero(c.tipo))
    }
    /// A soma da linha inteira, com o tipo de cada valor. A senha entra nela, mas não sai do banco.
    private static func marca(_ t: ConsultaSQLite.Achada) -> String { "hex(sha3(\(t.tabela.colunas.map { "quote(\(ConsultaSQLite.nome($0.nome)))" }.joined(separator: " || '|' || ")), 256))" }
    private static func onde(_ t: ConsultaSQLite.Achada, _ chave: String, _ era: LinhaBanco? = nil) throws -> String {
        guard let numero = t.numero else { throw ErroBanco.soVer }
        guard let n = Int64(chave) else { throw ErroBanco.mudou }
        guard let era else { return "\(numero) = \(n)" }
        guard era.marca.count == 64, era.marca.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }) else { throw ErroBanco.mudou }
        return "\(numero) = \(n) AND \(marca(t)) = '\(era.marca)'"
    }
    /// Só colunas que o banco listou e que dá para escrever, cada uma com o valor em hexadecimal.
    private static func escritos(_ t: ConsultaSQLite.Achada, _ v: [String: String?], _ era: LinhaBanco? = nil) throws -> [(nome: String, valor: String)] {
        guard t.numero != nil else { throw ErroBanco.soVer }
        guard v.keys.allSatisfy({ k in t.tabela.colunas.contains { $0.nome == k } }) else { throw ErroBanco.semTabela }
        return try t.tabela.colunas.enumerated().compactMap { i, c in
            guard let novo = v[c.nome], !t.detalhes[i].calculada else { return nil }
            guard let novo else { return (ConsultaSQLite.nome(c.nome), "NULL") }
            guard !novo.utf8.contains(0) else { throw ErroBanco.recusou("O texto de “\(c.nome)” tem um caractere invisível que o banco não aceita.") }
            let texto = "CAST(x'\(novo.utf8.map { String(format: "%02x", $0) }.joined())' AS TEXT)"
            // Numa coluna sem tipo, o SQLite guarda do jeito que chega: o que era número continua número.
            if case .numero? = era?.campos.first(where: { $0.nome == c.nome })?.valor, eNumero(novo) { return (ConsultaSQLite.nome(c.nome), "CAST(\(texto) AS NUMERIC)") }
            return (ConsultaSQLite.nome(c.nome), texto)
        }
    }
    public static func eNumero(_ t: String) -> Bool { t.wholeMatch(of: /[-+]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][-+]?[0-9]+)?/) != nil }

    // MARK: a consulta da pessoa

    /// O que o modo seguro do `sqlite3` deixa passar: `fsdir` lê qualquer arquivo do Mac; `sqlite_dbpage`, as páginas cruas, com as senhas; e, com os outros,
    /// uma consulta escrita dentro de um texto roda sem que ninguém a veja aqui.
    private static let perigosos: Set<String> = ["fsdir", "sqlite_dbpage", "writable_schema", "sha1_query", "sha3_query"]
    private static func daPessoa(_ sql: String) throws -> RoteiroSQL {
        let r = try RoteiroSQL(sql)
        guard !r.pecas.contains(where: { if case .nome(let n) = $0 { perigosos.contains(n) } else { false } }) else { throw ErroBanco.recusou(foraDaqui) }
        return r
    }
    private static let foraDaqui = "Este comando não é permitido: por aqui a consulta só mexe neste banco, sem abrir outros arquivos nem programas."

    /// Quem diz se a consulta grava é o próprio SQLite: ela roda primeiro num banco aberto só para leitura. Se ele recusar, roda numa cópia descartável para contar o que mudaria.
    public func ensaiar(_ sql: String) async throws -> Ensaio {
        let r = try Self.daPessoa(sql), (banco, lugar) = try consulta.abrir()
        let (texto, linhas) = RoteiroSQL.escrever(r.comandos, depois: Self.abertura + ".mode off\n")
        let s = try await programa(Self.leitura + [banco], texto, .seconds(20))
        if s.codigo == 0 { return .leitura(try await ler(r, banco, lugar)) }
        let erro = String(decoding: s.erro, as: UTF8.self)
        guard erro.contains("readonly database") else { throw Self.explicar(erro, r, linhas) }

        let (copia, limpar) = try await descartavel(); defer { limpar() }
        let caminho = copia.path, antes = Self.cabecalho(caminho), havia = try await nomes(copia)
        guard let endereco = ConsultaSQLite.endereco(caminho, "mode=rw") else { throw ErroBanco.semCopia }
        let quantas = await contar(copia, havia), f = try await transacao(endereco, r, nil), depois = Self.cabecalho(caminho), ha = try await nomes(copia), entram = ha.filter { !havia.contains($0) }
        var saem: [EfeitoSQL.Tabela] = []
        for n in havia where !ha.contains(n) { saem.append(.init(nome: n, linhas: try await consulta.linhas(n, pagina: 0).total)) }
        let ficam = await contar(copia, havia.filter(ha.contains)), menos = havia.compactMap { n in quantas[n].flatMap { a in ficam[n].flatMap { $0 < a ? EfeitoSQL.Tabela(nome: n, linhas: a - $0) : nil } } }
        // O cabeçalho do arquivo conta as gravações e as mudanças de estrutura.
        return .muda(EfeitoSQL(linhas: f.todas, estrutura: antes[40..<44] != depois[40..<44], grava: antes[24..<28] != depois[24..<28], saem: saem, entram: entram, troca: r.trocaRepetidas, menos: menos))
    }
    /// Só grava se atingir as linhas que a pergunta mostrou: o banco pode ter mudado enquanto a pessoa decidia.
    public func rodar(_ sql: String, esperadas: Int) async throws {
        let r = try Self.daPessoa(sql), (banco, _) = try consulta.abrir(gravando: true)
        _ = try await transacao(banco, r, esperadas)
    }

    /// As tabelas com senha ganham, só nesta leitura, uma vista temporária de mesmo nome com "•••" no lugar dela: vale para apelido, conta e pedaço da coluna.
    /// As vistas do banco são refeitas do mesmo jeito, para também lerem dali.
    private func ler(_ r: RoteiroSQL, _ banco: String, _ lugar: String) async throws -> RespostaSQL {
        struct Vista: Decodable { let sql: String }
        let comSenha = try await consulta.listar(banco, lugar).map(\.tabela).filter { t in t.colunas.contains { ConsultaSQLite.esconde($0, entre: t.colunas) } }
        var vistas: [RoteiroSQL.Comando] = []
        if !comSenha.isEmpty {
            vistas = comSenha.map { t in
                let campos = t.colunas.map { c in let n = ConsultaSQLite.nome(c.nome); return ConsultaSQLite.esconde(c, entre: t.colunas) ? "CASE WHEN \(n) IS NULL THEN NULL ELSE '\(ConsultaSQLite.oculto)' END AS \(n)" : n }
                return .init(texto: "CREATE TEMP VIEW \(ConsultaSQLite.nome(t.nome)) AS SELECT \(campos.joined(separator: ", ")) FROM main.\(ConsultaSQLite.nome(t.nome))", linha: 1)
            }
            let doBanco = try await consulta.rodar(banco, "SELECT sql FROM sqlite_schema WHERE type = 'view' AND sql LIKE 'CREATE VIEW %' LIMIT \(ConsultaSQLite.maximoTabelas);", como: [Vista].self) ?? []
            let refeitas = doBanco.compactMap { v in (try? RoteiroSQL("CREATE TEMP VIEW " + v.sql.dropFirst(12))).flatMap { $0.comandos.count == 1 ? $0 : nil } }
            guard refeitas.count == doBanco.count else { throw ErroBanco.falhou }
            func nome(_ v: RoteiroSQL) -> String? { if v.pecas.count > 3, case .nome(let n) = v.pecas[3] { n } else { nil } }
            let nomes = Set(comSenha.map { $0.nome.lowercased() } + refeitas.compactMap(nome))
            // Uma vista que diz "main." leria a tabela de verdade, com a senha.
            vistas += refeitas.flatMap { v in v.citaPorInteiro(nomes) ? nome(v).map { [.init(texto: "CREATE TEMP VIEW \(ConsultaSQLite.nome($0)) AS SELECT 'Esta vista lê direto uma tabela com senha, e por isso não aparece aqui.' AS aviso", linha: 1)] } ?? [] : v.comandos }
            guard !r.citaPorInteiro(nomes) else { throw ErroBanco.recusou("Escreva só o nome da tabela, sem “main.” antes: ela tem uma senha, que não aparece aqui.") }
        }
        let (antes, _) = RoteiroSQL.escrever(vistas, depois: Self.abertura + ".mode off\n"), (meio, a) = RoteiroSQL.escrever(r.comandos.dropLast(), depois: antes)
        let (texto, b) = RoteiroSQL.escrever(r.comandos.suffix(1), depois: meio + ".mode quote\n.headers on\n")
        let s = try await programa(Self.leitura + [banco], texto, .seconds(20))
        guard s.cortada || s.codigo == 0 else { throw Self.explicar(String(decoding: s.erro, as: UTF8.self), r, a + b) }
        let l = SaidaSQL.ler(s.saida, cortada: s.cortada) ?? [["resultado"]] + String(decoding: s.saida, as: UTF8.self).split(separator: "\n").map { [String($0.prefix(ConsultaSQLite.letras))] }
        guard !s.cortada || l.count > 1 else { throw ErroBanco.grande }
        let linhas = Array(l.dropFirst().prefix(Self.maximoLinhas))
        return RespostaSQL(pagina: PaginaBanco(colunas: (l.first ?? []).map { $0 ?? "" }, linhas: linhas, total: linhas.count), mais: s.cortada || l.count - 1 > linhas.count, comandos: r.comandos.count)
    }
    private func nomes(_ copia: URL) async throws -> [String] { try await ConsultaSQLite(arquivo: copia, dentroDe: copia.deletingLastPathComponent(), pasta: consulta.pasta).tabelas().map(\.nome) }
    /// Quantas linhas tem cada tabela. Vazio quando demora demais: é só um aviso a mais.
    private func contar(_ copia: URL, _ tabelas: [String]) async -> [String: Int] {
        let c = ConsultaSQLite(arquivo: copia, dentroDe: copia.deletingLastPathComponent(), pasta: consulta.pasta), t = Array(tabelas.prefix(500))
        guard !t.isEmpty, let (b, _) = try? c.abrir(), let r = try? await c.rodar(b, "SELECT \(t.enumerated().map { "(SELECT count(*) FROM main.\(ConsultaSQLite.nome($1))) AS c\($0)" }.joined(separator: ", "));", como: [[String: Int]].self)?.first else { return [:] }
        return Dictionary(uniqueKeysWithValues: t.enumerated().compactMap { i, n in r["c\(i)"].map { (n, $0) } })
    }
    /// Muda sempre que alguém grava no banco: tamanho e hora do arquivo e do `-wal`.
    public var marca: [Int] {
        guard let c = try? ArquivoTexto.real(consulta.arquivo, dentroDe: consulta.projeto) else { return [] }
        return ["", "-wal"].flatMap { f in var s = stat(); return lstat(c + f, &s) == 0 ? [Int(s.st_ino), Int(s.st_size), s.st_mtimespec.tv_sec, s.st_mtimespec.tv_nsec] : [] }
    }
    private static func cabecalho(_ caminho: String) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 100); let d = open(caminho, O_RDONLY | O_NOFOLLOW | O_CLOEXEC); guard d >= 0 else { return b }
        defer { close(d) }; _ = pread(d, &b, 100, 0); return b
    }

    // MARK: a transação

    private static let leitura = ["-readonly", "-safe", "-nofollow"], gravacao = ["-safe", "-nofollow"]
    private static let abertura = ".timeout 1000\nPRAGMA trusted_schema=OFF;\nPRAGMA temp_store=MEMORY;\n"
    private static let semTransacao = ErroBanco.recusou("Tire o BEGIN, o COMMIT e o ROLLBACK: a Trupe já grava tudo de uma vez, ou nada.")
    private struct Feito { let numero: String, todas: Int }

    private func transacao(_ banco: String, _ comando: String, _ esperadas: Int) async throws -> Feito { try await transacao(banco, [.init(texto: comando, linha: 1)], nil, esperadas) }
    private func transacao(_ banco: String, _ r: RoteiroSQL, _ esperadas: Int?) async throws -> Feito { try await transacao(banco, r.comandos, r, esperadas) }
    /// Tudo ou nada. Com `esperadas`, só vale se o banco tiver mudado exatamente aquele tanto de linhas, contando as que ele muda sozinho.
    /// Cada comando fica nas próprias linhas: numa linha só, o `sqlite3` segue depois de um erro, e o `-bail` só olha entre uma linha e outra.
    private func transacao(_ banco: String, _ comandos: [RoteiroSQL.Comando], _ pessoa: RoteiroSQL?, _ esperadas: Int?) async throws -> Feito {
        // Um COMMIT no meio deixaria gravado o que veio antes dele.
        if let pessoa, pessoa.fechaTransacao { throw Self.semTransacao }
        // O nome sorteado mostra se mesmo assim ela foi fechada: este ponto já não existe, e nada mais roda.
        let k = "trupe_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let (corpo, linhas) = RoteiroSQL.escrever(comandos, depois: Self.abertura + ".dbconfig defensive on\nPRAGMA foreign_keys=ON;\nCREATE TEMP TABLE \(k)(certo CHECK(certo));\n.mode off\nBEGIN IMMEDIATE;\nSAVEPOINT \(k);\n")
        // Numa linha só mudada, `changes()` separa "não achou a linha" de "mudou outras junto".
        let fim = "RELEASE \(k);\n.mode list\nSELECT '\(k)', changes(), total_changes(), last_insert_rowid();\n" + (esperadas.map { "PRAGMA ignore_check_constraints=OFF;\nINSERT INTO temp.\(k) SELECT total_changes() = \($0);\n" } ?? "") + "COMMIT;\nSELECT '\(k) fim';\n"
        let s: SaidaPrograma
        do { s = try await programa(Self.gravacao + [banco], corpo + fim, pessoa == nil ? .seconds(15) : .seconds(60)) } catch {
            // Encerrado no meio: a próxima abertura para gravar desfaz o que ficou pela metade.
            _ = try? await programa(Self.gravacao + [banco], "SELECT count(*) FROM sqlite_schema;\n", .seconds(15))
            throw error
        }
        let saida = String(decoding: s.saida, as: UTF8.self).split(separator: "\n"), conta = saida.last { $0.hasPrefix(k + "|") }?.split(separator: "|")
        if s.codigo == 0, saida.last == "\(k) fim", let conta, conta.count == 4, let todas = Int(conta[2]) { return Feito(numero: String(conta[3]), todas: todas) }
        let erro = String(decoding: s.erro, as: UTF8.self)
        if erro.contains("savepoint: \(k)") || erro.contains("start a transaction within") { throw Self.semTransacao }
        if let conta, conta.count == 4, erro.contains("CHECK constraint failed"), let todas = Int(conta[2]) { throw pessoa == nil && conta[1] == "0" ? ErroBanco.mudou : ErroBanco.outras(todas) }
        throw Self.explicar(erro, pessoa, linhas)
    }
    func programa(_ opcoes: [String], _ entrada: String, _ limite: Duration, em pasta: URL? = nil) async throws -> SaidaPrograma {
        do { return try await Programa.rodar(ConsultaSQLite.programa, ["-init", "/dev/null", "-bail", "-batch"] + opcoes, ambiente: consulta.ambiente, pasta: pasta ?? consulta.pasta, entrada: Data(entrada.utf8), limite: limite, teto: 4 * 1024 * 1024) }
        catch ErroProcesso.demorou { throw ErroBanco.demorou } catch let e as CancellationError { throw e } catch { throw ErroBanco.falhou }
    }

    // MARK: erros

    /// O erro do `sqlite3` em palavras simples. O que não se reconhece só aparece na consulta da pessoa, curto e sem o que parecer senha.
    static func explicar(_ erro: String, _ pessoa: RoteiroSQL? = nil, _ linhas: [(aqui: Int, pessoa: Int)] = []) -> ErroBanco {
        let primeira = erro.split(separator: "\n").first.map(String.init) ?? "", m = primeira.firstMatch(of: /near line (\d{1,9}): (.*)/), cru = m.map { String($0.2) } ?? primeira
        if cru.contains("is locked") || cru.contains("is busy") { return .emUso }
        if cru.contains("readonly database") || cru.contains("unable to open database") { return .protegido }
        if cru.contains("disk is full") { return .semEspaco }
        if cru.contains("malformed") && cru.contains("database") || cru.contains("not a database") { return .falhou }
        func dito(_ r: Regex<(Substring, Substring)>) -> String? { cru.firstMatch(of: r).map { LeitorCompose.limpar(String($0.1)) } }
        let frase: String?
        if cru.contains("in safe mode") || cru.contains("may not be modified") { frase = foraDaqui }
        else if let n = dito(/UNIQUE constraint failed: (.*)/) { frase = "Já existe uma linha com esse valor em \(n), e ele não pode se repetir." }
        else if let n = dito(/NOT NULL constraint failed: (.*)/) { frase = "O campo \(n) não pode ficar vazio." }
        else if cru.contains("FOREIGN KEY constraint failed") { frase = "Esta linha está ligada a outra tabela: ou ela aponta para uma linha que não existe, ou outras linhas ainda dependem dela." }
        else if let n = dito(/CHECK constraint failed: (.*)/) { frase = "O banco tem uma regra que não aceita esse valor: \(n)." }
        else if let n = dito(/cannot store \w+ value in \w+ column (.*)/) { frase = "O campo \(n) não aceita esse tipo de valor." }
        else if let n = dito(/no such table: (.*)/) { frase = "Não existe a tabela \(n) neste banco." }
        else if let n = dito(/no such column: (.*)/) { frase = "Não existe a coluna \(n)." }
        else if cru.contains("incomplete input") || cru.contains("near \";\": syntax") { frase = "A consulta parece incompleta: ela termina antes do esperado." }
        else if let n = dito(/near "(.{1,80})": syntax error/) { frase = "O banco não entendeu a consulta perto de “\(n)”." }
        else { frase = nil }
        guard let pessoa else { return .recusou((frase ?? "O banco não aceitou esta mudança.") + " Nada foi gravado.") }
        let n = m.flatMap { Int($0.1) }, linha = n.flatMap { n in linhas.last { $0.aqui <= n }?.pessoa }
        let t = frase ?? "O banco respondeu: " + String(Segredos.esconder(ResumoFerramenta.visivel(cru).0).prefix(200))
        return .recusou((pessoa.linhas > 1 && linha != nil ? "Linha \(linha!): " : "") + t)
    }
}
