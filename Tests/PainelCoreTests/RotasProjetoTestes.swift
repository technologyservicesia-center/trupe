import Foundation
import Testing
@testable import PainelCore

@Suite struct RotasProjetoTestes {
    let p: ProjetoDeTeste
    init() throws { p = try ProjetoDeTeste() }
    /// "GET /x", ou "* /x" quando aceita qualquer método.
    func achar() -> [String] { RotasProjeto.ler(p.pasta).rotas.map { "\($0.metodo ?? "*") \($0.caminho)" } }

    // MARK: servidor feito à mão

    @Test func servidorDeDenoComNomeCurto() throws {
        try p.criar("servidor/main.ts", #"""
        // if (c === '/comentada') return x();
        async function contas(req: Request, url: URL, c: string): Promise<Response | null> {
          if (c === '/conta/chaves' && ['GET', 'DELETE'].includes(req.method)) return listar(req);
          return null;
        }
        async function atender(req: Request): Promise<Response> {
          const url = new URL(req.url);
          const c = url.pathname;
          const ler = ['GET', 'HEAD'].includes(req.method);
          if (c === '/saude') { return Response.json({ ok: true }); }
          const daConta = await contas(req, url, c);
          if (daConta) return daConta;
          if (c === '/login' && ler) return login();
          if (c === '/conta/entrar' && req.method === 'POST') { return entrar(await req.json()); }
          const fonte = c.match(/^\/fontes\/([a-z0-9-]+)\.woff2$/);
          if (fonte && req.method === 'GET') return letra(fonte[1]);
          const funcao = c.match(/^(?:\/api)?\/functions\/([A-Za-z0-9_]+)$/) || c.match(/^\/api\/apps\/[^/]+\/functions\/([A-Za-z0-9_]+)$/);
          if (funcao) { if (!tem(funcao[1])) throw new Erro(404, 'Não existe'); return chamar(funcao[1], req); }
          if (c.startsWith('/arquivos/')) return entregar(req, c.slice('/arquivos/'.length));
          if (c.startsWith('/api/logs/') || c.startsWith('/api/apps/') && c.includes('/logs')) return new Response(null, { status: 204 });
          const api = c.match(/^\/api\/apps\/([^/]+)\/(.+)$/);
          if (api) {
            const [tipo, nome] = api[2].split('/');
            if (tipo === 'entidades' && ['GET', 'POST'].includes(req.method)) return entidades(req, nome);
            if (tipo === 'medidas') return new Response(null, { status: 204 });
          }
          if (c.startsWith('/api/')) { registrar(`sem suporte: ${c}`); throw new Erro(404, 'Rota não suportada'); }
          if (!['GET', 'HEAD'].includes(req.method)) throw new Erro(405, 'Método não permitido');
          if (c === '/favicon.ico') return await tela('/icone.png');
          return await tela(c);
        }
        const SEM_INDICE = /^\/(api|conta)(\/|$)/;
        Deno.serve(async (req) => {
          const res = await atender(req), h = new Headers(res.headers), c = new URL(req.url).pathname;
          if (SEM_INDICE.test(c)) { h.set('X-Robots-Tag', 'noindex'); }
          return new Response(res.body, { status: res.status, headers: h });
        });
        """#)
        #expect(achar() == ["* /api/apps/*/*", "* /api/apps/*/functions/*", "* /api/apps/*/logs*", "* /api/functions/*", "* /api/logs/*", "* /arquivos/*", "DELETE /conta/chaves", "GET /conta/chaves",
            "POST /conta/entrar", "GET /favicon.ico", "GET /fontes/*.woff2", "* /functions/*", "GET /login", "* /saude"])
        let r = RotasProjeto.ler(p.pasta).rotas
        #expect(r.first { $0.caminho == "/saude" }.map { "\($0.arquivo):\($0.linha)" } == "servidor/main.ts:10" && r.first { $0.caminho == "/conta/chaves" }?.linha == 3)
    }
    @Test func servidorDeNodeComOMetodoEmVolta() throws {
        try p.criar("servidor.js", #"""
        const http = require('http')
        const PAINEL = '/painel'
        const PUBLICAS = ['/sobre', '/ajuda']
        const FOTO = /^\/fotos\/(\d+)$/
        http.createServer((req, res) => {
          const { method } = req
          const [caminho, busca] = req.url.split('?')
          if (method === 'GET') {
            if (caminho === '/') return inicio(res)
            if (caminho === PAINEL) return painel(res)
            if (PUBLICAS.includes(caminho)) { pagina(res, caminho); return }
          }
          if (caminho === '/clientes') {
            if (method === 'GET') { listar(res); return }
            if (method === 'POST' || method === 'PUT') { gravar(req, res); return }
            res.writeHead(405)
            res.end()
            return
          }
          const foto = FOTO.exec(caminho)
          if (foto && method === 'DELETE') return apagar(res, foto[1])
          if (caminho.startsWith('/admin/')) {
            if (caminho === '/admin/contas') return contas(res)
            if ('/admin/logs' === caminho) return logs(res)
          }
          res.statusCode = 404
          res.end()
        }).listen(3000)
        """#)
        #expect(achar() == ["GET /", "* /admin/contas", "* /admin/logs", "GET /ajuda", "GET /clientes", "POST /clientes", "PUT /clientes", "DELETE /fotos/*", "GET /painel", "GET /sobre"])
    }
    @Test func servidorComSwitchTabelaEGuarda() throws {
        try p.criar("a.ts", """
        import { createServer } from "node:http";
        createServer((request, response) => {
          const { pathname } = new URL(request.url!, "http://x");
          switch (pathname) {
            case "/um":
            case "/dois": return responder(response, 1);
            case "/tres": {
              if (request.method !== "POST") return responder(response, 405);
              return gravar(request, response);
            }
            default: return responder(response, 404);
          }
        });
        """)
        try p.criar("b.ts", """
        export default { async fetch(request: Request) {
          const url = new URL(request.url);
          if (request.method !== "POST" || url.pathname !== "/gancho") return new Response("", { status: 404 });
          return receber(request);
        } };
        """)
        try p.criar("c.js", """
        const url = require('url');
        const tabela = { 'GET /tabela': listar, 'POST /tabela': criar };
        module.exports = (req, res) => {
          const chave = `${req.method} ${url.parse(req.url).pathname}`;
          if (chave === 'DELETE /tabela') return apagar(res);
          return tabela[chave](req, res);
        };
        """)
        try p.criar("d.ts", #"""
        const livro = new URLPattern({ pathname: "/livros/:id" });
        async function repassar(req: Request, url: URL) {
          const caminho = url.pathname.slice("/interno".length);
          const m = caminho.match(/^\/v1\/(?<nome>[^/]+)\/?$/);
          if (m) return executar(m);
          return new Response(null, { status: 404 });
        }
        Deno.serve((req) => {
          const url = new URL(req.url);
          if (url.pathname.startsWith("/interno/")) return repassar(req, url);
          return livro.test(req.url) ? abrir(req) : new Response(null, { status: 404 });
        });
        """#)
        #expect(achar() == ["* /dois", "POST /gancho", "* /interno/*", "* /interno/v1/:nome", "* /livros/:id", "DELETE /tabela", "GET /tabela", "POST /tabela", "POST /tres", "* /um"])
    }
    @Test func paginaNaoViraServidor() throws {
        try p.criar("src/menu.tsx", """
        export function Menu() {
          const pathname = usePathname(), local = useLocation();
          if (pathname === "/chamados") return <b className="x">Não é 'rota</b>;
          if (window.location.pathname === '/painel' || local.pathname.startsWith('/contas/')) return null;
          return <a href="/x">{pathname === "/y" ? <i/> : "/z"}</a>;
        }
        """)
        // Pedidos que saem do servidor, a página escrita dentro de um texto e a troca de "/" pelo arquivo.
        try p.criar("saida.ts", """
        globalThis.fetch = async (entrada: RequestInfo | URL, init?: RequestInit) => {
          const url = new URL(entrada instanceof Request ? entrada.url : String(entrada));
          if (url.pathname.startsWith('/midia/')) return original(entrada, init);
          return original(entrada);
        };
        const PAGINA = `<script>const u = new URL(req.url); if (u.pathname === '/dentro') { return res.end() }</script>`;
        """)
        try p.criar("estatico.js", "require('http').createServer((req, res) => { const { pathname } = new URL(req.url, 'http://x'); const arquivo = pathname === '/' ? '/index.html' : pathname; if (pathname === '/favicon.ico') return; const publico = pathname === '/livre'; res.end(arquivo) })")
        try p.criar("public/sw.js", "self.addEventListener('fetch', (e) => { const u = new URL(e.request.url); if (u.pathname === '/api/x') return e.respondWith(caches.match(e.request)); }); self.skipWaiting();")
        try p.criar("src/middleware.ts", "export function middleware(request) { const u = new URL(request.url); if (u.pathname.startsWith('/admin')) return Response.redirect('/login'); }")
        let servidor = "require('http').createServer((req, res) => { if (req.url === '/x') return res.end('x') })"
        for n in ["tests/a.js", "src/__tests__/a.js", "a.test.js", "a.spec.ts", "vite.config.js", "node_modules/x/a.js", "dist/a.js", "a.min.js", ".copia/a.js", "tipos.d.ts"] { try p.criar(n, servidor) }
        #expect(achar().isEmpty)
        try p.criar("a.js", servidor); #expect(achar() == ["* /x"])
    }

    // MARK: funções por pasta

    @Test func funcoesPorPastaUsamOEnderecoDoServidor() throws {
        let funcao = "import { x } from 'npm:y';\nDeno.serve(async (req) => { return Response.json(await req.json()); });"
        try p.criar("app/base44/functions/somar/entry.ts", funcao); try p.criar("app/base44/functions/_comum/entry.ts", funcao)
        try p.criar("app/base44/functions/so-post/entry.ts", "export default comRegistro('x', async function (req) {\n  if (req.method !== 'POST') return Response.json({ erro: 'Use POST' }, { status: 405 });\n  return Response.json({});\n});")
        try p.criar("src/functions/formatar/index.ts", "export function formatar(x) { return x }")
        #expect(achar() == ["POST …/so-post", "* …/somar"])
        #expect(RotasProjeto.ler(p.pasta).rotas.last?.linha == 2)
        try p.criar("servidor.ts", #"Deno.serve((req) => { const c = new URL(req.url).pathname; const f = c.match(/^(?:\/api)?\/functions\/([a-z-]+)$/); if (f) return chamar(f[1], req); return new Response(null, { status: 404 }); });"#)
        #expect(achar() == ["* /api/functions/*", "* /functions/*", "POST /functions/so-post", "* /functions/somar"])
        try p.criar("supabase/functions/avisar/index.ts", funcao)
        #expect(achar().contains("* /functions/v1/avisar"))
    }

    // MARK: ASP.NET

    @Test func gruposDoAspNetSomamEntreArquivos() throws {
        try p.criar("src/Api/Program.cs", """
        var builder = WebApplication.CreateBuilder(args);
        var app = builder.Build();
        app.MapGet("/saude", () => Results.Ok()); // app.MapGet("/comentada", …)
        app.MapClientes();
        Pedidos.Map(app.MapGroup("/api/pedidos").RequireAuthorization(p => p.RequireRole("x")));
        app.MapMethods("/varios", ["GET", "PUT"], () => 1);
        app.MapHub<Avisos>("/avisos");
        app.MapGroup("/direto").MapDelete("/{id:guid}", (Guid id) => 1);
        app.MapPost(Rotas.Entrar + "/codigo", () => 1);
        app.Run();
        """)
        try p.criar("src/Api/Clientes.cs", """
        namespace Api;
        public static class Rotas { public const string Entrar = "/entrar"; }
        public static class Clientes
        {
            /* g.MapGet("/tambem-comentada") */
            public static IEndpointRouteBuilder MapClientes(this IEndpointRouteBuilder app)
            {
                var g = Filtro.Com(app.MapGroup("/api/clientes"));
                Fichas(g);
                g.MapGet("/", async (int? pagina) => await Task.FromResult($"{pagina}/x"));
                g.MapPut("{id:int}", (int id) => 1);
                var sub = g.MapGroup("/{id:int}/notas").MapGroup("anexos");
                sub.MapPost("", () => 1);
                sub.MapGet("/{*resto}", () => 1);
                return app;
            }
            private static void Fichas(RouteGroupBuilder g) => g.MapGet("/fichas/{nome?}", (string? nome) => 1);
            public static void MapNunca(this IEndpointRouteBuilder app) { app.MapGet("/solta", () => 1); }
        }
        """)
        try p.criar("src/Api/Pedidos.cs", #"static class Pedidos { public static void Map(RouteGroupBuilder grupo) { grupo.MapPost("/", () => 1); var texto = """grupo.MapGet("/no-texto", 1)"""; mapa.MapGet("/outro", 1); } }"#)
        try p.criar("tests/Api.Tests/XTests.cs", "class XTests { void A(WebApplication app) { app.MapGet(\"/de-teste\", () => 1); } }")
        #expect(achar() == ["GET …/solta", "GET /api/clientes", "PUT /api/clientes/:id", "POST /api/clientes/:id/notas/anexos", "GET /api/clientes/:id/notas/anexos/*", "GET /api/clientes/fichas/:nome?",
            "POST /api/pedidos", "* /avisos", "DELETE /direto/:id", "POST /entrar/codigo", "GET /saude", "GET /varios", "PUT /varios"].sorted(by: ordem))
    }
    /// A ordem da lista: caminho e depois método.
    func ordem(_ a: String, _ b: String) -> Bool { let x = a.split(separator: " "), y = b.split(separator: " "); return (x[1], x[0]) < (y[1], y[0]) }
    @Test func controlesDoAspNet() throws {
        try p.criar("Base.cs", "[ApiController]\n[Route(\"api/[controller]\")]\npublic abstract class ApiBase : ControllerBase { }")
        try p.criar("Clientes.cs", """
        public class ClientesController(Banco banco) : ApiBase
        {
            [HttpGet] public IActionResult Listar() => Ok(new[] { 1 }[0]);
            [HttpGet("{id:int}", Name = "um")]
            [Authorize(Roles = "a,b")]
            public async Task<ActionResult<Cliente>> Um(int id) { return lista[id]; }
            [HttpPost, Route("novo")] public IActionResult Novo() => Ok();
            [HttpDelete("/apagar/{id}")] public IActionResult Apagar() => Ok();
            [NonAction] public void Outro() { }
        }
        """)
        try p.criar("Contas.cs", "[Route(\"contas\")] public class ContasController : Controller { [Route(\"[action]\")] public IActionResult Entrar() => View(); }")
        #expect(achar() == ["GET /api/Clientes", "GET /api/Clientes/:id", "POST /api/Clientes/novo", "DELETE /apagar/:id", "* /contas/Entrar"].sorted(by: ordem))
    }

    // MARK: Express e parecidos

    @Test func expressSomaOsPrefixosEntreArquivos() throws {
        try p.criar("src/app.js", #"""
        import express, { Router } from 'express';
        import { rotasClientes } from './clientes.js';
        import contas from './contas/index.js';
        import * as varias from './varias.js';
        const PREFIXO = '/v1';
        const PAGINAS = { '/': ['Início', 'inicio'], '/notas/:id': ['Nota', 'nota'] };
        export function criar({ banco }) {
          const app = express();
          app.set('view engine', 'pug'); app.get('view engine'); app.get('/sem-resposta');
          app.use((req, res, next) => { res.set('X', '1'); next(); });
          app.use('/api', express.json());
          app.use('/api/clientes', conferir, rotasClientes({ banco }));
          app.use(['/api/contas', '/contas'], contas);
          app.use(PREFIXO, varias.produtos);
          app.post(['/ganchos', `/ganchos/:codigo(\\d+)`], express.json(), receber);
          for (const arquivo of ['a.css', 'b.svg']) app.get(`/${arquivo}`, (req, res) => res.sendFile(arquivo));
          for (const [rota, [titulo]] of Object.entries(PAGINAS)) { app.get(rota, (req, res) => res.send(titulo)); }
          app.route('/livros').get(listar).post(conferir, criar);
          app.all('/tudo', (req, res) => res.end());
          app.get('*', (req, res) => res.redirect('/'));
          return app;
        }
        """#)
        try p.criar("src/clientes.js", """
        import { Router } from 'express';
        import { comuns } from './comuns.js';
        export function rotasClientes({ banco }) {
          const rotas = Router(); const cache = new Map();
          rotas.get('/', (req, res) => { const achado = cache.get('/chave', 1); res.json(banco.get('/x', achado)); });
          rotas.put(
            '/:id',
            async (req, res) => res.json(req.params.get('id', 1)),
          );
          comuns(rotas, 'cliente');
          return rotas;
        }
        """)
        try p.criar("src/comuns.js", "const base = '/:id/arquivos';\nexport function comuns(quem, tipo) { quem.get(base, listar); quem.delete(`${base}/:arquivo`, apagar); }")
        try p.criar("src/contas/index.js", "export { default } from './rotas.js';")
        try p.criar("src/contas/rotas.js", "import { Router } from 'express'; import chaves from './chaves'; const r = Router(); r.post('/entrar', entrar); r.use('/chaves', chaves); export default r;")
        try p.criar("src/contas/chaves.ts", "import express from 'express'; const router: express.Router = express.Router(); router.get('/', x); export default router;")
        try p.criar("src/varias.js", "import { Router } from 'express'; export const produtos = Router(); produtos.patch('/produtos/:id', mudar); export const esquecida = Router(); esquecida.get('/perdida', x);")
        #expect(achar() == ["GET …/perdida", "GET /", "GET /*", "GET /a.css", "GET /api/clientes", "PUT /api/clientes/:id", "GET /api/clientes/:id/arquivos", "DELETE /api/clientes/:id/arquivos/:arquivo",
            "GET /api/contas/chaves", "POST /api/contas/entrar", "GET /b.svg", "GET /contas/chaves", "POST /contas/entrar", "POST /ganchos", "POST /ganchos/:codigo", "GET /livros", "POST /livros", "GET /notas/:id", "* /tudo", "PATCH /v1/produtos/:id"].sorted(by: ordem))
    }
    @Test func expressAntigoEComClasses() throws {
        try p.criar("index.js", """
        const express = require('express')
        const app = express()
        const { rotas } = require('./rotas')
        app.use('/api', rotas)
        app.use('/loja', require('./loja'))
        require('./soltas')(app)
        app.listen(3000)
        """)
        try p.criar("rotas/index.js", "const router = require('express').Router()\nrouter.get('/um', (req, res) => res.end())\nmodule.exports = { rotas: router }")
        try p.criar("loja.js", "const router = require('express').Router()\nrouter.route('/itens/:id')\n  .get(ver)\n  .put(mudar)\nmodule.exports = router")
        try p.criar("soltas.js", "module.exports = function (servico) {\n  servico.post('/solta', (req, res) => res.end())\n}")
        try p.criar("classe.ts", """
        import { Router, Express } from 'express';
        export class Painel {
          public router = Router();
          constructor(private app: Express) { this.router.get('/graficos', this.ver); this.app.use('/painel', this.router); this.app.get('/raiz', this.ver); }
        }
        """)
        try p.criar("cliente.js", "import axios from 'axios'; const api = axios.create(); export const x = (api2) => { api.get('/nao', { a: 1 }); api2.get('/nao2', { b: 2 }); request(app).get('/nao3', y); }")
        #expect(achar() == ["GET …/painel/graficos", "GET …/raiz", "GET /api/um", "GET /loja/itens/:id", "PUT /loja/itens/:id", "POST /solta"].sorted(by: ordem))
    }
    @Test func fastifyHonoEKoa() throws {
        try p.criar("fastify/a.ts", """
        import Fastify from 'fastify'; import rotas from './b.js';
        const f = Fastify({ logger: true });
        f.get<{ Params: { id: string } }>('/itens/:id', { schema }, async () => 1);
        f.route({ method: ['PUT', 'PATCH'], url: '/itens', handler: x });
        f.register(rotas, { prefix: '/v2' });
        await f.register(async (dentro) => { dentro.get('/dentro', x); }, { prefix: '/plugin' });
        """)
        try p.criar("fastify/b.ts", "import fp from 'fastify-plugin'; export default fp(async function (fastify, opts) { fastify.post('/novo', x); });")
        try p.criar("hono/a.ts", """
        import { Hono } from 'hono'; import { livros } from './b';
        const app = new Hono<{ Bindings: Env }>().basePath('/h');
        app.route('/livros', livros);
        app.get('/a', (c) => c.text('a')).post('/b', x);
        const v2 = app.basePath('/v2'); v2.delete('/c', x);
        export default app;
        """)
        try p.criar("hono/b.ts", "import { Hono } from 'hono'; export const livros = new Hono().get('/', (c) => c.json([])).get('/:id', x);")
        try p.criar("koa/a.js", "const Koa = require('koa'); const Router = require('@koa/router'); const app = new Koa(); const r = new Router({ prefix: '/k' }); r.get('/x', async (ctx) => { ctx.body = 1 }); app.use(r.routes()).use(r.allowedMethods());")
        #expect(achar() == ["GET /h/a", "POST /h/b", "GET /h/livros", "GET /h/livros/:id", "DELETE /h/v2/c", "PATCH /itens", "PUT /itens", "GET /itens/:id", "GET /k/x", "GET /plugin/dentro", "POST /v2/novo"])
    }

    // MARK: Python

    @Test func djangoSomaOsIncludes() throws {
        try p.criar("central/settings.py", "ROOT_URLCONF = 'central.urls'")
        try p.criar("central/urls.py", """
        from django.urls import include, path, re_path
        from lojas import urls as lojas
        # path("comentada/", x),
        internas = [
            path("fila/", views.fila),
        ]
        urlpatterns = [
            path("", views.inicio, name="inicio"),
            path("api/", include("contas.urls")),
            path("lojas/", include(lojas)),
            path("interno/", include((internas, "interno"))),
            path("admin/", admin.site.urls),
            path("v2/", include([path("x/<uuid:codigo>/", views.x)])),
            re_path(r"^ano/(?P<ano>[0-9]{4})/$", views.ano),
        ]
        if DEBUG:
            urlpatterns += [path("depurar/", views.depurar)]
        """)
        try p.criar("contas/urls.py", "from django.urls import path\nfrom . import views\n\nurlpatterns = [\n    path('contas/<int:pk>/', views.Conta.as_view()),\n    path('entrar', views.entrar),\n]\n")
        try p.criar("lojas/urls.py", "urlpatterns = [path('<slug:loja>/', views.loja)]")
        try p.criar("perdida/urls.py", "urlpatterns = [path('nada/', views.nada)]")
        try p.criar("contas/tests.py", "urlpatterns = [path('de-teste/', x)]")
        #expect(achar() == ["* …/nada/", "* /", "* /admin/", "* /ano/:ano/", "* /api/contas/:pk/", "* /api/entrar", "* /depurar/", "* /interno/fila/", "* /lojas/:loja/", "* /v2/x/:codigo/"].sorted(by: ordem))
        #expect(RotasProjeto.ler(p.pasta).rotas.first { $0.caminho == "/api/entrar" }.map { "\($0.arquivo):\($0.linha)" } == "contas/urls.py:6")
    }
    @Test func fastApiEFlask() throws {
        try p.criar("loja/main.py", """
        from fastapi import FastAPI
        from .routers import clientes, itens as produtos
        from loja.routers.contas import router as contas

        app = FastAPI(title="x")
        app.include_router(clientes.router, prefix="/api")
        app.include_router(produtos.router)
        app.include_router(contas, prefix=PREFIXO)

        @app.get("/")
        async def inicio(): return cache.get("/nada", 1)

        @app.api_route("/dois", methods=["GET", "POST"])
        def dois(): ...
        """)
        try p.criar("loja/routers/__init__.py", ""); try p.criar("loja/routers/clientes.py", "from fastapi import APIRouter\nrouter = APIRouter(\n    prefix=\"/clientes\",\n)\n\n@router.get(\"/{id:int}\")\n@limitar(\"/nao\")\ndef um(id): ...\n")
        try p.criar("loja/routers/itens.py", "from fastapi import APIRouter\nrouter: APIRouter = APIRouter()\n@router.websocket('/ao-vivo')\nasync def x(ws): ...\n@router.put(path='/itens')\ndef y(): ...")
        try p.criar("loja/routers/contas.py", "from fastapi import APIRouter\nrouter = APIRouter()\n@router.post('/entrar')\ndef x(): ...")
        try p.criar("site/app.py", """
        from flask import Flask
        from painel import bp
        def criar():
            app = Flask(__name__)
            app.register_blueprint(bp, url_prefix="/admin")
            '''
            @app.route("/no-texto")
            '''
            @app.route("/ola/<nome>", methods=["GET", "POST"])
            def ola(nome): return "@app.route('/nem-aqui')"
            return app
        """)
        try p.criar("site/painel.py", "from flask import Blueprint\nbp = Blueprint('p', __name__, url_prefix='/trocado')\n@bp.route('/')\ndef x(): ...\n@bp.delete('/<int:id>')\ndef y(id): ...")
        #expect(achar() == ["POST …/entrar", "GET /", "GET /admin", "DELETE /admin/:id", "* /ao-vivo", "GET /api/clientes/:id", "GET /dois", "POST /dois", "PUT /itens", "GET /ola/:nome", "POST /ola/:nome"].sorted(by: ordem))
    }

    // MARK: Next

    @Test func rotasDoNext() throws {
        try p.criar("web/package.json", "{}")
        try p.criar("web/src/app/api/anexos/[id]/route.ts", "/** x */\nexport async function GET(req: Request) { return new Response() }\nexport const POST = comLogin(async () => 1)\nconst DELETE = 1\nexport const dynamic = 'force-dynamic'")
        try p.criar("web/src/app/(site)/busca/[...partes]/route.js", "const x = () => 1; export { x as GET, x as PUT }")
        try p.criar("web/src/app/_dentro/route.ts", "export function GET() {}"); try p.criar("web/src/app/painel/page.tsx", "export default function P() { return <b/> }")
        try p.criar("web/src/pages/api/contas/[id].ts", "export default function handler(req, res) { if (req.method === 'POST') return res.end(); if (req.method === 'DELETE') return res.end(); res.status(405).end() }")
        try p.criar("web/src/pages/api/index.ts", "const tudo = (req, res) => res.end(); export default tudo"); try p.criar("web/src/pages/api/util.ts", "export const x = 1"); try p.criar("web/src/pages/sobre.tsx", "export default () => null")
        try p.criar("outro/app/api/route.ts", "export function GET() {}")
        #expect(achar() == ["* /api", "GET /api/anexos/:id", "POST /api/anexos/:id", "DELETE /api/contas/:id", "POST /api/contas/:id", "GET /busca/:partes*", "PUT /busca/:partes*"])
    }

    // MARK: expressões regulares

    @Test(arguments: [
        (#"^\/a\/([^/]+)\/(.+)$"#, ["/a/*/*"]), ("^/a", ["/a*"]), (#"^\/(um|dois\/(x|y))$"#, ["/um", "/dois/x", "/dois/y"]), (#"^\/a(\/.*)?$"#, ["/a*"]), (#"^\/a\/?$"#, ["/a"]),
        (#"^\/v[\d.]+\/(?<id>\d+)$"#, ["/v*/:id"]), (#"\/fim$"#, ["…/fim"]), (#"^(?!\/x)\/a[.]b$"#, ["/a.b"]), ("abc", []), (#"^\/[a-z]{2}(?:-[a-z]{2})?\/x$"#, ["/*/x"]), (#"^\/(a"#, ["/a*"]), (#"^\/a["#, ["/a*"]), (#"^\/a\"#, ["/a*"]),
    ] as [(String, [String])])
    func regexViraCaminho(_ fonte: String, _ esperado: [String]) { #expect(CaminhoRegex.ler(fonte) == esperado) }
    @Test func regexHostilNaoTrava() {
        for f in [String(repeating: "(", count: 400), String(repeating: "(a|b)", count: 90), String(repeating: "(a?", count: 100) + String(repeating: ")*", count: 100), #"^\/"# + String(repeating: "(x|y|)?", count: 60), "(?<", "(?P<a", "(?", "[^", "a{2"] { _ = CaminhoRegex.ler(f); _ = CaminhoRegex.ler(f, relativa: true) }
        #expect(CaminhoRegex.ler(#"^\/"# + String(repeating: "(a|b)", count: 90) + "$").count <= 24)
    }

    // MARK: arquivos difíceis

    @Test func semSegredosAtalhosNemArquivosGerados() throws {
        let s = "require('http').createServer((req, res) => { if (req.url === '/x') return res.end() })\n"
        try Data(s.utf8).write(to: p.fora.appending(path: "a.js"))
        _ = try p.atalho("fora.js", para: p.fora.appending(path: "a.js")); _ = try p.atalho("pasta", para: p.fora); _ = try p.atalho("volta", para: p.pasta)
        try p.criar("linha.js", s + "x(\"" + String(repeating: "a", count: 1024 * 1024 - 200) + "\")"); try p.criar("binario.js", Data(s.utf8) + [0])
        #expect(RotasProjeto.ler(p.pasta).rotas.isEmpty && !RotasProjeto.ler(p.pasta).mais)
        // O que passa do tamanho pode ter rotas: a tela avisa.
        try p.criar("enorme.js", s + String(repeating: "// nada\n", count: 140_000))
        #expect(RotasProjeto.ler(p.pasta).rotas.isEmpty && RotasProjeto.ler(p.pasta).mais)
        #expect(RotasProjeto.ler(p.pasta.appending(path: "nada")).rotas.isEmpty)
    }
    @Test func leAsOutrasCodificacoesEQuebras() throws {
        let s = "const app = require('express')();\r\n// ação\r\napp.get('/ação', x);\r\n"
        try p.criar("a.js", Data([0xEF, 0xBB, 0xBF]) + Data(s.utf8)); try p.criar("b.js", Data([0xFF, 0xFE]) + s.data(using: .utf16LittleEndian)!)
        #expect(RotasProjeto.ler(p.pasta).rotas.map(\.id) == ["GET /ação a.js:3", "GET /ação b.js:3"])
    }
    @Test func emOrdemSemRepetidasEAteOLimite() throws {
        try p.criar("a.js", "const app = require('express')();\napp.post('/b', x);\napp.get('/b', x);\napp.get('/b', x);\napp.all('/b', x);\napp.get('/a/', x);\napp.get('//a', x);")
        #expect(RotasProjeto.ler(p.pasta).rotas.map(\.id) == ["GET /a a.js:6", " /b a.js:5", "GET /b a.js:3", "POST /b a.js:2"])
        try p.criar("b.js", "const app = require('express')();\n" + (0..<2100).map { "app.get('/n/\($0)', x);" }.joined(separator: "\n"))
        let r = RotasProjeto.ler(p.pasta); #expect(r.mais && r.rotas.count == RotasProjeto.limite && Set(r.rotas.map(\.id)).count == r.rotas.count)
    }
    /// Cada um destes já travou um leitor parecido: laços, encaixes que dobram a cada nível e coisas que abrem e não fecham.
    @Test(.timeLimit(.minutes(1))) func arquivosHostisNaoTravam() throws {
        let cabeca = "const express = require('express'); const app = express();\n", n = 60_000
        let casos: [(String, String)] = [
            ("volta1.js", "import { b } from './volta2.js'; export const a = b; a.get('/x', y); app.use('/v', a); express"),
            ("volta2.js", "import { a } from './volta1.js'; export const b = a; const c = c; const d = e; const e = d; d.get('/x', y); router.x"),
            ("dobra.js", cabeca + "const r0 = app;\n" + (1..<200).map { "const r\($0) = express.Router(); r\($0 - 1).use('/a', r\($0)); r\($0 - 1).use('/b', r\($0));" }.joined(separator: "\n") + "\nr199.get('/fim', x); r5.use(app);"),
            ("fundo.js", cabeca + (1..<12_000).map { "const r\($0) = express.Router(); r\($0).use('/a', r\($0 - 1));" }.joined(separator: "\n")),
            ("aberto.js", cabeca + String(repeating: "app.get('/x', (req) => { if (req.url === '/y') {\n", count: 15_000)),
            ("parenteses.js", cabeca + String(repeating: "((((((((((\n", count: n)),
            ("aspas.js", cabeca + String(repeating: "' \" ` / [\n", count: n)),
            ("moldes.js", cabeca + String(repeating: "`${\n", count: n)),
            ("escapa.js", cabeca + "x = '" + String(repeating: "\\'", count: 9000) + "\n" + String(repeating: "=/[", count: 6000)),
            ("nomes.js", cabeca + String(repeating: "const c = c + 1; {\n", count: 40_000)),
            ("circular.js", cabeca + "const x = `${y}${y}${y}${y}`, y = `${x}${x}${x}${x}`;\n" + String(repeating: "app.get(x, y);\n", count: n)),
            ("cadeia.js", cabeca + "app" + String(repeating: ".use(x)\n", count: n)),
            ("a.cs", "class A { void M(RouteGroupBuilder g) { var g = g; g.MapGroup(\"/x\")" + String(repeating: ".MapGroup(\"/x\")\n", count: 30_000) + ".MapGet(\"/y\", 1);" + String(repeating: "M(g.MapGroup(\"/z\"));\n[A][\n", count: 20_000)),
            ("a.py", "urlpatterns = [" + String(repeating: "path('a/', include([\n", count: 30_000)),
            ("b/urls.py", "urlpatterns = [path('x/', include('b.urls')), path('y/', include('c.urls'))]"), ("c/urls.py", "urlpatterns = [path('z/', include('b.urls')), path('w/', v)]"),
        ]
        for (nome, texto) in casos {
            try p.criar(nome, texto); let t = ContinuousClock().measure { _ = RotasProjeto.ler(p.pasta) }
            if ProcessInfo.processInfo.environment["TEMPOS"] != nil { print(nome, texto.utf8.count, t) }
            if !nome.contains("volta"), !nome.contains("/") { try FileManager.default.removeItem(at: p.pasta.appending(path: nome)) }
        }
    }
    /// Os que derrubavam o app, enchiam a memória ou nunca terminavam.
    @Test(.timeLimit(.minutes(2))) func arquivosQueDerrubavam() throws {
        let cabeca = "const express = require('express'); const app = express();\n", letras = String(repeating: "a", count: 1900)
        func dobra(_ de: String, _ vezes: Int) -> String { String(repeating: "${\(de)}", count: vezes) }
        let casos: [(String, String)] = [
            ("pilha.js", cabeca + String(repeating: "express().use(", count: 20_000) + "x" + String(repeating: ")", count: 20_000)),
            ("rota.js", cabeca + String(repeating: "express().route('/a', ", count: 15_000) + "x" + String(repeating: ")", count: 15_000)),
            ("textos.js", cabeca + "const a = '\(letras)', b = `/\(dobra("a", 490))`, c = `/\(dobra("b", 490))`, d = `/\(dobra("c", 490))`;\napp.get(d, x);"),
            ("prefixos.js", cabeca + "const r0 = app;\n" + (1..<4000).map { "const r\($0) = express.Router(); r\($0 - 1).use('/\(letras.prefix(200))', r\($0));" }.joined(separator: "\n") + "\nr3999.get('/fim', x);"),
            ("estrela.js", String(repeating: "export * from './estrela.js';\n", count: 20) + cabeca + "import { x } from './estrela.js'; app.use('/', x); app.get('/bom', y)"),
            ("Fim.cs", "static class R { static void MapAll(IEndpointRouteBuilder app) { } }\nMapAll(app.MapGroup(\"/a\").MapGroup"),
            ("Metade.cs", "var app = WebApplication.Create(); app.MapGroup(\"/a\").MapGroup"),
            ("Aspas.cs", "var app = WebApplication.Create(); app.MapGet(\"/x\", 1);\n" + String(repeating: "/*\"*/$@\"{\n", count: 90_000)),
        ]
        for (nome, texto) in casos {
            try p.criar(nome, texto); let t = ContinuousClock().measure { _ = RotasProjeto.ler(p.pasta) }
            #expect(t < .seconds(14), "\(nome)"); if ProcessInfo.processInfo.environment["TEMPOS"] != nil { print(nome, texto.utf8.count, t) }
            try FileManager.default.removeItem(at: p.pasta.appending(path: nome))
        }
    }
    /// Pedaços tirados, repetidos e trocados de lugar em código de verdade: nenhum leitor pode derrubar o app. `MEXER=20000` procura por mais tempo.
    @Test(.timeLimit(.minutes(10))) func arquivosMexidosNaoDerrubam() throws {
        let bons: [(String, String)] = [
            ("a.js", "import express, { Router as R } from 'express'; import * as z from './b.js'; export * from './b.js';\nconst app = express(), r = R({ prefix: '/p' }), B = '/v1', L = ['/a', '/b'];\nclass A { r = Router(); constructor(private app: Express) { this.app = app; this.app.get(`${B}/x`, async (req, res) => { if (req.method === 'GET') { res.end(`a${1 + `b`}`) } }) } }\nfor (const x of L) app.use(x, r); app.route('/x').get(y).post(y); app.register(async (f, { o }) => { f.get('/y', z) }, { prefix: '/q' });\nmodule.exports = { app, r }; require('./b')(app); Deno.serve(async (req) => { const { pathname } = new URL(req.url); switch (pathname) { case '/z': return; } if (/^\\/k\\/(.+)$/.test(pathname)) return })"),
            ("b.ts", "export const rotas = (app: Hono) => { app.basePath('/b').get('/c', (c) => c.text('x')).post(`/${N}`, d) }; const N = 'n' + B; export default function f(app) { app.use('/f', g()) }\nfunction g() { const r = new Hono(); r.get('/g', h); return r }; export { rotas as default2 } from './a.js'"),
            ("C.cs", "[Route(\"api/[controller]\")]\npublic class PController : Base { const string X = \"/x\"; [HttpGet(\"{id:int}\")] public IActionResult G(int id) => Ok($@\"{id}\"\"\"); }\nstatic class R { public static void MapP(this IEndpointRouteBuilder app, string s) { var g = app.MapGroup(\"/p\").RequireAuthorization(); g.MapGet($\"/{X}\", () => \"\"\"a\"\"\"); app.MapGroup(\"/q\").MapGroup(\"/r\").MapMethods(\"/s\", new[] { \"GET\" }, h); } }\nvar app = WebApplication.Create(); app.MapP(\"x\"); R.MapP(app.MapGroup(\"/w\"));"),
            ("d.py", "from fastapi import FastAPI, APIRouter as A\nfrom .e import x as y\napp = FastAPI()\nr: A = A(prefix=f\"/{B}\")\nB = 'b' + 'c'\n@app.get(\"/a/{id:path}\")\ndef f(): return r\"\"\"x\"\"\"\n@r.route('/z', methods=['GET', 'POST'])\ndef g(): pass\napp.include_router(r, prefix='/q')\nurlpatterns = [path('a/<int:id>/', include([re_path(r'^b/(?P<n>\\d+)$', v)])), path('c/', include('d'))]\nurlpatterns += [url('x', y)]\n"),
            ("models.py", "class Base(models.Model):\n    a: int = models.CharField(max_length=10, null=True)\n    class Meta:\n        abstract = True\n\nclass P(Base):\n    b = models.ForeignKey(\n        'P', on_delete=models.CASCADE)\n"),
            ("t.ts", "import { pgTable } from 'drizzle-orm/pg-core'; export const c = pgTable('c', { ...b, id: serial('id').primaryKey(), n: text('n').notNull().references(() => d.id) }, (t) => ({ x: index() }));"),
            ("E.cs", "public class Ctx : DbContext { public DbSet<P> Ps { get; set; } = null!; public DbSet<Q> Qs => Set<Q>(); }\npublic class P : B { [Key] public int Id { get; set; } public required List<Q> Q { get; init; } = new(); }\npublic record Q(int A) { public string? N { get; set; } }"),
            ("schema.prisma", "model P {\n  id Int @id @default(autoincrement())\n  q Q? @relation(fields: [qId], references: [id])\n  @@map(\"ps\")\n}\n"),
            ("base44/entities/P.jsonc", "{ \"name\": \"P\", // x\n \"properties\": { \"a\": { \"type\": \"string\", \"format\": \"date\" }, \"b\": { \"type\": \"number\" } }, \"required\": [\"a\"] }"),
            ("compose.yml", "x-a: &a { image: \"x:${T:-1}\", ports: [\"80:80\"] }\nservices:\n  b:\n    <<: *a\n    environment:\n      A: |\n        x\n    volumes:\n    - type: bind\n      source: ./a\n    depends_on: { c: { condition: x } }\n  c: *a\n"),
            ("package.json", "{ \"dependencies\": { \"express\": \"^4\", \"drizzle-orm\": \"1\", \"pg\": \"8\" }, \"devDependencies\": {} }"),
        ]
        var dado = UInt64(ProcessInfo.processInfo.environment["DADO"] ?? "") ?? 7
        func sorteio(_ n: Int) -> Int { dado ^= dado << 13; dado ^= dado >> 7; dado ^= dado << 17; return n > 0 ? Int(dado % UInt64(n)) : 0 }
        let sinais = Array("(){}[]<>'\"`$@/\\,.:;=*&|#-+ \n\r\t".utf8)
        let sql = Array("CREATE TABLE a (id int primary key, b text not null references c(id), constraint x unique (b)); create table if not exists \"s\".\"d\" (e numeric(1,2));".utf8)
        for _ in 0..<(Int(ProcessInfo.processInfo.environment["MEXER"] ?? "") ?? 250) {
            for (nome, texto) in bons {
                var b = Array(texto.utf8)
                for _ in 0...sorteio(4) where !b.isEmpty {
                    let i = sorteio(b.count), j = min(b.count, i + 1 + sorteio(30))
                    switch sorteio(6) {
                    case 0: b.removeSubrange(i..<j)
                    case 1: b.insert(contentsOf: b[i..<j], at: sorteio(b.count))
                    case 2: b.insert(sinais[sorteio(sinais.count)], at: i)
                    case 3: b[i] = sinais[sorteio(sinais.count)]
                    case 4: b.removeLast(b.count - i)
                    default: b.insert(contentsOf: sql[sorteio(sql.count)...].prefix(20), at: i)
                    }
                }
                try p.criar(nome, Data(b)); if nome == "compose.yml" { _ = ComposeSemSenhas.linhas(String(decoding: b, as: UTF8.self)) }
                if nome == "t.ts" { try p.criar("s.sql", Data(sql.shuffled(de: sorteio))) }
            }
            _ = RotasProjeto.ler(p.pasta); _ = DetectorProjeto.olhar(p.pasta)
        }
    }
    /// Um arquivo pela metade, como fica enquanto alguém digita, não derruba o app nem esconde as rotas dos outros.
    @Test func codigoEstragado() throws {
        try p.criar("bom.js", "require('express')().get('/bom', x)")
        let pedacos = ["app.get(`/a${.}`, x)", "app.get(`${}`, x)", "app.get(`${...}/b`, x)", "app.route({ method: , url: })", "app.route({ method, url: '/c' })", "if (", "switch (req.url) { case", "for (const [", "import {", "export default", "app.use(", "const { a: = req.url", ") } ]", "new URL(", "this.", "`${"]
        for (i, a) in pedacos.enumerated() {
            for (j, b) in pedacos.enumerated() { try p.criar("r\(i)x\(j).js", "const express = require('express'), app = express();\n\(a)\n\(b)") }
        }
        for (i, a) in ["app.MapGroup(", "app.MapGet($\"{\", x)", "[HttpGet(", "[Route(\"a\")] class", "app.MapGet(,)", "var g = ;"].enumerated() { try p.criar("E\(i).cs", "var app = WebApplication.Create();\n\(a)") }
        for (i, a) in ["urlpatterns = [path(", "urlpatterns = [path('a/', include(", "from . import", "@app.get(", "@app.route('/x', methods=", "urlpatterns +="].enumerated() { try p.criar("e\(i).py", "app = FastAPI()\nx = Flask()\n\(a)") }
        #expect(achar().contains("GET /bom"))
    }
    /// Uma função pode usar o que o arquivo só declara depois dela, mas não o que está dentro de outra.
    @Test func nomeDeclaradoDepois() throws {
        try p.criar("a.js", "const app = require('express')();\nfunction ligar() { app.get(`${BASE}/x`, y); app.get(`${DENTRO}/z`, y); }\nconst BASE = '/depois';\nfunction outra() { const DENTRO = '/errado'; }")
        let r = achar(); #expect(r.contains("GET /depois/x")); #expect(!r.contains { $0.contains("errado") })
    }
    @Test func canceladaVoltaVazia() async throws {
        try p.criar("a.js", "require('express')().get('/x', y)")
        #expect(achar() == ["GET /x"])
        let u = p.pasta, t = Task { while !Task.isCancelled { await Task.yield() }; let r = RotasProjeto.ler(u); return r.rotas.isEmpty && !r.mais }
        t.cancel(); #expect(await t.value)
    }
}

private extension [UInt8] {
    /// Um pedaço trocado de lugar.
    func shuffled(de sorteio: (Int) -> Int) -> [UInt8] {
        var b = self; let i = sorteio(count), j = Swift.min(count, i + 1 + sorteio(25)), t = Array(b[i..<j]); b.removeSubrange(i..<j); b.insert(contentsOf: t, at: sorteio(b.count)); return b
    }
}
