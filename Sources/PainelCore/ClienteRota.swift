import Foundation
import Synchronization

/// Qual senha do cofre vai junto, em que cabeçalho e para onde. Guarda só o NOME dela, preso ao endereço para o qual foi escolhida.
public struct AcessoRota: Codable, Sendable, Equatable {
    public let nome: String, cabecalho: String, comeco: String, origem: String
    public init(nome: String, cabecalho: String = "Authorization", comeco: String = "Bearer ", origem: String) { self.nome = nome; self.cabecalho = cabecalho; self.comeco = comeco; self.origem = origem }
}

/// O que a sala Código lembra, por projeto, para rodar as rotas. Nunca o corpo, os parâmetros, os cabeçalhos, a resposta nem o valor de uma senha.
public struct AjustesRotas: Codable, Sendable, Equatable {
    public var endereco: EnderecoSistema?, acesso: AcessoRota?
    public init(endereco: EnderecoSistema? = nil, acesso: AcessoRota? = nil) { self.endereco = endereco; self.acesso = acesso }
    /// Um endereço que não se lê mais só some, sem levar os dos outros projetos. A senha só vale com o endereço dela.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), e = try? c.decodeIfPresent(EnderecoSistema.self, forKey: .endereco), a = try? c.decodeIfPresent(AcessoRota.self, forKey: .acesso)
        self.init(endereco: e, acesso: a?.origem == e?.origem ? a : nil)
    }
}

/// Um pedido pronto e já conferido: o que a pessoa vê na pergunta é o que vai.
public struct PedidoRota: Sendable, Equatable {
    public struct Cabecalho: Sendable, Equatable { public let nome: String, valor: String; public init(_ nome: String, _ valor: String) { self.nome = nome; self.valor = valor } }
    public static let metodos = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]
    /// O programa cuida destes: escritos à mão, mandariam o pedido para outro site ou o partiriam em dois.
    static let reservados: Set<String> = ["host", "content-length", "connection", "transfer-encoding"]

    public let metodo: String, url: URL, cabecalhos: [Cabecalho], corpo: String?, acesso: AcessoRota?, sistema: EnderecoSistema
    /// GET e HEAD só leem. Todo o resto pode mudar alguma coisa.
    public var muda: Bool { !Self.soLe(metodo) }
    public static func soLe(_ metodo: String) -> Bool { ["GET", "HEAD"].contains(metodo) }

    public init(metodo: String, url: URL, cabecalhos: [Cabecalho] = [], corpo: String? = nil, acesso: AcessoRota? = nil) throws {
        guard Self.metodos.contains(metodo) else { throw ErroPedido.metodo }
        sistema = try EnderecoSistema(de: url)
        var vistos: Set<String> = []
        for c in cabecalhos + (acesso.map { [Cabecalho($0.cabecalho, $0.comeco)] } ?? []) {
            let n = c.nome.lowercased()
            guard c.nome.wholeMatch(of: /[A-Za-z0-9_\-]{1,100}/) != nil else { throw ErroPedido.nomeDoCabecalho(String(c.nome.prefix(60))) }
            guard !Self.reservados.contains(n) else { throw ErroPedido.cabecalhoReservado(c.nome) }
            guard !c.valor.unicodeScalars.contains(where: EnderecoSistema.controle) else { throw ErroPedido.valorDoCabecalho(c.nome) }
            guard vistos.insert(n).inserted else { throw ErroPedido.cabecalhoRepetido(c.nome) }
        }
        if let acesso { guard acesso.origem == sistema.origem else { throw ErroPedido.senhaDeOutroLugar } }
        // A pergunta mostra o corpo inteiro: maior do que isto, ninguém conferiria.
        guard corpo?.utf8.count ?? 0 <= 100_000 else { throw ErroPedido.corpoGrande }
        self.metodo = metodo; self.url = url; self.cabecalhos = cabecalhos; self.acesso = acesso
        // Quem só lê não leva corpo.
        self.corpo = Self.soLe(metodo) ? nil : corpo
    }

    /// O pedido que segue um redirecionamento, feito só quando a pessoa clica. Para outro endereço não vai senha, cabeçalho nem corpo.
    public func seguindo(_ para: URL, codigo: Int) throws -> PedidoRota {
        var c = URLComponents(url: para, resolvingAgainstBaseURL: true); c?.fragment = nil
        guard let u = c?.url else { throw ErroPedido.enderecoTorto }
        let mesma = try EnderecoSistema(de: u).origem == sistema.origem, vira = codigo == 303 && metodo != "HEAD" || [301, 302].contains(codigo) && metodo == "POST", novo = vira ? "GET" : metodo
        return try PedidoRota(metodo: novo, url: u, cabecalhos: mesma ? cabecalhos.filter { !vira || $0.nome.lowercased() != "content-type" } : [], corpo: mesma && !vira ? corpo : nil, acesso: mesma ? acesso : nil)
    }
}

