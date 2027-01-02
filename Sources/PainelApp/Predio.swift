import Foundation

/// O prédio da Trupe em corte: cinco andares e o terraço. Aqui ficam as medidas e tudo o que não se mexe.
/// Cada sala é desenhada a partir do seu canto de cima, à esquerda; o chão dela fica na linha 31.
@MainActor enum Predio {
    nonisolated static let largura = 306, altura = 226
    nonisolated static let esq = 3, dir = 164, sala = 139
    nonisolated static let elevador = 153, escritorio = 3, terraco = 5
    /// Fora do prédio, por onde chega quem acabou de ser criado.
    nonisolated static let rua = -24
    /// Onde o policial guarda o cofre.
    nonisolated static let guarda = 103
    /// Linha do chão em que se pisa, contando de cima para baixo.
    nonisolated static func piso(_ andar: Int) -> Int { 221 - andar * 36 }

    nonisolated static let vagas: [Vaga] = {
        let mesas = (0..<10).map { (Atividade.mesa, escritorio, ($0 < 5 ? esq : dir) + 10 + $0 % 5 * 27, false) }
        let resto: [(Atividade, Int, Int, Bool)] = [
            (.sofa, 0, esq + 30, false), (.sofa, 0, esq + 45, false), (.lanche, 0, esq + 81, true),
            (.esteira, 0, dir + 18, false), (.peso, 0, dir + 54, false), (.boxe, 0, dir + 86, false), (.corda, 0, dir + 122, false),
            (.geladeira, 1, esq + 26, true), (.fogao, 1, esq + 47, false), (.almoco, 1, esq + 98, false), (.almoco, 1, esq + 120, true),
            (.cama, 1, dir + 13, false), (.cama, 1, dir + 36, false), (.cama, 1, dir + 59, false),
            (.pia, 1, dir + 85, false), (.vaso, 1, dir + 111, false), (.banho, 1, dir + 130, false),
            (.videogame, 2, esq + 45, true), (.videogame, 2, esq + 62, true), (.fliperama, 2, esq + 84, false), (.fliperama, 2, esq + 116, false),
            (.sinuca, 2, dir + 9, false), (.sinuca, 2, dir + 63, true), (.pingue, 2, dir + 81, false), (.pingue, 2, dir + 127, true),
            (.estante, 4, esq + 53, true), (.leitura, 4, esq + 75, false), (.leitura, 4, esq + 120, true),
            (.bateria, 4, dir + 22, false), (.guitarra, 4, dir + 54, false), (.microfone, 4, dir + 86, false), (.teclado, 4, dir + 119, false),
            (.telescopio, 5, esq + 24, true), (.cadeira, 5, esq + 60, false), (.cadeira, 5, esq + 88, false), (.churrasco, 5, dir + 20, false), (.horta, 5, dir + 60, false),
        ]
        return (mesas + resto).enumerated().map { Vaga(id: $0, tipo: $1.0, andar: $1.1, x: $1.2, espelho: $1.3) }
    }()

    /// `fundo` fica atrás das pessoas e `frente`, por cima de quem está sentado ou deitado.
    static let desenhos: (fundo: Quadro, frente: Quadro) = {
        let f = Quadro(largura, altura), v = Quadro(largura, altura)
        estrutura(f)
        comodo(f, v, esq, 0, sala, 0x323746, [36, 78, 122]) { recepcao(f) }
        comodo(f, v, dir, 0, sala, 0x2b3a4a, [20, 70, 118]) { academia(f) }
        comodo(f, v, esq, 1, sala, 0x27505a, [18, 47, 109]) { cozinha(f, v) }
        comodo(f, v, dir, 1, 72, 0x33275a, [36]) { quarto(f, v) }
        comodo(f, v, dir + 75, 1, 64, 0x336b85, [12, 50]) { banheiro(f, v) }
        comodo(f, v, esq, 2, sala, 0x2f1a55, [52]) { videogame(f) }
        comodo(f, v, dir, 2, sala, 0x20492f, [36, 104]) { jogos(f) }
        comodo(f, v, esq, 3, sala, 0x2c3660, [26, 78, 124]) { escritorioEsquerdo(f); mesas(f, v) }
        comodo(f, v, dir, 3, sala, 0x2c3660, [16, 66, 118]) { escritorioDireito(f); mesas(f, v) }
        comodo(f, v, esq, 4, sala, 0x5a3823, [22, 75, 120]) { biblioteca(f) }
        comodo(f, v, dir, 4, sala, 0x5a1f38, [22, 54, 86, 119]) { musica(f, v) }
        f.oy = piso(terraco) - 31
        coberta(f)
        f.oy = 0
        for andar in 0...terraco { elevador(f, andar) }
        return (f, v)
    }()

