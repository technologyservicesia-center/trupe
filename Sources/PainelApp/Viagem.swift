import CoreGraphics
import Foundation

/// A viagem até o prédio: o planeta girando, o mergulho no Brasil, as nuvens e a fachada que se abre.
@MainActor enum Viagem {
    static let duracao = 5.6
    /// A partir daqui a cidade já está atrás das nuvens.
    static let chegada = 3.2
    private static let mergulho = 2.1, casa = (lon: -47.0, lat: -16.0)

    /// Mapa-múndi: "." mar, "v" verde, "f" floresta fria, "d" deserto, "g" gelo.
    private static let mapa: [[UInt8]] = """
        ................................................................................................
        ................................................................................................
        ........................gggggggggggggggggg......................................................
        ........................gg....ggggggggggggg...............................ggg...................
        .................ggg......gg.....ggggggggg..........................gggggggggggg.....g..........
        .....ffffffffffffggggfff...ggg....ggggggg............ffff......fffffffffffffffffffffffffffffffff
        ....ffffffffffffffffffffff..ggg...gggg....ff.......fffffffffffffffffffffffffffffffffffffffffffff
        ....ffffffffffffffffffff....fg.....gg.............fff.fffffffffffffffffffffffffffffffffffffffff.
        .....ff....ffffffffffff....ffff....................ff.ffffffffffffffffffffffffffffffff....ff....
        .............fffffffffffff.fffff..............ff..fffffffffffffffffffffffffffffffffff.....f.....
        ..............vvvvvvvvvvvvvvvvvvv.............vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv..........
        ...............vvvvvvvvvvvvvvvv................vvvvvvvvvvvvvvvvddddddddddddddvvvvvvvv...........
        ...............vvvvvvvvvvvvvvv................vvvvvvvvvv..vvv.vddddddddddddddvvvvvv..vv.........
        ...............vvvvvvvvvvvvv.................vvv....vvvvvvvvv.vddddddddddddddvvvvv...v..........
        ................vddddvvvvvvv..................vvvvv.....vvvvvvvvvvvvfffffffvvvvv...vvv..........
        .................ddddvvvvvv..................vvvvvvvv.vv.ddddddddddvfffffffvvvvv...v............
        ..................dddvv...v..................dddddddddddddddd.dddddvffffffvvvvvv................
        ...................dvv......................ddddddddddddddddddd...dvvvvvvvvvvvv.................
        ....................vvv....vv..............dddddddddddddddddddd....vvvv.vvvvv...................
        .....................vvvv..................ddddddddddddddddddd.....vvv...vvvv...................
        ........................vv..................vvvvvvvvvvvvvvddd.......vv....vvv...v...............
        ..........................v.vvvv............vvvvvvvvvvvvvvvvv.......v...........vv..............
        ...........................vvvvvvv...........vvvvvvvvvvvvvvvv...................................
        ...........................vvvvvvvv...............vvvvvvvvvv..............v..vvv................
        ...........................vvvvvvvvv...............vvvvvvvv................v.vvvv..vvv..........
        ..........................vvvvvvvvvvvv.............vvvvvvvv.................v.......vvv.........
        ...........................vvvvvvvvvvv.............vvvvvvvv...........................vv........
        ............................vvvvvvvvvv.............vvvvvvvv........................v............
        .............................vvvvvvvvv.............vvvvvvv..v....................vvvvvv.........
        .............................dvvvvvvv..............dddvvvv..v..................dddddddvv........
        .............................dvvvvvv................ddvvv...v.................vdddddddvvv.......
        .............................vvvvvv.................vvvvv.....................vdddddddvvv.......
        .............................vvvvv...................vvv......................vvvvdvvvvvv.......
        ............................vvvvv...................................................vvvv......v.
        ............................vdvv..............................................................v.
        ............................vdd..............................................................vv.
        ............................vd..................................................................
        ............................vv..................................................................
        ................................................................................................
        ................................................................................................
        ................................................................................................
        ...............................gg......................................gggggggggggggg...........
        .............................ggg................gggggggggggggggggggggggggggggggggggggggggg......
        ..................gggggggggggggg............gggggggggggggggggggggggggggggggggggggggggggggggggg..
        ..ggggggggggggggggggggggggggggggggggggg..ggggggggggggggggggggggggggggggggggggggggggggggggggggggg
        gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg
        gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg
        gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg
        """.split(separator: "\n").map { Array($0.utf8) }

