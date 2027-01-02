extension LinkVideo {
    /// Roda no Node, sem nenhum pacote. Quando o site não deixa baixar, é o que ainda consegue ver o vídeo ou o carrossel.
    static let navegador = #"""
    // Abre um link num navegador sem janela e fotografa o que aparece: quadros do vídeo, cada tela do carrossel ou a página.
    // Perfil novo a cada vez: não usa a conta nem os cookies da pessoa. Uso: node navegador.mjs LINK PASTA
    import { spawn } from 'node:child_process'
    import { existsSync, mkdirSync, mkdtempSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs'
    import { homedir, tmpdir } from 'node:os'
    import { join } from 'node:path'

    const [link, pasta] = process.argv.slice(2)
    const espera = ms => new Promise(r => setTimeout(r, ms))

    function navegador() {
      for (const n of ['Google Chrome', 'Chromium', 'Microsoft Edge', 'Brave Browser'])
        for (const b of ['/Applications', join(homedir(), 'Applications')]) { const p = `${b}/${n}.app/Contents/MacOS/${n}`; if (existsSync(p)) return p }
      // O que o HyperFrames baixa quando o Mac não tem nenhum. A pasta tem o mesmo nome do programa.
      for (const b of ['.cache/hyperframes/chrome', '.cache/puppeteer'].map(p => join(homedir(), p))) {
        if (!existsSync(b)) continue
        const achado = readdirSync(b, { recursive: true }).find(f => /(^|\/)(chrome-headless-shell|Google Chrome for Testing)$/.test(f) && statSync(join(b, f)).isFile())
        if (achado) return join(b, achado)
      }
      throw new Error('TRUPE_SEM_NAVEGADOR')
    }

    let programa; try { programa = navegador() } catch (e) { console.log(e.message); process.exit(1) }
    const perfil = mkdtempSync(join(tmpdir(), 'trupe-navegador-'))
    // Conversa por um cano, e não por uma porta: nenhum outro programa do Mac alcança este navegador.
    const p = spawn(programa, ['--headless=new', '--remote-debugging-pipe', `--user-data-dir=${perfil}`, '--no-first-run', '--no-default-browser-check', '--mute-audio',
      '--disable-extensions', '--disable-sync', '--disable-background-networking', '--use-mock-keychain', '--window-size=540,1100', '--lang=pt-BR', 'about:blank'], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] })
    let n = 0, resto = '', sessao, interno = false; const abertas = new Map()
    // Um site pode redirecionar para um aparelho da casa, ou ter um nome que aponta para ele: vale o endereço que respondeu.
    const daCasa = ip => /^\[?(0\.|10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|::1\b|::ffff:|f[cd]|fe[89ab])/i.test(ip || '')
    p.stdio[4].on('data', d => {
      const partes = (resto + d).split('\0'); resto = partes.pop()
      for (const t of partes) { const m = JSON.parse(t), a = abertas.get(m.id); if (m.method === 'Network.responseReceived' && m.params.type === 'Document' && daCasa(m.params.response.remoteIPAddress)) interno = true; if (a) { abertas.delete(m.id); m.error ? a[1](new Error(m.error.message)) : a[0](m.result) } }
    })
    p.stdio[3].on('error', () => {})
    const manda = (method, params = {}) => new Promise((ok, erro) => { abertas.set(++n, [ok, erro]); p.stdio[3].write(JSON.stringify({ id: n, method, params, sessionId: sessao }) + '\0') })
    // O texto de um erro é escrito pela página e não pode chegar a quem lê a saída.
    const roda = async (f, ...a) => { const r = await manda('Runtime.evaluate', { expression: `(${f})(...${JSON.stringify(a)})`, awaitPromise: true, returnByValue: true }); if (interno) throw new Error('unsupported url'); if (r.exceptionDetails) throw new Error('a página não deixou'); return r.result.value }

    let saindo = false
    function sair(c) { if (saindo) return; saindo = true; try { p.kill('SIGKILL') } catch {} ; setTimeout(() => { rmSync(perfil, { recursive: true, force: true, maxRetries: 5 }); process.exit(c) }, 200) }
    setTimeout(() => { console.log('ERROR: timed out'); sair(1) }, 75_000).unref()
    for (const s of ['SIGTERM', 'SIGINT', 'SIGHUP']) process.on(s, () => sair(1))
    p.on('error', () => sair(1)); p.on('exit', () => sair(fotos ? 0 : 1))

    // Fecha convite de cadastro e recusa os cookies que dá para recusar.
    const limpa = () => {
      const b = [...document.querySelectorAll('button,[role=button]')], t = e => (e.getAttribute('aria-label') || e.querySelector('[aria-label]')?.getAttribute('aria-label') || e.innerText || '').trim()
      b.find(e => /^(recusar|rejeitar|decline|reject|only allow essential|permitir apenas)/i.test(t(e)))?.click()
      const d = [...document.querySelectorAll('[role=dialog]')].at(-1)
      if (d) b.filter(e => d.contains(e)).find(e => /^(fechar|close|agora não|not now)$/i.test(t(e)))?.click()
    }
    // O vídeo, ou a maior imagem, que está à vista.
    const alvo = () => {
      const area = e => { const r = e.getBoundingClientRect(); return Math.max(0, Math.min(r.right, innerWidth) - Math.max(r.left, 0)) * Math.max(0, Math.min(r.bottom, innerHeight) - Math.max(r.top, 0)) }
      const maior = l => l.map(e => [area(e), e]).filter(x => x[0] > 40000).sort((a, b) => b[0] - a[0])[0]?.[1]
      const v = maior([...document.querySelectorAll('video')].filter(e => e.videoWidth)), e = v || maior([...document.images])
      if (!e) return null
      if (!v) e.scrollIntoView({ block: 'center' })
      const r = e.getBoundingClientRect(), x = Math.max(0, r.x), y = Math.max(0, r.y)
      return { video: !!v, dura: v && isFinite(v.duration) ? v.duration : 0, src: e.currentSrc || '', x, y, width: Math.min(r.right, innerWidth) - x, height: Math.min(r.bottom, innerHeight) - y }
    }
    const vaiPara = async t => { const v = [...document.querySelectorAll('video')].filter(e => e.videoWidth).sort((a, b) => b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0]; v.muted = true; v.pause(); if (t !== null) { await new Promise(r => { v.onseeked = r; v.currentTime = t; setTimeout(r, 4000) }) } await new Promise(r => setTimeout(r, 150)) }
    const proxima = () => { const b = [...document.querySelectorAll('button,[role=button]')].find(e => /^(avançar|próxim[oa]|next|next slide)$/i.test((e.getAttribute('aria-label') || '').trim()) && e.getBoundingClientRect().width); b?.click(); return !!b }

    let fotos = 0
    async function foto(q, nome) {
      if (interno) throw new Error('unsupported url')
      const r = await manda('Page.captureScreenshot', { format: 'jpeg', quality: 90, ...(q && { clip: { x: q.x, y: q.y, width: q.width, height: q.height, scale: 1 } }) })
      writeFileSync(join(pasta, `${String(++fotos).padStart(2, '0')}${nome}.jpg`), Buffer.from(r.data, 'base64'))
    }

    try {
      const u = new URL(link); if (!/^https?:$/.test(u.protocol) || !u.hostname.includes('.')) throw new Error('unsupported url')
      mkdirSync(pasta, { recursive: true })
      const { targetId } = await manda('Target.createTarget', { url: 'about:blank' }); ({ sessionId: sessao } = await manda('Target.attachToTarget', { targetId, flatten: true }))
      await manda('Browser.setDownloadBehavior', { behavior: 'deny' }).catch(() => {})
      await manda('Page.enable'); await manda('Network.enable'); await manda('Emulation.setDeviceMetricsOverride', { width: 540, height: 1100, deviceScaleFactor: 2, mobile: false })
      const a = await manda('Page.navigate', { url: link }); if (a.errorText) throw new Error('failed to resolve ' + a.errorText)
      let q = null
      // Espera a página assentar: até 20 segundos, e mais um pouco depois que a imagem aparece, porque o convite costuma vir depois.
      for (let i = 0; i < 20 && !q; i++) { await espera(1000); await roda(limpa); q = await roda(alvo) }
      await espera(2500); await roda(limpa); await espera(600); q = await roda(alvo) || q
      if (q?.video && q.dura > 1) {
        const total = Math.min(16, Math.max(6, Math.round(q.dura / 2)))
        for (let i = 0; i < total; i++) { const t = q.dura * (i + 0.5) / total; await roda(vaiPara, t); await foto(await roda(alvo) || q, `-${t.toFixed(1)}s`) }
      } else if (q) {
        const vistas = new Set()
        for (let i = 0; i < 20; i++) {
          q = await roda(alvo); if (!q) break
          if (!vistas.has(q.src)) { vistas.add(q.src); await foto(q, '') }
          if (!await roda(proxima)) break
          await espera(900)
        }
      } else await foto(null, '-pagina')
      console.log(`TRUPE_IMAGENS ${fotos}`); sair(0)
    } catch (e) { console.log(e.message.startsWith('TRUPE_') ? e.message : 'ERROR: ' + e.message); sair(fotos ? 0 : 1) }

    """#
}
