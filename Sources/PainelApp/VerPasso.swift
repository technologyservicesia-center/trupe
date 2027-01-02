import AppKit
import PainelCore
import SwiftUI

/// Um passo da conversa aberto por cima da tela.
struct PassoAberto: Identifiable, Equatable {
    enum Estado: Equatable { case lendo, pronto(PassoCodigo), falta(String) }
    let id: UUID, canal: UUID, nome: String, resumo: String
    /// O que a conversa guardou sobre a falha, para quando o arquivo do Claude não existir mais.
    let falha: String?
    var estado = Estado.lendo
}

extension ModeloPainel {
    /// Lê do arquivo do Claude só agora: o código nunca fica no histórico da Trupe.
    func verPasso(_ item: ItemConversa, em canal: UUID) {
        guard item.tipo == .ferramenta, let c = self.canal(canal) else { return }
        let resumo = item.detalhe?.components(separatedBy: "\n").first ?? ""
        passo = PassoAberto(id: item.id, canal: canal, nome: item.texto, resumo: resumo, falha: item.detalhe.flatMap { d in d.contains("\n") ? String(d.dropFirst(resumo.count + 1)) : nil })
        guard let sessao = c.sessao else { passo?.estado = .falta(Self.semMemoria); return }
        let e = estado(canal), iguais = e.itens.drop { $0.id != item.id }.dropFirst().count { $0.texto == item.texto && $0.detalhe?.components(separatedBy: "\n").first == resumo }
        let leitor = LeitorConversas(casa: casa), cofre = cofre, sabidos = e.segredos, nomes = Set(c.acessos + (c.jaLiberados ?? []))
        // Uma conversa pode ter mais de 100 MB: fechar a janela para a leitura.
        lendoPasso = Task {
            let r = await Self.lerPasso(leitor, sessao, item, resumo, iguais, cofre, sabidos, nomes)
            if !Task.isCancelled, passo?.id == item.id { passo?.estado = r }
        }
    }
    /// As senhas liberadas nesta conversa, mesmo as que já saíram dela, não podem aparecer aqui.
    @concurrent private static func lerPasso(_ leitor: LeitorConversas, _ sessao: String, _ item: ItemConversa, _ resumo: String, _ iguais: Int, _ cofre: any Cofre, _ sabidos: Set<String>, _ nomes: Set<String>) async -> PassoAberto.Estado {
        var valores = sabidos
        do { for n in nomes { if let v = try cofre.ler(n) { valores.insert(v) } } } catch { return .falta("Não consegui conferir as senhas desta conversa no cofre, e sem isso uma delas poderia aparecer aqui. Tente de novo.") }
        let limpar = Redator(valores)
        return leitor.passo(sessao, id: item.passo, nome: item.texto, linha: ResumoFerramenta.linha(resumo, limpar), depois: iguais, limpar: limpar).map { .pronto($0) } ?? .falta(semMemoria)
    }
    nonisolated private static let semMemoria = "O Claude não guarda mais o código deste passo. O projeto continua à mão pelo botão Código, no alto da conversa."

    // MARK: o projeto da conversa

    /// O projeto que tem o arquivo, quando ele está em Projetos.
    func projeto(de arquivo: URL) -> ProjetoCodigo? {
        let base = pastaProjetos.standardizedFileURL.path + "/", c = arquivo.standardizedFileURL.path
        guard c.hasPrefix(base) else { return nil }
        let partes = c.dropFirst(base.count).split(separator: "/", maxSplits: 1)
        guard let pasta = partes.first else { return nil }
        let p = projetos.first { $0.pasta == pasta }
        return ProjetoCodigo(nome: p?.nome ?? String(pasta), pasta: pastaProjetos.appending(path: String(pasta)))
    }
    /// A pasta da conversa, quando é a de um projeto. Muitas começam na pasta pessoal: aí vale o projeto mais citado nela.
    func projetoDaConversa(_ id: UUID) async -> ProjetoCodigo? {
        guard let c = canal(id) else { return nil }
        let pasta = URL(filePath: c.pasta).standardizedFileURL
        if let p = projeto(de: pasta) { return existe(p.pasta) ? p : nil }
        let gerais = ["", "Projetos", "Applications", "Desktop", "Documents", "Downloads"].map { casa.appending(path: $0).standardizedFileURL.path }
        let geral = gerais.contains(pasta.path) || casa.standardizedFileURL.path.hasPrefix(pasta.path == "/" ? "/" : pasta.path + "/")
        if !geral, existe(pasta) { return ProjetoCodigo(nome: pasta.lastPathComponent, pasta: pasta) }
        recarregar()
        let leitor = LeitorConversas(casa: casa), sessoes = [c.sessao, c.origem?.sessao].compactMap { $0 }, raiz = pastaProjetos, nomes = projetos.map(\.pasta)
        var vezes = await Task.detached { leitor.citadas(sessoes, em: raiz, nomes: nomes) }.value
        // As conversas trazidas de fora podem não ter mais o arquivo do Claude: serve o que está escrito nelas.
        if vezes.isEmpty { let t = estado(id).itens.map { $0.texto + "\n" + ($0.detalhe ?? "") }.joined(separator: "\n"); vezes = await Task.detached { LeitorConversas.citadas(noTexto: t, em: raiz, nomes: nomes) }.value }
        return vezes.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { x in ProjetoCodigo(nome: projetos.first { $0.pasta == x.key }?.nome ?? x.key, pasta: raiz.appending(path: x.key)) }
    }
    private func existe(_ u: URL) -> Bool { var d = ObjCBool(false); return FileManager.default.fileExists(atPath: u.path, isDirectory: &d) && d.boolValue }

