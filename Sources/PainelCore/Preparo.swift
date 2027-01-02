import Foundation

/// O que a Trupe precisa ter no Mac. Quando o app abre, o que faltar é baixado sozinho, em versão fixa e sem senha de administrador. Com o Marketing desligado, só vem o Claude Code.
/// O editor é diferente: roda um instalador que está na pasta da pessoa, então espera um clique dela.
public enum PecaPreparo: String, CaseIterable, Sendable, Identifiable {
    case claude, uv, node, ffmpeg, links, navegador, hyperframes, editor, agentes
    public var id: String { rawValue }

    public var nome: String {
        switch self {
        case .claude: "Claude Code"
        case .uv: "Python para os vídeos"
        case .node: "Node"
        case .ffmpeg: "Conversor de vídeo"
        case .links: "Leitor de links"
        case .navegador: "Navegador sem janela"
        case .hyperframes: "Animações HyperFrames"
        case .editor: "Editor de vídeo"
        case .agentes: "Agentes da Trupe"
        }
    }
    public var detalhe: String {
        switch self {
        case .claude: "Quem responde nas conversas. Uns 200 MB."
        case .uv: "Uns 20 MB."
        case .node: "Uns 50 MB."
        case .ffmpeg: "Corta, junta e exporta. Uns 100 MB."
        case .links: "Abre a referência que você manda por link. Uns 40 MB."
        case .navegador: "Fotografa as telas de carrossel, post e animação. Uns 110 MB."
        case .hyperframes: "Monta letras e animações. Uns 125 MB."
        case .editor: "Do seu pacote EDIT IA PRO. Uns 10 minutos."
        case .agentes: "O diretor do Marketing e o revisor de conteúdo de saúde."
        }
    }
    /// Sem ela, a Trupe funciona e o Marketing usa o que houver.
    public var opcional: Bool { self == .editor || self == .links }
    /// Peças que precisam vir antes.
    var antes: [PecaPreparo] { self == .editor ? [.uv, .node, .ffmpeg] : [] }
    var limite: Duration { self == .editor ? .seconds(1800) : .seconds(900) }
}

public enum ErroPreparo: Error, LocalizedError, Equatable {
    case internet, conferencia, espaco, pacote, demorou, editor, antes(String), outro(String)
    public var errorDescription: String? {
        switch self {
        case .internet: "Não consegui baixar. Confira a internet e tente de novo."
        case .conferencia: "O arquivo baixado não é o oficial. Não instalei nada."
        case .espaco: "Falta espaço no Mac. Libere uns 5 GB e tente de novo."
        case .pacote: "Precisa do pacote EDIT IA PRO que você comprou, na sua pasta pessoal. Ele é pago e não pode vir junto com a Trupe."
        case .demorou: "Demorou demais e parei. Confira a internet e tente de novo."
        case .editor: "O instalador do EDIT IA PRO não terminou. Tente de novo ou fale com quem vendeu o pacote."
        case .antes(let p): "Falta antes: \(p)."
        case .outro(let t): t.isEmpty ? "Não deu certo. Tente de novo." : "Não deu certo: \(t)"
        }
    }
}

public struct Preparo: Sendable {
    public let casa: URL, usuario: String
    let caminhos: [String]
    private let aplicativos: [URL]
    private let ambiente: [String: String]

    /// `caminhos` e `aplicativos` só mudam nos testes, para não enxergar os programas deste Mac.
    public init(casa: URL, usuario: String, caminhos: [String]? = nil, aplicativos: [URL]? = nil) {
        self.casa = casa; self.usuario = usuario
        self.aplicativos = aplicativos ?? [URL(filePath: "/Applications"), casa.appending(path: "Applications")]
        var v = AmbienteClaude.variaveis(casa: casa, usuario: usuario)
        self.caminhos = caminhos ?? (v["PATH"] ?? "").split(separator: ":").map(String.init)
        v["PATH"] = self.caminhos.joined(separator: ":")
        ambiente = v
    }

    // MARK: o que falta

