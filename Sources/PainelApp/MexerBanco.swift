import PainelCore
import SwiftUI

/// Mudar os dados do banco: incluir, alterar, excluir e a consulta da pessoa. Só as cópias do banco vão para o disco, na pasta de dados do app.
/// `banco` é um arquivo do projeto ou um container (`URL.noContainer`). Do container não há cópia: a pergunta diz que não dá para voltar atrás.
@MainActor @Observable final class EstadoMexerBanco {
    enum Aba: String { case linhas = "Linhas", consulta = "Consulta", copias = "Cópias" }
    /// `reler`: a linha do formulário mudou por fora.
    struct Recado: Equatable { let texto: String; var certo = false, reler = false }
    /// A linha aberta no formulário. Sem `chave`, é uma linha nova.
    struct Ficha: Equatable {
        let banco: URL, tabela: String, chave: String?
        var era: LinhaBanco
        /// Só o que a pessoa mudou. Um valor nulo é um campo vazio.
        var novos: [String: String?] = [:]
        var mudou: Bool { !novos.isEmpty }
    }

    let pasta: URL
    @ObservationIgnored private let motores: EstadoFerramentas.Motores
    init(_ pasta: URL, _ m: EstadoFerramentas.Motores) { self.pasta = pasta; motores = m }

    var aba = Aba.linhas
    var pagina = 0
    fileprivate(set) var ficha: Ficha?
    /// "Gravando…". Uma coisa por vez.
    fileprivate(set) var fazendo: String?
    /// A consulta ainda só ensaia: dá para parar ou sair.
    var rodando: Bool { fazendo == Self.ensaiando }
    fileprivate static let ensaiando = "Rodando…"
    var recado: Recado?
    /// Abrindo uma linha: só a última pedida vale.
    fileprivate(set) var abrindo = false
    @ObservationIgnored fileprivate var pedido = 0
    /// Muda a cada gravação, para a tabela à mostra ser relida.
    private(set) var vez = 0
    /// O que a pessoa escreveu em cada banco. Continua ao trocar de tela.
    var sql: [URL: String] = [:]
    fileprivate(set) var resposta: (banco: URL, dados: RespostaSQL)?
    var paginaResposta = 0
    private(set) var copias: [URL: [CopiaBanco]] = [:]
    /// Os que já ganharam a cópia desde que foram abertos.
    @ObservationIgnored fileprivate var guardados: [URL: [Int]] = [:]
    /// Fechar no meio de uma cópia não pode deixar a abertura seguinte sem a dela.
    @ObservationIgnored fileprivate var abertura = 0
    @ObservationIgnored fileprivate var ensaio: Task<Void, Never>?

    func motor(_ u: URL) -> GravacaoSQLite { GravacaoSQLite(arquivo: u, dentroDe: pasta, pasta: motores.vazia, copias: motores.vazia.deletingLastPathComponent().appending(path: AmbienteClaude.copiasBanco)) }
    func container(_ u: URL) async throws -> BancoContainer { try await .achar(u, projeto: pasta, docker: DockerMac(ambiente: motores.ambiente, pasta: motores.vazia, programa: motores.docker)) }
    func linhas(_ u: URL) async throws -> any LinhasDoBanco { u.noContainer ? try await container(u) : motor(u) }
    func lerCopias(_ u: URL) async { let g = motor(u), l = await foraDaTela(.userInitiated) { g.lista() }; if copias[u] != l { copias[u] = l } }
    func jaGuardou(_ u: URL) -> Bool { guardados[u].map { $0 == motor(u).marca } ?? false }

    /// Trocou de item na lista: o recado e o resultado eram do outro.
    func trocou() { pagina = 0; recado = nil; if aba == .copias { aba = .linhas } }
    func fechou(_ u: URL) { abertura += 1; guardados[u] = nil; copias[u] = nil; if ficha?.banco == u { ficha = nil }; if resposta?.banco == u { resposta = nil }; recado = nil }
    /// Os dados só ficam na tela. O que a pessoa escreveu e ainda não gravou espera por ela.
    func esquecer() { abertura += 1; ensaio?.cancel(); resposta = nil; copias = [:]; guardados = [:]; recado = nil; if ficha?.mudou != true { ficha = nil } }

