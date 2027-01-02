import Foundation

/// O Pix que recebe as doações. O código é o "copia e cola" do Banco Central: o mesmo texto vai no QR code e no botão de copiar.
public struct Pix: Equatable, Sendable {
    public let chave: String, nome: String, cidade: String

    /// Nulo quando não dá um código que o banco leia: melhor não pedir doação do que mostrar um que falha.
    public init?(chave: String, nome: String, cidade: String) {
        func serve(_ t: String, _ limite: Int) -> Bool { !t.isEmpty && t.count <= limite && t.unicodeScalars.allSatisfy { (0x20...0x7E).contains($0.value) } && t == t.trimmingCharacters(in: .whitespaces) }
        guard serve(chave, 77), !chave.contains(" "), serve(nome, 25), serve(cidade, 15) else { return nil }
        self.chave = chave; self.nome = nome; self.cidade = cidade
    }

    /// Sem valor: quem doa escolhe quanto, no app do banco.
    public var codigo: String {
        func campo(_ id: String, _ v: String) -> String { id + String(format: "%02d", v.count) + v }
        let conta = campo("26", campo("00", "br.gov.bcb.pix") + campo("01", chave))
        let t = campo("00", "01") + conta + campo("52", "0000") + campo("53", "986") + campo("58", "BR") + campo("59", nome) + campo("60", cidade) + campo("62", campo("05", "***")) + "6304"
        return t + String(format: "%04X", Self.conferencia(t))
    }

    /// CRC-16/CCITT-FALSE, a conta que o banco refaz para saber se o código chegou inteiro.
    static func conferencia(_ t: String) -> UInt16 {
        t.utf8.reduce(0xFFFF) { c, b in (0..<8).reduce(c ^ UInt16(b) << 8) { x, _ in x & 0x8000 != 0 ? x << 1 ^ 0x1021 : x << 1 } }
    }
}

public enum Doacao {
    /// Fica à vista de todo mundo que tem o app: a dona do projeto escolheu usar este e-mail. Nunca CPF nem telefone.
    /// Sem chave, a tela de doação não aparece e a abertura vai direto para a Trupe.
    public static let chave = "technology.services.ia@gmail.com"
    public static let pix = Pix(chave: chave, nome: "TRUPE", cidade: "BRASIL")
}
