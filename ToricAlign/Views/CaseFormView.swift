import SwiftUI

/// Formulário mínimo do caso — preenchido na lâmpada de fenda, ANTES da
/// biometria: só nome e olho. Eixo alvo, incisão e LIO entram no passo de
/// Planejamento (com a biometria em mãos).
struct CaseFormView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss

    @State var surgicalCase: SurgicalCase
    var isNew: Bool

    var body: some View {
        Form {
            Section("Paciente") {
                TextField("Nome ou iniciais", text: $surgicalCase.patientName)
                Picker("Olho", selection: $surgicalCase.eye) {
                    ForEach(Eye.allCases) { eye in
                        Text(eye.rawValue).tag(eye)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                EmptyView()
            } footer: {
                Text("Eixo alvo, incisão e LIO são definidos depois, no passo Planejamento, quando a biometria estiver disponível.")
            }
        }
        .navigationTitle(isNew ? "Novo caso" : "Editar caso")
        .toolbar {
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
