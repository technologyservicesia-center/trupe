import Foundation
import Testing
@testable import PainelCore

@Suite struct DoacaoTestes {
    /// O exemplo do manual do Banco Central, com a conferência que ele publica.
    @Test func codigoIgualAoDoBancoCentral() throws {
        let p = try #require(Pix(chave: "123e4567-e12b-12d1-a456-426655440000", nome: "Fulano de Tal", cidade: "BRASILIA"))
        #expect(p.codigo == "00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-4266554400005204000053039865802BR5913Fulano de Tal6008BRASILIA62070503***63041D3D")
        #expect(Pix.conferencia("123456789") == 0x29B1)
    }
    /// Um dado que o banco não leria não vira código.
    @Test func dadoRuimNaoViraCodigo() {
        for (c, n, d) in [("", "TRUPE", "BRASIL"), ("a b", "TRUPE", "BRASIL"), (String(repeating: "a", count: 78), "TRUPE", "BRASIL"), ("chave\n", "TRUPE", "BRASIL"), ("chave", "", "BRASIL"), ("chave", "JOSÉ", "BRASIL"),
                          ("chave", String(repeating: "N", count: 26), "BRASIL"), ("chave", "TRUPE", "SÃO PAULO"), ("chave", "TRUPE", "CIDADE COMPRIDA X"), ("chave", " TRUPE", "BRASIL")] { #expect(Pix(chave: c, nome: n, cidade: d) == nil, "\(c)|\(n)|\(d)") }
    }
    /// Sem chave, a tela sumiria sem ninguém notar. E o app vai para outras pessoas: nada de CPF nem telefone. O Pix registra tudo em minúsculas.
    @Test func chaveDoApp() throws {
        let c = Doacao.chave; #expect(try #require(Doacao.pix).codigo.contains(String(format: "01%02d", c.count) + c + "5204") && c == c.lowercased())
        #expect(UUID(uuidString: c) != nil || c.wholeMatch(of: /[^@\s]+@[^@\s]+\.[a-z]+/) != nil)
    }
}