    // MARK: o formulário

    func texto(_ c: CampoBanco) -> String {
        if let n = ficha?.novos[c.nome] { return n ?? "" }
        return switch c.valor { case .texto(let t), .numero(let t): t; case .vazio, .fora, .oculto: "" }
    }
    func vazio(_ c: CampoBanco) -> Bool { if let n = ficha?.novos[c.nome] { n == nil } else { c.valor == .vazio } }
    func escrever(_ c: CampoBanco, _ t: String) {
        guard ficha != nil, t != texto(c) else { return }
        // Num campo de número, apagar tudo é deixá-lo vazio. Numa linha nova ou numa senha, é não escrever nada.
        if t.isEmpty, ficha?.chave == nil || c.secreto { ficha?.novos[c.nome] = nil } else { mudar(c, t.isEmpty && (c.numerica || c.valor == .vazio) && !c.obrigatorio ? nil : t) }
    }
    func esvaziar(_ c: CampoBanco, _ sim: Bool) { if sim { mudar(c, nil) } else if case .texto = c.valor { ficha?.novos[c.nome] = nil } else if c.valor == .vazio, !c.numerica, !c.secreto { mudar(c, "") } else { ficha?.novos[c.nome] = nil } }
    /// O que vale saber antes de gravar. Com `impede`, não dá para gravar assim.
    func aviso(_ c: CampoBanco) -> (texto: String, impede: Bool)? {
        guard let n = ficha?.novos[c.nome] else { return nil }
        guard let t = n, !t.isEmpty else { return c.numerica && n != nil ? ("Este campo precisa de um número.", true) : n == nil ? nil : ("Fica em branco. Para tirar o valor, marque “vazio”.", false) }
        if c.secreto { return c.nome.localizedCaseInsensitiveContains("hash") ? ("Aqui o programa costuma esperar a senha já embaralhada, e não ela mesma.", false) : nil }
        if c.numerica, !GravacaoSQLite.eNumero(t) { return (GravacaoSQLite.eNumero(t.replacingOccurrences(of: ",", with: ".")) ? "Use ponto no lugar da vírgula: \(t.replacingOccurrences(of: ",", with: "."))" : "Este campo guarda números.", false) }
        return nil
    }
    var podeGravar: Bool { fazendo == nil && (ficha.map { f in (f.mudou || f.chave == nil) && !f.era.campos.contains { aviso($0)?.impede == true } } ?? false) }
    private func mudar(_ c: CampoBanco, _ novo: String?) {
        let igual: Bool = switch c.valor { case .vazio: novo == nil; case .texto(let t), .numero(let t): novo == t; case .fora, .oculto: false }
        if igual { ficha?.novos[c.nome] = nil } else { ficha?.novos.updateValue(novo, forKey: c.nome) }
    }

    // MARK: gravar

    /// Toda gravação passa por aqui: uma por vez, sem nenhum container usando o arquivo, e só depois da cópia desta abertura, refeita quando o banco muda por fora.
    fileprivate func gravar(_ u: URL, _ oQue: String, copiar: Bool = true, _ f: @Sendable (GravacaoSQLite) async throws -> Void) async throws {
        guard fazendo == nil else { throw ErroBanco.emUso }
        fazendo = oQue; recado = nil
        // Tenha dado certo ou não, a tela relê.
        defer { fazendo = nil; vez += 1 }
        let g = motor(u), a = abertura
        if g.comWAL, let c = await containerNoAr() { throw ErroBanco.recusou("O container \(Pergunta.citar(c)) deste projeto está no ar e pode estar usando o banco. O Docker e o macOS não enxergam as travas um do outro, e gravar agora poderia estragar o arquivo. Pare o container e tente de novo.") }
        // Se outro programa gravou desde a última cópia, ela já não é "a de antes".
        if copiar, !jaGuardou(u) || g.lista().isEmpty { fazendo = "Guardando uma cópia…"; let marca = g.marca; try await g.copiar(); if a == abertura { guardados[u] = marca }; fazendo = oQue }
        do { try await f(g) } catch { await lerCopias(u); throw error }
        if copiar, a == abertura { guardados[u] = g.marca }
        await lerCopias(u)
    }
    fileprivate func gravarLinha(_ u: URL, _ oQue: String, _ f: @Sendable (any LinhasDoBanco) async throws -> Void) async throws {
        if u.noContainer { try await noContainer(u, oQue) { try await f($0) } } else { try await gravar(u, oQue) { try await f($0) } }
    }
    fileprivate func noContainer<T: Sendable>(_ u: URL, _ oQue: String, _ f: @Sendable (BancoContainer) async throws -> T) async throws -> T {
        guard fazendo == nil else { throw ErroBanco.emUso }
        fazendo = oQue; recado = nil
        defer { fazendo = nil; vez += 1 }
        return try await f(try await container(u))
    }
    /// O container ligado deste projeto, visto quando a pessoa começou a mexer. Entra na pergunta.
    fileprivate var ligado: String?
    @ObservationIgnored fileprivate var olhada: Task<Void, Never>?
    fileprivate func olharContainer() { olhada = Task { ligado = await containerNoAr() } }
    private func containerNoAr() async -> String? {
        guard case .ligado(let l) = await DockerMac(ambiente: motores.ambiente, pasta: motores.vazia, programa: motores.docker).olhar() else { return nil }
        let p = pasta.standardizedFileURL.path
        return l.first { c in c.estado != .parado && c.pasta.map { $0 == p || $0.hasPrefix(p + "/") } ?? false }?.nome
    }
}

