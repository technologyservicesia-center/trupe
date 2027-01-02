import AppKit
import SwiftUI
import Testing
@testable import PainelApp

/// Os enfeites das datas festivas: quando aparecem, se cabem e se a pessoa manda neles.
extension RolagemTestes {
    private func dia(_ a: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { Calendar.festas.date(from: DateComponents(year: a, month: m, day: d, hour: h))! }
    private func guardar(_ i: CGImage?, _ nome: String) throws {
        guard let i, let p = ProcessInfo.processInfo.environment["FOTOS"] else { return }
        try #require(NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])).write(to: URL(filePath: p).appending(path: "\(nome).png"))
    }

    @Test func pascoaCaiNoDiaCerto() {
        for (a, m, d) in [(2019, 4, 21), (2024, 3, 31), (2025, 4, 20), (2026, 4, 5), (2027, 3, 28), (2028, 4, 16), (2030, 4, 21), (2038, 4, 25), (2285, 3, 22)] { #expect(Festa.pascoa(a) == dia(a, m, d, 0), "\(a)") }
    }
    /// Os dias de 2027, com a véspera e o dia seguinte de cada época.
    @Test func cadaFestaNaSuaData() {
        for (m, d, f) in [(12, 26, .natal), (12, 27, .anoNovo), (12, 31, .anoNovo), (12, 1, .natal), (11, 30, nil), (1, 1, .anoNovo), (1, 2, .anoNovo), (1, 3, nil),
                          (1, 31, .carnaval), (2, 9, .carnaval), (2, 10, .carnaval), (2, 11, nil), (3, 8, .mulher), (3, 9, nil), (3, 21, .pascoa), (3, 28, .pascoa), (3, 29, nil),
                          (5, 2, nil), (5, 3, .maes), (5, 9, .maes), (5, 10, nil), (6, 12, .namorados), (6, 13, .junina), (6, 24, .junina), (6, 30, .junina), (7, 1, nil), (8, 1, nil), (8, 2, .pais), (8, 8, .pais), (8, 9, nil),
                          (9, 7, .independencia), (9, 8, nil), (10, 12, .criancas), (10, 13, nil), (10, 31, .halloween), (11, 1, nil)] as [(Int, Int, Festa?)] {
            #expect(Festa.de(dia(2027, m, d, 0)) == f && Festa.de(dia(2027, m, d, 23)) == f, "\(d)/\(m)")
        }
        // Todo ano tem todas, mesmo com o Dia da Mulher no meio do Carnaval, como em 2038.
        for a in 2026...2060 { var vistas = Set<Festa>(); for n in 0..<366 { if let f = Festa.de(Calendar.festas.date(byAdding: .day, value: n, to: dia(a, 1, 1))!) { vistas.insert(f) } }; #expect(vistas.count == Festa.allCases.count, "\(a)") }
        #expect(Festa.anoNovo.letreiro(dia(2026, 12, 29)) == "2027" && Festa.anoNovo.letreiro(dia(2027, 1, 1)) == "2027")
    }
    @Test func aPessoaEscolhe() {
        let natal = dia(2026, 12, 20), comum = dia(2026, 11, 10)
        #expect(Festa.vigente(Festa.pelaData, natal) == .natal && Festa.vigente(Festa.pelaData, comum) == nil && Festa.vigente(Festa.nunca, natal) == nil && Festa.vigente("junina", comum) == .junina)
        // Um valor estragado segue a data.
        #expect(Festa.vigente("?", natal) == .natal && Festa.nome("?") == "Pela data" && Festa.nome(Festa.nunca) == "Desligados" && Festa.nome("maes") == "Dia das Mães")
    }
    @Test func roupasELetreirosCabem() {
        for f in Festa.allCases {
            #expect((1...5).contains(f.chapeu.count) && f.chapeu.allSatisfy { $0.count == 16 }, "\(f)")
            let l = f.letreiro(dia(2026, 12, 29)); #expect(l.count <= 6 && l.allSatisfy { FontePixel.letras[$0] != nil }, "\(f)")
            for c in f.saudacao.uppercased().replacing("-", with: " ") { #expect(Quadro.letras[Character(String(c).decomposedStringWithCanonicalMapping.unicodeScalars.first.map(String.init)!)] != nil, "\(f): \(c)") }
        }
        // O chapéu da festa é só um empréstimo.
        defer { Boneco.festa = nil }; Boneco.festa = nil; let antes = Boneco.figura(.pirata, .parado).px, sineta = Boneco.figura(.despertador, .parado).px
        Boneco.festa = .natal; #expect(Boneco.figura(.pirata, .parado).px != antes && Boneco.figura(.despertador, .parado).px == sineta); Boneco.festa = nil; #expect(Boneco.figura(.pirata, .parado).px == antes)
    }
    private var gente: [Ficha] { (0..<9).map { Ficha(id: "a\($0)", nome: "a\($0)", fantasia: Fantasia.sorteaveis[$0], situacao: $0 % 3 == 0 ? .trabalhando : .folga) } }
    private func predio(_ f: Festa?, _ tam: CGSize) -> CGImage? {
        let c = CenaMundo(); c.festa = f; var i: CGImage?
        // As pessoas vão andando numa tela mínima; só os últimos quadros saem no tamanho pedido.
        for k in 0..<40 { i = c.pintar(k < 34 ? CGSize(width: 60, height: 9) : tam, topo: 88, densidade: 1, fichas: gente, agora: dia(2026, 12, 29).addingTimeInterval(Double(k) * 0.24), viagem: nil) }
        return i
    }
    /// Todas as festas no World, em qualquer tamanho. Uma metade de cada vez, para a bateria poder dividir.
    private func enfeitado(_ festas: ArraySlice<Festa>) throws {
        defer { Boneco.festa = nil }
        for (tam, nome) in [(CGSize(width: 980, height: 800), "medio"), (CGSize(width: 1640, height: 1000), "grande"), (CGSize(width: 700, height: 500), ""), (CGSize(width: 60, height: 9), "")] {
            let comum = predio(nil, tam)?.dataProvider?.data as Data?
            for f in festas {
                let i = try #require(predio(f, tam)); if !nome.isEmpty { #expect(i.dataProvider?.data as Data? != comum, "\(f)"); try guardar(i, "festa-\(f)-\(nome)") }
            }
        }
    }
    @Test func worldEnfeitadoPrimeiroSemestre() throws { try enfeitado(Festa.allCases.prefix(6)) }
    @Test func worldEnfeitadoSegundoSemestre() throws { try enfeitado(Festa.allCases.dropFirst(6)) }
    /// Enfeitar não pode deixar o World pesado: no máximo o dobro do tempo de um quadro comum. Só com MEDIR=1 e o Mac folgado, porque o tempo oscila.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MEDIR"] != nil)) func enfeiteNaoPesa() throws {
        defer { Boneco.festa = nil }
        func tempo(_ f: Festa?) -> Duration {
            let c = CenaMundo(), tam = CGSize(width: 1640, height: 1000), t = dia(2026, 12, 29); c.festa = f; _ = c.pintar(tam, topo: 88, densidade: 1, fichas: gente, agora: t, viagem: nil)
            return (1...4).map { k in ContinuousClock().measure { _ = c.pintar(tam, topo: 88, densidade: 1, fichas: gente, agora: t.addingTimeInterval(Double(k) * 0.9), viagem: nil) } }.min()!
        }
        let comum = tempo(nil); for f in Festa.allCases { let t = tempo(f); print("peso \(f): \(t / comum), \(t)"); #expect(t < comum * 2, "\(f): \(t / comum)") }
    }
    /// A viagem até o prédio, com a saudação. Nas cenas de entrada, o que cai some antes do fim.
    @Test func viagemEnfeitada() throws {
        defer { Boneco.festa = nil }
        for f in Festa.allCases {
            let c = CenaMundo(); c.festa = f
            for v in [0.0, 0.5, 1, 1.5, 2.25, 2.75, 3.25, 3.75, 4.25, 4.75, 5.5] { let i = c.pintar(CGSize(width: 980, height: 800), topo: 88, densidade: 1, fichas: gente, agora: dia(2026, 12, 29).addingTimeInterval(v), viagem: v); #expect(i != nil); if v == 1.5 { try guardar(i, "festa-\(f)-viagem") }; if v == 4.75 { try guardar(i, "festa-\(f)-chegada") } }
            let q = Quadro(300, 112); Enfeites.ar(q, f, 3, forca: 0); #expect((0..<112).allSatisfy { y in (0..<300).allSatisfy { q[$0, y] == 0 } })
        }
    }
    /// A tela de verdade: a saudação na linha do alto, o começo enfeitado, uma cena e a escolha nas Configurações.
    @Test func telasEnfeitadas() async throws {
        let m = try modelo(canais: 3); m.logado = true; m.abertura = false; let caixa = "festa-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: caixa)); d.set("natal", forKey: Festa.chave); defer { d.removePersistentDomain(forName: caixa); Boneco.festa = nil }
        try FileManager.default.createDirectory(at: m.pastaProjetos, withIntermediateDirectories: true); m.tela = .inicio
        let (w, h) = try await janela(Raiz().environment(m).defaultAppStorage(d), 1240, 800); defer { w.close() }; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
        try foto(h, "festa-inicio"); m.visitas += 1; m.tela = .faxina; try await Task.sleep(for: .milliseconds(1300)); try foto(h, "festa-cena"); m.tela = .inicio
        try await Task.sleep(for: .milliseconds(200)); try await clicar(w, 272 + 24 + 30, 15); #expect(m.tela == .mundo); try await Task.sleep(for: .milliseconds(200)); m.tela = .inicio
        m.configuracoes = true; try await Task.sleep(for: .milliseconds(300)); try foto(h, "festa-configuracoes")
        // A lista abre dentro da janelinha, e a escolha vale na hora e fica guardada.
        try await clicar(w, 780, 304); try await Task.sleep(for: .milliseconds(300)); try foto(h, "festa-lista")
        // Com a lista aberta, o Esc fecha só ela.
        #expect(m.listaAberta); try await teclar(w, "\u{1b}", 53); try await Task.sleep(for: .milliseconds(300)); #expect(!m.listaAberta && m.configuracoes); try await clicar(w, 780, 304); try await Task.sleep(for: .milliseconds(300)); try await clicar(w, 700, 383); try await Task.sleep(for: .milliseconds(300)); try foto(h, "festa-escolhida")
        #expect(d.string(forKey: Festa.chave) == Festa.nunca)
    }
}
