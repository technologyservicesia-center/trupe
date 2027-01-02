import Foundation

/// Lê os serviços de um arquivo do Docker Compose sem abrir programa nenhum e sem seguir `include`, `extends` nem `env_file`.
/// O `docker compose` seguiria, e um projeto baixado escolheria quais arquivos do Mac ele abre.
enum LeitorCompose {
    static let limite = 256 * 1024, maximo = 100

    static func ler(_ texto: String, arquivo: String) -> (servicos: [ServicoCompose], recados: [String]) {
        guard texto.utf8.count <= limite else { return ([], ["\(arquivo) é grande demais para mostrar aqui."]) }
        var l = LeitorYAML(Array(texto.utf8)), recados: [String] = [], r: [ServicoCompose] = []
        let tudo = l.tudo()
        if case .mapa(let raiz) = tudo {
            if raiz.valores["include"] != nil { recados.append("\(arquivo) puxa serviços de outros arquivos (include), que não aparecem aqui.") }
            if case .mapa(let servicos)? = raiz.valores["services"]?.no {
                if servicos.chaves.count > maximo { recados.append("\(arquivo) tem mais de \(maximo) serviços. Aqui estão os primeiros.") }
                var copiam: [String] = []
                for nome in servicos.chaves.prefix(maximo) {
                    guard let item = servicos.valores[nome] else { continue }
                    let s: MapaYAML
                    switch item.no {
                    case .mapa(let m): s = m
                    // O nome já diz algo, mesmo sem o resto.
                    case .oculto: s = MapaYAML()
                    default: l.falhou(item.linha); continue
                    }
                    if s.campo("extends") != nil { copiam.append(limpar(nome)) }
                    r.append(ServicoCompose(nome: limpar(nome), imagem: s.campo("image").flatMap { imagem($0, &l) }, portas: lista(s.campo("ports"), &l, porta), depende: nomes(s.campo("depends_on"), &l),
                                            volumes: lista(s.campo("volumes"), &l, volume), arquivo: arquivo, linha: item.linha))
                }
                if !copiam.isEmpty { recados.append("Em \(arquivo), \(copiam.prefix(5).joined(separator: ", ")) copia partes de outro serviço (extends), que não aparecem aqui.") }
            } else if l.falhas.isEmpty { recados.append("Não achei serviços em \(arquivo).") }
        } else if l.falhas.isEmpty { recados.append("Não achei serviços em \(arquivo).") }
        if let f = frase(l.falhas) { recados.append("Não entendi \(f) de \(arquivo).") }
        return (r, recados)
    }
    /// Só os números: o texto da linha pode ter uma senha.
    private static func frase(_ linhas: Set<Int>) -> String? {
        let l = linhas.sorted(), v = l.prefix(5).map(String.init)
        guard let ultimo = v.last else { return nil }
        if v.count == 1 { return "a linha \(ultimo)" }
        return "as linhas " + (l.count > v.count ? v.joined(separator: ", ") + " e outras" : v.dropLast().joined(separator: ", ") + " e " + ultimo)
    }

    // MARK: campos

    private static func imagem(_ i: ItemYAML, _ l: inout LeitorYAML) -> String? {
        switch i.no {
        case .texto(let t): return mostrar(t)
        case .nada: return nil
        default: l.falhou(i.linha); return nil
        }
    }
    private static func lista(_ i: ItemYAML?, _ l: inout LeitorYAML, _ ler: (ItemYAML) -> String?) -> [String] {
        guard let i else { return [] }
        switch i.no {
        case .nada: return []
        case .lista(let itens):
            return itens.prefix(maximo).compactMap { x in
                if let t = ler(x) { return t }
                l.falhou(x.linha); return nil
            }
        default: l.falhou(i.linha); return []
        }
    }
    /// `depends_on` é uma lista ou um mapa com a condição de cada um.
    private static func nomes(_ i: ItemYAML?, _ l: inout LeitorYAML) -> [String] {
        if case .mapa(let m)? = i?.no { return m.chaves.prefix(maximo).map(limpar) }
        return lista(i, &l) { if case .texto(let t) = $0.no { mostrar(t) } else { nil } }
    }
    private static func porta(_ i: ItemYAML) -> String? {
        switch i.no {
        case .texto(let t): return mostrar(t)
        case .mapa(let m):
            guard let dentro = m.escrito("target") else { return nil }
            let partes = [m.escrito("host_ip"), m.escrito("published"), dentro].compactMap { $0 }, tipo = m.escrito("protocol")
            return mostrar(partes.joined(separator: ":") + (tipo.map { $0 == "tcp" ? "" : "/" + $0 } ?? ""))
        default: return nil
        }
    }
    private static func volume(_ i: ItemYAML) -> String? {
        switch i.no {
        case .texto(let t): return mostrar(t)
        case .mapa(let m):
            guard let dentro = m.escrito("target") else { return nil }
            return mostrar([m.escrito("source"), dentro, m.escrito("read_only") == "true" ? "ro" : nil].compactMap { $0 }.joined(separator: ":"))
        default: return nil
        }
    }