/// O que a pessoa pede na tela do banco. Tudo o que grava pergunta antes.
extension ModeloPainel {
    private func mostrar(_ x: EstadoMexerBanco, _ e: any Error) { if !(e is CancellationError) { x.recado = .init(texto: e.localizedDescription, reler: e as? ErroBanco == .mudou && x.ficha?.chave != nil) } }
    private func copia(_ x: EstadoMexerBanco, _ u: URL) -> String {
        u.noContainer ? "Este banco está num container, e aqui não há cópia dele: depois de gravar, não dá para voltar atrás." : (x.jaGuardou(u) ? "A cópia de antes está em Cópias." : "Antes, a Trupe guarda uma cópia dele neste Mac.")
            + (x.ligado.map { " O container \(Pergunta.citar($0)) deste projeto está ligado: se ele gravar neste banco no mesmo instante, o arquivo pode se estragar. O mais seguro é parar o container antes." } ?? "")
    }

    // MARK: uma linha

    /// Sem `chave`, abre o formulário de uma linha nova.
    func abrirLinha(_ e: EspacoProjeto, _ u: URL, _ tabela: String, _ chave: String?) async {
        let x = e.mexerBanco
        guard x.fazendo == nil else { return }
        x.recado = nil; if !u.noContainer { x.olharContainer() }
        x.pedido += 1; x.abrindo = true; let n = x.pedido
        defer { if n == x.pedido { x.abrindo = false } }
        do {
            let g = try await x.linhas(u), l = if let chave { try await g.linha(tabela, chave) } else { try await g.modelo(tabela) }
            // A pessoa pode ter escolhido outra tabela durante a leitura.
            guard e.ferramentas.atual == .banco, e.ferramentas.tabela == "d \(u.path) \(tabela)", n == x.pedido, x.ficha?.mudou != true else { return }
            x.ficha = .init(banco: u, tabela: tabela, chave: chave, era: l)
        } catch { if n == x.pedido { mostrar(x, error) } }
    }
    /// Relê a linha que mudou por fora. O que a pessoa escreveu continua no formulário.
    func relerFicha(_ e: EspacoProjeto) async {
        let x = e.mexerBanco; guard let f = x.ficha, let chave = f.chave else { return }
        do { let l = try await x.linhas(f.banco).linha(f.tabela, chave); guard x.ficha == f else { return }; x.ficha?.era = l; x.recado = nil }
        catch ErroBanco.mudou { x.ficha = nil; x.recado = .init(texto: "Esta linha não existe mais no banco.") } catch { mostrar(x, error) }
    }
    /// O que foi escrito e não gravado só se perde se a pessoa quiser.
    func sairDaFicha(_ e: EspacoProjeto, _ depois: @escaping @MainActor () -> Void = {}) {
        let x = e.mexerBanco; guard x.fazendo == nil || x.rodando else { return }
        let sair: @MainActor () -> Void = { x.ficha = nil; x.recado = nil; depois() }
        guard x.ficha?.mudou == true else { return sair() }
        pergunta = Pergunta(titulo: "Sair sem gravar?", texto: "O que você escreveu nesta linha ainda não foi para o banco e se perde.", fantasia: .programador, acao: "Sair sem gravar", perigo: true, fazer: sair)
    }
    func gravarFicha(_ e: EspacoProjeto) {
        let x = e.mexerBanco; guard let f = x.ficha, x.podeGravar else { return }
        let onde = "\(Pergunta.citar(f.tabela)), no banco \(Pergunta.citar(f.banco.lastPathComponent))"
        let trecho = f.era.campos.compactMap { c -> String? in
            guard let n = f.novos[c.nome] else { return nil }
            let nome = ResumoFerramenta.visivel(c.nome).0, agora = c.secreto && n != nil ? "valor novo, que não aparece aqui" : Self.escrito(n)
            guard f.chave != nil else { return "\(nome): \(agora)" }
            let antes: String = switch c.valor { case .vazio: Self.escrito(nil); case .texto(let t), .numero(let t): Self.escrito(t); case .fora(let t): t; case .oculto: "•••" }
            return "\(nome)\n  antes: \(antes)\n  agora: \(agora)"
        }.joined(separator: f.chave == nil ? "\n" : "\n\n")
        pergunta = Pergunta(titulo: f.chave == nil ? "Incluir esta linha?" : "Gravar a mudança?", texto: (f.chave == nil ? "Entra 1 linha em \(onde)." : "Muda 1 linha de \(onde).") + (f.era.aviso.map { " \($0)" } ?? "") + " " + copia(x, f.banco),
                            trecho: trecho.isEmpty ? "Todos os campos ficam com o que o banco põe sozinho." : trecho, fantasia: .programador, acao: f.chave == nil ? "Incluir" : "Gravar", perigo: f.banco.noContainer) { [self] in Task { await gravar(e, f, 1) } }
    }
    /// Um texto de várias linhas fica recuado: ele não pode passar por outro campo na pergunta.
    private static func escrito(_ t: String?) -> String { t.map { $0.isEmpty ? "em branco" : ResumoFerramenta.visivel($0).0.replacingOccurrences(of: "\n", with: "\n      ") } ?? "vazio" }
    private func gravar(_ e: EspacoProjeto, _ f: EstadoMexerBanco.Ficha, _ esperadas: Int) async {
        let x = e.mexerBanco
        do {
            try await x.gravarLinha(f.banco, f.chave == nil ? "Incluindo…" : "Gravando…") { g in
                if let chave = f.chave { try await g.alterar(f.tabela, chave, era: f.era, para: f.novos, esperadas: esperadas) } else { _ = try await g.incluir(f.tabela, f.novos, esperadas: esperadas) }
            }
            // A linha nova entra no fim da tabela.
            if f.chave == nil, let d = e.ferramentas.dados { x.pagina = d.total / ConsultaSQLite.porPagina }
            if x.ficha == f { x.ficha = nil }
            x.recado = .init(texto: f.chave == nil ? "Linha incluída." : "Linha gravada.", certo: true)
        } catch ErroBanco.outras(let n) where n > 1 { perguntarPelasOutras(n, f.chave == nil ? "Ao incluir esta linha" : "Ao gravar esta linha", "Gravar \(n) linhas", e) { [self] in await gravar(e, f, n) } } catch { mostrar(x, error) }
    }
    func excluirFicha(_ e: EspacoProjeto) {
        let x = e.mexerBanco; guard let f = x.ficha, f.chave != nil, x.fazendo == nil else { return }
        let trecho = f.era.campos.map { c in
            let v: String = switch c.valor { case .vazio: Self.escrito(nil); case .texto(let t), .numero(let t): Self.escrito(t); case .fora(let t): t; case .oculto: "•••" }
            return "\(ResumoFerramenta.visivel(c.nome).0): \(v)"
        }.joined(separator: "\n")
        pergunta = Pergunta(titulo: "Excluir esta linha?", texto: "Sai 1 linha de \(Pergunta.citar(f.tabela)), no banco \(Pergunta.citar(f.banco.lastPathComponent)).\(f.era.aviso.map { " \($0)" } ?? "") \(copia(x, f.banco))", trecho: trecho, fantasia: .programador, acao: "Excluir", perigo: true) { [self] in Task { await excluir(e, f, 1) } }
    }
    private func excluir(_ e: EspacoProjeto, _ f: EstadoMexerBanco.Ficha, _ esperadas: Int) async {
        let x = e.mexerBanco; guard let chave = f.chave else { return }
        do {
            try await x.gravarLinha(f.banco, "Excluindo…") { try await $0.excluir(f.tabela, chave, era: f.era, esperadas: esperadas) }
            if x.ficha?.chave == f.chave { x.ficha = nil }
            x.recado = .init(texto: esperadas == 1 ? "Linha excluída." : "\(esperadas) linhas mudaram ou saíram.", certo: true)
        } catch ErroBanco.outras(let n) where n > 1 { perguntarPelasOutras(n, "Ao excluir esta linha", "Excluir assim mesmo", e) { [self] in await excluir(e, f, n) } } catch { mostrar(x, error) }
    }
    /// Ligações entre tabelas e gatilhos mudam outras linhas junto. A primeira tentativa não grava nada: ela só descobre quantas são.
    private func perguntarPelasOutras(_ n: Int, _ quando: String, _ acao: String, _ e: EspacoProjeto, _ fazer: @escaping @MainActor () async -> Void) {
        guard aVista(e) else { e.mexerBanco.recado = .init(texto: "São \(n) linhas ao todo, por uma ligação entre tabelas ou uma regra do banco. Nada foi gravado ainda. Peça de novo para a Trupe perguntar."); return }
        pergunta = Pergunta(titulo: "São \(n) linhas ao todo", texto: "\(quando), o próprio banco muda ou tira mais \(n - 1 == 1 ? "1 linha" : "\(n - 1) linhas"), por uma ligação entre tabelas ou uma regra dele. Nada foi gravado ainda.", fantasia: .programador, acao: acao, perigo: true) { Task { await fazer() } }
    }

