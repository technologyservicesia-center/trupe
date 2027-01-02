import AppKit
import Observation
import PainelCore

@MainActor @Observable final class EstadoCanal {
    var itens: [ItemConversa]
    var parcial = ""
    var trabalhando = false
    var pedidos: [PedidoPermissao] = []
    var sumiu = false
    /// Agentes chamados por esta conversa: os que ela espera e os que seguem trabalhando depois da resposta.
    var esperados: [String: Ajudante] = [:]
    var sozinhos: [String: Ajudante] = [:]
    /// Comandos em segundo plano que a conversa espera acabar, como um vídeo sendo gerado. Os que ficam ligados até alguém parar não entram.
    var comandos: Set<String> = []
    /// Chamadas e comandos que ficam ligados.
    @ObservationIgnored var ligados: Set<String> = []
    @ObservationIgnored var prazo: Task<Void, Never>?
    /// O que rodava acabou, e a conversa está para continuar sozinha.
    var retomando = false
    /// Ajudantes, comandos e pedidos são do processo: quando ele é trocado, somem junto.
    @ObservationIgnored var sessao: SessaoClaude? { didSet { if sessao !== oldValue { esperados = [:]; sozinhos = [:]; comandos = []; ligados = []; prazo?.cancel(); retomando = false; pedidos = [] } } }
    @ObservationIgnored var configuracao: [String] = []
    /// O processo abriu em "Aprovar direto" e ainda não confirmou que está nele.
    @ObservationIgnored var abertoDireto = false
    /// A última troca de modo mandada ao processo.
    @ObservationIgnored var troca: Task<Void, Never>?
    @ObservationIgnored var redator = Redator([])
    /// Valores já usados neste canal: a conversa pode repeti-los mesmo depois de retirados.
    @ObservationIgnored var segredos: Set<String> = []
    /// Os sites que a pessoa liberou no Chrome, nesta conversa. Fica só na memória.
    var sitesNoChrome: Set<String> = []
    @ObservationIgnored var bruto = ""
    @ObservationIgnored var agendado = false
    @ObservationIgnored var ferramentas: [String: UUID] = [:]
    var rascunho = ""
    /// Arquivos escolhidos para a próxima mensagem. A cópia é feita só no envio.
    var anexos: [URL] = []
    var recadoAnexo: String?
    /// A mensagem com arquivos que ainda não chegou ao Claude: guarda o que devolver ao campo. `copia` só existe durante a cópia.
    struct Saida {
        let id: UUID, texto: String, anexos: [URL]; var copia: Task<[Anexo], any Error>?
        /// Só das mandadas no meio do trabalho: as cópias já feitas, e se o processo já recebeu.
        var copiados: [Anexo] = [], entregue = false
    }
    @ObservationIgnored var saida: Saida?
    /// Mensagens mandadas no meio do trabalho que o Claude ainda não leu, na ordem. Ele lê no fim do passo em que está.
    var naFila: [Saida] = []
    /// O último envio. O seguinte espera por ele, para chegarem na ordem em que foram escritos.
    @ObservationIgnored var envio: Task<Void, Never>?
    /// Envios que ainda não terminaram.
    @ObservationIgnored var enviando = 0
    @ObservationIgnored var iniciou = false
    /// A mensagem do turno atual já chegou ao processo.
    @ObservationIgnored var enviado = false
    @ObservationIgnored var pediuParar = false
    @ObservationIgnored var semLogin = false
    @ObservationIgnored var erroNaAbertura: String?
    @ObservationIgnored var gravacaoAgendada = false
    init(_ itens: [ItemConversa]) { self.itens = itens }

    var ajudantes: [String: Ajudante] { esperados.merging(sozinhos) { a, _ in a } }
    /// Alguém ainda trabalha nesta conversa, mesmo que ela já tenha respondido.
    var ocupado: Bool { trabalhando || !sozinhos.isEmpty || !comandos.isEmpty || retomando || !naFila.isEmpty }
    /// Já respondeu e espera algo acabar para continuar sozinha: o que dizer ao lado dos três pontinhos.
    var esperando: String? { trabalhando || !ocupado || !pedidos.isEmpty ? nil : comandos.isEmpty && !retomando ? "Os ajudantes estão trabalhando" : "Esperando terminar para continuar" }
    /// O que dizer ao lado dos três pontinhos.
    var aviso: String? { naFila.isEmpty ? esperando : "Vai ler sua mensagem quando acabar este passo" }
    /// A resposta ainda está vindo e nada dela apareceu: mostra os três pontinhos. Quando é a pessoa que precisa responder, não.
    var digitando: Bool { trabalhando && parcial.isEmpty && pedidos.isEmpty }
    var humor: Humor { !pedidos.isEmpty ? .chamando : ocupado ? .pensando : .andando }
}

enum Tela: Hashable { case inicio, mundo, cerebro, faxina, marketing, codigo, tarefas, canal(UUID) }

