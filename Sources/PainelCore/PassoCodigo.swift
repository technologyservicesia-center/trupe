import Foundation

/// O código de um passo da conversa: o comando e a resposta, o que mudou num arquivo ou o que foi lido. Lido do arquivo do Claude na hora do clique e nunca guardado.
public struct PassoCodigo: Sendable, Equatable {
    public struct Parte: Sendable, Equatable {
        public let titulo: String, linguagem: Linguagem, linhas: [LinhaCodigo]
        /// No lugar das linhas, ou depois delas: "Mostrando as primeiras 3000 linhas.", "Costuma guardar senhas."…
        public let recado: String?
        public init(_ titulo: String, _ linguagem: Linguagem = .nenhuma, _ linhas: [LinhaCodigo] = [], recado: String? = nil) { self.titulo = titulo; self.linguagem = linguagem; self.linhas = linhas; self.recado = recado }
        /// Como a pessoa copiaria: sem os números e, numa mudança, só como ficou.
        public var texto: String { linhas.filter { $0.sinal == .igual || $0.sinal == .entrou }.map(\.texto).joined(separator: "\n") }
    }
    public let nome: String
    /// Caminho completo, quando o passo é sobre um arquivo.
    public let arquivo: String?
    /// Onde o editor deve abrir.
    public let linha: Int?
    public let partes: [Parte]

    static let maiorLinha = 24_000_000
    public static let maisLinhas = 3000
    private static let maiorTexto = 600_000

    init(nome: String, entrada e: ValorJSON, resposta: ValorJSON?, pronto: ValorJSON?, limpar: Redator) {
        self.nome = nome
        let arquivo = (e["file_path"] ?? e["notebook_path"])?.comoTexto, curto = arquivo.map { ($0 as NSString).lastPathComponent } ?? ""
        self.arquivo = arquivo
        let limpo: (String) -> String? = { Self.limpo($0, limpar) }
        func texto(_ titulo: String, _ t: String, _ l: Linguagem = .nenhuma, desde: Int? = nil) -> Parte { Self.parte(titulo, t, l, desde: desde, limpo) }
        let c = resposta?["content"], falhou = resposta?["is_error"]?.comoLogico == true
        let volta = c?.comoTexto ?? c?.comoLista?.compactMap { $0["text"]?.comoTexto }.joined(separator: "\n") ?? ""
        let imagem = pronto?["isImage"]?.comoLogico == true || c?.comoLista?.contains { $0["type"]?.comoTexto == "image" } == true
        /// O que voltou, para todos os passos que não têm um jeito próprio de aparecer.
        func devolvido(_ t: String) -> Parte {
            if resposta == nil { return Parte("Resposta", recado: "Ainda não respondeu.") }
            let t = falhou ? Self.semMarcas(volta) : t
            if imagem, !falhou { return Parte("Resposta", recado: "É uma imagem.") }
            guard !t.isEmpty else { return Parte("Resposta", recado: "Terminou sem escrever nada.") }
            return Self.semArquivoDeSenha(t).map { texto(falhou ? "Não deu certo" : "Resposta", $0) } ?? Parte("Resposta", recado: "A resposta traz um arquivo que costuma guardar senhas. Por isso não aparece aqui.")
        }

        var partes: [Parte] = [], linha: Int?
        if let arquivo, let motivo = ArquivoSensivel.motivo(curto) {
            partes = [Parte((arquivo as NSString).lastPathComponent, recado: "\(motivo) Por isso o conteúdo não aparece aqui.")]
        } else {
            switch nome {
            case "Bash":
                let comando = e["command"]?.comoTexto ?? "", saida = [pronto?["stdout"]?.comoTexto, pronto?["stderr"]?.comoTexto].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
                partes = [texto("Comando", comando, .shell)]
                partes.append(Self.citaSegredo(comando) && !(resposta == nil || imagem) ? Parte("Resposta", recado: "O comando cita um arquivo que costuma guardar senhas. Por isso a resposta não aparece aqui.") : devolvido(saida.isEmpty ? volta : saida))
            case "Edit", "Write", "NotebookEdit":
                let l = Linguagem(arquivo: curto, inicio: e["content"]?.comoTexto ?? "")
                let trechos = pronto?["structuredPatch"]?.comoLista ?? []
                if falhou { partes.append(devolvido("")) }
                if !trechos.isEmpty {
                    let p = Self.mudanca(trechos, l, limpo); partes.append(p)
                    linha = p.linhas.first { $0.sinal == .entrou }?.depois ?? p.linhas.first { $0.sinal == .igual }?.depois
                } else if let t = (e["content"] ?? e["new_source"])?.comoTexto { partes.append(texto(nome == "Write" ? "Conteúdo" : "Como ficou", t, l, desde: 1)) }
                else {
                    // Sem os números das linhas: a mudança ainda não aconteceu ou não deu certo.
                    let a = limpo(e["old_string"]?.comoTexto ?? ""), d = limpo(e["new_string"]?.comoTexto ?? "")
                    if let a, let d { partes.append(Self.cortada("O que muda", l, Self.linhas(a).map { LinhaCodigo($0, .saiu) } + Self.linhas(d).map { LinhaCodigo($0, .entrou) })) } else { partes.append(Self.comChave("O que muda")) }
                }
            case "Read":
                if let f = pronto?["file"], let t = f["content"]?.comoTexto {
                    let desde = Int(f["startLine"]?.escrito() ?? "") ?? 1
                    linha = desde; partes = [texto("O que foi lido", t, Linguagem(arquivo: curto, inicio: desde == 1 ? t : ""), desde: desde)]
                } else { partes = [devolvido(volta)] }
            default:
                let (a, b) = ResumoFerramenta.completo(e)
                let lugares = Self.lugares(e)
                partes = (a + b).map { texto($0.rotulo, $0.valor) } + [lugares.contains(where: Self.citaSegredo) && resposta != nil ? Parte("Resposta", recado: "Este passo olhou um arquivo que costuma guardar senhas. Por isso a resposta não aparece aqui.") : devolvido(volta)]
            }
        }
        self.partes = partes; self.linha = linha
    }