    // MARK: espaço

    static func espaco(_ q: Quadro, _ t: Double, _ festa: Festa? = nil) {
        q.r(0, 0, q.l, q.a, 0x05050a)
        for i in 0..<(q.l * q.a / 420) {
            let x = (acaso(i, 1) % q.l + q.l - Int(t * (2 + Double(i % 3) * 2)) % q.l) % q.l, y = acaso(i, 2) % q.a
            q[x, y] = [0x8f97b8, 0x4a5070, 0xd8dcf0][i % 3]
            if (Int(t * 5) + i) % 17 == 0 { q[x + 1, y] = 0x4a5070; q[x - 1, y] = 0x4a5070; q[x, y + 1] = 0x4a5070; q[x, y - 1] = 0x4a5070; q[x, y] = 0xffffff }
        }
        let menor = Double(min(q.l, q.a)), base = menor * 0.31, z = suave(leva(t, mergulho, chegada, 0, 1))
        let raio = base * pow(9, z), cx = Double(q.l) / 2, cy = Double(q.a) * (0.56 - 0.06 * z)
        let giro = 1 - pow(1 - min(t / mergulho, 1), 3), lon = casa.lon - 250 * (1 - giro)
        let volta = t * 2.1 - 0.6, ax = Int(cx + cos(volta) * base * 1.55), ay = Int(cy + sin(volta) * base * 0.5)
        if sin(volta) < 0, z == 0 { q.boneco(.astronauta, .bracosAltos, ax, ay) }
        globo(q, cx, cy, raio, lon: lon, nuvens: t * 9)
        if sin(volta) >= 0, z < 0.15 { q.boneco(.astronauta, .bracosAltos, ax, ay) }
        if t > 1.5, z < 0.5 { alfinete(q, Int(cx), Int(cy), t) }
        if let festa { Enfeites.ar(q, festa, t, forca: 0.7 * (1 - z)) }
        titulo(q, t, festa)
    }

