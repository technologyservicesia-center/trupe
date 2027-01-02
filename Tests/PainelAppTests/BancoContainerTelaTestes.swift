import AppKit
@testable import PainelCore
import SwiftUI
import Testing
@testable import PainelApp

/// O banco de um container pela tela. O Docker é de mentira: ele responde como um Postgres e anota só o que mandaria gravar.
extension RolagemTestes {
    private typealias NoAr = (m: ModeloPainel, e: EspacoProjeto, w: NSWindow, h: NSView, u: URL)
    private func ps(_ m: ModeloPainel, _ estado: String, id: String = "b", imagem: String = "postgres:16-alpine") throws {
        let p = try #require(m.codigo.aberto?.pasta.path)
        try porNaLoja(m.casa, "ps.json", #"{"ID":"\#(String(repeating: id, count: 64))","Names":"loja-db-1","Image":"\#(imagem)","State":"\#(estado)","Status":"Up 3 hours","Ports":"","Labels":"com.docker.compose.project=loja,com.docker.compose.service=db,com.docker.compose.project.working_dir=\#(p)"}"# + "\n")
    }
    private func subirBanco(_ l: Double = 960, _ a: Double = 640, claro: Bool = temaDaRodada == .light, estado: String = "running", abrir: Bool = true) async throws -> NoAr {
        let (m, e, w, h) = try await abrirLoja(l, a, claro: claro, git: false), f = e.ferramentas, c = m.casa.path
        try ps(m, estado)
        try #"""
        #!/bin/sh
        case "$1" in ps) cat '\#(c)/ps.json'; exit 0;; exec) ;; *) exit 0;; esac
        q=$(cat); marca=$(printf %s "$*" | grep -o 'trupe[0-9a-f]\{32\}' | head -1); k=$(printf %s "$q" | grep -o 'trupe[0-9a-f]\{32\}' | head -1); cod=0
        conta() { printf '%s  P0001: %s={"linhas" : %s, "mudou" : %s, "tabelas" : [%s]}\n' "$1" "$k" "$2" "$3" "$4" >&2; }
        gravou() { conta NOTICE: "$1" "$2" "$tem"; printf '%s\n' "$q" >> '\#(c)/gravou'; }
        tem='"public.clientes", "public.registros"'
        nome=$(cat '\#(c)/nome' 2>/dev/null || echo 'Cliente 1')
        case "$q" in
        *'LIMIT 20001'*) printf 'a,b,c,d,e,f,g,h,i,j,k,l\npublic,clientes,id,integer,1,1,1,"","",nextval(1),"",""\npublic,clientes,nome,character varying(80),1,"",1,"","",,"",""\npublic,clientes,total,"numeric(10,2)","","",1,"","",,"",""\npublic,clientes,senha,text,"","",1,"","",,"",""\npublic,registros,texto,text,"","",1,"","",,"",""\n';;
        *lanpltrusted*) printf 'count\n0\n';;
        *FETCH*'FROM pedido'*|*'FROM pedido'*FETCH*) printf 'ERROR:  42P01: relation "pedido" does not exist\nLINE 2: x\n' >&2; cod=1;;
        *'criar_pedido'*FETCH*) printf 'ERROR:  25006: cannot execute INSERT in a read-only transaction\n' >&2; cod=1;;
        *FETCH*) case "$q" in *devagar*) sleep 1;; esac; printf 'nome,total\n%s,10.00\nCliente 2,20.00\n' "$nome";;
        *'DO $'*) case "$q" in *devagar*) sleep 1;; esac; case "$q" in
          *'DELETE FROM clientes'*'n <> 120'*) gravou 120 false;;
          *'DELETE FROM clientes'*) conta ERROR: 120 false "$tem"; cod=1;;
          *'DROP TABLE'*'n <> 0'*) gravou 0 true;;
          *'DROP TABLE'*) conta ERROR: 0 true '"public.clientes"'; cod=1;;
          *'Sumiu'*) conta ERROR: 0 false ''; cod=1;;
          *"'Com ligação'"*'n <> 3'*) gravou 3 false;;
          *"'Com ligação'"*) [ ! -f '\#(c)/lento' ] || sleep 1; conta ERROR: 3 false ''; cod=1;;
          *) gravou 1 false; case "$q" in *"'Ana'"*) echo Ana > '\#(c)/nome';; esac;; esac;;
        *'count(*)'*) printf 'count\n120\n';;
        *OFFSET*) case "$q" in *registros*) printf 'k,texto\n"",=ligou\n"",=desligou\n';; *) echo 'k,id,nome,total,senha'; echo "\"[\"\"1\"\"]\",=1,=$nome,=10.00,=•••"; i=2; while [ $i -le 50 ]; do echo "\"[\"\"$i\"\"]\",=$i,=Cliente $i,=$((i * 10)).00,=•••"; i=$((i+1)); done;; esac;;
        *'SELECT md5'*) case "$q" in *"= '9'"*) sleep 1;; esac; printf 'm,id,nome,total,senha\n0123456789abcdef0123456789abcdef,=1,=%s,=10.00,=•••\n' "$nome";;
        esac
        printf '\n%s %s\n' "$marca" "$cod" >&2; exit 0
        """#.write(toFile: c + "/programas/docker", atomically: true, encoding: .utf8); chmod(c + "/programas/docker", 0o755)
        f.atual = .banco; try await esperarLoja("o Docker") { if estado == "running" { !f.bancosNoAr.isEmpty } else { f.docker != nil } }
        let u = try #require(URL(string: "container://loja/loja-db-1"))
        if abrir { f.escolher("a \(u.path)"); await f.abrirBanco(u); f.escolher("d \(u.path) clientes"); try await esperarLoja("os dados") { f.dados != nil } }
        try await pausarLoja(); return (m, e, w, h, u)
    }
    private func gravou(_ m: ModeloPainel) -> String { (try? String(contentsOf: m.casa.appending(path: "gravou"), encoding: .utf8)) ?? "" }
    private func campo(_ x: EstadoMexerBanco, _ n: String) throws -> CampoBanco { try #require(x.ficha?.era.campos.first { $0.nome == n }) }
    private func sim(_ m: ModeloPainel, _ x: EstadoMexerBanco, _ acao: String) async throws {
        try await esperarLoja("a pergunta \(acao)") { m.pergunta != nil }; let p = try #require(m.pergunta); #expect(p.acao == acao && p.perigo && p.texto.contains("não dá para voltar atrás")); let v = x.vez; m.fecharPergunta(); p.fazer(); try await esperarLoja(acao) { x.vez > v && x.fazendo == nil }; try await pausarLoja()
    }

    @Test func fotosContainerBanco960() async throws { try await fotosDoContainer(960) }
    @Test func fotosContainerBanco1900() async throws { try await fotosDoContainer(1900) }
    private func fotosDoContainer(_ l: Double) async throws {
        guard ProcessInfo.processInfo.environment["FOTOS"] != nil else { return }
        let s = "container-\(Int(l))-\(Self.temaDaRodada == .light ? "claro" : "escuro")", (m, e, w, h, u) = try await subirBanco(l, l == 960 ? 640 : 1054, estado: "exited", abrir: false), f = e.ferramentas, x = e.mexerBanco
        try await pausarLoja(400); try foto(h, "\(s)-0-parado"); try ps(m, "running"); await f.olharDocker(); f.escolher("a \(u.path)"); try await pausarLoja(400); try foto(h, "\(s)-1-antes")
        await f.abrirBanco(u); try await pausarLoja(400); try foto(h, "\(s)-2-aberto"); f.escolher("d \(u.path) clientes"); try await esperarLoja("os dados") { f.dados != nil }; try await pausarLoja(400); try foto(h, "\(s)-3-linhas")
        await m.abrirLinha(e, u, "clientes", #"["1"]"#); x.escrever(try campo(x, "nome"), "Ana"); m.gravarFicha(e); try await pausarLoja(500); try foto(h, "\(s)-4-pergunta"); m.fecharPergunta(); try await pausarLoja(400); try foto(h, "\(s)-5-linha"); m.sairDaFicha(e); m.pergunta?.fazer(); m.fecharPergunta()
        x.aba = .consulta; x.sql[u] = "DELETE FROM clientes"; m.rodarConsulta(e, u); try await esperarLoja("a pergunta") { m.pergunta != nil }; try await pausarLoja(500); try foto(h, "\(s)-6-consulta"); let p = m.pergunta; m.fecharPergunta(); p?.fazer(); try await esperarLoja("a conta") { m.pergunta != nil }; try await pausarLoja(500); try foto(h, "\(s)-7-conta"); m.fecharPergunta()
        x.sql[u] = "SELECT nome, total FROM clientes"; m.rodarConsulta(e, u); try await esperarLoja("a resposta") { x.resposta != nil }; try await pausarLoja(400); try foto(h, "\(s)-8-resposta")
        await fecharLoja(m, w)
    }

    /// Com o banco parado, a tela diz o que falta. Quando ele sobe, aparece sozinho, sem tirar do lugar o que está à mostra.
    @Test func bancoDoContainerApareceQuandoSobe() async throws {
        let (m, e, w, _, u) = try await subirBanco(estado: "exited", abrir: false), f = e.ferramentas
        #expect(f.bancosNoAr.isEmpty && f.faltaNoAr == "Para ver os dados, suba o banco em Containers."); let antes = f.tabela; #expect(antes?.hasPrefix("a /") == true)
        try ps(m, "running"); await f.olharDocker(); try await pausarLoja(); #expect(f.bancosNoAr.map(\.banco) == [u] && f.faltaNoAr == nil && f.tabela == antes && f.dentro.isEmpty)
        // O primeiro da lista é o container: clicar nele e em "Abrir o banco".
        f.escolher("a \(u.path)"); try await pausarLoja(); try await clicar(w, 752, 522); try await esperarLoja("as tabelas") { f.dentro[u] != nil }
        #expect(f.dentro[u]?.map(\.nome) == ["clientes", "registros"]); f.escolher("d \(u.path) clientes"); try await esperarLoja("os dados") { f.dados != nil }
        #expect(f.dados?.total == 120 && f.dados?.linhas.first == ["1", "Cliente 1", "10.00", "•••"] && f.dados?.linhas.count == 50 && f.recadoBanco == nil)
        f.escolher("d \(u.path) registros"); try await esperarLoja("a outra") { f.dados?.colunas == ["texto"] }; #expect(f.dados?.chaves == nil)
        // Parou com o banco aberto: continua na lista, e a tela conta por que não lê.
        try ps(m, "exited"); await f.olharDocker(); #expect(f.bancosNoAr.count == 1 && f.bancosNoAr[0].container == nil); await f.lerDados(u, "clientes", 0); #expect(f.recadoBanco?.contains("não está mais no ar") == true && f.dados == nil)
        #expect(gravou(m).isEmpty); await fecharLoja(m, w)
    }
    @Test func linhaDoContainerSoMudaDepoisDoSim() async throws {
        let (m, e, w, _, u) = try await subirBanco(), x = e.mexerBanco
        try await clicar(w, 700, 280); try await esperarLoja("o formulário") { x.ficha != nil }; #expect(try x.ficha?.chave == #"["1"]"# && x.texto(campo(x, "nome")) == "Cliente 1" && !x.podeGravar)
        x.escrever(try campo(x, "nome"), "Ana"); x.escrever(try campo(x, "senha"), "inventada-7"); try await pausarLoja(); m.gravarFicha(e)
        let p = try #require(m.pergunta); #expect(p.texto.contains("Muda 1 linha de “clientes”, no banco “loja-db-1”") && p.trecho?.contains("antes: Cliente 1\n  agora: Ana") == true && p.trecho?.contains("inventada") == false)
        m.fecharPergunta(); try await pausarLoja(); #expect(gravou(m).isEmpty && x.ficha?.mudou == true)
        m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(gravou(m).contains("SET \"nome\" = 'Ana', \"senha\" = 'inventada-7' WHERE \"id\" = '1' AND md5(") && x.recado?.texto == "Linha gravada." && x.ficha == nil && x.copias.isEmpty)
        try await esperarLoja("a linha relida") { e.ferramentas.dados?.linhas.first?[1] == "Ana" }; #expect(!FileManager.default.fileExists(atPath: m.armazem.raiz.appending(path: "copias-banco").path))
        // Mudou por fora; e uma ligação que mudaria outras linhas pergunta de novo.
        await m.abrirLinha(e, u, "clientes", #"["1"]"#); x.escrever(try campo(x, "nome"), "Sumiu"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(x.recado?.reler == true && x.ficha != nil)
        x.escrever(try campo(x, "nome"), "Com ligação"); m.gravarFicha(e); let q = m.pergunta; m.fecharPergunta(); q?.fazer(); try await esperarLoja("a segunda") { m.pergunta != nil }; #expect(m.pergunta?.titulo == "São 3 linhas ao todo" && !gravou(m).contains("Com ligação"))
        let r = m.pergunta; m.fecharPergunta(); r?.fazer(); try await esperarLoja("gravar") { x.ficha == nil }; #expect(gravou(m).contains("Com ligação"))
        await fecharLoja(m, w)
    }
    @Test func incluirEExcluirNoContainer() async throws {
        let (m, e, w, _, u) = try await subirBanco(), x = e.mexerBanco
        await m.abrirLinha(e, u, "clientes", nil); x.escrever(try campo(x, "nome"), "Nova"); m.gravarFicha(e); #expect(m.pergunta?.texto.contains("Entra 1 linha") == true); try await sim(m, x, "Incluir"); #expect(gravou(m).contains("INSERT INTO \"public\".\"clientes\" (\"nome\") VALUES ('Nova')") && x.recado?.texto == "Linha incluída." && x.pagina == 2)
        await m.abrirLinha(e, u, "clientes", #"["1"]"#); m.excluirFicha(e); #expect(m.pergunta?.texto.contains("Sai 1 linha") == true && m.pergunta?.texto.contains("outras tabelas") == false && !gravou(m).contains("DELETE")); try await sim(m, x, "Excluir"); #expect(gravou(m).contains("DELETE FROM \"public\".\"clientes\" WHERE \"id\" = '1' AND md5(") && x.ficha == nil)
        // O container saiu do ar com a linha aberta: nada se perde.
        await m.abrirLinha(e, u, "clientes", #"["1"]"#); x.escrever(try campo(x, "nome"), "Bia"); try ps(m, "exited"); m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(x.recado?.texto.contains("não está mais no ar") == true && x.recado?.certo == false && x.ficha?.mudou == true && !gravou(m).contains("Bia"))
        await fecharLoja(m, w)
    }
    @Test func consultaNoContainerPerguntaAntesDeMudar() async throws {
        let (m, e, w, _, u) = try await subirBanco(), x = e.mexerBanco; x.aba = .consulta; try await pausarLoja()
        func rodar(_ s: String) async throws { x.sql[u] = s; m.rodarConsulta(e, u); try await esperarLoja("rodar") { x.fazendo == nil }; try await pausarLoja() }
        try await rodar("SELECT nome, total FROM clientes"); #expect(x.resposta?.dados.pagina.linhas == [["Cliente 1", "10.00"], ["Cliente 2", "20.00"]] && m.pergunta == nil)
        try await rodar("SELECT *\nFROM pedido"); #expect(x.recado?.texto == "Linha 2: Não existe a tabela pedido neste banco." && x.resposta == nil)
        // Uma linha: uma pergunta. Muitas: a primeira tentativa se desfaz, e a segunda pergunta traz a conta.
        try await rodar("UPDATE clientes SET nome = 'Ana' WHERE id = 1"); #expect(gravou(m).isEmpty && m.pergunta?.trecho == "UPDATE clientes SET nome = 'Ana' WHERE id = 1"); try await sim(m, x, "Rodar"); #expect(gravou(m).contains("SET nome = 'Ana'") && x.recado?.texto == "1 linha mudou.")
        try await rodar("DELETE FROM clientes"); try await sim(m, x, "Rodar"); #expect(m.pergunta?.titulo == "Mudar 120 linhas?" && m.pergunta?.texto.contains("Sai a tabela") == false && m.pergunta?.texto.contains("Nada foi gravado ainda") == true && !gravou(m).contains("DELETE"))
        m.fecharPergunta(); try await rodar("SELECT dblink_exec('a', 'b'); DELETE FROM clientes"); try await sim(m, x, "Rodar"); #expect(m.pergunta?.texto.contains("O que vale na hora pode já ter sido feito, e se repete se você confirmar.") == true && m.pergunta?.texto.contains("Nada foi gravado") == false)
        m.fecharPergunta(); try await pausarLoja(); #expect(!gravou(m).contains("DELETE"))
        try await rodar("DELETE FROM clientes"); try await sim(m, x, "Rodar"); try await sim(m, x, "Rodar"); #expect(gravou(m).contains("DELETE FROM clientes") && x.recado?.texto == "120 linhas mudaram." && m.pergunta == nil)
        try await rodar("DROP TABLE registros"); try await sim(m, x, "Rodar"); #expect(m.pergunta?.titulo == "Mudar o banco?" && m.pergunta?.texto.contains("Sai a tabela “registros”, com 120 linhas") == true && !gravou(m).contains("DROP")); try await sim(m, x, "Rodar"); #expect(gravou(m).contains("DROP TABLE registros") && x.recado?.texto == "Banco mudado.")
        await fecharLoja(m, w)
    }
    /// Derrubar o projeto e subir de novo troca o número do container: o banco é o mesmo, e o que estava escrito também.
    @Test func containerRecriadoContinuaOMesmoBanco() async throws {
        let (m, e, w, _, u) = try await subirBanco(), f = e.ferramentas, x = e.mexerBanco
        await m.abrirLinha(e, u, "clientes", #"["1"]"#); x.escrever(try campo(x, "nome"), "Bia"); x.sql[u] = "SELECT 1"
        try ps(m, "running", id: "d"); await f.olharDocker(); try await pausarLoja(); #expect(f.bancosNoAr.map(\.banco) == [u] && f.bancosNoAr[0].container?.id.first == "d" && x.ficha?.mudou == true && x.sql[u] == "SELECT 1" && f.dentro[u] != nil)
        m.gravarFicha(e); try await sim(m, x, "Gravar"); #expect(gravou(m).contains("'Bia'") && x.recado?.texto == "Linha gravada."); await fecharLoja(m, w)
    }
    /// A segunda linha pedida ganha da primeira, que demora. E nenhuma toma o lugar de uma que já foi mexida.
    @Test func soAUltimaLinhaPedidaAbre() async throws {
        let (m, e, w, _, u) = try await subirBanco(), x = e.mexerBanco
        let lenta = Task { await m.abrirLinha(e, u, "clientes", #"["9"]"#) }; try await esperarLoja("abrindo") { x.abrindo }
        await m.abrirLinha(e, u, "clientes", #"["1"]"#); #expect(x.ficha?.chave == #"["1"]"# && !x.abrindo); await lenta.value; #expect(x.ficha?.chave == #"["1"]"#)
        x.ficha.map { _ in x.escrever((try? campo(x, "nome"))!, "Bia") }; await m.abrirLinha(e, u, "clientes", #"["2"]"#); #expect(x.ficha?.chave == #"["1"]"# && x.ficha?.mudou == true && !x.abrindo); await fecharLoja(m, w)
    }
    /// A pessoa foi para outro lugar enquanto o banco respondia: a pergunta não pula na frente dela.
    @Test func perguntaQueChegaTardeViraRecado() async throws {
        let (m, e, w, _, u) = try await subirBanco(), f = e.ferramentas, x = e.mexerBanco; x.aba = .consulta
        x.sql[u] = "SELECT criar_pedido('devagar')"; m.rodarConsulta(e, u); try await esperarLoja("a pergunta") { m.pergunta != nil }; #expect(m.pergunta?.texto.contains("O resultado dela não aparece aqui.") == true && gravou(m).isEmpty); m.fecharPergunta()
        x.sql[u] = "DELETE FROM clientes -- devagar"; m.rodarConsulta(e, u); try await esperarLoja("a primeira") { m.pergunta != nil }; let p = try #require(m.pergunta); m.fecharPergunta(); p.fazer(); try await esperarLoja("começar") { x.fazendo != nil }
        f.atual = .containers; try await esperarLoja("acabar") { x.fazendo == nil }; try await pausarLoja(); #expect(m.pergunta == nil && x.recado?.texto.contains("nada foi gravado") == true && gravou(m).isEmpty)
        // A do formulário também.
        f.atual = .banco; f.escolher("d \(u.path) clientes"); x.aba = .linhas; await m.abrirLinha(e, u, "clientes", #"["1"]"#); x.escrever(try campo(x, "nome"), "Com ligação"); try porNaLoja(m.casa, "lento", ""); m.gravarFicha(e); let g = try #require(m.pergunta); m.fecharPergunta(); g.fazer(); try await esperarLoja("gravar") { x.fazendo != nil }
        m.tela = .inicio; try await esperarLoja("acabar a linha") { x.fazendo == nil }; try await pausarLoja(); #expect(m.pergunta == nil && x.recado?.texto.contains("São 3 linhas ao todo") == true && x.ficha?.mudou == true && gravou(m).isEmpty)
        await fecharLoja(m, w)
    }
    /// O MySQL não conta o que uma ligação muda junto: a pergunta diz isso antes do sim.
    @Test func avisosDoMySQLAntesDoSim() async throws {
        let (m, e, w, _) = try await abrirLoja(git: false), f = e.ferramentas, x = e.mexerBanco, c = m.casa.path; try ps(m, "running", imagem: "mysql:8")
        _ = try programaDaLoja(m.casa, "docker", #"""
        case "$1" in ps) cat '\#(c)/ps.json'; exit 0;; exec) ;; *) exit 0;; esac
        q=$(cat); marca=$(printf %s "$*" | grep -o 'trupe[0-9a-f]\{32\}' | head -1)
        case "$q" in
        *referential_constraints*) printf 'n\n1\n';;
        *information_schema.tables*) printf 'a\tb\tc\td\te\tf\tg\th\ti\tj\tk\tl\nloja\tclientes\tid\tint\t1\t1\t1\t\t\tnextval(\t\t\nloja\tclientes\tnome\tvarchar(80)\t1\t\t1\t\t\tNULL\t\t\n';;
        *COMMIT*) printf '%s\n' "$q" >> '\#(c)/gravou';;
        *'SELECT SHA2'*) printf 'm\tid\tnome\n0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\t=1\t=Ana\n';;
        *'count(*)'*) printf 'n\n1\n';;
        esac
        printf '\n%s 0\n' "$marca" >&2
        """#)
        f.atual = .banco; try await esperarLoja("o Docker") { !f.bancosNoAr.isEmpty }; let u = try #require(URL(string: "container://loja/loja-db-1")); f.escolher("a \(u.path)"); await f.abrirBanco(u); f.escolher("d \(u.path) clientes")
        await m.abrirLinha(e, u, "clientes", #"["1"]"#); m.excluirFicha(e); #expect(m.pergunta?.texto.contains("não consegue contar quantas") == true); m.fecharPergunta(); x.escrever(try campo(x, "nome"), "Bia"); m.gravarFicha(e); #expect(m.pergunta?.texto.contains("não consegue contar quantas") == true); m.fecharPergunta()
        x.sql[u] = "DELETE FROM clientes WHERE id = 1"; m.rodarConsulta(e, u); try await esperarLoja("a pergunta") { m.pergunta != nil }; #expect(m.pergunta?.texto.contains("não entram na conta") == true && m.pergunta?.texto.contains("desfaz e pergunta de novo") == true); m.fecharPergunta()
        x.sql[u] = "DROP TABLE clientes"; m.rodarConsulta(e, u); try await esperarLoja("a outra") { m.pergunta != nil }; #expect(m.pergunta?.texto.contains("Ela vale na hora") == true && m.pergunta?.texto.contains("desfaz e pergunta") == false); m.fecharPergunta()
        #expect(gravou(m).isEmpty); await fecharLoja(m, w)
    }
}
