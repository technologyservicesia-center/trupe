import AppKit
import PainelCore
import SwiftUI

/// Uma pasta que a pessoa pode abrir na sala Código.
struct ProjetoCodigo: Identifiable, Equatable, Sendable {
    let nome: String, pasta: URL
    var id: String { pasta.path }
    /// Uma por pasta de verdade, mesmo que o caminho venha escrito de outro jeito. Saem as que não existem mais, a pasta pessoal e a raiz do disco.
    static func juntar(_ todas: [ProjetoCodigo], casa: URL) -> [ProjetoCodigo] {
        func numero(_ u: URL) -> String? {
            var s = stat(); guard stat(u.path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR else { return nil }
            return "\(s.st_dev) \(s.st_ino)"
        }
        var vistas = Set([casa, URL(filePath: "/")].compactMap(numero))
        return todas.filter { p in numero(p.pasta).map { vistas.insert($0).inserted } ?? false }
            .sorted { let o = $0.nome.localizedStandardCompare($1.nome); return o == .orderedSame ? $0.id < $1.id : o == .orderedAscending }
    }
}

/// O bastante para saber que um arquivo mudou sem precisar lê-lo.
struct Assinatura: Equatable, Sendable {
    private let numero: UInt64, tamanho: Int64, segundos: Int, fracao: Int
    let modo: mode_t
    init?(_ u: URL) {
        var s = stat(); guard stat(u.path, &s) == 0 else { return nil }
        numero = s.st_ino; tamanho = s.st_size; segundos = s.st_mtimespec.tv_sec; fracao = s.st_mtimespec.tv_nsec; modo = s.st_mode
    }
}

// MARK: um arquivo aberto

/// Guarda o próprio editor: o cursor, a rolagem e o ⌘Z continuam ao trocar de aba, de projeto ou de tela.
@MainActor @Observable final class Documento: Identifiable {
    enum Conteudo { case texto(CaixaEditor), imagem, cartao(String) }
    enum Conflito: Equatable { case mudou(TextoLido), sumiu, naoAbre(String) }
    enum Leitura: Sendable { case texto(TextoLido), imagem, cartao(String), sumiu }

    let id = UUID()
    private(set) var arquivo: URL
    /// Caminho dentro do projeto.
    private(set) var lugar: String
    private(set) var linguagem: Linguagem
    private(set) var conteudo: Conteudo
    /// O que está no disco, até onde se sabe.
    private(set) var lido: TextoLido?
    /// A pessoa escreveu algo que ainda não está no disco.
    private(set) var sujo = false
    private(set) var conflito: Conflito?
    private(set) var salvando = false
    /// De antes da última leitura: outra mudança no meio dela ainda é percebida. Nula, manda ler de novo.
    fileprivate(set) var assinatura: Assinatura?
    /// Para recriar o arquivo com as mesmas permissões.
    @ObservationIgnored private var modo: mode_t = 0o644
    /// Muda quando o que se sabe do disco muda: uma leitura começada antes disso não vale mais.
    @ObservationIgnored fileprivate var vez = 0

    var nome: String { arquivo.lastPathComponent }
    var caixa: CaixaEditor? { if case .texto(let c) = conteudo { c } else { nil } }

    /// A pessoa confirmou que quer ver um arquivo de senha.
    @ObservationIgnored private(set) var aceito: Bool

    init(_ arquivo: URL, lugar: String, leitura: Leitura, assinatura: Assinatura?, aceito: Bool) {
        self.aceito = aceito; self.arquivo = arquivo; self.lugar = lugar; self.assinatura = assinatura
        if let a = assinatura { modo = a.modo }
        switch leitura {
        case .texto(let t):
            let l = Linguagem(arquivo: arquivo.lastPathComponent, inicio: t.texto); linguagem = l; lido = t
            conteudo = .texto(CaixaEditor(t.texto, linguagem: l, soLeitura: t.soLeitura))
        case .imagem: linguagem = .nenhuma; conteudo = .imagem
        case .cartao(let motivo): linguagem = .nenhuma; conteudo = .cartao(motivo)
        case .sumiu: linguagem = .nenhuma; conteudo = .cartao(ErroArquivo.sumiu.localizedDescription)
        }
        ouvir()
    }

