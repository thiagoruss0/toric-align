import SwiftUI

/// Formulário mínimo do caso — preenchido na lâmpada de fenda, ANTES da
/// biometria: só nome e olho. Eixo alvo, incisão e LIO entram no passo de
/// Planejamento (com a biometria em mãos).
struct CaseFormView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss

    @State var surgicalCase: SurgicalCase
    var isNew: Bool
    @FocusState private var nameFocused: Bool

    var body: some View {
        Form {
            // O olho vem ANTES do nome de propósito: em paisagem o teclado
            // cobre metade da tela. Assim o seletor é a primeira coisa visível
            // ao abrir a folha, antes de o teclado subir; com o teclado aberto
            // ele sobe para o topo e fica parcialmente sob a barra de navegação
            // translúcida, e o botão "Concluído" devolve o formulário inteiro.
            Section("Olho a operar") {
                Picker("Olho", selection: $surgicalCase.eye) {
                    ForEach(Eye.allCases) { eye in
                        Text(eye.rawValue).tag(eye)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Paciente") {
                TextField("Nome ou iniciais", text: $surgicalCase.patientName)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { nameFocused = false }
            }

            Section {
                EmptyView()
            } footer: {
                Text("Eixo alvo, incisão e LIO são definidos depois, no passo Planejamento, quando a biometria estiver disponível.")
            }
        }
        .navigationTitle(isNew ? "Novo caso" : "Editar caso")
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            // Sem este botão, em paisagem o teclado fica sem saída óbvia e
            // esconde o restante do formulário.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Concluído") { nameFocused = false }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") {
                    store.upsert(surgicalCase)
                    dismiss()
                }
                .disabled(surgicalCase.patientName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancelar") { dismiss() }
            }
        }
    }
}