    // MARK: estrutura

    private static func estrutura(_ q: Quadro) {
        tijolos(q, 0, 41, 3, 185); tijolos(q, largura - 3, 41, 3, 185)
        for andar in 0...terraco {
            let y = piso(andar)
            q.r(0, y, largura, 5, 0x23242e); q.r(0, y, largura, 1, 0x4d5063); q.r(0, y + 4, largura, 1, 0x15151c)
        }
    }
    static func tijolos(_ q: Quadro, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ cor: Tinta = 0x5b3237) {
        for j in 0..<h { for i in 0..<w {
            let fiada = (y + j) / 3
            q[x + i, y + j] = (y + j) % 3 == 2 || (x + i + fiada % 2 * 3) % 6 == 5 ? brilho(cor, 0.62) : brilho(cor, acaso((x + i + fiada % 2 * 3) / 6, fiada) % 3 == 0 ? 0.88 : 1)
        } }
    }
    private static func comodo(_ f: Quadro, _ v: Quadro, _ x: Int, _ andar: Int, _ w: Int, _ parede: Tinta, _ lampadas: [Int], _ moveis: () -> Void) {
        for q in [f, v] { q.ox = x; q.oy = piso(andar) - 31 }
        for j in 0..<31 { for i in 0..<w {
            let luz = lampadas.reduce(0.578) { $0 + max(0, 0.86 - (Double(($1 - i) * ($1 - i)) + Double(j * j) * 1.2).squareRoot() / 30) }
            f[i, j] = brilho(parede, min(((luz * 7 + Quadro.trama(i, j)).rounded(.down) / 7), 1.35))
        } }
        f.r(0, 29, w, 2, brilho(parede, 0.42))
        for l in lampadas { f.r(l - 4, 0, 9, 1, 0x555866); f.r(l - 3, 1, 7, 1, 0xfff1c4) }
        moveis()
        for q in [f, v] { q.ox = 0; q.oy = 0 }
    }
    private static func placa(_ q: Quadro, _ s: String, _ x: Int, _ y: Int, _ cor: Tinta = 0xeceae3) {
        let acento = s.decomposedStringWithCanonicalMapping.unicodeScalars.contains { $0.value > 0x2FF }
        q.r(x - 2, y - (acento ? 4 : 1), Quadro.largura(s) + 4, acento ? 10 : 7, 0x14141b)
        q.letrinhas(s, x, y, cor)
    }
    /// Janela com a cidade acesa lá fora.
    private static func janela(_ q: Quadro, _ x: Int, _ y: Int, _ w: Int, _ h: Int, lua: Bool = false) {
        q.r(x - 1, y - 1, w + 2, h + 2, 0x6b7187)
        for j in 0..<h { q.r(x, y + j, w, 1, mistura(0x0a1030, 0x27346e, Double(j) / Double(h))) }
        for i in 0..<(w / 5 + 1) {
            let alto = 2 + acaso(x + i, y) % max(h - 4, 1), px = x + i * 5, larg = min(4, x + w - px)
            q.r(px, y + h - alto, larg, alto, 0x0c1024)
            for j in 0..<alto where larg > 2 && acaso(px, j) % 3 == 0 { q[px + 1 + acaso(j, px) % 2, y + h - alto + j] = 0xffd27a }
        }
        if lua { q.disco(x + w - 6, y + 4, 3, 0xf4f0d8); q.disco(x + w - 5, y + 3, 2, 0x131c47) }
        q.r(x + w / 2, y, 1, h, 0x6b7187)
        q.r(x - 2, y + h + 1, w + 4, 1, 0x8b91a6)
    }
    private static func vaso(_ q: Quadro, _ x: Int, _ y: Int, _ alto: Int = 8) {
        q.r(x, y - 4, 6, 4, 0xb5623d); q.r(x - 1, y - 5, 8, 1, 0xcf7a50)
        for i in 0..<5 { let h = alto - abs(2 - i) * 2; q.r(x + i, y - 5 - h, 1, h, i % 2 == 0 ? 0x3f9a55 : 0x57bd6c) }
        q.r(x - 2, y - 4 - alto / 2, 3, 1, 0x57bd6c); q.r(x + 5, y - 3 - alto / 2, 3, 1, 0x3f9a55)
    }
    private static func elevador(_ q: Quadro, _ andar: Int) {
        q.ox = elevador - 11; q.oy = piso(andar) - 31
        if andar == terraco {
            q.r(0, 9, 22, 22, 0x343849); q.r(-1, 7, 24, 3, 0x565c73); q.r(0, 28, 22, 3, 0x262936)
        } else {
            q.r(0, 0, 22, 31, 0x191a22); q.r(0, 0, 1, 31, 0x2e303d); q.r(21, 0, 1, 31, 0x2e303d)
            q.r(8, 3, 7, 7, 0x07070a)
        }
        q.r(1, 11, 20, 20, 0x565c70); q.r(3, 13, 16, 18, 0x101118)
        q.r(3, 13, 16, 2, 0xfff1c4); q.luz(3, 15, 16, 12, 0xfff1c4, 0.10)
        q[20, 21] = 0xe8794f
        q.ox = 0; q.oy = 0
    }

