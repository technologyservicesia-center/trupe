import Foundation

/// Diz se dá para subir um Compose sem entregar o Mac a ele. O projeto pode ter vindo de um desconhecido, e um Compose pode abrir
/// qualquer pasta do Mac, mandar no Docker ou usar a rede daqui. É uma lista do que é conhecido, e não do que é perigoso: opção nova ou linha
/// que não dá para entender é recusada. Quem confia no projeto usa o terminal.
public enum ComposeConfiavel {
    public struct Leitura: Sendable, Equatable {
        /// Por que a Trupe não sobe este arquivo, em frases prontas. Vazio: pode subir.
        public let motivos: [String]
        public let servicos: [ServicoCompose]
        /// Como o projeto se chama no Docker: o nome escrito no arquivo ou o da pasta.
        public let nome: String?
        /// As redes que o arquivo usa e não cria. Sem elas, o Docker não sobe nada.
        public let redesDeFora: [String]
        /// O que foi conferido. Se mudar depois da pergunta, a resposta não vale mais.
        let texto: String
    }

    /// Vazio: pode subir.
    public static func motivos(_ texto: String, arquivo: URL, projeto: URL) -> [String] { ler(texto, arquivo: arquivo, projeto: projeto).motivos }

    /// Lê do disco e confere. Rode fora da thread principal.
    public static func ler(_ arquivo: URL, projeto: URL) -> Leitura {
        do {
            let d = try ArquivoTexto.ler(ArquivoTexto.real(arquivo, dentroDe: projeto), ate: LeitorCompose.limite)
            // O Docker decide sozinho como ler outra codificação: aqui, só a comum.
            guard let t = String(data: d, encoding: .utf8) else { return recusada("Este arquivo não é um texto comum.") }
            return ler(t, arquivo: arquivo, projeto: projeto)
        } catch ErroArquivo.grande { return recusada("O arquivo é grande demais para conferir.") } catch { return recusada("Não deu para ler o arquivo.") }
    }
    private static func recusada(_ m: String) -> Leitura { Leitura(motivos: [m], servicos: [], nome: nil, redesDeFora: [], texto: "") }

    static func ler(_ texto: String, arquivo: URL, projeto: URL) -> Leitura {
        guard texto.utf8.count <= LeitorCompose.limite else { return recusada("O arquivo é grande demais para conferir.") }
        var c = Conferente(arquivo: arquivo, projeto: projeto)
        c.conferir(texto)
        // A pergunta mostra os serviços pela outra leitura, que esconde o que pode ser senha. O que ela não conseguir mostrar não sobe às escondidas.
        let v = LeitorCompose.ler(texto, arquivo: arquivo.lastPathComponent)
        return Leitura(motivos: c.frases.isEmpty && !v.recados.isEmpty ? ["Não dá para mostrar tudo o que este arquivo sobe. " + v.recados[0]] : c.frases, servicos: v.servicos, nome: c.nome, redesDeFora: c.redes, texto: texto)
    }

    /// O nome que o Docker daria a uma pasta: só letras minúsculas sem acento, números, "-" e "_".
    static func nomeDaPasta(_ p: String) -> String? {
        let l = p.lowercased().utf8.filter { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }.drop { $0 == 45 || $0 == 95 }
        return l.isEmpty ? nil : String(decoding: l.prefix(ComposeMac.maiorNome), as: UTF8.self)
    }
}

/// Os textos do arquivo são comparados byte a byte: para o Swift, uma barra com um acento grudado já não é uma barra; para o Docker, é.
private struct Conferente {
    /// A pasta do arquivo, de onde saem os caminhos escritos nele, e a do projeto. As duas sem atalhos.
    private let pasta: String?, projeto: String?, nomeDaPasta: String?
    private var motivos: [String] = [], visitas = 0
    private(set) var nome: String?, redes: [String] = []

