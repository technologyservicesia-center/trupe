import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Para testar a sala Código: um projeto inventado, com um Git de verdade numa pasta temporária e programas de mentira no lugar do `docker` e do `gh`.
extension RolagemTestes {
    func pausarLoja(_ ms: Int = 300) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    func esperarLoja(_ o: @autoclosure () -> String, _ c: () -> Bool) async throws { for _ in 0..<400 { if c() { return }; try await pausarLoja(20) }; Issue.record("demorou demais: \(o())") }
    @discardableResult func rodarNaLoja(_ exe: String, _ args: [String], _ pasta: URL, _ entrada: String = "") throws -> String {
        let p = Process(), s = Pipe(), e = Pipe(); p.executableURL = URL(filePath: exe); p.arguments = args; p.currentDirectoryURL = pasta; p.standardOutput = s; let er = Pipe(); p.standardError = er; p.standardInput = e
        p.environment = ["HOME": pasta.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_AUTHOR_NAME": "Ana", "GIT_AUTHOR_EMAIL": "ana@exemplo.com", "GIT_COMMITTER_NAME": "Ana", "GIT_COMMITTER_EMAIL": "ana@exemplo.com"]
        try p.run(); try e.fileHandleForWriting.write(contentsOf: Data(entrada.utf8)); try e.fileHandleForWriting.close(); let d = try s.fileHandleForReading.readToEnd() ?? Data(); p.esperarFim()
        if p.terminationStatus != 0 { Issue.record("\(args): \(String(decoding: er.fileHandleForReading.availableData, as: UTF8.self))") }; return String(decoding: d, as: UTF8.self)
    }
    func porNaLoja(_ p: URL, _ n: String, _ t: String) throws { let u = p.appending(path: n); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(t.utf8).write(to: u) }
    func programaDaLoja(_ casa: URL, _ nome: String, _ t: String) throws -> URL {
        let u = casa.appending(path: "programas/\(nome)"); try porNaLoja(casa, "programas/\(nome)", "#!/bin/sh\n" + t); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path); return u
    }

