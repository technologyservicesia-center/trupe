import AppKit
import PainelCore
import SwiftUI

/// As rotas do projeto: a lista de um lado; do outro, rodar a escolhida e ver o código dela.
struct RotasView: View {
    let espaco: EspacoProjeto, estado: EstadoFerramentas
    @Environment(ModeloPainel.self) private var m
    private var rodar: EstadoRotas { espaco.rotas }
    var body: some View {
        DuasPartes {
            if let l = estado.rotas {
                ListaDeItens(itens: l, pesquisa: "Pesquisar rota", vazio: "Não encontrei nenhuma rota no código deste projeto.") { "\($0.metodo ?? "") \($0.caminho) \($0.arquivo)" } conta: { $0 == 1 ? "1 rota" : "\($0)\(estado.maisRotas ? "+" : "") rotas" } linha: { r in
                    LinhaDeItem(titulo: r.caminho, detalhe: "\(r.arquivo):\(r.linha)", escolhida: r.id == escolhida?.id, etiqueta: (r.metodo ?? "TODOS", Self.cor(r.metodo)), corte: .middle) { estado.rota = r.id; rodar.mostrar(r) }
                }
            } else { Text("Procurando as rotas no código…").foregroundStyle(Tema.apagado).frame(maxWidth: .infinity, maxHeight: .infinity) }
        } detalhe: {
            if let r = escolhida {
                VStack(spacing: 12) {
                    CabecalhoDetalhe(titulo: "\(r.metodo ?? "Qualquer método") \(r.caminho)", detalhe: r.caminho.hasPrefix("…") ? "O começo do endereço não está escrito perto daqui." : "Escrita no código do projeto") { AbrirNoEditor(espaco: espaco, arquivo: r.arquivo, linha: r.linha) }
                    GeometryReader { g in partes(r, largo: g.size.width >= 760) }
                }
                // A primeira da lista também fica presa: uma rota nova no código não troca a que está na tela.
                .onChange(of: r.id, initial: true) { estado.rota = r.id; rodar.mostrar(r) }
            } else { AvisoSimples(estado.rotas == nil ? "Lendo o projeto…" : "As rotas aparecem aqui quando o projeto tem um servidor.") }
        }
        .task { while !Task.isCancelled { if NSApp.isActive || estado.rotas == nil { await estado.lerRotas() }; try? await Task.sleep(for: .seconds(15)) } }
        // Uma olhada só, para sugerir a porta de um container que esteja no ar.
        .task { if estado.docker == nil, estado.retrato.ferramentas.contains(.containers) { await estado.olharDocker() } }
        .onAppear { m.lembrarRotas(rodar) }.onDisappear { m.guardarRotas(rodar) }
    }

    private func partes(_ r: RotaApi, largo: Bool) -> some View {
        let aba = largo && rodar.aba == .resposta ? .rodar : rodar.aba
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AbaRota("Rodar", ativa: aba == .rodar) { rodar.aba = .rodar }
                if !largo { AbaRota("Resposta", ativa: aba == .resposta) { rodar.aba = .resposta } }
                AbaRota("Código", ativa: aba == .codigo) { rodar.aba = .codigo }
            }
            if aba == .codigo { TrechoDeArquivo(espaco: espaco, arquivo: r.arquivo, linha: r.linha) }
            else {
                HStack(spacing: 14) {
                    VStack(spacing: 12) {
                        if aba == .rodar { FormularioRota(rota: r, estado: rodar, portas: portas).id(EstadoRotas.chave(r)) } else { RespostaRotaView(rota: r, estado: rodar) }
                        BarraRodar(rota: r, estado: rodar)
                    }.frame(maxWidth: largo ? 520 : .infinity)
                    if largo { RespostaRotaView(rota: r, estado: rodar) }
                }
            }
        }
    }

    /// Do Docker do projeto, só os números das portas. O que está no ar vem primeiro.
    private var portas: [Int] {
        var l: [ContainerDocker] = []; if case .ligado(let t)? = estado.docker { l = t }
        let pasta = espaco.pasta.standardizedFileURL.path, daqui = l.filter { c in c.estado != .parado && c.pasta.map { $0 == pasta || $0.hasPrefix(pasta + "/") } ?? false }
        return Array(PortaLocal.ler(daqui.flatMap(\.portas) + estado.retrato.servicos.flatMap(\.portas)).prefix(2))
    }
    /// Pela linha exata e, se o código mudou de lugar, pela mesma rota.
    private var escolhida: RotaApi? { estado.rotas?.first { $0.id == estado.rota } ?? estado.rotas?.first { EstadoRotas.chave($0) == rodar.chave } ?? estado.rotas?.first }
    private static func cor(_ m: String?) -> Color { switch m { case "GET": Tema.verde; case "POST": Tema.amarelo; case "DELETE": Tema.vermelho; case nil: Tema.apagado; default: Tema.laranja } }
}