    func entrarNoCodigo() { visitas += 1; tela = .codigo }
    /// Sem projeto que se reconheça, a lista de todos.
    func abrirCodigoDaConversa(_ id: UUID) async {
        let p = await projetoDaConversa(id)
        // A pessoa pode ter ido para outra conversa durante a leitura.
        guard tela == .canal(id), !algoPorCima, !novoCanal else { return }
        if let p { abrirProjeto(p) } else { codigo.voltar() }
        entrarNoCodigo()
    }
    func abrirNaSala(_ p: PassoCodigo) {
        guard let a = p.arquivo.map({ URL(filePath: $0) }), let onde = projeto(de: a) else { return }
        passo = nil
        abrirProjeto(onde); entrarNoCodigo()
        if let e = codigo.aberto { abrirArquivo(a, em: e, sensivel: ArquivoSensivel.motivo(a.lastPathComponent), linha: p.linha) }
    }
}

struct VerPasso: View {
    let aberto: PassoAberto
    @Environment(ModeloPainel.self) private var m
    @State private var copiou = false

    var body: some View {
        GeometryReader { g in
            ZStack {
                Tema.veu
                Button(action: fechar) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        Bichinho(fantasia: .programador, humor: aberto.estado == .lendo ? .pensando : .parado, ponto: 3)
                        VStack(alignment: .leading, spacing: 4) {
                            TituloPixel(ResumoFerramenta.nome(aberto.nome))
                            if !lugar.isEmpty { Text(lugar).font(Tema.corpo(12)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.middle).help(lugar) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if case .pronto(let p) = aberto.estado {
                            if m.salas.codigo, let a = p.arquivo, m.projeto(de: URL(filePath: a)) != nil { Button("Abrir no Código") { m.abrirNaSala(p) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize() }
                            if let t = p.partes.first(where: { !$0.linhas.isEmpty })?.texto, !t.isEmpty { Button(copiou ? "Copiado" : "Copiar") { copiar(t) }.buttonStyle(BotaoPixel()).fixedSize() }
                        }
                        Button("Fechar", action: fechar).buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction).fixedSize()
                    }
                    conteudo.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(24).frame(width: min(g.size.width - 80, 1180), height: g.size.height - 80).caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
                .accessibilityElement(children: .contain).accessibilityLabel("Código do passo").accessibilityAddTraits(.isModal)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.ignoresSafeArea().font(Tema.corpo()).foregroundStyle(Tema.texto).onAppear(perform: soltarTeclado)
    }
    private var lugar: String {
        if case .pronto(let p) = aberto.estado, let a = p.arquivo { return a.hasPrefix(m.casa.path + "/") ? "~" + a.dropFirst(m.casa.path.count) : a }
        return aberto.resumo
    }
    @ViewBuilder private var conteudo: some View {
        switch aberto.estado {
        case .lendo: Text("Procurando o código deste passo…").foregroundStyle(Tema.apagado)
        case .falta(let t):
            VStack(spacing: 16) {
                Text(t).foregroundStyle(Tema.apagado).multilineTextAlignment(.center)
                if let f = aberto.falha { Text(f).textSelection(.enabled).multilineTextAlignment(.leading) }
            }.frame(maxWidth: 520)
        case .pronto(let p): CodigoEmLinhas(partes: p.partes)
        }
    }
    private func fechar() { m.passo = nil }
    private func copiar(_ t: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
        copiou = true
        Task { try? await Task.sleep(for: .seconds(2)); copiou = false }
    }
}

// MARK: linhas de código

/// Código só para ler, com as cores do editor e, numa mudança, o que saiu e o que entrou. Só as linhas à mostra são desenhadas.
struct CodigoEmLinhas: View {
    let partes: [PassoCodigo.Parte]
    /// Registros começam pelo mais novo, que está embaixo.
    var noFim = false
    @State private var cores: [Int: [Int: [Trecho]]] = [:]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(partes.enumerated()), id: \.offset) { i, p in
                    Text(p.titulo).font(Tema.corpo(12).weight(.semibold)).textCase(.uppercase).foregroundStyle(Tema.laranja).lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 14).padding(.top, i == 0 ? 12 : 22).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    let largo = Self.largura(p)
                    ForEach(Array(p.linhas.enumerated()), id: \.offset) { n, l in LinhaDeCodigo(linha: l, cores: cores[i]?[n] ?? [], largo: largo.numero, dois: largo.dois) }
                    if let r = p.recado { Text(r).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14).padding(.vertical, 6) }
                }
            }.padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(noFim ? .bottom : .top)
        .rolagemLimpa(Tema.fundo).caixaPixel(Tema.fundo)
        .task(id: partes) { let c = await Self.colorir(partes); if !Task.isCancelled { cores = c } }
    }
    /// A largura da coluna dos números, e se há duas: antes e depois.
    private static func largura(_ p: PassoCodigo.Parte) -> (numero: Double, dois: Bool) {
        let maior = p.linhas.lazy.compactMap { max($0.antes ?? 0, $0.depois ?? 0) }.max() ?? 0
        return (maior == 0 ? 0 : Double(max(String(maior).count, 2)) * 7.4 + 8, p.linhas.contains { $0.antes != nil })
    }
    /// Cada lado da mudança é lido inteiro, para um comentário ou texto de várias linhas ter a cor certa.
    @concurrent private static func colorir(_ partes: [PassoCodigo.Parte]) async -> [Int: [Int: [Trecho]]] {
        var r: [Int: [Int: [Trecho]]] = [:]
        for (i, p) in partes.enumerated() where p.linguagem != .nenhuma {
            var daParte: [Int: [Trecho]] = [:]
            for lado in [LinhaCodigo.Sinal.saiu, .entrou] {
                let quais = p.linhas.indices.filter { p.linhas[$0].sinal == .igual || p.linhas[$0].sinal == lado }
                if lado == .saiu, !p.linhas.contains(where: { $0.sinal == .saiu }) { continue }
                let trechos = Realce.colorir(quais.map { p.linhas[$0].texto }.joined(separator: "\n"), p.linguagem)
                var k = 0, inicio = 0
                for q in quais {
                    let fim = inicio + p.linhas[q].texto.utf16.count
                    while k < trechos.count, trechos[k].fim <= inicio { k += 1 }
                    var j = k, desta: [Trecho] = []
                    while j < trechos.count, trechos[j].inicio < fim { let a = max(trechos[j].inicio, inicio), b = min(trechos[j].fim, fim); if b > a { desta.append(Trecho(inicio: a - inicio, tamanho: b - a, tipo: trechos[j].tipo)) }; j += 1 }
                    if !desta.isEmpty { daParte[q] = desta }
                    inicio = fim + 1
                }
            }
            r[i] = daParte
        }
        return r
    }
}

