import Foundation
import Testing
@testable import PainelCore

struct AgendaTestes {
    private func relogio(_ fuso: String) -> Relogio { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: fuso)!; return Relogio(c) }
    private func t(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }
    private func tarefa(_ h: Horario, feita: Int = 0) -> TarefaAgendada { TarefaAgendada(nome: "x", pedido: "y", agente: nil, pasta: "/", modo: .perguntar, horario: h, feita: feita, criada: t("2026-01-01T00:00:00Z")) }
    private let nove = Horario(.dia)

    @Test func todoDiaEmSaoPaulo() {
        let r = relogio("America/Sao_Paulo")
        #expect(r.ultima(nove, ate: t("2026-12-29T12:00:00Z"))?.chave == 20261229 && r.ultima(nove, ate: t("2026-12-29T11:59:59Z"))?.chave == 20261228)
        #expect(r.proxima(nove, depoisDe: t("2026-12-31T12:00:00Z")) == Vez(quando: t("2027-01-01T12:00:00Z"), chave: 20270101))
        // A meia-noite de 4/11/2018 não existiu lá: roda à 1:00.
        #expect(r.ultima(Horario(.dia, hora: 0), ate: t("2018-11-04T12:00:00Z")) == Vez(quando: t("2018-11-04T03:00:00Z"), chave: 20181104))
    }
    @Test func viajarNaoRepeteNemPula() {
        let feita = tarefa(nove, feita: 20261229), ny = relogio("America/New_York"), sp = relogio("America/Sao_Paulo")
        #expect(ny.vencida(feita, em: t("2026-12-29T14:30:00Z")) == nil && ny.proxima(nove, depoisDe: t("2026-12-29T14:30:00Z"), feita: 20261229)?.quando == t("2026-12-30T14:00:00Z"))
        // De Tóquio, onde já era dia 29, para São Paulo, onde ainda é 28.
        #expect(sp.vencida(feita, em: t("2026-12-29T02:00:00Z")) == nil && sp.vencida(feita, em: t("2026-12-29T13:00:00Z")) == nil && sp.proxima(nove, depoisDe: t("2026-12-29T02:00:00Z"), feita: 20261229)?.chave == 20261230)
        #expect(sp.acertada(feita, em: t("2026-12-29T02:00:00Z")) == 20261229)
    }
    @Test func horarioDeVerao() {
        let r = relogio("America/New_York")
        #expect(r.ultima(Horario(.dia, hora: 2, minuto: 30), ate: t("2026-03-08T20:00:00Z"))?.quando == t("2026-03-08T07:00:00Z"))
        let h = Horario(.dia, hora: 1, minuto: 30), v = r.ultima(h, ate: t("2026-11-01T20:00:00Z")); #expect(v?.quando == t("2026-11-01T05:30:00Z"))
        #expect(r.vencida(tarefa(h, feita: v!.chave), em: t("2026-11-01T06:30:00Z")) == nil && r.proxima(h, depoisDe: t("2026-11-01T06:30:00Z"), feita: v!.chave)?.quando == t("2026-11-02T06:30:00Z"))
        let l = ["05:00:00", "06:00:00", "07:00:00"].map { r.ultima(Horario(.hora), ate: t("2026-11-01T\($0)Z"))!.chave }; #expect(l == [l[0], l[0] + 1, l[0] + 2])
    }
    @Test func deHoraEmHora() {
        let h = Horario(.hora), r = relogio("America/Sao_Paulo"), india = relogio("Asia/Kolkata"), agora = t("2026-12-29T12:40:00Z")
        #expect(r.ultima(h, ate: agora)?.quando == t("2026-12-29T12:00:00Z") && r.proxima(h, depoisDe: agora)?.quando == t("2026-12-29T13:00:00Z"))
        // Lá a hora cheia cai na meia hora daqui.
        #expect(india.ultima(h, ate: agora)?.quando == t("2026-12-29T12:30:00Z") && india.ultima(h, ate: agora)?.chave == r.ultima(h, ate: agora)?.chave)
        let c = r.ultima(h, ate: agora)!.chave
        #expect(r.proxima(h, depoisDe: agora, feita: c + 1)?.chave == c + 2 && r.proxima(h, depoisDe: agora, feita: .max)?.chave == c + 1)
    }
    @Test func diasUteisESemana() {
        let r = relogio("America/Sao_Paulo"), sabado = t("2026-12-26T15:00:00Z"), terca = t("2026-12-29T11:00:00Z"), h = Horario(.semana, diaSemana: 3)
        #expect(r.ultima(Horario(.uteis), ate: sabado)?.chave == 20261225 && r.proxima(Horario(.uteis), depoisDe: sabado)?.chave == 20261228)
        #expect(r.ultima(h, ate: terca)?.chave == 20261222 && r.proxima(h, depoisDe: terca)?.chave == 20261229)
        #expect(r.ultima(Horario(.dia, hora: 99), ate: terca) == nil && r.proxima(Horario(.semana, diaSemana: 9), depoisDe: terca) == nil && r.ultima(Horario(.manual), ate: terca) == nil)
    }
    @Test func venceUmaVezSo() {
        let r = relogio("America/Sao_Paulo"), agora = t("2026-12-29T12:00:05Z"); var x = tarefa(nove, feita: 20261224)
        // Cinco dias com o Mac desligado contam uma vez.
        #expect(r.vencida(x, em: agora)?.chave == 20261229); x.feita = 20261229
        #expect(r.vencida(x, em: agora) == nil && r.vencida(x, em: agora.addingTimeInterval(-10)) == nil)
        // Às 8:55 espera as 9:00; às 8:20 roda a que passou.
        x.feita = 20261227; #expect(r.vencida(x, em: t("2026-12-29T11:55:00Z")) == nil && r.vencida(x, em: t("2026-12-29T11:20:00Z"))?.chave == 20261228)
        x.pausada = true; #expect(r.vencida(x, em: agora) == nil); x.pausada = false; x.horario.repete = .manual; #expect(r.vencida(x, em: agora) == nil)
        // O relógio esteve em 2099: a marca volta, sem rodar de novo.
        #expect(r.acertada(tarefa(nove, feita: 20990101), em: agora) == 20261229 && r.acertada(tarefa(nove, feita: 20261220), em: agora) == 20261220)
    }
    @Test func horaEscrita() {
        for (s, h, m) in [("9", 9, 0), ("9:30", 9, 30), ("9h30", 9, 30), ("0930", 9, 30), (" 21 h ", 21, 0), ("0:05", 0, 5), ("9h", 9, 0)] { let r = Horario.ler(s); #expect(r?.hora == h && r?.minuto == m, "\(s)") }
        for s in ["", "24:00", "9:60", "abc", "9:3", "-1", "99999", "٩:٠٠"] { #expect(Horario.ler(s) == nil, "\(s)") }
        #expect([nove, Horario(.semana), Horario(.semana, hora: 1, minuto: 5, diaSemana: 7), Horario(.uteis, hora: 18), Horario(.hora), Horario(.manual)].map(\.texto)
            == ["Todo dia às 9:00", "Toda segunda às 9:00", "Todo sábado à 1:05", "Dias úteis às 18:00", "De hora em hora", "Só quando você mandar"])
        let r = relogio("America/Sao_Paulo"), agora = t("2026-12-29T15:00:00Z")
        #expect(["2026-12-29T18:00:00Z", "2026-12-30T12:00:00Z", "2026-12-28T04:00:00Z", "2027-01-01T12:00:00Z"].map { r.dizer(t($0), agora: agora) } == ["Hoje às 15:00", "Amanhã às 9:00", "Ontem à 1:00", "Sexta, 1º de janeiro, às 9:00"])
    }
    @Test func ficaGuardada() throws {
        let raiz = PastaDeTeste.nova("agenda"), a = try Armazem(raiz: raiz); #expect(a.tarefas().isEmpty && !a.temTarefas)
        var x = tarefa(nove, feita: 3); for i in 0..<60 { x.anotar(Rodada(quando: t("2026-12-29T12:00:00Z").addingTimeInterval(Double(i)), fim: .certo)) }
        #expect(x.rodadas.count == 50 && x.rodadas[0].quando > x.rodadas[1].quando)
        let v = Vez(quando: t("2026-12-29T12:00:00Z"), chave: 9); x.pular(v); x.pular(v); #expect(x.rodadas.filter { $0.fim == .pulou }.count == 1 && x.feita == 9)
        try a.salvar([x]); #expect(a.tarefas() == [x])
        try Data("{".utf8).write(to: raiz.appending(path: "tarefas.json")); #expect(a.tarefas().isEmpty && !a.temTarefas)
        #expect(try FileManager.default.contentsOfDirectory(atPath: raiz.path).contains { $0.hasPrefix("tarefas.json.corrompido-") })
    }
    /// Só a pessoa cria tarefa: nem em "Aprovar direto" uma conversa escreve nos arquivos da Trupe.
    @Test func conversaNaoMexeNosArquivosDaTrupe() {
        let j = AmbienteClaude.ajustes(URL(filePath: "/d/anexos/X"), dados: URL(filePath: "/d"), criacao: false)
        // A pasta inteira: trocar a pasta por outra traria uma tarefa pronta, sem escrever no arquivo.
        #expect(["Edit(//d)", "Edit(//d/**)", "Edit(//d/anexos/X/**)", "Read(//d/copias-banco/**)"].allSatisfy { j.contains("\"\($0)\"") })
    }
    /// O agendador do próprio Claude Code trabalharia sozinho, sem pedido e fora da tela Tarefas agendadas.
    @Test(arguments: ModoPermissao.allCases) func soATrupeAgenda(_ m: ModoPermissao) throws {
        let casa = URL(filePath: "/Users/ana"), a = AmbienteClaude.argumentosCanal(sessao: "s", retomar: false, agente: nil, modo: m, regras: URL(filePath: "/r"), protegidos: .init(casa: casa, notas: NotasObsidian(base: casa.appending(path: "Cerebro"))))
        let i = try #require(a.firstIndex(of: "--settings")), o = try #require(try JSONSerialization.jsonObject(with: Data(a[i + 1].utf8)) as? [String: Any]), p = try #require(o["permissions"] as? [String: [String]])
        #expect(["CronCreate", "ScheduleWakeup", "RemoteTrigger", "Edit(//Users/ana/.local/share/trupe)", "Edit(//Users/ana/.local/share/trupe/**)"].allSatisfy { p["deny"]?.contains($0) == true })
        // As regras fixas valem para todas as conversas: mudar uma sempre mostra o cartão. As senhas do Mac também.
        #expect(["Edit(//Users/ana/Cerebro/Trupe/**)", "Bash(security *)", "Bash(*Painel*Claude/tarefas.json*)", "Bash(*Painel*Claude/regras*)", "Bash(*Painel*Claude/copias-banco*)"].allSatisfy { p["ask"]?.contains($0) == true })
        #expect(AmbienteClaude.variaveis(casa: casa, usuario: "ana")["CLAUDE_CODE_DISABLE_CRON"] == "1" && AmbienteClaude.terminal(casa: casa, usuario: "ana")["CLAUDE_CODE_DISABLE_CRON"] == nil)
        // Os anexos ficam na mesma pasta e são usados o tempo todo: um comando com eles não pergunta à toa.
        #expect(p["ask"]?.contains { $0.hasPrefix("Bash(*Painel*Claude") && !$0.contains(".json") && !$0.contains("regras") && !$0.contains("copias-banco") } == false)
        #expect(NotasObsidian.montarInstrucoes(regras: "", acessos: []).contains("Tarefas agendadas"))
    }
}
