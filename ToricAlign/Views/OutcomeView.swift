import SwiftUI

/// Passo 5 — Resultado pós-operatório. Na lâmpada de fenda, depois da
/// cirurgia (pupila dilatada, marcas da LIO visíveis): o eixo em que a LIO
/// ficou, a marca manual se houve, e o cilindro residual da refração. É o
/// registro de validação do caso: o app compara com o eixo alvo do
/// planejamento, e o CSV da tela inicial junta todos os casos.
struct OutcomeView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss

    let caseID: UUID

    @State private var finalAxis: Double = 90
    @State private var hasManual = false
    @State private var manualAxis: Double = 90
    @State private var hasResidual = false
    @State private var residualCylinder: Double = 0.5
    @State private var measuredAt = Date()
    @State private var notes = ""
    @State private var loaded = false
    @FocusState private var notesFocused: Bool

    private var surgicalCase: SurgicalCase? {
        store.cases.first { $0.id == caseID }
    }

    var body: some View {
        Group {
            if let surgicalCase {
                HStack(spacing: 0) {
                    outcomeForm(for: surgicalCase)
                        .frame(width: 400)

                    Divider()

                    deviationPanel(targetAxisDeg: surgicalCase.targetAxisDeg)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                }
            } else {
                Text("Caso não encontrado")
            }
        }
        .navigationTitle("Resultado pós-operatório")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Em paisagem o teclado cobre metade da tela; sem este botão não
            // há saída óbvia (mesma regra do formulário do caso).
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Concluído") { notesFocused = false }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") { save() }
            }
        }
        .onAppear { loadExisting() }
    }

    // MARK: formulário

    private func outcomeForm(for surgicalCase: SurgicalCase) -> some View {
        Form {
            Section("Eixo final da LIO (pós-op)") {
                axisControl(value: $finalAxis)
            }

            Section("Marca manual (caneta / anel de Mendez)") {
                Toggle("Também marcou pelo método habitual", isOn: $hasManual)
                if hasManual {
                    axisControl(value: $manualAxis)
                }
            }

            Section("Refração pós-operatória") {
                Toggle("Cilindro residual medido", isOn: $hasResidual)
                if hasResidual {
                    Stepper(value: $residualCylinder, in: 0...6, step: 0.25) {
                        Text("Cilindro residual: \(diopters(residualCylinder))")
                            .monospacedDigit()
                    }
                }
            }

            Section("Medida") {
                DatePicker("Data", selection: $measuredAt, displayedComponents: .date)
                TextField("Observações", text: $notes, axis: .vertical)
                    .lineLimit(2...4)
                    .focused($notesFocused)
            }

            if surgicalCase.outcome != nil {
                Section {
                    Button("Remover resultado", role: .destructive) { removeOutcome() }
                }
            }

            Section {
                EmptyView()
            } footer: {
                Text("Meça na lâmpada de fenda com a pupila dilatada, pelas marcas da LIO. O desvio é a menor rotação entre o eixo alvo do planejamento e o eixo final (meridianos de 0–180°). Os casos com resultado entram no CSV de validação da tela inicial.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Slider de 0,5° mais botões finos: no slider de 400 pt cada passo tem
    /// menos de 1 pt de curso, então é o botão que dá a precisão da medida.
    private func axisControl(value: Binding<Double>) -> some View {
        VStack(spacing: 6) {
            HStack {
                Slider(value: value, in: 0...180, step: 0.5)
                Text(String(format: "%.1f°", value.wrappedValue))
                    .font(.title3.bold().monospacedDigit())
                    .frame(width: 72, alignment: .trailing)
            }
            HStack(spacing: 8) {
                fineButton("-1", -1, value: value)
                fineButton("-0,5", -0.5, value: value)
                fineButton("+0,5", 0.5, value: value)
                fineButton("+1", 1, value: value)
            }
        }
    }

    private func fineButton(_ label: String, _ delta: Double, value: Binding<Double>) -> some View {
        Button(label) {
            value.wrappedValue = AxisMath.normalizedAxisDeg(value.wrappedValue + delta)
        }
        .buttonStyle(.bordered)
        .font(.caption.monospacedDigit())
    }

    // MARK: painel do desvio

    private func deviationPanel(targetAxisDeg: Double?) -> some View {
        VStack(spacing: 18) {
            if let target = targetAxisDeg {
                let deviation = AxisMath.signedDifferenceDeg(from: target, to: finalAxis)
                let onGoal = abs(deviation) <= Validation.goalDeviationDeg

                Text(String(format: "Eixo alvo %.1f°  ·  LIO %.1f°", target, finalAxis))
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(.secondary)

                VStack(spacing: 4) {
                    Text("Desvio app → LIO")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%+.1f°", deviation))
                        .font(.system(size: 64, weight: .bold).monospacedDigit())
                        .foregroundStyle(onGoal ? .green : .orange)
                    Text(String(format: "meta ≤ %.0f° · perda estimada do efeito tórico ≈ %.0f %%",
                                Validation.goalDeviationDeg,
                                AxisMath.estimatedToricLossPercent(forDeviationDeg: deviation)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if hasManual {
                    let manualDeviation = AxisMath.signedDifferenceDeg(from: target, to: manualAxis)
                    Text(String(format: "Marca manual %.1f° → desvio %+.1f°", manualAxis, manualDeviation))
                        .font(.title3.monospacedDigit())
                }

                if hasResidual {
                    Text("Cilindro residual \(diopters(residualCylinder))")
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(residualCylinder <= Validation.goalResidualCylinderD ? .green : .orange)
                }
            } else {
                ContentUnavailableView("Sem eixo alvo",
                                       systemImage: "doc.richtext",
                                       description: Text("Defina o eixo alvo no Planejamento para calcular o desvio."))
            }
        }
        .padding(24)
    }

    // MARK: estado

    private func diopters(_ value: Double) -> String {
        String(format: "%.2f D", value).replacingOccurrences(of: ".", with: ",")
    }

    private func loadExisting() {
        guard !loaded, let surgicalCase else { return }
        if let outcome = surgicalCase.outcome {
            finalAxis = outcome.finalAxisDeg
            if let manual = outcome.manualAxisDeg {
                hasManual = true
                manualAxis = manual
            }
            if let residual = outcome.residualCylinderD {
                hasResidual = true
                residualCylinder = residual
            }
            measuredAt = outcome.measuredAt
            notes = outcome.notes
        } else if let target = surgicalCase.targetAxisDeg {
            // Começa no alvo: a medida pós-op costuma ficar a poucos graus dele.
            finalAxis = target
            manualAxis = target
        }
        loaded = true
    }

    private func save() {
        guard var surgicalCase else { return }
        surgicalCase.outcome = OutcomeData(
            finalAxisDeg: finalAxis,
            manualAxisDeg: hasManual ? manualAxis : nil,
            residualCylinderD: hasResidual ? residualCylinder : nil,
            measuredAt: measuredAt,
            notes: notes)
        store.upsert(surgicalCase)
        dismiss()
    }

    private func removeOutcome() {
        guard var surgicalCase else { return }
        surgicalCase.outcome = nil
        store.upsert(surgicalCase)
        dismiss()
    }
}
