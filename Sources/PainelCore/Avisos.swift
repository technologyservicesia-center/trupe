import Foundation

/// O que a pessoa escolheu sobre os avisos, e o que a Trupe tirou da configuração do Claude Code para pôr o dela.
public struct AjustesAvisos: Codable, Sendable, Equatable {
    public var ligados: Bool, som: Bool
    /// Os avisos comuns do macOS que estavam lá, em JSON. Voltam ao desligar.
    public var antigos: String?
    public init(ligados: Bool = true, som: Bool = true, antigos: String? = nil) { self.ligados = ligados; self.som = som; self.antigos = antigos }
}

/// Um aviso do Claude Code que roda fora da Trupe: no Terminal, no VS Code ou no app do Claude.
public struct AvisoDeFora: Sendable, Equatable {
    /// O programa em que ele roda, como o macOS o identifica.
    public let programa: String?
    /// O nome da pasta do projeto.
    public let projeto: String?
    public let texto: String
    /// Está parado esperando a pessoa.
    public let espera: Bool

    /// A primeira linha é o programa; o resto, o que o Claude Code mandou. Nada do texto dele aparece: vale só o tipo.
    public init?(_ d: Data) {
        guard let q = d.firstIndex(of: 10), let o = (try? JSONSerialization.jsonObject(with: d[d.index(after: q)...])) as? [String: Any], case let tipo = o["notification_type"] as? String ?? "" else { return nil }
        let p = String(decoding: d[..<q], as: UTF8.self)
        programa = !p.isEmpty && p.count < 200 && p.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-_".contains($0)) } ? p : nil
        let nome = (o["cwd"] as? String).map { URL(filePath: $0).lastPathComponent }?.filter { !$0.isNewline && !$0.unicodeScalars.contains { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format } }
        projeto = nome.flatMap { $0.isEmpty || $0 == "/" ? nil : String($0.prefix(80)) }
        switch tipo {
        case "permission_prompt", "worker_permission_prompt": texto = "Precisa da sua permissão."; espera = true
        case "idle_prompt": texto = "Terminou e espera por você."; espera = false
        case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input": texto = "Tem uma pergunta para você."; espera = true
        case "agent_completed": texto = "Um agente terminou."; espera = false
        case "quota_auto_resume_fired": texto = "O limite de uso voltou, e ele continuou."; espera = false
        case "quota_auto_resume_stale": texto = "O limite de uso voltou. Ele espera você."; espera = true
        case "quota_auto_resume_disabled": texto = "Parou no limite de uso da conta."; espera = true
        case "auth_storage_failure": texto = "Não conseguiu guardar a sua conta."; espera = true
        // Só confirmam algo que a pessoa acabou de fazer.
        case "auth_success", "elicitation_complete", "elicitation_response": return nil
        default: texto = "Tem um aviso para você."; espera = false
        }
    }
}

/// O ponto em que o Claude Code chama a Trupe: um roteiro pequeno e uma linha em `~/.claude/settings.json`.
public enum GanchoAviso {
    public enum Erro: LocalizedError, Equatable {
        case ilegivel, desligados, mudou
        public var errorDescription: String? {
            switch self {
            case .ilegivel: "Não consegui ler a configuração do Claude Code neste Mac, e não mexi nela."
            case .desligados: "Os avisos estão desligados na configuração do Claude Code deste Mac."
            case .mudou: "A configuração do Claude Code mudou enquanto eu a lia, e não mexi nela. Tente de novo."
            }
        }
    }
    /// Quem abre a conversa por dentro da Trupe já tem o aviso dela.
    public static let marca = "TRUPE_CONVERSA"
    static let comando = #""$HOME/.local/share/trupe/avisar" 2>/dev/null || true"#
    static func roteiro(casa: URL) -> URL { LinkVideo.pasta(casa: casa).appending(path: "avisar") }
    static func configuracao(casa: URL) -> URL { casa.appending(path: ".claude/settings.json").resolvingSymlinksInPath() }

