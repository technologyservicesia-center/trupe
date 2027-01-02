import AppKit
import PainelCore
import SwiftUI

/// Rodar uma rota do projeto: o endereço do sistema, o que enviar e a resposta. Só o endereço e o nome da senha vão para o disco.
@MainActor @Observable final class EstadoRotas {
    /// `resposta` só existe na tela estreita: na larga, ela fica ao lado do pedido.
    enum Aba { case rodar, resposta, codigo }
    struct Linha: Identifiable, Equatable { let id = UUID(); var nome = "", valor = "" }
    struct Rascunho: Equatable { var metodo: String, valores: [Int: String] = [:], parametros: [Linha] = [], cabecalhos: [Linha] = [], corpo = "", json = true }
    struct Chegada { let pedido: PedidoRota, codigo: Int, vaiPara: URL?, senhaNoEndereco: Bool, lida: RespostaLida }
    enum Fim { case chegou(Chegada), falhou(String) }

    let pasta: URL
    @ObservationIgnored private let motores: EstadoFerramentas.Motores
    init(_ pasta: URL, _ m: EstadoFerramentas.Motores) { self.pasta = pasta; motores = m }

    var aba = Aba.rodar
    /// A rota à mostra. Sem a linha do arquivo: a lista é relida o tempo todo, e o que foi digitado sumiria a cada mudança no código.
    private(set) var chave: String?
    static func chave(_ r: RotaApi) -> String { "\(r.metodo ?? "") \(r.caminho)" }
    func mostrar(_ r: RotaApi) {
        let k = Self.chave(r); guard chave != k else { return }
        chave = k; if aba == .resposta, fins[k] == nil, andando[k] == nil { aba = .rodar }
    }

    // MARK: para onde

    /// Só o que a pessoa escreve ou clica. O projeto apenas sugere um número de porta.
    var endereco = "" {
        didSet {
            guard endereco != oldValue else { return }
            recados = [:]; senhaSaiu = false
            // A senha é do endereço para o qual foi escolhida.
            if let a = acesso, let s = sistema, s.origem != a.origem { acesso = nil; senhaSaiu = true }
        }
    }
    var sistema: EnderecoSistema? { try? EnderecoSistema(lendo: endereco) }
    private(set) var acesso: AcessoRota?
    /// O endereço mudou, e a senha que estava escolhida deixou de valer.
    private(set) var senhaSaiu = false
    func escolher(_ nome: String?) {
        senhaSaiu = false; recados = [:]
        acesso = nome.flatMap { n in sistema.map { AcessoRota(nome: n, cabecalho: acesso?.cabecalho ?? "Authorization", comeco: acesso?.comeco ?? "Bearer ", origem: $0.origem) } }
    }
    func ajustarSenha(cabecalho: String? = nil, comeco: String? = nil) { if let a = acesso { acesso = AcessoRota(nome: a.nome, cabecalho: cabecalho ?? a.cabecalho, comeco: comeco ?? a.comeco, origem: a.origem); recados = [:] } }
    /// As senhas que a pessoa já deixou ir para cada endereço, desde que a Trupe abriu.
    @ObservationIgnored private var liberadas: Set<String> = []
    func liberou(_ a: AcessoRota) -> Bool { liberadas.contains("\(a.nome) \(a.origem)") }
    fileprivate func liberar(_ a: AcessoRota) { liberadas.insert("\(a.nome) \(a.origem)") }
    @ObservationIgnored fileprivate var lembrado = false
    fileprivate func lembrar(_ a: AjustesRotas, _ senhas: [Acesso]) { lembrado = true; endereco = a.endereco?.texto ?? ""; acesso = a.acesso.flatMap { x in senhas.contains { $0.nome == x.nome } ? x : nil } }

    // MARK: o que enviar

