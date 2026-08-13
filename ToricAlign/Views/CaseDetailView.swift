import SwiftUI

struct CaseDetailView: View {
    @EnvironmentObject var store: CaseStore
    let caseID: UUID
    @State private var exportURL: URL? = nil

    private var surgicalCase: SurgicalCase? {
        store.cases.first { $0.id == caseID }
    }

    private func prepareExport(_ surgicalCase: SurgicalCase) {
        exportURL = try? CaseTransfer.exportURL(
            for: surgicalCase,
            image: store.referenceImage(for: surgicalCase))
    }

    var body: some View {
        if let surgicalCase {
            List {
                Section {
                    LabeledContent("Paciente", value: surgicalCase.patientName.isEmpty ? "—" : surgicalCase.patientName)
                    LabeledContent("Olho", value: surgicalCase.eye.rawValue)
                    if let target = surgicalCase.targetAxisDeg {
                        LabeledContent("Eixo alvo", value: String(format: "%.1f°", target))
                    } else {
                        LabeledContent("Eixo alvo", value: "definir no Planejamento")
                    }
                    if let incision = surgicalCase.incisionAxisDeg {
                        LabeledContent("Incisão", value: String(format: "%.0f°", incision))
                    }
                    if !surgicalCase.lensNote.isEmpty {
                        LabeledContent("LIO", value: surgicalCase.lensNote)
                    }
                    NavigationLink("Editar dados") {
                        CaseFormView(surgicalCase: surgicalCase, isNew: false)
                    }
                }

                Section("Fluxo") {
                    NavigationLink {
                        ReferenceCaptureView(caseID: surgicalCase.id)
                    } label: {
                        StepLabel(number: 1, title: "Foto de referência",
                                  subtitle: "Lâmpada de fenda · paciente sentado",
                                  done: surgicalCase.reference != nil,
                                  systemImage: "camera.fill")
                    }

                    NavigationLink {
                        ReferenceMarkingView(caseID: surgicalCase.id)
                    } label: {
                        StepLabel(number: 2, title: "Marcar referência",
                                  subtitle: "Limbo, vasos e eixo alvo",
                                  done: !(surgicalCase.reference?.landmarks.isEmpty ?? true),
                                  systemImage: "smallcircle.circle")
                    }
                    .disabled(surgicalCase.reference == nil)

                    NavigationLink {
                        PlanningView(caseID: surgicalCase.id)
                    } label: {
                        StepLabel(number: 3, title: "Planejamento e relatório",
                                  subtitle: "Biometria: eixo alvo, incisão, LIO",
                                  done: surgicalCase.targetAxisDeg != nil,
                                  systemImage: "doc.richtext")
                    }
                    .disabled(surgicalCase.reference == nil)

                    NavigationLink {
                        SurgeryView(surgicalCase: surgicalCase)
                    } label: {
                        StepLabel(number: 4, title: "Cirurgia",
                                  subtitle: "Overlay no microscópio · paciente deitado",
                                  done: false,
                                  systemImage: "scope")
                    }
                }

                Section("Transferência entre iPhones") {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Enviar por AirDrop", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button {
                            prepareExport(surgicalCase)
                        } label: {
                            Label("Preparar envio do caso", systemImage: "shippingbox")
                        }
                    }
                    Text("No outro iPhone, abra o arquivo .toricase recebido e escolha ToricAlign.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let image = store.referenceImage(for: surgicalCase) {
                    Section("Referência capturada") {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .navigationTitle(surgicalCase.patientName.isEmpty ? "Caso" : surgicalCase.patientName)
        } else {
            Text("Caso não encontrado")
        }
    }
}

private struct StepLabel: View {
    let number: Int
    let title: String
    let subtitle: String
    let done: Bool
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2)
                .foregroundStyle(done ? .green : .accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
