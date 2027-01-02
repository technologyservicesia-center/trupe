import Foundation
import Testing
@testable import PainelCore

@Suite struct LimiteAcentosTestes {
    /// O que passa, com a entrada cortada em blocos de `n` bytes.
    func passar(_ t: String, blocos n: Int = .max) -> String { String(decoding: passar(Array(t.utf8), blocos: n), as: UTF8.self) }
    func passar(_ b: [UInt8], blocos n: Int = .max) -> [UInt8] {
        var l = LimiteAcentos()
        return stride(from: 0, to: b.count, by: min(n, b.count)).flatMap { l.passar(Array(b[$0..<min($0 + min(n, b.count), b.count)])) }
    }
    func muitos(_ n: Int, _ a: String = "\u{301}") -> String { String(repeating: a, count: n) }

    @Test(arguments: [1, 2, 3, 7, 64, .max]) func noMaximo32PorLetraEntreBlocos(_ n: Int) {
        #expect(passar("a" + muitos(65_000 / 50) + "b" + muitos(3) + "ç" + muitos(40), blocos: n).unicodeScalars.elementsEqual(("a" + muitos(32) + "b" + muitos(3) + "ç" + muitos(32)).unicodeScalars))
        // Sem letra antes, o acento cairia no que já estava na tela.
        #expect(passar(muitos(5) + "a", blocos: n) == "a")
    }
    @Test(arguments: [1, 5, .max]) func textoComumPassaIgual(_ n: Int) {
        let t = "ação ÇÃO coração \r\n\u{1b}[31mvermelho\u{1b}[0m │┌─┐ 日本語 한국어 👩‍👩‍👧‍👦 👍🏽 🇧🇷🇵🇹🇧🇷 1️⃣ ❤️ "
            + "não é: coração".decomposedStringWithCanonicalMapping + " 한국어".decomposedStringWithCanonicalMapping + " क्षत्रिय नमस्ते ภาษาไทย العَرَبِيَّة עִבְרִית Tiếng Việt".decomposedStringWithCanonicalMapping
            + String(repeating: "각", count: 40).decomposedStringWithCanonicalMapping + String(repeating: "क्ष", count: 60) + String(repeating: "🇧🇷", count: 60)
        #expect(Array(passar(t, blocos: n).utf8) == Array(t.utf8))
    }
    /// Um comando de tela no meio não recomeça a conta: a cor, a volta do cursor, uma mensagem ou um comando malfeito.
    @Test(arguments: ["\u{1b}[0m", "\u{1b}[1;1H", "\u{8}", "\r", "\u{1b}]0;x\u{7}", "\u{1b}]0;x\u{1b}\\", "\u{1b}(B", "\u{1b}(\u{db}1", "\u{1b}[\u{db}1;1H", "\u{1b}P\u{db}\u{7}\u{1b}[1;1H", "\u{1b}7\u{1b}8", "\u{85}"], [1, 4, .max])
    func comandoNoMeioNaoRecomecaAConta(_ c: String, _ n: Int) {
        let r = passar("a" + String(repeating: muitos(40) + c, count: 50), blocos: n)
        #expect(r.unicodeScalars.count { $0 == "\u{301}" } == 32)
        // O comando em si não muda, a não ser pelo que não é ASCII dentro dele.
        #expect(r.unicodeScalars.count { $0.isASCII } == 1 + 50 * c.unicodeScalars.count { $0.isASCII })
    }
    /// Nem só acento gruda: emenda de emoji, consoante emendada, letra que puxa a próxima, coreano solto e caractere sem largura.
    @Test(arguments: ["👩\u{200d}", "क\u{94d}", "\u{d4e}", "\u{1160}", "\u{1100}", "\u{200b}", "\u{fe0f}", "\u{1f3fd}", "\u{e0061}", "\u{3164}", "\u{34f}", "\u{0600}"]) func outrosQueGrudam(_ g: String) {
        let r = passar("a" + muitos(1000, g)); #expect(r.map(\.unicodeScalars.count).max()! <= 34, "\(r.unicodeScalars.count)")
    }
    /// A tabela de letras da tela não é a do macOS: do que as duas não garantem ser letra nova, passam 128 seguidos. Um espaço recomeça.
    @Test func semLetraGarantidaPassam128Seguidos() {
        func raros(_ n: Int) -> String { muitos(n, "\u{1200}") }
        for n in [1, 7, .max] { #expect(passar(raros(1000) + " " + raros(1000) + "a", blocos: n) == raros(128) + " " + raros(128) + "a") }
        // Escrita de verdade, com espaços, e uma linha comprida sem nenhum: nada se perde.
        for t in [String(repeating: "ሰላም ለዓለም ", count: 100), String(repeating: "漢字かな", count: 500), String(repeating: "שלוםעולם", count: 100), String(repeating: "🙂🚀", count: 400), muitos(4000, "─")] { #expect(passar(t) == t) }
    }
    @Test func bytesErradosViramSinal() {
        #expect(passar([0x61, 0x9B, 0x31, 0x48, 0xE0, 0x80, 0x81, 0xED, 0xA0, 0x80, 0xFF, 0xC3, 0x62]) == Array("a\u{fffd}1H\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}b".utf8))
        // Dentro de um comando, somem.
        #expect(passar([0x1B, 0x5B, 0x9B, 0x31, 0x48, 0x61]) == Array("\u{1b}[1Ha".utf8))
        // Um caractere pela metade espera o resto.
        var l = LimiteAcentos()
        #expect(l.passar([0x61, 0xF0, 0x9F]) == [0x61] && l.passar([0x99]) == [] && l.passar([0x82, 0x62]) == Array("🙂b".utf8))
    }
    @Test func naoAtrasaASaida() {
        let comum = Array(String(repeating: "uma linha qualquer da compilação, com ação e │ traços │\r\n", count: 280).utf8)
        var l = LimiteAcentos()
        let t = ContinuousClock().measure { for _ in 0..<100 { _ = l.passar(comum) } }
        print("filtro: \(Double(comum.count) * 100 / 1_048_576 / (Double(t.components.attoseconds) / 1e18 + Double(t.components.seconds))) MB/s")
        #expect(t < .seconds(5))
    }
}