    private nonisolated static let imagens: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "bmp", "ico", "icns"]
    /// Demora com arquivo grande: rode fora da thread principal.
    /// O nome na árvore pode ser um atalho que depois passou a levar a um arquivo de senha: sem o clique da pessoa, ele não aparece.
    private nonisolated static func levaASenha(_ u: URL) -> Bool { ArquivoSensivel.motivo(u.resolvingSymlinksInPath().lastPathComponent) != nil }
    private nonisolated static let avisoDeSenha = "Este arquivo agora leva a outro, que costuma guardar senhas. Feche a aba e abra de novo pela lista de arquivos."
    nonisolated static func ler(_ u: URL, dentroDe projeto: URL, aceito: Bool) -> Leitura {
        if !aceito, levaASenha(u) { return .cartao(avisoDeSenha) }
        do { return .texto(try ArquivoTexto.abrir(u, dentroDe: projeto)) }
        catch ErroArquivo.sumiu { return .sumiu }
        catch {
            // Só o que está dentro do projeto chega a dizer que é grande ou que não é texto.
            let e = error as? ErroArquivo
            if e == .grande || e == .binario, imagens.contains(u.pathExtension.lowercased()), Miniatura.reduzida(u, 64) != nil { return .imagem }
            return .cartao(error.localizedDescription)
        }
    }

    /// O que a aba tem não está em nenhum arquivo: texto não salvo, ou o arquivo foi apagado de fora.
    var perdeAoFechar: Bool { sujo || conflito == .sumiu && caixa != nil && lido?.soLeitura == false }
    private func ouvir() { caixa?.aoMudar = { [weak self] in self?.conferirSujo() } }
    private func conferirSujo() {
        let s = caixa.map { c in lido.map { !Self.igual(c.texto, $0.texto) } ?? false } ?? false
        if s != sujo { sujo = s }
    }
    /// Letra por letra: para `String`, "é" e "e" mais acento são iguais, mas no arquivo não.
    private static func igual(_ a: String, _ b: String) -> Bool { (a as NSString).isEqual(to: b) }

    /// O que o disco tem agora. Sem mudança da pessoa, vale o disco; com mudança, é ela quem escolhe.
    fileprivate func conferir(_ l: Leitura, _ a: Assinatura?) {
        if let a { modo = a.modo }
        if assinatura != a { assinatura = a }
        let novo: Conflito?
        switch l {
        case .texto(let t):
            if t.marca == lido?.marca { novo = nil }
            else if sujo, let c = caixa, !Self.igual(c.texto, t.texto) { novo = .mudou(t) }
            else { adotar(t); return }
        case .sumiu: novo = .sumiu
        case .imagem, .cartao:
            let motivo = if case .cartao(let m) = l { m } else { ErroArquivo.binario.localizedDescription }
            if sujo { novo = .naoAbre(motivo) } else { novo = nil; lido = nil; conteudo = if case .imagem = l { .imagem } else { .cartao(motivo) } }
        }
        if novo != conflito { conflito = novo }
    }
    /// Fica com o texto do disco. O ⌘Z traz de volta o que havia.
    func adotar(_ t: TextoLido) {
        vez += 1; conflito = nil
        if let c = caixa, lido?.soLeitura == t.soLeitura { c.trocar(t.texto) } else { conteudo = .texto(CaixaEditor(t.texto, linguagem: linguagem, soLeitura: t.soLeitura)); ouvir() }
        lido = t; conferirSujo()
    }
    /// O arquivo, ou uma pasta acima dele, ganhou outro nome pela árvore. O texto da aba e o que não foi salvo continuam.
    fileprivate func mudouDeLugar(_ u: URL, lugar novo: String) {
        vez += 1; assinatura = nil; arquivo = u; lugar = novo
        if conflito == .sumiu { conflito = nil }
        guard let c = caixa, let lido else { return }
        // Quem deu um nome de arquivo de senha já estava vendo o conteúdo.
        if ArquivoSensivel.motivo(u.lastPathComponent) != nil { aceito = true }
        let l = Linguagem(arquivo: u.lastPathComponent, inicio: c.texto)
        // Outra linguagem pede outro editor, com as cores dela.
        if l != linguagem { linguagem = l; conteudo = .texto(CaixaEditor(c.texto, linguagem: l, soLeitura: lido.soLeitura)); ouvir(); conferirSujo() }
    }
    /// Com `por`, grava por cima do que o disco tinha naquela hora. Uma gravação de fora no meio volta como conflito, e nada se perde.
    func salvar(dentroDe projeto: URL, por atual: TextoLido? = nil) async throws {
        guard let caixa, let base = atual ?? lido, !salvando else { return }
        // Salvar compara com o disco, e a diferença mostraria a senha.
        if !aceito, Self.levaASenha(arquivo) { throw ErroSenha() }
        salvando = true; defer { salvando = false }
        let texto = caixa.texto, arquivo = arquivo, modo = modo, sumiu = conflito == .sumiu
        do {
            let novo = try await Task.detached {
                sumiu ? try ArquivoTexto.recriar(texto, lido: base, modo: modo, em: arquivo, dentroDe: projeto) : try ArquivoTexto.salvar(texto, lido: base, em: arquivo, dentroDe: projeto)
            }.value
            vez += 1; lido = novo; conflito = nil; assinatura = nil
            // As quebras de linha e os acentos seguem o arquivo: a tela mostra o que ficou gravado.
            if !Self.igual(novo.texto, texto), Self.igual(caixa.texto, texto) { caixa.trocar(novo.texto) }
            conferirSujo()
        } catch ErroArquivo.mudou(let outro) { vez += 1; conflito = .mudou(outro) } catch ErroArquivo.sumiu where !sumiu { vez += 1; conflito = .sumiu }
    }
}