@MainActor @Observable final class ModeloPainel {
    let casa: URL
    let armazem: Armazem
    let notas: NotasObsidian
    @ObservationIgnored let cofre: any Cofre
    /// Muda só quando o Marketing instala o Claude Code que faltava.
    var executavel: URL?
    /// Abre um documento no app dele, ou só o mostra na pasta. Trocado nos testes.
    @ObservationIgnored var abrirFora: (URL, Bool) -> Void = { u, abre in if !abre || !NSWorkspace.shared.open(u) { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
    var agentes: [Agente] = []
    var projetos: [Projeto] = []
    var canais: [Canal]
    let codigo: EstadoCodigo
    /// Como as conversas novas começam.
    private(set) var modoPadrao = ModoPermissao.perguntar
    /// Só `Salas.swift` muda.
    var salas = SalasLigadas()
    var acessos: [Acesso]
    var tela: Tela = .inicio { didSet { if case .canal(let id) = tela { _ = estado(id) } } }
    /// Muda a cada clique em World, para a viagem recomeçar.
    var viagens = 0
    /// Muda a cada clique em Cérebro, Faxina ou Marketing, para a cena de entrada recomeçar.
    var visitas = 0
    var uso: UsoClaude?
    @ObservationIgnored var lendoUso = false
    @ObservationIgnored var lidoUso = Date.distantPast
    let faxina: EstadoFaxina
    let marketing = EstadoMarketing()
    let agenda: EstadoAgenda
    let avisos = EstadoAvisos()
    @ObservationIgnored let preparador: Preparador
    var regrasLida: NotaLida?
    var regrasTexto = ""
    var novoCanal = false
    /// Agente que o usuário já escolheu no World; vazio quando é para indicar.
    var preferido: String?
    var formularioAcesso: FormularioAcesso.Alvo?
    var menuCanal: MenuCanal?
    var renomeando: Canal?
    var apagando: Canal?
    var pergunta: Pergunta?
    /// A de fechar o app passa na frente, e a que estava aberta volta depois.
    var fechamento: Pergunta?
    /// Uma pergunta está por cima do app.
    /// O passo da conversa com o código à mostra.
    var passo: PassoAberto? { didSet { if passo?.id != oldValue?.id { lendoPasso?.cancel(); lendoPasso = nil } } }
    @ObservationIgnored var lendoPasso: Task<Void, Never>?
    var perguntando: Bool { passo != nil || renomeando != nil || marketing.colando || marketing.vendo != nil || codigo.nomeando != nil || perguntaAberta != nil }
    /// Há algo por cima do app: abrir outra janelinha a deixaria escondida.
    var algoPorCima: Bool { formularioAcesso != nil || verChaves || perguntando || menuAberto || abertura || configuracoes || saindo || mostraImportacao }
    /// A lista de um seletor ou de um botão está aberta.
    var listaAberta = false
    var menuAberto: Bool { listaAberta || menuCanal != nil || marketing.menu != nil || codigo.menu != nil || codigo.menuArvore != nil }
    /// Nome recém-guardado, para a lista abrir na página dele.
    var acessoSalvo: String?
    var verChaves = false
    /// Quantas chaves acabaram de entrar, para a tela de acessos avisar.
    var chavesImportadas = 0
    var logado: Bool?
    var conta: ContaClaude?
    var entrando = false
    var saindo = false
    /// O app está fechando: nada novo começa.
    @ObservationIgnored private(set) var encerrando = false
    var configuracoes = false
    var confirmarSaida = false
    var aviso: String?
    var link: URL?
    var abertura = true
    var importacao: EtapaImportacao?
    /// A janela do andamento pode ser fechada sem parar a vinda das conversas.
    var verImportacao = false
    @ObservationIgnored var puxando = false
    private var estados: [UUID: EstadoCanal] = [:]
    /// Processos sendo fechados: ninguém reabre a conversa nem sai do app antes de eles acabarem.
    @ObservationIgnored private var fechando: [UUID: Task<Void, Never>] = [:]
    /// Gravação de históricos em ordem, fora da thread principal.
    @ObservationIgnored private let disco = DispatchQueue(label: "painel.disco")

    convenience init() throws {
        let c = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        #if DEBUG
        // Demonstração isolada: não mostra nem toca em dados, projetos, Obsidian, agentes, conta ou cofre reais.
        let amb = ProcessInfo.processInfo.environment
        if let demo = amb["PAINEL_DEMO"].map({ URL(filePath: $0) }), let falso = amb["PAINEL_FALSO"] {
            let base = demo.appending(path: "Cerebro")
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            try self.init(casa: demo, raiz: demo.appending(path: "dados"), base: base, pastaAgentes: demo.appending(path: "agentes"),
                          executavel: URL(filePath: falso), cofre: CofreDemo())
            return
        }
        // Aberta com dois cliques, a demonstração não sabe onde estão os dados de mentira e mostraria os reais.
        if Bundle.main.bundleIdentifier?.hasSuffix(".demo") == true {
            throw NSError(domain: "Painel", code: 2, userInfo: [NSLocalizedDescriptionKey: "Esta é a demonstração. Para usar o app, abra o Trupe."])
        }
        #endif
        try self.init(casa: c, raiz: URL.applicationSupportDirectory.appending(path: "Painel Claude"), base: c.appending(path: "Cerebro"),
                      pastaAgentes: c.appending(path: ".claude/agents"), executavel: AmbienteClaude.localizar(casa: c), cofre: CofreMac(),
                      preparador: .completo(Preparo(casa: c, usuario: NSUserName())))
    }

    init(casa: URL, raiz: URL, base: URL, pastaAgentes: URL, executavel: URL?, cofre: any Cofre, preparador: Preparador? = nil) throws {
        // Sem dizer nada, só o agente é criado: a demonstração e os testes nunca baixam programas.
        self.preparador = preparador ?? .soAgente(em: pastaAgentes)
        self.casa = casa; self.pastaAgentes = pastaAgentes; self.executavel = executavel; self.cofre = cofre
        armazem = try Armazem(raiz: raiz)
        notas = NotasObsidian(base: base)
        canais = armazem.canais(); acessos = armazem.acessos(); faxina = EstadoFaxina(armazem.faxina()); codigo = EstadoCodigo(armazem.codigo()); modoPadrao = armazem.permissoes(); salas = armazem.salas(); avisos.ajustes = armazem.avisos()
        let havia = armazem.temTarefas; agenda = EstadoAgenda(armazem.tarefas())
        if havia, !armazem.temTarefas { agenda.recado = "A lista de tarefas estava com defeito. Guardei uma cópia, e ela recomeçou vazia." }
        for i in canais.indices { canais[i].titulo = Canal.nome(canais[i].titulo) }
        for i in canais.indices where canais[i].fantasia.flatMap(Fantasia.init) == nil {
            canais[i].fantasia = Fantasia.sortear(usadas: canais.compactMap(\.fantasia)).rawValue
        }
        if !canais.isEmpty { salvarCanais() }
        // Já leva a pasta antiga do Obsidian para o nome novo.
        do { _ = try notas.lerRegras() } catch { aviso = error.localizedDescription }
        if notas.temPastaAntiga { aviso = "Há duas pastas de regras no Obsidian: “Painel Claude” e “Trupe”. O app usa só a “Trupe”." }
        recarregar()
    }

    var pastaProjetos: URL { casa.appending(path: "Projetos") }
    /// Num Mac novo ela não existe, e é nela que trabalha quem não tem projeto em especial.
    func garantirProjetos(_ pasta: String) { if pasta == pastaProjetos.path { try? FileManager.default.createDirectory(at: pastaProjetos, withIntermediateDirectories: true) } }
    let pastaAgentes: URL
    var usuario: String { NSUserName() }

    func recarregar() {
        agentes = Catalogo.agentes(em: pastaAgentes)
        projetos = Catalogo.projetos(em: pastaProjetos, fichas: casa.appending(path: "Cerebro/Projetos"))
    }

    // MARK: login

    /// Devolve falso quando o Claude Code não respondeu.
    @discardableResult func verificarLogin() async -> Bool {
        guard let executavel else { logado = false; conta = nil; aviso = "Não encontrei o Claude Code neste Mac."; return false }
        let d = try? await Executor.rodar(executavel, ["auth", "status"], ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario),
                                          pasta: armazem.raiz.appending(path: "vazia"), limite: .seconds(20))
        // Demora ou resposta estranha não quer dizer "sem login": fica como estava.
        let arquivo = casa.appending(path: ".claude.json")
        guard let d, let v = await Task.detached(operation: { ContaClaude.ler(status: d, config: try? Data(contentsOf: arquivo)) }).value else { return false }
        logado = v.logado; conta = v.conta
        return true
    }
    func entrar() async {
        guard let executavel, !entrando else { return }
        entrando = true
        _ = try? await Executor.rodar(executavel, ["auth", "login"], ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario),
                                      pasta: armazem.raiz.appending(path: "vazia"), limite: .seconds(300))
        await verificarLogin()
        entrando = false
        if logado == true { Task { await lerUso() }; Task { await puxarConversas() } }
        if logado == false { aviso = "O login não foi concluído. Clique em Entrar para tentar de novo." }
    }

