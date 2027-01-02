import Foundation

/// Só o primeiro aparece para a pessoa. Os outros vão no pedido, para o diretor dar um jeito.
public enum ErroLink: Error, LocalizedError, Equatable {
    case invalido, internet, fechado, semVideo, longo, espaco, demorou, falta, recusado
    public var errorDescription: String? {
        switch self {
        case .invalido: "Isso não parece um link. Copie o endereço e cole aqui."
        case .internet: "o endereço não abriu"
        case .fechado: "o site pede login"
        case .semVideo: "não havia vídeo nem imagem no link"
        case .longo: "o vídeo é longo demais, pesado demais ou está ao vivo"
        case .espaco: "falta espaço no Mac"
        case .demorou: "demorou demais"
        case .falta: "falta um programa neste Mac"
        case .recusado: "o site não liberou"
        }
    }
}

/// Traz o que um link mostra, para servir de referência: o vídeo ou, se o site não liberar, fotos do que aparece na página.
/// Sem login e sem os cookies da pessoa. O diretor usa o mesmo roteiro quando o link chega no meio da conversa.
public enum LinkVideo {
    /// A versão vai no nome do arquivo: trocar aqui e a soma no `Preparo` atualiza quem já tinha a anterior.
    static let versao = "2026.12.12"
    /// Num lugar só da Trupe: não troca nem usa um yt-dlp que a pessoa tenha instalado.
    static func pasta(casa: URL) -> URL { casa.appending(path: ".local/share/trupe") }
    static var roteiros: [String: String] { ["ver-link": verLink, "navegador.mjs": navegador] }
    static func temPrograma(casa: URL) -> Bool { FileManager.default.isExecutableFile(atPath: pasta(casa: casa).appending(path: "yt-dlp-\(versao)").path) }
    static func pronto(casa: URL) -> Bool {
        temPrograma(casa: casa) && roteiros.allSatisfy { (try? Data(contentsOf: pasta(casa: casa).appending(path: $0.key))) == Data($0.value.utf8) }
    }
    static func gravarRoteiros(casa: URL) throws {
        try FileManager.default.createDirectory(at: pasta(casa: casa), withIntermediateDirectories: true)
        for (nome, texto) in roteiros { try Data(texto.utf8).write(to: pasta(casa: casa).appending(path: nome), options: .atomic) }
    }

