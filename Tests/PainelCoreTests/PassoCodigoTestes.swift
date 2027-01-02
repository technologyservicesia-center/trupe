import Foundation
import Testing
@testable import PainelCore

/// O código de um passo, lido do arquivo do Claude. Segredos inventados.
@Suite struct PassosDaConversa {
    static func pediu(_ id: String, _ nome: String, _ e: ValorJSON) -> String {
        ValorJSON.objeto(["type": .texto("assistant"), "message": .objeto(["content": .lista([.objeto(["type": .texto("tool_use"), "id": .texto(id), "name": .texto(nome), "input": e])])])]).escrito()
    }
    static func voltou(_ id: String, _ t: String, erro: Bool = false, _ pronto: ValorJSON = .nulo) -> String {
        ValorJSON.objeto(["type": .texto("user"), "toolUseResult": pronto, "message": .objeto(["content": .lista([.objeto(["type": .texto("tool_result"), "tool_use_id": .texto(id), "is_error": .logico(erro), "content": .texto(t)])])])]).escrito()
    }
    static func comando(_ c: String, _ d: String = "") -> ValorJSON { .objeto(d.isEmpty ? ["command": .texto(c)] : ["command": .texto(c), "description": .texto(d)]) }
    static func saida(_ t: String, _ erro: String = "") -> ValorJSON { .objeto(["stdout": .texto(t), "stderr": .texto(erro), "isImage": .logico(false)]) }
    private func ler(_ linhas: [String], _ id: String? = "t1", _ nome: String = "Bash", linha: String = "", depois: Int = 0, segredos: [String] = []) throws -> PassoCodigo? {
        let c = CasaFalsa(); defer { try? FileManager.default.removeItem(at: c.raiz) }
        try c.transcricao("s", linhas)
        return c.leitor.passo("s", id: id, nome: nome, linha: linha, depois: depois, limpar: Redator(segredos))
    }

