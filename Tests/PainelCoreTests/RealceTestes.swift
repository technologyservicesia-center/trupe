import Foundation
import Testing
@testable import PainelCore

/// "palavra let", "numero 1"…: o tipo e o pedaço exato do texto, na ordem.
private func cores(_ s: String, _ l: Linguagem) -> [String] {
    Realce.colorir(s, l).map { "\($0.tipo.rawValue) \((s as NSString).substring(with: $0.faixa))" }
}

struct RealceTestes {
    @Test(arguments: [("App.tsx", Linguagem.javascript), ("a/b/util.MJS", .javascript), ("tipos.d.ts", .typescript), ("Form1.cs", .csharp), ("Trupe.swift", .swift), ("x.py", .python), ("deploy.sh", .shell),
                      ("Dockerfile", .shell), ("Dockerfile.dev", .shell), ("Makefile", .shell), (".zshrc", .shell), (".env", .shell), (".env.example", .shell), ("Package.resolved", .json), ("tsconfig.json", .json),
                      ("index.html", .html), ("Janela.xaml", .xml), ("App.csproj", .xml), ("Info.plist", .xml), ("logo.svg", .xml), ("site.scss", .css), ("README.md", .markdown), ("ci.yml", .yaml), ("Cargo.toml", .toml),
                      ("Cargo.lock", .toml), ("001.sql", .sql), (".gitignore", .lista), ("foto.png", .nenhuma), ("LICENSE", .nenhuma), ("sem.extensao-conhecida", .nenhuma), ("", .nenhuma)])
    func linguagemPeloNome(_ nome: String, _ l: Linguagem) { #expect(Linguagem(arquivo: nome) == l) }
    @Test(arguments: [("#!/bin/bash\necho", Linguagem.shell), ("#!/usr/bin/env python3.11\n", .python), ("#!/usr/bin/env -S NODE_ENV=x node --flag\n", .javascript), ("#!/usr/bin/env -S uv run --script\n", .python),
                      ("#! /usr/bin/swift", .swift), ("#!/usr/bin/env ruby\n", .nenhuma), ("#!", .nenhuma), ("texto\n#!/bin/sh", .nenhuma)])
    func linguagemPelaPrimeiraLinha(_ inicio: String, _ l: Linguagem) {
        #expect(Linguagem(arquivo: "bin/rodar", inicio: inicio) == l)
        // A extensão vale mais que a primeira linha.
        #expect(Linguagem(arquivo: "a.txt", inicio: inicio) == .nenhuma && Linguagem(arquivo: "a.json", inicio: inicio) == .json)
    }

    // MARK: um exemplo por linguagem

    @Test func javascript() {
        #expect(cores(Exemplos.js, .javascript) == [
            "comentario // início", "palavra import", "palavra from", "texto './x'", "palavra const", "palavra async", "tipo number", "palavra return", "texto `total ${", "texto 'n'", "numero 1",
            "texto } de ${", "texto `b${", "texto }`", "texto }`", "palavra const", "texto /[/'\"]+\\/x/gi", "funcao test", "numero 2", "numero 0xFF", "comentario /* fim\n */", "palavra class", "tipo Foo", "palavra extends", "tipo Bar",
        ])
    }
    @Test func jsx() {
        #expect(cores(Exemplos.jsx, .javascript) == [
            "palavra export", "palavra default", "palavra function", "funcao App", "tipo Props", "palavra return", "marca div", "marca className", "texto \"a\"", "marca onClick", "funcao abrir", "texto 'x'", "marca Item.Linha", "marca b", "funcao map", "marca li", "marca key", "marca li",
            "marca b", "comentario /* nota */", "marca div", "palavra const", "numero 3",
        ])
        // Fora do JSX, `<` compara ou abre um tipo.
        #expect(cores("if (a < b && c > d) { f<string>('x') }", .javascript) == ["palavra if", "tipo string", "texto 'x'"])
        #expect(cores("const f = <T,>(x: T) => 'a'", .javascript).last == "texto 'a'")
        #expect(cores("const a = <T>(x: T) => 'a'; type B = 'c'", .typescript).suffix(4) == ["texto 'a'", "palavra type", "tipo B", "texto 'c'"])
    }
    @Test func csharp() {
        #expect(cores(Exemplos.cs, .csharp) == [
            "palavra using", "tipo System", "palavra namespace", "tipo Loja", "palavra #region", "tipo Serializable", "palavra public", "palavra class", "tipo Pedido", "tipo Base", "palavra public", "tipo string", "palavra get", "palavra set",
            "palavra public", "tipo List", "tipo Item", "palavra private", "tipo void", "funcao Salvar", "tipo int", "palavra var", "texto @\"C:\\dir\\\"\"a\"", "palavra var", "texto $\"oi {", "funcao ToString", "texto \"N2\"", "texto } {{x}} {", "texto }\"",
            "palavra var", "texto $$\"\"\"a \"b\" {x} {{", "texto }}\"\"\"", "tipo char", "texto '\\''", "tipo Console", "funcao WriteLine", "palavra new", "tipo Pedido", "comentario // fim",
        ])
    }
    @Test func swift() {
        #expect(cores(Exemplos.swift, .swift) == [
            "palavra import", "tipo Foundation", "marca @MainActor", "palavra final", "palavra class", "tipo Sala", "tipo Tela", "palavra var", "texto \"a \\(", "texto \"n\"", "numero 1_000.5", "texto ) b\"", "palavra let", "texto #\"c \"d\" \\(x) \\#(", "texto )\"#",
            "palavra let", "texto \"\"\"\n    um \"dois\" \\(", "texto )\n    \"\"\"", "palavra func", "funcao mover", "tipo Int", "palavra return", "funcao f", "palavra for", "palavra in", "numero 0", "numero 5", "palavra where",
            "funcao replacing", "texto /-v[/\"]+$/", "comentario /* a /* b */ c */", "palavra #if", "tipo DEBUG", "palavra #endif",
        ])
        // Nomes de argumentos e nomes entre crases não são palavras da linguagem.
        #expect(cores("a.f(in: b, for: `class`)", .swift) == ["funcao f"] && cores("let final = a / b / c", .swift) == ["palavra let"])
    }
    @Test func python() {
        #expect(cores(Exemplos.py, .python) == [
            "comentario # início", "palavra from", "palavra import", "marca @app.route", "texto \"/\"", "palavra async", "palavra def", "funcao ver", "palavra self", "tipo int", "numero 1", "tipo str", "texto \"\"\"Um 'texto'\n    longo\"\"\"",
            "palavra if", "palavra not", "palavra None", "palavra else", "palavra return", "texto f\"{", "texto 'a'", "numero 4", "texto }\"", "texto rb'\\'x'", "palavra match", "palavra case", "numero 1e-3",
            "palavra class", "tipo Foo", "tipo Bar",
        ])
        #expect(cores("f\"{x:#04x}\" + 'b' # c", .python) == ["texto f\"{", "numero 04x", "texto }\"", "texto 'b'", "comentario # c"])
    }
    @Test func shell() {
        #expect(cores(Exemplos.sh, .shell) == [
            "comentario #!/bin/bash", "palavra set", "marca NOME", "texto \"$(", "funcao dirname", "texto \"$0\"", "texto )/x\"", "marca LISTA", "texto 'b c'", "palavra for", "palavra in", "marca ${LISTA[@]}", "palavra do", "funcao echo", "marca $x", "palavra done",
            "funcao fazer", "palavra local", "marca y", "numero 1", "numero 2", "funcao grep", "texto 'it'", "texto 's'", "funcao wc", "funcao cat", "texto 'FIM'", "texto não é $comando \"\nFIM", "marca A", "funcao make", "numero 2", "numero 1", "palavra if", "texto \"$1\"", "palavra then",
            "palavra exit", "numero 1", "palavra fi", "comentario # fim",
        ])
        #expect(cores("case $1 in\n  a) ls;;\nesac", .shell) == ["palavra case", "marca $1", "palavra in", "funcao ls", "palavra esac"])
        #expect(cores("cat <<-A <<B; ls\n\tum\n\tA\ndois\nB\nls", .shell) == ["funcao cat", "texto A", "texto B", "funcao ls", "texto \tum\n\tA", "texto dois\nB", "funcao ls"])
        #expect(cores("X=$(a b c) ls", .shell) == ["marca X", "funcao a", "funcao ls"])
    }
    @Test func dockerfileEMakefile() {
        #expect(cores("FROM node:20 AS base\nENV A=1\nRUN npm ci \\\n  --quiet && ls\nCMD [\"node\"]", .shell) == ["palavra FROM", "palavra ENV", "marca A", "numero 1", "palavra RUN", "funcao npm", "funcao ls", "palavra CMD", "texto \"node\""])
        #expect(cores("CC := gcc\nalvo: a.o\n\t$(CC) -o x", .shell) == ["marca CC", "marca alvo", "funcao CC"])
    }
    @Test func json() {
        #expect(cores(Exemplos.json, .json) == ["comentario // nota", "marca \"a\\\"b\"", "texto \"c: d\"", "marca \"n\"", "numero -1.5e+3", "marca \"l\"", "palavra true", "palavra null", "texto \"x\"", "marca \"o\"", "marca \"p\"", "numero 0"])
    }
    @Test func html() {
        #expect(cores(Exemplos.html, .html) == [
            "palavra DOCTYPE", "marca html", "comentario <!-- <b> -->", "marca html", "marca lang", "texto \"pt\"", "marca style", "tipo .a", "marca color", "numero #fff", "marca style", "marca script", "palavra if", "texto \"</b>\"", "texto `sem fim ", "marca script",
            "marca script", "marca type", "texto \"application/ld+json\"", "marca \"a\"", "numero 1", "marca script", "marca p", "marca class", "texto x", "marca hidden", "marca p", "marca br", "marca html",
        ])
        #expect(cores("<SCRIPT type='text/template'><b>'</SCRIPT><i>", .html) == ["marca SCRIPT", "marca type", "texto 'text/template'", "marca SCRIPT", "marca i"])
        // A marca de cima ficou sem fechar.
        #expect(cores("<div class=\n<p id=\"a\">", .html) == ["marca div", "marca class", "marca p", "marca id", "texto \"a\""])
    }
    @Test func xml() {
        #expect(cores(Exemplos.xaml, .xml) == [
            "palavra xml", "marca version", "texto \"1.0\"", "marca Window", "marca x:Name", "texto \"a\nb\"", "marca Style", "marca TargetType", "texto \"Button\"", "marca Setter", "marca Style", "marca Grid.Row", "marca Grid.Row", "marca Window",
        ])
    }
    @Test func css() {
        #expect(cores(Exemplos.scss, .css) == [
            "marca $cor", "numero #ff0033", "comentario // nota", "palavra @media", "numero 600px", "tipo a", "palavra :hover", "tipo .btn", "tipo #x", "marca color", "funcao var", "marca margin", "numero -5px", "numero .5em", "numero 50%", "palavra !important",
            "marca background", "funcao url", "texto data:image/png;base64,AA//", "palavra :focus", "palavra @include", "funcao sombra", "numero 2px", "comentario /* fim */", "marca content", "texto \"}\"",
        ])
    }
    @Test func markdown() {
        #expect(cores(Exemplos.md, .markdown) == [
            "marca nome", "titulo # Título com `código`", "texto `let x`", "marca docs/a.md", "marca https://a.com/b?c=1", "marca -", "marca 1.", "marca >", "comentario <!-- a\nb -->", "marca ```swift", "palavra let", "numero 1", "texto \"sem fim", "marca ```",
            "marca ~~~", "texto <b> ``` 'x\n", "marca ~~~", "titulo ## Fim",
        ])
        #expect(cores("# a\n```js\nlet a = `x\n", .markdown) == ["titulo # a", "marca ```js", "palavra let", "texto `x\n"])
        #expect(cores("#hash ``a`b`` `solto", .markdown) == ["texto ``a`b``"])
    }
    @Test func yaml() {
        #expect(cores(Exemplos.yaml, .yaml) == [
            "comentario # início", "marca nome", "texto \"a: b\"", "marca on", "marca url", "marca porta", "numero 8080", "marca ativo", "palavra true", "comentario # sim", "marca lista", "marca run", "texto         echo 'a: b' # não\n\n        ls",
            "marca with", "marca a", "numero 1", "marca b", "palavra null", "marca \"c d\"", "tipo &ancora", "marca e", "tipo *ancora", "marca f", "texto 'it''s'",
        ])
        #expect(cores("a: |\nb: 1", .yaml) == ["marca a", "marca b", "numero 1"] && cores("a: |", .yaml) == ["marca a"])
    }
    @Test func toml() {
        #expect(cores(Exemplos.toml, .toml) == [
            "comentario # início", "titulo [pacote.\"a b\"]", "marca nome", "texto \"x\"", "marca data", "numero 2026-12-29T10:00:00Z", "marca ok", "palavra true", "marca lista", "numero 1", "numero 2", "texto 'a'", "titulo [[bin]]", "marca \"chave x\"", "marca b", "numero 0xFF", "marca longo", "texto \"\"\"\num \"dois\"\n\"\"\"",
        ])
    }
    @Test func sql() {
        #expect(cores(Exemplos.sql, .sql) == [
            "comentario -- início", "palavra CREATE", "palavra TABLE", "palavra if", "palavra not", "palavra exists", "tipo uuid", "palavra primary", "palavra key", "tipo VARCHAR", "numero 20", "palavra SELECT", "funcao count", "texto \"Nome\"", "palavra FROM", "palavra WHERE", "texto 'it''s\n--'", "palavra AND", "numero 1.5", "comentario /* fim */",
        ])
    }
    @Test func lista() { #expect(cores("# pastas\nnode_modules/\n!a#b.log\n*.log", .lista) == ["comentario # pastas", "palavra !"]) }

    // MARK: sem fechar

    @Test func semFechar() {
        // Texto de uma linha só estraga a própria linha.
        for l in [Linguagem.javascript, .typescript, .csharp, .swift, .python] {
            let c = cores("x = \"abc\nreturn 1", l); #expect(c == ["texto \"abc", "palavra return", "numero 1"], "\(l) \(c)")
        }
        // Um buraco sem fechar, também: o sinal que o fecharia, na outra linha, não reabre o texto.
        #expect(cores("let a = \"b \\(c\nlet d = e) + 1", .swift) == ["palavra let", "texto \"b \\(", "palavra let", "numero 1"])
        #expect(cores("a = f\"b {c['d\nreturn e} + 1", .python) == ["texto f\"b {", "texto 'd", "palavra return", "numero 1"])
        #expect(cores("var a = $\"b {c\nreturn e} + 1;", .csharp) == ["palavra var", "texto $\"b {", "palavra return", "numero 1"])
        // O que ocupa várias linhas vai até o fim.
        for (s, l) in [("/* a\nb", Linguagem.javascript), ("/* a /* b */\nc", .swift), ("/* a", .css), ("<!-- a\nb", .html), ("<!-- a\nb", .markdown), ("/*", .sql), ("/*/", .csharp)] { #expect(cores(s, l) == ["comentario \(s)"], "\(l)") }
        for (s, l) in [("`a\nb", Linguagem.javascript), ("\"\"\"\na\"\"", .swift), ("'''a\n''", .python), ("@\"a\n\"\"", .csharp), ("'a\n''", .sql), ("'a\nb\"", .shell), ("\"a\nb\\\"", .shell), ("\"\"\"a\n", .toml)] {
            #expect(cores(s, l) == ["texto \(s)"], "\(l)")
        }
        #expect(cores("cat <<FIM\na\nFIMX", .shell) == ["funcao cat", "texto FIM", "texto a\nFIMX"])
        #expect(cores("<a b=\"c\n<d>", .html) == ["marca a", "marca b", "texto \"c\n<d>"])
        #expect(cores("```\na\n", .markdown) == ["marca ```", "texto a\n"])
    }

    // MARK: posições e limites

    /// Um emoji ocupa duas posições em UTF-16, e um acento separado, uma a mais.
    @Test func posicaoDepoisDeEmojiEAcento() {
        let antes = "// 👩‍👩‍👧 ação e\u{301}\n", s = antes + "let não = \"😀é\" + 1", t = Realce.colorir(s, .swift), base = (antes as NSString).length
        #expect(base == 20 && t.map(\.faixa) == [NSRange(location: 0, length: base - 1), NSRange(location: base, length: 3), NSRange(location: base + 10, length: 5), NSRange(location: base + 18, length: 1)])
        #expect(t.map(\.tipo) == [.comentario, .palavra, .texto, .numero] && t.last?.fim == (s as NSString).length)
        #expect(cores("\r\n# é\r\nx: 1\r\n", .yaml) == ["comentario # é", "marca x", "numero 1"])
    }
    @Test func vazioESemLinguagem() {
        for l in Linguagem.allCases { #expect(Realce.colorir("", l).isEmpty && Realce.colorir("\n", l).isEmpty && Realce.colorir(" ", l).isEmpty) }
        #expect(Realce.colorir("let a = 1", .nenhuma).isEmpty)
    }
    @Test func cabeAte1MBELinhasNormais() {
        let linha = String(repeating: "a", count: 20_000)
        #expect(Realce.cabe("") && Realce.cabe(linha) && Realce.cabe(linha + "\n" + linha + "\r\n" + linha))
        #expect(!Realce.cabe(linha + "a") && !Realce.cabe("a\n" + linha + "a\nb") && Realce.colorir("let " + linha, .swift).isEmpty)
        let cheio = String(repeating: "abc\n", count: 1 << 18)
        #expect(Realce.cabe(cheio) && !Realce.cabe(cheio + "a"))
        // 1 MB é o tamanho do arquivo, e não a quantidade de letras.
        #expect(!Realce.cabe(String(repeating: "é\n", count: 400_000)))
    }

    static func conferir(_ s: String, _ l: Linguagem) -> String? {
        let u = Array(s.utf16); var fim = 0
        for t in Realce.colorir(s, l) {
            if t.inicio < fim || t.tamanho <= 0 || t.fim > u.count { return "\(l): \(t) depois de \(fim), de \(u.count)" }
            // Nunca corta um emoji ao meio.
            for k in [t.inicio, t.fim] where k > 0 && k < u.count && UTF16.isLeadSurrogate(u[k - 1]) && UTF16.isTrailSurrogate(u[k]) { return "\(l): cortou em \(k)" }
            fim = t.fim
        }
        return nil
    }
    /// Cada exemplo, inteiro e cortado em cada posição, na sua linguagem.
    @Test(arguments: Exemplos.todos) func ordemELimitesEmCadaPrefixo(_ s: String, _ l: Linguagem) {
        let u = Array(s.utf16)
        for k in 0...u.count { let p = String(decoding: u[..<k], as: UTF16.self); if let e = Self.conferir(p, l) { Issue.record("\(e)\n\(p)"); return } }
    }
    /// O arquivo pode não ser o que o nome diz: cada exemplo em todas as linguagens, e pedaços embaralhados deles.
    @Test(arguments: Linguagem.allCases) func ordemELimitesComTextoEstranho(_ l: Linguagem) {
        var semente: UInt64 = 7
        func sorte(_ n: Int) -> Int { semente = semente &* 6364136223846793005 &+ 1442695040888963407; return Int((semente >> 33) % UInt64(n)) }
        let pedacos = ["\"", "'", "`", "\"\"\"", "'''", "\\", "\n", "\r\n", " ", "$", "${", "$(", "$((", "{", "}", "{{", "(", ")", "[", "]", "<", ">", "</", "/>", "/", "//", "/*", "*/", "#", "#{", "@", "@\"", "$\"", "$$\"\"\"", "#\"", "\"#", "\\(", "<!--", "-->",
                       "<script>", "</script>", "<style>", "```", "~~~", "<<", "<<A", "\nA\n", "|", ":", ": ", "- ", "=", "a", "if ", "f\"", "url(", "1", ".5", "0x", "-", "é", "😀", "\u{FEFF}", "\0", "&", ";", "%", "!"]
        for (s, _) in Exemplos.todos { if let e = Self.conferir(s, l) { Issue.record("\(e)\n\(s)") } }
        for _ in 0..<1500 {
            let s = (0..<(1 + sorte(24))).map { _ in pedacos[sorte(pedacos.count)] }.joined()
            if let e = Self.conferir(s, l) { Issue.record("\(e)\n\(s.debugDescription)"); return }
        }
    }

    // MARK: tempo

    static func tempo(_ s: String, _ l: Linguagem) -> Duration { ContinuousClock().measure { _ = Realce.colorir(s, l) } }
    /// 1 MB de código comum. Medido em debug: de 0,13 a 0,24 s. O limite é folgado, para um Mac ocupado.
    @Test func umMegaEmPoucosSegundos() {
        for (s, l) in Exemplos.todos {
            let bloco = s + "\n", cheio = String(repeating: bloco, count: (1 << 20) / bloco.utf8.count)
            let t = Self.tempo(cheio, l); #expect(Realce.cabe(cheio) && t < .seconds(5), "\(l): \(t)")
        }
    }
    /// Aberturas repetidas que nunca fecham, em linhas quase do maior tamanho que cabe: pega uma leitura que volta sobre o que já leu. A pior levou 0,1 s em debug.
    @Test func aberturasSemFimNaoTravam() {
        // Uma abertura só e uma fila enorme do mesmo sinal.
        for (a, c) in [("f\"", "{"), ("$\"", "{"), ("$$\"\"\"", "{"), ("#\"", "\""), ("#\"", "\\"), ("@\"", "\""), ("\"", "$"), ("```", "`"), ("x = ", "$"), ("x = ", "#"), ("x = ", "@"), ("a: ", "|"), ("", "`"), ("", ">"), ("", "-"), ("", "}")] {
            let s = String(repeating: a + String(repeating: c, count: 19_000) + "\n", count: 2)
            for l in Linguagem.allCases { let t = Self.tempo(s, l); #expect(t < .seconds(2), "\(l) \(a)\(c): \(t)") }
        }
        for p in ["`${", "\"", "'", "\"\"\"", "$\"{", "$$$", "f'{", "\\(", "\"\\(", "/*", "= /[", "#/ ", "<a ", "<a>", "<a b=", "<!--", "<script>", "$(", "\"$(", "${", "((", "<<A ", "{", "[", "#{", "a ", "`", "`` ` ", "](", "- ", "a:", "> ", "|\n", "```\n", "<<A\n", "[a\n", "a{\n", "/*\n", "\\"] {
            let linha = String(repeating: p, count: p.hasSuffix("\n") ? 1 : 19_000 / p.utf16.count) + "\n", s = String(repeating: linha, count: 60_000 / linha.utf8.count)
            for l in Linguagem.allCases {
                let t = Self.tempo(s, l); #expect(t < .seconds(2), "\(l) \(p.debugDescription): \(t)")
            }
        }
    }
    @Test func canceladoVoltaVazio() async {
        let s = String(repeating: Exemplos.swift + "\n", count: 1500)
        let t = Task.detached { while !Task.isCancelled { await Task.yield() }; return Realce.colorir(s, .swift) }
        t.cancel(); #expect(await t.value.isEmpty && !Realce.colorir(s, .swift).isEmpty)
    }
}

private enum Exemplos {
    static let todos: [(String, Linguagem)] = [(js, .javascript), (jsx, .javascript), (js, .typescript), (cs, .csharp), (swift, .swift), (py, .python), (sh, .shell), (json, .json), (html, .html), (xaml, .xml), (scss, .css), (md, .markdown), (yaml, .yaml), (toml, .toml), (sql, .sql)]
    static let js = #"""
    // início
    import { a } from './x'
    const soma = async (n: number) => {
      return `total ${a['n'] + 1} de ${`b${n}`}`
    }
    const r = /[/'"]+\/x/gi.test(n) / 2 / 0xFF /* fim
     */
    class Foo extends Bar {}
    """#
    static let jsx = #"""
    export default function App({ a }: Props) {
      return (
        <div className="a" onClick={() => abrir({ b: 'x' })}>
          Não é 'texto' {a > b} <Item.Linha />
          <b>{a.map(i => <li key={i}>d'água</li>)}</b> {/* nota */}
        </div>
      )
    }
    const n = 3
    """#
    static let cs = #"""
    using System;
    namespace Loja;
    #region Don't
    [Serializable]
    public class Pedido : Base {
        public string Nome { get; set; }
        public List<Item> Itens => itens;
        private void Salvar(int n) {
            var a = @"C:\dir\""a";
            var b = $"oi {n.ToString("N2")} {{x}} {b}";
            var c = $$"""a "b" {x} {{n}}""";
            char d = '\'';
            Console.WriteLine(new Pedido()); // fim
        }
    }
    """#
    static let swift = ##"""
    import Foundation
    @MainActor final class Sala: Tela {
        var a = "a \(b["n"] + 1_000.5) b"
        let c = #"c "d" \(x) \#(e)"#
        let d = """
        um "dois" \(e)
        """
        func mover(_ x: Int) {
            return f(x)
        }
        for i in 0..<5 where i > x { s.replacing(/-v[/"]+$/) }
        /* a /* b */ c */
    #if DEBUG
    #endif
    }
    """##
    static let py = #"""
    # início
    from a import b
    @app.route("/")
    async def ver(self, n: int = 1) -> str:
        """Um 'texto'
        longo"""
        x = a if not None else b
        return f"{b['a']:>4}" + rb'\'x'
    match x:
        case 1e-3: y
    class Foo(Bar): z
    """#
    static let sh = #"""
    #!/bin/bash
    set -e
    NOME="$(dirname "$0")/x"
    LISTA=(a 'b c')
    for x in ${LISTA[@]}; do echo $x; done
    fazer() {
      local y=$((1 << 2))
      grep 'it''s' a#b | wc -l
    }
    cat > a.txt <<'FIM'
    não é $comando "
    FIM
    A=b make tudo 2>&1
    if [ "$1" = x ]; then exit 1; fi # fim
    """#
    static let json = #"""
    { // nota
      "a\"b": "c: d", "n" : -1.5e+3,
      "l": [true, null, "x"], "o": {"p":0}
    }
    """#
    static let html = #"""
    <!DOCTYPE html>
    <!-- <b> -->
    <html lang="pt">
    <style>.a { color: #fff }</style>
    <script>if (a < b) { x = "</b>" + `sem fim </script>
    <script type="application/ld+json">{"a": 1}</script>
    <p class=x hidden>d'água 1 < 2 & "nada"</p><br/>
    </html>
    """#
    static let xaml = #"""
    <?xml version="1.0"?>
    <Window x:Name="a
    b">
      <Style TargetType="Button"><Setter/></Style>
      <Grid.Row>it's</Grid.Row><![CDATA[ <b> "x ]]>
    </Window>
    """#
    static let scss = #"""
    $cor: #ff0033; // nota
    @media (min-width: 600px) {
      a:hover, .btn > #x {
        color: var(--cor); margin: -5px .5em 50% auto !important;
        background: url(data:image/png;base64,AA//);
        &:focus { @include sombra(2px); /* fim */ content: "}" }
      }
    }
    """#
    static let md = #"""
    ---
    nome: x
    ---
    # Título com `código`
    Um `let x` e [link](docs/a.md), https://a.com/b?c=1 d'água
    - item
    1. outro
    > nota <!-- a
    b -->
    ```swift
    let x = 1 + "sem fim
    ```
    ~~~
    <b> ``` 'x
    ~~~
    ## Fim
    """#
    static let yaml = #"""
    # início
    nome: "a: b"
    on: push
    url: http://a.com/#b
    porta: 8080
    ativo: true # sim
    lista:
      - run: |
            echo 'a: b' # não

            ls
        with: { a: 1, b: null, "c d": &ancora x }
    e: *ancora
    f: 'it''s'
    """#
    static let toml = #"""
    # início
    [pacote."a b"]
    nome = "x"
    data = 2026-12-29T10:00:00Z
    ok = true
    lista = [
      1, 2,
      'a'
    ]
    [[bin]]
    "chave x" = { b = 0xFF }
    longo = """
    um "dois"
    """
    """#
    static let sql = #"""
    -- início
    CREATE TABLE if not exists a (id uuid primary key, b VARCHAR(20));
    SELECT count(*), "Nome" FROM a WHERE b = 'it''s
    --' AND c > 1.5 /* fim */
    """#
}
