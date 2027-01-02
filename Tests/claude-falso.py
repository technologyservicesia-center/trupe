#!/usr/bin/python3
"""Imita o formato do `claude -p` em stream-json, para testes e demonstração sem login."""
import json, os, sys, time
A = sys.argv[1:]
def arg(n): return A[A.index(n) + 1] if n in A else None
def sai(o, cru=False):
    b = (json.dumps(o, ensure_ascii=False) + "\n").encode()
    if cru:
        for x in b: sys.stdout.buffer.write(bytes([x])); sys.stdout.buffer.flush()
    else: sys.stdout.buffer.write(b); sys.stdout.buffer.flush()
if "auth" in A:
    # A marca fica na pasta de trabalho, que é da própria demonstração.
    marca = "saiu-da-conta"
    # Falhas pedidas pelos testes.
    if os.path.exists("quebra-" + ("logout" if "logout" in A else "status")): sys.exit(1)
    if "logout" in A: open(marca, "w").close()
    elif "login" in A and os.path.exists(marca): os.remove(marca)
    fora = os.path.exists(marca)
    print(json.dumps({"loggedIn": False} if fora else {"loggedIn": True, "authMethod": "claude.ai", "email": "ana@exemplo.com", "subscriptionType": "max"})); sys.exit(0)
if arg("--output-format") == "json":
    t = sys.stdin.read()
    if "grupos" in (arg("--json-schema") or ""):
        # Separa as conversas pela primeira palavra do título; "solta" fica sem agente.
        if os.path.exists("quebra-organizar"): sys.exit(1)
        g = {}
        for c in [json.loads(l) for l in t.split("CONVERSAS A ORGANIZAR")[-1].splitlines() if l.startswith("{")]:
            nome = c["titulo"].split()[0].lower()
            if nome != "solta": g.setdefault(nome, []).append(c["n"])
        r = {"grupos": [{"agente": k, "descricao": "Cuida de " + k, "instrucoes": "Você cuida de " + k, "conversas": v} for k, v in g.items()], "titulos": []}
        print(json.dumps({"type": "result", "is_error": False, "structured_output": r})); sys.exit(0)
    if t.startswith("Escreva um agente novo"):
        if os.path.exists("quebra-agente"): sys.exit(1)
        time.sleep(.6)
        r = {"nome": "Cuidador da Agenda", "descricao": "Use para o sistema de agenda.", "instrucoes": "Você cuida da agenda.\nTeste antes de terminar.", "podeEditar": True}
        print(json.dumps({"type": "result", "is_error": False, "structured_output": r})); sys.exit(0)
    t = t.split("PEDIDO DO USUÁRIO")[-1].lower()
    if "podcast" in t:
        r = {"tipo": "criar", "alvo": "", "projeto": "", "titulo": "Roteiros de podcast", "motivo": "Nenhum agente seu cuida de podcast, e isso parece algo que vai se repetir.",
             "rascunho": {"nome": "roteirista-podcast", "descricao": "Escreve roteiros de podcast sobre receitas de família.", "instrucoes": "Você é roteirista de podcast.\nEscreva em português do Brasil, com abertura, blocos e encerramento.", "podeEditar": True}}
    else:
        r = {"tipo": "agente", "alvo": "depurador", "projeto": "empresa-financeiro", "titulo": "Erro no Financeiro", "motivo": "É um erro num sistema que já existe, e o depurador procura a causa antes de corrigir."}
    print(json.dumps({"type": "result", "is_error": False, "structured_output": r})); sys.exit(0)
s = arg("--session-id") or arg("--resume")
if "--fork-session" in A: s = "copia-de-" + s
if arg("--resume") == "sumiu":
    print(json.dumps({"type": "result", "subtype": "error_during_execution", "is_error": True, "session_id": "outra", "errors": ["No conversation found with session ID: sumiu"]}), flush=True)
    sys.stderr.write("No conversation found with session ID: sumiu\n"); sys.exit(1)