    // MARK: segredos

    static func mostrar(_ t: String) -> String {
        // Cada `${…}` sai da frente enquanto o resto é conferido: "${SENHA:-x}:80" pareceria uma senha até o fim.
        var guardadas: [String] = [], livre = String.UnicodeScalarView()
        func lugar(_ i: Int) -> String { Unicode.Scalar(0xF0000 + UInt32(i)).map { String(Character($0)) } ?? "" }
        for c in t.unicodeScalars.prefix(2000) where c.value < 0xF0000 { livre.append(c) }
        let molde = semSenhaPadrao(String(livre)) { guardadas.append($0); return lugar(guardadas.count - 1) }
        var r = Segredos.esconder(molde)
        for (i, g) in guardadas.enumerated() { r = r.replacingOccurrences(of: lugar(i), with: g) }
        return limpar(r)
    }
    /// Sem caracteres invisíveis, que mudariam o que a pessoa vê na tela.
    static func limpar(_ t: String) -> String {
        var s = String.UnicodeScalarView()
        for c in t.unicodeScalars.prefix(300) where ![.control, .format, .lineSeparator, .paragraphSeparator].contains(c.properties.generalCategory) { s.append(c) }
        return String(s.prefix(200))
    }
    /// `${PORTA:-80}` fica como está. O valor padrão some quando o nome dele, ou o próprio valor, tem cara de senha.
    private static func semSenhaPadrao(_ t: String, _ fundo: Int = 0, _ trocar: (String) -> String = { $0 }) -> String {
        guard t.contains("${") else { return t }
        let b = Array(t.utf8); var r: [UInt8] = [], i = 0
        while i < b.count {
            guard b[i] == 36, i + 1 < b.count, b[i + 1] == 123 else { r.append(b[i]); i += 1; continue }
            var fim = i + 2, abertas = 1
            while fim < b.count { if b[fim] == 123 { abertas += 1 } else if b[fim] == 125 { abertas -= 1; if abertas == 0 { break } }; fim += 1 }
            let dentro = b[(i + 2)..<fim], nome = dentro.prefix { $0 == 95 || (48...57).contains($0) || (65...90).contains($0 & 0xDF) }
            let sinal = dentro.dropFirst(nome.count).prefix { [58, 45, 61, 43, 63].contains($0) }.prefix(2)
            let padrao = String(decoding: dentro.dropFirst(nome.count + sinal.count), as: UTF8.self)
            let some = !padrao.isEmpty && (fundo > 4 || NomeSecreto.parece(String(decoding: nome, as: UTF8.self)) || pareceSenha(padrao))
            var x = Array(b[i..<(i + 2)] + nome + sinal); x += Array((some ? Segredos.marca : semSenhaPadrao(padrao, fundo + 1)).utf8)
            if fim < b.count { x.append(125) }
            r += Array(trocar(String(decoding: x, as: UTF8.self)).utf8)
            i = fim + 1
        }
        return String(decoding: r, as: UTF8.self)
    }
    private static func pareceSenha(_ v: String) -> Bool {
        if Segredos.esconder(v) != v { return true }
        guard v.utf8.count >= 8, !v.contains("/"), !v.contains("${") else { return false }
        let b = v.utf8, tipos = [b.contains { (97...122).contains($0) }, b.contains { (65...90).contains($0) }, b.contains { (48...57).contains($0) }, b.contains { "!@#$%^&*+=?".utf8.contains($0) }]
        // Uma versão ("16-alpine") mistura letra e número, mas é curta ou tem separador.
        return tipos.filter { $0 }.count >= 3 || b.count >= 20 && tipos[2] && (tipos[0] || tipos[1]) && !b.contains { "-._:".utf8.contains($0) }
    }
}