    private static func globo(_ q: Quadro, _ cx: Double, _ cy: Double, _ raio: Double, lon: Double, nuvens: Double?) {
        let lat = casa.lat * .pi / 180, sl = sin(lat), cl = cos(lat), lon = lon * .pi / 180, ar = raio + max(2, raio * 0.045)
        for y in max(0, Int(cy - ar))..<min(q.a, Int(cy + ar) + 1) {
            for x in max(0, Int(cx - ar))..<min(q.l, Int(cx + ar) + 1) {
                let nx = (Double(x) + 0.5 - cx) / raio, ny = (Double(y) + 0.5 - cy) / raio, d = nx * nx + ny * ny
                let trama = Quadro.trama(x, y)
                guard d < 1 else {
                    // Atmosfera: um anel azul, mais forte do lado do sol.
                    if d < (ar / raio) * (ar / raio), trama < 0.75 - nx * 0.5 - ny * 0.4 - (d.squareRoot() - 1) * 14 { q[x, y] = 0x3f74d8 }
                    continue
                }
                let nz = (1 - d).squareRoot(), y2 = ny * cl - nz * sl, z2 = ny * sl + nz * cl
                let u = (lon + atan2(nx, z2)) / (2 * .pi) + 0.5, v = 0.5 + asin(max(-1, min(1, y2))) / .pi
                let i = Int(((u - u.rounded(.down)) * 96)) % 96, j = min(Int(v * 48), 47)
                let sol = nx * -0.52 + ny * -0.46 + nz * 0.72, claro = ((sol * 1.15 + 0.22) * 5 + trama).rounded(.down) / 5
                let terreno = mapa[j][i]
                var cor: Tinta = switch terreno {
                case 0x76: 0x4fae4e
                case 0x66: 0x2f7f55
                case 0x64: 0xd9ad62
                case 0x67: 0xeaf3f8
                default: 0x1d57b0
                }
                if terreno != 0x2E, acaso(i, j) % 4 == 0 { cor = brilho(cor, 0.9) }
                if let nuvens {
                    let s = u + nuvens / 360
                    if ruido((s - s.rounded(.down)) * 14, v * 11, volta: 14) + trama * 0.10 > 0.76 { cor = 0xf2f6fa }
                }
                // Do lado da noite, só as cidades acesas.
                if claro < 0.25 { cor = terreno != 0x2E && terreno != 0x67 && acaso(i, j) % 3 == 0 && acaso(x / 2, y / 2) % 3 == 0 ? 0xffc46b : brilho(cor, 0.16) } else { cor = brilho(cor, min(claro, 1.15)) }
                q[x, y] = cor
            }
        }
    }
    /// Marca de onde fica o prédio, com ondas em volta.
    private static func alfinete(_ q: Quadro, _ x: Int, _ y: Int, _ t: Double) {
        let onda = Int((t * 14).truncatingRemainder(dividingBy: 12)) + 2
        for g in stride(from: 0.0, to: 2 * .pi, by: 0.25) { q[x + Int((cos(g) * Double(onda)).rounded()), y + Int((sin(g) * Double(onda) * 0.6).rounded())] = 0xffc9a8 }
        let topo = y - 13 - Int((1 - min((t - 1.5) / 0.25, 1)) * 30)
        q.disco(x, topo, 5, 0x14141b); q.disco(x, topo, 4, 0xe8794f); q.disco(x, topo, 2, 0xf4f0e6)
        q.r(x - 2, topo + 4, 4, 2, 0xe8794f); q.r(x - 1, topo + 6, 2, 5, 0xe8794f)
    }
    private static func titulo(_ q: Quadro, _ t: Double, _ festa: Festa?) {
        let e = max(2, q.l / 90), larg = 29 * e, y = Int(Double(q.a) * 0.09)
        for (i, c) in "WORLD".enumerated() {
            let cai = min(max((t - 0.15 - Double(i) * 0.09) / 0.35, 0), 1), sai = leva(t, mergulho, mergulho + 0.35, 0, 1)
            guard cai > 0, sai < 1 else { continue }
            let quica = cai < 0.7 ? (cai / 0.7) * (cai / 0.7) : 1 - 0.12 * (1 - pow((cai - 0.85) / 0.15, 2))
            let x = (q.l - larg) / 2 + i * 6 * e, py = y - Int((1 - quica) * 60) - Int(sai * Double(y + 9 * e))
            q.letras(String(c), x + e, py + e, e, 0x5b2414); q.letras(String(c), x, py, e, 0xe8794f)
        }
        // A saudação aparece embaixo do planeta e some no mergulho.
        guard let festa, t > 0.75, t < mergulho else { return }
        let s = festa.saudacao.uppercased().replacing("-", with: " "), escala = Quadro.largura(s) * 2 + 20 < q.l ? 2 : 1, w = Quadro.largura(s) * escala, x = (q.l - w) / 2, base = q.a - max(q.a / 14, 10) - 5 * escala
        q.letrinhas(s, x + escala, base + escala, 0x5b2414, escala); q.letrinhas(s, x, base, 0xffe2a4, escala)
    }

    /// O planetinha do menu, dando uma volta em 32 quadros.
    static let miniaturas: [CGImage] = (0..<32).compactMap { i in
        let q = Quadro(16, 16)
        globo(q, 8, 8, 7.4, lon: casa.lon - 20 + Double(i) * 11.25, nuvens: nil)
        return q.imagem()
    }

    // MARK: nuvens

