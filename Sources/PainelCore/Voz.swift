import Foundation

/// Cada cena gerada nasce com uma voz nova: a mesma pessoa sai mais grossa numa e mais fina na outra. Este roteiro mede a altura da voz
/// e a acerta sem mexer no timbre. O diretor de marketing o chama pelo caminho; vai para o Mac junto com as instruções dele.
enum Voz {
    static func arquivo(casa: URL) -> URL { LinkVideo.pasta(casa: casa).appending(path: "voz.py") }
    static func pronta(casa: URL) -> Bool { (try? Data(contentsOf: arquivo(casa: casa))) == Data(roteiro.utf8) }
    static func gravar(casa: URL) throws {
        try FileManager.default.createDirectory(at: LinkVideo.pasta(casa: casa), withIntermediateDirectories: true)
        try Data(roteiro.utf8).write(to: arquivo(casa: casa), options: .atomic)
    }

    static let roteiro = #"""
    # /// script
    # requires-python = ">=3.10"
    # dependencies = ["numpy>=2,<3"]
    #
    # [tool.uv]
    # exclude-newer = "2026-12-20T00:00:00Z"
    # ///
    """Mede e acerta a altura da voz dos personagens, sem engrossar nem afinar o timbre. Escrito pela Trupe.

    voz.py medir CENA[:DE:ATÉ] ...
    voz.py acertar CENA[:DE:ATÉ] SAÍDA.wav ALVO

    ALVO é a altura em Hz. Com DE e ATÉ, em segundos, só esse trecho muda; o resto da cena sai como estava.
    """
    import os, re, subprocess, sys
    import numpy as np

    R = 48000
    PISO, TETO = 70, 400


    def ler(arquivo, taxa=R, canais=1):
        # Se o som começa depois da imagem, entra silêncio no lugar: senão a fala sairia adiantada da boca.
        r = subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-i", "file:" + arquivo, "-vn", "-af", "aresample=async=1:first_pts=0", "-ac", str(canais), "-ar", str(taxa), "-f", "f32le", "-"], capture_output=True)
        if b"does not contain any stream" in r.stderr:
            sys.exit(f"{arquivo} não tem som.")
        if r.returncode or not r.stdout:
            sys.exit(f"Não consegui ler o som de {arquivo}: {r.stderr.decode(errors='replace').strip()[-300:]}")
        return np.frombuffer(r.stdout, np.float32).reshape(-1, canais).astype(np.float64)


