import Foundation
import Testing
@testable import PainelCore

@Suite struct DetectorProjetoTestes {
    let p: ProjetoDeTeste
    init() throws { p = try ProjetoDeTeste() }
    func olhar() -> RetratoProjeto { DetectorProjeto.olhar(p.pasta) }
    static let sqlite = Data("SQLite format 3\0".utf8) + Data(repeating: 0, count: 84)

    @Test func soAparaceOQueOProjetoTem() throws {
        #expect(olhar() == RetratoProjeto() && DetectorProjeto.olhar(p.pasta.appending(path: "nada")) == RetratoProjeto())
        try p.criar("index.html"); try p.criar("compose.md"); try p.criar("meu-compose.yml"); try p.criar("vazio.db"); try p.criar("falso.sqlite", "SQLite format 2\0 e mais"); try p.criar(".env", "DATABASE_URL=postgres://x")
        #expect(olhar() == RetratoProjeto())
    }
    @Test func ferramentasSempreNaMesmaOrdem() throws {
        try p.criar("urls.py"); try p.criar("dados/loja.db", Self.sqlite); try p.criar("Dockerfile"); try p.criar(".git/HEAD")
        let r = olhar()
        #expect(r.ferramentas == Ferramenta.allCases && r.banco == "SQLite" && r.servicos.isEmpty && r.arquivosBanco == [p.pasta.appending(path: "dados/loja.db")])
    }
    @Test func gitEmPastaOuArquivo() throws {
        try p.criar(".git", "gitdir: ../x"); #expect(olhar().ferramentas == [.codigo, .git])
        let q = try ProjetoDeTeste(); _ = try q.atalho(".git", para: q.fora); #expect(DetectorProjeto.olhar(q.pasta).ferramentas == [.codigo])
    }
    @Test func composeEmSubpastaComVersaoDoBanco() throws {
        try p.criar("deploy/docker-compose.yml", "services:\n  banco:\n    image: postgres:16-alpine\n    environment: { POSTGRES_PASSWORD: inventada-1 }\n"); try p.criar("compose.yaml", "services: { web: { build: . } }"); try p.criar("docker-compose.dev.yml", "a: [")
        try p.criar("docker-compose.secrets.yml", "services: { x: { image: inventada-2 } }"); try p.criar("node_modules/x/compose.yml", "services: { y: {} }"); try p.criar("teste.sqlite3", Self.sqlite)
        let r = olhar()
        #expect(r.ferramentas == [.codigo, .containers, .banco] && r.banco == "PostgreSQL 16" && r.servicos.map(\.id) == ["compose.yaml:web", "deploy/docker-compose.yml:banco"])
        #expect(r.recados.count == 2 && r.recados.contains("docker-compose.secrets.yml costuma guardar senhas e não foi aberto.") && !"\(r)".contains("inventada"))
    }
    @Test func versaoPelaImagem() {
        for (i, b) in ["postgres": "PostgreSQL", "postgres:17.2": "PostgreSQL 17", "docker.io/library/postgres:16-alpine": "PostgreSQL 16", "pgvector/pgvector:pg17": "PostgreSQL 17", "reg.local:5000/postgis:16-3.4@sha256:ab": "PostgreSQL 16",
                       "mysql:8.4": "MySQL 8.4", "mariadb:11": "MariaDB 11", "mongo:7.0-jammy": "MongoDB 7.0", "mcr.microsoft.com/mssql/server:2022-latest": "SQL Server 2022", "postgres:${V:-16}": "PostgreSQL", "postgres:latest": "PostgreSQL"] { #expect(DetectorProjeto.bancoDaImagem(i) == b, "\(i)") }
        for i in ["", ":", "/", "@", "redis:7", "loja:16", "minha/server:2022", "postgres-exporter:1"] { #expect(DetectorProjeto.bancoDaImagem(i) == nil, "\(i)") }
    }
    @Test func bancoPelasDependencias() throws {
        for (arquivo, texto, banco, rotas) in [("package.json", #"{"dependencies":{"express":"5","pg":"8"}}"#, "PostgreSQL", true), ("package.json", #"{"name":"pg","devDependencies":{"better-sqlite3":"1"}}"#, "SQLite", false), ("api/requirements.txt", "Flask==3\npsycopg[binary]~=3.2  # x\n", "PostgreSQL", true),
                                               ("pyproject.toml", "dependencies = [\"pymysql>=1\", 'fastapi']", "MySQL", true), ("a/A.csproj", #"<PackageReference Include="Npgsql.EntityFrameworkCore.PostgreSQL" Version="10" />"#, "PostgreSQL", false)] {
            let q = try ProjetoDeTeste(); try q.criar(arquivo, texto); let r = DetectorProjeto.olhar(q.pasta)
            #expect(r.banco == banco && r.ferramentas == [.codigo, .banco] + (rotas ? [.rotas] : []), "\(texto)")
        }
        try p.criar("package.json", "{ torto"); #expect(olhar() == RetratoProjeto())
    }
    @Test func sinaisDeRota() throws {
        for (n, t) in [("config/urls.py", ""), ("fonte/base44/functions/x/entry.ts", ""), ("src/app/api/a/[id]/route.ts", ""), ("pages/api/a.js", ""), ("servidor/main.ts", "Deno.serve((r) => new URL(r.url).pathname)"), ("app/server.js", "http.createServer((q) => { q.url })"), ("Api/Program.cs", "app.MapGet(\"/x\", () => 1);"), ("Api/Endpoints/X.cs", "g.MapPost(\"/\", F)")] {
            let q = try ProjetoDeTeste(); try q.criar(n, t); #expect(DetectorProjeto.olhar(q.pasta).ferramentas == [.codigo, .rotas], "\(n)")
        }
        for (n, t) in [("route.ts", ""), ("tests/servidor.js", "createServer( .url"), ("src/Program.cs", "class X {}"), ("server.js", "createServer(app)"), (".next/server/app/route.js", "")] {
            let q = try ProjetoDeTeste(); try q.criar(n, t); #expect(DetectorProjeto.olhar(q.pasta).ferramentas == [.codigo], "\(n)")
        }
    }

    // MARK: hostis

    @Test func bancoSoDentroDoProjetoEAteSeisNiveis() throws {
        try Self.sqlite.write(to: p.fora.appending(path: "fora.db")); _ = try p.atalho("fora.db", para: p.fora.appending(path: "fora.db")); _ = try p.atalho("pasta", para: p.fora); _ = try p.atalho("volta", para: p.pasta)
        try p.criar("1/2/3/4/5/6/7/fundo.db", Self.sqlite); try p.criar("build/b.db", Self.sqlite); #expect(mkfifo(p.pasta.appending(path: "cano.db").path, 0o600) == 0)
        #expect(olhar() == RetratoProjeto())
        try p.criar("1/2/3/4/5/6/bom.db", Self.sqlite); try p.criar("raso.DB", Self.sqlite)
        #expect(olhar().arquivosBanco.map(\.lastPathComponent) == ["raso.DB", "bom.db"])
        // A própria pasta do projeto pode ser um atalho.
        let a = p.base.appending(path: "atalho"); try FileManager.default.createSymbolicLink(at: a, withDestinationURL: p.pasta)
        #expect(DetectorProjeto.olhar(a).arquivosBanco.first == a.appending(path: "raso.DB"))
    }
    @Test func canceladaPara() async throws {
        try p.criar("compose.yml", "services: { a: {} }")
        let u = p.pasta, t = Task { while !Task.isCancelled { await Task.yield() }; return DetectorProjeto.olhar(u) }
        t.cancel(); #expect(await t.value.servicos.isEmpty)
    }
}