    init(arquivo: URL, projeto: URL) {
        let p = arquivo.deletingLastPathComponent()
        pasta = Self.real(p.path); self.projeto = Self.real(projeto.path); nomeDaPasta = ComposeConfiavel.nomeDaPasta(p.standardizedFileURL.lastPathComponent)
    }

    /// Quantos a pessoa lê, e quantos vale a pena juntar: um arquivo estragado teria um por linha.
    private static let maximo = 8, teto = 100
    var frases: [String] { motivos.count > Self.maximo ? motivos.prefix(Self.maximo) + ["E mais \(motivos.count == Self.teto ? "de " : "")\(motivos.count - Self.maximo) motivos parecidos."] : motivos }
    private mutating func recusar(_ t: String, _ linha: Int? = nil) {
        guard motivos.count < Self.teto else { return }
        let f = (linha.map { t.hasSuffix(")") ? "\(t.dropLast()), linha \($0))" : "\(t) (linha \($0))" } ?? t) + "."
        if !motivos.contains(f) { motivos.append(f) }
    }
    private mutating func naoEntendi(_ linha: Int) { recusar("Tem uma parte que a Trupe não entendeu", linha) }
    private mutating func naoConheco(_ quem: String, _ chave: String, _ linha: Int) { recusar("\(quem) usa “\(LeitorCompose.mostrar(chave).prefix(40))”, que a Trupe não conhece", linha) }

    // MARK: o arquivo

    mutating func conferir(_ texto: String) {
        nome = nomeDaPasta
        guard pasta != nil, projeto != nil else { return recusar("Não deu para achar a pasta do projeto") }
        linhas(texto)
        var l = LeitorYAML(Array(texto.utf8), estrito: true)
        let tudo = l.tudo()
        for n in l.falhas.sorted() { naoEntendi(n) }
        guard case .mapa(let raiz) = tudo else { return recusar("Não achei nenhum serviço no arquivo") }
        var temServico = false
        for (c, i) in campos(raiz) {
            switch c {
            case "services": temServico = servicos(i) || temServico
            case "volumes": cada(i) { $0.volume($1, $2) }
            case "networks": cada(i) { $0.rede($1, $2) }
            case "secrets": cada(i) { $0.guardado("O segredo “\($1)”", $2) }
            case "configs": cada(i) { $0.guardado("A configuração “\($1)”", $2) }
            case "name":
                if let t = escrito(i), ComposeMac.nomeValido(t) { nome = t } else { nome = nil; recusar("O nome do projeto não está escrito de um jeito que dê para conferir", i.linha) }
            case "include": recusar("O arquivo puxa partes de outros arquivos (include)", i.linha)
            case "version": break
            default: if !extensao(c) { naoConheco("O arquivo", c, i.linha) }
            }
        }
        if !temServico { recusar("Não achei nenhum serviço no arquivo") }
        if nome == nil, motivos.isEmpty { recusar("A pasta do projeto precisa ter letras ou números no nome") }
        // O Docker lê o `.env` sozinho para preencher as variáveis. Aqui só se olha onde ele está, nunca o que tem dentro.
        if let p = pasta, Self.eAtalho(p + "/.env"), !dentro(".env") { recusar("O “.env” é um atalho para um arquivo de fora do projeto") }
        if visitas > Self.maximoVisitas { recusar("O arquivo é grande demais para conferir") }
    }

