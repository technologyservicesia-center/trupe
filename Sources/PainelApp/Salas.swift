import PainelCore
import SwiftUI

/// Marketing e Código podem ser desligados nas Configurações. Desligada, a sala some do menu, e o que foi feito nela fica guardado.
extension ModeloPainel {
    func ligarMarketing(_ v: Bool) {
        let k = marketing
        let trabalhando = k.criando || k.baixando || videos.contains { c in switch situacao(c) { case .espera, .fazendo: true; case .pronto, .parado: false } }
        guard v || !trabalhando else { aviso = "O Marketing ainda está com uma criação em andamento. Espere terminar ou pare a criação antes de desligar."; return }
        guard guardar(SalasLigadas(marketing: v, codigo: salas.codigo)) else { return }
        if v { Task { await prepararMac(denovo: true) }; return }
        // O Claude Code serve às conversas também: só o resto da instalação para.
        if k.instalando != .claude { k.tarefa?.cancel() }
        if noMarketing { tela = .inicio }
    }
    func ligarCodigo(_ v: Bool) {
        if !v {
            if let d = codigo.semSalvar.first { aviso = "\(Pergunta.citar(d.nome)) ainda não foi salvo na sala Código. Salve ou feche o arquivo antes de desligar."; return }
            if let p = codigo.espacos.flatMap(\.terminais).compactMap(\.naFrente).first { aviso = "\(Pergunta.citar(p)) ainda está rodando no terminal da sala Código. Espere terminar ou feche o terminal antes de desligar."; return }
            if let x = codigo.espacos.first(where: { $0.ferramentas.mensagem.contains { !$0.isWhitespace } }) { aviso = "Você escreveu a descrição de uma versão em \(Pergunta.citar(x.projeto.nome)) e ainda não gravou. Grave ou apague o texto, na aba Git, antes de desligar."; return }
            if codigo.espacos.contains(where: { $0.ferramentas.fazendo != nil || $0.ferramentas.ocupado != nil }) { aviso = "A sala Código ainda está no meio de uma tarefa. Espere terminar antes de desligar."; return }
        }
        guard guardar(SalasLigadas(marketing: salas.marketing, codigo: v)), !v else { return }
        if tela == .codigo { tela = .inicio }
        esvaziarCodigo()
    }
    private func guardar(_ s: SalasLigadas) -> Bool {
        do { try armazem.salvar(s) } catch { aviso = "Não consegui salvar a sua escolha: \(error.localizedDescription)"; return false }
        salas = s; return true
    }
}

/// Num Mac novo, o Claude Code ainda não chegou: sem ele não há conta nem conversa. Fica no lugar do "Entrar".
struct CartaoClaude: View {
    @Environment(ModeloPainel.self) private var m
    var body: some View {
        // As outras peças seguem chegando depois que esta falhou: o motivo aparece já.
        let k = m.marketing, erro = k.denovo ? nil : k.erros[.claude], instalando = k.preparando && erro == nil
        VStack(alignment: .leading, spacing: 10) {
            Text(instalando ? "Instalando o Claude Code. Leva uns minutos." : "Falta o Claude Code neste Mac." + (erro.map { " \($0)" } ?? "")).font(Tema.corpo(12)).fixedSize(horizontal: false, vertical: true)
            if instalando { BarraPixel(parte: nil) }
            else { Button(erro == nil ? "Instalar" : "Tentar de novo") { Task { await m.prepararMac(denovo: true) } }.buttonStyle(BotaoPixel(cor: Tema.amarelo, letra: Tema.sobreCor)) }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).caixaPixel(Tema.elevado, borda: Tema.amarelo)
    }
}
