import AppKit
import SwiftUI
import Testing
@testable import PainelApp

@MainActor @Suite struct MundoTestes {
    /// Com PAINEL_CENAS=<pasta>, guarda a imagem ampliada para conferir.
    func guardar(_ q: Quadro, _ nome: String, escala: Int = 4) throws {
        guard let pasta = ProcessInfo.processInfo.environment["PAINEL_CENAS"] else { return }
        let grande = Quadro(q.l * escala, q.a * escala)
        for y in 0..<q.a { for x in 0..<q.l { let c = q[x, y]; grande.r(x * escala, y * escala, escala, escala, c == 0 ? 0x05050A : c) } }
        let png = try #require(grande.imagem().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        try png.write(to: URL(fileURLWithPath: pasta).appendingPathComponent("\(nome).png"))
    }
    static let nomes = ["arquiteto", "depurador", "implementador", "landing-page", "revisor", "revisor-compliance", "seguranca", "testador", "Claude"]
    func fichas(_ n: Int = 9, _ situacao: (Int) -> Ficha.Situacao = { _ in .folga }) -> [Ficha] {
        (0..<n).map { Ficha(id: "a\($0)", nome: Self.nomes[$0 % 9], fantasia: Fantasia.sorteaveis[$0 % Fantasia.sorteaveis.count], situacao: situacao($0)) }
    }
    func pintado(_ m: Mundo, selecionado: String? = nil) -> Quadro {
        let q = Quadro(Predio.largura, Predio.altura)
        Predio.pintar(q, m, hora: "14:32", selecionado: selecionado)
        return q
    }
    @Test func cenas() throws {
        try guardar(pintado(Mundo(semente: 1)), "vazio")
        // Casa cheia: todas as vagas de folga ocupadas de uma vez.
        let cheio = Mundo(semente: 3); cheio.atualizar(fichas(60))
        cheio.avancar(0.5); try guardar(pintado(cheio, selecionado: "a3"), "cheio")
        let dia = Mundo(semente: 5); dia.atualizar(fichas(9) { [.trabalhando, .folga, .esperando][$0 % 3] })
        for _ in 0..<6 { dia.avancar(0.5) }
        try guardar(pintado(dia, selecionado: "a1"), "dia")
    }
    // MARK: a vida no prédio