    // MARK: térreo

    private static func recepcao(_ q: Quadro) {
        // Porta de vidro da rua: abre um vão na parede de fora.
        q.r(-3, 9, 13, 22, 0x7b8194); q.r(-3, 11, 11, 20, 0x14233f); q.r(3, 11, 1, 20, 0x7b8194); q.r(1, 20, 1, 4, 0xe8c15a); q.r(5, 20, 1, 4, 0xe8c15a)
        for i in 0..<6 { q[-2 + i * 2, 13 + i] = 0x33507f }
        q.letras("TRUPE", 21, 4, 1, 0xe8794f)
        q.r(20, 13, 31, 1, 0x4a5064)
        // Sofá.
        q.r(18, 17, 40, 9, 0x23696b); q.r(19, 16, 38, 1, 0x2f8a8a); q.r(18, 25, 40, 4, 0x2f8a8a); q.r(18, 28, 40, 1, 0x1a4f51)
        q.r(16, 20, 4, 9, 0x37a09e); q.r(56, 20, 4, 9, 0x37a09e); q.r(37, 17, 1, 8, 0x1a4f51); q.r(17, 29, 2, 2, 0x14141b); q.r(57, 29, 2, 2, 0x14141b)
        // Máquina de lanches.
        q.r(62, 10, 12, 21, 0xb93545); q.r(62, 10, 12, 1, 0xe0566a); q.r(63, 12, 8, 12, 0x10131c)
        for j in 0..<4 { for i in 0..<4 { q.r(63 + i * 2, 13 + j * 3, 1, 2, [0xf2c14e, 0x58c26d, 0x5fc7e8, 0xf08a5d][(i + j) % 4]) } }
        q.r(72, 13, 1, 5, 0xf4f0e6); q.r(63, 26, 8, 3, 0x10131c)
        placa(q, "RECEPÇÃO", 68, 4)
        // Cofre: porta redonda com volante.
        q.r(109, 7, 27, 24, 0x3c4152); q.r(109, 7, 27, 1, 0x5a6077)
        q.disco(122, 19, 11, 0x9aa2b5); q.disco(122, 19, 9, 0x6d7589); q.disco(122, 19, 7, 0x858da2)
        q.r(117, 18, 11, 2, 0xd9dde6); q.r(121, 14, 3, 10, 0xd9dde6); q.disco(122, 19, 2, 0xf2c14e)
        for (x, y) in [(122, 9), (122, 28), (113, 18), (131, 18), (115, 12), (129, 12), (115, 25), (129, 25)] { q[x, y] = 0x2a2e3b }
        for i in 0..<9 { q.r(109 + i * 3, 29, 2, 2, i % 2 == 0 ? 0xf2c14e : 0x14141b) }
    }
    private static func academia(_ q: Quadro) {
        placa(q, "ACADEMIA", 4, 3)
        q.r(37, 6, 36, 18, 0x6b7892); for j in 0..<16 { q.r(38, 7 + j, 34, 1, mistura(0x58708f, 0x3a4c66, Double(j) / 16)) }
        for i in 0..<14 { q[44 + i, 21 - i] = 0x86a0c2; q[45 + i, 21 - i] = 0x86a0c2; q[52 + i, 21 - i] = 0x7590b2 }
        // Esteira.
        q.r(6, 28, 26, 2, 0x14151c); q.r(5, 29, 28, 1, 0x9098ab); q.r(7, 30, 3, 1, 0x4d5263); q.r(28, 30, 3, 1, 0x4d5263)
        q.r(31, 16, 2, 13, 0x9098ab); q.r(28, 15, 6, 3, 0x2c3040); q.r(29, 16, 3, 1, 0x58c26d); q.r(27, 20, 5, 1, 0x9098ab)
        // Pesos no chão e na estante.
        q.r(66, 25, 12, 1, 0x9098ab); q.r(66, 29, 12, 1, 0x9098ab); q.r(66, 25, 1, 6, 0x6d7589); q.r(77, 25, 1, 6, 0x6d7589)
        for (i, c) in [0xe0566a, 0xf2c14e, 0x5fc7e8].enumerated() { q.r(68 + i * 3, 23, 2, 2, Tinta(c)); q.r(68 + i * 3, 27, 2, 2, Tinta(c)) }
        // Suporte do saco de pancada.
        q.r(97, 0, 8, 2, 0x6d7589)
        q.r(107, 6, 27, 10, 0x14141b); q.letrinhas("FORÇA!", 109, 8, 0xf2c14e)
        q.r(110, 30, 26, 1, 0x3f6fd1)
    }