private struct ErroSenha: LocalizedError { var errorDescription: String? { "O arquivo agora leva a outro, que costuma guardar senhas. Copie o que você escreveu e abra de novo pela lista de arquivos." } }

// MARK: um projeto aberto

/// As abas, os terminais e as pastas abertas de um projeto. Continuam vivos quando a pessoa vai para outro projeto ou outra tela.
@MainActor @Observable final class EspacoProjeto: Identifiable {
    enum Lado: String, CaseIterable { case arquivos = "Arquivos", buscar = "Buscar" }
    /// O que há dentro de uma pasta aberta, ou por que não deu para olhar.
    struct Nivel: Equatable, Sendable { var itens: [ItemArvore] = []; var recado: String? }
    struct Linha: Identifiable {
        enum Tipo { case item(ItemArvore, aberta: Bool), recado(String) }
        let id: String, nivel: Int, tipo: Tipo
    }
    let projeto: ProjetoCodigo
    var pasta: URL { projeto.pasta }
    nonisolated var id: String { projeto.id }

    var lado = Lado.arquivos
    private(set) var niveis: [String: Nivel] = [:]
    private(set) var abertas: Set<String> = []

    private(set) var documentos: [Documento] = []
    /// A aba à mostra.
    private(set) var atual: UUID?
    var documento: Documento? { documentos.first { $0.id == atual } }
    @ObservationIgnored private var pedido = 0

    fileprivate(set) var terminais: [TerminalAberto] = []
    var terminal: UUID?
    var terminalAtual: TerminalAberto? { terminais.first { $0.id == terminal } }
    var mostraTerminal = false

    /// A busca no projeto.
    var termo = "" { didSet { if termo != oldValue { buscar() } } }
    private(set) var achados: [ResultadoBusca] = []
    private(set) var mais = false
    private(set) var procurando = false
    @ObservationIgnored private var busca: Task<(achados: [ResultadoBusca], mais: Bool)?, Never>?
    /// Muda a cada ⇧⌘F, para o cursor ir ao campo.
    private(set) var focoBusca = 0

    /// A busca no arquivo aberto.
    private(set) var procurarAberto = false
    var procurado = "" { didSet { if procurado != oldValue { procurar(0) } } }
    private(set) var ocorrencia = (atual: 0, total: 0)
    private(set) var focoProcurar = 0