    /// Aceita o texto que os aplicativos copiam junto ao compartilhar: vale o primeiro link.
    public static func endereco(_ t: String) -> URL? {
        var s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = s.firstMatch(of: /(?i)https?:\/\/\S+/) {
            // "(https://site.com/v)." e parecidos: a pontuação é da frase.
            s = String(m.output); while let f = s.last, ".,;!)]>\"'”»".contains(f) { s.removeLast() }
        }
        else if s.contains("://") || s.contains(where: \.isWhitespace) { return nil }
        else { s = "https://" + s }
        // A aspa fecharia o comando em que o diretor põe o link.
        guard let u = URL(string: s.replacing("'", with: "%27")), let h = u.host(), u.user == nil, u.password == nil, publico(h.lowercased()) else { return nil }
        return u
    }
    /// O primeiro link no meio de um texto. Aqui só vale o endereço completo: "promo.verão" não é um site.
    public static func noTexto(_ t: String) -> URL? { t.contains(/(?i)https?:\/\//) ? endereco(t) : nil }
    /// Só nomes de sites. Número de rede e nome terminado em ".local" são de aparelhos da casa, e não de vídeos.
    private static func publico(_ h: String) -> Bool {
        let partes = h.split(separator: ".", omittingEmptySubsequences: false)
        guard partes.count > 1, !partes.contains(""), !h.contains(":"), let fim = partes.last else { return false }
        return fim.contains(where: \.isLetter) && !fim.hasPrefix("0x") && !["local", "localhost", "internal", "lan", "home", "arpa"].contains(String(fim))
    }
    /// De onde veio, para mostrar e contar ao diretor. O título do vídeo é escrito por outra pessoa e não entra no pedido.
    public static func site(_ u: URL) -> String {
        let h = (u.host() ?? "").lowercased(), d = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        for (nome, donos) in [("Instagram", ["instagram.com"]), ("YouTube", ["youtube.com", "youtu.be"]), ("TikTok", ["tiktok.com"]), ("Facebook", ["facebook.com", "fb.watch"])] where donos.contains(where: { d == $0 || d.hasSuffix("." + $0) }) { return nome }
        return String(d.prefix(40))
    }

    /// Em blocos de 1 KB: 1,5 GB por arquivo. O limite do yt-dlp só vale quando o site informa o tamanho.
    static let teto = 1_572_864
    static let opcoes = [
        // Nada do que a pessoa configurou para o programa vale aqui.
        "--ignore-config", "--no-plugin-dirs", "--no-cache-dir", "--no-progress", "--no-playlist", "--playlist-items", "1",
        "--js-runtimes", "node", "--socket-timeout", "20", "--retries", "3",
        "--max-filesize", "1G", "--match-filters", "!is_live & duration<?1800",
        // O formato que o tocador do Mac abre. O título, escrito por outra pessoa, não vira nome de arquivo.
        "-S", "vcodec:h264,res:1080,acodec:aac", "--merge-output-format", "mp4", "--remux-video", "mp4",
        "-o", "video.%(ext)s",
    ]

    /// Uso: ver-link LINK PASTA. O link chega como argumento e nunca é executado.
    static let verLink = """
    #!/bin/bash
    # Traz para PASTA o que um link mostra: o vídeo ou, se o site não liberar, fotos do que aparece na página.
    # Não usa a conta nem os cookies da pessoa. Uso: ver-link LINK PASTA
    A="$(cd "$(dirname "$0")" && pwd)"; L="$1"; P="$2"
    # Só sites: nada de endereço da rede de casa, nem usuário e senha no link.
    S='^[Hh][Tt][Tt][Pp][Ss]?://[^/?#@:%\\[:space:]]+[.]([A-Za-z]{2,}|xn--[A-Za-z0-9-]+)(:[0-9]+)?([/?#]|$)'; C='[.](local|localhost|internal|lan|home|arpa)(:[0-9]+)?([/?#]|$)'
    B="$(printf %s "$L" | cut -d/ -f1-3 | tr A-Z a-z)"
    if ! [[ "$L" =~ $S ]] || [[ "$B" =~ $C ]]; then echo "ERROR: unsupported url"; exit 2; fi
    [ -n "$P" ] && mkdir -p "$P" || exit 2
    ulimit -f \(teto)
    # Sobra de uma vez que foi interrompida.
    rm -rf "$P"/.baixando-*
    T="$(mktemp -d "$P/.baixando-XXXXXX")" || { echo "no space left"; exit 2; }
    trap 'rm -rf "$T"' EXIT
    R="$("$A/yt-dlp-\(versao)" \(opcoes.map { "'\($0)'" }.joined(separator: " ")) -P "$T" -- "$L" 2>&1)"
    V="$(find "$T" -maxdepth 1 -type f -size +0 \\( -name 'video.mp4' -o -name 'video.mov' -o -name 'video.m4v' \\) | head -1)"
    if [ -n "$V" ] && [[ "$R" != *ERROR:* ]]; then mv "$V" "$P/" && echo "TRUPE_VIDEO $(basename "$V")"; exit; fi
    N="$(node "$A/navegador.mjs" "$L" "$P" 2>&1)" && { echo "$N"; exit; }
    echo "$R"; echo "$N"; exit 1

    """

    /// Traz para `pasta`, que é só deste link. Devolve o vídeo ou, quando vieram imagens, a própria pasta.
    static func baixar(_ u: URL, para pasta: URL, casa: URL, ambiente: [String: String], limite: Duration = .seconds(420)) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: pasta, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let d: Data
        do { d = try await Executor.rodar(URL(filePath: "/bin/bash"), [Self.pasta(casa: casa).appending(path: "ver-link").path, u.absoluteString, pasta.path], ambiente: ambiente, pasta: pasta, limite: limite) }
        catch let e as ErroProcesso { throw e == .demorou ? ErroLink.demorou : .recusado }
        let veio = ((try? fm.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { f in
            let a = try? fm.attributesOfItem(atPath: f.path)
            return a?[.type] as? FileAttributeType == .typeRegular && (a?[.size] as? Int ?? 0) > 0
        }
        if let v = veio.first(where: { Videos.extensoes.contains($0.pathExtension.lowercased()) }) { return v }
        guard veio.contains(where: { Videos.imagens.contains($0.pathExtension.lowercased()) }) else { throw motivo(String(decoding: d, as: UTF8.self)) }
        return pasta
    }
    static func motivo(_ saida: String) -> ErroLink {
        let s = saida.lowercased()
        func tem(_ l: String...) -> Bool { l.contains { s.contains($0) } }
        if tem("ffmpeg is not installed", "ffmpeg not found", "ffprobe and ffmpeg not found", "no such option", "no such file or directory: ") { return .falta }
        if tem("no space left") { return .espaco }
        if tem("does not pass filter", "larger than max-filesize", "file too large", "filesize limit exceeded") { return .longo }
        if tem("failed to resolve", "timed out", "network is unreachable", "connection refused", "no route to host") { return .internet }
        if tem("unsupported url", "no video", "not a video", "no formats found") { return .semVideo }
        if tem("log in", "login", "sign in", "private", "cookies") { return .fechado }
        return .recusado
    }
}
