import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// Criar, renomear, duplicar e mandar para a Lixeira pela árvore da sala Código. A Lixeira é de mentira: uma pasta do teste.
extension RolagemTestes {
    private func linha(_ e: EspacoProjeto, _ nome: String) throws -> (item: ItemArvore, y: Double) {
        let n = try #require(e.linhas.firstIndex { if case .item(let i, _) = $0.tipo { i.nome == nome } else { false } })
        guard case .item(let i, _) = e.linhas[n].tipo else { throw CancellationError() }
        return (i, 216 + 24 * Double(n))
    }
    private func naArvore(_ e: EspacoProjeto) -> [String] { e.linhas.compactMap { if case .item(let i, _) = $0.tipo { i.nome } else { nil } } }
    private func escrever(_ w: NSWindow, _ t: String) async throws { let c = try await cursor(w); c.selectAll(nil); c.insertText(t, replacementRange: c.selectedRange()); try await pausarLoja(150) }
    private func comLixeira(_ m: ModeloPainel) throws -> URL {
        let l = m.casa.appending(path: "lixeira"); try FileManager.default.createDirectory(at: l, withIntermediateDirectories: true)
        m.codigo.lixeira = { try FileManager.default.moveItem(at: $0, to: l.appending(path: $0.lastPathComponent)) }; return l
    }

    /// Com cliques e teclas de verdade: o botão de criar, o botão direito e a pergunta da Lixeira.
    @Test func arvoreCriaEApaga() async throws {
        let (m, e, w, h) = try await abrirLoja(git: false); defer { w.close() }; let lixo = try comLixeira(m), f = FileManager.default
        // Um arquivo novo na raiz abre na hora, com o cursor nele.
        try await clicar(w, 470, 187); #expect(m.codigo.nomeando == .pasta(em: e.pasta)); m.codigo.nomeando = nil; try await pausarLoja()
        try await clicar(w, 436, 187); #expect(m.codigo.nomeando == .arquivo(em: e.pasta)); try foto(h, "arvore-novo")
        try await escrever(w, "README.md"); try await teclar(w, "\r", 36); try await pausarLoja(); #expect(m.codigo.nomeando != nil); try foto(h, "arvore-existe")
        try await escrever(w, "notas.txt"); try await teclar(w, "\r", 36); try await esperarLoja("o arquivo novo") { e.documento?.nome == "notas.txt" && m.codigo.nomeando == nil }
        #expect(naArvore(e).contains("notas.txt")); #expect(try Data(contentsOf: e.pasta.appending(path: "notas.txt")).isEmpty)
        // Botão direito numa pasta: as opções dela.
        // A lista acabou de crescer: o clique espera ela se acomodar.
        try await pausarLoja(600); var l = try linha(e, "src"); try await clicar(w, 330, l.y, direito: true); try await esperarLoja("o menu da pasta") { m.codigo.menuArvore != nil }; #expect(m.codigo.menuArvore?.item.nome == "src" && m.menuAberto); try await pausarLoja(); try foto(h, "arvore-menu-pasta"); try await teclar(w, "\u{1b}", 53); #expect(m.codigo.menuArvore == nil)
        l = try linha(e, "notas.txt"); try await clicar(w, 330, l.y, direito: true); try await pausarLoja(); try foto(h, "arvore-menu-arquivo"); m.codigo.menuArvore = nil
        // A pergunta diz para onde vai, e o Enter não confirma.
        m.perguntarLixeira(l.item, em: e); try await pausarLoja(); try foto(h, "arvore-lixeira"); #expect(m.pergunta?.destinos.map(\.o) == ["notas.txt"]); try await teclar(w, "\r", 36); #expect(m.pergunta != nil)
        let p = try #require(m.pergunta); m.fecharPergunta(); p.fazer(); try await esperarLoja("a Lixeira") { e.documentos.isEmpty && !naArvore(e).contains("notas.txt") }
        #expect(f.fileExists(atPath: lixo.appending(path: "notas.txt").path)); await fecharLoja(m, w)
    }
    /// O texto que ainda não foi salvo sobrevive a qualquer mudança de nome, e a aba segue o arquivo.
    @Test func abaSegueOArquivo() async throws {
        let (m, e, w, _) = try await abrirLoja(git: false); defer { w.close() }; let lixo = try comLixeira(m)
        e.alternar(try linha(e, "src").item); try await esperarLoja("a pasta aberta") { naArvore(e).contains("total.ts") }
        #expect(await e.abrir(e.pasta.appending(path: "src/total.ts"))); let d = try #require(e.documento), c = try #require(d.caixa)
        c.campo.insertText("// meu\n", replacementRange: NSRange(location: 0, length: 0)); #expect(d.sujo)
        #expect(await m.nomear(.renomear(try linha(e, "src").item), "fonte", em: e) == nil)
        #expect(d.arquivo.path == e.pasta.appending(path: "fonte/total.ts").path && d.lugar == "fonte/total.ts" && d.sujo && d.caixa === c && e.documento === d && naArvore(e).contains("total.ts"))
        // Só as maiúsculas, e depois outra linguagem: o texto continua, com as cores novas.
        #expect(await m.nomear(.renomear(try linha(e, "total.ts").item), "Total.ts", em: e) == nil && d.nome == "Total.ts")
        #expect(await m.nomear(.renomear(try linha(e, "Total.ts").item), "total.py", em: e) == nil && d.linguagem == .python && d.caixa?.texto.hasPrefix("// meu\n") == true && d.sujo && d.conflito == nil)
        #expect(await m.salvar(d, em: e)); #expect(try String(contentsOf: e.pasta.appending(path: "fonte/total.py"), encoding: .utf8).hasPrefix("// meu\nexport"))
        // Repetido não troca nada, e o recado aparece na janelinha.
        #expect(await m.nomear(.renomear(try linha(e, "banco.ts").item), "total.py", em: e) == "Já existe total.py nesta pasta.")
        // Um nome que costuma guardar senha não esconde o que a pessoa já estava vendo.
        #expect(await m.nomear(.renomear(try linha(e, "total.py").item), "senhas.txt", em: e) == nil); await e.olharDisco(); #expect(d.caixa != nil && d.conflito == nil)
        // Uma pasta criada aparece aberta; a cópia fica ao lado.
        #expect(await m.nomear(.pasta(em: e.pasta.appending(path: "fonte")), "novas", em: e) == nil && naArvore(e).contains("novas"))
        await m.duplicar(try linha(e, "banco.ts").item, em: e); #expect(naArvore(e).contains("banco-copia.ts") && m.aviso == nil)
        // Com texto não salvo, a pasta vai para a Lixeira e a aba fica com ele.
        d.caixa?.campo.insertText("x", replacementRange: NSRange(location: 0, length: 0)); let pasta = try linha(e, "fonte").item; m.perguntarLixeira(pasta, em: e); #expect(m.pergunta?.texto.contains("mudanças não salvas") == true); m.fecharPergunta()
        await m.mandarParaLixeira(pasta, em: e); #expect(e.documentos.count == 1 && d.conflito == .sumiu && d.caixa?.texto.hasPrefix("x// meu") == true && !naArvore(e).contains("fonte") && FileManager.default.fileExists(atPath: lixo.appending(path: "fonte/senhas.txt").path))
        e.tirar(d); await fecharLoja(m, w)
    }
}