    private var rascunhos: [String: Rascunho] = [:]
    func rascunho(_ r: RotaApi) -> Rascunho { rascunhos[Self.chave(r)] ?? Rascunho(metodo: r.metodo.flatMap { PedidoRota.metodos.contains($0) ? $0 : nil } ?? "GET") }
    func mudar(_ r: RotaApi, _ f: (inout Rascunho) -> Void) { var x = rascunho(r); f(&x); rascunhos[Self.chave(r)] = x; recados[Self.chave(r)] = nil }
    func url(_ r: RotaApi) throws -> URL {
        let x = rascunho(r)
        return try EnderecoSistema(lendo: endereco).url(CaminhoRota.ler(r.caminho).montar(x.valores), x.parametros.filter { !$0.nome.isEmpty }.map { ($0.nome, $0.valor) })
    }
    func pedido(_ r: RotaApi) throws -> PedidoRota {
        let x = rascunho(r), u = try url(r)
        var c = x.cabecalhos.filter { !($0.nome.isEmpty && $0.valor.isEmpty) }.map { PedidoRota.Cabecalho($0.nome.trimmingCharacters(in: .whitespaces), $0.valor) }
        let corpo = PedidoRota.soLe(x.metodo) || x.corpo.isEmpty ? nil : x.corpo
        if corpo != nil, !c.contains(where: { $0.nome.lowercased() == "content-type" }) { c.append(.init("Content-Type", x.json ? "application/json" : "text/plain; charset=utf-8")) }
        return try PedidoRota(metodo: x.metodo, url: u, cabecalhos: c, corpo: corpo, acesso: acesso)
    }

    // MARK: o que voltou

    private(set) var fins: [String: Fim] = [:]
    private(set) var andando: [String: Task<Void, Never>] = [:]
    /// O que falta para rodar, em palavras simples.
    private(set) var recados: [String: String] = [:]
    fileprivate func avisar(_ k: String, _ t: String) { recados[k] = t; if aba == .resposta { aba = .rodar } }
    fileprivate func comecar(_ k: String, _ f: @escaping @MainActor () async -> Fim) {
        guard andando[k] == nil else { return }
        recados[k] = nil; fins[k] = nil; if chave == k { aba = .resposta }
        andando[k] = Task { let r = await f(); fins[k] = r; andando[k] = nil }
    }
    func cancelar(_ k: String) { andando[k]?.cancel() }
}

extension ModeloPainel {
    func lembrarRotas(_ e: EstadoRotas) { if !e.lembrado { e.lembrar(armazem.rotas()[e.pasta.path] ?? AjustesRotas(), acessos) } }
    /// Um endereço pela metade não troca o que estava guardado.
    func guardarRotas(_ e: EstadoRotas) {
        let s = e.sistema; guard e.lembrado, s != nil || e.endereco.isEmpty else { return }
        var todas = armazem.rotas(); let a = AjustesRotas(endereco: s, acesso: s == nil ? nil : e.acesso)
        guard todas[e.pasta.path] ?? AjustesRotas() != a else { return }
        // Se não der para guardar, a pessoa só escreve o endereço de novo na próxima vez.
        todas[e.pasta.path] = a; try? armazem.salvar(todas)
    }

    func rodarRota(_ r: RotaApi, em e: EstadoRotas) {
        let k = EstadoRotas.chave(r); guard e.andando[k] == nil else { return }
        do { let p = try e.pedido(r); guardarRotas(e); mandar(p, k, e) } catch { e.avisar(k, error.localizedDescription) }
    }
    /// A pessoa viu para onde o sistema mandou ir e clicou em seguir.
    func seguirRota(_ k: String, em e: EstadoRotas) {
        guard case .chegou(let c)? = e.fins[k], let u = c.vaiPara else { return }
        // O endereço traz a senha escrita: seguir a mandaria a quem o sistema escolheu, e ela apareceria na tela.
        guard !c.senhaNoEndereco else { aviso = "O endereço para onde o sistema mandou ir tem a sua senha escrita nele. Por segurança, a Trupe não segue."; return }
        do { mandar(try c.pedido.seguindo(u, codigo: c.codigo), k, e) } catch { aviso = error.localizedDescription }
    }

