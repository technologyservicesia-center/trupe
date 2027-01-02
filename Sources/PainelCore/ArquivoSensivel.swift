import Foundation

/// Reconhece pelo nome os arquivos que costumam ter segredos. Não abre nenhum.
public enum ArquivoSensivel {
    /// Modelos sem valores de verdade. Cópias (".env.bak") não entram aqui: têm a senha dentro.
    private static let modelos: Set<String> = ["example", "exemplo", "sample", "template", "modelo", "dist", "defaults"]
    private static let copias = [".bak", ".backup", ".old", ".orig", ".save", ".swp", "~"]
    private static let chaves: Set<String> = ["pem", "key", "p12", "pfx", "p8", "ppk", "jks", "keystore", "kdbx", "ovpn"]
    private static let deConta: Set<String> = [".npmrc", ".pypirc", ".netrc", "_netrc", ".pgpass", ".my.cnf", ".git-credentials", ".htpasswd", ".dockercfg", ".vault-token", "token.json", "local.settings.json", "env", "env.txt", "kubeconfig", "wp-config.php", ".zsh_history", ".bash_history", ".psql_history", ".mysql_history", ".dev.vars", ".mcp.json", ".claude.json", "settings.local.json", ".yarnrc.yml", "auth.json", "tokens.json", "database.yml", "database.yaml", "rclone.conf", "wg0.conf", "env.production", "env.local", "api_key.txt", "api-key.txt", "apikey.txt", "apikeys.json"]
    private static let palavras: Set<String> = ["credential", "credentials", "credencial", "credenciais", "secret", "secrets", "segredo", "segredos", "senha", "senhas", "password", "passwords", "passwd", "logins", "bitwarden", "lastpass", "1password"]
    /// Num documento, só o que diz senha com todas as letras: "secret" e "logins" também são assunto de texto comum.
    private static let documentos: Set<String> = ["xlsx", "xls", "ods", "numbers", "docx", "doc", "odt", "pages", "rtf", "pdf", "md"], deDocumento: Set<String> = ["senha", "senhas", "password", "passwords", "credenciais"]
    /// Um "credentials.ts" é código; um "credentials.json" guarda a credencial.
    private static let deDados: Set<String> = ["", "json", "yml", "yaml", "toml", "xml", "ini", "txt", "csv", "properties", "plist"]

    public static func motivo(_ nome: String) -> String? {
        // O Finder grava os acentos separados da letra.
        var n = nome.precomposedStringWithCanonicalMapping.lowercased()
        while true {
            if let c = copias.first(where: { n.hasSuffix($0) && n.count > $0.count }) { n.removeLast(c.count) }
            // ".env cópia 2", "servidor.pem (1)", "chave.pem.txt".
            else if let r = n.firstRange(of: /\s+(c[oó]pia|copy)(\s*\d+)?$|\s*\(\d+\)$/), r.lowerBound > n.startIndex { n = String(n[..<r.lowerBound]) }
            else if n.hasSuffix(".txt"), chaves.contains((String(n.dropLast(4)) as NSString).pathExtension) { n.removeLast(4) }
            else { break }
        }
        let fim = (n as NSString).pathExtension, partes = (n as NSString).deletingPathExtension.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if n == ".envrc" || n.hasSuffix(".env") || [".env.", ".env-", ".env_"].contains(where: n.hasPrefix) {
            // Vale o último pedaço: ".env.example.local" já é o arquivo preenchido.
            let ultimo = n.split { !$0.isLetter && !$0.isNumber }.last { $0 != "env" }.map(String.init)
            return ultimo.map(modelos.contains) == true ? nil : "Costuma guardar as senhas e chaves do projeto."
        }
        if chaves.contains(fim) { return "Costuma ser uma chave ou um certificado privado." }
        if fim != "pub", ["id_rsa", "id_dsa", "id_ecdsa", "id_ed25519"].contains(where: n.hasPrefix) { return "É uma chave de acesso a servidores." }
        if fim == "tfstate" || fim == "tfvars" { return "Costuma guardar senhas dos servidores." }
        // "appsettings.Production.json" tem a conexão do banco; "appsettings.schema.json", não.
        if fim == "json", partes.first == "appsettings", partes.last != "schema", partes.last.map(modelos.contains) != true { return "Costuma guardar credenciais de acesso." }
        let junto = partes.joined()
        if deConta.contains(n) || deDados.contains(fim) && partes.last.map(modelos.contains) != true
            && (!(fim == "txt" ? palavras.subtracting(["segredo", "segredos"]) : palavras).isDisjoint(with: partes) || ["serviceaccount", "adminsdk", "backupcodes", "recoverycodes"].contains(where: junto.contains)) { return "Costuma guardar credenciais de acesso." }
        if documentos.contains(fim), !deDocumento.isDisjoint(with: partes) { return "Costuma guardar senhas." }
        return nil
    }
}