    // MARK: primeiro andar

    private static func cozinha(_ q: Quadro, _ v: Quadro) {
        // Azulejos.
        for j in 11..<29 { for i in 18..<80 where j % 4 == 2 || i % 6 == 0 { q.luz(i, j, 1, 1, 0x8fd0d8, 0.16) } }
        // Geladeira.
        q.r(3, 9, 14, 21, 0xd5dbe3); q.r(3, 9, 14, 1, 0xf6f8fa); q.r(3, 16, 14, 1, 0x8e97a6); q.r(16, 9, 1, 21, 0xa4adbb); q.r(4, 30, 12, 1, 0x3c4152)
        q.r(14, 12, 1, 3, 0x6d7589); q.r(14, 18, 1, 5, 0x6d7589); q.r(6, 19, 2, 2, 0xe0566a); q.r(9, 21, 2, 2, 0xf2c14e); q.r(6, 11, 4, 3, 0xf6e7a8)
        placa(q, "COZINHA", 22, 3)
        // Prateleira e coifa.
        q.r(24, 16, 28, 1, 0x9a6a45)
        for (i, c) in [0xe0566a, 0xf2c14e, 0x58c26d, 0xf08a5d, 0x5fc7e8].enumerated() { q.r(26 + i * 5, 12, 3, 4, Tinta(c)); q.r(26 + i * 5, 11, 3, 1, 0xf4f0e6) }
        q.r(60, 0, 7, 7, 0x8b93a6); q.r(56, 7, 15, 4, 0xaab2c3); q.r(55, 10, 17, 1, 0x6d7589)
        // Bancada com fogão.
        v.r(33, 25, 45, 2, 0xe4dccd); v.r(33, 27, 45, 4, 0x7a5034); v.r(33, 27, 45, 1, 0x50331f)
        for i in 0..<3 { v.r(36 + i * 7, 28, 5, 3, 0x8f6040); v[40 + i * 7, 29] = 0xf2c14e }
        v.r(57, 25, 14, 1, 0x2a2d38); v.r(57, 27, 14, 4, 0x343849); v.r(59, 29, 10, 1, 0x14151c); for i in 0..<4 { v[59 + i * 3, 27] = 0xe8794f }
        // Mesa de jantar.
        janela(q, 92, 4, 32, 9)
        v.r(85, 25, 49, 2, 0xf1ece1); for i in 0..<12 { v.r(85 + i * 4, 27, 2, 2, 0xc9414f); v.r(87 + i * 4, 27, 2, 2, 0xf1ece1) }
        v.r(85, 27, 1, 2, 0xc9414f); v.r(89, 29, 2, 2, 0x7a5034); v.r(128, 29, 2, 2, 0x7a5034)
        v.r(103, 24, 13, 1, 0xe9b45f); v.r(104, 23, 11, 1, 0xf6cf6b); v[106, 23] = 0xd2403f; v[110, 23] = 0xd2403f; v[113, 23] = 0xd2403f
        v.r(90, 23, 3, 2, 0x5fc7e8); v.r(127, 23, 3, 2, 0x58c26d)
    }
    private static func quarto(_ q: Quadro, _ v: Quadro) {
        placa(q, "QUARTO", 4, 3)
        janela(q, 36, 3, 24, 8, lua: true)
        for (i, c) in [0x3f6fd1, 0xc2475a, 0x3f9d68].enumerated() {
            let x = 3 + i * 23, manta = Tinta(c)
            q.r(x, 14, 20, 17, 0x7a4c2c); q.r(x, 14, 20, 1, 0xa06a42); q.r(x + 2, 16, 16, 9, 0x5b361e); q.r(x + 3, 18, 14, 7, 0xeae7f2); q.r(x + 3, 24, 14, 1, 0xc3bfd3)
            v.r(x, 24, 20, 7, manta); v.r(x, 24, 20, 2, brilho(manta, 1.4)); v.r(x, 30, 20, 1, brilho(manta, 0.55))
            for j in 0..<4 { v[x + 3 + j * 4, 28] = brilho(manta, 1.5) }
        }
    }
    private static func banheiro(_ q: Quadro, _ v: Quadro) {
        for j in 0..<29 { for i in 0..<64 where j % 5 == 4 || i % 5 == 4 { q.luz(i, j, 1, 1, 0xbfe6f2, 0.13) } }
        q.r(-3, 0, 3, 31, 0x23242e); q.r(-3, 0, 1, 31, 0x4d5063)
        placa(q, "BANHEIRO", 3, 3)
        // Pia com espelho.
        q.r(17, 10, 10, 9, 0xe6edf2); q.r(18, 11, 8, 7, 0x7fb3cc); for i in 0..<4 { q[20 + i, 16 - i] = 0xc8e6f2 }
        q.r(16, 22, 12, 3, 0xf3f6f8); q.r(17, 25, 10, 1, 0xc3ced6); q.r(20, 26, 4, 5, 0xdfe7ec); q.r(21, 20, 1, 2, 0x9aa2b5); q.r(21, 20, 3, 1, 0x9aa2b5)
        // Cabine.
        q.r(28, 10, 17, 21, 0xa9c3cf); q.r(30, 12, 13, 19, 0x1f4356)
        q.r(33, 17, 7, 5, 0xf3f6f8); q.r(32, 23, 9, 3, 0xffffff); q.r(34, 26, 5, 5, 0xd6e0e6); q[38, 18] = 0x9aa2b5
        // Banheira com chuveiro.
        q.r(61, 7, 1, 16, 0xc3ced6); q.r(54, 7, 8, 1, 0xc3ced6); q.r(52, 8, 5, 1, 0xe6edf2)
        v.r(46, 23, 18, 1, 0xffffff); v.r(47, 24, 16, 6, 0xe3ebf0); v.r(47, 28, 16, 2, 0xbccad3); v.r(48, 30, 2, 1, 0xf2c14e); v.r(60, 30, 2, 1, 0xf2c14e)
    }