    /// O que o Docker lê de outro jeito: quebras de linha que não são "\n", tab, e um segundo documento, que ele junta ao primeiro.
    private mutating func linhas(_ texto: String) {
        var n = 1, antes: Unicode.Scalar = "\n", comentario = false, vazia = true, conteudo = false, primeiro = true
        for c in texto.unicodeScalars {
            defer { antes = c; primeiro = false }
            if antes == "\r", c != "\n" { naoEntendi(n) }
            if c == "\n" { n += 1; comentario = false; vazia = true; continue }
            if c == "\r" || primeiro && c.value == 0xFEFF { continue }
            if vazia, c != " ", c != "\t" { vazia = false; comentario = c == "#" }
            // Um espaço que não é o comum, ou uma letra que ninguém vê, faz parte do nome para o Docker.
            if !comentario, c != " ", [.spaceSeparator, .format].contains(c.properties.generalCategory) { naoEntendi(n) }
            // Num comentário, o tab não separa nada; uma quebra escondida, sim.
            if c == "\t" ? !comentario : c.value == 0xFEFF || [.control, .lineSeparator, .paragraphSeparator].contains(c.properties.generalCategory) { naoEntendi(n) }
        }
        if antes == "\r" { naoEntendi(n) }
        for (i, l) in texto.utf8.split(separator: 10, omittingEmptySubsequences: false).enumerated() {
            var l = Array(l); if i == 0, l.starts(with: [0xEF, 0xBB, 0xBF]) { l.removeFirst(3) }
            while let u = l.last, u == 13 || u == 32 { l.removeLast() }
            guard let p = l.first(where: { $0 != 32 }), p != 35 else { continue }
            let marca = l.starts(with: [45, 45, 45]) || l.starts(with: [46, 46, 46])
            if marca ? conteudo || l != [45, 45, 45] : l[0] == 37 { recusar("O arquivo tem mais de uma parte dentro dele", i + 1) }
            conteudo = true
        }
    }

    // MARK: um serviço

    /// Ficam dentro do container, ou só dizem como ele se comporta.
    private static let livres: Set<String> = [
        "image", "container_name", "hostname", "domainname", "command", "entrypoint", "environment", "labels", "annotations", "depends_on", "expose", "ports", "restart", "healthcheck", "working_dir", "user", "group_add",
        "init", "tty", "stdin_open", "stop_grace_period", "stop_signal", "networks", "links", "dns", "dns_search", "dns_opt", "extra_hosts", "mac_address", "profiles", "cap_drop", "read_only", "tmpfs", "shm_size", "ulimits", "sysctls",
        "platform", "pull_policy", "attach", "scale", "mem_limit", "mem_reservation", "memswap_limit", "mem_swappiness", "cpus", "cpu_count", "cpu_percent", "cpu_shares", "cpu_period", "cpu_quota", "cpuset", "pids_limit", "oom_score_adj",
        // Os nomes: de onde cada um vem é conferido no fim do arquivo, em `guardado`.
        "secrets", "configs",
    ]
    /// Os que o Docker já dá a qualquer container, e dois que bancos de dados pedem e não alcançam o Mac.
    private static let poderes: Set<String> = ["AUDIT_WRITE", "CHOWN", "DAC_OVERRIDE", "FOWNER", "FSETID", "KILL", "MKNOD", "NET_BIND_SERVICE", "NET_RAW", "SETFCAP", "SETGID", "SETPCAP", "SETUID", "SYS_CHROOT", "IPC_LOCK", "SYS_NICE"]