    // MARK: pedaços

    /// Sem segredos e sem nada invisível. Nulo quando há uma chave privada: some tudo, não só o miolo dela.
    private static func limpo(_ t: String, _ r: Redator) -> String? {
        if t.contains("PRIVATE KEY-----") || t.contains("PRIVATE KEY BLOCK-----") { return nil }
        var t = t
        if t.utf8.count > maiorTexto {
            // Cortada ao meio, uma senha não seria reconhecida: a linha do corte sai inteira.
            let c = t.prefix(maiorTexto); t = String(c.lastIndex(of: "\n").map { c[..<$0] } ?? c.dropLast(4096))
        }
        t = t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{1B}\\[[0-9;?]{0,20}[ -/]{0,3}[@-~]", with: "", options: .regularExpression)
        // O miolo de uma chave lido sem o começo dela: uma linha de 60 a 76 letras misturadas, que não é um caminho.
        return ResumoFerramenta.visivel(Segredos.esconder(r.limpar(t)).replacingOccurrences(of: #"(?m)(?<![A-Za-z0-9+/=_.\-])(?!/(?:[^/\s]{0,76}/){2})(?=[a-zA-Z+/]{0,75}[0-9])(?=[A-Z0-9+/]{0,75}[a-z])(?=[a-z0-9+/]{0,75}[A-Z])[A-Za-z0-9+/]{60,76}={0,2}(?=["',]?[ \t]{0,8}$)"#, with: Segredos.marca, options: .regularExpression)).0
    }
    private static func comChave(_ titulo: String) -> Parte { Parte(titulo, recado: "Aqui dentro há uma chave privada. Por isso não aparece.") }
    private static func parte(_ titulo: String, _ t: String, _ l: Linguagem, desde: Int?, _ limpo: (String) -> String?) -> Parte {
        guard let s = limpo(t) else { return comChave(titulo) }
        return cortada(titulo, l, linhas(s).enumerated().map { i, x in LinhaCodigo(x, depois: desde.map { $0 + i }) }, cortou: t.utf8.count > maiorTexto)
    }
    private static func cortada(_ titulo: String, _ l: Linguagem, _ linhas: [LinhaCodigo], cortou: Bool = false) -> Parte {
        let mais = linhas.count > maisLinhas
        return Parte(titulo, l, mais ? Array(linhas.prefix(maisLinhas)) : linhas, recado: mais ? "Mostrando as primeiras \(maisLinhas) linhas de \(linhas.count)." : cortou ? "Mostrando só o começo: o texto é grande demais." : nil)
    }
    /// A quebra do fim do arquivo não é uma linha a mais.
    private static func linhas(_ t: String) -> [String] {
        var l = t.components(separatedBy: "\n"); if l.count > 1, l.last == "" { l.removeLast() }
        return l == [""] ? [] : l
    }
    /// Os pedaços que mudaram, com o número de cada linha antes e depois.
    private static func mudanca(_ trechos: [ValorJSON], _ l: Linguagem, _ limpo: (String) -> String?) -> Parte {
        var r: [LinhaCodigo] = []
        for t in trechos {
            let cruas = (t["lines"]?.comoLista ?? []).compactMap(\.comoTexto).filter { !$0.hasPrefix("\\") }
            // Limpas juntas: a senha pode estar na linha de baixo do nome dela.
            guard let s = limpo(cruas.map { String($0.dropFirst()).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: "") }.joined(separator: "\n")) else { return comChave("O que mudou") }
            let textos = s.components(separatedBy: "\n")
            guard textos.count == cruas.count else { continue }
            var a = Int(t["oldStart"]?.escrito() ?? "") ?? 1, d = Int(t["newStart"]?.escrito() ?? "") ?? 1
            if !r.isEmpty { r.append(LinhaCodigo("", .salto)) }
            for (c, x) in zip(cruas, textos) {
                switch c.first {
                case "+": r.append(LinhaCodigo(x, .entrou, depois: d)); d += 1
                case "-": r.append(LinhaCodigo(x, .saiu, antes: a)); a += 1
                default: r.append(LinhaCodigo(x, antes: a, depois: d)); a += 1; d += 1
                }
            }
        }
        return cortada("O que mudou", l, r)
    }
    /// Comandos que mostram senhas sem citar nenhum arquivo.
    private static func mostraAmbiente(_ comando: String) -> Bool {
        comando.split { ";|&\n(){}`".contains($0) }.contains { t in
            var p = t.split(whereSeparator: \.isWhitespace).map(String.init); if p.first == "sudo" { p.removeFirst() }
            guard let um = p.first.map({ ($0 as NSString).lastPathComponent }) else { return false }
            switch um {
            case "printenv": return true
            case "env", "set": return p.count == 1
            case "export": return p.dropFirst().first == "-p"
            case "docker-compose": return p.contains("config")
            case "docker": return p.contains("inspect") || p.contains("compose") && p.contains("config")
            default: return false
            }
        }
    }
    private static func citaSegredo(_ comando: String) -> Bool {
        // "env X=1 npm test" usa o programa `env`, e não um arquivo com esse nome.
        mostraAmbiente(comando) || citaArquivo(comando.replacing(#/(^|[;|&(\n])(\s*(?:sudo\s+)?)env(?=\s)/#) { "\($0.output.1)\($0.output.2)" })
    }
    private static func citaArquivo(_ t: String) -> Bool { t.split { $0.isWhitespace || "\"'`;|&()<>=,:@{}".contains($0) }.contains { sensivel(String($0)) } }
    /// O nome no fim do caminho. Um curinga que pegaria o ".env" vale como ele.
    private static func sensivel(_ caminho: String) -> Bool {
        let c = caminho.filter { $0 != "\\" }, nome = (c.hasSuffix("/") ? String(c.dropLast()) : c).components(separatedBy: "/").last ?? ""
        if nome.contains(where: "*?[".contains), [".env", ".env.local"].contains(where: { (n: String) in fnmatch(nome, n, FNM_PERIOD) == 0 }) { return true }
        return ArquivoSensivel.motivo(nome.filter { !"*?[]".contains($0) }) != nil
    }
    /// Os lugares que um passo de outra ferramenta olhou. O que é texto livre fica de fora: uma pergunta pode falar de um ".env" sem abri-lo.
    private static let livres: Set<String> = ["prompt", "content", "contents", "query", "description", "text", "body", "message", "old_string", "new_string", "todos", "plan", "questions", "pattern"]
    private static func lugares(_ v: ValorJSON) -> [String] {
        if case .objeto(let o) = v { return o.filter { !livres.contains($0.key) }.flatMap { lugares($0.value) } }
        return v.comoLista?.flatMap { lugares($0) } ?? v.comoTexto.map { [$0] } ?? []
    }
    /// Uma busca devolve "pasta/.env:3:SENHA=…" ou, em volta do achado, "pasta/.env-4-OUTRA=…": essas linhas saem. Nulo quando a resposta é o próprio arquivo, com um título antes (`diff`, `head`).
    private static func semArquivoDeSenha(_ t: String) -> String? {
        var r: [Substring] = [], ja: [Substring: Bool] = [:]
        for l in t.split(separator: "\n", omittingEmptySubsequences: false) {
            if let c = ["+++ ", "--- ", "==> ", "diff --git "].first(where: l.hasPrefix), l.dropFirst(c.count).split(separator: " ").contains(where: { sensivel(String($0)) }) { return nil }
            let comeco = l.prefix(400)
            // Com o número da linha, o caminho pode ter espaço. E o nome de uma pasta também pode ter "-2-" no meio.
            var nomes = comeco.matches(of: #/:\d+:|-\d+-/#).map { comeco[..<$0.range.lowerBound] }
            if let d = comeco.firstIndex(of: ":"), !comeco[..<d].contains(where: \.isWhitespace) { nomes.append(comeco[..<d]) }
            let ruim = nomes.contains { n in
                if n.isEmpty { return false }
                if let v = ja[n] { return v }
                let v = sensivel(String(n)); ja[n] = v; return v
            }
            if ruim { if r.last != Substring(oculta) { r.append(Substring(oculta)) } } else { r.append(l) }
        }
        return r.joined(separator: "\n")
    }
    private static let oculta = "(linhas de um arquivo que costuma guardar senhas)"
    /// O programa põe o motivo entre marcas dele.
    private static func semMarcas(_ t: String) -> String { t.replacingOccurrences(of: "</?tool_use_error>", with: "", options: .regularExpression) }
}
