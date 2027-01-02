import PainelCore
import SwiftUI

/// A faxina em andamento. Fica no modelo para continuar quando a pessoa troca de tela.
@MainActor @Observable final class EstadoFaxina {
    enum Etapa { case procurando, limpando }
    enum Aba: String, CaseIterable { case limpar = "Limpar", arquivadas = "Arquivadas", ajustes = "Ajustes" }
    var ajustes: AjustesFaxina
    var aba = Aba.limpar
    var etapa: Etapa?
    var achados: [Achado] = []
    /// O que a pessoa tirou da lista desta vez.
    var fora: Set<String> = []
    var recado: String?
    /// Algo acabou de ir para a Lixeira: o espaço só volta quando ela é esvaziada.
    var naLixeira = false
    init(_ a: AjustesFaxina) { ajustes = a }
    var marcados: [Achado] { achados.filter { !fora.contains($0.id) } }
    /// Pelo título marca ou desmarca o grupo, menos o que pede conferência: esse, só um por um.
    func alternar(_ grupo: [Achado]) {
        let ids = Set(grupo.filter { !$0.conferir }.map(\.id))
        if fora.isDisjoint(with: ids) { fora.formUnion(ids) } else { fora.subtract(ids) }
    }

    static func tamanho(_ b: Int64) -> String { b.formatted(.byteCount(style: .file).locale(Locale(identifier: "pt_BR"))) }
    static func conversas(_ n: Int) -> String { n == 1 ? "1 conversa" : "\(n) conversas" }
    static func itens(_ n: Int) -> String { n == 1 ? "1 item" : "\(n) itens" }
}

extension ModeloPainel {
    /// Não pode ser nome de agente, que não aceita dois-pontos.
    static let faxineira = ":faxina"
    /// As conversas que aparecem no menu, no World e nas indicações.
    var ativos: [Canal] { canais.filter { $0.arquivado == nil } }

    var fichaFaxineira: Ficha {
        // Só chama se há algo marcado: o que a pessoa decidiu manter não fica pedindo resposta.
        let f = faxina, lista = f.marcados, soma = lista.reduce(0) { $0 + $1.tamanho }
        return Ficha(id: Self.faxineira, nome: "Faxineira", fantasia: .faxineira,
                     situacao: f.etapa != nil ? .trabalhando : lista.isEmpty ? .folga : .esperando,
                     titulo: f.etapa == .limpando ? "Limpando o Mac" : f.etapa == .procurando ? "Procurando o que limpar"
                        : lista.isEmpty ? "Cuida da limpeza do Mac" : "Achou \(EstadoFaxina.itens(lista.count))\(soma > 0 ? ", \(EstadoFaxina.tamanho(soma))" : "")")
    }

    func ajustarFaxina(_ f: (inout AjustesFaxina) -> Void) {
        let antes = faxina.ajustes
        f(&faxina.ajustes)
        guard faxina.ajustes != antes else { return }
        do { try armazem.salvar(faxina.ajustes) } catch { aviso = "Não consegui guardar os ajustes da faxina." }
        // A lista antiga foi feita com outras escolhas.
        if faxina.ajustes.tipos != antes.tipos || faxina.ajustes.diasArquivos != antes.diasArquivos || faxina.ajustes.diasConversas != antes.diasConversas { faxina.achados = []; faxina.recado = nil }
    }

    /// Muda a cada montagem do app, quando o macOS volta a pedir acesso às pastas.
    static let montagem: String = {
        let d = Bundle.main.executableURL.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        return d.map { String(Int($0.timeIntervalSince1970)) } ?? "?"
    }()
    /// Com uma lista esperando resposta, não procura: trocaria os itens que a pessoa está conferindo.
    func faxinaSozinha() async { if faxina.marcados.isEmpty, faxina.ajustes.naHora(Date(), versao: Self.montagem) { await procurarLixo() } }
    private func ajudanteFaxina() async -> Faxina {
        let casa = casa, m = motoresDoCodigo; try? FileManager.default.createDirectory(at: m.vazia, withIntermediateDirectories: true)
        // Num container, o projeto não aparece no comando de nenhum programa do Mac: quem sabe é o Docker.
        async let docker = DockerMac(ambiente: m.ambiente, pasta: m.vazia, programa: m.docker).olhar()
        var emUso = await Task.detached(priority: .utility) { await ProjetosEmUso.agora(casa: casa) }.value
        if case .ligado(let l) = await docker { emUso.formUnion(l.filter { $0.estado != .parado }.compactMap { $0.pasta.flatMap { ProjetosEmUso.projeto($0, casa: casa) } }) }
        let apps = NSWorkspace.shared.runningApplications
        return Faxina(casa: casa, abertos: Set(apps.compactMap(\.bundleIdentifier) + apps.compactMap { $0.bundleURL?.path }), provisorios: casa == FileManager.default.homeDirectoryForCurrentUser ? FileManager.default.temporaryDirectory : nil, trabalhando: emUso)
    }

