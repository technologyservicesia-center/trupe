import Foundation

/// A resposta de uma rota pronta para a tela: sem a senha que foi enviada, com o JSON em linhas e o código explicado.
public struct RespostaLida: Sendable, Equatable {
    public let corpo: PassoCodigo.Parte, cabecalhos: PassoCodigo.Parte
    /// O corpo inteiro que chegou, para copiar. Nulo quando não é texto.
    public let copia: String?
    public let explicacao: String, medidas: String
    /// Para onde o sistema mandou ir, em texto.
    public let vaiPara: String?

    /// `segredo`: o servidor pode devolver a senha que recebeu.
    public init(_ r: RespostaRota, metodo: String, escondendo segredo: String? = nil) {
        // A mesma senha, do jeito que ela aparece num endereço e no JSON de alguns servidores.
        let limpar = Redator(segredo.map { [$0, CaminhoRota.proteger($0), CaminhoRota.proteger($0).replacing(/%[0-9A-F]{2}/) { $0.output.lowercased() }, $0.replacing("/", with: "\\/")] } ?? []), pt = Locale(identifier: "pt_BR")
        let tipo = r.cabecalhos.first { $0.nome.lowercased() == "content-type" }?.valor.lowercased() ?? ""
        explicacao = Self.explicar(r.codigo)
        medidas = "\(r.tempo.formatted(.number.precision(.fractionLength(2)).locale(pt))) s · \(Int64(r.corpo.count).formatted(.byteCount(style: .file, spellsOutZero: false).locale(pt)))"
        vaiPara = r.vaiPara.map { ResumoFerramenta.visivel(limpar.limpar($0.absoluteString)).0 }
        cabecalhos = .init("Cabeçalhos", .nenhuma, r.cabecalhos.map { Self.linha(limpar.limpar("\($0.nome): \($0.valor)")) }, recado: r.cabecalhos.isEmpty ? "Nenhum." : nil)

        let corte: String? = switch r.corte {
        case .tamanho?: "A resposta passou de 2 MB. Aqui está só o começo."
        case .demora?: "A resposta demorou demais e parou no meio. Aqui está o que chegou."
        case .queda?: "A conexão caiu no meio. Aqui está o que chegou."
        case .pediuSenha?: "O sistema pediu para se identificar. O texto desta resposta não veio, porque buscá-lo mandaria o pedido outra vez."
        case nil: nil
        }
        guard !r.corpo.isEmpty else { corpo = .init("Resposta", recado: corte ?? (metodo == "HEAD" ? "O método HEAD traz só os cabeçalhos." : "Veio sem nada escrito.")); copia = nil; return }
        guard let lido = Self.texto(r.corpo, tipo, cortado: r.cortado) else {
            corpo = .init("Resposta", recado: "Não é um texto\(tipo.isEmpty ? "" : " (o sistema diz que é \(Self.linha(String(tipo.prefix(80))).texto))"). Por isso não aparece aqui."); copia = nil; return
        }
        // Primeiro sai a senha, e só depois vêm os cortes: partida ao meio, ela não seria reconhecida.
        let t = (r.cortado ? limpar.limparParcial(lido) : limpar.limpar(lido)).replacing("\r\n", with: "\n").replacing("\r", with: "\n")
        let json = JSONArrumado.arrumar(t, cortado: r.cortado), inteiro = json ?? t
        let curto = inteiro.utf8.count > 600_000 ? String(decoding: inteiro.utf8.prefix(600_000), as: UTF8.self) : inteiro
        var linhas = curto.components(separatedBy: "\n"); if linhas.count > 1, linhas.last == "" { linhas.removeLast() }
        let mais = linhas.count > PassoCodigo.maisLinhas || curto.utf8.count < inteiro.utf8.count
        let linguagem: Linguagem = json != nil || tipo.contains("json") ? .json : tipo.contains("html") ? .html : tipo.contains("xml") ? .xml : tipo.contains("javascript") ? .javascript : tipo.contains("css") ? .css : .nenhuma
        corpo = .init("Resposta", linguagem, linhas.prefix(PassoCodigo.maisLinhas).map(Self.linha), recado: [corte, mais ? "É grande: aqui aparecem só as primeiras linhas. O botão Copiar leva tudo o que chegou." : nil].compactMap(\.self).joined(separator: " ").nuloSeVazio)
        copia = inteiro
    }
    private static func linha(_ t: String) -> LinhaCodigo { LinhaCodigo(ResumoFerramenta.visivel(LinhaCodigo.curta(t)).0) }

    /// Nulo quando não é texto.
    private static func texto(_ d: Data, _ tipo: String, cortado: Bool) -> String? {
        let xml = tipo.contains("xml")
        if !xml, ["image/", "audio/", "video/", "font/", "application/pdf", "application/zip"].contains(where: tipo.hasPrefix) { return nil }
        // Cortada, a última letra com acento pode ter vindo pela metade.
        for n in 0...(cortado ? min(3, d.count - 1) : 0) { if let t = String(data: d.dropLast(n), encoding: .utf8) { return t.contains("\0") ? nil : t.hasPrefix("\u{FEFF}") ? String(t.dropFirst()) : t } }
        if let nome = tipo.firstMatch(of: /charset="?([a-z0-9_\-]+)/)?.1, case let c = CFStringConvertIANACharSetNameToEncoding(String(nome) as CFString), c != kCFStringEncodingInvalidId,
           let t = String(data: d, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(c))) { return t.contains("\0") ? nil : t }
        return d.contains(0) ? nil : String(data: d, encoding: .windowsCP1252) ?? String(data: d, encoding: .isoLatin1)
    }

    /// O que o número quer dizer, para quem não programa.
    public static func explicar(_ c: Int) -> String {
        switch c {
        case 200: "Deu certo"
        case 201: "Deu certo e criou algo novo"
        case 202: "Recebeu o pedido e vai cuidar dele depois"
        case 204: "Deu certo, sem nada para mostrar"
        case 200..<300: "Deu certo"
        case 304: "Nada mudou desde a última vez"
        case 300..<400: "O sistema mandou ir para outro endereço"
        case 400: "O sistema não entendeu o que foi enviado"
        case 401: "Falta se identificar, ou a senha não vale"
        case 403: "Quem pediu não tem permissão"
        case 404: "O sistema não achou nada neste endereço"
        case 405: "Este endereço não aceita este método"
        case 408: "O sistema cansou de esperar pelo pedido"
        case 409: "O pedido bate de frente com algo que já existe"
        case 410: "Isto não existe mais"
        case 413: "O que foi enviado é grande demais"
        case 415: "O sistema não aceita este formato"
        case 422: "Algum dado enviado não serve"
        case 429: "Foram pedidos demais em pouco tempo. Espere um pouco"
        case 400..<500: "O sistema recusou o pedido"
        case 500: "O sistema falhou por dentro ao atender"
        case 502, 503: "O sistema está fora do ar ou sobrecarregado"
        case 504: "O sistema demorou demais por dentro"
        case 500..<600: "O sistema falhou ao atender"
        default: "O sistema respondeu com um código fora do comum"
        }
    }
}

private extension String { var nuloSeVazio: String? { isEmpty ? nil : self } }
