import Foundation
import Testing
@testable import PainelCore

@Suite struct LeitorComposeTestes {
    func ler(_ t: String) -> (servicos: [ServicoCompose], recados: [String]) { LeitorCompose.ler(t, arquivo: "deploy/compose.yml") }

    @Test func leOEstiloDosProjetosDaqui() {
        let r = ler("""
        # Comentário com services: dentro
        name: loja
        services:
          servidor:
            image: loja:atual   # a versão
            depends_on: { banco: { condition: service_healthy } }
            environment:
              DATABASE_URL: postgres://loja:inventada9@banco/loja
              # comentário no meio
              TOKEN: ${TOKEN:?falta}
            volumes: ["midia:/dados/midia", './a b:/x:ro']
            networks: [interna, entrada]
            logging: { driver: json-file, options: { max-size: 10m, max-file: "3" } }
          banco:
            image: "postgres:16-alpine"
            command: [postgres, -c, log_error_verbosity=terse]
            ports:
            - "127.0.0.1:5432:5432"
            - 8080:80
            - 9000
            volumes:
              - banco:/var/lib/postgresql/data
            healthcheck: { test: ["CMD-SHELL", "pg_isready -U loja"], interval: 5s }

          app:
            build:
              context: .
            depends_on:
              - banco
              - servidor
        volumes:
          banco:
        """)
        #expect(r.recados.isEmpty)
        #expect(r.servicos == [
            ServicoCompose(nome: "servidor", imagem: "loja:atual", depende: ["banco"], volumes: ["midia:/dados/midia", "./a b:/x:ro"], arquivo: "deploy/compose.yml", linha: 4),
            ServicoCompose(nome: "banco", imagem: "postgres:16-alpine", portas: ["127.0.0.1:5432:5432", "8080:80", "9000"], volumes: ["banco:/var/lib/postgresql/data"], arquivo: "deploy/compose.yml", linha: 14),
            ServicoCompose(nome: "app", imagem: nil, depende: ["banco", "servidor"], arquivo: "deploy/compose.yml", linha: 25),
        ])
    }
    @Test func portasEVolumesPorExtenso() {
        let r = ler("""
        services:
          web:
            image: nginx
            ports:
              - target: 80
                published: "8080"
                protocol: tcp
              - { target: 53, published: 5353, protocol: udp, host_ip: 127.0.0.1 }
              - target: 443
            volumes:
              - type: bind
                source: ./site
                target: /usr/share/nginx/html
                read_only: true
              - { type: tmpfs, target: /tmp }
        """)
        #expect(r.recados.isEmpty && r.servicos.first?.portas == ["8080:80", "127.0.0.1:5353:53/udp", "443"] && r.servicos.first?.volumes == ["./site:/usr/share/nginx/html:ro", "/tmp"])
    }
    @Test func ancorasEFusao() {
        let r = ler("""
        x-base: &base
          image: loja:1
          volumes: &vol
            - dados:/dados
        services:
          a:
            <<: *base
            ports: ["80:80"]
          b: { <<: [*base], image: outra:2 }
          c:
            <<: *base
            volumes: *vol
        """)
        #expect(r.recados.isEmpty && r.servicos.map(\.imagem) == ["loja:1", "outra:2", "loja:1"] && r.servicos.allSatisfy { $0.volumes == ["dados:/dados"] } && r.servicos[0].portas == ["80:80"])
    }
    @Test func aceitaWindowsMarcaDeInicioEDocumento() {
        let r = ler("\u{FEFF}---\r\nservices:\r\n  a:\r\n    image: x\r\n    ports:\r\n      - \"1:1\"\r\n---\r\nservices:\r\n  b: {}\r\n")
        #expect(r.recados.isEmpty && r.servicos == [ServicoCompose(nome: "a", imagem: "x", portas: ["1:1"], arquivo: "deploy/compose.yml", linha: 3)])
    }

    // MARK: segredos

    @Test func nadaDoAmbienteSai() {
        let r = ler("""
        x-amb: &amb
          image: base:1
        services:
          a:
            image: *senha
            environment: &env
              SENHA_BANCO: &senha inventada-111
              image: inventada-222
            command: ["--password", &cmd "inventada-333"]
            depends_on: *env
          b:
            <<: *env
            environment: ["TOKEN=inventada-444", "X=inventada-555"]
            volumes: [*cmd]
          c:
            env_file: [inventada-666.env]
            build: { context: ., args: { CHAVE: inventada-777 } }
        """)
        #expect(r.servicos.map(\.nome) == ["a", "b", "c"] && !"\(r)".contains("inventada") && !"\(r)".contains("SENHA_BANCO"))
        #expect(r.servicos.allSatisfy { $0.imagem == nil } && !r.recados.isEmpty)
    }
    @Test func variaveisFicamMasSenhaPadraoNao() {
        for t in ["${PORTA:-80}:80", "${IMG:-postgres:16-alpine}", "${DIR:-./dados}:/dados", "$PORTA:80", "${TAG:-v1.2.3}", "${A:-${B:-3000}}:3000", "${PORTA:?diga a porta}", "${SENHA}:x"] { #expect(LeitorCompose.mostrar(t) == t, "\(t)") }
        #expect(LeitorCompose.mostrar("${DB_PASSWORD:-abc}:1") == "${DB_PASSWORD:-[escondido]}:1")
        #expect(LeitorCompose.mostrar("x${X:-${API_KEY-abc}}") == "x${X:-${API_KEY-[escondido]}}")
        for t in ["${X:-Abc123!x}", "${X:-postgres://loja:inventada@banco/x}", "${X:-abcdef0123456789abcdef0123}", "${X:-Abc123!x", "${A:-${B:-${C:-${D:-${E:-${F:-${G:-inventada}}}}}}}"] { #expect(LeitorCompose.mostrar(t).contains(Segredos.marca), "\(t)") }
        #expect(!LeitorCompose.mostrar("postgres://loja:inventada9@banco/x").contains("inventada9"))
        #expect(LeitorCompose.mostrar("a\u{202E}b\u{0}c\u{200B}") == "abc")
    }
    @Test func nomesDeSegredo() {
        for n in ["senha", "senha_hash", "SenhaHash", "tokenAcesso", "API_KEY", "apiKey", "apikey", "chave", "CPF", "cpf_paciente", "codigo_hmac", "Secret", "jwt", "credenciais", "passwordHash", "session_key"] { #expect(NomeSecreto.parece(n), "\(n)") }
        for n in ["nome", "monkey", "passagem", "keyboard", "pinta", "email", "PORTA", "criado_em", "turkey", ""] { #expect(!NomeSecreto.parece(n), "\(n)") }
    }

    // MARK: tortos e hostis

    @Test func oQueNaoEntendeViraRecado() {
        var r = ler("services:\n  a:\n    image: x\n    ports: 80\n  b:\n\timage: y\n  c: solto\n  a:\n    image: z\n")
        #expect(r.servicos.map(\.nome) == ["a", "b"] && r.servicos.first?.imagem == "x")
        #expect(r.recados == ["Não entendi as linhas 4, 6, 7 e 8 de deploy/compose.yml."])
        r = ler("services:\n  a:\n    image: [x\n  b:\n    image: y\n")
        #expect(r.servicos.map(\.imagem) == [nil, "y"] && r.recados == ["Não entendi a linha 3 de deploy/compose.yml."])
        r = ler("services:\n  a:\n    image: \"senha-inventada\n    ports: [1\n")
        #expect(!"\(r)".contains("inventada") && r.recados.count == 1)
        r = ler("include: [../outro.yml]\nservices:\n  a: { extends: { file: ../../x.yml, service: y } }\n")
        #expect(r.servicos.map(\.nome) == ["a"] && r.recados.count == 2 && r.recados[0].contains("include") && r.recados[1].contains("a copia"))
        for t in ["", "# nada", "web:\n  image: x", "[1, 2]", "só um texto"] { #expect(ler(t).servicos.isEmpty && ler(t).recados == ["Não achei serviços em deploy/compose.yml."], "\(t)") }
        for t in ["\0\u{1}{{{{", "- - - -", "services: *nada", "{", "\"", "'", "&", "*", "|", ": :", "services:\n - a", "? a\n: b", "services: {a: {image: ", "%YAML 1.2", "a: &x\nb: *x", "\u{FEFF}", "- ", "-", "  -\n -\n-"] { _ = ler(t) }
    }
    /// Cópia de cópia de cópia: o "bilhão de risadas" do YAML.
    @Test(.timeLimit(.minutes(1))) func arquivosFeitosParaTravar() {
        var t = "a0: &a0 {image: x}\n"
        for i in 1...60 { t += "a\(i): &a\(i) {<<: [\((0..<9).map { _ in "*a\(i - 1)" }.joined(separator: ", "))]}\n" }
        t += "services:\n" + (0..<100).map { "  s\($0): {<<: *a60}\n" }.joined()
        let c = ContinuousClock(); var quantos = 0
        #expect(c.measure { quantos = ler(t).servicos.count } < .seconds(5))
        #expect(quantos == 100)
        let cheio = LeitorCompose.limite
        for x in [String(repeating: "[", count: cheio), String(repeating: "- ", count: cheio / 2), String(repeating: "{a: ", count: cheio / 4), String(repeating: "a:\n", count: cheio / 3), String(repeating: "\"\n", count: cheio / 2),
                  (0..<700).map { String(repeating: " ", count: $0 % 350) + "a\($0):\n" }.joined(), "services:\n  a:\n    image: " + String(repeating: "${", count: cheio / 3), String(repeating: "${A:-", count: cheio / 5),
                  "services:\n" + String(repeating: "  a: [\n", count: cheio / 8), String(repeating: "&a ", count: cheio / 3), String(repeating: "  # x\n", count: cheio / 6)] {
            #expect(c.measure { _ = ler(x) } < .seconds(5), "\(x.prefix(12))")
        }
        #expect(ler("services:\n" + String(repeating: " ", count: cheio)) == ([], ["deploy/compose.yml é grande demais para mostrar aqui."]))
        let muitos = ler("services:\n" + (0..<150).map { "  s\($0): {image: x}\n" }.joined())
        #expect(muitos.servicos.count == LeitorCompose.maximo && muitos.recados.count == 1)
    }
    /// Cada âncora embrulha a anterior: milhares de níveis que não estão escritos derrubavam o app ao desmontar a lista.
    @Test(.timeLimit(.minutes(1))) func ancorasEmpilhadas() {
        for n in [1000, 9000] {
        for t in ["x: [&a [1]" + String(repeating: ", &a [*a]", count: n) + "]\n", "x: [&a {b: 1}" + String(repeating: ", &a {b: *a}", count: n) + "]\n", "a0: &a 1\n" + (1..<n).map { "a\($0): &a\n  - *a\n" }.joined(), "a0: &a 1\n" + (1..<n).map { "a\($0): &a\n  b: *a\n" }.joined()] {
            // Com nove mil, o limite de itens já corta o que vem depois.
            let r = ler(t + "services:\n  s: {image: x}\n").servicos.map(\.imagem); if n == 1000 { #expect(r == ["x"], "\(t.prefix(20))") }
        }
        var l = LeitorYAML(Array(("{\"x\":[&a [1]" + String(repeating: ",&a [*a]", count: n) + "]}").utf8)); _ = l.json()
        }
        // Um uso comum, com âncora dentro de âncora, continua valendo.
        #expect(ler("a: &a {image: x}\nb: &b {c: [*a, *a]}\nservices:\n  s: *a\n").servicos.map(\.imagem) == ["x"])
    }

    // MARK: o arquivo na tela

    @Test func arquivoSemSenhas() {
        let t = """
        # senha do banco: inventada-1
        x-comum: &comum
          SMTP: inventadadois
        services:
          secretaria-escola:
            image: "loja/api:${TAG:-1}"
            container_name: secretaria
            ports: ["80:80", "443:443"]
            environment:
              DB_PASS: Inventada3!
              JWT_KEY: Inventada4
              MYSQL_ROOT_PASSWORD: inventadacinco
              APELIDO: inventadaseis
              TEXTO: |
                inventadasete
            restart: always # senha inventadaoito
          banco:
            environment:
            - POSTGRES_PASSWORD=inventada9
            - "OUTRA=inventadadez"
            command: ["--requirepass", "inventadaonze"]
            healthcheck: { test: ["CMD", "x", "-pinventadadoze"] }
            env_file: .env
            build:
              context: .
              args: { CHAVE: inventadatreze,
                OUTRO: inventadaquatorze }
            depends_on:
              - secretaria-escola
            url: postgres://loja:inventada15@banco/x
            senha:
              inventadadezesseis
            volumes:
              - dados:/var/lib
        volumes: {dados: {}}
        """
        let l = ComposeSemSenhas.linhas(t), junto = l.joined(separator: "\n")
        #expect(l.count == t.components(separatedBy: "\n").count && !junto.lowercased().contains("inventada"), "\(junto)")
        for x in ["  secretaria-escola:", "    image: \"loja/api:${TAG:-1}\"", "    container_name: secretaria", "    ports: [\"80:80\", \"443:443\"]", "      DB_PASS: •••", "    - POSTGRES_PASSWORD=•••", "    env_file: .env", "      context: .", "      - secretaria-escola", "      - dados:/var/lib"] { #expect(l.contains(x), "\(x)") }
        #expect(ComposeSemSenhas.linhas(t, ate: 5).count == 5)
    }
    /// Em JSON, numa linha só, sem recuo ou estragado: na dúvida, some.
    @Test func arquivoTortoTambemNaoMostra() {
        for t in ["{\"services\": {\"a\": {\"environment\": {\"X\": \"inventada\"}}}}", "{\n\"services\": {\n\"a\": {\n\"environment\": {\n\"X\": \"inventada\"\n}}}}", "services:\r\n  a:\r\n    environment:\r\n      X: inventada\r\n",
                  "environment: {\nX: inventada\n}", "a:\n\tenvironment:\n\t\tX: inventada", "a:\n  command: >\n    x\n    --senha inventada", "- environment:\n    X: inventada", "a: \"\n inventada\"", "SENHA=inventada", "- TOKEN=inventada", "a: [x,\n  inventada]", "\"db_pass\": inventada", "'api key': inventada", "a: ${SENHA:-inventada}"] {
            #expect(!ComposeSemSenhas.linhas(t).joined().contains("inventada"), "\(t)")
        }
        let c = ContinuousClock()
        for x in ["[", "- ", "a: ", "{", "\"", "${", " ", "\t", "#", "'a"] { #expect(c.measure { _ = ComposeSemSenhas.linhas(String(repeating: x, count: 200_000)) } < .seconds(3), "\(x)"); #expect(c.measure { _ = ComposeSemSenhas.linhas(String(repeating: x + "\n", count: 60_000), ate: 500) } < .seconds(3), "\(x)") }
    }
}