    /// Com uma janelinha por cima, o cursor não vai para o que está atrás dela.
    @ObservationIgnored private let livre: @MainActor () -> Bool
    /// Git, containers, banco e rotas.
    let ferramentas: EstadoFerramentas
    let rotas: EstadoRotas, mexerBanco: EstadoMexerBanco, projetoDocker: EstadoProjetoDocker, gitMais: EstadoGitMais
    init(_ p: ProjetoCodigo, _ motores: EstadoFerramentas.Motores, livre: @escaping @MainActor () -> Bool) { 
        projeto = p; self.livre = livre; ferramentas = EstadoFerramentas(p.pasta, motores)
        rotas = EstadoRotas(p.pasta, motores); mexerBanco = EstadoMexerBanco(p.pasta, motores); projetoDocker = EstadoProjetoDocker(p.pasta, motores); gitMais = EstadoGitMais(p.pasta, motores)
    }

    // MARK: árvore

    /// As pastas abertas que estão à vista, de cima para baixo, com o que mostrar em cada uma.
    var linhas: [Linha] {
        var r: [Linha] = []
        func descer(_ p: String, _ nivel: Int) {
            guard let n = niveis[p] else { return }
            if let t = n.recado { r.append(Linha(id: p + "/", nivel: nivel, tipo: .recado(t))) }
            for i in n.itens {
                let aberta = i.expande && abertas.contains(i.id)
                r.append(Linha(id: i.id, nivel: nivel, tipo: .item(i, aberta: aberta)))
                if aberta { descer(i.id, nivel + 1) }
            }
        }
        descer(pasta.path, 0)
        return r
    }
    func alternar(_ i: ItemArvore) {
        guard i.expande else { return }
        if abertas.remove(i.id) == nil { abertas.insert(i.id); Task { await reler([i.url]) } }
    }
    private func reler(_ pastas: [URL]) async {
        let projeto = pasta
        let l = await Task.detached(priority: .userInitiated) { pastas.map { ($0.path, Self.listar($0, dentroDe: projeto)) } }.value
        // Só quando muda: escrever sempre redesenharia a árvore a cada olhada.
        for (p, n) in l where niveis[p] != n { niveis[p] = n }
    }
    nonisolated private static func listar(_ p: URL, dentroDe projeto: URL) -> Nivel {
        do { let l = try ArvoreProjeto.listar(p, dentroDe: projeto); return Nivel(itens: l, recado: l.isEmpty ? "Pasta vazia" : nil) }
        catch { return Nivel(recado: error as? ErroArquivo == .sumiu ? "Esta pasta não existe mais." : error as? ErroArquivo == .semPermissao ? "O macOS não deixou abrir esta pasta." : error.localizedDescription) }
    }

    /// Relê só as pastas à vista e os arquivos abertos que mudaram no disco.
    func olharDisco() async {
        let vistas = [pasta] + linhas.compactMap { l in if case .item(let i, aberta: true) = l.tipo { i.url } else { nil } }
        await reler(vistas)
        let projeto = pasta, olhar = documentos.map { ($0.id, $0.arquivo, $0.assinatura, $0.vez, $0.aceito) }
        let l = await Task.detached(priority: .userInitiated) { olhar.compactMap { id, u, antes, vez, aceito -> (UUID, Int, Documento.Leitura, Assinatura?)? in
            let a = Assinatura(u); return a != nil && a == antes ? nil : (id, vez, a == nil ? .sumiu : Documento.ler(u, dentroDe: projeto, aceito: aceito), a)
        } }.value
        for (id, vez, leitura, a) in l { if let d = documentos.first(where: { $0.id == id }), d.vez == vez, !d.salvando { d.conferir(leitura, a) } }
    }

    // MARK: mexer nos arquivos