    // MARK: segundo andar

    private static func videogame(_ q: Quadro) {
        for j in 0..<9 { q.luz(0, j, sala, 1, j < 1 ? 0xff5fb0 : 0xc04bff, j < 1 ? 0.75 : 0.30 - Double(j) * 0.032) }
        placa(q, "VIDEOGAME", 38, 4, 0xff7cc0)
        // TV e console.
        q.r(3, 8, 28, 17, 0x0b0b10); q.r(3, 8, 28, 1, 0x3a3d4b); q.r(13, 25, 8, 1, 0x3a3d4b)
        q.r(3, 26, 28, 5, 0x3a2a63); q.r(3, 26, 28, 1, 0x5a4490); q.r(7, 27, 9, 2, 0xe6e8ee); q[14, 27] = 0x58c26d; q.r(20, 28, 7, 1, 0x14141b)
        // Sofá.
        q.r(34, 17, 39, 9, 0x7a2f8f); q.r(35, 16, 37, 1, 0x9b45b3); q.r(34, 25, 39, 4, 0x9b45b3); q.r(34, 28, 39, 1, 0x571f68); q.r(53, 17, 1, 8, 0x571f68)
        q.r(33, 20, 3, 9, 0xb25bcb); q.r(71, 20, 3, 9, 0xb25bcb); q.r(34, 29, 2, 2, 0x14141b); q.r(71, 29, 2, 2, 0x14141b)
        // Invasor na parede e coração.
        for (j, l) in ["..#.....#..", "...#...#...", "..#######..", ".##.###.##.", "###########", "#.#######.#", "#.#.....#.#", "...##.##..."].enumerated() {
            for (i, c) in l.enumerated() where c == "#" { q[79 + i, 4 + j] = 0x63e08a }
        }
        for (j, l) in [".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."].enumerated() { for (i, c) in l.enumerated() where c == "#" { q[111 + i, 5 + j] = 0xff4f6d } }
        // Fliperamas.
        for (x, c) in [(93, 0xd8424f), (125, 0x3a78d8)] {
            let cor = Tinta(c)
            q.r(x, 8, 12, 23, cor); q.r(x, 8, 1, 23, brilho(cor, 1.35)); q.r(x + 11, 8, 1, 23, brilho(cor, 0.6)); q.r(x, 8, 12, 4, 0xf6cf6b); q.r(x + 2, 9, 8, 2, brilho(cor, 0.8))
            q.r(x + 1, 13, 10, 8, 0x08080c); q.r(x - 2, 22, 13, 2, 0x2a2d38); q.r(x - 1, 20, 1, 2, 0x14141b); q[x - 1, 19] = 0xff4f6d; q[x + 3, 22] = 0xf2c14e; q[x + 5, 22] = 0x58c26d; q[x + 7, 22] = 0x5fc7e8
            q.r(x + 3, 26, 6, 4, brilho(cor, 0.55)); q[x + 5, 27] = 0xf2c14e; q.r(x, 30, 12, 1, 0x14141b)
        }
    }
    private static func jogos(_ q: Quadro) {
        placa(q, "JOGOS", 4, 3)
        // Luminária e mesa de sinuca.
        q.r(35, 0, 1, 3, 0x9aa2b5); q.r(31, 3, 10, 1, 0x2f8f57); q.r(29, 4, 14, 1, 0x2f8f57); q.r(27, 5, 18, 2, 0x3bb06d); q.r(29, 7, 14, 1, 0xfff1c4)
        for j in 0..<12 { q.luz(28 - j / 2, 8 + j, 16 + j, 1, 0xfff1c4, 0.13) }
        q.r(17, 20, 39, 8, 0x7a4526); q.r(17, 20, 39, 1, 0xa5663a); q.r(19, 21, 35, 5, 0x2fa35f); q.r(19, 21, 35, 1, 0x258049)
        for x in [18, 36, 53] { q.r(x, 21, 2, 1, 0x0b0b10); q.r(x, 25, 2, 1, 0x0b0b10) }
        q.r(19, 28, 3, 3, 0x59301a); q.r(51, 28, 3, 3, 0x59301a)
        // Alvo de dardos, placar e troféus.
        q.disco(80, 9, 6, 0x14141b); q.disco(80, 9, 5, 0xf1ece1); q.disco(80, 9, 4, 0xc9414f); q.disco(80, 9, 2, 0xf1ece1); q.r(79, 8, 2, 2, 0xc9414f); q.r(82, 6, 3, 1, 0xf2c14e)
        q.r(91, 3, 18, 10, 0x7a4526); q.r(92, 4, 16, 8, 0x1c2b26); q.letrinhas("3", 94, 6, 0xf1ece1); q.letrinhas(":", 98, 6, 0xf1ece1); q.letrinhas("2", 102, 6, 0xf1ece1)
        q.r(114, 13, 21, 1, 0x9a6a45)
        for i in 0..<3 { let x = 116 + i * 7; q.r(x, 7, 5, 3, 0xf2c14e); q.r(x + 1, 10, 3, 1, 0xf2c14e); q.r(x + 2, 11, 1, 1, 0xb98a2e); q.r(x + 1, 12, 3, 1, 0xb98a2e); q[x - 1, 8] = 0xb98a2e; q[x + 5, 8] = 0xb98a2e }
        // Mesa de pingue-pongue.
        q.r(89, 23, 30, 2, 0x2f6fd0); q.r(89, 23, 30, 1, 0xf1f4f8); q.r(103, 19, 1, 4, 0xe6e8ee); q.r(102, 19, 3, 1, 0xe6e8ee); q.r(92, 25, 1, 6, 0x9aa2b5); q.r(115, 25, 1, 6, 0x9aa2b5); q.r(92, 28, 24, 1, 0x4d5263)
    }