trabalha = False; fila = []
def leu(m): sai({"type": "user", "uuid": m["uuid"], "isReplay": True, "parent_tool_use_id": None, "message": m["message"]})
def fim(erro=None):
    global trabalha
    trabalha = False; sai({"type": "result", "subtype": "success", "is_error": bool(erro), "result": erro or "", "session_id": s})
def fala(t, cru=False):
    for i in range(0, len(t), 9):
        sai({"type": "stream_event", "parent_tool_use_id": None, "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": t[i:i+9]}}}, cru)
        if os.environ.get("HOME", "").startswith("/Users"): time.sleep(.01)
    sai({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "text", "text": t}]}})
def aviso(sub, **k): sai({"type": "system", "subtype": sub, "session_id": s} | k)
def tarefa(i, agente, chamada): return {"task_id": i, "task_type": "local_agent", "subagent_type": agente, "tool_use_id": chamada, "description": "Tarefa de teste"}
def chama(chamada, agente): sai({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "tool_use", "id": chamada, "name": "Agent", "input": {"description": "Tarefa de teste", "subagent_type": agente}}]}})
def devolve(chamada): sai({"type": "user", "parent_tool_use_id": None, "message": {"content": [{"type": "tool_result", "tool_use_id": chamada, "content": "ok"}]}})
def navega():
    n, site, i = passos[len(feitos)]; b = "mcp__claude-in-chrome__"
    r = {"subtype": "can_use_tool", "tool_name": b + n, "input": i, "tool_kind": "browser", "decision_reason": "Claude in Chrome action" + (" on " + site if site else ""), "decision_reason_type": "other", "matched_ask_rule": {"source": "flagSettings", "tool_name": "mcp__*"}}
    sai({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "tool_use", "id": "n%d" % len(feitos), "name": b + n, "input": i}]}}); sai({"type": "control_request", "request_id": "n%d" % len(feitos), "request": r})
passos = [("tabs_context_mcp", "", {"createIfEmpty": True}), ("navigate", "example.com", {"url": "https://example.com", "tabId": 1}), ("get_page_text", "example.com", {"tabId": 1}),
          ("browser_batch", "example.com", {"actions": [{"name": "computer", "input": {"action": "left_click", "ref": "ref_7", "tabId": 1}}, {"name": "get_page_text", "input": {"tabId": 1}}]}),
          ("browser_batch", "example.com", {"actions": [{"name": "navigate", "input": {"url": "https://example.org", "tabId": 1}}]}), ("javascript_tool", "example.com", {"action": "javascript_exec", "text": "document.title", "tabId": 1})]