    private mutating func servicos(_ i: ItemYAML) -> Bool {
        guard case .mapa(let m) = i.no else { naoEntendi(i.linha); return false }
        let l = campos(m)
        if l.count > LeitorCompose.maximo { recusar("O arquivo tem serviços demais para conferir") }
        for (n, s) in l.prefix(LeitorCompose.maximo) {
            guard !n.isEmpty, n.utf8.allSatisfy({ Self.letra($0) || [45, 46, 95].contains($0) }), case .mapa(let m) = s.no else { naoEntendi(s.linha); continue }
            let quem = "O serviço “\(LeitorCompose.mostrar(n).prefix(40))”"
            for (c, v) in campos(m) { campo(quem, c, v) }
        }
        return !l.isEmpty
    }
    private mutating func campo(_ quem: String, _ c: String, _ v: ItemYAML) {
        let daqui = "\(quem) usa a rede ou os programas do próprio Mac"
        switch c {
        case _ where Self.livres.contains(c) || extensao(c): break
        case "volumes": for x in lista(v) { pastaDoServico(quem, x) }
        case "env_file":
            for x in lista(v, sozinho: true) {
                if case .mapa(let m) = x.no {
                    for (k, y) in campos(m) { if k == "path" { caminho(quem, "lê um arquivo", y) } else if !["required", "format"].contains(k) { naoConheco(quem, k, y.linha) } }
                } else { caminho(quem, "lê um arquivo", x) }
            }
        case "build": montar(quem, v)
        case "privileged", "use_api_socket": if escrito(v) != "false" { recusar(c == "privileged" ? "\(quem) pede poderes de administrador (privileged)" : "\(quem) quer mandar no Docker deste Mac", v.linha) }
        case "network_mode": if !(escrito(v).map { ["bridge", "none"].contains($0) || $0.utf8.starts(with: "service:".utf8) && !Self.variavel($0) } ?? false) { recusar(daqui, v.linha) }
        case "pid", "ipc", "uts", "userns_mode", "cgroup", "cgroup_parent": recusar(daqui, v.linha)
        case "devices", "device_cgroup_rules", "gpus", "runtime": recusar("\(quem) pede acesso direto a aparelhos do Mac (\(c))", v.linha)
        case "cap_add":
            for x in lista(v) where !(escrito(x).map { Self.poderes.contains($0.hasPrefix("CAP_") ? String($0.dropFirst(4)) : $0) } ?? false) { recusar("\(quem) pede um poder que quase nenhum programa precisa (cap_add)", x.linha) }
        case "security_opt": for x in lista(v) where !["no-new-privileges", "no-new-privileges:true", "no-new-privileges=true"].contains(escrito(x)) { recusar("\(quem) desliga uma proteção do Docker (security_opt)", x.linha) }
        case "volumes_from", "external_links": recusar("\(quem) usa outros containers deste Mac (\(c))", v.linha)
        case "extends": recusar("\(quem) copia partes de outro lugar (extends)", v.linha)
        case "logging":
            for (k, y) in mapa(v) {
                if k == "driver" { if !["json-file", "local", "none"].contains(escrito(y)) { recusar("\(quem) manda os registros para outro lugar", y.linha) } }
                else if k != "options" { naoConheco(quem, k, y.linha) }
            }
        case "deploy":
            for (k, y) in mapa(v) {
                if k == "resources" {
                    for (_, z) in mapa(y) { for (r, w) in mapa(z) where !["cpus", "memory", "pids"].contains(r) { r == "devices" ? recusar("\(quem) pede acesso direto a aparelhos do Mac (devices)", w.linha) : naoConheco(quem, r, w.linha) } }
                } else if !["mode", "replicas", "labels", "update_config", "rollback_config", "restart_policy", "placement", "endpoint_mode"].contains(k) { naoConheco(quem, k, y.linha) }
            }
        default: naoConheco(quem, c, v.linha)
        }
    }

