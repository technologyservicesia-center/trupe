import PainelCore
import SwiftUI

extension ModeloPainel {
    /// Chaves dos projetos que ainda não estão na lista, e quantas já estavam.
    func procurarChaves() async -> (novas: [ChaveAchada], guardadas: Int) {
        let busca = ChavesProjetos(pasta: pastaProjetos), lista = acessos
        let t = Task.detached { busca.procurar(lista) }
        return await withTaskCancellationHandler { await t.value } onCancel: { t.cancel() }
    }

    /// Leva as chaves escolhidas do arquivo para o cofre. Só cria: o que já existe no cofre não é trocado.
    func importarChaves(_ lista: [ChaveAchada]) async -> (guardadas: Int, erro: String?) {
        let cofre = cofre, busca = ChavesProjetos(pasta: pastaProjetos)
        let r = await Task.detached { () -> (feitas: [ChaveAchada], criadas: [String], falhas: [String], erro: String?) in
            var feitas: [ChaveAchada] = [], criadas: [String] = [], falhas: [String] = []
            let valores = busca.valores(lista)
            for c in lista {
                guard let valor = valores[c.nome] else { falhas.append(c.variavel); continue }
                do {
                    if try cofre.adicionar(valor, nome: c.nome) { criadas.append(c.nome); feitas.append(c) }
                    // Sobrou de uma importação interrompida: se é a mesma, só falta voltar para a lista.
                    else if try cofre.ler(c.nome) == valor { feitas.append(c) } else { falhas.append(c.variavel) }
                } catch { return (feitas, criadas, falhas, error.localizedDescription) }
            }
            return (feitas, criadas, falhas, nil)
        }.value
        let novos = Set(r.feitas.map(\.nome))
        let l = (acessos.filter { !novos.contains($0.nome) } + r.feitas.map { Acesso(nome: $0.nome, descricao: $0.descricao, projeto: $0.projeto, origem: $0.origem) }).sorted { $0.nome < $1.nome }
        if !r.feitas.isEmpty {
            do { try armazem.salvar(l) } catch {
                // Sem a lista, as senhas ficariam no cofre sem ninguém saber delas.
                await Task.detached { for n in r.criadas { try? cofre.apagar(n) } }.value
                return (0, error.localizedDescription)
            }
            acessos = l
            do { try notas.espelharAcessos(l) }
            catch { aviso = "As chaves foram guardadas, mas a lista do Obsidian não foi atualizada: \(error.localizedDescription)" }
        }
        let falhas = r.falhas.isEmpty ? nil : "Não consegui guardar: \(r.falhas.joined(separator: ", ")). O arquivo mudou ou já há outra senha com esse nome no cofre. Para essas, use + Adicionar."
        return (r.feitas.count, r.erro ?? falhas)
    }
}

/// Mostra as chaves encontradas nos projetos, só pelo nome, e guarda as marcadas.
struct ImportarChavesModal: View {
    @Environment(ModeloPainel.self) private var m
    @State private var novas: [ChaveAchada]?
    @State private var guardadas = 0
    @State private var fora: Set<String> = []
    @State private var guardando = false
    @State private var erro: String?

    private var marcadas: [ChaveAchada] { (novas ?? []).filter { !fora.contains($0.id) } }