    /// O caminho dentro do projeto. A própria pasta do projeto dá um texto vazio.
    func lugar(_ u: URL) -> String { String(u.path.dropFirst(pasta.path.count).drop { $0 == "/" }) }
    /// O próprio item ou algo dentro dele.
    static func dentro(_ u: URL, de pai: URL) -> Bool { u.path == pai.path || u.path.hasPrefix(pai.path + "/") }
    /// Abre as pastas até esta e relê o que há nela.
    func mostrarNaArvore(_ p: URL) async {
        var u = p, todas: [URL] = []
        while u.path != pasta.path, Self.dentro(u, de: pasta) { abertas.insert(u.path); todas.append(u); u.deleteLastPathComponent() }
        await reler([pasta] + todas)
    }
    /// Um arquivo ou uma pasta mudou de nome: as abas e as pastas abertas acompanham.
    func mudouDeLugar(_ de: URL, para: URL) async {
        func novo(_ p: String) -> String { para.path + p.dropFirst(de.path.count) }
        for d in documentos where Self.dentro(d.arquivo, de: de) { let u = URL(filePath: novo(d.arquivo.path)); d.mudouDeLugar(u, lugar: lugar(u)) }
        let mudaram = abertas.filter { Self.dentro(URL(filePath: $0), de: de) }
        abertas.subtract(mudaram); for p in mudaram { abertas.insert(novo(p)); niveis[p] = nil }
        await reler(mudaram.map { URL(filePath: novo($0)) }); await olharDisco()
    }

    // MARK: abas

    /// A cena de entrada acabou: o cursor vai para o arquivo, que não o recebeu enquanto ela tocava.
    func acabouACena() { if ferramentas.atual == .codigo, livre() { documento?.caixa?.focar() } }
    func mostrar(_ d: Documento, linha: Int? = nil) {
        ferramentas.atual = .codigo
        atual = d.id; if procurarAberto { procurar(0) }
        // Depois do desenho: o editor de uma aba nova ainda não está na janela.
        Task { try? await Task.sleep(for: .milliseconds(50)); guard atual == d.id else { return }; if let linha { d.caixa?.ir(linha: linha) }; if livre() { d.caixa?.focar() } }
    }
    /// Devolve falso quando o arquivo já não existe.
    func abrir(_ u: URL, linha: Int? = nil, aceito: Bool = false) async -> Bool {
        pedido += 1; let este = pedido, projeto = pasta
        let (l, a) = await Task.detached(priority: .userInitiated) { let a = Assinatura(u); return (Documento.ler(u, dentroDe: projeto, aceito: aceito), a) }.value
        if case .sumiu = l { return false }
        // Dois cliques seguidos no mesmo arquivo: vale a primeira aba.
        let d = documentos.first { $0.arquivo.path == u.path } ?? {
            let d = Documento(u, lugar: lugar(u), leitura: l, assinatura: a, aceito: aceito)
            documentos.append(d); return d
        }()
        // Um arquivo grande que chega atrasado não tira da frente o que foi pedido depois.
        if este == pedido { mostrar(d, linha: linha) }
        return true
    }
    func tirar(_ d: Documento) {
        guard let i = documentos.firstIndex(where: { $0.id == d.id }) else { return }
        documentos.remove(at: i)
        guard atual == d.id else { return }
        if documentos.isEmpty { atual = nil; procurarAberto = false } else { mostrar(documentos[min(i, documentos.count - 1)]) }
    }

    // MARK: buscas

    /// Espera a pessoa parar de digitar. Um termo novo cancela a busca que estava andando.
    private func buscar() {
        busca?.cancel(); busca = nil
        guard !termo.allSatisfy(\.isWhitespace) else { achados = []; mais = false; procurando = false; return }
        procurando = true
        let onde = BuscaProjeto(projeto: pasta), t = termo
        let nova = Task.detached(priority: .userInitiated) { () -> (achados: [ResultadoBusca], mais: Bool)? in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return nil }
            let r = onde.procurar(t); return Task.isCancelled ? nil : r
        }
        busca = nova
        Task { if let r = await nova.value, busca == nova { achados = r.achados; mais = r.mais; procurando = false } }
    }
    func abrirBusca() { documento?.caixa?.largarTeclado(); ferramentas.atual = .codigo; lado = .buscar; focoBusca += 1 }

    func abrirProcurar() { guard ferramentas.atual == .codigo, documento?.caixa != nil else { return }; procurarAberto = true; focoProcurar += 1; procurar(0) }
    func fecharProcurar() { procurarAberto = false; documento?.caixa?.focar() }
    /// 1 vai para a próxima, -1 volta e 0 fica na atual.
    func procurar(_ passo: Int) { ocorrencia = procurado.isEmpty ? (0, 0) : documento?.caixa?.procurar(procurado, passo: passo) ?? (0, 0) }

    // MARK: terminais

    fileprivate func tirar(_ t: TerminalAberto) {
        guard let i = terminais.firstIndex(where: { $0.id == t.id }) else { return }
        terminais.remove(at: i)
        if terminais.isEmpty { terminal = nil; mostraTerminal = false; if ferramentas.atual == .codigo { documento?.caixa?.focar() } } else if terminal == t.id { mostrar(terminais[min(i, terminais.count - 1)]) }
    }
    func mostrar(_ t: TerminalAberto) {
        terminal = t.id; mostraTerminal = true
        Task { try? await Task.sleep(for: .milliseconds(50)); if terminal == t.id, mostraTerminal, livre() { t.focar() } }
    }
}