    /// Ler vai direto. O que pode mudar algo pergunta sempre, e uma senha pergunta na primeira vez em que vai para um endereço.
    private func mandar(_ p: PedidoRota, _ k: String, _ e: EstadoRotas) {
        let nova = p.acesso.map { !e.liberou($0) } ?? false
        guard p.muda || nova else { return enviar(p, k, e) }
        var t: [String] = []
        if p.muda { t.append(p.metodo == "DELETE" ? "DELETE costuma apagar dados, e daqui não dá para desfazer." : "\(p.metodo) pode criar ou mudar dados no sistema.") }
        t.append(p.sistema.local ? "O pedido vai para o sistema que está neste Mac." : p.muda ? "Este sistema não está neste Mac: o que mudar lá vale para todo mundo que usa." : "O pedido vai para um site, e não para este Mac.")
        if let a = p.acesso { t.append("A senha \(a.nome) vai junto\(nova ? ", pela primeira vez para este endereço" : "")." + (nova && p.sistema.local ? " O programa que atende nesse endereço passa a conhecê-la." : "")) }
        // `p` já está pronto: o que aparece aqui é o que vai, mesmo que a tela mude por trás.
        pergunta = Pergunta(titulo: p.muda ? "Rodar \(p.metodo)?" : "Enviar a senha?", texto: t.joined(separator: " "), trecho: Self.conferir(p), fantasia: .programador, destinos: [(p.sistema.lugar, p.sistema.local ? "Neste Mac" : "Na internet")], corte: .head,
                            acao: p.muda ? "Rodar" : "Enviar", perigo: p.metodo == "DELETE" || !p.sistema.local || nova) { [self] in if let a = p.acesso { e.liberar(a) }; enviar(p, k, e) }
    }
    /// O pedido inteiro, com o lugar da senha marcado e nada invisível.
    static func conferir(_ p: PedidoRota) -> String {
        let c = p.cabecalhos.map { "\($0.nome): \($0.valor)" } + (p.acesso.map { ["\($0.cabecalho): \($0.comeco)••• (\($0.nome))"] } ?? [])
        return ResumoFerramenta.visivel(["\(p.metodo) \(p.url.absoluteString)", c.joined(separator: "\n"), p.corpo ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")).0
    }
    nonisolated static func leva(_ u: URL?, _ segredo: String?) -> Bool {
        guard let t = u?.absoluteString, let segredo else { return false }
        // O "+" vale um espaço quando vem escrito assim, e é ele mesmo quando vem como "%2B".
        let r = Redator([segredo]); var camada = t
        // Um endereço dentro de outro vem codificado duas vezes.
        for _ in 0..<4 {
            if [camada, Self.semPorcento(camada.replacingOccurrences(of: "+", with: " "))].contains(where: { r.limpar($0) != $0 }) { return true }
            let dentro = Self.semPorcento(camada); if dentro == camada { break }; camada = dentro
        }
        return false
    }
    /// Letra por letra: com um "%E9" solto em qualquer parte, o do sistema desistiria do endereço inteiro.
    nonisolated private static func semPorcento(_ t: String) -> String {
        let b = Array(t.utf8); var r: [UInt8] = [], i = 0
        while i < b.count {
            if b[i] == 37, i + 2 < b.count, let v = UInt8(String(decoding: b[(i + 1)...(i + 2)], as: UTF8.self), radix: 16) { r.append(v); i += 3 } else { r.append(b[i]); i += 1 }
        }
        return String(decoding: r, as: UTF8.self)
    }
    private func enviar(_ p: PedidoRota, _ k: String, _ e: EstadoRotas) {
        let cofre = cofre
        e.comecar(k) {
            do {
                // O cofre pode esperar a pessoa autorizar: fora da tela.
                let segredo = try await Task.detached { try p.acesso.flatMap { try cofre.ler($0.nome) } }.value
                let r = try await ClienteRota().rodar(p, segredo: segredo)
                return .chegou(.init(pedido: p, codigo: r.codigo, vaiPara: r.vaiPara, senhaNoEndereco: Self.leva(r.vaiPara, segredo), lida: await foraDaTela(.userInitiated) { RespostaLida(r, metodo: p.metodo, escondendo: segredo) }))
            } catch is CancellationError { return .falhou(p.muda ? "Você cancelou. O sistema pode já ter recebido o pedido." : "Você cancelou.") } catch { return .falhou(error.localizedDescription) }
        }
    }
}

// MARK: o pedido

struct FormularioRota: View {
    let rota: RotaApi, estado: EstadoRotas, portas: [Int]
    @Environment(ModeloPainel.self) private var m

    var body: some View {
        let x = estado.rascunho(rota)
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    endereco
                    metodo(x)
                    partes(x)
                    linhas("Parâmetros", "parâmetro", x.parametros, \.parametros)
                    linhas("Cabeçalhos", "cabeçalho", x.cabecalhos, \.cabecalhos)
                    senha
                    if !PedidoRota.soLe(x.metodo) { corpo(x) }
                }.padding(14).frame(minHeight: g.size.height, alignment: .top)
            }.rolagemLimpa(Tema.painel)
        }.caixaPixel()
    }

    // MARK: para onde

    private var endereco: some View {
        let lido = Result { try EnderecoSistema(lendo: estado.endereco) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                nome("Endereço do sistema"); Spacer(minLength: 0)
                if case .success(let s) = lido { Text(s.local ? "Neste Mac" : "Na internet: \(s.lugar)").font(Tema.corpo(11).weight(.semibold)).foregroundStyle(s.local ? Tema.verde : Tema.amarelo).lineLimit(1).truncationMode(.head).help(s.lugar) }
            }
            campo("Endereço do sistema", Binding(get: { estado.endereco }, set: { estado.endereco = $0 }), "Ex.: localhost:3000")
            if estado.endereco.isEmpty {
                if !portas.isEmpty { HStack(spacing: 8) { ForEach(portas, id: \.self) { p in let u = PortaLocal.endereco(p); Button("Usar localhost:\(String(p))") { estado.endereco = u.absoluteString }.buttonStyle(BotaoPixel()).fixedSize().help("Uma porta que o Docker deste projeto abre") } } }
            } else if case .failure(let e) = lido { nota(e.localizedDescription, Tema.vermelho) }
        }
    }
    private func metodo(_ x: EstadoRotas.Rascunho) -> some View {
        let u = Result { try estado.url(rota) }
        return VStack(alignment: .leading, spacing: 6) {
            nome("Método")
            HStack(spacing: 12) {
                SeletorPixel(rotulo: "Método", valor: x.metodo) { fechar in ForEach(PedidoRota.metodos, id: \.self) { t in ItemMenu(t, marcado: t == x.metodo) { estado.mudar(rota) { $0.metodo = t }; fechar() } } }.frame(width: 124)
                Group { switch u { case .success(let u): Text(u.absoluteString).textSelection(.enabled).help(u.absoluteString); case .failure(let e): Text(estado.sistema == nil ? ResumoFerramenta.visivel(rota.caminho).0 : e.localizedDescription) } }
                    .font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(2).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    @ViewBuilder private func partes(_ x: EstadoRotas.Rascunho) -> some View {
        let l = CaminhoRota.ler(rota.caminho).partes.enumerated().compactMap { i, p -> (id: Int, nome: String, dica: String)? in
            switch p { case .fixa: nil; case .comeco: (i, "Começo", "O que vem antes. Pode ficar vazio"); case .variavel(let n, _, let vazio): (i, n, vazio ? "Pode ficar vazio" : "Preencha") }
        }
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                nome("Partes do endereço")
                ForEach(Array(l.enumerated()), id: \.element.id) { n, p in
                    // Dois asteriscos no mesmo caminho: o primeiro e o segundo.
                    let rotulo = l.count(where: { $0.nome == p.nome }) > 1 ? "\(n + 1)º \(p.nome)" : p.nome
                    HStack(spacing: 10) {
                        Text(rotulo).font(Tema.corpo(12)).foregroundStyle(Tema.laranja).lineLimit(1).truncationMode(.middle).frame(width: 90, alignment: .leading).help(rotulo)
                        campo(rotulo, Binding(get: { estado.rascunho(rota).valores[p.id] ?? "" }, set: { v in estado.mudar(rota) { $0.valores[p.id] = v } }), p.dica)
                    }
                }
            }
        }
    }

    // MARK: o que vai junto

    private func linhas(_ titulo: String, _ um: String, _ l: [EstadoRotas.Linha], _ onde: WritableKeyPath<EstadoRotas.Rascunho, [EstadoRotas.Linha]>) -> some View {
        func texto(_ id: UUID, _ k: WritableKeyPath<EstadoRotas.Linha, String>) -> Binding<String> {
            Binding(get: { estado.rascunho(rota)[keyPath: onde].first { $0.id == id }?[keyPath: k] ?? "" }, set: { v in estado.mudar(rota) { r in if let i = r[keyPath: onde].firstIndex(where: { $0.id == id }) { r[keyPath: onde][i][keyPath: k] = v } } })
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                nome(titulo); if l.isEmpty { nota("nenhum") }; Spacer(minLength: 0)
                BotaoIcone(icone: .mais, nome: "Incluir \(um)") { estado.mudar(rota) { $0[keyPath: onde].append(.init()) } }.frame(height: 20)
            }
            ForEach(l) { x in
                HStack(spacing: 8) {
                    campo("Nome do \(um)", texto(x.id, \.nome), "Nome").frame(maxWidth: 170); campo("Valor do \(um)", texto(x.id, \.valor), "Valor")
                    BotaoIcone(icone: .lixeira, nome: "Tirar \(um)") { estado.mudar(rota) { $0[keyPath: onde].removeAll { $0.id == x.id } } }
                }
            }
        }
    }
    private var senha: some View {
        VStack(alignment: .leading, spacing: 6) {
            nome("Senha do cofre")
            if m.acessos.isEmpty { nota("Nenhuma senha guardada. Para usar uma, guarde em Cérebro e acessos.") }
            else {
                SeletorPixel(rotulo: "Senha do cofre", valor: estado.acesso?.nome ?? "Nenhuma") { fechar in
                    OpcoesRolando(quantas: m.acessos.count + 1) {
                        ItemMenu("Nenhuma", marcado: estado.acesso == nil) { estado.escolher(nil); fechar() }
                        ForEach(m.acessos) { a in ItemMenu(a.nome, marcado: a.nome == estado.acesso?.nome) { estado.escolher(a.nome); fechar() }.help("\(a.nome) \(a.descricao)") }
                    }
                }.disabled(estado.sistema == nil).opacity(estado.sistema == nil ? 0.5 : 1)
                if let a = estado.acesso {
                    HStack(spacing: 8) {
                        campo("Cabeçalho da senha", Binding(get: { a.cabecalho }, set: { estado.ajustarSenha(cabecalho: $0) }), "Cabeçalho")
                        campo("O que vem antes da senha", Binding(get: { a.comeco }, set: { estado.ajustarSenha(comeco: $0) }), "Nada antes").frame(maxWidth: 130)
                    }
                    nota("Vai no cabeçalho acima, só para \(a.origem).")
                } else if estado.sistema == nil { nota("Escreva o endereço primeiro: a senha vale só para ele.") }
                else if estado.senhaSaiu { nota("O endereço mudou, e a senha era do outro. Escolha de novo se quiser enviar.", Tema.amarelo) }
            }
        }
    }
    private func corpo(_ x: EstadoRotas.Rascunho) -> some View {
        let torto = x.json && !x.corpo.isEmpty && !JSONArrumado.vale(x.corpo)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                nome("Corpo"); Spacer(minLength: 0)
                ForEach([true, false], id: \.self) { j in AbaRota(j ? "JSON" : "Texto", ativa: x.json == j) { estado.mudar(rota) { $0.json = j } } }
            }
            TextEditor(text: Binding(get: { estado.rascunho(rota).corpo }, set: { v in estado.mudar(rota) { $0.corpo = v } })).rolagemLimpa(Tema.fundo, editor: true).scrollContentBackground(.hidden).font(Tema.corpo(12)).padding(8)
                .frame(maxWidth: .infinity, minHeight: 130, maxHeight: .infinity).caixaPixel(Tema.fundo, degrau: 3).accessibilityLabel("Corpo do pedido")
            if torto { nota("Há algo errado neste JSON, como uma vírgula ou aspas fora do lugar. Dá para enviar assim mesmo.", Tema.amarelo) }
        }
    }

    // MARK: peças

    private func nome(_ t: String) -> some View { Text(t).font(Tema.corpo(12).weight(.semibold)).lineLimit(1).fixedSize() }
    private func nota(_ t: String, _ cor: Color = Tema.apagado) -> some View { Text(t).font(Tema.corpo(11)).foregroundStyle(cor).fixedSize(horizontal: false, vertical: true) }
    private func campo(_ nome: String, _ t: Binding<String>, _ dica: String) -> some View {
        TextField(nome, text: t, prompt: Text(dica).foregroundStyle(Tema.apagado)).textFieldStyle(.plain).font(Tema.corpo(12)).lineLimit(1).padding(9).caixaPixel(Tema.fundo, degrau: 3)
    }
}