    // MARK: escritório

    private static func escritorioEsquerdo(_ q: Quadro) {
        placa(q, "ESCRITÓRIO", 5, 6)
        janela(q, 52, 3, 34, 9); janela(q, 96, 3, 34, 9)
    }
    private static func escritorioDireito(_ q: Quadro) {
        // Quadro branco com um gráfico e lembretes.
        q.r(4, 2, 34, 11, 0x9aa2b5); q.r(5, 3, 32, 9, 0xeef0f2)
        for (i, h) in [2, 4, 3, 6, 7].enumerated() { q.r(8 + i * 3, 11 - h, 2, h, i == 4 ? 0xe8794f : 0x7f9cc9) }
        q.r(25, 4, 4, 3, 0xf6cf6b); q.r(31, 5, 4, 3, 0xff9db3); q.r(26, 8, 4, 3, 0x9fe0ae)
        q.r(47, 2, 25, 9, 0x0b0b10); q.r(47, 2, 25, 1, 0x4d5263)
        janela(q, 82, 3, 46, 9, lua: true)
    }
    private static func mesas(_ q: Quadro, _ v: Quadro) {
        for i in 0..<5 {
            let x = 2 + i * 27
            q.r(x + 2, 16, 12, 11, 0x20232f); q.r(x + 3, 15, 10, 1, 0x3a3f52); q.r(x + 2, 16, 1, 10, 0x3a3f52); q.r(x + 7, 27, 2, 3, 0x14151c); q.r(x + 4, 30, 8, 1, 0x14151c)
            v.r(x, 26, 26, 1, 0xc08a5c); v.r(x, 27, 26, 1, 0x8a5b39); v.r(x + 1, 28, 24, 3, 0x3b2a22); v.r(x + 1, 28, 1, 3, 0x6b452b); v.r(x + 24, 28, 1, 3, 0x6b452b)
            v.r(x + 4, 25, 8, 1, 0xc9ccd6)
            v.r(x + 15, 16, 11, 8, 0x4d5263); v.r(x + 16, 17, 9, 6, 0x0a0d14); v.r(x + 19, 24, 3, 1, 0x3a3f52); v.r(x + 17, 25, 7, 1, 0x4d5263)
            // Cada mesa tem um enfeite.
            switch i % 5 {
            case 0: v.r(x + 1, 24, 2, 2, 0xe8794f)
            case 1: v.r(x + 1, 24, 2, 2, 0xb5623d); v.r(x, 22, 4, 2, 0x57bd6c)
            case 2: v.r(x + 1, 23, 2, 3, 0xf2c14e)
            case 3: v.r(x, 24, 3, 2, 0x5fc7e8)
            default: v.r(x + 1, 25, 3, 1, 0xeef0f2); v.r(x, 24, 3, 1, 0xff9db3)
            }
        }
    }