    static func nuvens(_ q: Quadro, _ t: Double) {
        let cobre = leva(t, 2.65, 3.15, 0, 1) * leva(t, 3.35, 4.2, 1, 0)
        guard cobre > 0 else { return }
        let desce = t * 150
        for y in 0..<q.a { for x in 0..<q.l {
            let n = ruido(Double(x) / 34, (Double(y) + desce) / 20) * 0.65 + ruido(Double(x) / 13 + 7, (Double(y) + desce * 1.25) / 9) * 0.35
            let borda = n - (1 - cobre * 1.12), trama = Quadro.trama(x, y)
            guard borda + trama * 0.07 > 0.05 else { continue }
            q[x, y] = borda + trama * 0.12 > 0.42 ? 0xf4f6fb : borda + trama * 0.12 > 0.2 ? 0xd3dbec : 0x9fadcd
        } }
    }
    /// Ruído suave de 0 a 1; com `volta`, emenda depois desse tanto de casas.
    private static func ruido(_ x: Double, _ y: Double, volta: Int = 0) -> Double {
        let xi = x.rounded(.down), yi = y.rounded(.down), fx = x - xi, fy = y - yi
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy), i = Int(xi), j = Int(yi)
        func ponto(_ i: Int, _ j: Int) -> Double { Double(acaso(volta > 0 ? i % volta : i, j)) / 32767 }
        let a = ponto(i, j), b = ponto(i + 1, j), c = ponto(i, j + 1), d = ponto(i + 1, j + 1)
        return a + (b - a) * sx + (c - a + (a - b - c + d) * sx) * sy
    }

    // MARK: chegada

    /// Quanto a câmera ainda está acima do prédio, em pixels.
    static func altura(_ t: Double) -> Int { Int((pow(1 - leva(t, chegada, 4.5, 0, 1), 3) * 90).rounded()) }

    /// Cada andar abre como uma persiana, de baixo para cima. A origem do quadro é o canto do prédio.
    static func fachada(_ q: Quadro, _ t: Double) {
        let parede = parede(Boneco.festa)
        for andar in 0..<Predio.terraco {
            let sobe = Int(suave(leva(t, 4.45 + Double(andar) * 0.13, 4.95 + Double(andar) * 0.13, 0, 1)) * 31), y = Predio.piso(andar) - 31
            q.cobrir(parede, 0, 0, linhas: (y + sobe)..<(y + 31), subir: sobe)
        }
    }
    private static func suave(_ u: Double) -> Double { u * u * (3 - 2 * u) }

    private static var paredes: [Festa?: Quadro] = [:]
    private static func parede(_ festa: Festa?) -> Quadro {
        if let q = paredes[festa] { return q }
        let q = Quadro(Predio.largura, Predio.altura)
        for andar in 0..<Predio.terraco {
            let y = Predio.piso(andar) - 31
            Predio.tijolos(q, 3, y, Predio.largura - 6, 31, 0x6a3a40)
            for i in 0..<11 where andar > 0 || abs(i - 5) > 1 {
                let x = 11 + i * 27, sorte = acaso(i, andar * 3 + 1) % 5, acesa = sorte > 1
                q.r(x - 2, y + 5, 18, 21, 0xc9b59a); q.r(x - 1, y + 6, 16, 18, acesa ? 0xffcf7a : 0x1b2442)
                if acesa { q.r(x - 1, y + 6, 16, 4, 0xffe2a4) } else { for k in 0..<5 { q[x + 2 + k, y + 14 - k] = 0x3a4a7c } }
                if sorte == 4 { q.boneco(Fantasia.sorteaveis[(i + andar * 4) % Fantasia.sorteaveis.count], .bracosAltos, x + 7, y + 26) }
                q.r(x + 6, y + 6, 1, 18, 0x8a7a66); q.r(x - 1, y + 14, 16, 1, 0x8a7a66); q.r(x - 3, y + 24, 20, 2, 0xe4d3b8)
            }
        }
        // Entrada com toldo e letreiro.
        let y = Predio.piso(0) - 31
        q.r(118, y, 70, 31, 0x2b2f3d); q.r(121, y + 13, 64, 18, 0x14233f); q.r(152, y + 13, 2, 18, 0x9aa2b5); q.r(149, y + 21, 2, 4, 0xf2c14e); q.r(155, y + 21, 2, 4, 0xf2c14e)
        for i in 0..<12 { q.r(116 + i * 6, y + 9, 6, 6, i % 2 == 0 ? 0xe8794f : 0xf4f0e6); q.r(117 + i * 6, y + 15, 4, 1, i % 2 == 0 ? 0xe8794f : 0xf4f0e6) }
        q.letras("TRUPE", 139, y + 1, 1, 0xffb08a)
        paredes[festa] = q; return q
    }
}