    private func tem(_ programa: String) -> Bool { caminhos.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(programa)") } }
    private func skill(_ n: String) -> Bool { FileManager.default.fileExists(atPath: casa.appending(path: ".claude/skills/\(n)/SKILL.md").path) }
    private var pastaAgentes: URL { casa.appending(path: ".claude/agents") }
    private var temNavegador: Bool { ChromeClaude.temNavegador(aplicativos) }
    public var temPacoteEditor: Bool { FileManager.default.fileExists(atPath: casa.appending(path: "EDIT-IA-PRO/editor-video/install.py").path) }

    public func pronta(_ p: PecaPreparo) -> Bool {
        switch p {
        case .claude: AmbienteClaude.localizar(casa: casa) != nil
        case .uv: tem("uv")
        case .node: tem("node") && tem("npx")
        case .ffmpeg: tem("ffmpeg") && tem("ffprobe")
        case .links: LinkVideo.pronto(casa: casa)
        // Os mesmos que o leitor de links aceita (Navegador.swift).
        case .navegador: temNavegador || FileManager.default.isExecutableFile(atPath: casa.appending(path: Self.shell).path)
        case .hyperframes: Self.skills.allSatisfy(skill)
        // O instalador copia as instruções antes de baixar o resto: sem o ambiente dele, parou no meio.
        case .editor: skill("editor-video") && FileManager.default.fileExists(atPath: casa.appending(path: ".claude/skills/editor-video/.venv").path)
        case .agentes: Videos.agenteEmDia(em: pastaAgentes) && Voz.pronta(casa: casa) && FileManager.default.fileExists(atPath: pastaAgentes.appending(path: Self.revisor).path)
        }
    }
    /// O que dá para resolver agora. O editor só conta quando o pacote da pessoa está no Mac.
    public func faltando() -> [PecaPreparo] { PecaPreparo.allCases.filter { !pronta($0) && ($0 != .editor || temPacoteEditor) } }

    // MARK: instalar

    public func instalar(_ p: PecaPreparo) async throws {
        if pronta(p) { return }
        if let a = p.antes.first(where: { !pronta($0) }) { throw ErroPreparo.antes(a.nome) }
        if p == .agentes { return try criarAgentes() }
        if p == .links { try LinkVideo.gravarRoteiros(casa: casa); if pronta(p) { return } }
        if p == .editor, !temPacoteEditor { throw ErroPreparo.pacote }
        try FileManager.default.createDirectory(at: casa.appending(path: ".local/bin"), withIntermediateDirectories: true)
        // O roteiro é fixo: nada digitado pela pessoa faz parte dele.
        let d: Data
        do {
            d = try await Executor.rodar(URL(filePath: "/bin/bash"), ["-c", Self.comum + (Self.roteiros[p] ?? "exit 1") + "\necho TRUPE_OK\n"],
                                         ambiente: ambiente, pasta: casa, limite: p.limite)
        } catch let e as ErroProcesso { throw e == .demorou ? ErroPreparo.demorou : .outro("") }
        let saida = String(decoding: d, as: UTF8.self)
        guard saida.hasSuffix("TRUPE_OK\n"), pronta(p) else {
            let e = Self.motivo(saida)
            // O instalador do pacote fala de itens que só aparecem no terminal.
            if p == .editor, case .outro = e { throw ErroPreparo.editor }
            throw e
        }
    }
    static func motivo(_ saida: String) -> ErroPreparo {
        if saida.contains("TRUPE_CONFERENCIA") { return .conferencia }
        if saida.contains("No space left") { return .espaco }
        if saida.contains("TRUPE_INTERNET") || saida.contains("curl: (") { return .internet }
        let ultima = saida.split(separator: "\n").last { !$0.hasPrefix("TRUPE_") && !$0.allSatisfy(\.isWhitespace) }
        return .outro(String(ultima?.prefix(200) ?? ""))
    }

    /// Nunca troca um agente que a pessoa criou ou mudou.
    func criarAgentes() throws {
        try Videos.garantirAgente(em: pastaAgentes)
        try Voz.gravar(casa: casa)
        let u = pastaAgentes.appending(path: Self.revisor)
        if !FileManager.default.fileExists(atPath: u.path) { try Data(Videos.revisor.utf8).write(to: u, options: .withoutOverwriting) }
    }
    private static let revisor = "revisor-compliance.md"

    /// O que um link mostra, numa pasta só dele.
    public func baixarLink(_ u: URL, para pasta: URL) async throws -> URL { try await LinkVideo.baixar(u, para: pasta, casa: casa, ambiente: ambiente) }

    // MARK: roteiros

    /// O navegador fica onde o HyperFrames e o leitor de links procuram, na versão que o HyperFrames pede.
    static let versaoShell = "158.0.8127.107"
    #if arch(arm64)
    static let shell = ".cache/hyperframes/chrome/chrome-headless-shell/mac_arm-\(versaoShell)/chrome-headless-shell-mac-arm64/chrome-headless-shell"
    #else
    static let shell = ".cache/hyperframes/chrome/chrome-headless-shell/mac-\(versaoShell)/chrome-headless-shell-mac-x64/chrome-headless-shell"
    #endif
    static let skills = ["hyperframes", "hyperframes-cli", "hyperframes-registry", "media-use"]
    static let comum = """
    set -euo pipefail
    exec 2>&1 </dev/null
    T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
    baixar() { curl -q -fsSL --proto '=https' --tlsv1.2 --retry 3 --connect-timeout 20 -o "$2" "$1" || { echo TRUPE_INTERNET; exit 1; }; }
    conferir() { echo "$2  $1" | shasum -a 256 -c - >/dev/null 2>&1 || { echo TRUPE_CONFERENCIA; exit 1; }; }
    ARM=0; [ "$(uname -m)" = arm64 ] && ARM=1

    """
    static let roteiros: [PecaPreparo: String] = [
        // O instalador oficial confere o programa pelo código publicado junto da versão.
        .claude: """
        baixar https://claude.ai/install.sh "$T/instalar.sh"
        bash "$T/instalar.sh"
        """,
        .uv: """
        V=0.13.6
        if [ $ARM = 1 ]; then A=aarch64; S=60fbd5c8a1ed681845eea28d9d622fcde03c51e91a43465b64a1e17db1ed3472; else A=x86_64; S=63ba17fdda55ad1a230d4b37fc6017ffa10c23688c83818bd3bfdf914c652a02; fi
        baixar "https://github.com/astral-sh/uv/releases/download/$V/uv-$A-apple-darwin.tar.gz" "$T/uv.tgz"
        conferir "$T/uv.tgz" $S
        tar -xzf "$T/uv.tgz" -C "$T" --strip-components 1
        install -m 755 "$T/uv" "$T/uvx" "$HOME/.local/bin/"
        """,
        .node: """
        V=24.22.1
        if [ $ARM = 1 ]; then A=arm64; S=89c682593d76cd44233fa53b1563264e7de9cbb189cad169135c5b4fadfbc0a7; else A=x64; S=d132557e7ee2b85af08b0c8c34338e65c6430f2238d01f727728ef42dc83b035; fi
        baixar "https://nodejs.org/dist/v$V/node-v$V-darwin-$A.tar.gz" "$T/node.tgz"
        conferir "$T/node.tgz" $S
        N="$HOME/.local/node.novo-$$"; mkdir "$N"
        tar -xzf "$T/node.tgz" -C "$N" --strip-components 1
        # Uma instalação quebrada não é apagada, só sai do caminho.
        if [ -e "$HOME/.local/node" ]; then mv "$HOME/.local/node" "$HOME/.local/node.antigo-$(date +%s)"; fi
        mv "$N" "$HOME/.local/node"
        """,
        .ffmpeg: """
        C=df95abcb0ce6efff710dda5ef28a2f6f1dc21493
        if [ $ARM = 1 ]; then A=darwin_arm64; S=b2da44a8169c4d09a97db996250690c3346f72e4795521d23d3dbb1e72421207; else A=darwin; S=70fd5b21cb37b6ea97c8b584cf76b3cc6a90179831c9c269811b9716c28605fb; fi
        baixar "https://media.githubusercontent.com/media/zackees/ffmpeg_bins/$C/v8.0/$A.zip" "$T/ff.zip"
        conferir "$T/ff.zip" $S
        unzip -qj "$T/ff.zip" '*ffmpeg' '*ffprobe' -d "$T/ff"; chmod 755 "$T/ff/ffmpeg" "$T/ff/ffprobe"
        "$T/ff/ffmpeg" -version >/dev/null; "$T/ff/ffprobe" -version >/dev/null
        # O que a pessoa já tem fica como está.
        for p in ffmpeg ffprobe; do [ -e "$HOME/.local/bin/$p" ] || install -m 755 "$T/ff/$p" "$HOME/.local/bin/$p"; done
        """,
        .links: """
        baixar https://github.com/yt-dlp/yt-dlp/releases/download/\(LinkVideo.versao)/yt-dlp_macos "$T/yt-dlp"
        conferir "$T/yt-dlp" 1f5896e8d8f6a29c97ce1b9831923284cbe852d086a52b9d7286065e5bbed619
        chmod 755 "$T/yt-dlp"; "$T/yt-dlp" --version >/dev/null
        P="$HOME/.local/share/trupe"; mkdir -p "$P"; rm -f "$P"/yt-dlp-*
        install -m 755 "$T/yt-dlp" "$P/yt-dlp-\(LinkVideo.versao)"
        """,
        // Do depósito oficial do Google para testes. Entra inteiro de uma vez: parar no meio não deixa um navegador pela metade.
        .navegador: """
        V=\(versaoShell)
        if [ $ARM = 1 ]; then A=mac-arm64; D=mac_arm; S=9ab7c86e4bee7ad5d0d6ae4eb7f23ebf82392cb404ed1e92664095bd152265e7; else A=mac-x64; D=mac; S=342b6f94805bc36cfd19118e34991d8416956d79189cf027c6c1fd74d75b91b7; fi
        baixar "https://storage.googleapis.com/chrome-for-testing-public/$V/$A/chrome-headless-shell-$A.zip" "$T/nav.zip"
        conferir "$T/nav.zip" $S
        P="$HOME/.cache/hyperframes/chrome/chrome-headless-shell"; mkdir -p "$P"
        N="$P/.novo-$$"; trap 'rm -rf "$T" "$N"' EXIT; mkdir "$N"
        unzip -q "$T/nav.zip" -d "$N"
        "$N/chrome-headless-shell-$A/chrome-headless-shell" --version >/dev/null
        # Uma instalação quebrada não é apagada, só sai do caminho.
        if [ -e "$P/$D-$V" ]; then mv "$P/$D-$V" "$HOME/.cache/hyperframes/navegador-antigo-$(date +%s)"; fi
        mv "$N" "$P/$D-$V"
        """,
        // Só o que falta: uma skill que a pessoa já tem fica como está. O endereço é o de um commit, que não muda, e não o de uma versão, que pode mudar.
        .hyperframes: """
        baixar https://codeload.github.com/heygen-com/hyperframes/tar.gz/0ae223773ac27c8966d8ef2de70f54b2501e55a2 "$T/hf.tgz"
        mkdir "$T/hf"; tar -xzf "$T/hf.tgz" -C "$T/hf" --strip-components 1 '*/skills/*'
        # Copia ao lado e só então troca de lugar: parar no meio não deixa uma skill pela metade.
        N="$HOME/.claude/trupe-novo-$$"; mkdir -p "$HOME/.claude/skills" "$N"; trap 'rm -rf "$T" "$N"' EXIT
        for d in "$T"/hf/skills/*/; do
          n=$(basename "$d"); [ -f "$d/SKILL.md" ] || continue
          [ -e "$HOME/.claude/skills/$n" ] || { cp -R "$T/hf/skills/$n" "$N/$n"; mv "$N/$n" "$HOME/.claude/skills/$n"; }
        done
        """,
        .editor: """
        cd "$HOME/EDIT-IA-PRO/editor-video"
        uv run --no-project python install.py --dest "$HOME/.claude/skills/editor-video"
        """,
    ]
}