feitos = []; espera = None; modo = arg("--permission-mode"); sempre = "Bash(rm *)" in (arg("--settings") or "")
# Uma pasta com este arquivo é uma conta em que o Claude não libera o modo automático.
recusa = os.path.exists("sem-direto")
if recusa and modo == "auto": modo = "manual"
for linha in sys.stdin:
    m = json.loads(linha)
    if m["type"] == "control_request":
        sub = m["request"]["subtype"]
        if sub == "set_permission_mode" and recusa and m["request"]["mode"] == "auto":
            sai({"type": "control_response", "response": {"subtype": "error", "request_id": m["request_id"], "error": "auto mode is not available"}}); continue
        if sub == "cancel_async_message":
            n = len(fila); fila = [x for x in fila if x["uuid"] != m["request"]["message_uuid"]]
            sai({"type": "control_response", "response": {"subtype": "success", "request_id": m["request_id"], "response": {"cancelled": len(fila) < n}}}); continue
        sai({"type": "control_response", "response": {"subtype": "success", "request_id": m["request_id"], "response": {"rate_limits": {"five_hour": {"utilization": 37, "resets_at": "2099-01-01T01:00:00+00:00"}, "seven_day": {"utilization": 12, "resets_at": None}}} if sub == "get_usage" else {}}})
        if sub == "interrupt":
            fim("interrompido")
            # Como o Claude Code 2.1.311: o que ficou na fila é lido logo depois de parar.
            for x in fila: aviso("init"); leu(x); fala("Da fila: " + x["message"]["content"]); fim()
            fila = []
            # Logo depois de parar, algo em segundo plano acaba e a conversa retoma por conta própria.
            if "recomeca" in str(espera): time.sleep(.4); aviso("init"); fala("Voltei."); time.sleep(6); fim()
        if sub == "set_permission_mode": modo = m["request"]["mode"]
        continue
    if m["type"] == "control_response":
        r = m["response"]
        if r["subtype"] == "error": fala("recusado:" + r["request_id"]); fim(); continue
        if "delega" in str(espera) or "aninha" in str(espera):
            # O ajudante que estava sozinho termina, e a conversa retoma por conta própria para contar.
            aviso("task_notification", task_id="a2", tool_use_id="c2", status="completed"); aviso("background_tasks_changed", tasks=[])
            aviso("init"); fala("O testador terminou."); fim(); continue
        c = r["response"]
        if "navega" in str(espera):
            feitos.append("sim" if c["behavior"] == "allow" else "não")
            if len(feitos) < len(passos): navega()
            else: fala(("Com" if "--chrome" in A else "Sem") + " Chrome: " + " ".join(feitos)); feitos.clear(); fim()
            continue
        fala("Resposta: " + json.dumps(c, ensure_ascii=False, sort_keys=True) if "eco" in str(espera) else ("Pronto, verifiquei as alterações." if c["behavior"] == "allow" else "Tudo bem, não vou fazer isso.")); fim(); continue
    t = m["message"]["content"]
    if "uuid" in m:
        # Chegou no meio do trabalho. Num passo demorado, fica na fila; senão, é lida no fim do passo, no mesmo turno; e, se a resposta já acabou, num turno novo.
        if trabalha and "demora" in str(espera): fila.append(m); continue
        if "cai" in t: sys.stderr.write("caiu no meio"); sys.exit(3)
        if "ignora" in t: continue
        # O Claude Code leva um instante entre o fim de uma resposta e o começo da outra.
        if not trabalha: time.sleep(.3); aviso("init")
        leu(m); fala("Também li: " + t)
        if "depois" not in t: fim()
        continue
    espera = t; trabalha = True
    sai({"type": "system", "subtype": "init", "session_id": s, "permissionMode": "default" if modo == "manual" else modo})
    if "Arquivos que anexei" in t:
        # Prova que as cópias existem e estão na única pasta liberada.
        l = [x[2:] for x in t.split("\n") if x.startswith("- /")]
        fala("Li " + ", ".join("%s (%d)" % (os.path.basename(x), os.path.getsize(x)) for x in l) + (" na pasta liberada" if all(os.path.dirname(x) == arg("--add-dir") for x in l) else " fora da pasta")); fim()
    elif "morre" in t: sys.stderr.write("caiu feio"); sys.exit(3)
    elif "grande" in t: sys.stderr.write("x" * 1048576); sys.stderr.flush(); fala("recebi %d" % len(t)); fim()
    elif "lento" in t: fala("comecei"); time.sleep(1); fim()
    elif "navega" in t: navega()
    elif "acento" in t: fala("ação é já ñ 🟧", True); fim()
    elif "ambiente" in t: fala(",".join(sorted(os.environ))); fim()
    elif "desconhecido" in t: sai({"type": "control_request", "request_id": "d1", "request": {"subtype": "novidade"}})
    elif "delega" in t:
        # Mesma ordem do Claude Code 2.1.311: um ajudante em primeiro plano e outro que segue depois da resposta.
        chama("c1", "arquiteto"); aviso("task_started", is_backgrounded=False, **tarefa("a1", "arquiteto", "c1")); time.sleep(1.5)
        aviso("task_notification", task_id="a1", tool_use_id="c1", status="completed"); devolve("c1")
        chama("c2", "testador"); aviso("background_tasks_changed", tasks=[tarefa("a2", "testador", "c2")]); aviso("task_started", is_backgrounded=True, **tarefa("a2", "testador", "c2")); devolve("c2")
        sai({"type": "control_request", "request_id": "p2", "request": {"subtype": "can_use_tool", "tool_name": "Bash", "agent_id": "a2", "input": {"command": "swift test", "description": "Rodar os testes"}}})
        fala("Deixei o testador trabalhando."); fim()
    elif "derruba" in t or "aninha" in t:
        chama("c2", "testador"); aviso("background_tasks_changed", tasks=[tarefa("a2", "testador", "c2")]); aviso("task_started", is_backgrounded=True, **tarefa("a2", "testador", "c2")); devolve("c2")
        # Quem pede é um ajudante do ajudante, que não vem na lista.
        if "aninha" in t: sai({"type": "control_request", "request_id": "p9", "request": {"subtype": "can_use_tool", "tool_name": "Bash", "agent_id": "a9", "input": {"command": "swift test"}}})
        fala("Deixei o testador trabalhando."); fim(); time.sleep(2 if "derruba" in t or "desiste" in t else .6)
        if "derruba" in t: sys.stderr.write("caiu com ajudante"); sys.exit(3)
        if "desiste" in t: aviso("background_tasks_changed", tasks=[])
        # Continua vivo mesmo depois que o app fecha a entrada, como o Claude Code esperando um ajudante.
        if "teima" in t: time.sleep(20)
    elif "cronometra" in t or "hospeda" in t:
        # Avisos copiados do Claude Code 2.1.311: um comando segue rodando depois da resposta. Só o que acaba faz a conversa retomar.
        b = {"task_id": "b1", "task_type": "local_bash", "description": "Esperar as cenas"}
        sai({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "tool_use", "id": "c3", "name": "Bash", "input": {"command": "npm run dev" if "hospeda" in t else "sleep 1", "description": "Esperar as cenas", "run_in_background": True}}]}})
        aviso("background_tasks_changed", tasks=[b]); aviso("task_started", tool_use_id="c3", is_backgrounded=True, **b); devolve("c3"); fala("Estou esperando as cenas.")
        if "devagar" in t: continue
        fim()
        if "hospeda" not in t and "sem fim" not in t:
            time.sleep(1.2); aviso("task_updated", task_id="b1", patch={"status": "completed"}); aviso("task_notification", task_id="b1", tool_use_id="c3", status="completed"); aviso("background_tasks_changed", tasks=[])
            if "calado" not in t: aviso("init"); fala("As cenas chegaram."); fim()
    elif "acorda" in t:
        # Um comando em segundo plano termina e a conversa retoma sozinha, pedindo permissão.
        fala("Deixei rodando."); fim(); time.sleep(.8); sai({"type": "system", "subtype": "init", "session_id": s})
        sai({"type": "control_request", "request_id": "p5", "request": {"subtype": "can_use_tool", "tool_name": "Bash", "input": {"command": "git status"}}})
    elif "espera" in t: pass
    elif "pergunta" in t:
        sai({"type": "control_request", "request_id": "q1", "request": {"subtype": "can_use_tool", "tool_name": "AskUserQuestion", "input": {"questions": [{"question": "Qual cor você prefere?", "header": "Cor", "multiSelect": False, "options": [{"label": "Laranja", "description": "Combina com o bichinho"}, {"label": "Verde", "description": "Mais calmo"}]}]}}})
    # No modo automático, só o que sempre pergunta mostra o pedido.
    elif "permiss" in t and modo == "auto" and not ("apaga" in t and sempre): fala("Fiz direto."); fim()
    elif "permiss" in t:
        i = {"command": "git status", "description": "Ver o que mudou"} | ({"n": 3, "x": 1.5} if "eco" in t else {})
        sai({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "tool_use", "id": "t1", "name": "Bash", "input": i}]}})
        sai({"type": "control_request", "request_id": "p1", "request": {"subtype": "can_use_tool", "tool_name": "Bash", "input": i}})
    else: fala("Oi! Sou uma **demonstração**.\n\n## O que encontrei\n- Primeiro item com `código`\n- Segundo item\n\n```swift\nlet bichinho = \"laranja\"\n```\n\nTudo certo por aqui."); fim()