    // MARK: a consulta

    func rodarConsulta(_ e: EspacoProjeto, _ u: URL) {
        let x = e.mexerBanco, sql = x.sql[u] ?? ""; guard x.fazendo == nil else { return }
        if u.noContainer { return rodarNoContainer(e, u, sql) }
        x.fazendo = EstadoMexerBanco.ensaiando; x.recado = nil; x.olharContainer(); x.resposta = nil; x.paginaResposta = 0
        x.ensaio = Task {
            let r: Result<Ensaio, any Error>; do { r = .success(try await x.motor(u).ensaiar(sql)) } catch { r = .failure(error) }
            // A pergunta fala do container: espera saber dele.
            if case .success(.muda) = r { await x.olhada?.value }
            x.fazendo = nil
            guard !Task.isCancelled else { return }
            switch r {
            case .failure(let erro): mostrar(x, erro)
            case .success(.leitura(let l)): x.resposta = (u, l)
            case .success(.muda(let m)): if m.grava { perguntar(e, u, sql, m) } else { x.recado = .init(texto: "Esta consulta não mudaria nenhuma linha. Nada foi gravado.") }
            }
        }
    }
    /// Só o que com certeza é leitura vai sem perguntar. O resto só chega ao banco depois do sim.
    private func rodarNoContainer(_ e: EspacoProjeto, _ u: URL, _ sql: String) {
        let x = e.mexerBanco
        x.fazendo = EstadoMexerBanco.ensaiando; x.recado = nil; x.resposta = nil; x.paginaResposta = 0
        x.ensaio = Task {
            let r: Result<BancoContainer.Tentativa, any Error>; do { r = .success(try await x.container(u).tentar(sql)) } catch { r = .failure(error) }
            x.fazendo = nil
            guard !Task.isCancelled else { return }
            let desfaz: Bool, avisos: [String]
            switch r { case .failure(let erro): return mostrar(x, erro); case .success(.lida(let l)): x.resposta = (u, l); return; case .success(.perguntar(let d, let a)): (desfaz, avisos) = (d, a) }
            guard aVista(e) else { x.recado = .init(texto: "Esta consulta pode mudar o banco, e nada rodou ainda. Rode de novo para a Trupe perguntar."); return }
            let como = desfaz ? "Se ela mudar mais de 1 linha ou a estrutura das tabelas, a Trupe desfaz e pergunta de novo, com a conta." : "Ela vale na hora, um comando depois do outro: não dá para saber antes quantas linhas mudam, nem para desfazer se um deles falhar."
            pergunta = Pergunta(titulo: "Rodar esta consulta?", texto: "Ela pode mudar o banco \(Pergunta.citar(u.lastPathComponent)). \(([como] + avisos + [copia(x, u)]).joined(separator: " "))", trecho: ResumoFerramenta.visivel(sql).0, fantasia: .programador, acao: "Rodar", perigo: true) { [self] in Task { await mudarNoContainer(e, u, sql, nil) } }
        }
    }
    /// A resposta pode demorar um minuto: a pergunta não pula em outra sala nem toma o lugar de outra.
    private func aVista(_ e: EspacoProjeto) -> Bool { pergunta == nil && tela == .codigo && codigo.aberto === e && e.ferramentas.atual == .banco }
    /// `aceita` é o que a pessoa viu na segunda pergunta: se mudar outra coisa, nada fica gravado.
    private func mudarNoContainer(_ e: EspacoProjeto, _ u: URL, _ sql: String, _ aceita: EfeitoSQL?) async {
        let x = e.mexerBanco
        do {
            switch try await x.noContainer(u, "Gravando…", { try await $0.mudar(sql, aceita: aceita) }) {
            case .perguntar(let m) where m.grava:
                if aVista(e) { perguntar(e, u, sql, m) } else { x.recado = .init(texto: "Esta consulta mudaria mais do que 1 linha, e \(m.naHora ? "a Trupe desfez, menos o que vale na hora" : "nada foi gravado"). Rode de novo para ver a conta.\(m.naHora ? " Isso repete a parte que vale na hora." : "")") }
            case .perguntar(let m): x.recado = .init(texto: "Esta consulta não mudaria nenhuma linha. \(m.naHora ? "O que vale na hora pode já ter sido feito." : "Nada foi gravado.")")
            case .gravada(let n):
                await reabrir(e, u)
                let texto = switch n { case nil: "Consulta feita."; case 0?: aceita?.estrutura == true ? "Banco mudado." : "A consulta rodou e não mudou nenhuma linha."; case 1?: "1 linha mudou."; case let n?: "\(n.formatted(.number.locale(Locale(identifier: "pt_BR")))) linhas mudaram." }
                x.recado = .init(texto: texto, certo: true)
            }
        } catch { await reabrir(e, u); mostrar(x, error) }
    }
    func pararConsulta(_ e: EspacoProjeto) { e.mexerBanco.ensaio?.cancel() }
    private func perguntar(_ e: EspacoProjeto, _ u: URL, _ sql: String, _ m: EfeitoSQL) {
        let x = e.mexerBanco, n = m.linhas == 1 ? "1 linha" : "\(m.linhas.formatted(.number.locale(Locale(identifier: "pt_BR")))) linhas"
        var frases = [m.linhas > 0 ? "A consulta muda \(n)\(m.estrutura ? " e a estrutura" : "") do banco \(Pergunta.citar(u.lastPathComponent))." : m.estrutura ? "A consulta muda a estrutura do banco \(Pergunta.citar(u.lastPathComponent))." : "A consulta não muda nenhuma linha, mas grava no banco \(Pergunta.citar(u.lastPathComponent))."]
        frases += m.saem.prefix(4).map { "Sai a tabela \(Pergunta.citar($0.nome))\($0.linhas == 0 ? "" : ", com \($0.linhas == 1 ? "1 linha" : "\($0.linhas) linhas")")." }
        frases += m.menos.prefix(4).map { "A tabela \(Pergunta.citar($0.nome)) fica com \($0.linhas == 1 ? "1 linha" : "\($0.linhas) linhas") a menos." }
        if m.troca { frases.append("Se uma linha nova repetir um valor que não pode se repetir, a antiga sai, e isso não entra na conta.") }
        if m.saem.count > 4 { frases.append("Saem mais \(m.saem.count - 4) tabelas.") }
        if !m.entram.isEmpty { frases.append(m.entram.count == 1 ? "Entra a tabela \(Pergunta.citar(m.entram[0]))." : "Entram \(m.entram.count) tabelas.") }
        pergunta = Pergunta(titulo: m.linhas > 0 ? "Mudar \(n)?" : "Mudar o banco?", texto: (frases + (u.noContainer ? [m.naHora ? "O que vale na hora pode já ter sido feito, e se repete se você confirmar. O resto ainda não foi gravado." : "Nada foi gravado ainda."] : []) + [copia(x, u)]).joined(separator: " "), trecho: ResumoFerramenta.visivel(sql).0, fantasia: .programador, acao: "Rodar", perigo: true) { [self] in
            Task {
                if u.noContainer { return await mudarNoContainer(e, u, sql, m) }
                do { try await x.gravar(u, "Gravando…") { try await $0.rodar(sql, esperadas: m.linhas) }; await reabrir(e, u); x.recado = .init(texto: m.linhas > 0 ? "\(m.linhas == 1 ? "1 linha mudou" : "\(n) mudaram")." : "Banco mudado.", certo: true) }
                catch { mostrar(x, error) }
            }
        }
    }
    /// As tabelas podem ter mudado.
    private func reabrir(_ e: EspacoProjeto, _ u: URL) async { if e.ferramentas.dentro[u] != nil { await e.ferramentas.abrirBanco(u) } }