    func pedirSaida() {
        if haTrabalho { aviso = conversando ? "O Claude ainda está trabalhando em uma conversa. Espere terminar ou pare a tarefa antes de sair." : "A Trupe ainda está preparando o Mac. Espere terminar antes de sair." }
        else { confirmarSaida = true }
    }
    func sair() async {
        guard let executavel, !saindo else { return }
        // Uma tarefa pode ter começado enquanto a confirmação estava aberta.
        if haTrabalho { pedirSaida(); return }
        saindo = true
        // As conversas abertas ainda usariam a conta antiga.
        for e in estados.values { e.sitesNoChrome = [] }
        await fecharTudo(); encerrando = false // O app continua aberto; `saindo` segura as mensagens até acabar.
        for (id, e) in estados { devolverFila(e, id) }
        _ = try? await Executor.rodar(executavel, ["auth", "logout"], ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario),
                                      pasta: armazem.raiz.appending(path: "vazia"), limite: .seconds(30))
        let respondeu = await verificarLogin()
        uso = nil; lidoUso = .distantPast
        saindo = false
        if !respondeu { logado = nil; conta = nil; aviso = "Não consegui confirmar se a conta foi desconectada. Espere um pouco e tente de novo." }
        else if logado == true { aviso = "Não consegui sair da conta. Tente de novo." }
    }

    // MARK: canais

    func estado(_ id: UUID) -> EstadoCanal {
        if let e = estados[id] { return e }
        let e = EstadoCanal(armazem.historico(id)); estados[id] = e
        return e
    }
    /// Para a barra lateral: não lê o histórico do disco só para escolher uma cor.
    func carregado(_ id: UUID) -> EstadoCanal? { estados[id] }
    var conversando: Bool { estados.values.contains(where: \.ocupado) }
    /// Fechar ou sair agora deixaria algo pela metade.
    var haTrabalho: Bool { conversando || marketing.baixando || marketing.criando || marketing.instalando != nil }
    func canal(_ id: UUID) -> Canal? { canais.first { $0.id == id } }

    func fantasia(_ id: UUID) -> Fantasia { canal(id)?.fantasia.flatMap(Fantasia.init) ?? .pirata }
    func trocarFantasia(_ id: UUID) {
        // Sorteia antes: ler `canais` dentro de `alterar` derruba o app por acesso simultâneo.
        let nova = Fantasia.sortear(usadas: canais.compactMap(\.fantasia), menos: fantasia(id)).rawValue
        alterar(id) { $0.fantasia = nova }
    }

    func abrir(_ novo: Canal, mensagem: String, anexos: [URL] = [], mostrar: Bool = true, nota: String? = nil) {
        var c = novo
        // Na primeira conversa vem o mesmo personagem que já aparece no World.
        let doMundo = ativos.contains { $0.agente == c.agente } ? nil : fichas.first { $0.id == c.agente ?? "" }?.fantasia
        c.fantasia = (c.video != nil ? .diretor : doMundo ?? Fantasia.sortear(usadas: canais.compactMap(\.fantasia))).rawValue
        canais.insert(c, at: 0); salvarCanais()
        if mostrar { tela = .canal(c.id) }
        enviar(mensagem, anexos: anexos, para: c.id, nota: nota)
    }
    func alterar(_ id: UUID, _ f: (inout Canal) -> Void) {
        guard let i = canais.firstIndex(where: { $0.id == id }) else { return }
        let antes = canais[i].acessos
        f(&canais[i])
        // O que ela já mostrou na conversa continua escrito no arquivo do Claude, mesmo depois de a senha sair daqui.
        let sairam = Set(antes).subtracting(canais[i].acessos); if !sairam.isEmpty { canais[i].jaLiberados = Set(canais[i].jaLiberados ?? []).union(sairam).sorted() }
        salvarCanais()
        if canais[i].acessos != antes { renovar(id) }
    }
    /// A troca vale já, até com a conversa trabalhando. Entrar em "Só planejar" fecha o processo, e sair dele também espera a próxima mensagem, que o reabre.
    func mudarModo(_ id: UUID, _ modo: ModoPermissao) { mudarModo([id], modo) }
    private func mudarModo(_ ids: [UUID], _ modo: ModoPermissao) {
        var mudou = false
        for i in canais.indices where canais[i].modo != modo && ids.contains(canais[i].id) {
            let antes = canais[i].modo; canais[i].modo = modo; mudou = true
            // Parado com um comando em segundo plano, o processo antigo retomaria sozinho no modo de antes, com a tela dizendo "Só planejar".
            if modo == .planejar { renovar(canais[i].id); continue }
            guard antes != .planejar, let e = estados[canais[i].id], let s = e.sessao else { continue }
            // Em fila: duas trocas seguidas não podem chegar fora de ordem.
            let anterior = e.troca
            e.abertoDireto = false; e.troca = Task { await anterior?.value; await s.mudarModo(modo) }
            if e.configuracao.count > 1 { e.configuracao[1] = modo.rawValue }
        }
        if mudou { salvarCanais() }
    }
    /// Com senha liberada, "Aprovar direto" deixa o Claude usá-la sem perguntar; numa tarefa, ninguém está olhando. Isso a pessoa precisa saber antes.
    func pedirModoDeTodas(_ modo: ModoPermissao) {
        let n = canais.filter { !$0.acessos.isEmpty && ![modo, .planejar].contains($0.modo) }.count
        let t = agenda.tarefas.filter { ![modo, .planejar].contains($0.modo) }.count
        guard modo == .direto, n + t > 0 else { return mudarModoDeTodas(modo) }
        let senhas = n == 0 ? nil : "\(n == 1 ? "Uma conversa tem" : "\(n) conversas têm") senhas liberadas. Em Aprovar direto, o Claude pode usar essas senhas sem perguntar antes."
        let sozinhas = t == 0 ? nil : "\(t == 1 ? "Uma tarefa agendada também muda" : "\(t) tarefas agendadas também mudam"): na hora marcada, o Claude age sem perguntar e sem ninguém olhando."
        configuracoes = false
        pergunta = Pergunta(titulo: "Aprovar direto em todas as conversas?", texto: [senhas, sozinhas].compactMap(\.self).joined(separator: " "), acao: "Aprovar direto") { [self] in mudarModoDeTodas(modo) }
    }
    /// Todas as conversas e as próximas. "Só planejar" foi escolhido para uma conversa e fica como está.
    func mudarModoDeTodas(_ modo: ModoPermissao) {
        do { try armazem.salvar(modo) } catch { aviso = "Não consegui salvar as permissões: \(error.localizedDescription)"; return }
        modoPadrao = modo; mudarModoDasTarefas(modo); mudarModo(canais.filter { $0.modo != .planejar }.map(\.id), modo)
    }
    /// O Claude pode não liberar o modo automático (pelo modelo, pelo modo rápido, por uma falha dele). A tela não pode dizer que vale.
    private func recusouDireto(_ id: UUID, _ e: EstadoCanal) {
        guard let c = canal(id), c.modo == .direto else { return }
        mudarModo(id, .perguntar)
        aviso = "O Claude não liberou o “Aprovar direto” em \(Pergunta.citar(c.titulo)) agora. A conversa voltou para “Perguntar antes”."
    }
    func renomear(_ id: UUID, _ titulo: String) {
        guard titulo.contains(where: { !$0.isWhitespace }) else { return }
        alterar(id) { $0.titulo = Canal.nome(titulo) }; lerCriadas()
    }
    /// A conversa e a memória continuam; muda quem responde a partir da próxima mensagem.
    func passar(_ id: UUID, para agente: String?) {
        guard let c = canal(id), c.agente != agente, carregado(id)?.ocupado != true else { return }
        let roupa = canais.first { $0.agente == agente }?.fantasia
        alterar(id) { $0.agente = agente; $0.fantasia = roupa ?? $0.fantasia }; carregado(id)?.sitesNoChrome = []
        renovar(id)
    }
    /// Fecha o processo para ele não ficar com senha antiga: já, se estiver parado; no fim do turno, se estiver ocupado.
    /// Fecha o processo de uma conversa parada. A próxima mensagem abre outro e continua de onde parou.
    func renovar(_ id: UUID) {
        guard let e = estados[id], let s = e.sessao else { return }
        e.configuracao = []
        guard !e.ocupado else { return }
        e.sessao = nil; soltar(s, de: id)
    }
    private func soltar(_ s: SessaoClaude, de id: UUID) {
        let anterior = fechando[id]
        fechando[id] = Task { await s.fechar(); await anterior?.value }
    }
    func apagar(_ id: UUID) {
        let video = canal(id)?.video != nil
        let e = estados.removeValue(forKey: id); if let s = e?.sessao { soltar(s, de: id) }
        e?.saida?.copia?.cancel(); AreaDeTransferencia.esquecer(e?.anexos ?? [])
        for s in e?.naFila ?? [] { s.copia?.cancel(); AreaDeTransferencia.esquecer(s.anexos) }
        canais.removeAll { $0.id == id }; salvarCanais()
        faxina.achados.removeAll { $0.alvo == .canal(id) }
        disco.async { [armazem] in armazem.apagar(id) }
        marketing.versoes[id] = nil; marketing.comDefeito.remove(id); marketing.trocou.remove(id); lerCriadas()
        if tela == .canal(id) { tela = video ? .marketing : .inicio }
    }
    private func salvarCanais() {
        do { try armazem.salvar(canais) } catch { aviso = "Não consegui salvar os canais: \(error.localizedDescription)" }
    }
    func salvarHistorico(_ id: UUID) {
        guard let itens = estados[id]?.itens else { return }
        disco.async { [armazem] in
            do { try armazem.salvar(itens, de: id) }
            catch { Task { @MainActor in self.aviso = "Não consegui salvar a conversa: \(error.localizedDescription)" } }
        }
    }
    /// Durante um turno longo, guarda o andamento a cada 3 segundos.
    private func salvarLogo(_ id: UUID, _ e: EstadoCanal) {
        guard !e.gravacaoAgendada else { return }
        e.gravacaoAgendada = true
        Task { try? await Task.sleep(for: .seconds(3)); e.gravacaoAgendada = false; if estados[id] === e { salvarHistorico(id) } }
    }

    func rotear(_ texto: String, arquivos: [String] = []) async -> Rota {
        var rota = await indicar(texto, arquivos)
        // A indicação ainda dá o título e o projeto, mas quem cuida já foi escolhido.
        if let p = preferido, agentes.contains(where: { $0.nome == p }) {
            rota.destino = .agente(p); rota.motivo = "Você escolheu este agente no World."; rota.porIA = true
        }
        return rota
    }
    private func indicar(_ texto: String, _ arquivos: [String]) async -> Rota {
        recarregar()
        let r = Roteador(agentes: agentesDeConversa, projetos: projetos, canais: conversas)
        guard let executavel, logado != false,
              let d = try? await Executor.rodar(executavel, AmbienteClaude.argumentosRoteador(esquema: Roteador.esquema),
                                                ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario),
                                                pasta: armazem.raiz.appending(path: "vazia"), entrada: r.pedido(texto, arquivos: arquivos), limite: .seconds(40)),
              let rota = r.interpretar(d, texto: texto) else { return r.porPalavras(texto) }
        return rota
    }

    /// Escreve o agente que a pessoa pediu no Novo canal. Sem internet ou sem conta, fica o rascunho que já está na tela.
    func escreverAgente(_ texto: String, projeto: String) async -> RascunhoAgente? {
        let r = Roteador(agentes: agentes, projetos: projetos, canais: [])
        guard let executavel, logado != false,
              let d = try? await Executor.rodar(executavel, AmbienteClaude.argumentosRoteador(esquema: Roteador.esquemaAgente), ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario),
                                                pasta: armazem.raiz.appending(path: "vazia"), entrada: r.pedidoAgente(texto, projeto: projeto), limite: .seconds(40)) else { return nil }
        return r.interpretarAgente(d)
    }

    // MARK: conversa

    /// `nota` vai só para o Claude, e não aparece na conversa.
    func enviar(_ texto: String, anexos: [URL] = [], para id: UUID, nota: String? = nil) {
        let e = estado(id)
        guard !saindo, !encerrando else { return }
        // Os nomes já aparecem na conversa; a cópia vem logo em seguida.
        let minha = ItemConversa(.pessoa, e.redator.limpar(texto), anexos: anexos.isEmpty ? nil : anexos.map { Anexo(nome: e.redator.limpar(Canal.nome($0.lastPathComponent)), arquivo: "") })
        e.itens.append(minha)
        alterar(id) { $0.atualizado = Date(); $0.arquivado = nil }
        canais.sort { $0.atualizado > $1.atualizado }
        let pasta = armazem.anexos(id), copiar = copiarAnexos, copia = anexos.isEmpty ? nil : Task.detached { try copiar(anexos, pasta) }
        // Com uma ainda copiando arquivos, esta também espera: um turno que o Claude começou sozinho pode ter acabado no meio da cópia.
        if e.trabalhando || e.saida != nil { acrescentar(minha.id, texto, anexos, copia, id, e, nota) } else { e.envio = comecar(minha.id, texto, anexos, copia, id, e, nota) }
    }
    /// Os testes trocam por uma cópia demorada.
    @ObservationIgnored var copiarAnexos: @Sendable ([URL], URL) throws -> [Anexo] = { try Anexos.guardar($0, em: $1) }

    /// Abre um turno com a mensagem `esta`, que já está na conversa.
    private func comecar(_ esta: UUID, _ texto: String, _ anexos: [URL], _ copia: Task<[Anexo], any Error>?, _ id: UUID, _ e: EstadoCanal, _ nota: String?) -> Task<Void, Never> {
        let pasta = armazem.anexos(id)
        e.trabalhando = true; e.sumiu = false
        e.enviado = false; e.pediuParar = false; e.semLogin = false; e.erroNaAbertura = nil
        e.saida = copia.map { .init(id: esta, texto: texto, anexos: anexos, copia: $0) }; e.enviando += 1
        return Task {
            defer { e.enviando -= 1 }
            var l: [Anexo] = []
            do {
                if let copia {
                    let r = await copia.result
                    guard estados[id] === e, e.saida?.id == esta else {
                        // A pessoa parou, e tudo já voltou ao campo; ou apagou o canal, e a pasta vai junto.
                        if case .success(let l) = r { Anexos.tirar(l, de: pasta) }
                        if estados[id] !== e { AreaDeTransferencia.esquecer(anexos); disco.async { try? FileManager.default.removeItem(at: pasta) } }
                        return
                    }
                    e.saida?.copia = nil; l = try r.get()
                    if let i = e.itens.firstIndex(where: { $0.id == esta }) { e.itens[i].anexos = l }
                    guard !encerrando, !e.pediuParar else { throw CancellationError() }
                }
                var s = try await garantirSessao(id, e)
                l = Anexos.semSenha(l, em: pasta, limpar: e.redator.limpar); let corpo = Anexos.mensagem(texto, l, em: pasta)
                let paraClaude = Self.juntar(nota, corpo, comando: texto.hasPrefix("/"))
                // Só grava depois de conhecer as senhas do canal, para nunca salvar uma por engano.
                if let i = e.itens.firstIndex(where: { $0.id == esta }) { e.itens[i].texto = e.redator.limpar(texto); if !l.isEmpty { e.itens[i].anexos = l } }
                for s in e.naFila { if let i = e.itens.firstIndex(where: { $0.id == s.id }) {
                    e.itens[i].texto = e.redator.limpar(s.texto); e.itens[i].anexos = e.itens[i].anexos?.map { Anexo(nome: e.redator.limpar($0.nome), arquivo: $0.arquivo) }
                } }
                alterar(id) { $0.titulo = e.redator.limpar($0.titulo) }
                salvarHistorico(id)
                guard !e.pediuParar else {
                    if copia != nil { throw CancellationError() }
                    e.trabalhando = false; return avisar(e, id, "Parado antes de enviar.")
                }
                e.enviado = true; e.trabalhando = true
                if await !s.enviar(paraClaude) {
                    // O processo ocioso tinha morrido: abre outro na mesma conversa.
                    e.sessao = nil
                    s = try await garantirSessao(id, e)
                    guard await s.enviar(paraClaude) else { throw ErroProcesso.falhou(-1) }
                }
                e.saida = nil; AreaDeTransferencia.esquecer(anexos)
            } catch {
                guard estados[id] === e else { AreaDeTransferencia.esquecer(anexos); disco.async { try? FileManager.default.removeItem(at: pasta) }; return }
                // Fechando o app: o que a pessoa escreveu fica na conversa.
                guard !encerrando else { return salvarHistorico(id) }
                e.trabalhando = false
                // O que foi escrito depois dela também não chegou.
                devolverFila(e, id)
                // `saida` só some quando o Claude aceita a mensagem. `enviado` não serve: um turno que ele começou sozinho também liga.
                if e.saida != nil {
                    Anexos.tirar(l, de: pasta); devolver(e, id)
                    if e.pediuParar || error is CancellationError { return }
                    if error is Anexos.Falha { e.recadoAnexo = error.localizedDescription; return }
                }
                avisar(e, id, error.localizedDescription)
            }
        }
    }

    /// Um comando ("/resumo") só vale no começo da mensagem.
    private static func juntar(_ nota: String?, _ corpo: String, comando: Bool) -> String { nota.map { comando ? "\(corpo)\n\n\($0)" : "\($0)\n\n\(corpo)" } ?? corpo }

    /// Uma mensagem no meio do trabalho. Nada para: o Claude lê no fim do passo em que está, ou logo depois da resposta (comprovado no CLI 2.1.311).
    private func acrescentar(_ esta: UUID, _ texto: String, _ anexos: [URL], _ copia: Task<[Anexo], any Error>?, _ id: UUID, _ e: EstadoCanal, _ nota: String?) {
        let pasta = armazem.anexos(id), antes = e.envio
        e.naFila.append(.init(id: esta, texto: texto, anexos: anexos, copia: copia)); e.enviando += 1
        e.envio = Task {
            defer { e.enviando -= 1 }
            /// Parou, deu errado antes ou o canal foi apagado: ela já saiu da fila, e sobra a cópia dos arquivos.
            @MainActor func lugar() -> Int? { estados[id] === e ? e.naFila.firstIndex { $0.id == esta } : nil }
            @MainActor func largar(_ l: [Anexo]) { Anexos.tirar(l, de: pasta); if estados[id] !== e { disco.async { try? FileManager.default.removeItem(at: pasta) } } }
            await antes?.value
            do {
                var l = try await copia?.value ?? []
                guard let n = lugar() else { return largar(l) }
                // A resposta acabou enquanto os arquivos eram copiados: abre um turno, com a cópia já feita. A seguinte ainda espera por esta.
                if !e.trabalhando, !encerrando { e.naFila.remove(at: n); let prontos = l; return await comecar(esta, texto, anexos, copia.map { _ in Task { prontos } }, id, e, nota).value }
                guard !encerrando else { throw CancellationError() }
                l = Anexos.semSenha(l, em: pasta, limpar: e.redator.limpar); e.naFila[n].copia = nil; e.naFila[n].copiados = l; e.naFila[n].entregue = true
                if let i = e.itens.firstIndex(where: { $0.id == esta }) { e.itens[i].texto = e.redator.limpar(texto); if !l.isEmpty { e.itens[i].anexos = l } }
                salvarHistorico(id)
                guard let s = e.sessao, await s.enviar(Self.juntar(nota, Anexos.mensagem(texto, l, em: pasta), comando: texto.hasPrefix("/")), id: esta) else { throw ErroProcesso.falhou(-1) }
            } catch {
                guard !encerrando else { return salvarHistorico(id) }
                guard lugar() != nil else { return largar([]) }
                devolverFila(e, id)
                if error is Anexos.Falha { e.recadoAnexo = error.localizedDescription }
            }
        }
    }

    /// Nada chegou ao Claude: a mensagem sai da conversa, e o texto e os arquivos voltam para o campo.
    private func devolver(_ e: EstadoCanal, _ id: UUID) {
        guard let s = e.saida else { return }
        e.saida = nil; voltarAoCampo([s], e, id)
    }
    /// O mesmo para as que o Claude ainda não leu. Ao trocar de processo, só as que o antigo tinha: as outras ainda vão para o novo.
    private func devolverFila(_ e: EstadoCanal, _ id: UUID, soEntregues: Bool = false) {
        let l = e.naFila.filter { $0.entregue || !soEntregues }; guard !l.isEmpty else { return }
        e.naFila.removeAll { s in l.contains { $0.id == s.id } }
        for s in l { s.copia?.cancel(); Anexos.tirar(s.copiados, de: armazem.anexos(id)) }
        voltarAoCampo(l, e, id)
    }
    private func voltarAoCampo(_ l: [EstadoCanal.Saida], _ e: EstadoCanal, _ id: UUID) {
        e.itens.removeAll { i in l.contains { $0.id == i.id } }; salvarHistorico(id)
        let us = l.flatMap(\.anexos)
        e.rascunho = (l.map(\.texto) + [e.rascunho]).filter { !$0.isEmpty }.joined(separator: "\n"); e.anexos = us + e.anexos.filter { !us.contains($0) }
    }

    private func garantirSessao(_ id: UUID, _ e: EstadoCanal) async throws -> SessaoClaude {
        guard let canal = canal(id), let executavel else { throw CocoaError(.fileNoSuchFile) }
        garantirProjetos(canal.pasta)
        var pastaOK: ObjCBool = false
        guard FileManager.default.fileExists(atPath: canal.pasta, isDirectory: &pastaOK), pastaOK.boolValue else {
            throw NSError(domain: "Painel", code: 1, userInfo: [NSLocalizedDescriptionKey: "A pasta deste canal não existe mais: \(canal.pasta)"])
        }
        await fechando[id]?.value
        let liberados = acessos.filter { canal.acessos.contains($0.nome) }
        let texto = NotasObsidian.montarInstrucoes(regras: try notas.lerRegras().texto, acessos: liberados)
        // Se regras, modo ou acessos mudaram, o processo é reaberto na mesma conversa.
        let config = [texto, canal.modo.rawValue] + liberados.map(\.nome)
        if let s = e.sessao, e.configuracao == config { await e.troca?.value; return s }
        if !e.sozinhos.isEmpty || !e.comandos.isEmpty { avisar(e, id, "As regras, as senhas ou as permissões mudaram, então " + (e.sozinhos.isEmpty ? "o que ainda rodava foi parado." : "os ajudantes que ainda trabalhavam foram parados.")) }
        let antiga = e.sessao; e.sessao = nil; devolverFila(e, id, soEntregues: true)
        await antiga?.fechar()

        let cofre = cofre, nomes = liberados.map(\.nome)
        let valores = try await Task.detached { () throws -> [String: String] in
            var v: [String: String] = [:]
            for n in nomes { v[n] = try cofre.ler(n) }
            return v
        }.value
        e.segredos.formUnion(valores.values); e.redator = Redator(e.segredos)
        if !valores.isEmpty {
            // A conversa pode ter citado, antes, uma senha que só agora foi liberada. Isso não tem volta:
            // uma palavra comum, como "postgres", fica como está nas conversas feitas aqui.
            let r = canal.origem != nil ? e.redator : Redator(valores.values.filter { !ChavesProjetos.comum($0) })
            for i in e.itens.indices {
                e.itens[i].texto = r.limpar(e.itens[i].texto)
                e.itens[i].detalhe = e.itens[i].detalhe.map(r.limpar)
            }
        }
        guard !encerrando else { throw CancellationError() }
        // A pessoa pode ter trocado o modo durante as esperas acima. Daqui até guardar a sessão, nada mais espera.
        let modo = self.canal(id)?.modo ?? canal.modo
        try ArquivoPrivado.pasta(armazem.anexos(id))
        let args = AmbienteClaude.argumentosCanal(sessao: canal.sessao ?? UUID().uuidString.lowercased(), retomar: canal.sessao != nil, copiar: canal.origem?.sessao,
                                                  agente: canal.agente, modo: modo, regras: try armazem.gravarRegras(texto, de: id), anexos: armazem.anexos(id), dados: armazem.raiz, protegidos: .init(casa: casa, notas: notas), criacao: canal.video != nil, chrome: ChromeClaude.temNavegador([URL(filePath: "/Applications"), casa.appending(path: "Applications")]))
        let s = try SessaoClaude(executavel: executavel, argumentos: args,
                                 ambiente: AmbienteClaude.variaveis(casa: casa, usuario: usuario, acessos: valores), pasta: URL(filePath: canal.pasta))
        guard estados[id] === e, !encerrando else { await s.fechar(); throw CancellationError() }
        e.sessao = s; e.configuracao = [texto, modo.rawValue] + liberados.map(\.nome); e.iniciou = false; e.abertoDireto = modo == .direto
        Task { for await ev in s.eventos where e.sessao === s { tratar(ev, id, e) } }
        return s
    }

    private func tratar(_ ev: EventoClaude, _ id: UUID, _ e: EstadoCanal) {
        switch ev {
        case .modoRecusado: recusouDireto(id, e)
        // Só no primeiro turno: depois, um aviso atrasado diria o modo de antes de uma troca.
        case .modoAtivo(let m): if e.abertoDireto { e.abertoDireto = false; if m != ModoPermissao.direto.rawValue { recusouDireto(id, e) } }
        case .iniciou(let sessao):
            desarquivarSePreciso(id)
            e.iniciou = true; e.enviado = true; e.trabalhando = true; e.retomando = false
            // Guardado já no começo: se o app fechar no meio, a conversa continua de onde parou.
            if canal(id)?.sessao != sessao { alterar(id) { $0.sessao = sessao } }
        case .leu(let m): if let n = e.naFila.firstIndex(where: { $0.id == m }) { AreaDeTransferencia.esquecer(e.naFila.remove(at: n).anexos) }
        case .delta(let t):
            e.bruto += t
            guard !e.agendado else { return }
            e.agendado = true
            Task { try? await Task.sleep(for: .milliseconds(50)); e.agendado = false; e.parcial = e.redator.limparParcial(e.bruto) }
        case .texto(let t):
            e.bruto = ""; e.parcial = ""
            e.itens.append(ItemConversa(.claude, e.redator.limpar(t))); salvarLogo(id, e)
        case .ferramenta(let f, let nome, let resumo):
            let item = ItemConversa(.ferramenta, nome, detalhe: ResumoFerramenta.linha(resumo, e.redator), passo: f.isEmpty ? nil : f)
            e.ferramentas[f] = item.id; e.itens.append(item); salvarLogo(id, e)
        case .ferramentaFalhou(let f, let motivo):
            if let i = e.itens.firstIndex(where: { $0.id == e.ferramentas[f] }) {
                e.itens[i].detalhe = (e.itens[i].detalhe ?? "") + "\nNão deu certo: " + e.redator.limpar(motivo).prefix(600)
            }
        case .ajudanteComecou(let a, let quem): e.esperados[a] = quem
        case .ajudanteTerminou(let a):
            if !e.esperados.isEmpty { e.esperados = e.esperados.filter { $0.key != a && $0.value.chamada != a } }
        case .segundoPlano(let lista):
            let havia = !e.sozinhos.isEmpty
            e.sozinhos = lista; mudouSegundoPlano(id, e, havia: havia)
        case .ficaLigado(let c): e.ligados.insert(c)
        case .comandoComecou(let c, let chamada): 
            // O prazo era da espera por ele: solto, avisaria de novo uma hora depois.
            if e.ligados.contains(chamada) { e.ligados.insert(c); if e.comandos.remove(c) != nil, e.comandos.isEmpty { e.prazo?.cancel() } }
        case .comandos(let lista):
            let l = lista.subtracting(e.ligados); guard l != e.comandos else { return }
            e.comandos = l; e.prazo?.cancel()
            if l.isEmpty { mudouSegundoPlano(id, e, havia: true) } else { desistir(id, e, depois: Self.esperaDeComando) }
        case .permissao(let p):
            // Depois de "Parar", nada mais passa sozinho, nem o que estava liberado.
            if let modo = canal(id)?.modo, modo != .planejar, !e.pediuParar, ChromeClaude.cabe(p, em: e.sitesNoChrome) { responder(p, MensagemSaida.permitir(p.id, entrada: p.entrada), em: id); return }
            desarquivarSePreciso(id); e.pedidos.append(p); avisarNaTela(id, p.ferramenta == "AskUserQuestion" ? .pergunta : .permissao)
        case .cancelouPedido(let p): e.pedidos.removeAll { $0.id == p }
        case .controleDesconhecido: break
        case .semLogin: logado = false; conta = nil; e.semLogin = true; avisar(e, id, "Você precisa entrar na sua conta do Claude. Use o botão Entrar.")
        case .terminouTurno(_, let erro):
            // Parar é parar tudo: o que seguisse em segundo plano faria a conversa continuar sozinha logo depois.
            if e.pediuParar, !e.sozinhos.isEmpty || !e.comandos.isEmpty, let s = e.sessao { e.sessao = nil; soltar(s, de: id); devolverFila(e, id); if erro == nil { avisar(e, id, "Você parou o que ainda estava rodando.") } }
            encerrarTurno(e)
            // Uma mensagem que chegou no fim da resposta é lida em seguida, num turno novo: a conversa ainda não terminou.
            if e.comandos.isEmpty, e.naFila.contains(where: \.entregue) { e.retomando = true; e.prazo?.cancel(); desistir(id, e, depois: Self.folga) }
            Task { await lerUso() }
            let motivo: Motivo? = e.semLogin ? .conta : e.pediuParar ? nil : erro != nil ? .parou : e.ocupado ? nil : .terminou
            if let erro {
                if !e.iniciou { e.erroNaAbertura = erro }  // o motivo completo chega em .encerrou
                else if e.pediuParar { avisar(e, id, "Você parou a tarefa.") }
                else if !e.semLogin { avisar(e, id, "O Claude parou: \(erro)") }
            } else {
                logado = true
                // Entrou de novo por fora do app, pelo terminal por exemplo.
                if conta == nil { Task { await verificarLogin() } }
            }
            e.pediuParar = false; e.semLogin = false
            salvarHistorico(id)
            if e.configuracao.isEmpty { renovar(id) }
            if let motivo { avisarNaTela(id, motivo) }
        case .encerrou(let codigo, let erros):
            // Antes de soltar a sessão, que leva os ajudantes junto.
            let ocupado = e.ocupado
            e.sessao = nil
            // Processo ocioso que morreu enquanto a próxima mensagem era preparada: o envio abre outro.
            if e.trabalhando && !e.enviado { return }
            let abertura = e.erroNaAbertura
            encerrarTurno(e); e.erroNaAbertura = nil; devolverFila(e, id)
            if !e.iniciou, (erros + (abertura ?? "")).contains("No conversation found") {
                e.sumiu = true
                avisar(e, id, "O Claude não guarda mais a memória desta conversa. O histórico continua aqui, mas é preciso recomeçar.")
            } else if e.pediuParar { e.pediuParar = false; avisar(e, id, "Você parou a tarefa.") }
            else if ocupado || abertura != nil {
                avisar(e, id, "O Claude fechou no meio da tarefa (código \(codigo)). \(e.redator.limpar(abertura ?? erros).suffix(300))"); avisarNaTela(id, .parou)
            }
        }
    }
    /// Um comando que passa disto é algo que ficou ligado, e a conversa já terminou.
    static let esperaDeComando = Duration.seconds(3600)
    /// O Claude retoma logo que algo acaba. Passou disto, não vai retomar.
    static let folga = Duration.seconds(5)
    /// O relógio para com o Mac dormindo: ao acordar, a espera segue de onde estava.
    private func desistir(_ id: UUID, _ e: EstadoCanal, depois d: Duration) {
        e.prazo = Task { [weak self] in try? await Task.sleep(for: d, clock: .suspending); if !Task.isCancelled { self?.desistirDaEspera(id, e) } }
    }
    private func mudouSegundoPlano(_ id: UUID, _ e: EstadoCanal, havia: Bool) {
        guard !e.trabalhando, e.sozinhos.isEmpty, e.comandos.isEmpty else { return }
        e.pedidos = []; guard havia, !e.retomando else { return }
        e.retomando = true; e.prazo?.cancel(); desistir(id, e, depois: Self.folga)
    }
    func desistirDaEspera(_ id: UUID, _ e: EstadoCanal) {
        guard !e.comandos.isEmpty || e.retomando else { return }
        e.ligados.formUnion(e.comandos); e.comandos = []; e.retomando = false
        // No meio de um turno, o prazo que venceu era só o do comando: a fila ainda vai ser lida.
        if !e.trabalhando { let l = e.naFila.filter(\.entregue).map(\.id); if !l.isEmpty { Task { await e.sessao?.retirar(l) } }; devolverFila(e, id, soEntregues: true) }
        guard !e.ocupado else { return }
        if e.configuracao.isEmpty { renovar(id) }
        avisarNaTela(id, .terminou)
    }
    private func encerrarTurno(_ e: EstadoCanal) {
        if !e.bruto.isEmpty { e.itens.append(ItemConversa(.claude, e.redator.limpar(e.bruto))) }
        e.bruto = ""; e.parcial = ""; e.trabalhando = false; e.ferramentas = [:]; e.esperados = [:]
        // Quem segue em segundo plano ainda espera a resposta ao que pediu, até quem foi chamado por outro ajudante e não está na lista.
        e.pedidos.removeAll { $0.ajudante == nil || e.sozinhos.isEmpty && e.comandos.isEmpty }
    }
    private func avisar(_ e: EstadoCanal, _ id: UUID, _ t: String) {
        e.itens.append(ItemConversa(.aviso, e.redator.limpar(t))); salvarHistorico(id)
    }

    func recomecar(_ id: UUID) {
        alterar(id) { $0.sessao = nil; $0.origem?.sessao = nil }
        estado(id).sumiu = false; estado(id).sitesNoChrome = []
    }
    func parar(_ id: UUID) {
        let e = estado(id), s = e.sessao
        if !e.trabalhando {
            // A conversa já respondeu e só os ajudantes seguem: fecha o processo deles. A próxima mensagem reabre a mesma conversa.
            guard e.ocupado else { return }
            // Nada roda, e a mensagem ainda copiava os arquivos.
            guard let s else { return devolverFila(e, id) }
            let ajudantes = !e.sozinhos.isEmpty
            e.sessao = nil; soltar(s, de: id); devolverFila(e, id)
            avisar(e, id, ajudantes ? "Você parou os ajudantes." : "Você parou o que ainda estava rodando.")
            return
        }
        e.pediuParar = true
        let naFila = e.naFila.filter(\.entregue).map(\.id); devolverFila(e, id)
        if let c = e.saida?.copia {
            // Um arquivo do iCloud ou da rede pode segurar a cópia por muito tempo: devolve já, sem esperar por ela.
            c.cancel(); devolver(e, id); e.trabalhando = e.enviado
        }
        guard e.enviado else { return }
        Task { await s?.interromper(retirando: naFila) }
    }
    /// Fecha o processo no meio do trabalho, mesmo que ele não responda mais.
    func derrubar(_ id: UUID, _ motivo: String) {
        guard let e = carregado(id), e.ocupado, let s = e.sessao else { return }
        e.sessao = nil; encerrarTurno(e); soltar(s, de: id); devolverFila(e, id); avisar(e, id, motivo); avisarNaTela(id, .parou)
    }
    func responder(_ p: PedidoPermissao, _ r: ValorJSON, em id: UUID) {
        let e = estado(id); e.pedidos.removeAll { $0.id == p.id }
        Task { await e.sessao?.responder(p.id, r) }
    }

    /// Libera os sites deste pedido no resto da conversa, e com eles o que já estava na fila.
    func liberarSites(_ p: PedidoPermissao, em id: UUID) {
        let s = ChromeClaude.aLiberar(p); guard let modo = canal(id)?.modo, modo != .planejar, !s.isEmpty else { return }
        let e = estado(id); e.sitesNoChrome.formUnion(s)
        for q in e.pedidos where q.id == p.id || ChromeClaude.cabe(q, em: e.sitesNoChrome) { responder(q, MensagemSaida.permitir(q.id, entrada: q.entrada), em: id) }
    }

    // MARK: acessos

    static let jaNoCofre = "Já existe no cofre uma senha com esse nome, fora desta lista."
    /// Devolve nil quando a senha ficou guardada. Com `substituir` falso, nunca troca uma senha que já existe.
    func guardarAcesso(_ a: Acesso, valor: String, substituir: Bool = true) async -> String? {
        let cofre = cofre, antes = acessos
        let l = (antes.filter { $0.nome != a.nome } + [a]).sorted { $0.nome < $1.nome }
        do {
            // A lista vem antes do cofre: se o disco falhar, a senha antiga continua intacta.
            try armazem.salvar(l)
            do {
                if !valor.isEmpty {
                    let feito = try await Task.detached {
                        if substituir { try cofre.guardar(valor, nome: a.nome); return true }
                        return try cofre.adicionar(valor, nome: a.nome)
                    }.value
                    guard feito else { try armazem.salvar(antes); return Self.jaNoCofre }
                }
            } catch { try? armazem.salvar(antes); throw error }
        } catch { return error.localizedDescription }
        acessos = l
        // Com a conversa no meio de uma tarefa, a pessoa pode escrever a senha nova: já fica escondida.
        if !valor.isEmpty { for (id, e) in estados where canal(id)?.acessos.contains(a.nome) == true { e.segredos.insert(valor); e.redator = Redator(e.segredos) } }
        // Senha nova só vale depois de reabrir as sessões que a usam.
        for id in estados.keys where canal(id)?.acessos.contains(a.nome) == true { renovar(id) }
        do { try notas.espelharAcessos(l) }
        catch { aviso = "A senha foi guardada, mas a lista do Obsidian não foi atualizada: \(error.localizedDescription)" }
        return nil
    }
    func apagarAcesso(_ a: Acesso) async -> String? {
        let cofre = cofre
        do {
            try await Task.detached { try cofre.apagar(a.nome) }.value
            let l = acessos.filter { $0.nome != a.nome }
            try armazem.salvar(l); acessos = l
            for id in canais.map(\.id) { alterar(id) { $0.acessos.removeAll { $0 == a.nome } } }
            try notas.espelharAcessos(l)
            return nil
        } catch { return error.localizedDescription }
    }

    func fecharTudo() async {
        // O que já acabou não pode ficar anotado como interrompido.
        conferirRodadas()
        encerrando = true
        for e in estados.values { e.saida?.copia?.cancel(); e.naFila.forEach { $0.copia?.cancel() } }
        marketing.tarefa?.cancel(); marketing.download?.cancel()
        _ = await marketing.tarefa?.result; _ = await marketing.download?.result
        for (id, e) in estados where e.ocupado {
            encerrarTurno(e)
            avisar(e, id, "O painel foi fechado no meio desta tarefa.")
        }
        let s = estados.values.compactMap(\.sessao)
        for e in estados.values { e.sessao = nil }
        await withTaskGroup(of: Void.self) { g in for x in s { g.addTask { await x.fechar() } } }
        // Espera pouco: o cofre pode estar aguardando a pessoa autorizar, e o texto já foi mandado gravar. `encerrando` impede abrir outro Claude.
        let prazo = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < prazo, estados.values.contains(where: { $0.enviando > 0 }) { try? await Task.sleep(for: .milliseconds(20)) }
        for t in fechando.values { await t.value }
        await withCheckedContinuation { c in disco.async { c.resume() } }
    }
}

#if DEBUG
private final class CofreDemo: Cofre, @unchecked Sendable {
    private let trava = NSLock(); private var v: [String: String] = [:]
    func guardar(_ valor: String, nome: String) { trava.withLock { v[nome] = valor } }
    func adicionar(_ valor: String, nome: String) -> Bool { trava.withLock { if v[nome] != nil { return false }; v[nome] = valor; return true } }
    func ler(_ nome: String) -> String? { trava.withLock { v[nome] ?? "valor-de-mentira-\(nome)" } }
    func apagar(_ nome: String) { trava.withLock { v[nome] = nil } }
}
#endif