/// Nomes de variável ou de coluna que dizem guardar um segredo.
enum NomeSecreto {
    private static let trechos = ["senha", "password", "passwd", "passphrase", "hash", "hmac", "token", "segredo", "secret", "chave", "credencia", "credential", "cpf"]
    /// Só como palavra inteira: "monkey" e "passagem" não são segredo.
    private static let palavras: Set<String> = ["key", "keys", "pwd", "pass", "salt", "otp", "totp", "jwt", "pin"]
    static func parece(_ nome: String) -> Bool {
        // "codigoHmac" e "ApiKey" também são duas palavras.
        var separado = "", antes: Character = "_"
        for c in nome.prefix(200).folding(options: .diacriticInsensitive, locale: nil) { if c.isUppercase, antes.isLowercase || antes.isNumber { separado.append("_") }; separado.append(c); antes = c }
        let n = separado.lowercased(), junto = n.filter { $0.isLetter || $0.isNumber }
        return trechos.contains { junto.contains($0) } || junto.hasSuffix("apikey") || !palavras.isDisjoint(with: n.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}

// MARK: YAML

struct ItemYAML { let linha: Int, no: NoYAML }
indirect enum NoYAML {
    /// `oculto` existe, mas não é para mostrar: variáveis de ambiente, textos longos e o que não deu para entender.
    case texto(String), lista([ItemYAML]), mapa(MapaYAML), nada, oculto
}
struct MapaYAML {
    /// Na ordem do arquivo.
    var chaves: [String] = [], valores: [String: ItemYAML] = [:]
    /// O que veio por `<<`.
    var juntar: [NoYAML] = []
    /// A própria chave vale mais que a copiada. Vai só até duas cópias: um arquivo feito para isso as multiplicaria sem fim.
    func campo(_ c: String, _ fundo: Int = 0) -> ItemYAML? {
        if let v = valores[c] { return v }
        guard fundo < 2 else { return nil }
        for j in juntar.prefix(4) {
            if case .mapa(let m) = j, let v = m.campo(c, fundo + 1) { return v }
            if case .lista(let l) = j { for x in l.prefix(4) { if case .mapa(let m) = x.no, let v = m.campo(c, fundo + 1) { return v } } }
        }
        return nil
    }
    func escrito(_ c: String) -> String? { if case .texto(let t)? = campo(c)?.no { t } else { nil } }
}

/// O pedaço do YAML que os arquivos do Compose usam, e que contém o JSON. Lê em uma passada, com limite de níveis e de itens.
struct LeitorYAML {
    private struct Linha { let numero: Int; var recuo: Int, de: Int; let ate: Int, tab: Bool }
    private static let niveis = 24, itens = 20_000
    /// O que está dentro destas chaves nunca sai daqui, nem por uma âncora usada em outro lugar.
    private static let ocultas: Set<String> = ["environment", "env_file", "args", "secrets", "configs", "labels", "command", "entrypoint"]
    /// Para conferir, e não para mostrar: nada fica oculto, e o que o Docker poderia entender de outro jeito vira falha.
    private let estrito: Bool
    private let b: [UInt8]
    private var linhas: [Linha] = [], i = 0, nos = 0, ocultando = 0
    /// Com a altura de cada uma: uma âncora dentro da outra empilha níveis que não estão escritos, e desmontar milhares deles derruba o app.
    private var ancoras: [String: (no: NoYAML, altura: Int)] = [:]
    /// Os nomes de âncora já escritos.
    private var ditas: Set<String> = []
    /// A altura do último valor lido.
    private var altura = 0
    /// Onde a leitura em linha está.
    private var p = 0, fim = 0, numero = 1
    private(set) var falhas: Set<Int> = []
    mutating func falhou(_ linha: Int) { falhas.insert(linha) }

    init(_ bytes: [UInt8], estrito: Bool = false) {
        b = bytes; self.estrito = estrito
        var de = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0, n = 1, comecou = false
        while de < b.count {
            let ate = b[de...].firstIndex(of: 10) ?? b.count
            var q = de, tab = false, f = ate
            while q < ate, b[q] == 32 || b[q] == 9 || b[q] == 13 { if b[q] == 9 { tab = true }; q += 1 }
            while f > q, b[f - 1] == 32 || b[f - 1] == 9 || b[f - 1] == 13 { f -= 1 }
            if q == de, f - q >= 3, b[q..<(q + 3)].elementsEqual([45, 45, 45]) || b[q..<(q + 3)].elementsEqual([46, 46, 46]), f - q == 3 || b[q + 3] == 32 {
                // Só o primeiro documento do arquivo.
                if comecou || b[q] == 46 { break }
                comecou = true
            } else if q < f, b[q] != 35, !(b[q] == 37 && !comecou && linhas.isEmpty) {
                comecou = true
                // O YAML não aceita tab no recuo: a linha fica como a mais funda de todas, para só ela se perder.
                linhas.append(Linha(numero: n, recuo: tab ? 1 << 30 : q - de, de: q, ate: f, tab: tab))
            }
            de = ate + 1; n += 1
        }
    }

    mutating func tudo() -> NoYAML {
        let r = bloco(0, 0)
        if i < linhas.count { falhou(linhas[i].numero) }
        return r
    }
    /// O arquivo inteiro como um valor em linha, que é o caso do JSON.
    mutating func json() -> NoYAML? {
        guard avancar(-1) else { return nil }
        return emLinha(-1, 0)
    }

    // MARK: em bloco

    private func item(_ l: Linha) -> Bool { b[l.de] == 45 && (l.de + 1 == l.ate || b[l.de + 1] == 32) }
    private mutating func pular(_ recuo: Int) { while i < linhas.count, linhas[i].recuo > recuo { i += 1 } }
    /// Linhas mais para dentro do que deviam: não pertencem a nada.
    private mutating func sobras(_ recuo: Int) { if i < linhas.count, linhas[i].recuo > recuo { falhou(linhas[i].numero); pular(recuo) } }

    private mutating func bloco(_ minimo: Int, _ fundo: Int) -> NoYAML {
        altura = 0
        guard i < linhas.count, linhas[i].recuo >= minimo else { return .nada }
        let l = linhas[i]
        nos += 1
        guard !l.tab, fundo < Self.niveis, nos < Self.itens else { falhou(l.numero); i += 1; pular(minimo - 1); return .oculto }
        if item(l) { return lista(l.recuo, fundo) }
        if chave(l) != nil { return mapa(l.recuo, fundo) }
        i += 1
        return valor(l.de, l, minimo - 1, fundo, emMapa: false)
    }
    private mutating func lista(_ recuo: Int, _ fundo: Int) -> NoYAML {
        var r: [ItemYAML] = [], alto = 0
        while i < linhas.count, linhas[i].recuo == recuo, item(linhas[i]), nos < Self.itens {
            let l = linhas[i]; var q = l.de + 1
            while q < l.ate, b[q] == 32 { q += 1 }
            nos += 1
            if q == l.ate || b[q] == 35 { i += 1; r.append(ItemYAML(linha: l.numero, no: valor(l.ate, l, recuo, fundo, emMapa: false))) }
            else {
                // "- nome: x" abre um mapa que continua nas linhas de baixo: o resto da linha vira uma linha própria, mais para dentro.
                linhas[i].recuo = recuo + q - l.de; linhas[i].de = q
                r.append(ItemYAML(linha: l.numero, no: bloco(recuo + 1, fundo + 1)))
            }
            alto = max(alto, altura + 1); sobras(recuo)
        }
        altura = alto; return .lista(r)
    }
    private mutating func mapa(_ recuo: Int, _ fundo: Int) -> NoYAML {
        var m = MapaYAML(), alto = 0
        while i < linhas.count, linhas[i].recuo == recuo, nos < Self.itens {
            let l = linhas[i]
            if item(l) { break }
            i += 1; nos += 1
            guard !l.tab, let (nome, q) = chave(l) else { falhou(l.numero); pular(recuo); continue }
            let v = protegido(nome) { $0.valor(q, l, recuo, fundo, emMapa: true) }
            alto = max(alto, altura + 1); sobras(recuo)
            if nome == "<<" { m.juntar.append(v) }
            else if m.valores[nome] == nil { m.chaves.append(nome); m.valores[nome] = ItemYAML(linha: l.numero, no: v) }
            else { falhou(l.numero) }
        }
        altura = alto; return .mapa(m)
    }
    private mutating func protegido(_ nome: String, _ ler: (inout Self) -> NoYAML) -> NoYAML {
        guard !estrito, Self.ocultas.contains(nome) else { return ler(&self) }
        ocultando += 1; defer { ocultando -= 1 }
        _ = ler(&self); altura = 0; return .oculto
    }
    /// O nome antes dos dois-pontos e onde o valor começa.
    private func chave(_ l: Linha) -> (String, Int)? {
        var q = l.de, nome: String
        if b[q] == 34 || b[q] == 39 {
            guard let f = b[(q + 1)..<l.ate].firstIndex(of: b[q]) else { return nil }
            nome = String(decoding: b[(q + 1)..<f], as: UTF8.self); q = f + 1
            while q < l.ate, b[q] == 32 { q += 1 }
            guard q < l.ate, b[q] == 58, q + 1 == l.ate || b[q + 1] == 32 || b[q + 1] == 9 else { return nil }
            // Aqui o texto da chave ainda está cru: "h\x6fst" é "host" para o Docker.
            if estrito, nome.utf8.contains(92) { return nil }
        } else {
            guard !"[{&*!|>%@`".utf8.contains(b[q]), !(estrito && pergunta(q, l.ate)) else { return nil }
            while q < l.ate, !(b[q] == 58 && (q + 1 == l.ate || b[q + 1] == 32 || b[q + 1] == 9)) { if b[q] == 35, b[q - 1] == 32 { return nil }; q += 1 }
            guard q < l.ate, q > l.de else { return nil }
            nome = aparado(b[l.de..<q])
        }
        return nome.utf8.count <= 200 ? (nome, q + 1) : nil
    }

    /// O sistema também tira espaços que ninguém vê, e que para o Docker fazem parte do nome.
    private func aparado(_ t: ArraySlice<UInt8>) -> String {
        guard estrito else { return String(decoding: t, as: UTF8.self).trimmingCharacters(in: .whitespaces) }
        return String(decoding: t.drop { $0 == 32 }.reversed().drop { $0 == 32 }.reversed(), as: UTF8.self)
    }
    /// "? " abre uma chave escrita por extenso.
    private func pergunta(_ q: Int, _ ate: Int) -> Bool { b[q] == 63 && (q + 1 >= ate || b[q + 1] == 32) }

    private mutating func valor(_ inicio: Int, _ l: Linha, _ recuo: Int, _ fundo: Int, emMapa: Bool) -> NoYAML {
        p = inicio; fim = l.ate; numero = l.numero; altura = 0
        let ancora = marcas(), no: NoYAML
        if p >= fim || b[p] == 35 {
            // A lista de uma chave pode ficar na mesma coluna que ela.
            let embaixo = i < linhas.count && (linhas[i].recuo > recuo || emMapa && linhas[i].recuo == recuo && item(linhas[i]))
            no = embaixo ? bloco(linhas[i].recuo, fundo + 1) : .nada
        } else {
            switch b[p] {
            case 124, 62:
                // Só "|", ">", "|-" e ">+": com um número, quem manda no recuo é o arquivo.
                if estrito, p + 1 < fim, !(p + 2 == fim && [43, 45].contains(b[p + 1])) { falhou(l.numero) }
                pular(recuo); no = .oculto
            case 42:
                no = apelido()
                // "*x : 1" é uma chave, e não um valor.
                if estrito { while p < fim, b[p] == 32 { p += 1 }; if p < fim, b[p] != 35 { falhou(l.numero) } }
            case 123, 91, 34, 39:
                let comeco = numero, lido = emLinha(recuo, fundo)
                while p < fim, b[p] == 32 || b[p] == 9 { p += 1 }
                if let lido, p >= fim || b[p] == 35 { no = lido } else { falhou(lido == nil ? comeco : numero); pular(recuo); no = .oculto; altura = 0 }
            default:
                if estrito, pergunta(p, fim) { falhou(l.numero) }
                var t = solto()
                if estrito, i < linhas.count && linhas[i].recuo > recuo || t.utf8.last == 58 || zip(t.utf8, t.utf8.dropFirst()).contains(where: { $0 == (58, 32) }) { falhou(l.numero) }
                while i < linhas.count, linhas[i].recuo > recuo, !item(linhas[i]), chave(linhas[i]) == nil {
                    p = linhas[i].de; fim = linhas[i].ate; i += 1
                    if t.utf8.count < 2000 { t += " " + solto() }
                }
                no = Self.simples(t)
            }
        }
        if let ancora { ancoras[ancora] = ocultando > 0 ? (.oculto, 0) : (no, altura) }
        return no
    }
    /// Pula `&nome` e `!tipo` e devolve o nome da âncora.
    private mutating func marcas() -> String? {
        var nome: String?
        while true {
            while p < fim, b[p] == 32 || b[p] == 9 { p += 1 }
            guard p < fim, b[p] == 38 || b[p] == 33 else { return nome }
            let ancora = b[p] == 38, t = palavra()
            // "!!binary" guarda o texto embaralhado.
            // Repetido, o mesmo nome valeria um texto para nós e outro para o Docker: ele o anota no começo do trecho, e nós, no fim.
            if ancora { nome = t; if estrito, !ditas.insert(t).inserted { falhou(numero) } } else if estrito { falhou(numero) }
        }
    }
    /// O nome depois de `&`, `*` ou `!`.
    private mutating func palavra() -> String {
        let de = p + 1; p = de
        while p < fim, ![32, 9, 44, 93, 125].contains(b[p]) { p += 1 }
        // Cortado, um nome comprido seria igual a outro com o mesmo começo.
        if estrito, !(1...100).contains(p - de) || !b[de..<p].allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }) { falhou(numero) }
        return String(decoding: b[de..<p].prefix(100), as: UTF8.self)
    }
    private mutating func apelido() -> NoYAML {
        altura = 0
        guard let v = ancoras[palavra()], v.altura < Self.niveis else { falhou(numero); return .oculto }
        if ocultando > 0 { return .oculto }
        altura = v.altura; return v.no
    }
    /// Texto sem aspas até o fim da linha ou até um comentário.
    private mutating func solto() -> String {
        let de = p
        while p < fim, !(b[p] == 35 && p > de && b[p - 1] == 32) { p += 1 }
        return aparado(b[de..<p])
    }
    private static func simples(_ t: String) -> NoYAML { t.isEmpty || t == "~" || t == "null" ? .nada : .texto(t) }

