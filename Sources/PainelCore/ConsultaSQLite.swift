import Foundation

public enum ErroBanco: Error, LocalizedError, Equatable {
    case fora, naoEBanco, semTabela, ocupado, demorou, grande, falhou
    /// Só ao mudar os dados.
    case mudou, soVer, emUso, protegido, semCopia, semEspaco
    /// Mudaria outro tanto de linhas, e por isso nada foi gravado.
    case outras(Int)
    /// O banco recusou: a frase já vem pronta para a tela.
    case recusou(String)
    public var errorDescription: String? {
        switch self {
        case .fora: "Este arquivo não está mais na pasta do projeto."
        case .naoEBanco: "Este arquivo não é um banco SQLite."
        case .semTabela: "Esta tabela não existe mais. Atualize a lista."
        case .ocupado: "Este banco ficou com uma gravação pela metade. Abra o programa que usa ele e tente de novo."
        case .demorou: "O banco demorou demais para responder."
        case .grande: "Esta página é grande demais para mostrar aqui."
        case .falhou: "Não deu para ler este banco. Ele pode estar em uso ou com defeito."
        case .mudou: "Esta linha mudou ou foi excluída enquanto você editava. Nada foi gravado."
        case .soVer: "As linhas desta tabela não têm um número interno, e por isso ela não muda pelo formulário. Pela aba Consulta, dá."
        case .emUso: "Outro programa está usando este banco agora. Nada foi gravado. Tente de novo daqui a pouco."
        case .protegido: "O macOS não deixa gravar neste banco: o arquivo ou a pasta dele está protegida contra mudanças."
        case .semCopia: "Não deu para guardar uma cópia do banco, e sem ela nada é gravado."
        case .semEspaco: "Falta espaço no disco para guardar uma cópia do banco. Sem ela, nada é gravado."
        case .outras(let n): "A mudança atingiria \(n) \(n == 1 ? "linha" : "linhas"), e não o que estava na pergunta. Nada foi gravado."
        case .recusou(let t): t
        }
    }
}

/// Lê um banco SQLite do projeto sem poder mudá-lo e sem criar arquivos ao lado dele. Nada do que é lido fica guardado. Quem muda é `GravacaoSQLite`.
public struct ConsultaSQLite: Sendable {
    public static let porPagina = 50
    static let letras = 500, maximoTabelas = 300, maximoColunas = 200, maximoLinhas = 1_000_000
    static let oculto = "•••"
    static let programa = URL(filePath: "/usr/bin/sqlite3")
    private static let teto = 2 * 1024 * 1024
    let arquivo: URL, projeto: URL, pasta: URL

    /// `pasta` deve ser uma pasta vazia, nunca a do projeto.
    public init(arquivo: URL, dentroDe projeto: URL, pasta: URL) { self.arquivo = arquivo; self.projeto = projeto; self.pasta = pasta }

    public func tabelas() async throws -> [TabelaBanco] {
        let (banco, lugar) = try abrir()
        return try await listar(banco, lugar).map(\.tabela)
    }
    /// A primeira página é 0. `total` conta até um milhão de linhas. O valor de uma coluna de senha não sai do banco: no lugar vem "•••".
    public func linhas(_ tabela: String, pagina: Int) async throws -> PaginaBanco {
        let (banco, lugar) = try abrir()
        // Só entra na consulta um nome que o próprio banco listou.
        guard let t = try await listar(banco, lugar).first(where: { $0.tabela.nome == tabela }) else { throw ErroBanco.semTabela }
        let salto = min(max(0, pagina), Self.maximoLinhas / Self.porPagina) * Self.porPagina
        do { return try await trecho(banco, t, salto, letras: Self.letras) }
        // Com muitas colunas compridas, mostra menos de cada uma em vez de nada.
        catch ErroBanco.grande { return try await trecho(banco, t, salto, letras: 60) }
    }

    // MARK: consultas

