import Foundation

/// As portas deste Mac que um container ou um serviço do Compose abre. Do que o projeto escreveu, só o número vale: o endereço é sempre `localhost`.
public enum PortaLocal {
    /// Bancos e filas não respondem a um navegador.
    static let semPagina: Set<Int> = [1433, 3306, 5432, 5672, 6379, 9092, 11211, 27017]
    /// Lê "8080:80", "127.0.0.1:5353:53/udp", "3000-3002:3000-3002" e "8080 → 80", na ordem e sem repetir.
    public static func ler(_ portas: [String]) -> [Int] {
        var r: [Int] = []
        for p in portas {
            let t = p.trimmingCharacters(in: .whitespaces).lowercased()
            guard !t.contains("udp"), !t.contains("$") else { continue }
            let limpo = t.replacing("/tcp", with: "").replacing("->", with: ":").replacing("→", with: ":").replacing(" ", with: "")
            // De um endereço IPv6, entre colchetes, só interessa o que vem depois.
            let depois = limpo.lastIndex(of: "]").map { String(limpo[limpo.index(after: $0)...]) } ?? limpo
            let partes = depois.split(separator: ":").map(String.init)
            // Sem os dois lados, o Docker sorteia a porta: não há o que abrir.
            guard partes.count >= 2, let n = Int(partes[partes.count - 2].split(separator: "-").first ?? ""), (1...65535).contains(n), !semPagina.contains(n), !r.contains(n) else { continue }
            r.append(n)
        }
        return r
    }
    public static func endereco(_ porta: Int) -> URL { URL(string: "http://localhost:\(porta)")! }
}