/// O botão de rodar e o que falta para isso.
struct BarraRodar: View {
    let rota: RotaApi, estado: EstadoRotas
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        let k = EstadoRotas.chave(rota)
        HStack(spacing: 12) {
            if estado.andando[k] != nil {
                Button("Cancelar") { estado.cancelar(k) }.buttonStyle(BotaoPixel()).fixedSize()
                Text("Esperando a resposta…").foregroundStyle(Tema.laranja).lineLimit(1)
            } else {
                Button("Rodar") { m.rodarRota(rota, em: estado) }.buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).fixedSize()
                if let r = estado.recados[k] { Text(r).font(Tema.corpo(12)).foregroundStyle(Tema.vermelho).lineLimit(3).fixedSize(horizontal: false, vertical: true) }
            }
        }.frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
    }
}

struct AbaRota: View {
    let nome: String, ativa: Bool, acao: () -> Void
    init(_ nome: String, ativa: Bool, acao: @escaping () -> Void) { self.nome = nome; self.ativa = ativa; self.acao = acao }
    var body: some View {
        Button(action: acao) {
            Text(nome).font(Tema.corpo(12).weight(.semibold)).foregroundStyle(ativa ? Tema.sobreCor : Tema.apagado).padding(.horizontal, 12).padding(.vertical, 6)
                .background(FormaPixel(degrau: 3).fill(ativa ? Tema.laranja : Tema.painel)).overlay(FormaPixel(degrau: 3).stroke(ativa ? Tema.laranja : Tema.linha, lineWidth: 2)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(nome).accessibilityAddTraits(ativa ? .isSelected : [])
    }
}

// MARK: a resposta

struct RespostaRotaView: View {
    let rota: RotaApi, estado: EstadoRotas
    @Environment(ModeloPainel.self) private var m
    @State private var copiou = false
    var body: some View {
        let k = EstadoRotas.chave(rota)
        Group {
            if estado.andando[k] != nil { parado("Esperando a resposta…", .pensando) }
            else {
                switch estado.fins[k] {
                case nil: parado("A resposta aparece aqui depois de rodar.")
                case .falhou(let t)?: parado(t)
                case .chegou(let c)?: chegou(c, k)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func parado(_ t: String, _ h: Humor = .parado) -> some View {
        VStack(spacing: 18) { Bichinho(fantasia: .programador, humor: h, ponto: 6); Text(t).foregroundStyle(Tema.apagado).multilineTextAlignment(.center).textSelection(.enabled).frame(maxWidth: 420) }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).caixaPixel(Tema.fundo)
    }
    private func chegou(_ c: EstadoRotas.Chegada, _ k: String) -> some View {
        let onde = "\(c.pedido.metodo) \(c.pedido.url.absoluteString)"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(String(c.codigo)).font(Tema.corpo(22).weight(.bold)).foregroundStyle(c.codigo < 300 ? Tema.verde : c.codigo < 400 ? Tema.amarelo : Tema.vermelho).fixedSize()
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.lida.explicacao).fontWeight(.semibold).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(c.lida.medidas).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if let t = c.lida.copia { Button(copiou ? "Copiado" : "Copiar") { copiar(t) }.buttonStyle(BotaoPixel()).fixedSize() }
            }.frame(minHeight: 36)
            Text(onde).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(onde)
            if let u = c.lida.vaiPara {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) { Text("O sistema mandou ir para:").font(Tema.corpo(12)); Text(u).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(2).truncationMode(.middle).textSelection(.enabled).help(u) }.frame(maxWidth: .infinity, alignment: .leading)
                    Button("Seguir") { m.seguirRota(k, em: estado) }.buttonStyle(BotaoPixel()).fixedSize().help("Faz um pedido novo nesse endereço. Se for outro site, a senha não vai junto")
                }.padding(12).caixaPixel(borda: Tema.amarelo)
            }
            CodigoEmLinhas(partes: [c.lida.corpo, c.lida.cabecalhos]).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private func copiar(_ t: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
        copiou = true; Task { try? await Task.sleep(for: .seconds(2)); copiou = false }
    }
}