    func procurarLixo() async {
        let f = faxina
        guard f.etapa == nil else { return }
        f.etapa = .procurando; f.recado = nil; f.naLixeira = false; f.achados = []
        let a = f.ajustes, quem = await ajudanteFaxina(), agora = Date()
        let b = await Task.detached(priority: .utility) { quem.procurar(a, agora: agora) }.value
        f.etapa = nil
        // Os ajustes podem ter mudado durante a busca.
        guard f.ajustes.tipos == a.tipos, f.ajustes.diasArquivos == a.diasArquivos, f.ajustes.diasConversas == a.diasConversas else { return }
        f.achados = (b.achados + conversasParadas(a, agora)).sorted { ($1.tamanho, $0.usado) < ($0.tamanho, $1.usado) }
        // O que a pessoa desmarcou continua desmarcado.
        f.fora = f.fora.intersection(f.achados.map(\.id)).union(f.achados.filter { $0.conferir || $0.recente }.map(\.id))
        ajustarFaxina { $0.ultima = agora; $0.versao = Self.montagem }
        if !b.semAcesso.isEmpty {
            f.recado = "Não pude olhar: \(b.semAcesso.map { $0.nome.lowercased() }.joined(separator: ", ")). Para liberar, abra Ajustes do Sistema → Privacidade e Segurança → Arquivos e Pastas → Trupe."
        } else if !b.abertos.isEmpty {
            let l = Set(b.abertos.map { $0.components(separatedBy: " · ")[0] }).sorted()
            let citados = l.prefix(l.count == 5 ? 5 : 4) + (l.count > 5 ? ["outros \(l.count - 4)"] : [])
            f.recado = "Dá para limpar mais: feche \(citados.formatted(.list(type: .and).locale(Locale(identifier: "pt_BR")))) e procure de novo."
        } else if f.achados.isEmpty { f.recado = "Tudo limpo: não achei nada para excluir." }
        let livre = f.achados.reduce(0) { $0 + $1.tamanho }
        if livre > 0 { f.recado = "Achei \(EstadoFaxina.tamanho(livre)). O que você usou há pouco vem desmarcado." + (f.recado.map { " \($0)" } ?? "") }
    }
    private func conversasParadas(_ a: AjustesFaxina, _ agora: Date) -> [Achado] {
        guard a.tipos.contains(.conversas) else { return [] }
        // Peça pronta não é conversa parada: continua em Suas criações.
        return conversas.filter { max($0.atualizado, $0.mantido ?? .distantPast) < a.corte(.conversas, agora) && podeArquivar($0) }.map {
            Achado(tipo: .conversas, nome: $0.titulo, alvo: .canal($0.id), tamanho: 0, usado: $0.atualizado)
        }
    }
    func podeArquivar(_ c: Canal) -> Bool {
        let e = carregado(c.id)
        return tela != .canal(c.id) && e?.ocupado != true && e?.pedidos.isEmpty != false && e?.rascunho.isEmpty != false && e?.anexos.isEmpty != false
    }

