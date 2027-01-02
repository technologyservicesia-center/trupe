import AppKit
import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

extension ModeloTestes {
    func comChaves(_ cofre: CofreTeste) throws -> ModeloPainel {
        let m = try modelo(cofre: cofre)
        for (p, t) in ["loja": "STRIPE_KEY=inventada-1\nDB_PASSWORD=inventada-2", "site": "API_TOKEN=inventada-3"] {
            let d = m.pastaProjetos.appending(path: p); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try Data(t.utf8).write(to: d.appending(path: ".env"))
        }
        return m
    }
    /// Os valores só podem existir no cofre: nem lista, nem nota, nem qualquer arquivo do app.
    @Test func importaDoProjetoParaOCofre() async throws {
        let cofre = CofreTeste(), m = try comChaves(cofre), b = await m.procurarChaves()
        #expect(b.novas.count == 3 && b.guardadas == 0 && m.acessos.isEmpty)
        let r = await m.importarChaves(b.novas.filter { $0.variavel != "DB_PASSWORD" })
        #expect(r.guardadas == 2 && r.erro == nil && cofre.ler("ACESSO_LOJA_STRIPE_KEY") == "inventada-1" && cofre.ler("ACESSO_LOJA_DB_PASSWORD") == nil)
        #expect(m.acessos.map(\.projeto) == ["loja", "site"] && m.armazem.acessos() == m.acessos)
        let nota = try String(contentsOf: m.notas.acessos, encoding: .utf8)
        #expect(nota.contains("ACESSO_SITE_API_TOKEN"))
        let arquivos = try FileManager.default.subpathsOfDirectory(atPath: raiz.path).filter { !$0.hasSuffix(".env") }
        #expect(arquivos.count > 3)
        for a in arquivos { if let t = try? String(contentsOf: raiz.appending(path: a), encoding: .utf8) { #expect(!t.contains("inventada")) } }
        let depois = await m.procurarChaves()
        #expect(depois.novas.map(\.variavel) == ["DB_PASSWORD"] && depois.guardadas == 2)
    }
    @Test func importarNaoTrocaOQueJaEstaNoCofre() async throws {
        let cofre = CofreTeste(), m = try comChaves(cofre)
        cofre.guardar("minha-outra", nome: "ACESSO_LOJA_STRIPE_KEY"); cofre.guardar("inventada-3", nome: "ACESSO_SITE_API_TOKEN")
        let r = await m.importarChaves(await m.procurarChaves().novas)
        // A diferente fica como está; a igual, de uma importação interrompida, volta para a lista.
        #expect(cofre.ler("ACESSO_LOJA_STRIPE_KEY") == "minha-outra" && r.guardadas == 2 && r.erro?.contains("STRIPE_KEY") == true)
        #expect(m.acessos.map(\.nome) == ["ACESSO_LOJA_DB_PASSWORD", "ACESSO_SITE_API_TOKEN"])
    }
    @Test func semConseguirGravarAListaNadaFicaNoCofre() async throws {
        let cofre = CofreTeste(), m = try comChaves(cofre), novas = await m.procurarChaves().novas
        let dados = m.armazem.raiz.path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dados)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dados) }
        let r = await m.importarChaves(novas)
        #expect(r.guardadas == 0 && r.erro != nil && m.acessos.isEmpty && novas.allSatisfy { cofre.ler($0.nome) == nil })
    }
    @Test func trocarASenhaMantemOProjeto() async throws {
        let m = try comChaves(CofreTeste()); _ = await m.importarChaves(await m.procurarChaves().novas)
        let a = m.acessos[0]
        #expect(await m.guardarAcesso(Acesso(nome: a.nome, descricao: "outra", projeto: a.projeto, origem: a.origem), valor: "nova-inventada") == nil)
        #expect(await m.procurarChaves().novas.isEmpty)
    }
}

extension ModeloTestes {
    /// O Claude pode ter lido o arquivo antes: ao liberar a chave, o que ficou no histórico também é escondido.
    @Test func liberarEscondeASenhaNoHistoricoAntigo() async throws {
        let m = try comChaves(CofreTeste()); _ = await m.importarChaves(await m.procurarChaves().novas)
        #expect(await m.guardarAcesso(Acesso(nome: "ACESSO_BANCO", descricao: "d"), valor: "postgres") == nil)
        let id = canal(m, "oi"); try await esperar { !m.estado(id).trabalhando }
        m.estado(id).itens.append(ItemConversa(.ferramenta, "o postgres leu inventada-1", detalhe: "X=inventada-1"))
        m.alterar(id) { $0.acessos = ["ACESSO_LOJA_STRIPE_KEY", "ACESSO_BANCO"] }
        m.enviar("segue", para: id); try await esperar { !m.estado(id).trabalhando && m.estado(id).itens.count > 4 }
        #expect(!m.estado(id).itens.contains { ($0.texto + ($0.detalhe ?? "")).contains("inventada-1") })
        #expect(m.estado(id).itens.contains { $0.texto == "o postgres leu •••" && $0.detalhe == "X=•••" })
    }
}

extension RolagemTestes {
    @Test func janelaDeImportarMostraSoOsNomes() async throws {
        let m = try modelo(canais: 1); m.logado = true; m.abertura = false
        for i in 0..<12 {
            let d = m.pastaProjetos.appending(path: "projeto-\(i)"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try Data("API_KEY=inventada-\(i)\nDB_PASSWORD=\(i == 0 ? "postgres" : "inventada-x\(i)")".utf8).write(to: d.appending(path: ".env"))
        }
        m.tela = .cerebro; m.verChaves = true
        let (w, h) = try await janela(Raiz().environment(m), 960, 640); defer { w.close() }
        // A lista aparece quando a procura acaba, e isso varia com o Mac.
        for _ in 0..<60 where !(rolagens(h).last.map { ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height } ?? false) { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(300))
        let s = try #require(rolagens(h).last)
        #expect((s.documentView?.frame.height ?? 0) > s.contentView.bounds.height && !barraAparece(s))
        try foto(h, "importar")
        _ = await m.importarChaves(await m.procurarChaves().novas); m.chavesImportadas = 24; m.verChaves = false
        #expect(m.acessos.count == 24)
        try await Task.sleep(for: .milliseconds(300))
        let (w2, h2) = try await janela(BalaoAcessos(escolhidos: .constant(["ACESSO_PROJETO_0_API_KEY"])).environment(m), 380, 420); defer { w2.close() }
        let b = try #require(rolagens(h2).first); #expect((b.documentView?.frame.height ?? 0) > 420)
        try foto(h2, "senhas"); try foto(h, "acessos")
    }
}