    /// Uma loja com servidor, banco, Compose e duas versões gravadas, no ramo "ajuste-do-total".
    func criarLoja(_ m: ModeloPainel, git: Bool = true) throws -> URL {
        let p = m.casa.appending(path: "Projetos/loja")
        try porNaLoja(p, "package.json", #"{ "name": "loja", "dependencies": { "express": "4", "drizzle-orm": "1", "better-sqlite3": "9" } }"# + "\n")
        try porNaLoja(p, "src/servidor.js", "import express from 'express'\nconst app = express()\n\napp.get('/api/pedidos', (req, res) => res.json(listar()))\napp.get('/api/pedidos/:id', (req, res) => res.json(um(req.params.id)))\napp.post('/api/pedidos', (req, res) => {\n  // Confere antes de gravar\n  res.status(201).json(criar(req.body))\n})\napp.put('/api/pedidos/:id', trocar)\napp.delete('/api/pedidos/:id', apagar)\napp.get('/api/clientes', clientes)\napp.get('/saude', (req, res) => res.send('ok'))\n\napp.listen(3000)\n")
        try porNaLoja(p, "src/banco.ts", "import { sqliteTable, text, integer } from 'drizzle-orm/sqlite-core'\n\nexport const pedidos = sqliteTable('pedidos', {\n  id: integer('id').primaryKey(),\n  cliente: text('cliente').notNull(),\n  total: integer('total'),\n})\n\nexport const clientes = sqliteTable('clientes', {\n  id: integer('id').primaryKey(),\n  nome: text('nome').notNull(),\n  senha: text('senha'),\n})\n")
        try porNaLoja(p, "docker-compose.yml", "services:\n  app:\n    build: .\n    ports:\n      - \"3000:3000\"\n    depends_on: [db]\n    environment:\n      SENHA: inventada-123\n  db:\n    image: postgres:16-alpine\n    volumes:\n      - dados:/var/lib/postgresql/data\n  cache:\n    image: redis:7\nvolumes:\n  dados:\n")
        try porNaLoja(p, "README.md", "# Loja\n"); try porNaLoja(p, "src/total.ts", "export function total(itens: number[]) {\n  return itens.reduce((a, b) => a + b, 0)\n}\n"); try porNaLoja(p, "velho.txt", "sai\n")
        if git {
            try rodarNaLoja("/usr/bin/git", ["init", "-q", "-b", "main"], p); try rodarNaLoja("/usr/bin/git", ["add", "."], p); try rodarNaLoja("/usr/bin/git", ["commit", "-qm", "Primeira versão da loja"], p)
            try rodarNaLoja("/usr/bin/git", ["remote", "add", "origin", "https://github.com/exemplo/loja.git"], p); try rodarNaLoja("/usr/bin/git", ["checkout", "-qb", "ajuste-do-total"], p)
            try porNaLoja(p, "README.md", "# Loja\n\nVende de tudo.\n"); try rodarNaLoja("/usr/bin/git", ["commit", "-qam", "Conta o que a loja faz"], p)
            try porNaLoja(p, "src/total.ts", "export function total(itens: number[], desconto = 0) {\n  // O desconto nunca deixa o total negativo\n  const soma = itens.reduce((a, b) => a + b, 0)\n  return Math.max(soma - desconto, 0)\n}\n")
            try porNaLoja(p, "src/desconto.ts", "export const desconto = 10\n"); try porNaLoja(p, ".env", "SENHA=inventada-123\n"); try FileManager.default.removeItem(at: p.appending(path: "velho.txt"))
            // Quem grava pela Trupe é a pessoa, com o nome que está na configuração dela.
            try porNaLoja(m.casa, ".gitconfig", "[user]\n\tname = Ana\n\temail = ana@exemplo.com\n")
        }
        try FileManager.default.createDirectory(at: p.appending(path: "dados"), withIntermediateDirectories: true)
        try rodarNaLoja("/usr/bin/sqlite3", ["dados/loja.db"], p, "create table pedidos(id integer primary key, cliente text not null, total integer);" + (1...120).map { "insert into pedidos values(\($0),'Cliente \($0)',\($0 * 10));" }.joined() + "create table clientes(id integer primary key, nome text, senha text); insert into clientes values(1,'Bia','inventada-123'),(2,NULL,'x');")
        return p
    }
    func abrirLoja(_ l: Double = 960, _ a: Double = 640, claro: Bool = temaDaRodada == .light, git: Bool = true, ligado: Bool = true) async throws -> (ModeloPainel, EspacoProjeto, NSWindow, NSView) {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false; m.codigo.shell = ("/bin/zsh", ["-f"])
        let p = try criarLoja(m, git: git)
        let c = { (id: String, n: String, img: String, e: String, s: String, serv: String, pasta: String) in #"{"ID":"\#(String(repeating: id, count: 64))","Names":"\#(n)","Image":"\#(img)","State":"\#(e)","Status":"\#(s)","Ports":"127.0.0.1:3000->3000/tcp","Labels":"com.docker.compose.service=\#(serv),com.docker.compose.project.working_dir=\#(pasta)","CreatedAt":"2026-12-29 09:00:00 -0300 -03"}"# }
        let docker = try programaDaLoja(m.casa, "docker", "echo \"$@\" >> '\(m.casa.path)/docker.log'\n" + (ligado ? "case \"$*\" in\n*logs*) i=1; while [ $i -le 60 ]; do echo \"pedido $i recebido\"; i=$((i+1)); done; echo 'ligando com DB_PASSWORD=Qwerty123!' >&2;;\n*ps*) cat '\(m.casa.path)/ps.json';;\nesac\n" : "echo 'Cannot connect to the Docker daemon at unix:///x. Is the docker daemon running?' >&2; exit 1\n"))
        try porNaLoja(m.casa, "ps.json", [c("a", "loja-app-1", "loja-app", "running", "Up 3 hours", "app", p.path), c("b", "loja-db-1", "postgres:16-alpine", "exited", "Exited (1) 2 days ago", "db", p.path), c("c", "outro-web-1", "nginx", "running", "Up 5 minutes (unhealthy)", "web", "/outro")].joined(separator: "\n") + "\n")
        let gh = try programaDaLoja(m.casa, "gh", "case \"$1\" in\npr) cat '\(m.casa.path)/pr.json';;\nrun) cat '\(m.casa.path)/run.json';;\nesac\n")
        try porNaLoja(m.casa, "pr.json", #"[{"number":7,"title":"Desconto no total","headRefName":"ajuste-do-total","author":{"login":"ana"},"isDraft":false,"updatedAt":"2026-12-28T12:00:00Z","url":"https://github.com/exemplo/loja/pull/7","statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"}]}]"#)
        try porNaLoja(m.casa, "run.json", #"[{"databaseId":90,"displayTitle":"Conta o que a loja faz","workflowName":"Testes","headBranch":"main","status":"completed","conclusion":"failure","createdAt":"2026-12-27T12:00:00Z","url":"https://github.com/exemplo/loja/actions/runs/90"},{"databaseId":91,"displayTitle":"Desconto","workflowName":"Testes","headBranch":"ajuste-do-total","status":"in_progress","conclusion":"","createdAt":"2026-12-28T12:00:00Z","url":"https://github.com/exemplo/loja/actions/runs/91"}]"#)
        m.codigo.programas = (docker, gh); m.tela = .codigo; m.abrirProjeto(ProjetoCodigo(nome: "loja", pasta: p))
        _ = NSApplication.shared
        let w = JanelaAVista(contentRect: NSRect(x: -4000, y: -4000, width: l, height: a), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.alphaValue = 0
        let h = NSHostingView(rootView: Raiz().environment(m).frame(width: l, height: a).preferredColorScheme(claro ? .light : .dark)); w.contentView = h; w.orderFrontRegardless()
        let e = try #require(m.codigo.aberto); try await esperarLoja("o projeto") { e.ferramentas.lido }; try await pausarLoja(400)
        return (m, e, w, h)
    }
    func fecharLoja(_ m: ModeloPainel, _ w: NSWindow) async { await m.encerrar(); w.close() }
}
