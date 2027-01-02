import SwiftUI

/// Junta o céu, a cidade, o prédio e a viagem em uma imagem, e sabe quem está em cada ponto da tela.
@MainActor final class CenaMundo {
    let mundo = Mundo()
    var escolhido: String?
    /// A festa que enfeita o prédio, o céu e as pessoas.
    var festa: Festa?
    private var cenario = Quadro(1, 1), quadro = Quadro(1, 1)
    private var antes: Date?
    /// Canto de cima, à esquerda, do prédio dentro do quadro.
    private(set) var canto = (x: 0, y: 0)
    /// Pontos da tela por pixel do desenho.
    private(set) var ponto = 1.0

    /// O maior ponto que mostra o prédio inteiro, sempre alinhado aos pixels do monitor.
    static func ponto(_ tam: CGSize, topo: Double, densidade: Double) -> Double {
        let cabe = min(tam.width / Double(Predio.largura + 14), (tam.height - topo) / Double(Predio.altura + 6))
        return max((cabe * densidade).rounded(.down) / densidade, 1)
    }

    /// Avança o tempo e desenha. `viagem` é o segundo da animação de chegada, ou nil depois dela.
    func pintar(_ tam: CGSize, topo: Double, densidade: Double, fichas: [Ficha], agora: Date, viagem: Double?, semMovimento: Bool = false) -> CGImage? {
        ponto = Self.ponto(tam, topo: topo, densidade: densidade); Boneco.festa = festa
        mundo.atualizar(fichas)
        if semMovimento { mundo.assentar() } else if let antes { mundo.avancar(agora.timeIntervalSince(antes)) }
        antes = agora
        let l = max(Int((tam.width / ponto).rounded(.up)), 1), a = max(Int((tam.height / ponto).rounded(.up)), 1)
        if quadro.l != l || quadro.a != a {
            quadro = Quadro(l, a); cenario = Quadro(l, a)
            let sobra = a - Int((topo / ponto).rounded(.up)) - Predio.altura
            canto = ((l - Predio.largura) / 2, a - Predio.altura - min(max(sobra / 3, 4), 26))
            cidade(cenario)
        }
        if let v = viagem, v < Viagem.chegada { Viagem.espaco(quadro, v, festa); Viagem.nuvens(quadro, v); return quadro.imagem() }

        let alto = viagem.map(Viagem.altura) ?? 0
        if alto == 0 { quadro.copiar(cenario) } else { quadro.r(0, 0, l, a, 0x05050a); quadro.cobrir(cenario, 0, alto) }
        ceu(quadro, mundo.agora, alto)
        if let festa {
            let chao = canto.y + Predio.piso(0)
            Enfeites.ceu(quadro, festa, mundo.agora, chao: chao, topo: canto.y, alto: alto)
            Enfeites.ar(quadro, festa, mundo.agora)
            Enfeites.rua(quadro, festa, mundo.agora, esquerda: canto.x, direita: canto.x + Predio.largura, chao: chao + alto)
        }
        quadro.ox = canto.x; quadro.oy = canto.y + alto
        Predio.pintar(quadro, mundo, hora: agora.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "pt_BR"))), selecionado: viagem == nil ? escolhido : nil, festa: festa, dia: agora)
        if let viagem { Viagem.fachada(quadro, viagem) }
        quadro.ox = 0; quadro.oy = 0
        if let viagem { Viagem.nuvens(quadro, viagem) }
        return quadro.imagem()
    }

    // MARK: lá fora

    private func cidade(_ q: Quadro) {
        let chao = max(canto.y + Predio.piso(0), 1)
        for y in 0..<q.a { for x in 0..<q.l { q[x, y] = mistura(0x05050a, 0x1a2046, ((Double(y) / Double(chao) * 9 + Quadro.trama(x, y)).rounded(.down) / 9)) } }
        let lua = (x: q.l - max(q.l / 9, 24), y: max(chao - Predio.altura + 14, 14))
        if canto.x > 40 { q.disco(lua.x, lua.y, 9, 0xf4f0d8); q.disco(lua.x + 3, lua.y - 3, 2, 0xd9d3b4); q.disco(lua.x - 3, lua.y + 3, 2, 0xd9d3b4) }
        // Duas fileiras de prédios ao longe.
        for (camada, cor) in [(0, 0x10142c), (1, 0x171c3a)] as [(Int, Tinta)] {
            var x = -acaso(camada, 3) % 12, i = 0
            while x < q.l {
                let w = 12 + acaso(i, camada) % 16, h = (camada == 0 ? 60 : 26) + acaso(i, camada + 5) % (camada == 0 ? 70 : 44)
                q.r(x, chao - h, w, h, cor); if acaso(i, 8) % 3 == 0 { q.r(x + w / 2, chao - h - 6, 1, 6, cor) }
                for j in stride(from: 4, to: h - 2, by: 5) { for k in stride(from: 2, to: w - 2, by: 4) where acaso(x + k, j + camada) % 4 == 0 { q.r(x + k, chao - h + j, 2, 2, camada == 0 ? 0x5a5060 : 0xd9a85a) } }
                x += w + acaso(i, 6) % 4; i += 1
            }
        }
        // Calçada, rua, postes e árvores dos dois lados.
        q.r(0, chao, q.l, 5, 0x3a3c48); q.r(0, chao, q.l, 1, 0x5a5d6e); q.r(0, chao + 5, q.l, q.a, 0x15161c)
        for i in 0...(q.l / 14) { q.r(i * 14 + 3, chao + 14, 7, 1, 0x6a6448); q[i * 14, chao + 2] = 0x2a2c36 }
        for lado in [-1, 1] {
            for n in 0..<5 {
                let x = (lado < 0 ? canto.x : canto.x + Predio.largura) + lado * (22 + n * 34)
                if n % 2 == 0 {
                    q.r(x, chao - 34, 2, 34, 0x4d5263); q.r(x - 3, chao - 36, 8, 2, 0x6d7589); q.r(x - 2, chao - 34, 6, 1, 0xfff1c4)
                    for j in 0..<33 { q.luz(x - 1 - j / 4, chao - 33 + j, 4 + j / 4 * 2, 1, 0xfff1c4, 0.12) }
                } else {
                    q.r(x, chao - 12, 3, 12, 0x5b361e); q.disco(x + 1, chao - 18, 9, 0x1f5a38); q.disco(x - 1, chao - 20, 6, 0x2f7f4c)
                }
            }
        }
    }
    private func ceu(_ q: Quadro, _ t: Double, _ alto: Int) {
        let fim = canto.y + Predio.piso(Predio.terraco) - 40 + alto
        for i in 0..<(q.l / 5) {
            let x = acaso(i, 21) % q.l, y = acaso(i, 22) % max(canto.y + 90, 1) + alto / 3
            // Estrela só aparece no céu, nunca na frente de um prédio.
            guard y < fim || x < canto.x - 4 || x > canto.x + Predio.largura + 4, (q[x, y] & 0xFF) < 0x2c, (q[x, y] >> 16) & 0xFF < 0x12 || alto > 0 else { continue }
            q[x, y] = (Int(t * 2.5) + i) % 11 == 0 ? 0xffffff : 0x6a7196
        }
        // Estrela cadente de vez em quando.
        let u = t.truncatingRemainder(dividingBy: 11)
        if u < 0.7 { for k in 0..<9 { q[Int(Double(q.l) * 0.2 + u * 120) - k + Int(t / 11) % 5 * 40, Int(Double(max(canto.y - 20, 6)) + u * 30) - k / 3 + alto] = mistura(0xffffff, 0x1a2046, Double(k) / 9) } }
    }

    // MARK: pessoas na tela

    struct Etiqueta { let id: String, nome: String, x: Double, y: Double, cor: Color }

    /// Tamanho da letra dos nomes, que precisa caber na laje.
    var letra: Double { min(max(ponto * 3, 8), 13) }
    /// Nomes escritos na laje, sob os pés. Quem está trabalhando tem prioridade; ninguém escreve por cima de ninguém.
    func etiquetas(mouse: String?) -> [Etiqueta] {
        var postas: [(andar: Int, de: Double, ate: Double)] = [], r: [Etiqueta] = []
        func peso(_ m: Morador) -> Int { m.id == escolhido ? 0 : m.id == mouse ? 1 : m.ocupado ? 2 : m.parado ? 3 : 4 }
        for m in mundo.moradores.sorted(by: { (peso($0), $0.id) < (peso($1), $1.id) }) where mundo.aparece(m) {
            let andar = mundo.andarVisivel(m), x = (Double(canto.x) + m.x) * ponto, meia = Double(m.ficha.nome.count) * letra * 0.305 + 3
            guard !postas.contains(where: { $0.andar == andar && x - meia < $0.ate && x + meia > $0.de }) else { continue }
            postas.append((andar, x - meia, x + meia))
            let cor = m.ficha.situacao == .esperando ? Tema.amarelo : m.ocupado ? Tema.laranja : m.id == escolhido ? Tema.texto : Tema.texto.opacity(0.72)
            r.append(Etiqueta(id: m.id, nome: m.ficha.nome, x: x, y: (Double(canto.y + Predio.piso(andar)) + 2.7) * ponto, cor: cor))
        }
        return r
    }
    /// Quem está debaixo do ponto da tela. Entre dois juntos, vale o mais próximo.
    func quem(em p: CGPoint) -> String? {
        let x = p.x / ponto - Double(canto.x), y = p.y / ponto - Double(canto.y)
        return mundo.moradores.filter { m in
            let pe = Double(Predio.piso(mundo.andarVisivel(m)))
            return mundo.aparece(m) && abs(m.x - x) <= 9 && y > pe - 19 && y < pe + 5
        }.min { abs($0.x - x) < abs($1.x - x) }?.id
    }
    /// O policial leva ao Cérebro.
    func noPolicial(_ p: CGPoint) -> Bool {
        let x = p.x / ponto - Double(canto.x), y = p.y / ponto - Double(canto.y)
        return abs(Double(Predio.guarda) - x) <= 9 && y > Double(Predio.piso(0)) - 17 && y < Double(Predio.piso(0))
    }
}