    /// Uma tabela e o que só interessa para mudar os dados dela.
    struct Achada: Sendable {
        struct Detalhe: Sendable { let chave: Bool, obrigatoria: Bool, calculada: Bool, padrao: String? }
        var tabela: TabelaBanco, detalhes: [Detalhe]
        /// Como se chama o número interno das linhas. Nulo quando a tabela não tem, ou quando as colunas dela já usam os três nomes.
        let numero: String?
    }
    func listar(_ banco: String, _ lugar: String) async throws -> [Achada] {
        struct Linha: Decodable { let t: String, wr: Int, c: String?, tipo: String?, n: Int?, pk: Int?, escondida: Int?, padrao: String?, liga: String? }
        // As tabelas virtuais ficam de fora: ler uma delas roda o código de um módulo.
        let r = try await rodar(banco, """
            SELECT l.name AS t, l.wr AS wr, p.name AS c, substr(p.type, 1, 60) AS tipo, p."notnull" AS n, p.pk AS pk, p.hidden AS escondida, substr(p.dflt_value, 1, 60) AS padrao,
              (SELECT f."table" FROM pragma_foreign_key_list(l.name) f WHERE f."from" = p.name LIMIT 1) AS liga
            FROM (SELECT name, wr FROM pragma_table_list WHERE schema = 'main' AND type = 'table' AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\' ORDER BY name LIMIT \(Self.maximoTabelas)) l
              LEFT JOIN pragma_table_xinfo(l.name) p ON p.hidden <> 1 AND p.cid < \(Self.maximoColunas)
            ORDER BY l.name, p.cid;
            """, como: [Linha].self) ?? []
        var ordem: [String] = [], colunas: [String: [TabelaBanco.Coluna]] = [:], detalhes: [String: [Achada.Detalhe]] = [:], nomes: [String: Set<String>] = [:], semNumero: Set<String> = []
        for l in r where Self.comum(l.t) {
            if colunas[l.t] == nil { ordem.append(l.t); colunas[l.t] = []; if l.wr == 1 { semNumero.insert(l.t) } }
            // Antes de recusar um nome estranho: ele também esconderia o número interno.
            if let c = l.c { nomes[l.t, default: []].insert(c.lowercased()) }
            guard let c = l.c, Self.comum(c) else { continue }
            let detalhe = [l.pk ?? 0 > 0 ? "chave" : l.n == 1 ? "obrigatório" : nil, l.liga.flatMap { Self.comum($0) ? "liga em \($0)" : nil }].compactMap { $0 }.joined(separator: ", ")
            colunas[l.t]!.append(.init(c, LeitorCompose.limpar(l.tipo ?? ""), detalhe: detalhe.isEmpty ? nil : detalhe))
            detalhes[l.t, default: []].append(.init(chave: l.pk ?? 0 > 0, obrigatoria: l.n == 1, calculada: l.escondida ?? 0 > 1, padrao: l.padrao.map(LeitorCompose.limpar)))
        }
        return ordem.map { t in
            Achada(tabela: TabelaBanco(nome: t, colunas: colunas[t] ?? [], arquivo: lugar, linha: 0), detalhes: detalhes[t] ?? [], numero: semNumero.contains(t) ? nil : ["rowid", "_rowid_", "oid"].first { nomes[t]?.contains($0) != true })
        }
    }
    private func trecho(_ banco: String, _ achada: Achada, _ salto: Int, letras: Int) async throws -> PaginaBanco {
        struct Total: Decodable { let total: Int }
        let t = Self.nome(achada.tabela.nome), colunas = achada.tabela.colunas
        // Contar tudo numa tabela enorme levaria mais que o prazo.
        let total = try await rodar(banco, "SELECT count(*) AS total FROM (SELECT 1 FROM \(t) LIMIT \(Self.maximoLinhas));", como: [Total].self)?.first?.total ?? 0
        let nomes = colunas.map(\.nome)
        guard !colunas.isEmpty, salto < total else { return PaginaBanco(colunas: nomes, linhas: [], total: total, chaves: achada.numero == nil ? nil : []) }
        let campos = colunas.enumerated().map { i, c in
            let n = Self.nome(c.nome)
            if Self.esconde(c, entre: colunas) { return "CASE WHEN \(n) IS NULL THEN NULL ELSE '\(Self.oculto)' END AS c\(i)" }
            return "CASE typeof(\(n)) WHEN 'null' THEN NULL WHEN 'blob' THEN '(' || length(\(n)) || ' bytes)' ELSE substr(CAST(\(n) AS TEXT), 1, \(letras + 1)) END AS c\(i)"
        }
        let numero = achada.numero.map { ["CAST(\($0) AS TEXT) AS r"] } ?? []
        let r = try await rodar(banco, "SELECT \((numero + campos).joined(separator: ", ")) FROM \(t) LIMIT \(Self.porPagina) OFFSET \(salto);", como: [[String: String?]].self) ?? []
        return PaginaBanco(colunas: nomes, linhas: r.map { l in
            colunas.indices.map { i in (l["c\(i)"] ?? nil).map { $0.unicodeScalars.count > letras ? String(String.UnicodeScalarView($0.unicodeScalars.prefix(letras))) + "…" : $0 } }
        }, total: total, chaves: achada.numero == nil ? nil : r.map { ($0["r"] ?? nil) ?? "" })
    }

