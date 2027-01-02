import PainelCore
import SwiftUI

/// Janelinha para guardar uma senha nova ou trocar uma que já existe.
struct FormularioAcesso: View {
    enum Alvo: Equatable { case novo, trocar(Acesso) }
    let alvo: Alvo
    @Environment(ModeloPainel.self) private var m
    @State private var nome = ""
    @State private var descricao = ""
    @State private var senha = ""
    @State private var erro: String?
    @State private var guardando = false
    @FocusState private var foco: Campo?
    private enum Campo { case nome, senha }

    private var existente: Acesso? { if case .trocar(let a) = alvo { a } else { nil } }
    private var final: String { existente?.nome ?? NomeAcesso.sugerir(nome) }
    /// Sem isto, adicionar com um nome repetido trocaria a senha antiga sem avisar.
    private var repetido: Bool { existente == nil && m.acessos.contains { $0.nome == final } }
    private var pronto: Bool { NomeAcesso.valido(final) && !repetido && !senha.isEmpty && !guardando }

    var body: some View {
        ZStack {
            Tema.veu.ignoresSafeArea()
                .onTapGesture { if nome.isEmpty, senha.isEmpty, !guardando { fechar() } }
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    TituloPixel(existente == nil ? "Novo acesso" : "Trocar senha").frame(maxWidth: .infinity, alignment: .leading)
                    Button("Fechar") { fechar() }.buttonStyle(BotaoPixel()).keyboardShortcut(.cancelAction).disabled(guardando)
                }
                if let existente { Text(existente.nome).foregroundStyle(Tema.laranja) }
                else { TextField("Nome, ex.: Senha do e-mail", text: $nome).textFieldStyle(.plain).focused($foco, equals: .nome).padding(10).caixaPixel(Tema.fundo) }
                TextField("Para que serve", text: $descricao).textFieldStyle(.plain).padding(10).caixaPixel(Tema.fundo)
                SecureField(existente == nil ? "Senha ou chave" : "Nova senha ou chave", text: $senha).textFieldStyle(.plain)
                    .focused($foco, equals: .senha).onSubmit { guardar() }.padding(10).caixaPixel(Tema.fundo)
                if let aviso { Text(aviso).foregroundStyle(Tema.vermelho).fixedSize(horizontal: false, vertical: true) }
                Button(guardando ? "Guardando…" : "Guardar no cofre") { guardar() }
                    .buttonStyle(BotaoPixel(cor: Tema.laranja, letra: Tema.sobreCor)).disabled(!pronto)
            }
            .padding(24).frame(maxWidth: 560).caixaPixel(Tema.painel, borda: Tema.laranja, degrau: 6)
            .font(Tema.corpo()).foregroundStyle(Tema.texto).padding(40)
        }
        .onAppear { descricao = existente?.descricao ?? ""; foco = existente == nil ? .nome : .senha }
    }

    private var aviso: String? {
        if let erro { return erro }
        if existente != nil || nome.isEmpty || guardando { return nil }
        if !NomeAcesso.valido(final) { return "Escolha outro nome: este é curto demais." }
        return repetido ? "Já existe um acesso com esse nome. Para mudar a senha, use Trocar na lista." : nil
    }

    private func fechar() { m.formularioAcesso = nil }

    private func guardar(substituir: Bool = false) {
        guard pronto else { return }
        let a = Acesso(nome: final, descricao: descricao, projeto: existente?.projeto, origem: existente?.origem)
        guardando = true; erro = nil
        Task {
            erro = await m.guardarAcesso(a, valor: senha, substituir: substituir || existente != nil)
            guardando = false
            if erro == ModeloPainel.jaNoCofre {
                m.pergunta = Pergunta(titulo: "Substituir a senha?", texto: "\(ModeloPainel.jaNoCofre) A antiga não poderá ser recuperada.", fantasia: .policial, acao: "Substituir", perigo: true) { guardar(substituir: true) }
            }
            if erro == nil { senha = ""; m.acessoSalvo = a.nome; fechar() }
        }
    }
}