    /// Só limpa o que veio na lista, que a pessoa viu e aprovou.
    func limpar(_ lista: [Achado], lixeira: (@Sendable (URL) throws -> Void)? = nil) async {
        let f = faxina
        guard f.etapa == nil, !lista.isEmpty else { return }
        f.etapa = .limpando; f.recado = nil
        let quem = await ajudanteFaxina()
        let feitos = await Task.detached(priority: .utility) { lixeira.map { quem.limpar(lista, lixeira: $0) } ?? quem.limpar(lista) }.value
        var guardadas = 0, ids = Set(feitos.map(\.id))
        for a in lista {
            guard case .canal(let id) = a.alvo else { continue }
            // Apagada ou arquivada pela própria pessoa enquanto a lista estava aberta: já está resolvida.
            guard let c = canal(id), c.arquivado == nil else { ids.insert(a.id); continue }
            guard c.atualizado == a.usado, podeArquivar(c) else { continue }
            arquivar(id, true); guardadas += 1; ids.insert(a.id)
        }
        f.achados.removeAll { ids.contains($0.id) }
        f.etapa = nil; f.naLixeira = !feitos.isEmpty
        var partes: [String] = []
        if !feitos.isEmpty { partes.append("\(EstadoFaxina.itens(feitos.count)) (\(EstadoFaxina.tamanho(feitos.reduce(0) { $0 + $1.tamanho }))) \(feitos.count == 1 ? "foi" : "foram") para a Lixeira. O espaço volta quando você esvaziar a Lixeira.") }
        if guardadas > 0 { partes.append(guardadas == 1 ? "1 conversa foi para Arquivadas." : "\(guardadas) conversas foram para Arquivadas.") }
        let sobrou = lista.count - ids.count
        if sobrou > 0 { partes.append("\(EstadoFaxina.itens(sobrou)) \(sobrou == 1 ? "ficou: voltou a ser usado" : "ficaram: voltaram a ser usados") ou o macOS não deixou mover.") }
        f.recado = partes.joined(separator: " ")
    }
    func arquivar(_ id: UUID, _ sim: Bool) {
        alterar(id) { $0.arquivado = sim ? Date() : nil; if !sim { $0.mantido = Date() } }
        faxina.achados.removeAll { $0.alvo == .canal(id) }
    }
    /// Só o que ainda está arquivado: uma que voltou ao menu enquanto a pergunta estava aberta fica.
    func apagarArquivadas(_ ids: [UUID]) { for id in ids where canal(id)?.arquivado != nil { apagar(id) } }
    /// Um comando deixado em segundo plano pode retomar a conversa sozinho: ela volta ao menu para a pessoa ver.
    func desarquivarSePreciso(_ id: UUID) { if canal(id)?.arquivado != nil { arquivar(id, false) } }
}

struct FaxinaView: View {
    @Environment(ModeloPainel.self) private var m
    @State private var busca = ""
    @State private var pagina = 0
    /// Só vão embora as que a pessoa marcar: apagar não tem volta.
    @State private var marcadas: Set<UUID> = []
    @State private var entrando = true
    @Environment(\.accessibilityReduceMotion) private var semMovimento