    /// "origem:destino:opções" ou por extenso.
    private mutating func pastaDoServico(_ quem: String, _ x: ItemYAML) {
        if case .mapa(let m) = x.no {
            var tipo: String?, origem: ItemYAML?
            for (k, y) in umaVez(campos(m)) {
                switch k {
                case "type": tipo = escrito(y)
                case "source": origem = y
                case "target", "read_only", "tmpfs", "consistency": break
                case "bind", "volume": for (r, w) in mapa(y) where !["create_host_path", "selinux", "nocopy", "subpath"].contains(r) { naoConheco(quem, r, w.linha) }
                default: naoConheco(quem, k, y.linha)
                }
            }
            switch tipo {
            case "bind": if let origem { caminho(quem, "abre uma pasta", origem) } else { naoEntendi(x.linha) }
            case "volume": if let origem { guard let t = escrito(origem), nomeDeVolume(t) else { return variavelOuTorto(quem, origem) } }
            case "tmpfs": break
            default: naoEntendi(x.linha)
            }
            return
        }
        guard let t = escrito(x), !Self.variavel(t) else { return variavelOuTorto(quem, x) }
        let p = t.utf8.split(separator: 58, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        // Só o lado de dentro: o Docker cria um lugar vazio para ele.
        if p.count == 1, t.utf8.first == 47 { return }
        guard (2...3).contains(p.count), p[1].utf8.first == 47, p.count == 2 || p[2].utf8.split(separator: 44).allSatisfy({ ["ro", "rw", "z", "Z", "nocopy", "cached", "delegated", "consistent", "private", "rprivate"].contains(String(decoding: $0, as: UTF8.self)) }) else { return naoEntendi(x.linha) }
        if let c = p[0].utf8.first, [46, 47, 126].contains(c) { lugar(quem, "abre uma pasta", p[0], x.linha) } else if !nomeDeVolume(p[0]) { naoEntendi(x.linha) }
    }
    private mutating func variavelOuTorto(_ quem: String, _ x: ItemYAML) {
        if let t = escrito(x), Self.variavel(t) { recusar("\(quem) abre uma pasta, mas o lugar vem de uma variável e não dá para saber qual é", x.linha) } else { naoEntendi(x.linha) }
    }
    /// Com uma letra só, o Docker entende como um disco do Windows.
    private func nomeDeVolume(_ t: String) -> Bool { t.utf8.count > 1 && Self.letra(t.utf8.first ?? 0) && t.utf8.allSatisfy { Self.letra($0) || [45, 46, 95].contains($0) } }

    /// A receita da imagem. Só o que está dentro do projeto vai para o Docker.
    private mutating func montar(_ quem: String, _ v: ItemYAML) {
        var contexto: ItemYAML? = v, receita: ItemYAML?
        if case .mapa(let m) = v.no {
            contexto = nil
            for (k, y) in umaVez(campos(m)) {
                switch k {
                case "context": contexto = y
                case "dockerfile": receita = y
                case "args", "target", "labels", "dockerfile_inline", "no_cache", "pull", "platforms", "shm_size", "ulimits", "extra_hosts", "secrets": break
                case "network": if !["none", "default"].contains(escrito(y)) { recusar("\(quem) usa a rede ou os programas do próprio Mac", y.linha) }
                case "ssh": recusar("\(quem) usa as suas chaves de acesso a servidores (ssh)", y.linha)
                case "privileged", "entitlements": recusar("\(quem) pede poderes de administrador (\(k))", y.linha)
                default: if !extensao(k) { naoConheco(quem, k, y.linha) }
                }
            }
        }
        let c: String, linha = contexto?.linha ?? v.linha
        if let contexto { guard let t = escrito(contexto) else { return naoEntendi(linha) }; c = t } else { c = "." }
        let r = receita.map { escrito($0) } ?? "Dockerfile"
        guard let r, !Self.variavel(c), !Self.variavel(r) else { return recusar("\(quem) é montado a partir de um lugar escolhido por uma variável", linha) }
        let deFora = ["http://", "https://", "git://", "ssh://", "git@", "github.com/"].contains { c.lowercased().utf8.starts(with: $0.utf8) }
        if deFora { return recusar("\(quem) é montado a partir de um endereço da internet", linha) }
        guard let u = juntar(c), Self.ePasta(u) else { return recusar("\(quem) é montado a partir de uma pasta que não existe aqui: \(LeitorCompose.mostrar(c).prefix(80))", linha) }
        guard dentro(c), dentro(r, de: u) else { return recusar("\(quem) é montado com arquivos do Mac de fora do projeto", linha) }
    }

    // MARK: o que os serviços usam

    private mutating func volume(_ n: String, _ i: ItemYAML) {
        for (k, y) in mapa(i) {
            switch k {
            case "driver" where escrito(y) == "local", "external" where escrito(y) == "false", "labels": break
            // Um "volume" pode ser, na verdade, uma pasta qualquer do Mac.
            case "driver", "driver_opts": recusar("O lugar de guardar dados “\(n)” pode abrir uma pasta do Mac (\(k))", y.linha)
            case "external", "name": recusar("O lugar de guardar dados “\(n)” pode ser o de outro projeto (\(k))", y.linha)
            default: if !extensao(k) { naoConheco("O lugar de guardar dados “\(n)”", k, y.linha) }
            }
        }
    }
    private mutating func rede(_ n: String, _ i: ItemYAML) {
        var fora = false, comNome = n
        for (k, y) in umaVez(mapa(i)) {
            switch k {
            case "labels", "internal", "attachable", "enable_ipv4", "enable_ipv6": break
            case "driver" where escrito(y) == "bridge", "external" where escrito(y) == "false": break
            case "external" where escrito(y) == "true": fora = true
            case "external":
                guard case .mapa(let m) = y.no, m.juntar.isEmpty, m.chaves == ["name"], let t = m.escrito("name") else { naoEntendi(y.linha); continue }
                fora = true; comNome = t
            case "name": if let t = escrito(y) { comNome = t } else { naoEntendi(y.linha) }
            case "ipam": for (r, w) in mapa(y) where r != "config" && !(r == "driver" && escrito(w) == "default") { naoConheco("A rede “\(n)”", r, w.linha) }
            case "driver", "driver_opts": recusar("A rede “\(n)” pode usar a rede do próprio Mac (\(k))", y.linha)
            default: if !extensao(k) { naoConheco("A rede “\(n)”", k, y.linha) }
            }
        }
        if comNome == "host" || !nomeDeVolume(comNome) && comNome != n { recusar("A rede “\(n)” pode ser a do próprio Mac", i.linha) }
        else if fora { let x = LeitorCompose.mostrar(comNome); if !redes.contains(x) { redes.append(x) } }
    }
    private mutating func guardado(_ quem: String, _ i: ItemYAML) {
        for (k, y) in mapa(i) { if k == "file" { caminho(quem, "lê um arquivo", y) } else if !["environment", "content", "labels"].contains(k), !extensao(k) { naoConheco(quem, k, y.linha) } }
    }
    /// Aqui, um nome que começa com "x-" é um nome como outro qualquer, e não uma anotação.
    private mutating func cada(_ i: ItemYAML, _ f: (inout Self, String, ItemYAML) -> Void) { for (n, x) in mapa(i) { f(&self, String(LeitorCompose.mostrar(n).prefix(40)), x) } }

    // MARK: caminhos

    private mutating func caminho(_ quem: String, _ oQue: String, _ i: ItemYAML) {
        guard let t = escrito(i) else { return naoEntendi(i.linha) }
        if Self.variavel(t) { recusar("\(quem) \(oQue), mas o lugar vem de uma variável e não dá para saber qual é", i.linha) } else { lugar(quem, oQue, t, i.linha) }
    }
    private mutating func lugar(_ quem: String, _ oQue: String, _ t: String, _ linha: Int) {
        if dentro(t) { return }
        if t.utf8.elementsEqual("/var/run/docker.sock".utf8) || (t as NSString).lastPathComponent.hasPrefix("docker") && t.hasSuffix(".sock") { return recusar("\(quem) quer mandar no Docker deste Mac (docker.sock)", linha) }
        recusar("\(quem) \(oQue) do Mac de fora do projeto: \(LeitorCompose.mostrar(t).prefix(80))", linha)
    }
    /// Do jeito do Docker: os ".." saem pelo texto, antes de olhar o disco. "~" é sempre a pasta pessoal.
    private func juntar(_ t: String, de base: String? = nil) -> String? {
        guard let base = base ?? pasta, !t.isEmpty, t.utf8.first != 126, !t.utf8.contains(0) else { return nil }
        var r: [String] = []
        for p in ((t.utf8.first == 47 ? "" : base + "/") + t).utf8.split(separator: 47).map({ String(decoding: $0, as: UTF8.self) }) { if p == ".." { _ = r.popLast() } else if p != "." { r.append(p) } }
        return "/" + r.joined(separator: "/")
    }
    private func dentro(_ t: String, de base: String? = nil) -> Bool {
        guard let projeto, let c = juntar(t, de: base), let r = Self.real(c) else { return false }
        return r == projeto || r.utf8.starts(with: (projeto + "/").utf8)
    }
    /// Sem atalhos. O que ainda não existe conta a partir da última pasta que existe; um atalho quebrado não leva a lugar nenhum.
    private static func real(_ caminho: String) -> String? {
        var c = caminho, resto = ""
        while true {
            if let r = realpath(c, nil) { defer { free(r) }; let t = String(cString: r); return resto.isEmpty ? t : (t == "/" ? "" : t) + resto }
            var s = stat()
            guard errno == ENOENT, lstat(c, &s) != 0, let i = c.lastIndex(of: "/"), c != "/" else { return nil }
            resto = c[i...] + resto; c = i == c.startIndex ? "/" : String(c[..<i])
        }
    }
    private static func eAtalho(_ c: String) -> Bool { var s = stat(); return lstat(c, &s) == 0 && s.st_mode & S_IFMT == S_IFLNK }
    private static func ePasta(_ c: String) -> Bool { var s = stat(); return stat(c, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR }

    // MARK: peças

    private static func letra(_ b: UInt8) -> Bool { (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) }
    private static func variavel(_ t: String) -> Bool { t.utf8.contains(36) }
    private func extensao(_ c: String) -> Bool { c.utf8.starts(with: "x-".utf8) }
    private func escrito(_ i: ItemYAML) -> String? { if case .texto(let t) = i.no { t } else { nil } }

    private static let maximoVisitas = 20_000
    private mutating func gastar() -> Bool { visitas += 1; return visitas <= Self.maximoVisitas }
    /// Tudo o que há num mapa, com o que veio por `<<`. Até o que a própria chave trocaria: na dúvida, confere os dois.
    private mutating func campos(_ m: MapaYAML, _ fundo: Int = 0) -> [(String, ItemYAML)] {
        guard gastar(), fundo < 12 else { visitas = .max / 2; return [] }
        var r = m.chaves.compactMap { c in m.valores[c].map { (c, $0) } }
        for j in m.juntar {
            switch j {
            case .mapa(let x): r += campos(x, fundo + 1)
            case .lista(let l): for i in l { if case .mapa(let x) = i.no { r += campos(x, fundo + 1) } else { naoEntendi(i.linha) } }
            default: recusar("Tem uma parte copiada que a Trupe não entendeu (<<)")
            }
        }
        return r
    }
    /// Onde um campo só faz sentido com os outros, o que o `<<` traz não pode repetir o que já está escrito: conferiríamos um, e o Docker usaria o outro.
    private mutating func umaVez(_ l: [(String, ItemYAML)]) -> [(String, ItemYAML)] {
        var vistos: Set<String> = []; for (k, y) in l where !vistos.insert(k).inserted { naoEntendi(y.linha) }
        return l
    }
    private mutating func mapa(_ i: ItemYAML) -> [(String, ItemYAML)] {
        switch i.no { case .mapa(let m): return campos(m); case .nada: return []; default: naoEntendi(i.linha); return [] }
    }
    private mutating func lista(_ i: ItemYAML, sozinho: Bool = false) -> [ItemYAML] {
        guard gastar() else { return [] }
        switch i.no { case .lista(let l): visitas += l.count; return l; case .nada: return []; case .texto where sozinho: return [i]; default: naoEntendi(i.linha); return [] }
    }
}