// MARK: a sala

@MainActor @Observable final class EstadoCodigo {
    fileprivate(set) var projetos: [ProjetoCodigo] = []
    fileprivate(set) var lidos = false
    /// Os que a pessoa já abriu, com tudo o que há neles.
    fileprivate(set) var espacos: [EspacoProjeto] = []
    /// O que está na tela. Nulo na escolha do projeto.
    fileprivate(set) var aberto: EspacoProjeto?
    var ajustes: AjustesCodigo
    /// A última entrada que já teve a cena.
    var vista = 0
    /// A lista para trocar de projeto, e o ponto da janela onde ela abre.
    var menu: CGPoint?
    /// As opções de um item da árvore, e o nome que a pessoa está dando a um.
    var menuArvore: MenuArvore?
    var nomeando: NomeArvore?
    /// Os testes não enchem a Lixeira.
    @ObservationIgnored var lixeira: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// Os testes nunca usam o shell da conta.
    @ObservationIgnored var shell: (caminho: String?, argumentos: [String]) = (nil, ["-l"])
    /// Os testes usam programas de mentira.
    @ObservationIgnored var programas: (docker: URL?, github: URL?) = (nil, nil)
    @ObservationIgnored fileprivate var encerrando = false
    @ObservationIgnored fileprivate var fechando: [UUID: Task<Void, Never>] = [:]
    init(_ a: AjustesCodigo) { ajustes = a }

    var semSalvar: [Documento] { espacos.flatMap(\.documentos).filter(\.perdeAoFechar) }
    /// Os que têm aba ou terminal continuam na lista mesmo se a pasta mudou de nome ou a conversa deles foi arquivada.
    var lista: [ProjetoCodigo] { espacos.filter { e in !(e.documentos.isEmpty && e.terminais.isEmpty) && !projetos.contains { $0.id == e.id } }.map(\.projeto) + projetos }
    var rodando: [String] { espacos.flatMap(\.terminais).compactMap(\.rodando) }
    func voltar() { aberto = nil }
}

extension ModeloPainel {
    var noProjeto: Bool { tela == .codigo && codigo.aberto != nil }

    func lerProjetosDoCodigo() async {
        recarregar()
        let casa = casa, todas = projetos.map { ProjetoCodigo(nome: $0.nome, pasta: pastaProjetos.appending(path: $0.pasta)) }
            + conversas.map { let u = URL(filePath: $0.pasta).standardizedFileURL; return ProjetoCodigo(nome: u.lastPathComponent, pasta: u) }
        let l = await Task.detached { ProjetoCodigo.juntar(todas, casa: casa) }.value
        if codigo.projetos != l { codigo.projetos = l }
        codigo.lidos = true
    }
    func abrirProjeto(_ p: ProjetoCodigo) {
        let k = codigo, e = k.espacos.first { $0.id == p.id } ?? { let e = EspacoProjeto(p, motoresDoCodigo) { [weak self] in self.map { $0.tela == .codigo && $0.codigo.vista == $0.visitas && !$0.algoPorCima && !$0.novoCanal } ?? false }; k.espacos.append(e); return e }()
        k.aberto = e; k.ajustes.ultimo = p.id; guardarAjustesDoCodigo()
    }
    /// Se não der para guardar, só se perde a altura do terminal e qual foi o último projeto.
    func guardarAjustesDoCodigo() { try? armazem.salvar(codigo.ajustes) }

    // MARK: arquivos

