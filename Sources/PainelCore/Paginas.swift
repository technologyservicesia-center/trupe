import Foundation

/// Reparte uma lista em páginas do tamanho da tela.
public enum Paginas {
    /// Cada grupo tem um título, que se repete quando ele continua na página seguinte. As medidas já contam o espaço entre os itens.
    /// Toda página leva ao menos uma linha, mesmo numa tela pequena demais.
    public static func repartir<T>(_ grupos: [[T]], altura: Double, linha: Double, titulo: Double) -> [[[T]]] {
        var paginas: [[[T]]] = [], atual: [[T]] = [], sobra = altura
        for g in grupos {
            var resto = g[...]
            while !resto.isEmpty {
                if !atual.isEmpty, sobra < titulo + linha { paginas.append(atual); atual = []; sobra = altura }
                let parte = resto.prefix(max(1, Int((sobra - titulo) / linha)))
                atual.append(Array(parte)); resto = resto.dropFirst(parte.count); sobra -= titulo + linha * Double(parte.count)
            }
        }
        if !atual.isEmpty { paginas.append(atual) }
        return paginas
    }

    /// Uma grade de cartões que ocupa a área até o fim, sem faixa vazia embaixo nem ao lado.
    public struct Grade: Equatable, Sendable {
        public let colunas: Int, linhas: Int
        /// Altura de cada cartão.
        public let alto: Double
        public var cabem: Int { colunas * linhas }
    }
    public static let espaco = 12.0
    /// O que o cartão tem além da imagem: a margem dos lados e, na altura, a margem e o nome.
    private static let moldura = (largura: 16.0, altura: 54.0)
    /// `itens` são os da lista, `fixos` os que se repetem em toda página e `proporcao` a largura dividida pela altura das peças.
    /// `menor` é a largura em que o rodapé do cartão ainda cabe.
    /// Toda divisão testada vai até o rodapé e, com uma página só, tem cartão na última linha. Entre elas, vale a de menor custo.
    public static func grade(largura: Double, altura: Double, itens: Int, proporcao: Double = 9 / 16, fixos: Int = 2, lado menor: Double = 80) -> Grade {
        guard largura.isFinite, altura.isFinite else { return Grade(colunas: 1, linhas: fixos + 1, alto: 180) }
        var melhor: (custo: Double, grade: Grade)?
        let todos = itens + fixos, maximo = max(1, Int((largura + espaco) / (menor + espaco)))
        for c in 1...maximo {
            let lado = (largura - espaco * Double(c - 1)) / Double(c)
            for l in 1...max(1, Int((altura + espaco) / (130 + espaco))) {
                let g = Grade(colunas: c, linhas: l, alto: (altura - espaco * Double(l - 1)) / Double(l)), uma = g.cabem >= todos
                guard lado >= menor, g.alto >= 130, uma ? (l - 1) * c < todos : g.cabem >= fixos + 2 else { continue }
                let por = g.cabem - fixos, paginas = uma ? 1 : (itens + por - 1) / por, vazios = Double(uma ? g.cabem - todos : paginas * por - itens) / Double(g.cabem)
                // Quanto da imagem aparece se ela encher o cartão.
                let forma = (lado - moldura.largura) / (g.alto - moldura.altura), visivel = min(forma / proporcao, proporcao / forma)
                var custo = (uma ? 1.5 : 0.5) * vazios + (uma ? 0 : 0.15 + 0.2 * log2(Double(paginas)))
                custo += (1 - visivel) + 4 * max(0, 0.65 - visivel) + max(0, 120 - lado) / 150 + min(0.3, max(0, lado - 170) / 340)
                if melhor.map({ custo < $0.custo }) ?? true { melhor = (custo, g) }
            }
        }
        if let melhor { return melhor.grade }
        // Numa tela muito baixa a grade rola: um modelo por página faria a pessoa clicar demais.
        let lado = max(menor, (largura - espaco * Double(maximo - 1)) / Double(maximo))
        return Grade(colunas: maximo, linhas: (fixos + 1 + maximo) / maximo, alto: (min(lado, 180) - moldura.largura) * 1.25 + moldura.altura)
    }
    /// Os itens de uma página, já dentro do limite.
    public static func pagina<T>(_ todos: [T], _ n: Int, de porPagina: Int) -> (itens: [T], pagina: Int, paginas: Int) {
        let por = max(1, porPagina), total = max(1, (todos.count + por - 1) / por), p = min(max(0, n), total - 1)
        return (Array(todos.dropFirst(p * por).prefix(por)), p, total)
    }
}