    var body: some View {
        let f = m.faxina
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Bichinho(fantasia: .faxineira, humor: f.etapa != nil ? .pensando : f.marcados.isEmpty ? .parado : .chamando, ponto: 3)
                TituloPixel("Faxina").frame(maxWidth: .infinity, alignment: .leading)
                Button("Procurar agora") { f.aba = .limpar; Task { await m.procurarLixo() } }.buttonStyle(BotaoPixel()).disabled(f.etapa != nil)
            }.padding(.horizontal, 24).topoPixel()
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ForEach(EstadoFaxina.Aba.allCases, id: \.self) { a in AbaPixel(a.rawValue, ativa: f.aba == a) { f.aba = a } }
                    Spacer()
                    if f.aba == .limpar, f.etapa == nil, !f.achados.isEmpty {
                        Button("Limpar marcados") { perguntarLimpeza(paraLimpar) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(paraLimpar.isEmpty)
                    }
                    if f.aba == .arquivadas, !guardadas.isEmpty {
                        let l = paraApagar
                        Button(!escolhidas.isEmpty ? "Apagar marcadas" : termo.isEmpty ? "Apagar tudo" : "Apagar encontradas") { perguntarApagar(l) }.buttonStyle(BotaoPixel(cor: Tema.vermelho, letra: Tema.sobreCor)).disabled(l.isEmpty)
                    }
                }
                switch f.aba {
                case .limpar: limpar
                case .arquivadas: arquivadas
                case .ajustes: ajustes
                }
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .disabled(entrando && !semMovimento)
        .overlay { if entrando, !semMovimento { FaxineiraVarrendo { withAnimation(.easeOut(duration: 0.25)) { entrando = false } }.id(m.visitas) } }
        .onChange(of: m.visitas) { entrando = true }
        .onChange(of: m.faxina.aba) { busca = ""; pagina = 0; marcadas = [] }
    }

    // MARK: pesquisa e páginas

    private var termo: String { busca.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func achou(_ textos: String?...) -> Bool { termo.isEmpty || textos.contains { $0?.localizedStandardContains(termo) == true } }
    private var pesquisa: some View {
        TextField("Pesquisar", text: Binding(get: { busca }, set: { if $0 != busca { busca = $0; pagina = 0 } })).textFieldStyle(.plain).padding(10).caixaPixel(Tema.painel)
    }
    /// Quantas linhas couberem na tela, com o rodapé sempre no fim.
    @ViewBuilder private func folhear<T: Identifiable>(_ grupos: [[T]], rodape: String, @ViewBuilder titulo: @escaping (T) -> some View, @ViewBuilder linha: @escaping (T) -> some View) -> some View {
        if grupos.allSatisfy(\.isEmpty) {
            VStack(spacing: 18) {
                Bichinho(fantasia: .faxineira, ponto: 6)
                Text("Nada encontrado para essa pesquisa.").foregroundStyle(Tema.apagado)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { g in
                let paginas = Paginas.repartir(grupos, altura: g.size.height - 42, linha: 56, titulo: 59), n = min(pagina, paginas.count - 1)
                VStack(spacing: 14) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(paginas[n], id: \.first?.id) { grupo in titulo(grupo[0]); ForEach(grupo) { linha($0) } }
                        }.padding(2)
                    }.rolagemLimpa().frame(maxHeight: .infinity)
                    RodapePaginas(texto: rodape, pagina: n, paginas: paginas.count) { pagina = $0 }
                }
            }
        }
    }
    /// A lista como estava no clique: é ela que a pergunta descreve e que será limpa.
    private func perguntarLimpeza(_ l: [Achado]) { m.pergunta = Self.pergunta(l) { Task { await m.limpar(l) } } }
    static func pergunta(_ l: [Achado], fazer: @escaping @MainActor () -> Void) -> Pergunta {
        let conversas = l.filter { $0.tipo == .conversas }.count, arquivos = l.count - conversas, soma = l.reduce(0) { $0 + $1.tamanho }
        var d: [(o: String, para: String)] = []
        if arquivos > 0 { d.append(("\(EstadoFaxina.itens(arquivos)) · \(EstadoFaxina.tamanho(soma))", "Lixeira")) }
        if conversas > 0 { d.append((EstadoFaxina.conversas(conversas), "Arquivadas")) }
        // Um clique no título marca também o que foi usado há pouco e o que está em outra página: aqui a pessoa vê quais são.
        let recentes = l.filter(\.recente).map(\.nome)
        return Pergunta(titulo: "Limpar \(EstadoFaxina.itens(l.count))?", texto: "Nada é apagado de vez." + (recentes.isEmpty ? "" : l.count == 1 ? " Você usou isto há pouco:" : recentes.count == 1 ? " Um deles você usou há pouco:" : " \(recentes.count) deles você usou há pouco:"),
                              trecho: recentes.isEmpty ? nil : recentes.joined(separator: "\n"), fantasia: .faxineira, destinos: d, acao: "Limpar", fazer: fazer)
    }

    // MARK: limpar

    private var achados: [Achado] { m.faxina.achados.filter { achou($0.nome, $0.tipo.nome) } }
    /// Só os marcados que a pesquisa mostra: quem procura "chrome" não espera limpar o resto.
    private var paraLimpar: [Achado] { achados.filter { !m.faxina.fora.contains($0.id) } }

    @ViewBuilder private var limpar: some View {
        let f = m.faxina
        if let r = f.recado {
            HStack(spacing: 14) {
                Text(r).foregroundStyle(Tema.amarelo).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if f.naLixeira { Button("Abrir a Lixeira") { NSWorkspace.shared.open(m.casa.appending(path: ".Trash")) }.buttonStyle(BotaoPixel()).fixedSize() }
            }
        }
        if let e = f.etapa {
            VStack(spacing: 18) {
                Bichinho(fantasia: .faxineira, humor: .pensando, ponto: 6)
                Text(e == .procurando ? "Procurando o que dá para excluir…" : "Limpando…").foregroundStyle(Tema.apagado)
                BarraPixel(parte: nil).frame(width: 260)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if f.achados.isEmpty {
            VStack(spacing: 18) {
                Bichinho(fantasia: .faxineira, humor: f.ajustes.ultima == nil ? .parado : .feliz, ponto: 6)
                Text(f.ajustes.ultima.map { "Última busca: \($0.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "pt_BR"))))." }
                     ?? "Clique em Procurar agora. Eu mostro a lista e só limpo com o seu ok.").foregroundStyle(Tema.apagado).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let grupos = TipoLixo.allCases.map { t in achados.filter { $0.tipo == t } }, vai = paraLimpar, soma = vai.reduce(0) { $0 + $1.tamanho }
            pesquisa
            folhear(grupos, rodape: "\(vai.count) de \(EstadoFaxina.itens(achados.count))\(soma > 0 ? " · \(EstadoFaxina.tamanho(soma))" : "")") { a in
                // O título vale para o grupo inteiro, e não só para a parte desta página.
                titulo(a.tipo, grupos.first { $0.first?.tipo == a.tipo } ?? [])
            } linha: { linha($0) }
        }
    }
    private func titulo(_ t: TipoLixo, _ grupo: [Achado]) -> some View {
        let f = m.faxina, ids = Set(grupo.map(\.id)), todos = f.fora.isDisjoint(with: ids)
        return marcaTodos(t.nome, t.explicacao, EstadoFaxina.itens(grupo.count), todos: todos, meia: !todos && !ids.isSubset(of: f.fora)) { f.alternar(grupo) }.disabled(grupo.allSatisfy(\.conferir))
    }
    /// O título de um grupo, que marca ou desmarca todos dele.
    private func marcaTodos(_ nome: String, _ explicacao: String, _ quantos: String, todos: Bool, meia: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(alignment: .top, spacing: 12) {
                CaixaMarca(marcada: todos, meia: meia)
                VStack(alignment: .leading, spacing: 3) {
                    Text(nome).font(Tema.corpo(13).weight(.semibold)).textCase(.uppercase)
                    Text(explicacao).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4).frame(height: 51).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(nome), \(quantos)").accessibilityAddTraits(todos ? .isSelected : [])
    }
    private func linha(_ a: Achado) -> some View {
        let f = m.faxina, marcada = !f.fora.contains(a.id)
        return Button { if marcada { f.fora.insert(a.id) } else { f.fora.remove(a.id) } } label: {
            HStack(spacing: 12) {
                CaixaMarca(marcada: marcada)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.nome).lineLimit(1).truncationMode(.middle)
                    Text(parada(a.usado)).font(Tema.corpo(11)).foregroundStyle(Tema.apagado)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if a.tamanho > 0 { Text(EstadoFaxina.tamanho(a.tamanho)).foregroundStyle(marcada ? Tema.texto : Tema.apagado) }
            }.padding(.horizontal, 12).frame(height: 48).caixaPixel().opacity(marcada ? 1 : 0.6).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(marcada ? .isSelected : [])
    }
    private func parada(_ d: Date) -> String {
        let n = max(Int(Date().timeIntervalSince(d) / 86400), 0)
        return n == 0 ? "Mudou hoje" : n == 1 ? "Sem mudança há 1 dia" : "Sem mudança há \(n) dias"
    }

    // MARK: arquivadas

    private var guardadas: [Canal] { m.canais.filter { $0.arquivado != nil } }
    private var encontradas: [Canal] { guardadas.filter { achou($0.titulo, $0.agente ?? "geral") } }
    private var escolhidas: [Canal] { encontradas.filter { marcadas.contains($0.id) } }
    /// As marcadas ou, sem nenhuma marca, todas as que estão na lista. O que a pesquisa esconde nunca entra.
    private var paraApagar: [Canal] { escolhidas.isEmpty ? encontradas : escolhidas }
    private func perguntarApagar(_ l: [Canal]) {
        let uma = l.count == 1
        m.pergunta = Pergunta(titulo: uma ? "Apagar a conversa?" : "Apagar \(EstadoFaxina.conversas(l.count))?",
                              texto: uma ? "\(Pergunta.citar(l[0].titulo)) sai da Trupe e não dá para recuperar por aqui." : "\(l.prefix(3).map { Pergunta.citar($0.titulo, 40) }.joined(separator: ", "))\(l.count > 3 ? " e mais \(l.count - 3)" : "") saem da Trupe e não dá para recuperar por aqui.",
                              fantasia: .faxineira, acao: "Apagar", perigo: true) { m.apagarArquivadas(l.map(\.id)); marcadas.subtract(l.map(\.id)) }
    }

    @ViewBuilder private var arquivadas: some View {
        let todas = guardadas, lista = encontradas
        if todas.isEmpty {
            VStack(spacing: 18) {
                Bichinho(fantasia: .faxineira, ponto: 6)
                Text("Nenhuma conversa arquivada.").foregroundStyle(Tema.apagado)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let ids = Set(lista.map(\.id)), tudo = !ids.isEmpty && ids.isSubset(of: marcadas)
            pesquisa
            folhear([lista], rodape: escolhidas.isEmpty ? EstadoFaxina.conversas(lista.count) : "\(escolhidas.count) de \(EstadoFaxina.conversas(lista.count))") { _ in
                marcaTodos("Conversas arquivadas", "Fora do menu e do World, com tudo guardado.", EstadoFaxina.conversas(lista.count), todos: tudo, meia: !tudo && !ids.isDisjoint(with: marcadas)) {
                    if tudo { marcadas.subtract(ids) } else { marcadas.formUnion(ids) }
                }
            } linha: { arquivada($0) }
        }
    }
    private func arquivada(_ c: Canal) -> some View {
        let marcada = marcadas.contains(c.id)
        return HStack(spacing: 4) {
            Button { if marcada { marcadas.remove(c.id) } else { marcadas.insert(c.id) } } label: {
                HStack(spacing: 12) {
                    CaixaMarca(marcada: marcada)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.titulo).lineLimit(1)
                        Text("\(c.agente ?? "geral") · \(parada(c.atualizado).lowercased())").font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(c.titulo).accessibilityAddTraits(marcada ? .isSelected : [])
            BotaoIcone(icone: .voltar, nome: "Trazer de volta") { m.arquivar(c.id, false); marcadas.remove(c.id) }
            BotaoIcone(icone: .lixeira, nome: "Apagar") { perguntarApagar([c]) }
        }.padding(.leading, 12).padding(.trailing, 6).frame(height: 48).caixaPixel()
    }

    // MARK: ajustes

    private var ajustes: some View {
        let a = m.faxina.ajustes
        // As opções se espalham até o fim da tela, todas à mesma distância. Numa janela baixa, a lista rola.
        return GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Toggle(isOn: Binding(get: { a.sozinha }, set: { v in m.ajustarFaxina { $0.sozinha = v } })) {
                        texto("Procurar sozinha", "Com a Trupe aberta, eu procuro e aviso no menu. Limpar, só com o seu ok. Depois de uma versão nova do app, espero você clicar em Procurar agora.")
                    }.toggleStyle(.switch).tint(Tema.laranja)
                    if a.sozinha { vao; opcoes("Procurar a cada", [1, 7, 15, 30], a.cada) { v in m.ajustarFaxina { $0.cada = v } } }
                    vao; Divisoria(); vao
                    opcoes("Arquivos sem mudança há mais de", [7, 15, 30, 60, 90], a.diasArquivos) { v in m.ajustarFaxina { $0.diasArquivos = v } }
                    vao
                    opcoes("Conversas paradas há mais de", [15, 30, 60, 90, 180], a.diasConversas) { v in m.ajustarFaxina { $0.diasConversas = v } }
                    vao; Divisoria(); vao
                    Text("O que procurar").font(Tema.corpo(13).weight(.semibold)).textCase(.uppercase)
                    ForEach(TipoLixo.allCases) { t in
                        vao
                        Toggle(isOn: Binding(get: { a.tipos.contains(t) }, set: { v in m.ajustarFaxina { if v { $0.tipos.insert(t) } else { $0.tipos.remove(t) } } })) {
                            texto(t.nome, t.explicacao)
                        }.toggleStyle(.switch).tint(Tema.laranja)
                    }
                }.padding(2).padding(.bottom, 12).frame(minHeight: g.size.height)
            }.rolagemLimpa()
        }.disabled(m.faxina.etapa != nil)
    }
    private var vao: some View { Spacer(minLength: 18) }
    private func texto(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t)
            Text(d).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func opcoes(_ t: String, _ dias: [Int], _ atual: Int, _ mudar: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(t).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(dias, id: \.self) { d in
                Button(d == 1 ? "1 dia" : "\(d) dias") { mudar(d) }
                    .buttonStyle(d == atual ? BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor) : BotaoPixel()).fixedSize()
                    .accessibilityAddTraits(d == atual ? .isSelected : [])
            }
        }
    }
}

/// Quadradinho de marcar.
struct CaixaMarca: View {
    let marcada: Bool
    var meia = false
    var body: some View {
        Rectangle().fill(marcada ? Tema.laranja : Tema.fundo).frame(width: 14, height: 14)
            .overlay { if marcada || meia { Rectangle().fill(marcada ? Tema.sobreCor : Tema.laranja).frame(width: 6, height: 6) } }
            .overlay(Rectangle().stroke(marcada || meia ? Tema.laranja : Tema.apagado, lineWidth: 2)).accessibilityHidden(true)
    }
}
