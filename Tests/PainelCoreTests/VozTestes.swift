import Foundation
import Testing
@testable import PainelCore

struct VozTestes {
    let casa = PastaDeTeste.nova("voz")

    @Test func ferramentaVaiJuntoComODiretor() async throws {
        let p = Preparo(casa: casa, usuario: "ana", caminhos: ["/usr/bin", "/bin"])
        #expect(!p.pronta(.agentes)); try await p.instalar(.agentes); #expect(p.pronta(.agentes))
        // Uma versão antiga do roteiro volta a contar como falta, e é trocada.
        try Data("velho".utf8).write(to: Voz.arquivo(casa: casa)); #expect(!p.pronta(.agentes))
        try await p.instalar(.agentes); #expect(try String(contentsOf: Voz.arquivo(casa: casa), encoding: .utf8) == Voz.roteiro)
        #expect(Voz.arquivo(casa: casa).path.hasSuffix(".local/share/trupe/voz.py") && Videos.instrucoes.contains("~/.local/share/trupe/voz.py medir") && Videos.instrucoes.contains("~/.local/share/trupe/voz.py acertar"))
    }
    /// Uma voz de mentira a 100 Hz e outra a 200: as duas chegam a 140, com o timbre e a duração de antes. Precisa do uv e do ffmpeg: VOZ=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VOZ"] != nil)) func mudaAAlturaSemMudarOTimbre() async throws {
        try Voz.gravar(casa: casa)
        let prova = casa.appending(path: "prova.py")
        try Data(#"""
        # /// script
        # requires-python = ">=3.10"
        # dependencies = ["numpy>=2,<3"]
        #
        # [tool.uv]
        # exclude-newer = "2026-12-20T00:00:00Z"
        # ///
        import subprocess, sys
        import numpy as np
        sys.path.insert(0, sys.argv[1])
        import voz
        def fala(hz, s=4):
            n = voz.R * s; t = np.arange(n) / voz.R
            fase = np.cumsum(hz * (1 + .08 * np.sin(2 * np.pi * .7 * t))) / voz.R
            x = np.diff(np.floor(fase), prepend=0.)
            for f, b in ((600, 90), (1400, 110), (2600, 160)):
                r = np.exp(-np.pi * b / voz.R); k = np.arange(4000)
                x = np.fft.irfft(np.fft.rfft(x, 2 ** 18) * np.fft.rfft(r ** k * np.sin(2 * np.pi * f * (k + 1) / voz.R), 2 ** 18))[:n]
            return .3 * x / np.abs(x).max() * (np.sin(2 * np.pi * .5 * t) ** 2 > .05)
        def picos(x):
            q = np.abs(np.fft.rfft(x)) ** 2; h = np.fft.rfftfreq(len(x), 1 / voz.R)
            return [float((q[m] * h[m]).sum() / q[m].sum()) for m in ((h > c - 250) & (h < c + 250) for c in (600, 1400, 2600))]
        for hz in (100, 200):
            x = fala(hz); a = f"{sys.argv[1]}/{hz}.wav"; b = f"{sys.argv[1]}/{hz}-certo.wav"; c = f"{sys.argv[1]}/{hz}-trecho.wav"
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(voz.R), "-ac", "1", "-i", "-", a], input=x.astype(np.float32).tobytes(), check=True)
            subprocess.run([sys.executable, voz.__file__, "acertar", a, b, "140"], check=True, stdout=2)
            subprocess.run([sys.executable, voz.__file__, "acertar", a + ":2:4", c, "140"], check=True, stdout=2)
            y, z = voz.ler(b)[:, 0], voz.ler(c)[:, 0]
            assert abs(voz.altura(voz.contorno(voz.ler(a, 16000)[:, 0]))[0] / hz - 1) < .03
            assert abs(voz.altura(voz.contorno(voz.ler(b, 16000)[:, 0]))[0] / 140 - 1) < .03
            assert len(y) == len(x) == len(z)
            assert all(abs(p / q - 1) < .04 for p, q in zip(picos(y), picos(x))), (picos(x), picos(y))
            assert np.abs(z[:voz.R * 19 // 10] - x[:voz.R * 19 // 10]).max() < .01
            assert abs(voz.altura(voz.contorno(voz.ler(c, 16000)[:, 0])[205:])[0] / 140 - 1) < .04
        # O som que começa 1 s depois da imagem continua no lugar, numa pasta que ainda não existe e com dois-pontos no nome.
        cena, certa = "tarde:1.mp4", "nova/pasta/tarde:1.wav"
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=d=5:s=64x64", "-itsoffset", "1", "-i", a, "-c:a", "aac", "file:" + cena], check=True)
        subprocess.run([sys.executable, voz.__file__, "acertar", cena, certa, "140"], check=True, stdout=2)
        y = voz.ler(certa)[:, 0]; assert abs(len(y) / voz.R - 5) < .06 and np.abs(y[:voz.R * 9 // 10]).max() < .01, len(y)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=d=1:s=64x64", "muda.mp4"], check=True)
        assert "muda.mp4 não tem som." in subprocess.run([sys.executable, voz.__file__, "medir", "muda.mp4"], capture_output=True, text=True).stderr
        r = subprocess.run([sys.executable, voz.__file__, "acertar", a, b, "60"], capture_output=True, text=True)
        assert r.returncode and "longe demais" in r.stderr
        print("CERTO")
        """#.utf8).write(to: prova)
        let d = try await Executor.rodar(URL(filePath: "/bin/bash"), ["-c", "exec uv run --script \"$1\" \"$2\" 2>&1", "-", prova.path, LinkVideo.pasta(casa: casa).path], ambiente: ProcessInfo.processInfo.environment, pasta: casa, limite: .seconds(100))
        #expect(String(decoding: d, as: UTF8.self).hasSuffix("CERTO\n"), "\(String(decoding: d, as: UTF8.self))")
    }
}