    /// Deixa o aviso na pasta da Trupe e espera ela pegar. Com a Trupe fechada, mostra o aviso comum do macOS.
    static func texto(pasta: URL) -> String {
        """
        #!/bin/sh
        # Feito pela Trupe: leva os avisos do Claude Code para ela. Para desligar, use as Configurações da Trupe.
        [ -n "$\(marca)" ] && exit 0
        umask 077
        P='\(pasta.path.replacing("'", with: "'\\''"))'
        A="$P/$(/usr/bin/uuidgen)"
        if [ -d "$P" ] && { printf '%s\\n' "${__CFBundleIdentifier:-$TERM_PROGRAM}"; /usr/bin/head -c 60000; } > "$A.parte" && /bin/mv "$A.parte" "$A.aviso"; then
          for i in 1 2 3 4 5 6 7 8 9 10; do [ -e "$A.aviso" ] || exit 0; /bin/sleep 0.2; done
          /bin/rm "$A.aviso" 2>/dev/null || exit 0
        fi
        /usr/bin/osascript -e 'display notification "O Claude precisa de você" with title "Claude Code" sound name "Glass"'

        """
    }
    private typealias Grupo = [String: Any]
    private static func comandos(_ g: Grupo) -> [Grupo] { g["hooks"] as? [Grupo] ?? [] }
    private static func nosso(_ h: Grupo) -> Bool { (h["command"] as? String)?.contains(".local/share/trupe/avisar") == true }
    private static func comum(_ h: Grupo) -> Bool { (h["command"] as? String).map { $0.contains("display notification") || $0.contains("terminal-notifier") } == true }
    /// Separa os comandos de cada grupo; um grupo que fica vazio some.
    private static func separar(_ g: [Grupo], _ tira: (Grupo) -> Bool) -> (ficam: [Grupo], saem: [Grupo]) {
        func so(_ v: Bool) -> [Grupo] {
            g.compactMap { x in
                let c = comandos(x), r = c.filter { tira($0) == v }; if r.isEmpty && (v || !c.isEmpty) { return nil }
                var n = x; n["hooks"] = r; return n
            }
        }
        return (so(false), so(true))
    }