    // MARK: quarto andar

    private static func biblioteca(_ q: Quadro) {
        q.r(2, 3, 42, 28, 0x3a2114); q.r(2, 3, 42, 1, 0x8a5b39)
        for j in 0..<4 {
            q.r(3, 5 + j * 6, 40, 5, 0x24130b); q.r(2, 10 + j * 6, 42, 1, 0x8a5b39)
            var x = 4, n = 0
            while x < 42 {
                let s = acaso(x, j * 7 + n), w = 1 + s % 2, h = 3 + s / 3 % 3
                if s % 9 != 0 { q.r(x, 10 + j * 6 - h, min(w, 42 - x), h, [0xc9414f, 0x3f6fd1, 0xf2c14e, 0x3f9d68, 0xe8794f, 0x8c5ed6, 0xe4dccd][s / 5 % 7]) }
                x += w + (s % 5 == 0 ? 1 : 0); n += 1
            }
        }
        placa(q, "BIBLIOTECA", 50, 3)
        for (x, c) in [(75, 0xa83c46), (120, 0x35669c)] {
            let cor = Tinta(c)
            q.r(x - 9, 14, 18, 13, brilho(cor, 0.8)); q.r(x - 8, 13, 16, 1, cor); q.r(x - 9, 25, 18, 4, cor); q.r(x - 11, 20, 3, 9, brilho(cor, 1.2)); q.r(x + 8, 20, 3, 9, brilho(cor, 1.2)); q.r(x - 9, 29, 2, 2, 0x14141b); q.r(x + 7, 29, 2, 2, 0x14141b)
        }
        // Lareira com um quadro em cima.
        tijolos(q, 88, 12, 20, 19, 0x8a4a3c); q.r(86, 10, 24, 2, 0xc08a5c); q.r(92, 18, 12, 13, 0x0c0808); q.r(91, 30, 14, 1, 0x5a5f70)
        q.r(92, 2, 12, 7, 0xc99a3e); q.r(93, 3, 10, 5, 0x27506b); q.r(93, 6, 10, 2, 0x3f9d68); q.r(99, 4, 2, 2, 0xf6cf6b)
        q.r(134, 12, 1, 19, 0x9aa2b5); q.r(131, 8, 7, 4, 0xf6cf6b); q.r(132, 30, 5, 1, 0x9aa2b5)
    }
    private static func musica(_ q: Quadro, _ v: Quadro) {
        // Espuma acústica e refletores.
        for j in 2..<13 { for i in 0..<sala where (i + (j / 3 % 2 == 0 ? j : -j) + 90) % 8 < 2 { q.luz(i, j, 1, 1, 0x000000, 0.22) } }
        for (x, c) in [(22, 0xff5f7a), (54, 0x5fc7e8), (86, 0xf6cf6b), (119, 0x9f7bff)] {
            for j in 0..<27 { q.luz(x - 2 - j / 3, 2 + j, 5 + j / 3 * 2, 1, Tinta(c), 0.22 - Double(j) * 0.005) }
        }
        placa(q, "MÚSICA", 91, 5)
        for x in [38, 70] { q.disco(x, 7, 4, 0xf2c14e); q.disco(x, 7, 3, 0xc9922e); q.disco(x, 7, 1, 0x14141b) }
        q.r(0, 29, sala, 2, 0x3a1524); for i in 0..<14 { q[i * 10 + 4, 29] = 0xf6cf6b }
        // Caixa de som.
        q.r(65, 16, 11, 15, 0x14141b); q.r(65, 16, 11, 1, 0x4d5263); q.disco(70, 24, 4, 0x343849); q.disco(70, 24, 2, 0x0b0b10); q.r(67, 18, 2, 1, 0xe8794f); q.r(70, 18, 2, 1, 0x58c26d)
        // Bateria.
        v.r(8, 17, 8, 1, 0xf2c14e); v.r(11, 18, 1, 13, 0x9aa2b5); v.r(30, 17, 8, 1, 0xf2c14e); v.r(34, 18, 1, 13, 0x9aa2b5)
        v.r(12, 24, 6, 4, 0xc9414f); v.r(12, 24, 6, 1, 0xf1ece1); v.r(27, 24, 6, 4, 0xc9414f); v.r(27, 24, 6, 1, 0xf1ece1)
        v.disco(22, 26, 5, 0xc9414f); v.disco(22, 26, 4, 0xf1ece1); v.r(21, 25, 2, 2, 0xe8794f)
        // Microfone e teclado.
        q.r(94, 18, 1, 12, 0x9aa2b5); q.r(91, 30, 7, 1, 0x9aa2b5); q.r(92, 16, 3, 2, 0x343849); q[92, 16] = 0xd9dde6
        v.r(105, 24, 28, 3, 0x14141b); v.r(106, 25, 26, 2, 0xf1f4f8); for i in 0..<13 { v[107 + i * 2, 25] = 0x14141b }
        v.r(109, 27, 1, 4, 0x9aa2b5); v.r(128, 27, 1, 4, 0x9aa2b5)
    }

