import Foundation
import Testing
@testable import PainelCore

@Suite struct EstruturaBancoTestes {
    let p: ProjetoDeTeste
    init() throws { p = try ProjetoDeTeste() }
    /// "nome: coluna tipo [detalhe]; …", para comparar de uma vez.
    func ler() -> [String] { EstruturaBanco.ler(p.pasta).tabelas.map { t in "\(t.arquivo):\(t.linha) \(t.nome): " + t.colunas.map { "\($0.nome) \($0.tipo)" + ($0.detalhe.map { " [\($0)]" } ?? "") }.joined(separator: "; ") } }

    @Test func entidadesDoBase44() throws {
        try p.criar("fonte/base44/entities/Paciente.jsonc", """
        {
          // o nome da tabela
          "name": "Paciente", "type": "object",
          "properties": {
            "nome": { "type": "string", "description": "com \\"aspas\\", { chaves } e // barras" },
            "nascimento": { "type": "string", "format": "date" }, /* outro */
            "ativo": { "type": "boolean", "default": true },
            "fotos": { "type": "array", "items": { "type": "string" } },
          },
          "required": ["nome"],
        }
        """)
        try p.criar("base44/entities/SemNome.json", #"{"properties":{"a":{"type":"number"}}}"#); try p.criar("base44/entities/torto.jsonc", "{ \"properties\": { "); try p.criar("entities/Outra.jsonc", #"{"properties":{"a":{}}}"#)
        #expect(ler() == ["base44/entities/SemNome.json:1 SemNome: a number", "fonte/base44/entities/Paciente.jsonc:1 Paciente: nome string [obrigatório]; nascimento date; ativo boolean; fotos array"])
    }
    @Test func drizzle() throws {
        try p.criar("package.json", #"{"dependencies":{"drizzle-orm":"1"}}"#)
        try p.criar("src/db/schema.ts", """
        import { pgTable, text } from "drizzle-orm/pg-core";
        const datas = { criadoEm: timestamp("criado_em", { withTimezone: true }).notNull().defaultNow() };
        // export const velha = pgTable("velha", {});
        export const clinicas = pgTable("clinicas", {
          id: uuid("id").primaryKey().defaultRandom(), // a chave
          "nome": text().notNull(),
          ...datas,
        });
        export const pessoas = pgTable(
          "pessoas",
          {
            clinicaId: uuid("clinica_id").notNull().references(() => clinicas.id, { onDelete: "cascade" }),
            papel: papelEnum("papel").default("a, b) }"),
          },
          (t) => [index("i").on(t.clinicaId)],
        );
        export const nova = pgTable("nova", (t) => ({ id: t.integer().primaryKey() }));
        """)
        let r = EstruturaBanco.ler(ArquivosProjeto(p.pasta)!)
        #expect(r.tipo == "PostgreSQL" && !r.mais)
        #expect(ler() == ["src/db/schema.ts:4 clinicas: id uuid [chave]; nome text [obrigatório]; criado_em timestamp [obrigatório]", "src/db/schema.ts:9 pessoas: clinica_id uuid [obrigatório, liga em clinicas]; papel papelEnum", "src/db/schema.ts:17 nova: id integer [chave]"])
    }
    @Test func django() throws {
        try p.criar("app/models.py", """
        from django.db import models
        class Base(models.Model):
            criado_em = models.DateTimeField(auto_now_add=True)
            class Meta:
                abstract = True

        class Clinica(Base):
            \"\"\"Texto com class Falsa(models.Model): dentro\"\"\"
            class Tipo(models.TextChoices):
                A = "a", "A"
            nome = models.CharField("nome (completo)", max_length=9)  # comentário (
            obs = models.TextField(
                blank=True,
                help_text="x = models.CharField()",
            )
            codigo: str = models.SlugField(primary_key = True)

            def f(self):
                y = models.CharField()

        class Medico(models.Model):
            clinica = models.ForeignKey("app.Clinica", on_delete=models.CASCADE)
            chefe = models.ForeignKey('self', null=True, on_delete=models.SET_NULL)
            dono = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
            areas = models.ManyToManyField(Area)

        class Visao(models.Model):
            class Meta:
                managed = False
        class Ajuda:
            x = 1
        """)
        #expect(ler() == ["app/models.py:7 Clinica: criado_em DateTimeField; nome CharField [obrigatório]; obs TextField; codigo SlugField [chave]",
                          "app/models.py:21 Medico: clinica ForeignKey [obrigatório, liga em Clinica]; chefe ForeignKey [liga em Medico]; dono OneToOneField [obrigatório, liga em usuários]; areas ManyToManyField [liga em Area]"])
    }
    @Test func entityFramework() throws {
        try p.criar("Api/Data/Contexto.cs", """
        public class Contexto(DbContextOptions<Contexto> o) : DbContext(o)
        {
            public DbSet<Cliente> Clientes => Set<Cliente>();
            public DbSet<Dominio.Pedido> Pedidos { get; set; } = null!;
            public DbSet<Sumida> Sumidas { get; set; }
            // public DbSet<Velha> Velhas { get; set; }
            void M(DbSet<Cliente> x) { }
        }
        """)
        try p.criar("Api/Data/Entidades.cs", """
        public abstract class Base { public int Id { get; set; } }
        public class Cliente : Base
        {
            public const int X = 1;
            [MaxLength(9)] public required string Nome { get; set; }
            public string? Fone { get; set; } = "}";
            public ICollection<Pedido> Pedidos { get; set; } = new List<Pedido>();
            public string Inicial => Nome[..1];
            [NotMapped] public bool Fora { get; set; }
            public static int Total { get; set; }
            private int Secreto { get; set; }
            public int Calc { get { return 1; } }
        }
        public partial class Pedido
        {
            [Key] public long Numero { get; set; }
            public int ClienteId { get; set; }
            public Cliente Cliente { get; set; } = null!;
            public List<string> Itens { get; init; } = [];
        }
        """)
        try p.criar("Contratos/Cliente.cs", "public class Cliente { public int Errado { get; set; } }"); try p.criar("Api/Migrations/M.cs", "class M { DbSet<Velha> Velhas { get; } }")
        #expect(ler() == ["Api/Data/Entidades.cs:2 Clientes: Id int [chave]; Nome string [obrigatório]; Fone string", "Api/Data/Entidades.cs:14 Pedidos: Numero long [chave]; ClienteId int [obrigatório, liga em Clientes]; Itens List<string> [obrigatório]", "Api/Data/Contexto.cs:5 Sumidas: "])
    }
    @Test func prisma() throws {
        try p.criar("prisma/schema.prisma", """
        datasource db {
          provider = "postgresql"
          url      = env("DATABASE_URL")
        }
        model Cliente {
          id      Int      @id @default(autoincrement())
          nome    String?  // comentário
          pedidos Pedido[]
          @@map("clientes")
        }
        model Pedido {
          id        Int     @id
          cliente   Cliente @relation(fields: [clienteId], references: [id])
          clienteId Int
          marcas    String[]
        }
        """)
        #expect(EstruturaBanco.ler(ArquivosProjeto(p.pasta)!).tipo == "PostgreSQL")
        #expect(ler() == ["prisma/schema.prisma:5 Cliente: id Int [chave]; nome String", "prisma/schema.prisma:11 Pedido: id Int [chave]; clienteId Int [obrigatório, liga em Cliente]; marcas String[] [obrigatório]"])
    }
    @Test func arquivosSql() throws {
        try p.criar("migrations/001.sql", """
        -- CREATE TABLE velha (id int);
        create table if not exists "public"."Clientes" (
          id bigserial primary key,
          "nome completo" varchar(80) not null default 'a, b) (', -- nome
          key text, saldo numeric(10, 2), quando timestamp with time zone, marcas text[],
          clinica_id uuid references clinicas (id) on delete cascade,
          constraint um unique (id), check (saldo > 0), unique (key)
        );
        CREATE FUNCTION f() RETURNS void AS $$ it's; create table dentro (id int); $$ LANGUAGE sql;
        CREATE TEMP TABLE passageira (id int);
        CREATE VIRTUAL TABLE busca USING fts5(x);
        CREATE TABLE copia AS SELECT * FROM x;
        CREATE TABLE `itens` (`conta_id` int, `nota_id` int, tipo ENUM('a','b') NOT NULL, KEY ix (nota_id), PRIMARY KEY (conta_id, nota_id), FOREIGN KEY (conta_id, nota_id) REFERENCES notas(conta_id, id));
        """)
        try p.criar("migrations/002.sql", "CREATE TABLE clientes (id int);"); try p.criar("tests/x.sql", "CREATE TABLE de_teste (id int);"); try p.criar("src/a.js", "db.exec(`CREATE TABLE do_codigo (id int)`)")
        #expect(ler() == ["migrations/001.sql:2 Clientes: id bigserial [chave]; nome completo varchar(80) [obrigatório]; key text; saldo numeric(10, 2); quando timestamp with time zone; marcas text[]; clinica_id uuid [liga em clinicas]",
                          "migrations/001.sql:13 itens: conta_id int [chave]; nota_id int [chave, liga em notas]; tipo ENUM [obrigatório]"])
    }
    @Test func sqlDentroDoCodigoSoQuandoNaoHaOutro() throws {
        try p.criar("src/db.js", """
        import { DatabaseSync } from 'node:sqlite';
        // it's: CREATE TABLE comentada (id int)
        db.exec(`
        CREATE TABLE IF NOT EXISTS usuarios (
          id TEXT PRIMARY KEY, senha_hash TEXT NOT NULL
        );`);
        db.exec(`CREATE TABLE ${nome} (id int)`); aviso('CREATE TABLE não muda (nada)');
        """)
        #expect(ler() == ["src/db.js:4 usuarios: id TEXT [chave]; senha_hash TEXT [obrigatório]"] && EstruturaBanco.ler(ArquivosProjeto(p.pasta)!).tipo == "SQLite")
        try p.criar("base44/entities/A.jsonc", #"{"name":"A","properties":{}}"#)
        #expect(ler() == ["base44/entities/A.jsonc:1 A: "])
    }

    // MARK: hostis

    @Test func naoSaiDoProjetoNemAbreSegredos() throws {
        let sql = "CREATE TABLE inventada (id int);"
        try Data(sql.utf8).write(to: p.fora.appending(path: "a.sql"))
        _ = try p.atalho("a.sql", para: p.fora.appending(path: "a.sql")); _ = try p.atalho("pasta", para: p.fora)
        for n in [".env.sql/a.sql", "node_modules/x/a.sql", ".claude/worktrees/x/a.sql", "senhas.txt", "1/2/3/4/5/6/7/a.sql"] { try p.criar(n, sql) }
        #expect(ler().isEmpty)
        try p.criar("1/2/3/4/5/6/a.sql", sql); #expect(ler().count == 1)
        #expect(EstruturaBanco.ler(p.pasta.appending(path: "nada")).tabelas.isEmpty)
    }
    @Test(.timeLimit(.minutes(1))) func arquivosFeitosParaTravar() throws {
        let n = 100 * 1024
        func cheio(_ t: String) -> String { String(repeating: t, count: n / t.utf8.count) }
        try p.criar("package.json", #"{"dependencies":{"drizzle-orm":"1"}}"#)
        for (i, t) in ["pgTable(", "pgTable(\"a\", {", "pgTable(\"a\", { a: a(", "const a = {", "...a,", "`", "/*", "'\\"].enumerated() { try p.criar("d\(i).ts", cheio(t)) }
        for (i, t) in ["class A(", "class A(models.Model):\n", "\"\"\"", "class A(B):\n a = models.CharField(\n", " "].enumerated() { try p.criar("m\(i)/models.py", cheio(t)) }
        for (i, t) in ["DbSet<", "DbSet<A> A {", "class A {", "class A : A { public A A { get; set; } }\n", "[", "public DbSet<A> B { get; set; } class A {"].enumerated() { try p.criar("c\(i).cs", cheio(t)) }
        for (i, t) in ["model A {\n", "model A { a A @relation(fields: [a]) }\n", "a A(".self].enumerated() { try p.criar("p\(i).prisma", cheio(t)) }
        for (i, t) in ["{\"properties\":", "[", "\"\\u12", "{\"properties\":{\"a\":"].enumerated() { try p.criar("base44/entities/e\(i).jsonc", cheio(t)) }
        let c = ContinuousClock(); #expect(c.measure { _ = DetectorProjeto.olhar(p.pasta) } < .seconds(20))
        let q = try ProjetoDeTeste()
        for (i, t) in ["create table ", "create table a (", "create ", "create table a (a int references ", "$a$", "$", "create table a(a", "\""].enumerated() { try q.criar("s\(i).sql", cheio(t)); try q.criar("s\(i).js", cheio(t)) }
        #expect(c.measure { _ = DetectorProjeto.olhar(q.pasta) } < .seconds(20))
    }
    /// Python aceita uma linha na margem dentro dos parênteses: o campo fecha depois de a classe parecer ter acabado.
    @Test func campoQueFechaDepoisDaClasse() throws {
        try p.criar("models.py", "class A(models.Model):\n    nome = models.CharField(\nmax_length=10)\n"); #expect(ler().first?.contains("nome CharField") == true)
        try p.criar("models.py", "class A(models.Model):\n    nome = models.CharField(\nmax_length=10)"); #expect(ler().count == 1)
    }
    /// Uma base que herda de si mesma oito vezes multiplicava as colunas até acabar a memória.
    @Test(.timeLimit(.minutes(1))) func herancaEmCirculo() throws {
        let campos = (0..<12_000).map { "    c\($0) = models.TextField()\n" }.joined(), oito = Array(repeating: "A", count: 8).joined(separator: ",")
        try p.criar("models.py", "class A(\(oito)):\n\(campos)    class Meta:\n        abstract = True\n\nclass B(models.Model,\(oito)):\n    proprio = models.TextField()\n")
        let c = ContinuousClock(); var r: [TabelaBanco] = []
        #expect(c.measure { r = EstruturaBanco.ler(p.pasta).tabelas } < .seconds(10)); #expect(r.map(\.nome) == ["B"] && r[0].colunas.count == EstruturaBanco.maximoColunas)
        try p.criar("models.py", "class Base(models.Model):\n    criado = models.DateField()\n    class Meta:\n        abstract = True\n\nclass M(Base):\n    a = models.TextField()\n    class Meta:\n        abstract = True\n\nclass B(M, Base):\n    b = models.TextField()\n")
        #expect(EstruturaBanco.ler(p.pasta).tabelas.map { $0.colunas.map(\.nome) } == [["criado", "a", "b"]])
    }
    @Test func temTetoDeTabelasEColunas() throws {
        try p.criar("a.sql", (0..<400).map { "CREATE TABLE t\($0) (id int);\n" }.joined()); try p.criar("0.sql", "CREATE TABLE larga (" + (0..<500).map { "c\($0) int" }.joined(separator: ",") + ");")
        let r = EstruturaBanco.ler(p.pasta)
        #expect(r.tabelas.count == EstruturaBanco.maximo && r.mais && r.tabelas[0].colunas.count == EstruturaBanco.maximoColunas && Set(r.tabelas.map(\.id)).count == r.tabelas.count)
    }
}