    /// Numa tabela de ajustes, "chave" ou "nome" diz qual é o ajuste e "valor" é que guarda a senha. Um valor em número é preço, e aparece.
    static func esconde(_ coluna: TabelaBanco.Coluna, entre todas: [TabelaBanco.Coluna]) -> Bool {
        if NomeSecreto.parece(coluna.nome) { return true }
        // `option_name` e `option_value`, `meta_key` e `meta_value`: a senha está no valor, e o nome dela na coluna ao lado.
        if let m = coluna.nome.lowercased().wholeMatch(of: /(.+)_(valor|value)/), ["CHAR", "TEXT", "CLOB", "BLOB", "JSON"].contains(where: coluna.tipo.uppercased().contains) { return todas.contains { ["_chave", "_key", "_nome", "_name"].map { m.1 + $0 }.contains($0.nome.lowercased()) } }
        guard ["valor", "value", "val"].contains(coluna.nome.lowercased()) else { return false }
        let tipo = coluna.tipo.uppercased(), texto = tipo.isEmpty || ["CHAR", "TEXT", "CLOB", "BLOB", "JSON"].contains(where: tipo.contains)
        return todas.contains { ["chave", "key"].contains($0.nome.lowercased()) || texto && ["nome", "name"].contains($0.nome.lowercased()) }
    }
    static func nome(_ t: String) -> String { "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    /// Um nome com quebra de linha ou caractere invisível não vai para a consulta nem para a tela.
    static func comum(_ t: String) -> Bool { !t.isEmpty && LeitorCompose.limpar(t) == t }

    // MARK: programa

    /// O endereço do banco para o `sqlite3` e o lugar dele no projeto. `gravando` vale para um arquivo que já existe: nunca cria um.
    func abrir(gravando: Bool = false) throws -> (banco: String, lugar: String) {
        guard let caminho = try? ArquivoTexto.real(arquivo, dentroDe: projeto), let raiz = try? ArquivoTexto.real(projeto, dentroDe: projeto), caminho != raiz else { throw ErroBanco.fora }
        let lugar = String(caminho.dropFirst(raiz == "/" ? 1 : raiz.count + 1))
        guard ArquivoSensivel.motivo((caminho as NSString).lastPathComponent) == nil, DetectorProjeto.comecaComoSQLite(caminho) else { throw ErroBanco.naoEBanco }
        // Num banco em modo WAL, o `sqlite3` comum precisa criar dois arquivos ao lado dele. Se eles já existem, `readonly_shm` lê junto com o
        // programa que está usando, sem mudar nada. Se não existem, ninguém está usando: o arquivo principal está completo e é lido sozinho.
        // Nos outros modos valem as travas de sempre, que não criam nada.
        var modo = "mode=ro"
        if Self.usaWAL(caminho) {
            func existe(_ fim: String) -> Int64? { var s = stat(); return lstat(caminho + fim, &s) == 0 && s.st_mode & S_IFMT == S_IFREG ? s.st_size : nil }
            let pendente = existe("-wal")
            if pendente != nil, existe("-shm") != nil { modo = "readonly_shm=1" } else if pendente ?? 0 == 0 { modo = "immutable=1" } else { throw ErroBanco.ocupado }
        }
        if gravando {
            guard access(caminho, W_OK) == 0, access((caminho as NSString).deletingLastPathComponent, W_OK) == 0 else { throw ErroBanco.protegido }
            modo = "mode=rw"
        }
        guard let endereco = Self.endereco(caminho, modo) else { throw ErroBanco.fora }
        return (endereco, lugar)
    }
    static func endereco(_ caminho: String, _ modo: String) -> String? {
        let livres = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/-._~")
        return caminho.addingPercentEncoding(withAllowedCharacters: livres).map { "file:\($0)?\(modo)" }
    }
    /// O cabeçalho do arquivo diz como ele é gravado.
    private static func usaWAL(_ caminho: String) -> Bool {
        let d = open(caminho, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard d >= 0 else { return false }
        defer { close(d) }
        var b: [UInt8] = [0, 0]
        return pread(d, &b, 2, 18) == 2 && b.contains(2)
    }
    var ambiente: [String: String] { ["HOME": pasta.path, "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"] }
    /// Nulo quando a consulta não trouxe nenhuma linha. O texto de erro do programa nunca sai daqui: pode ter um pedaço dos dados.
    /// A exceção é a consulta que a pessoa escreveu, em `GravacaoSQLite`: sem o motivo, ela não teria como corrigir.
    func rodar<T: Decodable>(_ banco: String, _ sql: String, como: T.Type) async throws -> T? {
        let args = ["-init", "/dev/null", "-readonly", "-safe", "-nofollow", "-bail", "-batch", "-json", banco]
        let r: ProcessoCurto.Saida
        do {
            r = try await ProcessoCurto.rodar(Self.programa, args, ambiente: ambiente, pasta: pasta,
                                              entrada: ".timeout 1000\nPRAGMA trusted_schema=OFF;\nPRAGMA temp_store=MEMORY;\n\(sql)\n", limite: .seconds(5), teto: Self.teto)
        } catch ErroProcesso.demorou { throw ErroBanco.demorou } catch let e as CancellationError { throw e } catch { throw ErroBanco.falhou }
        if r.passou { throw ErroBanco.grande }
        guard r.codigo == 0 else { throw ErroBanco.falhou }
        guard !r.dados.isEmpty else { return nil }
        // Um texto gravado com bytes tortos vira "�" em vez de derrubar a página.
        guard let v = try? JSONDecoder().decode(T.self, from: Data(String(decoding: r.dados, as: UTF8.self).utf8)) else { throw ErroBanco.falhou }
        return v
    }
}
