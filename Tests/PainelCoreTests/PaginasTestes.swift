import Testing
@testable import PainelCore

struct PaginasTestes {
    @Test func cabeNaAlturaSemPerderNinguem() {
        // Título de 59 e linhas de 56: em 400 cabem um título e seis linhas.
        let g = [Array(0..<13), [], [100, 101], [200]], p = Paginas.repartir(g, altura: 400, linha: 56, titulo: 59)
        #expect(p.flatMap { $0 }.flatMap { $0 } == g.flatMap { $0 } && p.allSatisfy { !$0.isEmpty && $0.allSatisfy { !$0.isEmpty } })
        #expect(p.map { $0.map(\.count) } == [[6], [6], [1, 2], [1]])
        for pagina in p { #expect(pagina.reduce(0) { $0 + 59 + 56 * Double($1.count) } <= 400) }
    }
    /// Um título nunca fica sozinho no fim da página, e uma tela pequena demais ainda mostra uma linha por vez.
    @Test func semTituloSoltoNemPaginaVazia() {
        #expect(Paginas.repartir([[1, 2], [3]], altura: 59 + 56 * 2 + 60, linha: 56, titulo: 59) == [[[1, 2]], [[3]]])
        #expect(Paginas.repartir([[1, 2, 3]], altura: 10, linha: 56, titulo: 59) == [[[1]], [[2]], [[3]]])
        #expect(Paginas.repartir([[1]], altura: -5, linha: 56, titulo: 59) == [[[1]]])
        #expect(Paginas.repartir([[Int]](), altura: 400, linha: 56, titulo: 59).isEmpty && Paginas.repartir([[Int]()], altura: 400, linha: 56, titulo: 59).isEmpty)
    }

    /// A tela do pedido (1920 por 1080, 27 vídeos): todos numa página só, até o rodapé.
    @Test func gradeEncheATelaDoPedido() {
        let g = Paginas.grade(largura: 1172, altura: 762, itens: 27)
        #expect(g.colunas == 10 && g.linhas == 3 && Paginas.pagina(Array(0..<27), 0, de: g.cabem - 2).paginas == 1, "\(g)")
        // Carrossel é mais largo que vídeo: menos colunas, para não perder os lados.
        let c = Paginas.grade(largura: 1172, altura: 762, itens: 27, proporcao: 0.8); #expect(c.colunas == 8 && c.linhas == 4, "\(c)")
    }
    /// Em qualquer janela e quantidade: vai exatamente até o fim, sem linha vazia quando há uma página só, e a imagem não vira uma tira.
    @Test(arguments: [9.0 / 16, 0.8]) func gradeVaiAteOFim(_ proporcao: Double) {
        for l in stride(from: 300.0, through: 2200, by: 95) {
            for a in stride(from: 300.0, through: 1300, by: 85) {
                for n in Array(0...8) + [11, 14, 20, 27, 40, 90] {
                    let g = Paginas.grade(largura: l, altura: a, itens: n, proporcao: proporcao), alto = Double(g.linhas) * (g.alto + Paginas.espaco) - Paginas.espaco
                    let lado = (l - Paginas.espaco * Double(g.colunas - 1)) / Double(g.colunas), forma = (lado - 16) / (g.alto - 54)
                    #expect(abs(alto - a) < 0.01 && lado >= 80 && g.alto >= 130, "\(l) x \(a), \(n): \(g)")
                    #expect(g.cabem < n + 2 || (g.linhas - 1) * g.colunas < n + 2, "linha vazia em \(l) x \(a), \(n): \(g)")
                    #expect(min(forma / proporcao, proporcao / forma) > 0.4, "tira em \(l) x \(a), \(n): \(g)")
                }
            }
        }
    }
    /// Baixa demais para dois modelos além dos cartões fixos: a grade rola, com o cartão no tamanho normal.
    @Test(arguments: [(0.0, 0.0), (-20, -20), (180, 100), (304, 90), (.nan, 400), (400, .infinity)]) func gradeBaixaRola(_ l: Double, _ a: Double) {
        let g = Paginas.grade(largura: l, altura: a, itens: 9); #expect(g.cabem >= 3 && g.colunas >= 1 && g.alto >= 130, "\(g)")
    }
    @Test func paginaDentroDoLimite() {
        let t = Array(1...11)
        #expect((0..<3).flatMap { Paginas.pagina(t, $0, de: 4).itens } == t && Paginas.pagina(t, 0, de: 4).paginas == 3)
        // A lista encolheu, ou a tela é pequena demais para um item: ainda mostra algo.
        #expect(Paginas.pagina(t, 9, de: 4).pagina == 2 && Paginas.pagina(t, -1, de: 4).pagina == 0 && Paginas.pagina(t, 0, de: -1).itens == [1])
        #expect(Paginas.pagina([Int](), 3, de: 4) == ([], 0, 1))
    }
}
