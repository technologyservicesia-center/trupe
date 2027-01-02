import PainelCore
import SwiftUI

/// Uma linha da lista "Quem vai cuidar" no Novo canal.
struct OpcaoCuidador: Identifiable, Equatable {
    let id: String
    let titulo: String
    let detalhe: String

    /// O indicado vem primeiro; o resto segue na ordem de sempre.
    static func lista(indicado: String, agentes: [Agente], canais: [Canal]) -> [OpcaoCuidador] {
        var l = [OpcaoCuidador(id: "geral", titulo: "Claude geral", detalhe: "Resolve um pouco de tudo")]
        l += agentes.map {
            let d = $0.descricao.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return OpcaoCuidador(id: "agente:" + $0.nome, titulo: $0.nome, detalhe: ($0.soLeitura ? "Só lê. " : "") + d)
        }
        // Fora da indicação, o botão "Novo agente" fica acima da lista, à vista.
        if indicado == "criar" { l.append(OpcaoCuidador(id: "criar", titulo: "Criar um agente novo", detalhe: "Para algo que vai se repetir")) }
        l += canais.map { OpcaoCuidador(id: "canal:\($0.id)", titulo: $0.titulo, detalhe: "Continuar neste canal") }
        return l.filter { $0.id == indicado } + l.filter { $0.id != indicado }
    }
}

struct LinhaCuidador: View {
    let opcao: OpcaoCuidador
    let fantasia: Fantasia?
    let indicado: Bool
    let escolhido: Bool
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 12) {
                Bichinho(fantasia: fantasia, ponto: 2, animado: false).frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(opcao.titulo).font(Tema.corpo(13).weight(.semibold)).lineLimit(1)
                    if !opcao.detalhe.isEmpty { Text(opcao.detalhe).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if indicado {
                    Text("Indicado").font(Tema.corpo(11).weight(.semibold)).foregroundStyle(Tema.sobreCor)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(FormaPixel(degrau: 2).fill(Tema.laranja))
                }
                Rectangle().fill(escolhido ? Tema.laranja : .clear).frame(width: 8, height: 8).padding(4)
                    .overlay(Rectangle().stroke(escolhido ? Tema.laranja : Tema.linha, lineWidth: 2))
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(FormaPixel(degrau: 3).fill(escolhido ? Tema.elevado : .clear))
            .overlay(FormaPixel(degrau: 3).stroke(escolhido ? Tema.laranja : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(opcao.titulo + (indicado ? ", indicado" : "") + ", " + opcao.detalhe)
        .accessibilityAddTraits(escolhido ? .isSelected : [])
    }
}
