import AppKit
import Network
import PainelCore
import SwiftUI

/// O que a pessoa está escrevendo no formulário. Fica no modelo para não se perder ao trocar de sala.
struct RascunhoTarefa: Equatable {
    var id: UUID?
    var nome = "", pedido = "", agente: String?
    /// O nome da pasta do projeto, dentro de Projetos, ou o caminho inteiro de uma pasta de fora. Vazio é "nenhum em especial".
    var projeto = ""
    var modo = ModoPermissao.perguntar, repete = Repeticao.dia, hora = "9:00", diaSemana = 2
    /// Nulo quando a hora escrita não existe.
    var horario: Horario? { Horario.ler(repete.temHora ? hora : "9:00").map { Horario(repete, hora: $0.hora, minuto: $0.minuto, diaSemana: diaSemana) } }
}

@MainActor @Observable final class EstadoAgenda {
    fileprivate(set) var tarefas: [TarefaAgendada]
    var aberta: UUID?
    var rascunho: RascunhoTarefa?
    /// Como o rascunho estava ao abrir: sem mudança, sair não pergunta.
    var original: RascunhoTarefa?
    var recado: String?
    /// A cena de entrada já passou para esta contagem de `visitas`.
    var vista = 0
    @ObservationIgnored fileprivate var laco: Task<Void, Never>?
    @ObservationIgnored fileprivate var ultimaOlhada: Date?
    @ObservationIgnored fileprivate var segurarAte = Date.distantPast
    /// Quanto cada pedido já esperou por uma resposta, com o Mac acordado e sem ninguém olhando.
    @ObservationIgnored fileprivate var espera: [String: TimeInterval] = [:]
    /// Há quanto tempo cada conversa em andamento trabalha, e há quanto cada terminada está parada com o processo aberto.
    @ObservationIgnored fileprivate var trabalho: [UUID: TimeInterval] = [:]
    @ObservationIgnored fileprivate var paradas: [UUID: TimeInterval] = [:]
    /// Quantas olhadas seguidas acharam a marca de uma tarefa no futuro.
    @ObservationIgnored fileprivate var adiantadas: [UUID: Int] = [:]
    @ObservationIgnored fileprivate var rede: NWPathMonitor?
    /// Trocados nos testes: se há internet e se a pessoa está na frente do Mac, com a Trupe aberta.
    @ObservationIgnored var semRede: @MainActor () -> Bool = { false }
    @ObservationIgnored var olhando: @MainActor () -> Bool = {
        // A conversa aberta numa janela fechada, ou com a pessoa longe do teclado, não está sendo vista.
        NSApp?.isActive == true && NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) } && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 600
    }
    var segurando: ProcessInfo.ActivityOptions? { atividade?.tipo }
    @ObservationIgnored fileprivate var atividade: (tipo: ProcessInfo.ActivityOptions, vale: any NSObjectProtocol)?

    init(_ t: [TarefaAgendada]) {
        tarefas = t
        // O app fechou no meio: aquela vez não volta sozinha.
        for i in tarefas.indices { for r in tarefas[i].rodadas where r.fim == nil { tarefas[i].terminar(r.id, .parou, "A Trupe fechou antes de ela terminar.") } }
    }
    func tarefa(_ id: UUID?) -> TarefaAgendada? { tarefas.first { $0.id == id } }
}

/// As tarefas agendadas: um laço olha a lista de tempos em tempos e, na hora, abre uma conversa comum sem tirar a pessoa da tela.
extension ModeloPainel {
    static let notaDaAgenda = "[SCHEDULED TASK - AUTOMATED FIRING OF A CONFIGURED PROMPT]\n(Aberta sozinha pela Trupe, na hora marcada. Ninguém está olhando agora: decida com o que você já sabe, não publique, não apague e não envie nada que o pedido não diga, não contorne uma recusa e, no fim, diga em poucas linhas o que fez e o que ficou faltando.)"
    /// Quanto uma tarefa fica parada numa dúvida antes de ouvir "não".
    static let esperaMaxima: TimeInterval = 4 * 3600
    static let semResposta = "Ninguém respondeu a tempo. Não faça isso nem dê a volta; termine o que der e conte o que ficou faltando."
    private static let porVez = 2
    /// Um trabalho que passa disso, com o Mac acordado, travou.
    static let trabalhoMaximo: TimeInterval = 6 * 3600
    /// Quanto o processo de uma tarefa que terminou fica aberto: um comando deixado em segundo plano ainda pode acabar e contar o resultado.
    static let ociosaMaxima: TimeInterval = 1800