    func abrirArquivo(_ u: URL, em e: EspacoProjeto, sensivel: String? = nil, linha: Int? = nil) {
        if let d = e.documentos.first(where: { $0.arquivo.path == u.path }) { return e.mostrar(d, linha: linha) }
        let abrir: @MainActor () -> Void = { [self] in Task { if await !e.abrir(u, linha: linha, aceito: sensivel != nil) { aviso = "\(Pergunta.citar(u.lastPathComponent)) não está mais na pasta." } } }
        guard let sensivel else { return abrir() }
        pergunta = Pergunta(titulo: "Abrir este arquivo?", texto: "\(Pergunta.citar(u.lastPathComponent)) \(sensivel.prefix(1).lowercased())\(sensivel.dropFirst()) O conteúdo vai aparecer na tela.", fantasia: .programador, acao: "Abrir", fazer: abrir)
    }
    /// Devolve verdadeiro quando tudo o que está na tela ficou no disco.
    @discardableResult func salvar(_ d: Documento, em e: EspacoProjeto, por atual: TextoLido? = nil) async -> Bool {
        do { try await d.salvar(dentroDe: e.pasta, por: atual) }
        catch ErroArquivo.sumiu { aviso = "Não consegui salvar \(Pergunta.citar(d.nome)): a pasta dele também foi apagada. Copie o seu texto antes de fechar." }
        catch { aviso = "Não consegui salvar \(Pergunta.citar(d.nome)). \(error.localizedDescription)" }
        return !d.sujo && d.conflito == nil
    }
    func fecharAba(_ d: Documento, de e: EspacoProjeto) {
        guard d.perdeAoFechar else { return e.tirar(d) }
        // A pergunta fala do arquivo que está à mostra.
        e.mostrar(d)
        let nome = Pergunta.citar(d.nome)
        if case .naoAbre = d.conflito {
            // O que está no disco já não é um texto que abre aqui: não há como salvar por cima.
            return pergunta = Pergunta(titulo: "Fechar sem salvar?", texto: "O arquivo \(nome) mudou no disco e não abre mais aqui. O que você escreveu se perde.", fantasia: .programador, acao: "Fechar sem salvar", perigo: true) { e.tirar(d) }
        }
        pergunta = Pergunta(titulo: "Salvar antes de fechar?", texto: d.sujo ? "O que você escreveu em \(nome) ainda não foi salvo." : "O arquivo \(nome) foi apagado da pasta, e esta aba é a única cópia dele.", fantasia: .programador,
                            acao: "Salvar e fechar", outra: ("Fechar sem salvar", { e.tirar(d) })) { [self] in Task { if await salvar(d, em: e) { e.tirar(d) } } }
    }

    // MARK: ⌘W

    /// Com o cursor no terminal, a aba é a dele.
    private var terminalComTeclado: TerminalAberto? {
        guard let e = codigo.aberto, e.mostraTerminal, let t = e.terminalAtual, let v = t.vista.window?.firstResponder as? NSView, v.isDescendant(of: t.vista) else { return nil }
        return t
    }
    var temAba: Bool { noProjeto && (codigo.aberto?.documento != nil && codigo.aberto?.ferramentas.atual == .codigo || codigo.aberto?.terminalAtual != nil && codigo.aberto?.mostraTerminal == true) }
    func fecharAbaAberta() {
        // Durante a cena de entrada, não se vê o que seria fechado.
        guard noProjeto, codigo.vista == visitas, !algoPorCima, !novoCanal, let e = codigo.aberto else { return }
        if let t = terminalComTeclado { fecharTerminal(t, de: e) } else if e.ferramentas.atual == .codigo, let d = e.documento { fecharAba(d, de: e) }
        else if e.mostraTerminal, let t = e.terminalAtual { fecharTerminal(t, de: e) }
    }

    // MARK: terminal

