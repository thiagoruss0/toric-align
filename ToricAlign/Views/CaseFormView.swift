import SwiftUI

struct CaseFormView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss

    @State var surgicalCase: SurgicalCase
    var isNew: Bool

    @State private var hasIncision: Bool

    init(surgicalCase: SurgicalCase, isNew: Bool) {
        _surgicalCase = State(initialValue: surgicalCase)
        self.isNew = isNew
        _hasIncision = State(initialValue: surgicalCase.incisionAxisDeg != nil)
    }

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

            Section("Eixo alvo da LIO (biometria)") {
                HStack {
                    Slider(value: $surgicalCase.targetAxisDeg, in: 0...180, step: 0.5)
                    Text(String(format: "%.1f°", surgicalCase.targetAxisDeg))
                        .font(.title3.bold().monospacedDigit())
                        .frame(width: 76, alignment: .trailing)
                }
                TextField("LIO (ex.: T4 / 2,25 D)", text: $surgicalCase.lensNote)
            }

            Section("Incisão principal") {
                Toggle("Marcar incisão", isOn: $hasIncision)
                if hasIncision {
                    HStack {
                        Slider(value: Binding(
                            get: { surgicalCase.incisionAxisDeg ?? 120 },
                            set: { surgicalCase.incisionAxisDeg = $0 }
                        ), in: 0...359, step: 1)
                        Text(String(format: "%.0f°", surgicalCase.incisionAxisDeg ?? 120))
                            .font(.title3.bold().monospacedDigit())
                            .frame(width: 60, alignment: .trailing)
                    }
                }
            }

            Section("Observações") {
                TextField("Notas", text: $surgicalCase.notes, axis: .vertical)
                    .lineLimit(2...5)
            }
        }
        .navigationTitle(isNew ? "Novo caso" : "Editar caso")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") {
                    if !hasIncision { surgicalCase.incisionAxisDeg = nil }
                    store.upsert(surgicalCase)
                    dismiss()
                }
            }
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancelar") { dismiss() }
            }
        }
    }
}