    @Test func comandoComAResposta() throws {
        let p = try #require(try ler([Self.pediu("t0", "Bash", Self.comando("pwd")), Self.pediu("t1", "Bash", Self.comando("ls -la\necho fim", "Listar")), Self.voltou("t0", "x"), Self.voltou("t1", "", Self.saida("\u{1B}[32mverde\u{1B}[0m\r\nfim\n", "aviso"))]))
        #expect(p.partes.map(\.titulo) == ["Comando", "Resposta"] && p.partes[0].linguagem == .shell && p.arquivo == nil)
        #expect(p.partes[0].texto == "ls -la\necho fim" && p.partes[1].linhas.map(\.texto) == ["verde", "fim", "", "aviso"])
        #expect(try ler([Self.pediu("t1", "Bash", Self.comando("true"))])?.partes[1].recado == "Ainda não respondeu.")
        #expect(try ler([Self.pediu("t1", "Bash", Self.comando("true")), Self.voltou("t1", "", Self.saida(""))])?.partes[1].recado == "Terminou sem escrever nada.")
        #expect(try ler([Self.pediu("t1", "Bash", Self.comando("falso")), Self.voltou("t1", "<tool_use_error>não existe</tool_use_error>", erro: true)])?.partes[1] == .init("Não deu certo", .nenhuma, [LinhaCodigo("não existe")]))
        #expect(try ler([Self.pediu("outro", "Bash", Self.comando("ls"))]) == nil)
    }
    @Test func edicaoMostraAntesEDepoisComOsNumeros() throws {
        let trecho = ValorJSON.objeto(["oldStart": .inteiro(10), "newStart": .inteiro(12), "lines": .lista([" igual", "-velha", "+nova", "+mais", " fim", "\\ No newline at end of file"].map { .texto($0) })])
        let outro = ValorJSON.objeto(["oldStart": .inteiro(40), "newStart": .inteiro(43), "lines": .lista([.texto("-sai")])])
        let e = ValorJSON.objeto(["file_path": .texto("/x/loja/a.ts"), "old_string": .texto("velha"), "new_string": .texto("nova\nmais")])
        let p = try #require(try ler([Self.pediu("t1", "Edit", e), Self.voltou("t1", "ok", .objeto(["structuredPatch": .lista([trecho, outro])]))], "t1", "Edit"))
        #expect(p.arquivo == "/x/loja/a.ts" && p.linha == 13 && p.partes.count == 1 && p.partes[0].linguagem == .typescript)
        #expect(p.partes[0].linhas == [LinhaCodigo("igual", antes: 10, depois: 12), LinhaCodigo("velha", .saiu, antes: 11), LinhaCodigo("nova", .entrou, depois: 13), LinhaCodigo("mais", .entrou, depois: 14), LinhaCodigo("fim", antes: 12, depois: 15), LinhaCodigo("", .salto), LinhaCodigo("sai", .saiu, antes: 40)])
        #expect(p.partes[0].texto == "igual\nnova\nmais\nfim")
        // Ainda sem resposta: o que ele pediu para mudar.
        let q = try #require(try ler([Self.pediu("t1", "Edit", e)], "t1", "Edit"))
        #expect(q.partes[0].linhas.map(\.sinal) == [.saiu, .entrou, .entrou])
    }
    @Test func escritaELeitura() throws {
        let p = try #require(try ler([Self.pediu("t1", "Write", .objeto(["file_path": .texto("/x/a.py"), "content": .texto("import os\nprint(1)\n")]))], "t1", "Write"))
        #expect(p.partes == [.init("Conteúdo", .python, [LinhaCodigo("import os", depois: 1), LinhaCodigo("print(1)", depois: 2)])])
        let f = ValorJSON.objeto(["type": .texto("text"), "file": .objeto(["content": .texto("a\nb"), "startLine": .inteiro(30)])])
        let l = try #require(try ler([Self.pediu("t1", "Read", .objeto(["file_path": .texto("/x/a.sql")])), Self.voltou("t1", "30→a", f)], "t1", "Read"))
        #expect(l.linha == 30 && l.partes[0].linhas.map(\.depois) == [30, 31] && l.partes[0].linguagem == .sql)
    }
    @Test func nadaDeSegredoNemDeArquivoDeSenha() throws {
        // A senha liberada na conversa, uma que tem cara de senha, uma chave privada e o que veio de um `.env`.
        let a = try #require(try ler([Self.pediu("t1", "Bash", Self.comando("echo Zebra-2024x")), Self.voltou("t1", "", Self.saida("Zebra-2024x\nDB_PASSWORD=Qwerty123!\nfim"))], segredos: ["Zebra-2024x"]))
        let t = a.partes.map(\.texto).joined(separator: "\n")
        #expect(!t.contains("Zebra") && !t.contains("Qwerty") && t.hasSuffix("fim"))
        let b = try #require(try ler([Self.pediu("t1", "Bash", Self.comando("sed -n 1,3p chave")), Self.voltou("t1", "", Self.saida("oi\n-----BEGIN PRIVATE KEY-----\nabc\n"))]))
        #expect(b.partes[1].linhas.isEmpty && b.partes[1].recado?.contains("chave privada") == true)
        for c in ["cat ~/x/.env", "grep A \"/a b/.env.local\"", "source ./.env;ls", "cat <id_rsa", "scp x:/srv/app/.env ."] {
            let p = try #require(try ler([Self.pediu("t1", "Bash", Self.comando(c)), Self.voltou("t1", "", Self.saida("coisa"))]))
            #expect(p.partes[1].linhas.isEmpty && p.partes[1].recado != nil, "\(c)")
        }
        for n in ["Read", "Write", "Edit"] {
            let e = ValorJSON.objeto(["file_path": .texto("/x/.env"), "content": .texto("coisa"), "old_string": .texto("coisa"), "new_string": .texto("coisa")])
            let p = try #require(try ler([Self.pediu("t1", n, e), Self.voltou("t1", "coisa", .objeto(["file": .objeto(["content": .texto("coisa")])]))], "t1", n))
            #expect(p.partes.allSatisfy { $0.linhas.isEmpty && $0.recado != nil }, "\(n)")
        }
        // Um texto que inverte a leitura aparece marcado.
        #expect(try ler([Self.pediu("t1", "Bash", Self.comando("ls \u{202E}x"))])?.partes[0].texto == "ls ⟨U+202E⟩x")
    }
    /// Os passos de antes desta versão não têm número: valem o nome, a linha que ficou e a ordem.
    /// O conteúdo de um arquivo de senha também chega por uma busca, por um curinga ou por uma comparação.
    @Test func arquivoDeSenhaPorOutroCaminho() throws {
        func resposta(_ nome: String, _ e: ValorJSON, _ volta: String, erro: Bool = false) throws -> PassoCodigo.Parte? { try ler([Self.pediu("t1", nome, e), Self.voltou("t1", volta, erro: erro)], "t1", nome)?.partes.last }
        for e in [["pattern": "PASS", "path": "/x/loja/.env"], ["pattern": "PASS", "glob": "**/.env*"]] {
            let p = try #require(try resposta("Grep", .objeto(e.mapValues { .texto($0) }), "DB_PASS=abcdefgh")); #expect(p.linhas.isEmpty && p.recado != nil)
        }
        for c in ["cat .env*", "cat /x/loja/.env?", "head -5 '.env'"] { #expect(try resposta("Bash", Self.comando(c), "DB_PASS=abcdefgh")?.linhas.isEmpty == true, "\(c)") }
        // Numa busca na pasta inteira, saem só as linhas do arquivo de senha.
        let achado = "src/a.ts:3:const PASS = 1\n./.env:7:DB_PASS=abcdefgh\n./.env-8-OUTRA=ijklmnop\nsrc/b.ts:9:PASS"
        for erro in [false, true] { let p = try #require(try resposta("Bash", Self.comando("grep -rn PASS ."), achado, erro: erro)); #expect(p.linhas.map(\.texto) == ["src/a.ts:3:const PASS = 1", "(linhas de um arquivo que costuma guardar senhas)", "src/b.ts:9:PASS"]) }
        #expect(try resposta("Bash", Self.comando("git diff"), "diff --git a/.env b/.env\n--- a/.env\n+++ b/.env\n+DB_PASS=abcdefgh")?.linhas.isEmpty == true)
        // Uma resposta comum, com dois pontos e traços, continua inteira.
        let comum = "12:30 pronto\nhttps://exemplo.com/a-1-b\nsrc/app.ts-4-const x = 1\n- item: ok"; #expect(try resposta("Bash", Self.comando("npm test"), comum)?.texto == comum)
    }
    @Test func outrosCaminhosParaUmaSenha() throws {
        func resposta(_ nome: String, _ e: ValorJSON, _ volta: String) throws -> PassoCodigo.Parte? { try ler([Self.pediu("t1", nome, e), Self.voltou("t1", volta)], "t1", nome)?.partes.last }
        for e: ValorJSON in [.objeto(["paths": .lista([.texto("/x/a.ts"), .texto("/x/.env")])]), .objeto(["uri": .texto("file:///x/.env")]), .objeto(["alvo": .objeto(["arquivo": .texto("/x/.env")])])] { #expect(try resposta("mcp__disco__ler", e, "DB_PASS=abcdefgh")?.linhas.isEmpty == true) }
        // Falar de um ".env" não é abrir um.
        #expect(try resposta("Agent", .objeto(["prompt": .texto("Explique o que é um .env")]), "É um arquivo.")?.texto == "É um arquivo.")
        for c in ["cat .en?", "cat .e*", "printenv", "env | sort", "sudo env", "set", "export -p", "cd x && docker compose -f a.yml config", "docker-compose config", "docker inspect loja"] { #expect(try resposta("Bash", Self.comando(c), "DB_PASS=abcdefgh")?.linhas.isEmpty == true, "\(c)") }
        for c in ["env FOO=1 npm test", "docker compose ps", "ls *.ts", "set -e"] { #expect(try resposta("Bash", Self.comando(c), "certo")?.texto == "certo", "\(c)") }
        let oculta = "(linhas de um arquivo que costuma guardar senhas)"
        #expect(try resposta("Bash", Self.comando("grep -rn PASS ."), "./Meus Dados/.env:3:DB_PASS=abcdefgh\na.ts:1:x")?.linhas.map(\.texto) == [oculta, "a.ts:1:x"])
        #expect(try resposta("Bash", Self.comando("grep -rnC1 PASS /x"), "/x/loja-2-nova/.env-4-OUTRA=ijklmnop\n/x/loja-2-nova/a.ts-4-ok")?.linhas.map(\.texto) == [oculta, "/x/loja-2-nova/a.ts-4-ok"])
    }
    /// Chaves e senhas partidas ao meio também não aparecem.
    @Test func chaveSemOComecoESenhaNoCorte() throws {
        func texto(_ volta: String, _ segredos: [String] = []) throws -> PassoCodigo.Parte? { try ler([Self.pediu("t1", "Bash", Self.comando("sed -n 5,9p x.yml")), Self.voltou("t1", volta)], segredos: segredos)?.partes.last }
        #expect(try texto("-----BEGIN PGP PRIVATE KEY BLOCK-----\n\nlQOYBF\n-----END PGP PRIVATE KEY BLOCK-----")?.linhas.isEmpty == true)
        let miolo = "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQC7VJTUt9Us8cKj"
        #expect(try texto("  \(miolo)\n12:\(miolo)\nchave: \"\(miolo)\",")?.linhas.map(\.texto) == ["  [escondido]", "12:[escondido]", "chave: \"[escondido]\","])
        // Um caminho comprido, um número de versão e um código de conferência continuam à vista.
        let comum = "/Users/ana/Projetos/Loja2/Aplicacao/Telas/Pedidos/Detalhes/Resumo/Item\n\(String(repeating: "a1b2", count: 16))\n\"integrity\": \"sha512-\(miolo)\""; #expect(try texto(comum)?.texto == comum)
        let grande = String(repeating: "x", count: 599_990) + "\n" + "abc Zebra-Listrada-99 fim\n" + String(repeating: "y", count: 50)
        #expect(try texto(grande, ["Zebra-Listrada-99"])?.texto.contains("Zebra") == false)
        #expect(try texto(String(repeating: "x", count: 599_995) + "Zebra-Listrada-99" + String(repeating: "y", count: 50), ["Zebra-Listrada-99"])?.texto.contains("Zebra") == false)
    }
    @Test func projetosCitadosNumTexto() {
        let r = LeitorConversas.citadas(noTexto: "Falei de marketing.\ncd ~/Projetos/crm-novo && ls /Users/a/Projetos/crm-novo/src Projetos/crm", em: URL(filePath: "/Users/a/Projetos"), nomes: ["marketing", "crm", "crm-novo"])
        #expect(r == ["crm-novo": 2, "crm": 1])
    }
    @Test func passoAntigoEAchadoPelaLinha() throws {
        let l = [Self.pediu("a", "Bash", Self.comando("npm test", "Testar")), Self.voltou("a", "", Self.saida("um")), Self.pediu("b", "Bash", Self.comando("ls", "Ver")), Self.pediu("c", "Bash", Self.comando("npm test", "Testar")), Self.voltou("c", "", Self.saida("dois"))]
        #expect(try ler(l, nil, linha: "Testar", depois: 0)?.partes[1].texto == "dois")
        #expect(try ler(l, nil, linha: "Testar", depois: 1)?.partes[1].texto == "um")
        #expect(try ler(l, nil, linha: "Testar", depois: 2) == nil && ler(l, nil, linha: "Outro") == nil)
    }
    @Test func passoDeUmAjudante() throws {
        let c = CasaFalsa(); defer { try? FileManager.default.removeItem(at: c.raiz) }
        try c.transcricao("s", [Self.pediu("t0", "Agent", .objeto(["prompt": .texto("vá")]))])
        try c.gravar(".claude/projects/p/s/subagents/agent-1.jsonl", Self.pediu("t9", "Bash", Self.comando("ls")) + "\n")
        #expect(c.leitor.passo("s", id: "t9", nome: "Bash", linha: "", limpar: Redator([]))?.partes[0].texto == "ls")
        #expect(c.leitor.passo("s", id: "t0", nome: "Agent", linha: "", limpar: Redator([]))?.partes.first?.texto == "vá")
        #expect(c.leitor.passo("sumida", id: "t9", nome: "Bash", linha: "", limpar: Redator([])) == nil)
    }
    @Test func textoEnormeTemLimite() throws {
        let p = try #require(try ler([Self.pediu("t1", "Bash", Self.comando("seq")), Self.voltou("t1", "", Self.saida((1...9000).map(String.init).joined(separator: "\n")))]))
        #expect(p.partes[1].linhas.count == PassoCodigo.maisLinhas && p.partes[1].recado == "Mostrando as primeiras 3000 linhas de 9000.")
        let relogio = ContinuousClock.now
        #expect(try ler([Self.pediu("t1", "Bash", Self.comando("x")), Self.voltou("t1", "", Self.saida(String(repeating: "a:", count: 3_000_000)))])?.partes[1].recado != nil)
        #expect(ContinuousClock.now - relogio < .seconds(20))
    }
    @Test func contaOsProjetosCitados() throws {
        let c = CasaFalsa(); defer { try? FileManager.default.removeItem(at: c.raiz) }
        try c.transcricao("s", [Self.pediu("a", "Bash", Self.comando("cd ~/Projetos/crm && ls /c/Projetos/crm-novo/x /c/Projetos/crm-novo")), Self.pediu("b", "Read", .objeto(["file_path": .texto("/c/Projetos/crm-novo/a.ts")])), Self.pediu("c", "Bash", Self.comando("ls /c/Projetos/desconhecido /c/Projetos/"))])
        #expect(c.leitor.citadas(["s", "sumida"], em: URL(filePath: "/c/Projetos"), nomes: ["crm", "crm-novo", "nunca"]) == ["crm": 1, "crm-novo": 3])
    }
}