    // MARK: em linha

    /// O que está entre colchetes, chaves ou aspas pode continuar nas linhas de baixo.
    private mutating func avancar(_ recuo: Int) -> Bool {
        guard i < linhas.count, linhas[i].recuo > recuo || b[linhas[i].de] == 93 || b[linhas[i].de] == 125 else { return false }
        p = linhas[i].de; fim = linhas[i].ate; numero = linhas[i].numero; i += 1
        return true
    }
    /// O próximo caractere que importa, ou nada se o texto acabou.
    private mutating func seguinte(_ recuo: Int) -> UInt8? {
        while true {
            while p < fim, b[p] == 32 || b[p] == 9 || b[p] == 13 { p += 1 }
            // Depois de um sinal, "#" abre um comentário para o Docker mesmo sem espaço antes.
            if p < fim, b[p] == 35, estrito, p > 0, ![32, 9, 10].contains(b[p - 1]) { falhou(numero) }
            if p < fim, !(b[p] == 35 && p > 0 && [32, 9, 10].contains(b[p - 1])) { return b[p] }
            if !avancar(recuo) { p = fim; return nil }
        }
    }
    /// Nulo quando não fecha ou não dá para entender.
    private mutating func emLinha(_ recuo: Int, _ fundo: Int) -> NoYAML? {
        nos += 1
        guard fundo < Self.niveis, nos < Self.itens, seguinte(recuo) != nil else { return nil }
        let ancora = marcas()
        guard let c = seguinte(recuo) else { return nil }
        let no: NoYAML; var alto = 0
        altura = 0
        switch c {
        case 91:
            var r: [ItemYAML] = []; p += 1
            while true {
                guard let c = seguinte(recuo) else { return nil }
                if c == 93 { p += 1; break }
                let n = numero
                guard let v = emLinha(recuo, fundo + 1), let d = seguinte(recuo), d == 44 || d == 93 else { return nil }
                alto = max(alto, altura + 1)
                r.append(ItemYAML(linha: n, no: v)); if d == 44 { p += 1 }
            }
            no = .lista(r); altura = alto
        case 123:
            var m = MapaYAML(); p += 1
            while true {
                guard let c = seguinte(recuo) else { return nil }
                if c == 125 { p += 1; break }
                let n = numero
                // Uma chave com âncora, apelido, tipo ou escrita por extenso.
                if estrito, [33, 38, 42, 63].contains(c) { falhou(n) }
                guard let nome = c == 34 || c == 39 ? aspas(recuo) : soltoEmLinha(recuo), let d = seguinte(recuo) else { return nil }
                var v = NoYAML.nada
                if d == 58 {
                    p += 1
                    guard let e = seguinte(recuo) else { return nil }
                    if e != 44, e != 125 {
                        var ok = true
                        v = protegido(nome) { l in if let x = l.emLinha(recuo, fundo + 1) { return x }; ok = false; return .oculto }
                        if !ok { return nil }
                        alto = max(alto, altura + 1)
                    }
                }
                guard let f = seguinte(recuo), f == 44 || f == 125 else { return nil }
                if f == 44 { p += 1 }
                if nome == "<<" { m.juntar.append(v) } else if m.valores[nome] == nil { m.chaves.append(nome); m.valores[nome] = ItemYAML(linha: n, no: v) } else if estrito { falhou(n) }
            }
            no = .mapa(m); altura = alto
        case 34, 39:
            guard let t = aspas(recuo) else { return nil }
            no = .texto(t)
        case 42: no = apelido()
        default:
            if estrito, c == 63 { falhou(numero) }
            guard let t = soltoEmLinha(recuo) else { return nil }
            no = Self.simples(t)
        }
        if let ancora { ancoras[ancora] = ocultando > 0 ? (.oculto, 0) : (no, altura) }
        return no
    }
    private mutating func soltoEmLinha(_ recuo: Int) -> String? {
        let de = p
        while p < fim, ![44, 91, 93, 123, 125].contains(b[p]) || b[p] == 123 && p > de && b[p - 1] == 36 {
            // "${X:-1}" sem aspas não é um mapa.
            if b[p] == 123 { if estrito { falhou(numero) }; while p < fim, b[p] != 125 { p += 1 }; if p < fim { p += 1 }; continue }
            if b[p] == 58, p + 1 == fim || [32, 9, 44, 93, 125].contains(b[p + 1]) { break }
            if b[p] == 35, p > de, b[p - 1] == 32 { break }
            p += 1
        }
        // Cortado, um caminho comprido pareceria ficar no projeto: o fim dele é que leva para fora.
        if estrito, p - de > 4000 { falhou(numero) }
        return p > de ? aparado(b[de..<p].prefix(4000)) : nil
    }
    private mutating func aspas(_ recuo: Int) -> String? {
        let q = b[p]; var r: [UInt8] = []; p += 1
        while true {
            // Entre aspas, uma linha que começa com "#" não é comentário, e aqui ela já foi pulada.
            if p >= fim { if estrito { falhou(numero) }; guard avancar(recuo) else { return nil }; r.append(32); continue }
            let c = b[p]; p += 1
            if c == q {
                if q == 39, p < fim, b[p] == 39 { r.append(39); p += 1; continue }
                return String(decoding: r, as: UTF8.self)
            }
            guard c == 92, q == 34, p < fim else { r.append(c); continue }
            let e = b[p]; p += 1
            if estrito, ![34, 47, 92, 110, 116].contains(e) { falhou(numero) }
            switch e {
            case 110, 114, 116: r.append(!estrito ? 32 : e == 110 ? 10 : 9)
            case 120, 117, 85:
                var n = numeroHex(e == 120 ? 2 : e == 117 ? 4 : 8)
                // Fora do primeiro bloco do Unicode, o JSON escreve o caractere em duas metades.
                if (0xD800..<0xDC00).contains(n), p + 1 < fim, b[p] == 92, b[p + 1] == 117 { p += 2; let m = numeroHex(4); n = (0xDC00..<0xE000).contains(m) ? 0x10000 + (n - 0xD800) << 10 + (m - 0xDC00) : 0xFFFD }
                r += Array(String(Character(Unicode.Scalar(n) ?? "\u{FFFD}")).utf8)
            default: r.append(e)
            }
        }
    }
    private mutating func numeroHex(_ letras: Int) -> UInt32 {
        let t = b[p..<min(p + letras, fim)]; p += t.count
        return UInt32(String(decoding: t, as: UTF8.self), radix: 16) ?? 0xFFFD
    }
}