    /// Sem `programa`, abre o shell da pessoa na pasta do projeto. Com ele, roda só aquilo, à vista: quem chama escolhe o programa e os argumentos, nunca o projeto.
    func novoTerminal(em e: EspacoProjeto, programa: URL? = nil, argumentos: [String] = [], ambiente: [String: String]? = nil, pasta: URL? = nil) {
        guard !codigo.encerrando else { return }
        do {
            let t = try TerminalAberto(pasta: pasta ?? e.pasta, ambiente: ambiente ?? AmbienteClaude.terminal(casa: casa, usuario: usuario), shell: programa?.path ?? codigo.shell.caminho, argumentos: programa == nil ? codigo.shell.argumentos : argumentos)
            t.aoAbrirLink = { [weak self] u in self?.link = u }
            t.aoPerguntar = { [weak self] p in self?.pergunta = p }
            e.terminais.append(t); e.mostrar(t)
        } catch { aviso = "Não consegui abrir o terminal. \(error.localizedDescription)" }
    }
    /// O primeiro terminal só nasce quando a pessoa mostra o painel.
    func alternarTerminal(_ e: EspacoProjeto) {
        if e.mostraTerminal { e.mostraTerminal = false; if e.ferramentas.atual == .codigo { e.documento?.caixa?.focar() } } else if let t = e.terminalAtual { e.mostrar(t) } else { novoTerminal(em: e) }
    }
    func fecharTerminal(_ t: TerminalAberto, de e: EspacoProjeto) {
        let fechar: @MainActor () -> Void = { [codigo] in
            e.tirar(t)
            codigo.fechando[t.id] = Task { await t.encerrar(); codigo.fechando[t.id] = nil }
        }
        guard let p = t.naFrente else { return fechar() }
        pergunta = Pergunta(titulo: "Fechar o terminal?", texto: "\(Pergunta.citar(p)) ainda está rodando e para junto com o terminal.", fantasia: .programador, acao: "Fechar", perigo: true, fazer: fechar)
    }

    /// Fecha tudo o que está aberto na sala. Quem chama já conferiu que nada se perde.
    func esvaziarCodigo() {
        for e in codigo.espacos { for t in e.terminais { fecharTerminal(t, de: e) } }
        codigo.aberto = nil; codigo.espacos = []
    }

    // MARK: fechar o app

    /// O que se perde ao fechar a Trupe agora. Não serve para sair da conta: isso não mexe em arquivos nem em terminais.
    var motivosDeFechar: [String] {
        var r: [String] = []
        if haTrabalho { r.append((conversando ? "O Claude ainda está trabalhando." : "A Trupe ainda está preparando o Mac.") + " Se fechar agora, a tarefa para no meio.") }
        let s = codigo.semSalvar, p = codigo.espacos.flatMap(\.terminais).compactMap(\.naFrente)
        if s.count == 1 { r.append(s[0].sujo ? "O que você escreveu em \(Pergunta.citar(s[0].nome)) ainda não foi salvo e se perde." : "O arquivo \(Pergunta.citar(s[0].nome)) foi apagado da pasta, e a aba aberta é a única cópia dele.") } else if s.count > 1 { r.append("\(s.count) arquivos ainda não foram salvos, e o que você escreveu neles se perde.") }
        if p.count == 1 { r.append("\(Pergunta.citar(p[0])) está rodando no terminal e para.") } else if p.count > 1 { r.append("\(p.count) programas estão rodando no terminal e param.") }
        return r
    }
    /// Só ao fechar o app de verdade. Sair da conta do Claude usa `fecharTudo()`, e os terminais continuam.
    func encerrar() async {
        let k = codigo; k.encerrando = true
        // A troca do aviso do Claude Code mexe no arquivo dele: termina antes.
        await avisos.mexendo?.value
        let abertos = k.espacos.flatMap(\.terminais), fechando = Array(k.fechando.values)
        await withTaskGroup(of: Void.self) { g in for t in abertos { g.addTask { await t.encerrar() } }; for t in fechando { g.addTask { await t.value } } }
        await fecharTudo()
    }
}

extension Documento {
    /// O realce lê `.tsx` como JavaScript, por causa das marcas no meio do código. Para a pessoa, é TypeScript.
    var nomeDaLinguagem: String { nome.lowercased().hasSuffix(".tsx") ? Linguagem.typescript.nome : linguagem.nome }
}

extension Linguagem {
    var nome: String {
        switch self {
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .csharp: "C#"
        case .swift: "Swift"
        case .python: "Python"
        case .shell: "Shell"
        case .markdown: "Markdown"
        case .json, .html, .xml, .css, .yaml, .toml, .sql: rawValue.uppercased()
        case .lista, .nenhuma: "Texto"
        }
    }
}