    var body: some View {
        ZStack {
            Tema.veu.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    TituloPixel("Importar chaves").frame(maxWidth: .infinity, alignment: .leading)
                    Button("Fechar") { m.verChaves = false }.buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction).disabled(guardando)
                }
                conteudo
                if let erro { Text(erro).foregroundStyle(Tema.vermelho).fixedSize(horizontal: false, vertical: true) }
                if novas?.isEmpty == false {
                    HStack(spacing: 14) {
                        Text("\(marcadas.count) de \(Self.chaves(novas?.count ?? 0))").foregroundStyle(Tema.apagado).frame(maxWidth: .infinity, alignment: .leading)
                        Button(guardando ? "Guardando…" : "Guardar no cofre", action: guardar)
                            .buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(marcadas.isEmpty || guardando)
                    }
                }
            }
            .padding(24).frame(maxWidth: 680, maxHeight: 620).caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
            .font(Tema.corpo()).foregroundStyle(Tema.texto).padding(40)
        }
        .task { await procurar() }
    }

    @ViewBuilder private var conteudo: some View {
        if let novas, !novas.isEmpty {
            Text("Aqui aparece só o nome. O valor vai direto do arquivo para o cofre do macOS, e o arquivo do projeto não muda. Se faltar alguma, use + Adicionar.")
                .foregroundStyle(Tema.apagado).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Self.pastas(novas), id: \.self) { p in
                        let grupo = novas.filter { $0.pasta == p }
                        titulo(grupo[0].projeto, grupo); ForEach(grupo) { linha($0) }
                    }
                }.padding(2)
            }.rolagemLimpa(Tema.painel).frame(maxHeight: .infinity).disabled(guardando)
        } else {
            VStack(spacing: 18) {
                Bichinho(fantasia: .policial, humor: novas == nil ? .pensando : .parado, ponto: 6)
                Text(novas == nil ? "Procurando nos seus projetos…" : vazio).foregroundStyle(Tema.apagado).multilineTextAlignment(.center)
                if novas == nil { BarraPixel(parte: nil).frame(width: 260) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private var vazio: String {
        guardadas > 0 ? "Nenhuma chave nova. \(Self.chaves(guardadas)) dos seus projetos já \(guardadas == 1 ? "veio" : "vieram"). Se alguma mudou no projeto, use Trocar na lista."
            : "Não achei chaves na pasta Projetos. Para cadastrar uma por uma, use + Adicionar."
    }
    static func chaves(_ n: Int) -> String { n == 1 ? "1 chave" : "\(n) chaves" }
    static func pastas(_ l: [ChaveAchada]) -> [String] { l.reduce(into: []) { if $0.last != $1.pasta { $0.append($1.pasta) } } }

    private func titulo(_ p: String, _ grupo: [ChaveAchada]) -> some View {
        let ids = Set(grupo.map(\.id)), todas = fora.isDisjoint(with: ids)
        return Button { if todas { fora.formUnion(ids) } else { fora.subtract(ids) } } label: {
            HStack(spacing: 12) {
                CaixaMarca(marcada: todas, meia: !todas && !ids.isSubset(of: fora))
                Text(p).font(Tema.corpo(13).weight(.semibold)).textCase(.uppercase).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 2).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(p), \(Self.chaves(grupo.count))").accessibilityAddTraits(todas ? .isSelected : [])
    }
    private func linha(_ c: ChaveAchada) -> some View {
        let marcada = !fora.contains(c.id)
        return Button { if marcada { fora.insert(c.id) } else { fora.remove(c.id) } } label: {
            HStack(spacing: 12) {
                CaixaMarca(marcada: marcada)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.variavel).lineLimit(1).truncationMode(.middle)
                    Text(c.comum ? "\(c.lugar) · senha curta ou comum, marque se quiser" : c.lugar).font(Tema.corpo(11)).foregroundStyle(Tema.apagado).lineLimit(1).truncationMode(.middle)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 12).padding(.vertical, 8).caixaPixel(Tema.fundo).opacity(marcada ? 1 : 0.6).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(marcada ? .isSelected : [])
    }

    private func procurar() async {
        let r = await m.procurarChaves(), antes = Set((novas ?? []).map(\.id))
        // Uma palavra comum liberada viraria ••• por toda a conversa: só entra se a pessoa quiser.
        fora.formUnion(r.novas.filter { $0.comum && !antes.contains($0.id) }.map(\.id))
        (novas, guardadas) = r
    }
    private func guardar() {
        let lista = marcadas
        guardando = true; erro = nil
        Task {
            let r = await m.importarChaves(lista)
            m.chavesImportadas += r.guardadas
            if let e = r.erro { erro = e; await procurar() } else { m.verChaves = false }
            // Só agora: antes da nova busca, um clique repetiria a lista antiga.
            guardando = false
        }
    }
}
