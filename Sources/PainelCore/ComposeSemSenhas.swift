import Foundation

/// O arquivo do Compose para mostrar na tela, com "•••" no lugar de tudo que pode ser senha. Vai linha a linha, e não pelo que o leitor entende:
/// serve até para um arquivo estragado, e na dúvida esconde. O valor não é olhado: uma senha só de letras parece uma palavra qualquer.
public enum ComposeSemSenhas {
    static let marca = "•••"
    /// O que costuma ter senha dentro. `test` é o comando que confere se o serviço está de pé.
    private static let escondidas: Set<String> = ["environment", "args", "secrets", "configs", "labels", "command", "entrypoint", "test", "driver_opts", "options", "build_args"]

    /// Uma linha para cada linha do arquivo, até a de número `ate`.
    public static func linhas(_ texto: String, ate: Int = .max) -> [String] {
        // Dentro de uma chave escondida, onde ela começa. `abertas`: chaves e colchetes que continuam nas linhas de baixo.
        var dono: Int?, abertas = 0
        return texto.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").prefix(ate).map { l in
            let l = LinhaCodigo.curta(l), margem = l.prefix { $0 == " " || $0 == "\t" }, resto = l.dropFirst(margem.count).trimmingCharacters(in: .whitespaces), recuo = margem.count
            if resto.isEmpty { return "" }
            if abertas > 0 { abertas = max(0, abertas + saldo(resto)); return margem + marca }
            if resto.hasPrefix("#") { return dono.map { recuo > $0 } == true || comSegredo(resto) ? margem + "# " + marca : l }
            if resto == "---" || resto == "..." { dono = nil; return l }
            if let d = dono {
                // A lista de uma chave pode ficar na mesma coluna que ela.
                if recuo > d || recuo == d && (resto == "-" || resto.hasPrefix("- ")) { abertas = max(0, saldo(resto)); return margem + soNome(resto) }
                dono = nil
            }
            var corpo = Substring(resto), frente = String(margem)
            while corpo.hasPrefix("- ") { let n = corpo.dropFirst().prefix { $0 == " " }.count + 1; frente += corpo.prefix(n); corpo = corpo.dropFirst(n) }
            if corpo == "-" { return l }
            guard let (nome, inteiro, valor) = chave(corpo) else {
                abertas = max(0, saldo(String(corpo)))
                // Solta e sem ser item de lista, é a continuação de um texto que começou acima.
                if frente == margem, !["]", "}", "[", "{"].contains(corpo) { return margem + marca }
                return frente + (corpo.contains("{") && !soVariaveis(corpo) || igualComSegredo(corpo) ? marca : semComentario(LeitorCompose.mostrar(String(corpo))))
            }
            let secreta = NomeSecreto.parece(nome), fundo = frente.count
            if escondidas.contains(nome.lowercased()) || nome.hasPrefix("x-") && fundo == 0 || valor.hasPrefix("|") || valor.hasPrefix(">") {
                dono = fundo; abertas = max(0, saldo(valor)); return frente + inteiro + ":" + (valor.isEmpty ? "" : " " + marca)
            }
            // "secretaria:" sozinha é o nome de um serviço, e não o de uma senha: o que vem abaixo é conferido pelo próprio nome.
            if valor.isEmpty { return frente + inteiro + ":" }
            abertas = max(0, saldo(valor))
            if secreta || valor.contains("{") && !soVariaveis(Substring(valor)) { dono = fundo; return frente + inteiro + ": " + marca }
            return frente + inteiro + ": " + semComentario(LeitorCompose.mostrar(valor))
        }
    }

    /// O nome, como ele está escrito e o que vem depois dos dois-pontos.
    private static func chave(_ t: Substring) -> (nome: String, inteiro: String, valor: String)? {
        guard let m = t.prefixMatch(of: /(?:"([^"]{1,200})"|'([^']{1,200})'|([^\s"'\[\]{}#&*!|>%@`,][^:#]{0,199}?))\s{0,20}:(?:\s|$)/) else { return nil }
        let inteiro = String(t[..<t[m.range].lastIndex(of: ":")!]).trimmingCharacters(in: .whitespaces)
        return (String(m.1 ?? m.2 ?? m.3 ?? ""), inteiro, t[m.range.upperBound...].trimmingCharacters(in: .whitespaces))
    }
    /// Dentro de `environment` e parecidas, só o nome da variável fica.
    private static func soNome(_ t: String) -> String {
        var frente = "", corpo = Substring(t)
        while corpo.hasPrefix("- ") { frente += "- "; corpo = corpo.dropFirst(2) }
        if let (_, inteiro, _) = chave(corpo), inteiro.count <= 80 { return frente + inteiro + ": " + marca }
        if let m = corpo.prefixMatch(of: /["']?([A-Za-z_][\w.\-]{0,80})=/) { return frente + m.1 + "=" + marca }
        return ["]", "}", "-"].contains(corpo) ? t : frente + marca
    }
    private static func saldo(_ t: String) -> Int { t.utf8.reduce(0) { $0 + ($1 == 123 || $1 == 91 ? 1 : $1 == 125 || $1 == 93 ? -1 : 0) } }
    /// Todas as chaves são de variáveis, como em "${PORTA:-80}:80".
    private static func soVariaveis(_ t: Substring) -> Bool { !t.replacing("${", with: "").contains("{") }
    private static func igualComSegredo(_ t: Substring) -> Bool { t.firstIndex(of: "=").map { NomeSecreto.parece(String(t[..<$0])) } ?? false }
    private static func comSegredo(_ t: String) -> Bool { NomeSecreto.parece(t) || Segredos.esconder(t) != t }
    private static func semComentario(_ t: String) -> String {
        guard let r = t.range(of: " #"), comSegredo(String(t[r.lowerBound...])) else { return t }
        return t[..<r.lowerBound] + " # " + marca
    }
}