public struct RespostaRota: Sendable, Equatable {
    /// Por que o corpo não está inteiro.
    public enum Corte: Sendable, Equatable { case tamanho, demora, queda, pediuSenha }
    public let codigo: Int, tempo: TimeInterval, cabecalhos: [PedidoRota.Cabecalho], corpo: Data, corte: Corte?
    /// Para onde o sistema mandou ir. Ninguém foi.
    public let vaiPara: URL?
    public var cortado: Bool { corte != nil }
}

public enum ErroRota: Error, LocalizedError, Equatable {
    case ninguemResponde(String), naoExiste(String), demorou, semInternet, certificado(String), semCadeado(String), caiu, naoEntendi, textoAberto, semFim, outro(Int)
    public var errorDescription: String? {
        switch self {
        case .ninguemResponde(let l): "Ninguém respondeu em \(l). Veja se o sistema está ligado e se a porta é essa."
        case .naoExiste(let l): "Não encontrei \(l). Confira se o endereço está escrito certo."
        case .demorou: "O sistema demorou demais e não respondeu."
        case .semInternet: "Este Mac está sem internet."
        case .certificado(let l): "O certificado de \(l) não é confiável, então não dá para ter certeza de quem está do outro lado. Nada foi enviado."
        case .semCadeado(let l): "Não consegui abrir uma conexão segura (https) com \(l). Se o sistema está neste Mac, tente com http://."
        case .caiu: "O sistema fechou a conexão antes de responder."
        case .naoEntendi: "O sistema respondeu de um jeito que não é de uma rota de internet. Confira a porta."
        case .textoAberto: "O macOS não deixou enviar por http://. Use https:// ou localhost."
        case .semFim: "O sistema começou uma resposta que não acaba, e ela tomaria a memória do Mac. O pedido foi cancelado."
        case .outro(let n): "Não deu para falar com o sistema (código \(n) do macOS)."
        }
    }
    static func ler(_ e: any Error, _ lugar: String) -> any Error {
        guard let u = e as? URLError else { return e }
        return switch u.code {
        case .cancelled: CancellationError()
        case .cannotConnectToHost: ErroRota.ninguemResponde(lugar)
        case .cannotFindHost, .dnsLookupFailed: ErroRota.naoExiste(lugar)
        case .timedOut: ErroRota.demorou
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: ErroRota.semInternet
        case .secureConnectionFailed: ErroRota.semCadeado(lugar)
        case .serverCertificateHasBadDate, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected, .clientCertificateRequired: ErroRota.certificado(lugar)
        case .networkConnectionLost: ErroRota.caiu
        case .badServerResponse, .cannotParseResponse, .cannotDecodeRawData, .cannotDecodeContentData: ErroRota.naoEntendi
        case .appTransportSecurityRequiresSecureConnection: ErroRota.textoAberto
        default: ErroRota.outro(u.code.rawValue)
        }
    }
}

/// Faz um pedido e traz a resposta. Sem cookies, cache nem senhas do sistema, e nunca segue um redirecionamento sozinho.
public struct ClienteRota: Sendable {
    private let parado: TimeInterval, total: TimeInterval, limite: Int, folga: UInt64
    /// `parado`: quanto esperar sem chegar nada. `total`: o pedido inteiro.
    public init(parado: TimeInterval = 30, total: TimeInterval = 60, limite: Int = 2 * 1024 * 1024) { self.init(parado: parado, total: total, limite: limite, folga: 300 << 20) }
    /// `folga`: quanto a memória da Trupe pode crescer durante o pedido. O corpo tem o próprio limite, bem menor.
    init(parado: TimeInterval = 30, total: TimeInterval = 60, limite: Int = 2 * 1024 * 1024, folga: UInt64) { self.parado = parado; self.total = total; self.limite = limite; self.folga = folga }
    private static func memoria() -> UInt64 {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return r == KERN_SUCCESS ? i.phys_footprint : 0
    }

    /// `segredo` é o valor da senha de `p.acesso`, lido do cofre na hora. Só existe na memória, durante o pedido.
    public func rodar(_ p: PedidoRota, segredo: String? = nil) async throws -> RespostaRota {
        var r = URLRequest(url: p.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: parado)
        r.httpMethod = p.metodo; r.httpShouldHandleCookies = false; r.setValue("Trupe", forHTTPHeaderField: "User-Agent")
        for c in p.cabecalhos { r.setValue(c.valor, forHTTPHeaderField: c.nome) }
        if let a = p.acesso {
            guard let segredo else { throw ErroPedido.semSenha }
            guard !segredo.isEmpty, segredo.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else { throw ErroPedido.senhaNaoCabe }
            r.setValue(a.comeco + segredo, forHTTPHeaderField: a.cabecalho)
        }
        r.httpBody = p.corpo.map { Data($0.utf8) }

        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCache = nil; c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = parado; c.timeoutIntervalForResource = total; c.waitsForConnectivity = false
        // O que é deste Mac não passa pelo intermediário (proxy) da rede.
        if p.sistema.local { c.connectionProxyDictionary = [:] }
        let d = Recebedor(limite, p.sistema.lugar, soLe: !p.muda), s = URLSession(configuration: c, delegate: d, delegateQueue: nil); defer { s.invalidateAndCancel() }
        try Task.checkCancellation()
        let t = s.dataTask(with: r)
        // O limite de tamanho só vê o corpo. Os cabeçalhos, os do começo e os que podem vir depois do corpo, o macOS junta sozinho, sem avisar e sem teto: um servidor hostil encheria a memória com eles.
        let vigia = Task.detached { [folga] in
            let base = Self.memoria()
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)); if Self.memoria() > base + folga { d.semFim(); t.cancel(); return } }
        }
        defer { vigia.cancel() }
        return try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { d.esperar($0); t.resume() } } onCancel: { t.cancel() }
    }
}