    /// Pelo menu. Com o formulário aberto, a pessoa volta direto para o que estava escrevendo, sem a cena.
    func entrarNasTarefas() { if agenda.rascunho == nil { visitas += 1 } else { agenda.vista = visitas }; tela = .tarefas }

    var agendaAtiva: Bool { agenda.tarefas.contains { $0.ativa || $0.andamento != nil } }

    /// Só o app de verdade chama. O laço é do modelo, e não da janela: fechar a janela não para as tarefas.
    func ligarAgenda(cada: Duration = .seconds(20)) {
        guard agenda.laco == nil else { return }
        let r = NWPathMonitor(); r.start(queue: .global(qos: .utility)); agenda.rede = r; agenda.semRede = { r.currentPath.status == .unsatisfied }
        agenda.laco = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: cada); guard let self else { return }; await self.olharAgenda() }
        }
        segurarOMac()
    }
    func desligarAgenda() { agenda.laco?.cancel(); agenda.laco = nil; agenda.rede?.cancel(); agenda.rede = nil; if let a = agenda.atividade { ProcessInfo.processInfo.endActivity(a.vale); agenda.atividade = nil } }
    func olharAgenda(_ agora: Date = Date(), _ relogio: Relogio = .doMac) async {
        guard !encerrando, !saindo else { return }
        let passou = agenda.ultimaOlhada.map { agora.timeIntervalSince($0) } ?? 0
        agenda.ultimaOlhada = agora
        // O Mac dormiu ou o relógio mudou: um minuto para o Wi-Fi voltar, e para não começar num despertar curto.
        if abs(passou) > 90 { agenda.segurarAte = agora.addingTimeInterval(60) }
        conferirRodadas(passou: min(max(passou, 0), 30))
        // Um relógio que cai para 2001 ao ligar o Mac se acerta em seguida: só muda a marca se o engano durar uns dez minutos.
        let longe = agenda.tarefas.compactMap { t in let f = relogio.acertada(t, em: agora); return f == t.feita ? nil : (t.id, f) }
        agenda.adiantadas = Dictionary(uniqueKeysWithValues: longe.map { ($0.0, (agenda.adiantadas[$0.0] ?? 0) + 1) })
        let tortas = longe.filter { agenda.adiantadas[$0.0] ?? 0 >= 30 }
        if !tortas.isEmpty { mudarTarefas { l in for (id, f) in tortas { if let i = l.firstIndex(where: { $0.id == id }) { l[i].feita = f } } } }
        segurarOMac()
        // Sem internet, a vez se perderia: espera ela voltar.
        guard agora >= agenda.segurarAte, !vencidas(agora, relogio).isEmpty, !agenda.semRede() else { return }
        if logado == nil, executavel != nil { await verificarLogin() }
        // Sem conta, a tarefa continua vencida e roda uma vez depois que a pessoa entrar.
        guard logado == true, !encerrando, !saindo else { return }
        // Daqui até abrir as conversas nada espera: a lista não muda no meio.
        for (t, v) in vencidas(agora, relogio) {
            if t.andamento != nil { mudarTarefas { l in if let i = l.firstIndex(where: { $0.id == t.id }) { l[i].pular(v) } }; continue }
            // Quem espera uma resposta não ocupa vaga.
            guard agenda.tarefas.filter({ x in x.andamento?.canal.flatMap { carregado($0) }.map { $0.ocupado && $0.pedidos.isEmpty } ?? false }).count < Self.porVez, noMesmoProjeto(t) == nil else { continue }
            rodar(t.id, vez: v, agora: agora, relogio)
        }
        segurarOMac()
    }
    private func vencidas(_ agora: Date, _ r: Relogio) -> [(TarefaAgendada, Vez)] { agenda.tarefas.compactMap { t in r.vencida(t, em: agora).map { (t, $0) } }.sorted { $0.1.quando < $1.1.quando } }

    /// Outra tarefa em andamento na mesma pasta, ou numa dentro da outra: as duas mexeriam nos mesmos arquivos, mesmo que uma esteja só esperando resposta.
    /// Quem não tem projeto em especial fica em Projetos, a mãe de todas, e não conta: senão, uma pergunta sem resposta seguraria todo mundo.
    private func noMesmoProjeto(_ t: TarefaAgendada) -> TarefaAgendada? {
        func dentro(_ a: String, _ b: String) -> Bool { a == b || a.hasPrefix(b.hasSuffix("/") ? b : b + "/") }
        let geral = pastaProjetos.path
        guard t.pasta != geral else { return nil }
        return agenda.tarefas.first { $0.id != t.id && $0.andamento != nil && $0.pasta != geral && (dentro($0.pasta, t.pasta) || dentro(t.pasta, $0.pasta)) }
    }
    /// A conversa ficou como a tarefa a deixou: só o pedido, com o mesmo nome, agente e permissão.
    private func intocada(_ c: Canal, _ t: TarefaAgendada) -> Bool {
        c.arquivado == nil && c.mantido == nil && c.titulo == t.nome && c.agente == t.agente && c.modo == t.modo && podeArquivar(c) && estado(c.id).itens.filter { $0.tipo == .pessoa }.count < 2
    }

    /// Abre a conversa da tarefa. Sem `vez`, foi a pessoa que mandou.
    func rodar(_ id: UUID, vez: Vez? = nil, agora: Date = Date(), _ relogio: Relogio = .doMac) {
        guard let t = agenda.tarefa(id), t.andamento == nil, !saindo, !encerrando else { return }
        guard logado != false, executavel != nil else { agenda.recado = "Entre na sua conta do Claude antes, no fim do menu."; return }
        if vez == nil, let x = noMesmoProjeto(t) { agenda.recado = "\(Pergunta.citar(x.nome)) ainda não terminou neste projeto. Espere ela acabar, ou responda ao que ela pediu, para as duas não mexerem nos mesmos arquivos."; return }
        recarregar(); agenda.recado = nil; garantirProjetos(t.pasta)
        // A pessoa se adiantou a uma vez que ia começar: conta como ela.
        let chave = (vez ?? relogio.vencida(t, em: agora))?.chave
        var pasta = ObjCBool(false)
        let falta = !(FileManager.default.fileExists(atPath: t.pasta, isDirectory: &pasta) && pasta.boolValue) ? "A pasta dela não existe mais. Edite a tarefa e escolha outro projeto."
            : t.agente.map { a in !agentes.contains { $0.nome == a } } == true ? "O agente \(Pergunta.citar(t.agente ?? "")) não existe mais. Edite a tarefa e escolha outro." : nil
        let c = Canal(titulo: t.nome, agente: t.agente, pasta: t.pasta, modo: t.modo), anterior = t.rodadas.first { $0.canal != nil }
        // Primeiro o disco: uma queda no meio pode perder uma vez, mas nunca repetir.
        guard mudarTarefas({ l in
            guard let i = l.firstIndex(where: { $0.id == id }) else { return }
            if let chave { l[i].feita = chave }
            l[i].anotar(Rodada(quando: agora, marcada: vez?.quando, canal: falta == nil ? c.id : nil, fim: falta == nil ? nil : .parou, motivo: falta))
        }), falta == nil else { if vez == nil, let falta { agenda.recado = "\(Pergunta.citar(t.nome)) não rodou. \(falta)" }; return }
        // A conversa da vez anterior sai do menu se a pessoa não mexeu nela. Continua em Arquivadas e no histórico da tarefa.
        if let v = anterior?.canal.flatMap(canal), intocada(v, t) { arquivar(v.id, true); renovar(v.id); agenda.paradas[v.id] = nil }
        abrir(c, mensagem: t.pedido, mostrar: false, nota: vez == nil ? nil : Self.notaDaAgenda)
        segurarOMac()
    }

    /// O que aconteceu com as que estavam em andamento.
    func conferirRodadas(passou: TimeInterval = 0) {
        var fins: [(UUID, UUID, Rodada.Fim, String?)] = [], motivos: [(UUID, UUID)] = [], esperas: [String: TimeInterval] = [:]
        let olhando = agenda.olhando()
        func aVista(_ c: UUID) -> Bool { tela == .canal(c) && olhando }
        defer { agenda.espera = esperas; soltarParadas(passou, aVista) }
        for t in agenda.tarefas {
            guard let r = t.andamento, let c = r.canal else { continue }
            guard canal(c) != nil else { fins.append((t.id, r.id, .parou, "A conversa foi apagada.")); continue }
            let e = estado(c)
            if !e.ocupado, e.enviando == 0 {
                let u = e.itens.last, parou = u?.tipo == .aviso
                fins.append((t.id, r.id, parou ? .parou : .certo, parou ? u?.texto : nil)); agenda.trabalho[c] = nil; agenda.paradas[c] = 0
            } else if !e.pedidos.isEmpty {
                // Cada pedido tem o seu tempo. Com a pessoa olhando para ele, o relógio para.
                for p in e.pedidos {
                    let chave = "\(c) \(p.id)", ja = (agenda.espera[chave] ?? 0) + (aVista(c) ? 0 : passou)
                    guard ja >= Self.esperaMaxima, !aVista(c) else { esperas[chave] = ja; continue }
                    // Nunca aprova: na falta da pessoa, a resposta é não.
                    responder(p, MensagemSaida.negar(p.id, motivo: Self.semResposta), em: c)
                    if r.motivo == nil, !motivos.contains(where: { $0.1 == r.id }) { motivos.append((t.id, r.id)) }
                }
            } else {
                let ja = (agenda.trabalho[c] ?? 0) + passou; agenda.trabalho[c] = ja
                if ja >= Self.trabalhoMaximo { agenda.trabalho[c] = nil; derrubar(c, "A tarefa passou de 6 horas trabalhando, e a Trupe a parou.") }
            }
        }
        guard !fins.isEmpty || !motivos.isEmpty else { return }
        mudarTarefas { l in
            for (t, r, f, m) in fins { if let i = l.firstIndex(where: { $0.id == t }) { l[i].terminar(r, f, m) } }
            for (t, r) in motivos { if let i = l.firstIndex(where: { $0.id == t }) { l[i].explicar(r, "Pediu uma resposta, ninguém respondeu em 4 horas, e a Trupe disse não.") } }
        }
    }

    /// Uma tarefa de hora em hora deixaria um processo aberto por vez. A próxima mensagem abre a conversa de novo, de onde parou.
    private func soltarParadas(_ passou: TimeInterval, _ aVista: (UUID) -> Bool) {
        for (c, ha) in agenda.paradas {
            // A pessoa continuou a conversa: agora ela é como as outras.
            guard canal(c) != nil, let e = carregado(c), e.sessao != nil, e.itens.filter({ $0.tipo == .pessoa }).count < 2 else { agenda.paradas[c] = nil; continue }
            if e.ocupado || e.enviando > 0 || aVista(c) { agenda.paradas[c] = 0; continue }
            if ha + passou < Self.ociosaMaxima { agenda.paradas[c] = ha + passou } else { agenda.paradas[c] = nil; renovar(c) }
        }
    }

    // MARK: criar e mudar

    func novaTarefa() { let r = RascunhoTarefa(modo: modoPadrao); agenda.original = r; agenda.rascunho = r; agenda.recado = nil }
    func editarTarefa(_ id: UUID) {
        guard let t = agenda.tarefa(id) else { return }
        let dentro = pastaProjetos.path + "/", h = t.horario
        let r = RascunhoTarefa(id: id, nome: t.nome, pedido: t.pedido, agente: t.agente, projeto: t.pasta == pastaProjetos.path ? "" : t.pasta.hasPrefix(dentro) ? String(t.pasta.dropFirst(dentro.count)) : t.pasta,
                               modo: t.modo, repete: h.repete, hora: "\(h.hora):\(h.minuto < 10 ? "0" : "")\(h.minuto)", diaSemana: h.diaSemana)
        agenda.original = r; agenda.rascunho = r; agenda.recado = nil
    }
    func largarRascunho() {
        let sair: @MainActor () -> Void = { [agenda] in agenda.rascunho = nil; agenda.original = nil; agenda.recado = nil }
        if agenda.rascunho == agenda.original { return sair() }
        pergunta = Pergunta(titulo: "Descartar o que você escreveu?", texto: "Esta tarefa ainda não foi guardada.", fantasia: .despertador, acao: "Descartar", perigo: true, fazer: sair)
    }
    /// Devolve o que impede de guardar, ou nulo quando ficou guardada.
    func guardarTarefa(_ r: RascunhoTarefa, agora: Date = Date(), _ relogio: Relogio = .doMac) -> String? {
        let nome = Canal.nome(r.nome), pedido = r.pedido.trimmingCharacters(in: .whitespacesAndNewlines)
        guard r.nome.contains(where: { !$0.isWhitespace }) else { return "Dê um nome para a tarefa." }
        guard !pedido.isEmpty else { return "Escreva o que ela deve fazer." }
        guard let horario = r.horario else { return "Escreva a hora assim: 9:00." }
        // O pedido fica num arquivo e vai para o Claude toda vez.
        guard Segredos.esconder(pedido) == pedido, Segredos.esconder(r.nome) == r.nome else { return "O nome ou o pedido parece ter uma senha ou chave. Tire antes de guardar." }
        let pasta = (r.projeto.isEmpty ? pastaProjetos : r.projeto.hasPrefix("/") ? URL(filePath: r.projeto) : pastaProjetos.appending(path: r.projeto)).path
        // Nada do que já passou dispara agora.
        let feita = relogio.ultima(horario, ate: agora)?.chave ?? 0
        guard mudarTarefas({ l in
            if let i = l.firstIndex(where: { $0.id == r.id }) {
                if l[i].horario != horario { l[i].feita = feita }
                l[i].nome = nome; l[i].pedido = pedido; l[i].agente = r.agente; l[i].pasta = pasta; l[i].modo = r.modo; l[i].horario = horario
            } else { l.insert(TarefaAgendada(nome: nome, pedido: pedido, agente: r.agente, pasta: pasta, modo: r.modo, horario: horario, feita: feita, criada: agora), at: 0) }
        }) else { return agenda.recado }
        agenda.rascunho = nil; agenda.original = nil; agenda.recado = nil; segurarOMac()
        return nil
    }
    func pausar(_ id: UUID, _ sim: Bool, agora: Date = Date(), _ relogio: Relogio = .doMac) {
        mudarTarefas { l in
            guard let i = l.firstIndex(where: { $0.id == id }) else { return }
            l[i].pausada = sim
            // O que passou durante a pausa não roda.
            if !sim { l[i].feita = relogio.ultima(l[i].horario, ate: agora)?.chave ?? l[i].feita }
        }
        segurarOMac()
    }
    func pedirExclusao(_ id: UUID) {
        guard let t = agenda.tarefa(id) else { return }
        pergunta = Pergunta(titulo: "Excluir a tarefa?", texto: "\(Pergunta.citar(t.nome)) para de rodar. As conversas que ela já abriu continuam." + (t.andamento == nil ? "" : " A que está rodando agora segue até o fim."), fantasia: .despertador, acao: "Excluir", perigo: true) { [self] in
            if mudarTarefas({ $0.removeAll { $0.id == id } }) { if agenda.aberta == id { agenda.aberta = nil }; if agenda.rascunho?.id == id { agenda.rascunho = nil; agenda.original = nil } }
            segurarOMac()
        }
    }
    /// "Aprovar direto" ou "Perguntar antes" para todas as conversas vale também para as que as tarefas vão abrir.
    func mudarModoDasTarefas(_ modo: ModoPermissao) { if agenda.tarefas.contains(where: { $0.modo != modo && $0.modo != .planejar }) { mudarTarefas { l in for i in l.indices where l[i].modo != .planejar { l[i].modo = modo } } } }

    /// Copia, grava e só então troca: o que está na tela é sempre o que está no disco.
    @discardableResult private func mudarTarefas(_ f: (inout [TarefaAgendada]) -> Void) -> Bool {
        var l = agenda.tarefas; f(&l)
        do { try armazem.salvar(l) } catch { agenda.recado = "Não consegui guardar as tarefas: \(error.localizedDescription)"; return false }
        agenda.tarefas = l; return true
    }
    /// Com a janela escondida, o macOS atrasaria o laço. E, enquanto uma tarefa trabalha, o Mac não dorme sozinho.
    private func segurarOMac() {
        guard agenda.laco != nil || agenda.atividade != nil else { return }
        let trabalhando = agenda.tarefas.contains { $0.andamento?.canal.flatMap { carregado($0) }.map { $0.ocupado && $0.pedidos.isEmpty } ?? false }
        let quero: ProcessInfo.ActivityOptions? = trabalhando ? .userInitiated : agendaAtiva ? .userInitiatedAllowingIdleSystemSleep : nil
        guard quero != agenda.atividade?.tipo else { return }
        if let a = agenda.atividade { ProcessInfo.processInfo.endActivity(a.vale) }
        agenda.atividade = quero.map { ($0, ProcessInfo.processInfo.beginActivity(options: $0, reason: "Tarefas agendadas da Trupe")) }
    }

    // MARK: menu

    enum SituacaoTarefa { case espera, rodando, parou, comecando, ativa, pausada, manual }
    func situacao(_ t: TarefaAgendada, _ agora: Date = Date(), _ relogio: Relogio = .doMac) -> SituacaoTarefa {
        if let c = t.andamento?.canal { return carregado(c)?.pedidos.isEmpty == false ? .espera : .rodando }
        if t.pausada { return .pausada }
        if relogio.vencida(t, em: agora) != nil { return .comecando }
        if t.rodadas.first?.fim == .parou { return .parou }
        return t.horario.repete == .manual ? .manual : .ativa
    }
    var avisoAgenda: (texto: String, cor: Color?) {
        let l = agenda.tarefas.map { situacao($0) }, n = l.filter { $0 == .rodando }.count, a = agenda.tarefas.filter(\.ativa).count
        if l.contains(.espera) { return ("Precisa de você", Tema.amarelo) }
        if n > 0 { return (n == 1 ? "Rodando 1 tarefa" : "Rodando \(n) tarefas", Tema.laranja) }
        return (a == 0 ? "Nada agendado" : a == 1 ? "1 tarefa ativa" : "\(a) tarefas ativas", nil)
    }
}