    // MARK: as cópias

    func voltarComoEstava(_ e: EspacoProjeto, _ u: URL, _ c: CopiaBanco) {
        guard e.mexerBanco.fazendo == nil else { return }
        pergunta = Pergunta(titulo: "Voltar como estava?", texto: "O banco \(Pergunta.citar(u.lastPathComponent)) volta a ser como era em \(c.quando). O que mudou depois disso sai, inclusive o que outros programas gravaram. Antes, a Trupe guarda uma cópia de como ele está agora.", fantasia: .programador, acao: "Voltar como estava", perigo: true) { [self] in Task { await voltar(e, u, c) } }
    }
    private func voltar(_ e: EspacoProjeto, _ u: URL, _ c: CopiaBanco, semCopia: Bool = false) async {
        let x = e.mexerBanco, a = x.abertura
        do {
            // A cópia de antes de voltar é feita pelo próprio `voltar`.
            try await x.gravar(u, "Voltando…", copiar: false) { try await $0.voltar(c, semCopia: semCopia) }
            if a == x.abertura { x.guardados[u] = x.motor(u).marca }; x.ficha = nil; x.resposta = nil; await reabrir(e, u); x.recado = .init(texto: "O banco voltou a ser como em \(c.quando).", certo: true)
        } catch ErroBanco.semCopia where !semCopia {
            pergunta = Pergunta(titulo: "Voltar sem guardar o de agora?", texto: "Não deu para copiar o banco como está, talvez porque ele tenha um defeito. Se continuar, o de agora se perde e fica só a cópia de \(c.quando).", fantasia: .programador, acao: "Voltar assim mesmo", perigo: true) { [self] in Task { await voltar(e, u, c, semCopia: true) } }
        } catch { mostrar(x, error) }
    }
    func apagarCopias(_ e: EspacoProjeto, _ u: URL) {
        let x = e.mexerBanco, n = x.copias[u]?.count ?? 0; guard n > 0, x.fazendo == nil else { return }
        pergunta = Pergunta(titulo: "Apagar as cópias?", texto: "\(n == 1 ? "A cópia" : "As \(n) cópias") de \(Pergunta.citar(u.lastPathComponent)) \(n == 1 ? "sai" : "saem") deste Mac de vez, sem passar pela Lixeira. O banco do projeto não muda.", fantasia: .programador, acao: "Apagar", perigo: true) {
            Task {
                let g = x.motor(u), erro = await foraDaTela(.userInitiated) { () -> String? in do { try g.apagarCopias(); return nil } catch { return error.localizedDescription } }
                // A próxima gravação faz outra.
                x.guardados[u] = nil; await x.lerCopias(u); x.recado = .init(texto: erro ?? "Cópias apagadas.", certo: erro == nil)
            }
        }
    }
}

extension CopiaBanco {
    var quando: String { data.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "pt_BR"))) }
}