    /// Grava o roteiro e troca o aviso comum pelo da Trupe. `guardar` recebe os que saem antes de o arquivo mudar: se o app
    /// fechar no meio, eles ainda podem voltar.
    public static func ligar(casa: URL, pasta: URL, antigos: String?, guardar: (String) throws -> Void = { _ in }) throws -> String? {
        let r = roteiro(casa: casa), t = Data(texto(pasta: pasta).utf8), fm = FileManager.default
        if (try? Data(contentsOf: r)) != t || !fm.isExecutableFile(atPath: r.path) {
            try fm.createDirectory(at: r.deletingLastPathComponent(), withIntermediateDirectories: true)
            try t.write(to: r, options: .atomic); try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: r.path)
        }
        var saiu = antigos
        try alterar(casa: casa) { tudo, g in
            if tudo["disableAllHooks"] as? Bool == true { throw Erro.desligados }
            let meu: Grupo = ["hooks": [["type": "command", "command": comando, "async": true] as Grupo]]
            // Já está lá: o que a pessoa pôs depois fica como ela quis.
            if g.contains(where: { comandos($0).contains { $0["command"] as? String == comando } }) { return nil }
            let limpo = separar(g, nosso).ficam, (ficam, saem) = separar(limpo, comum)
            if !saem.isEmpty { let t = String(decoding: try JSONSerialization.data(withJSONObject: saem, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self); try guardar(t); saiu = t }
            return ficam + [meu]
        }
        return saiu
    }
    /// Tira o da Trupe e devolve os que estavam antes.
    public static func desligar(casa: URL, antigos: String?) throws {
        guard FileManager.default.fileExists(atPath: configuracao(casa: casa).path) else { return }
        try alterar(casa: casa) { _, g in
            let (ficam, saem) = separar(g, nosso)
            let voltam = (antigos.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Grupo] } ?? []).filter { v in !ficam.contains { NSDictionary(dictionary: $0).isEqual(to: v) } }
            return saem.isEmpty && voltam.isEmpty ? nil : ficam + voltam
        }
    }
    private static func alterar(casa: URL, _ mudar: ([String: Any], [Grupo]) throws -> [Grupo]?) throws {
        let u = configuracao(casa: casa), fm = FileManager.default, existe = fm.fileExists(atPath: u.path)
        let antes = existe ? try Data(contentsOf: u) : Data("{\n}\n".utf8)
        guard let tudo = (try? JSONSerialization.jsonObject(with: antes)) as? [String: Any] else { throw Erro.ilegivel }
        let ganchos = tudo["hooks"] as? [String: Any] ?? [:]
        guard tudo["hooks"] == nil || tudo["hooks"] is [String: Any], ganchos["Notification"] == nil || ganchos["Notification"] is [Grupo] else { throw Erro.ilegivel }
        guard let novos = try mudar(tudo, ganchos["Notification"] as? [Grupo] ?? []) else { return }
        guard let depois = trocar(antes, tudo, ganchos, novos) else { throw Erro.ilegivel }
        // O Claude Code também grava neste arquivo: se ele mexeu no meio, nada é trocado.
        if existe { guard try Data(contentsOf: u) == antes else { throw Erro.mudou } }
        else { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true) }
        let modo = existe ? try fm.attributesOfItem(atPath: u.path)[.posixPermissions] : 0o600, tmp = u.deletingLastPathComponent().appending(path: ".settings.\(UUID().uuidString)")
        guard fm.createFile(atPath: tmp.path, contents: depois, attributes: [.posixPermissions: modo ?? 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        guard rename(tmp.path, u.path) == 0 else { try? fm.removeItem(at: tmp); throw CocoaError(.fileWriteUnknown) }
    }
    /// Troca só o trecho dos avisos: o resto do arquivo continua letra por letra como estava. Confere o resultado antes de aceitar.
    private static func trocar(_ d: Data, _ tudo: [String: Any], _ ganchos: [String: Any], _ novos: [Grupo]) -> Data? {
        guard let v = try? JSONSerialization.data(withJSONObject: novos, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
        let texto = String(decoding: v, as: UTF8.self), b = [UInt8](d); var r = b
        func recuo(_ n: Int) -> String { texto.replacing("\n", with: "\n" + String(repeating: " ", count: n)) }
        if let t = TrechoJSON.valor(["hooks", "Notification"], b) { r.replaceSubrange(t, with: Array(recuo(4).utf8)) }
        else if let t = TrechoJSON.valor(["hooks"], b) { r.insert(contentsOf: Array("\n    \"Notification\": \(recuo(4))\(ganchos.isEmpty ? "\n  " : ",")".utf8), at: t.lowerBound + 1) }
        else if let t = TrechoJSON.valor([], b) { r.insert(contentsOf: Array("\n  \"hooks\": {\n    \"Notification\": \(recuo(4))\n  }\(tudo.isEmpty ? "" : ",")".utf8), at: t.lowerBound + 1) }
        else { return nil }
        var certo = tudo, g = ganchos; g["Notification"] = novos; certo["hooks"] = g
        guard let lido = (try? JSONSerialization.jsonObject(with: Data(r))) as? NSDictionary, lido.isEqual(to: certo) else { return nil }
        return Data(r)
    }
}

/// Onde está um valor dentro de um texto JSON que já se sabe que é válido.
enum TrechoJSON {
    static func valor(_ caminho: [String], _ b: [UInt8]) -> Range<Int>? {
        var i = 0; branco(b, &i)
        for chave in caminho {
            guard i < b.count, b[i] == UInt8(ascii: "{") else { return nil }
            i += 1; var achou = false
            while i < b.count {
                branco(b, &i); guard i < b.count, b[i] == UInt8(ascii: "\"") else { return nil }
                let k = i; pular(b, &i); let nome = (try? JSONSerialization.jsonObject(with: Data(b[k..<i]), options: .fragmentsAllowed)) as? String
                branco(b, &i); guard i < b.count, b[i] == UInt8(ascii: ":") else { return nil }
                i += 1; branco(b, &i)
                if nome == chave { achou = true; break }
                pular(b, &i); branco(b, &i); guard i < b.count, b[i] == UInt8(ascii: ",") else { return nil }
                i += 1
            }
            guard achou else { return nil }
        }
        let c = i; pular(b, &i); return c < i ? c..<i : nil
    }
    private static func branco(_ b: [UInt8], _ i: inout Int) { while i < b.count, [9, 10, 13, 32].contains(b[i]) { i += 1 } }
    /// Passa por um valor inteiro: um texto, um grupo com tudo o que há dentro, ou um número.
    private static func pular(_ b: [UInt8], _ i: inout Int) {
        var fundo = 0
        while i < b.count {
            switch b[i] {
            case UInt8(ascii: "\""):
                i += 1; while i < b.count, b[i] != UInt8(ascii: "\"") { i += b[i] == UInt8(ascii: "\\") ? 2 : 1 }
                i += 1; if fundo == 0 { return }
            case UInt8(ascii: "{"), UInt8(ascii: "["): fundo += 1; i += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if fundo == 0 { return }; fundo -= 1; i += 1; if fundo == 0 { return }
            case UInt8(ascii: ","), 9, 10, 13, 32: if fundo == 0 { return }; i += 1
            default: i += 1
            }
        }
    }
}