    def contorno(x, passo=.01):
        """Altura da voz a cada 10 ms, em Hz; zero onde não há voz. `x` a 16 kHz."""
        t, n, m = 16000, 640, 2048
        p, w = int(t * passo), np.hanning(n)
        x = np.pad(x, n // 2)
        q = np.lib.stride_tricks.sliding_window_view(x, n)[::p]
        q = q - q.mean(1, keepdims=True)
        forca = np.sqrt((q ** 2).mean(1))
        a = np.fft.irfft(np.abs(np.fft.rfft(q * w, m)) ** 2)[:, :t // PISO + 2]
        j = np.fft.irfft(np.abs(np.fft.rfft(w, m)) ** 2)[:t // PISO + 2]
        a = a / (a[:, :1] + 1e-12) / (j / j[0])
        ini, fim = t // TETO, t // PISO
        v = a[:, ini:fim + 1]
        # Os picos de cada quadro, e o caminho mais contínuo entre eles: é o que evita pular uma oitava.
        k = 5
        pico = np.zeros_like(v)
        pico[:, 1:-1] = np.where((v[:, 1:-1] > v[:, :-2]) & (v[:, 1:-1] >= v[:, 2:]), v[:, 1:-1], 0)
        # Entre picos parecidos, o mais curto é a altura; os outros são repetições dele.
        nota = pico - .06 * np.log2(np.arange(ini, fim + 1) / ini)
        ordem = np.argsort(-nota, axis=1)[:, :k]
        val = np.take_along_axis(nota, ordem, 1)
        lag = (ordem + ini).astype(float)
        custo, volta = -val[0], np.zeros((len(v), k), int)
        for i in range(1, len(v)):
            c = custo[None, :] + 1.2 * np.abs(np.log2(lag[i][:, None] / lag[i - 1][None, :]))
            volta[i] = c.argmin(1)
            custo = c.min(1) - val[i]
        e = int(custo.argmin())
        f = np.zeros(len(v))
        fala = np.percentile(forca, 95) * .12
        for i in range(len(v) - 1, -1, -1):
            if pico[i, ordem[i, e]] > .55 and forca[i] > fala:
                f[i] = t / lag[i, e]
            e = volta[i, e]
        return f


    def altura(f):
        s = f[f > 0]
        return (float(np.median(s)), *np.percentile(s, [10, 90])) if len(s) >= 30 else None


    def acertar(x, f, fator):
        """Junta de novo os ciclos da voz mais perto ou mais longe uns dos outros. Cada ciclo fica igual, então o timbre não muda; a duração também não."""
        mono, n = x.mean(1), len(x)
        base = np.interp(np.arange(n), np.arange(len(f)) * R // 100, f)
        voz = np.repeat(f > 0, R // 100)[:n]
        voz = np.pad(voz, (0, n - len(voz)))
        saida, peso = np.zeros_like(x), np.zeros(n)
        b = np.flatnonzero(np.diff(np.r_[0, voz.astype(int), 0]))
        mascara = np.zeros(n)
        for ini, fim in zip(b[::2], b[1::2]):
            if fim - ini < R // 25:
                continue
            # As marcas: um pico por ciclo, na mesma polaridade.
            s = 1 if mono[ini:fim].max() > -mono[ini:fim].min() else -1
            P = R / np.clip(base[ini:fim], PISO, TETO)
            i = ini + int(np.argmax(s * mono[ini:ini + int(P[0])]))
            m = [i]
            while True:
                p = P[min(m[-1] - ini, len(P) - 1)]
                a, z = int(m[-1] + .75 * p), int(m[-1] + 1.25 * p)
                if z >= fim:
                    break
                j = np.arange(a, z)
                m.append(a + int(np.argmax(s * mono[a:z] * (1 - .4 * np.abs(j - m[-1] - p) / p))))
            if len(m) < 4:
                continue
            m = np.array(m)
            t = float(m[0])
            while t <= m[-1]:
                k = int(np.argmin(np.abs(m - t)))
                p = m[min(k + 1, len(m) - 1)] - m[max(k - 1, 0)]
                p = int(p / (2 if 0 < k < len(m) - 1 else 1))
                c, q = int(round(t)), np.arange(-p, p)
                ok = (m[k] + q >= 0) & (m[k] + q < n) & (c + q >= 0) & (c + q < n)
                w = .5 + .5 * np.cos(np.pi * q[ok] / p)
                saida[c + q[ok]] += x[m[k] + q[ok]] * w[:, None]
                peso[c + q[ok]] += w
                t += p / fator
            mascara[m[0]:m[-1]] = 1
        # Onde não há voz, o som original. A passagem de um para o outro leva 6 ms.
        g = R * 6 // 1000
        mascara = np.convolve(mascara, np.ones(g) / g, "same")
        novo = saida / np.maximum(peso, .35)[:, None]
        y = novo * mascara[:, None] + x * (1 - mascara[:, None])
        v = mascara > .99
        if v.any():
            y *= 1 + (np.sqrt((x[v] ** 2).mean() / max((y[v] ** 2).mean(), 1e-12)) - 1) * mascara[:, None]
        return y


    def abrir(cena):
        """O arquivo e o contorno da voz dele, só dentro do trecho pedido."""
        m = re.fullmatch(r"(.+):([\d.]+):([\d.]+)", cena)
        arquivo = m[1] if m else cena
        f = contorno(ler(arquivo, taxa=16000)[:, 0])
        if m:
            f[:int(float(m[2]) * 100)] = 0
            f[int(float(m[3]) * 100):] = 0
        return arquivo, f


    if __name__ == "__main__":
        if sys.argv[1:2] == ["medir"] and len(sys.argv) > 2:
            for cena in sys.argv[2:]:
                a = altura(abrir(cena)[1])
                print(f"{cena}: {a[0]:.0f} Hz (de {a[1]:.0f} a {a[2]:.0f})" if a else f"{cena}: quase sem voz")
        elif sys.argv[1:2] == ["acertar"] and len(sys.argv) == 5:
            cena, saida, alvo = sys.argv[2], sys.argv[3], float(sys.argv[4])
            arquivo, f = abrir(cena)
            a = altura(f) or sys.exit("Quase não há voz aqui.")
            fator = alvo / a[0]
            if not .5 < fator < 2:
                sys.exit(f"A voz está em {a[0]:.0f} Hz, longe demais de {alvo:.0f}. Gere a cena de novo.")
            y = acertar(ler(arquivo, canais=2), f, fator)
            y = y * min(1, .98 / np.abs(y).max())
            os.makedirs(os.path.dirname(saida) or ".", exist_ok=True)
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(R), "-ac", "2", "-i", "-", "-c:a", "pcm_s16le", "file:" + saida], input=y.astype(np.float32).tobytes(), check=True)
            print(f"{cena}: de {a[0]:.0f} para {alvo:.0f} Hz ({(fator - 1) * 100:+.0f}%)")
        else:
            sys.exit(__doc__)

    """#
}