private final class Recebedor: NSObject, URLSessionDataDelegate, Sendable {
    private struct Estado {
        var espera: CheckedContinuation<RespostaRota, any Error>?, desde = ContinuousClock.now
        var codigo: Int?, cabecalhos: [PedidoRota.Cabecalho] = [], corpo = Data(), corte: RespostaRota.Corte?, vaiPara: URL?, semFim = false
    }
    private let estado = Mutex(Estado()), limite: Int, lugar: String, soLe: Bool
    init(_ limite: Int, _ lugar: String, soLe: Bool) { self.limite = limite; self.lugar = lugar; self.soLe = soLe }
    func semFim() { estado.withLock { $0.semFim = true; if $0.codigo != nil, $0.corte == nil { $0.corte = .tamanho } } }
    func esperar(_ c: CheckedContinuation<RespostaRota, any Error>) { estado.withLock { $0.espera = c; $0.desde = .now } }

    /// Seguir levaria os cabeçalhos, com a senha, para onde o servidor quisesse.
    func urlSession(_: URLSession, task: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest r: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        estado.withLock { $0.vaiPara = r.url }; completionHandler(nil)
    }
    /// O certificado passa pela conferência de sempre. Usuário, senha ou certificado deste Mac, que o servidor peça, nunca vão.
    private func responder(_ d: URLAuthenticationChallenge, _ f: (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if d.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust { return f(.performDefaultHandling, nil) }
        // Num 401, recusar o desafio faz o macOS mandar o pedido DE NOVO, já sem senha (medido no macOS 27). Só ler duas vezes não muda nada;
        // o resto para aqui: fica o código e os cabeçalhos, sem o texto da resposta.
        guard !soLe, let r = d.failureResponse as? HTTPURLResponse else { return f(.rejectProtectionSpace, nil) }
        estado.withLock { $0.codigo = r.statusCode; $0.cabecalhos = Self.cabecalhos(r); $0.corte = .pediuSenha }; f(.cancelAuthenticationChallenge, nil)
    }
    private static func cabecalhos(_ r: HTTPURLResponse) -> [PedidoRota.Cabecalho] {
        r.allHeaderFields.compactMap { k, v in (k as? String).map { PedidoRota.Cabecalho($0, "\(v)") } }.sorted { $0.nome.lowercased() < $1.nome.lowercased() }
    }
    func urlSession(_: URLSession, didReceive d: URLAuthenticationChallenge, completionHandler f: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) { responder(d, f) }
    func urlSession(_: URLSession, task: URLSessionTask, didReceive d: URLAuthenticationChallenge, completionHandler f: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) { responder(d, f) }

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let h = r as? HTTPURLResponse { estado.withLock { $0.codigo = h.statusCode; $0.cabecalhos = Self.cabecalhos(h) } }
        completionHandler(.allow)
    }
    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) {
        let cheio = estado.withLock { e in
            guard e.corte == nil else { return false }
            let cabe = limite - e.corpo.count; e.corpo.append(d.prefix(cabe))
            if d.count > cabe { e.corte = .tamanho }
            return d.count > cabe
        }
        if cheio { dataTask.cancel() }
    }
    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError erro: (any Error)?) {
        estado.withLock { e in
            guard let espera = e.espera else { return }
            e.espera = nil
            if e.semFim, e.codigo == nil { return espera.resume(throwing: ErroRota.semFim) }
            let motivo = erro.map { ErroRota.ler($0, lugar) }
            guard let codigo = e.codigo, !(motivo is CancellationError) || e.corte != nil else { return espera.resume(throwing: motivo ?? ErroRota.naoEntendi) }
            // O começo já chegou: vale mais mostrá-lo do que só dizer que não deu.
            let corte = e.corte ?? motivo.map { $0 as? ErroRota == .demorou ? .demora : .queda }
            espera.resume(returning: RespostaRota(codigo: codigo, tempo: (ContinuousClock.now - e.desde) / .seconds(1), cabecalhos: e.cabecalhos, corpo: e.corpo, corte: corte, vaiPara: e.vaiPara))
        }
    }
}