    // MARK: terraço

    private static func coberta(_ q: Quadro) {
        // Grade e postes do varal de luzes.
        q.r(0, 21, largura, 1, 0x7b8194); q.r(0, 25, largura, 1, 0x4d5263); for i in 0...25 { q.r(i * 12 + 2, 21, 1, 10, 0x565c73) }
        q.r(1, 3, 1, 28, 0x6d7589); q.r(304, 3, 1, 28, 0x6d7589)
        // Letreiro.
        q.r(141, 3, 1, 5, 0x4d5263); q.r(164, 3, 1, 5, 0x4d5263); q.r(134, -9, 38, 12, 0x15151c); q.r(134, -9, 38, 1, 0xe8794f); q.r(134, 2, 38, 1, 0xe8794f); q.r(134, -9, 1, 12, 0xe8794f); q.r(171, -9, 1, 12, 0xe8794f)
        // Telescópio.
        for i in 0..<9 { q.r(8 + i, 14 + i / 2, 3, 2, i < 2 ? 0xd9dde6 : 0x9aa2b5) }
        q.r(13, 19, 2, 4, 0x6d7589); for i in 0..<8 { q[13 - i / 2, 23 + i] = 0x6d7589; q[14 + i / 2, 23 + i] = 0x6d7589; q[13, 23 + i] = 0x4d5263 }
        // Espreguiçadeiras e mesinha.
        for (x, c) in [(63, 0xc9414f), (91, 0x3a78d8)] {
            for i in 0..<18 { q.r(x - 9 + i, 15, 1, 13, i / 3 % 2 == 0 ? Tinta(c) : 0xf1ece1) }
            q.r(x - 10, 14, 20, 1, 0xc08a5c); q.r(x - 10, 14, 1, 17, 0xc08a5c); q.r(x + 9, 14, 1, 17, 0xc08a5c); q.r(x - 10, 27, 20, 2, 0xc08a5c)
        }
        q.r(74, 25, 7, 1, 0xd9dde6); q.r(77, 26, 1, 5, 0x9aa2b5); q.r(76, 21, 3, 4, 0xf08a5d); q[78, 20] = 0x57bd6c
        vaso(q, 112, 31, 13); vaso(q, 125, 31, 9)
        // Churrasqueira.
        let c = dir + 31
        q.r(c, 21, 15, 1, 0x9aa2b5); q.r(c, 22, 15, 4, 0x2a2d38); q.r(c + 1, 26, 13, 1, 0x14151c); q.r(c + 2, 27, 1, 4, 0x6d7589); q.r(c + 12, 27, 1, 4, 0x6d7589)
        // Horta: girassol, tomate, cacto e alface.
        for (i, x) in [dir + 72, dir + 96, dir + 118].enumerated() {
            q.r(x, 26, 20, 5, 0x8a5b39); q.r(x, 26, 20, 1, 0xc08a5c); q.r(x + 1, 25, 18, 1, 0x3b2417)
            for n in 0..<4 {
                let px = x + 2 + n * 5
                switch i {
                case 0: q.r(px + 1, 17, 1, 8, 0x3f9a55); q.r(px, 14, 3, 3, 0xf2c14e); q[px + 1, 15] = 0x7a4526; q[px, 20] = 0x57bd6c
                case 1: q.r(px + 1, 17, 1, 8, 0x3f9a55); q.r(px, 18, 3, 5, 0x57bd6c); q[px, 19] = 0xe0444f; q[px + 2, 21] = 0xe0444f
                default: q.r(px, 22, 4, 3, 0x7fd07f); q.r(px + 1, 21, 2, 1, 0xa6e6a0)
                }
            }
        }
    }
}
