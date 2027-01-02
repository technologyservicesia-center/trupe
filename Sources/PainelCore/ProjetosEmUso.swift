import Darwin
import Foundation

/// Os projetos de `~/Projetos` com algum programa da pessoa trabalhando agora, ou com hora marcada para rodar: um servidor ligado, um terminal aberto, um robô da madrugada.
public enum ProjetosEmUso {
    /// Só os nomes das pastas. O que está escrito no comando de cada programa pode ter senha: é olhado na memória e não sai daqui.
    public static func agora(casa: URL) async -> Set<String> {
        let tabela = casa.path == NSHomeDirectory() ? await tabelaDoCron() : ""
        return rodando(casa: casa).union(marcados(casa: casa, cron: tabela))
    }
    private static func rodando(casa: URL) -> Set<String> {
        let eu = getuid(); var r: Set<String> = []
        func ver(_ t: String) { if let n = projeto(t, casa: casa) { r.insert(n) } }
        for pid in pids() where pid > 0 && pid != getpid() {
            var b = proc_bsdshortinfo()
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &b, Int32(MemoryLayout<proc_bsdshortinfo>.size)) > 0, b.pbsi_uid == eu else { continue }
            var v = proc_vnodepathinfo()
            if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 {
                ver(withUnsafeBytes(of: &v.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } + "/")
            }
            for a in comando(pid) { ver(a) }
        }
        return r
    }
    /// De que projeto é este caminho.
    public static func projeto(_ caminho: String, casa: URL) -> String? {
        let raiz = casa.appending(path: "Projetos").path + "/"
        return caminho.hasPrefix(raiz) ? caminho.dropFirst(raiz.count).split(separator: "/", maxSplits: 1).first.map(String.init) : nil
    }
    /// Os projetos que o macOS roda sozinho: citados num agendamento da pessoa, ou no roteiro que ele chama. Citar já basta, porque tirar uma peça faria o robô falhar calado.
    static func marcados(casa: URL, cron: String) -> Set<String> {
        let fm = FileManager.default, nomes = (try? fm.contentsOfDirectory(atPath: casa.appending(path: "Projetos").path)) ?? []
        guard !nomes.isEmpty else { return [] }
        var textos: [String] = []
        func juntar(_ v: Any) {
            if let t = v as? String { textos.append(t) } else if let l = v as? [Any] { l.forEach(juntar) } else if let d = v as? [String: Any] { d.values.forEach(juntar) }
        }
        let agentes = casa.appending(path: "Library/LaunchAgents")
        for n in ((try? fm.contentsOfDirectory(atPath: agentes.path)) ?? []).filter({ $0.hasSuffix(".plist") }).prefix(300) {
            guard let d = try? Data(contentsOf: agentes.appending(path: n)), let v = try? PropertyListSerialization.propertyList(from: d, format: nil) else { continue }
            juntar(v)
        }
        textos.append(cron)
        // O roteiro que o agendamento chama, sem seguir adiante.
        let roteiros = textos.flatMap { $0.split { $0.isWhitespace || "\"'".contains($0) } }.map { String($0).replacing(/^(~|\$HOME)(?=\/)/, with: casa.path) }
            .filter { $0.hasPrefix("/") && ["", "sh", "zsh", "bash", "command", "py", "js", "rb"].contains(($0 as NSString).pathExtension.lowercased()) }
        for c in Set(roteiros).prefix(300) {
            guard let a = try? fm.attributesOfItem(atPath: c), a[.type] as? FileAttributeType == .typeRegular, (a[.size] as? Int ?? .max) < 200_000, let t = try? String(contentsOfFile: c, encoding: .utf8) else { continue }
            textos.append(t)
        }
        return Set(nomes.filter { n in textos.contains { $0.contains("Projetos/" + n) } })
    }
    /// Com prazo: o `Process` do sistema às vezes não percebe que o programa acabou, e a faxina ficaria presa.
    private static func tabelaDoCron() async -> String {
        let s = try? await Programa.rodar(URL(filePath: "/usr/bin/crontab"), ["-l"], ambiente: ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()], pasta: URL(filePath: "/"), limite: .seconds(5))
        return s.map { String(decoding: $0.saida, as: UTF8.self) } ?? ""
    }
    private static func pids() -> [pid_t] {
        var l = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = proc_listallpids(&l, Int32(l.count * MemoryLayout<pid_t>.size)); return Array(l.prefix(max(0, Int(n))))
    }
    /// O programa e o que veio escrito depois dele, sem as variáveis de ambiente, que vêm no mesmo pacote.
    private static func comando(_ pid: pid_t) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], n = 0
        guard sysctl(&mib, 3, nil, &n, nil, 0) == 0, n > 4 else { return [] }
        var b = [UInt8](repeating: 0, count: n)
        guard sysctl(&mib, 3, &b, &n, nil, 0) == 0, n > 4 else { return [] }
        let quantos = b.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        return b[4..<n].split(separator: 0).prefix(max(0, min(quantos, 200)) + 1).map { String(decoding: $0, as: UTF8.self) }
    }
}