    /// Nunca duas pessoas no mesmo lugar, ninguém fora do prédio (a não ser na porta da rua) nem preso no elevador.
    func conferir(_ m: Mundo, _ nota: String) {
        let vagas = m.moradores.compactMap(\.vaga?.id)
        #expect(Set(vagas).count == vagas.count, "vaga repetida: \(nota)")
        for p in m.moradores {
            #expect((0...Predio.terraco).contains(p.andar) && p.x >= Double(Predio.rua) && p.x <= Double(Predio.largura), "\(p.id) fora: \(nota)")
            if case .elevador(let desde, let ate, _) = p.fase { #expect(ate - desde < 3 && m.agora <= ate + 0.1, "\(p.id) preso: \(nota)") }
        }
    }
    @Test(arguments: 1...12) func ninguemFicaPresoNemEmCimaDoOutro(_ semente: Int) {
        let m = Mundo(semente: UInt64(semente)), n = [1, 4, 9, 9, 9, 16, 24, 60][semente % 8]
        var dado = Sorteio(UInt64(semente) &* 77), lista = fichas(n), desde = [String: Double]()
        for passo in 0..<900 {
            if passo % 7 == 0 {
                // Trabalho começa, termina ou pede resposta em qualquer fase, até dentro do elevador.
                let i = Int.random(in: 0..<max(lista.count, 1), using: &dado)
                if lista.indices.contains(i) { lista[i].situacao = [.folga, .trabalhando, .esperando].randomElement(using: &dado)! }
                if passo % 70 == 0, lista.count > 1 { lista.remove(at: i % lista.count) }
                if passo % 98 == 0 { lista.append(Ficha(id: "novo\(passo)", nome: "novo", fantasia: .rei)) }
            }
            m.atualizar(lista); m.avancar(0.2)
            conferir(m, "semente \(semente), passo \(passo)")
            for f in lista {
                let p = m.moradores.first { $0.id == f.id }
                if p?.ocupado == true, p?.parado == false { desde[f.id] = desde[f.id] ?? m.agora } else { desde[f.id] = nil }
                #expect(m.agora - (desde[f.id] ?? m.agora) < 10, "\(f.id) não chega à mesa")
            }
        }
        // Quem saiu da lista vai embora; quem ficou continua no prédio.
        for _ in 0..<60 { m.avancar(0.5) }
        #expect(Set(m.moradores.map(\.id)) == Set(lista.map(\.id)))
    }
    @Test func trabalhoTiraDaFolgaEVoltaComFesta() {
        let m = Mundo(semente: 8); var lista = fichas()
        m.atualizar(lista)
        #expect(m.moradores.allSatisfy { $0.parado && $0.vaga != nil && $0.vaga?.tipo != .mesa })
        lista[2].situacao = .trabalhando; m.atualizar(lista)
        #expect(m.moradores[2].fazendo(m.agora) == "Correndo para a mesa")
        for _ in 0..<20 { m.avancar(0.5) }
        #expect(m.moradores[2].parado && m.moradores[2].vaga?.tipo == .mesa && m.moradores[2].fazendo(m.agora) == "Trabalhando")
        // Espera a resposta na mesma mesa.
        let mesa = m.moradores[2].vaga
        lista[2].situacao = .esperando; m.atualizar(lista); m.avancar(0.5)
        #expect(m.moradores[2].vaga == mesa && m.moradores[2].fazendo(m.agora) == "Esperando sua resposta")
        lista[2].situacao = .folga; m.atualizar(lista); m.avancar(0.5)
        #expect(m.moradores[2].vaga == mesa && m.moradores[2].fazendo(m.agora) == "Terminou o trabalho!")
        for _ in 0..<30 { m.avancar(0.5) }
        #expect(m.moradores[2].vaga?.tipo != .mesa)
    }
    @Test func casaCheiaTrabalhandoNaoRepeteLugar() {
        let m = Mundo(semente: 4); m.atualizar(fichas(30) { _ in .trabalhando })
        for _ in 0..<60 { m.avancar(0.5) }
        conferir(m, "30 trabalhando")
        #expect(m.moradores.filter { $0.vaga?.tipo == .mesa }.count == 10)
        let dePe = m.moradores.filter { $0.vaga == nil }.map(\.x)
        #expect(!dePe.isEmpty && Set(dePe).count == dePe.count)
        // Quem estava de pé senta quando uma mesa fica livre.
        var lista = fichas(30) { _ in .trabalhando }; for i in 0..<12 { lista[i].situacao = .folga }
        m.atualizar(lista); for _ in 0..<40 { m.avancar(0.5) }
        #expect(m.moradores.filter { $0.ocupado && $0.vaga?.tipo == .mesa }.count == 10)
        #expect(!m.moradores.contains { $0.ocupado && $0.vaga == nil })
    }
    @Test func mesmaSementeRepeteAHistoria() {
        func rodar() -> [String] {
            let m = Mundo(semente: 42); m.atualizar(fichas())
            for _ in 0..<200 { m.avancar(0.3) }
            return m.moradores.map { "\($0.id) \($0.andar) \($0.x) \($0.vaga?.id ?? -1)" }
        }
        #expect(rodar() == rodar())
    }
    @Test func pausaLongaContinuaDeOndeParou() {
        let m = Mundo(semente: 2); m.atualizar(fichas()); m.avancar(3600)
        #expect(m.agora <= 0.51)
        // Com "reduzir movimento", todos vão direto para o lugar.
        m.atualizar(fichas(9) { _ in .trabalhando }); m.assentar()
        #expect(m.moradores.allSatisfy { $0.parado && $0.vaga?.tipo == .mesa })
    }
    @Test func lugaresCabemNaPlanta() {
        for v in Predio.vagas { #expect(v.x >= Predio.esq + 8 && v.x <= Predio.largura - 10, "\(v)") }
        #expect(Set(Predio.vagas.map { "\($0.andar)-\($0.x)" }).count == Predio.vagas.count)
        // Toda atividade tem lugar, e quem está de folga sempre tem para onde ir.
        #expect(Set(Predio.vagas.map(\.tipo)) == Set(Atividade.allCases))
        #expect(Viagem.miniaturas.count == 32)
    }

    // MARK: desenho

    @Test func cliqueENomes() throws {
        let cena = CenaMundo(), tam = CGSize(width: 968, height: 800)
        #expect(cena.pintar(tam, topo: 88, densidade: 2, fichas: fichas(), agora: Date(), viagem: nil) != nil)
        #expect(cena.ponto == 3)
        for m in cena.mundo.moradores {
            let p = CGPoint(x: (Double(cena.canto.x) + m.x) * cena.ponto, y: Double(cena.canto.y + Predio.piso(m.andar) - 6) * cena.ponto)
            #expect(cena.quem(em: p) == m.id && p.y > 88)
        }
        #expect(cena.quem(em: CGPoint(x: 5, y: 95)) == nil)
        #expect(cena.noPolicial(CGPoint(x: Double(cena.canto.x + Predio.guarda) * 3, y: Double(cena.canto.y + Predio.piso(0) - 5) * 3)))
        // Com a casa cheia, nenhum nome escreve por cima do outro.
        _ = cena.pintar(tam, topo: 88, densidade: 2, fichas: fichas(40), agora: Date(), viagem: nil)
        let nomes = Dictionary(grouping: cena.etiquetas(mouse: nil), by: \.y)
        for linha in nomes.values {
            let l = linha.sorted { $0.x < $1.x }
            for (a, b) in zip(l, l.dropFirst()) { #expect(b.x - a.x >= Double(a.nome.count + b.nome.count) * cena.letra * 0.3) }
        }
    }
    @Test(arguments: [CGSize(width: 1, height: 1), CGSize(width: 688, height: 620), CGSize(width: 1160, height: 800), CGSize(width: 2300, height: 1300)])
    func desenhaEmQualquerJanela(_ tam: CGSize) {
        let cena = CenaMundo(), inicio = Date()
        for i in 0...14 {
            let v = Double(i) * 0.4
            #expect(cena.pintar(tam, topo: 88, densidade: 2, fichas: fichas(12), agora: inicio.addingTimeInterval(v), viagem: v) != nil)
        }
        #expect(cena.pintar(tam, topo: 88, densidade: 1, fichas: fichas(12), agora: inicio.addingTimeInterval(6), viagem: nil) != nil)
    }
    /// Folha com 12 momentos da viagem.
    @Test func viagem() throws {
        let cena = CenaMundo(), tam = CGSize(width: 968, height: 800), inicio = Date()
        var quadros: [CGImage] = []
        for i in 0..<12 {
            let v = 0.4 + Double(i) * (Viagem.duracao - 0.5) / 11
            quadros.append(try #require(cena.pintar(tam, topo: 88, densidade: 2, fichas: fichas(), agora: inicio.addingTimeInterval(v), viagem: v)))
        }
        guard let pasta = ProcessInfo.processInfo.environment["PAINEL_CENAS"] else { return }
        let folha = VStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { l in HStack(spacing: 4) { ForEach(0..<3, id: \.self) { c in Image(decorative: quadros[l * 3 + c], scale: 1).interpolation(.none).resizable().frame(width: 580, height: 480) } } }
        }.background(.gray)
        let png = try #require(ImageRenderer(content: folha).cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        try png.write(to: URL(fileURLWithPath: pasta).appendingPathComponent("viagem.png"))
    }
    /// Com "Reduzir movimento" o tempo não passa: quem termina vai direto para a folga.
    @Test func semMovimentoNinguemFicaComemorando() {
        let cena = CenaMundo(), tam = CGSize(width: 968, height: 800), inicio = Date()
        func f(_ s: Ficha.Situacao) -> [Ficha] { [Ficha(id: "a", nome: "a", fantasia: .rei, situacao: s)] }
        for (i, s) in [Ficha.Situacao.trabalhando, .folga, .folga].enumerated() {
            _ = cena.pintar(tam, topo: 88, densidade: 2, fichas: f(s), agora: inicio.addingTimeInterval(Double(i)), viagem: nil, semMovimento: true)
        }
        let p = cena.mundo.moradores[0]
        #expect(p.parado && p.vaga?.tipo != .mesa && p.fazendo(cena.mundo.agora) != "Terminou o trabalho!")
    }
    @Test func janelaMinusculaNaoQuebraODesenho() {
        for a in 0...40 { _ = CenaMundo().pintar(CGSize(width: 60, height: a), topo: 0, densidade: 1, fichas: [], agora: .now, viagem: nil) }
    }
}
