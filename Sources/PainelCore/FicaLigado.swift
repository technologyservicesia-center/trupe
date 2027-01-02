import Foundation

/// O comando abre um servidor ou fica olhando arquivos: roda até alguém parar. O que acaba sozinho faz a conversa retomar; por estes, ela não espera.
extension ResumoFerramenta {
    public static func ficaLigado(_ comando: String) -> Bool {
        let t = String(comando.prefix(8000)).replacing("\\\n", with: " ").replacing(/\d*>&\d?-?|&>>?/, with: " > ").replacing(/["'()]/, with: " ")
            .replacing("&&", with: ";").replacing("||", with: ";").replacing("&", with: "&;")
        let partes = t.split { $0 == ";" || $0.isNewline }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for (i, p) in partes.enumerated() {
            // Solto com "&" e seguido de mais coisas, não segura o comando, a não ser que ele peça para esperar.
            if p.hasSuffix("&"), i < partes.count - 1, !partes[(i + 1)...].contains(where: { $0.hasPrefix("wait") }) { continue }
            let canos = p.replacing("&", with: "").split(separator: "|").map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
            guard let primeiro = canos.first, servidor(primeiro[...], 0) else { continue }
            // "tail -f x | grep -m1 pronto" acaba quando acha.
            if canos.dropFirst().contains(where: { c in c.first == "head" || c.first == "grep" && c.contains { $0.wholeMatch(of: /-[a-zA-Z]*[mq]\d*|--max-count.*|--quiet/) != nil } }) { continue }
            return true
        }
        return false
    }
    private static let antes: Set<String> = ["do", "then", "else", "while", "until", "if", "{", "!", "time", "nohup", "exec", "sudo", "env", "command", "npx", "bunx", "bash", "sh", "zsh", "caffeinate"]
    private static let sempre: Set<String> = ["nodemon", "uvicorn", "gunicorn", "hypercorn", "daphne", "live-server", "http-server", "http.server", "json-server", "webpack-dev-server", "serve", "ngrok", "cloudflared"]
    private static let deTela: Set<String> = ["next", "astro", "nuxt", "remix", "wrangler", "turbo", "gatsby", "expo", "hyperframes", "remotion", "ng", "webpack", "storybook", "docusaurus"]
    /// "dev:web" também: para o Swift, o ":" entre letras não separa palavras, e `\b` não serve.
    private static func liga(_ p: String) -> Bool { p.contains(/(^|:)(dev|start|serve|preview|watch|studio|storybook)(?![A-Za-z0-9])/) }

    /// `fundo`: um comando chama outro ("npx uv run…"), e milhares deles derrubariam o app.
    private static func servidor(_ palavras: ArraySlice<String>, _ fundo: Int) -> Bool {
        guard fundo < 8 else { return false }
        let p = palavras.drop { antes.contains($0) || $0.hasPrefix("-") || $0.contains(/^\w+=/) }
        guard let nome = p.first?.split(separator: "/").last?.lowercased() else { return false }
        let resto = p.dropFirst(), soltos = resto.filter { !$0.hasPrefix("-") }
        func opcao(_ o: String...) -> Bool { resto.contains { r in o.contains { r == $0 } } }
        // O "--watch" do GitHub acaba junto com o que ele acompanha.
        guard nome != "gh", !opcao("--version", "--help") else { return false }
        if ["npm", "pnpm", "yarn", "bun"].contains(nome) {
            var r = resto
            while let w = r.first {
                if w.hasPrefix("-") { r = r.dropFirst(["--prefix", "--filter", "-F", "-C", "--dir", "--cwd", "-w", "--workspace"].contains(w) ? 2 : 1) }
                else if w == "run" { r = r.dropFirst() } else if w == "workspace" { r = r.dropFirst(2) } else { break }
            }
            guard let w = r.first, !["install", "i", "ci", "add", "remove", "uninstall"].contains(w) else { return false }
            if liga(w) || olha(resto) { return true }
            return ["exec", "dlx", "x"].contains(w) ? servidor(r.dropFirst(), fundo + 1) : w != nome && servidor(r, fundo + 1)
        }
        if olha(resto) || sempre.contains(nome) { return true }
        if deTela.contains(nome) { return soltos.contains { $0.wholeMatch(of: /dev|start|serve|preview|present|studio|watch/) != nil } }
        switch nome {
        case "vite": return !["build", "optimize"].contains(soltos.first)
        case "node", "deno", "tsx", "ts-node": return arquivo(soltos)
        case "python", "python3", "python2":
            if let i = resto.firstIndex(of: "-m") { return servidor(resto[(i + 1)...], fundo + 1) }
            return arquivo(soltos) || soltos.contains("runserver")
        case "manage.py": return soltos.contains("runserver")
        case "flask", "dotnet": return ["run", "watch"].contains(soltos.first)
        case "uv", "poetry", "pipenv": return soltos.first == "run" && servidor(resto.drop { $0 != "run" }.dropFirst(), fundo + 1)
        case "rails": return ["s", "server"].contains(soltos.first)
        case "php": return opcao("-S") || soltos.starts(with: ["artisan", "serve"])
        case "tail": return resto.contains { $0 == "--follow" || $0.wholeMatch(of: /-[a-zA-Z0-9]*[fF]/) != nil }
        case "docker", "docker-compose", "podman":
            if let i = resto.firstIndex(of: "up") { return !resto[i...].contains { ["-d", "--detach", "--wait"].contains($0) } }
            return resto.firstIndex(of: "logs").map { resto[$0...].contains { ["-f", "--follow"].contains($0) } } ?? false
        case "kubectl": return soltos.first == "port-forward"
        case "cargo": return soltos.first == "watch"
        case "make": return soltos.contains { liga($0) }
        default: return false
        }
    }
    private static func olha(_ r: ArraySlice<String>) -> Bool { r.contains { ["--watch", "--watch=true", "--watchAll"].contains($0) } }
    private static func arquivo(_ soltos: [String]) -> Bool { soltos.first { $0 != "run" }?.contains(/(^|\/)(server|servidor)(\.\w+$|\/index\.\w+$|$)/) == true }
}
