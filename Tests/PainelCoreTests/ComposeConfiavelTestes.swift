import Foundation
import Testing
@testable import PainelCore

/// Um Compose de fora só sobe se tudo nele for conhecido. Nenhum teste chama o Docker.
@Suite(.timeLimit(.minutes(1))) struct ComposeConfiavelTestes {
    let p: ProjetoDeTeste
    init() throws {
        p = try ProjetoDeTeste()
        for n in ["deploy/src/Dockerfile", "deploy/app.env", "dados/x", "Dockerfile"] { try p.criar(n) }
        try Data("x".utf8).write(to: p.fora.appending(path: "segredo.env"))
    }
    func ler(_ t: String) -> ComposeConfiavel.Leitura { ComposeConfiavel.ler(t, arquivo: p.pasta.appending(path: "deploy/compose.yml"), projeto: p.pasta) }
    func motivos(_ t: String) -> [String] { ComposeConfiavel.motivos(t, arquivo: p.pasta.appending(path: "deploy/compose.yml"), projeto: p.pasta) }
    /// Um serviço só, com as linhas dadas dentro dele.
    func servico(_ l: String, _ resto: String = "") -> [String] { motivos("services:\n  web:\n    image: x\n" + l.split(separator: "\n").map { "    \($0)\n" }.joined() + resto) }

    @Test func osProjetosComunsSobem() {
        let r = ler("""
        # A loja
        name: loja-1
        x-comum: &comum
          restart: unless-stopped
          logging: { driver: json-file, options: { max-size: 10m, max-file: "3" } }
        services:
          servidor:
            <<: *comum
            build: { context: ./src, dockerfile: Dockerfile, args: { VERSAO: "${VERSAO:-1}" } }
            image: loja:${TAG:-atual}   # a versão
            depends_on: { banco: { condition: service_healthy } }
            env_file: [app.env]
            environment:
              DATABASE_URL: postgres://loja:${SENHA:?falta}@banco/loja
            ports: ["127.0.0.1:3000:3000", "8080:80"]
            volumes: ["midia:/dados/midia", './src:/app:ro', "../dados:/dados", "/cache", { type: bind, source: ./novo, target: /n, bind: { create_host_path: true } }, { type: tmpfs, target: /tmp }]
            networks: { interna: { ipv4_address: 10.0.0.10 }, web: }
            cap_drop: [ALL]
            cap_add: [CHOWN, CAP_SETUID, NET_BIND_SERVICE]
            security_opt: ["no-new-privileges:true"]
            privileged: false
            read_only: true
            mem_limit: 512m
            deploy: { resources: { limits: { cpus: "0.5", memory: 256M } } }
          banco:
            <<: [*comum]
            image: "postgres:16-alpine"
            command: [postgres, -c, log_error_verbosity=terse]
            environment:
            - TEXTO=a
            healthcheck: { test: ["CMD-SHELL", "pg_isready -U loja"], interval: 5s }
            volumes:
              - banco:/var/lib/postgresql/data
            entrypoint: |
              sh -c "a: b"
        networks:
          interna:
            internal: true
            ipam:
              config:
                - subnet: 10.0.0.0/24
          web: { external: true }
          outra: { external: { name: loja_padrao } }
        volumes:
          banco:
          midia: { driver: local }
        secrets:
          chave: { file: ./app.env }
        """)
        #expect(r.motivos == [] && r.nome == "loja-1" && r.redesDeFora == ["web", "loja_padrao"] && r.servicos.map(\.nome) == ["servidor", "banco"])
        #expect(motivos("\u{FEFF}---\r\nservices:\r\n  a:\r\n    image: x\r\n") == [] && motivos(#"{"services": {"a": {"image": "x", "ports": ["80:80"]}}}"#) == [])
        // Sem nome escrito, vale o da pasta, do jeito que o Docker o limpa.
        #expect(ler("services: { a: { image: x } }").nome == "deploy")
        #expect(ComposeConfiavel.nomeDaPasta("_Minha Loja.2") == "minhaloja2" && ComposeConfiavel.nomeDaPasta("日本") == nil && ComposeConfiavel.nomeDaPasta("--x") == "x")
    }

    /// Um Compose hostil para cada motivo, com um pedaço da frase que a pessoa lê.
    @Test func cadaPedidoPerigosoTemUmMotivo() throws {
        try FileManager.default.createSymbolicLink(at: p.pasta.appending(path: "deploy/atalho"), withDestinationURL: p.fora)
        try FileManager.default.createSymbolicLink(at: p.pasta.appending(path: "deploy/quebrado"), withDestinationURL: p.base.appending(path: "nada"))
        try FileManager.default.createDirectory(at: p.base.appending(path: "projeto-2"), withIntermediateDirectories: true)
        for (l, frase) in [
            ("volumes: [\"/etc:/x\"]", "fora do projeto: /etc"), ("volumes: [\"~/.ssh:/x\"]", "fora do projeto"), ("volumes: [\"../../fora:/x\"]", "fora do projeto"), ("volumes: [\"./src/../../../fora:/x\"]", "fora do projeto"), ("volumes: [\"/:/x\"]", "fora do projeto"),
            ("volumes: [\"./atalho:/x\"]", "fora do projeto"), ("volumes: [\"./atalho/novo:/x\"]", "fora do projeto"), ("volumes: [\"./quebrado:/x\"]", "fora do projeto"), ("volumes: [\"../../projeto-2:/x\"]", "fora do projeto"), ("volumes: [{ type: bind, source: /etc, target: /x }]", "fora do projeto: /etc"),
            ("volumes: [\"/var/run/docker.sock:/var/run/docker.sock\"]", "mandar no Docker"), ("volumes: [\"~/.docker/run/docker.sock:/x\"]", "mandar no Docker"), ("use_api_socket: true", "mandar no Docker"),
            ("volumes: [\"${CASA}:/x\"]", "variável"), ("volumes: [\"${CASA:-./src}:/x\"]", "variável"), ("volumes: [{ type: bind, source: $CASA, target: /x }]", "variável"), ("volumes: [{ type: volume, source: \"${X}\", target: /x }]", "variável"), ("env_file: ${X}", "variável"),
            ("volumes: [\"./src:/x:shared\"]", "não entendeu"), ("volumes: [\"a:/x:/y\"]", "não entendeu"), ("volumes: [\"dados:x\"]", "não entendeu"), ("volumes: [{ type: npipe, source: x, target: /x }]", "não entendeu"), ("volumes: [{ type: bind, source: ./src, target: /x, bind: { propagation: rshared } }]", "propagation"),
            ("env_file: ../../fora/segredo.env", "lê um arquivo do Mac"), ("env_file: [{ path: ~/.aws/credentials, required: false }]", "lê um arquivo do Mac"),
            ("privileged: true", "administrador"), ("privileged: ${X:-true}", "administrador"), ("privileged: yes", "administrador"),
            ("network_mode: host", "do próprio Mac"), ("network_mode: \"container:abc\"", "do próprio Mac"), ("network_mode: \"${X}\"", "do próprio Mac"), ("network_mode: \"service:${X}\"", "do próprio Mac"), ("pid: host", "do próprio Mac"), ("ipc: host", "do próprio Mac"), ("uts: host", "do próprio Mac"), ("userns_mode: host", "do próprio Mac"), ("cgroup: host", "do próprio Mac"),
            ("devices: [\"/dev/disk0:/dev/disk0\"]", "aparelhos"), ("gpus: all", "aparelhos"), ("deploy: { resources: { reservations: { devices: [{ capabilities: [gpu] }] } } }", "aparelhos"),
            ("cap_add: [SYS_ADMIN]", "cap_add"), ("cap_add: [ALL]", "cap_add"), ("cap_add: [\"${X}\"]", "cap_add"), ("security_opt: [\"seccomp:unconfined\"]", "proteção"),
            ("volumes_from: [\"container:outro\"]", "outros containers"), ("extends: { file: ../../x.yml, service: y }", "extends"), ("logging: { driver: syslog }", "registros"),
            ("provider: { type: qualquer }", "“provider”"), ("credential_spec: { file: x }", "“credential_spec”"), ("post_start: [{ command: x, privileged: true }]", "“post_start”"), ("Privileged: true", "“Privileged”"),
            ("build: ../..", "fora do projeto"), ("build: https://exemplo.com/x.git", "internet"), ("build: github.com/x/y", "internet"), ("build: ./nada", "não existe"), ("build: { context: ./src, dockerfile: ../../../fora/segredo.env }", "fora do projeto"), ("build: { context: \"${X}\" }", "variável"), ("build: { context: ./src, dockerfile: $X }", "variável"),
            ("build: { context: ./src, ssh: [default] }", "ssh"), ("build: { context: ./src, network: host }", "do próprio Mac"), ("build: { context: ./src, additional_contexts: { x: / } }", "“additional_contexts”"), ("build: { context: ./src, cache_to: [\"type=local,dest=/tmp/x\"] }", "“cache_to”"), ("build: { context: ./src, entitlements: [security.insecure] }", "administrador"),
        ] { let m = servico(l); #expect(m.count == 1 && m[0].contains(frase) && m[0].contains("“web”") != m[0].contains("não entendeu") && m[0].hasSuffix("linha 4)."), "\(l) → \(m)") }
        for (t, frase) in [
            ("include: [../outro.yml]\n", "include"), ("models: { x: { model: y } }\n", "“models”"), ("name: ${X}\n", "nome do projeto"), ("name: --help\n", "nome do projeto"), ("name: Loja\n", "nome do projeto"),
            ("volumes: { d: { driver_opts: { type: none, o: bind, device: /etc } } }\n", "pasta do Mac"), ("volumes: { d: { driver: outro } }\n", "pasta do Mac"), ("volumes: { d: { external: true } }\n", "outro projeto"), ("volumes: { d: { name: clinica_dados } }\n", "outro projeto"),
            ("networks: { default: { name: host, external: true } }\n", "do próprio Mac"), ("networks: { host: { external: true } }\n", "do próprio Mac"), ("networks: { a: { external: { name: host } } }\n", "do próprio Mac"), ("networks: { a: { name: \"${X}\" } }\n", "do próprio Mac"), ("networks: { a: { driver: macvlan } }\n", "do próprio Mac"), ("networks: { a: { driver: \"${X}\" } }\n", "do próprio Mac"),
            ("secrets: { a: { file: ../../fora/segredo.env } }\n", "lê um arquivo do Mac"), ("configs: { a: { file: /etc/passwd } }\n", "lê um arquivo do Mac"), ("secrets: { a: { external: true } }\n", "“external”"),
        ] { let m = servico("", t); #expect(m.count == 1 && m[0].contains(frase), "\(t) → \(m)") }
        for t in ["", "# nada", "services:", "services: []", "[1]", "web: { image: x }", "services: { a: }"] { #expect(!motivos(t).isEmpty, "\(t)") }
    }

    /// O que a Trupe leria de um jeito e o Docker de outro. Sem recusar, o pedido escondido passaria.
    @Test func disfarcesNaoPassam() {
        let base = "services:\n  web:\n    image: x\n"
        for t in [
            base + "---\nservices:\n  web:\n    privileged: true\n", base + "...\n---\na: 1\n", "--- {services: {web: {privileged: true}}}\n" + base, "%YAML 1.1\n---\n" + base,
            base + "    labels: x # nada\r    privileged: true\n", base + "    labels: x # nada\u{85}    privileged: true\n", base + "    labels: x # nada\u{2028}    privileged: true\n", base + "    labels: x\t# y\n",
            // Dentro das aspas, a linha que começa com "#" ainda é texto, e o que vem depois vale.
            "services:\n  web: { command: \"abc\n    # \", privileged: true, labels: \"\n    x\" }\n",
            base + "    volumes:\n      - type: bind\n        source: !!binary L2V0Yw==\n        target: /x\n", base + "    volumes: [!!binary L2V0Yzoveg==]\n",
            base + "    volumes: { a: 1, a: 2 }\n", "services: { web: { image: x, labels: 1, labels: 2 } }\n", base + "    command: |1\n     a\n", base + "    image: y\n",
            base + "    volumes: [\"\\x2fetc:/x\"]\n", base + "    volumes:\n      - |\n        /etc:/x\n", base + "    volumes: [\"$\u{301}{X}:/x\"]\n", base + "    volumes: [\"/\u{301}../../etc:/x\"]\n", base + "    volumes: [\"./a/\u{301}/../../../../fora:/x\"]\n",
            base + "    ? privileged\n    : true\n", base + "    \"priv\\x69leged\": true\n", base + "    volumes:\n      - &x type: bind\n        source: /etc\n", base + "    volumes: *nada\n",
            // Escondido numa cópia, em qualquer altura.
            "x-a: &a { privileged: true }\nservices:\n  web:\n    <<: *a\n    privileged: false\n", "x-a: &a { pid: host }\nx-b: &b { <<: *a }\nx-c: &c { <<: [*b] }\nx-d: &d { <<: *c }\nservices:\n  web: { <<: *d, image: x }\n", "x-a: &a [\"/etc:/x\"]\nservices:\n  web: { image: x, volumes: *a }\n",
            "x-a: &a { web: { image: x, pid: host } }\nservices:\n  <<: *a\n", "x-a: &a { include: [x.yml] }\n<<: *a\n" + base,
        ] { #expect(!motivos(t).isEmpty, "\(t)") }
    }
    /// Achados na auditoria, e confirmados com o próprio Compose: cada um subiria com o Mac inteiro nas mãos.
    @Test func disfarcesDaAuditoria() {
        let base = "services:\n  web:\n    image: x\n", muito = String(repeating: "a", count: 100)
        for t in [
            // Um nome "x-" num volume é um volume de verdade.
            base + "    volumes: [\"x-d:/mac\"]\nvolumes:\n  x-d: { driver_opts: { type: none, o: bind, device: /Users } }\n", base + "networks:\n  x-r: { name: host, external: true }\n", base + "secrets:\n  x-s: { file: /etc/passwd }\n", base + "configs:\n  x-c: { file: /etc/passwd }\n",
            // "#" colado num sinal abre um comentário para o Docker.
            "services: { web: { image: x,#a\n    privileged: true } }\n", "services: { web: { image: x, labels: [#a\n    a], privileged: true } }\n", "services: { web: { image: \"x\"#, a: b\n    , privileged: true } }\n",
            base + "    labels: { &l \"/:/mac\": 1 }\n    volumes: [*l]\n", base + "    labels:\n      ? &l \"/:/mac: ro\"\n    volumes: [*l]\n", base + "    labels: { ? &l \"/:/mac\" : 1 }\n    volumes: [*l]\n",
            // Cortados na mesma altura, os dois nomes seriam iguais para nós.
            "x-a: &\(muito)1 /:/mac\nx-b: &\(muito)2 a:/b\n" + base + "    volumes: [*\(muito)1]\n",
            base + "    volumes: [\"dados\u{A0}:/x\"]\n", base + "    volumes: [\"dados\\t:/x\"]\n", base + "    volumes: [\"dados\\n:/x\"]\n", base + "    volumes: [dados\u{3000}:/x]\n",
            base + "    networks: [r]\nnetworks:\n  r:\n    \"n\\x61me\": host\n    external: true\n", base + "networks:\n  \"h\\x6fst\": { external: true }\n",
            // O mesmo nome duas vezes, e um campo que vem também pela cópia.
            "x-a: &a a:/b\nx-b: &a /:/mac\n" + base + "    volumes: [*a]\n", "x-a: &a { source: /etc }\n" + base + "    volumes:\n      - { <<: *a, type: bind, source: ./dados, target: /x }\n",
        ] { #expect(!motivos(t).isEmpty, "\(t)") }
        // Um caminho que só sai do projeto depois de 4.000 letras, e nomes com uma letra que ninguém vê.
        let longe = "./dados/" + String(repeating: "a/../", count: 820) + String(repeating: "../", count: 12) + "etc"
        for t in [base + "    volumes: [ { type: bind, source: \(longe), target: /mac } ]\n", base + "    volumes: [\(longe):/mac]\n", base + "    volumes: [./dados\u{200B}:/x]\n", base + "    volumes: [\"./dados\u{200B}:/x\"]\n", base + "    volumes:\n      - ./dados\u{200B}\n", base + "    \u{2060}labels: x\n",
                  // O que a pergunta não conseguiria mostrar.
                  "services:\n  web:\n    command: &p [\"5432:5432\"]\n    entrypoint: &i de-fora/imagem\n    image: *i\n    ports: *p\n"] { #expect(!motivos(t).isEmpty, "\(t.prefix(200))") }
        // Um endereço ou uma senha com "#" no meio continua sendo um texto comum.
        #expect(servico("environment: { COR: a#b, ENDERECO: \"http://x/#a\" }\nlabels: { x-nota: ok }\n") == [] && motivos("x-nota: a\n" + base) == [])
    }
    @Test func aEnvDoProjetoNaoPodeSerAtalho() throws {
        let t = "services: { a: { image: x } }", env = p.pasta.appending(path: "deploy/.env")
        try p.criar("deploy/.env", "SENHA=inventada-1"); #expect(motivos(t) == [])
        try FileManager.default.removeItem(at: env); try FileManager.default.createSymbolicLink(at: env, withDestinationURL: p.fora.appending(path: "segredo.env"))
        #expect(motivos(t).count == 1 && motivos(t)[0].contains(".env"))
    }
    @Test func leDoDiscoSemSairDoProjeto() throws {
        let u = try p.criar("compose.yml", "services: { a: { image: x } }"); #expect(ComposeConfiavel.ler(u, projeto: p.pasta).motivos == [])
        // O que foi conferido faz parte da resposta: mudou o arquivo, mudou a leitura.
        let antes = ComposeConfiavel.ler(u, projeto: p.pasta); try p.criar("compose.yml", "services: { a: { image: x } } # outro"); #expect(ComposeConfiavel.ler(u, projeto: p.pasta) != antes)
        for d in [Data([0xFF, 0xFE, 0x73, 0]), Data(repeating: 32, count: LeitorCompose.limite + 1)] { try p.criar("compose.yml", d); #expect(ComposeConfiavel.ler(u, projeto: p.pasta).motivos.count == 1) }
        let fora = p.fora.appending(path: "compose.yml"); try Data("services: { a: { image: x } }".utf8).write(to: fora); #expect(!ComposeConfiavel.ler(fora, projeto: p.pasta).motivos.isEmpty)
        #expect(!ComposeConfiavel.ler(p.pasta.appending(path: "nada.yml"), projeto: p.pasta).motivos.isEmpty)
    }
    /// Os do Mac de quem desenvolve, só lendo: `PROJETOS=~/Projetos swift test --filter osProjetosDoMac`. Mostra os motivos, nunca o conteúdo.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PROJETOS"] != nil)) func osProjetosDoMac() throws {
        let base = URL(filePath: ((ProcessInfo.processInfo.environment["PROJETOS"] ?? "") as NSString).expandingTildeInPath)
        for u in try FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) {
            for a in Set(DetectorProjeto.olhar(u).servicos.map(\.arquivo)).sorted() { let r = ComposeConfiavel.ler(u.appending(path: a), projeto: u); print("== \(u.lastPathComponent)/\(a): \(r.nome ?? "-") redes \(r.redesDeFora) motivos \(r.motivos)") }
        }
    }
    /// Para comparar com o próprio Compose (`docker-compose config`), com arquivos inventados numa pasta: `JUIZ=pasta`. Escreve em `aceitos.txt` os que a Trupe deixaria subir.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["JUIZ"] != nil)) func osQueSeriamAceitos() throws {
        let base = URL(filePath: ProcessInfo.processInfo.environment["JUIZ"] ?? ""), nomes = try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasSuffix(".yml") }.sorted()
        try nomes.filter { ComposeConfiavel.ler(base.appending(path: $0), projeto: base).motivos.isEmpty }.joined(separator: "\n").write(to: base.appending(path: "aceitos.txt"), atomically: true, encoding: .utf8)
    }
    @Test func motivosCurtosESemSenha() {
        let m = servico("env_file: ~/\u{202E}x\nvolumes: [\"/x/postgres://loja:inventada9@banco/y\"]"); #expect(!m.isEmpty && !"\(m)".contains("inventada9") && !"\(m)".contains("\u{202E}"))
        let muitos = servico((0..<30).map { "opcao\($0): 1" }.joined(separator: "\n")); #expect(muitos.count == 9 && muitos.last == "E mais 22 motivos parecidos.")
    }
    @Test func arquivosFeitosParaTravar() {
        var t = "a0: &a0 {image: x}\n"
        for i in 1...60 { t += "a\(i): &a\(i) {<<: [\((0..<9).map { _ in "*a\(i - 1)" }.joined(separator: ", "))]}\n" }
        t += "services:\n" + (0..<100).map { "  s\($0): {<<: *a20}\n" }.joined()
        let c = ContinuousClock(), cheio = LeitorCompose.limite
        var m: [String] = []; #expect(c.measure { m = motivos(t) } < .seconds(5)); #expect(!m.isEmpty)
        for x in [String(repeating: "[", count: cheio), String(repeating: "- ", count: cheio / 2), String(repeating: "a:\n", count: cheio / 3), String(repeating: "\"\n", count: cheio / 2), "services:\n  a:\n    volumes: [" + String(repeating: "x, ", count: cheio / 4) + "]", "services: {a: {volumes: [\"" + String(repeating: "../", count: cheio / 4) + ":/x\"]}}", "services: {a: {volumes: [\"" + String(repeating: "a/", count: cheio / 3) + ":/x\"]}}"] {
            #expect(c.measure { _ = motivos(x) } < .seconds(5), "\(x.prefix(20))")
        }
    }
}