private struct LinhaDeCodigo: View {
    let linha: LinhaCodigo, cores: [Trecho], largo: Double, dois: Bool
    var body: some View {
        if linha.sinal == .salto {
            HStack(spacing: 8) { Rectangle().fill(Tema.linha).frame(height: 1); Text(linha.texto.isEmpty ? "mais adiante" : linha.texto).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).layoutPriority(1); Rectangle().fill(Tema.linha).frame(height: 1) }
                .padding(.horizontal, 14).frame(height: 26).accessibilityElement(children: .combine)
        } else {
            HStack(alignment: .top, spacing: 0) {
                if largo > 0 {
                    if dois { numero(linha.antes) }
                    numero(linha.depois)
                }
                if linha.sinal != .igual || dois { Text(linha.sinal == .entrou ? "+" : linha.sinal == .saiu ? "−" : " ").foregroundStyle(linha.sinal == .entrou ? Tema.verde : Tema.vermelho).frame(width: 18).accessibilityHidden(true) }
                Text(pintado).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 12, design: .monospaced)).lineSpacing(2).padding(.leading, largo > 0 ? 6 : 14).padding(.trailing, 14).padding(.vertical, 1.5)
            .background((linha.sinal == .entrou ? Tema.verde : linha.sinal == .saiu ? Tema.vermelho : .clear).opacity(0.14))
            .accessibilityElement(children: .combine).accessibilityLabel((linha.sinal == .entrou ? "Entrou: " : linha.sinal == .saiu ? "Saiu: " : "") + linha.texto)
        }
    }
    private func numero(_ n: Int?) -> some View { Text(n.map(String.init) ?? "").foregroundStyle(Tema.apagado).frame(width: largo, alignment: .trailing).padding(.trailing, 8).accessibilityHidden(true) }
    private var pintado: AttributedString {
        // Uma linha vazia ainda ocupa o lugar dela.
        let t = NSMutableAttributedString(string: linha.texto.isEmpty ? " " : linha.texto)
        for c in cores where c.fim <= t.length { t.addAttribute(.foregroundColor, value: CoresEditor.de(c.tipo), range: c.faixa) }
        return (try? AttributedString(t, including: \.appKit)) ?? AttributedString(linha.texto)
    }
}

/// Só fala se a espera durar: uma leitura rápida não pisca na tela.
struct Demora: View {
    let texto: String
    @State private var mostra = false
    init(_ t: String) { texto = t }
    var body: some View {
        Text(mostra ? texto : "").foregroundStyle(Tema.apagado).frame(maxWidth: .infinity, maxHeight: .infinity).task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { mostra = true } }
    }
}
