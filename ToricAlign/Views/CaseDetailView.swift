import SwiftUI

struct CaseDetailView: View {
    @EnvironmentObject var store: CaseStore
    let caseID: UUID
    @State private var exportURL: URL? = nil
    @State private var exportDocument: ToricaseDocument? = nil
    @State private var showingExporter = false
    @State private var exportResultMessage: String? = nil

    private var surgicalCase: SurgicalCase? {
        store.cases.first { $0.id == caseID }
    }

    private func prepareExport(_ surgicalCase: SurgicalCase) {
        exportURL = try? CaseTransfer.exportURL(
            for: surgicalCase,
            image: store.referenceImage(for: surgicalCase))
    }

    private func startCloudExport(_ surgicalCase: SurgicalCase) {
        guard let data = try? CaseTransfer.exportData(
            for: surgicalCase,
            image: store.referenceImage(for: surgicalCase)) else { return }
        exportDocument = ToricaseDocument(data: data)
        showingExporter = true
    }

    private func outcomeSubtitle(for surgicalCase: SurgicalCase) -> String {
        if let deviation = surgicalCase.axisDeviationDeg {
            return String(format: "Desvio app → LIO %+.1f° · entra no CSV de validação", deviation)
        }
        if surgicalCase.targetAxisDeg == nil {
            return "Defina o eixo alvo no Planejamento primeiro"
        }
        return "Eixo final da LIO, marca manual, cilindro residual"
    }

    private func surgerySubtitle(for surgicalCase: SurgicalCase) -> String {
        guard let intraop = surgicalCase.intraop else {
            return "Overlay no microscópio · paciente deitado"
        }
        let auto = intraop.autoUsed
            ? String(format: "Auto aceito (r=%.2f)", intraop.autoCorrelation ?? 0)
            : "sem Auto"
        return String(format: "Rotação gravada %+.1f° · %@", intraop.appliedRotationDeg, auto)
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
                        LabeledContent("Eixo alvo", value: "Definir no Planejamento")
                    }
                    if let incision = surgicalCase.incisionAxisDeg {
                        LabeledContent("Incisão", value: String(format: "%.0f°", incision))
                    }
                    if !surgicalCase.lensNote.isEmpty {
                        LabeledContent("LIO", value: surgicalCase.lensNote)
                    }
                    if let intraop = surgicalCase.intraop {
                        LabeledContent("Rotação na cirurgia",
                                       value: String(format: "%+.1f° · %@", intraop.appliedRotationDeg,
                                                     intraop.autoUsed ? "Auto" : "manual"))
                    }
                    if let deviation = surgicalCase.axisDeviationDeg {
                        LabeledContent("Desvio app → LIO", value: String(format: "%+.1f°", deviation))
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
                                  subtitle: "Limbo e vasos perilímbicos",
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
                                  subtitle: surgerySubtitle(for: surgicalCase),
                                  done: surgicalCase.intraop != nil,
                                  systemImage: "scope")
                    }

                    NavigationLink {
                        OutcomeView(caseID: surgicalCase.id)
                    } label: {
                        StepLabel(number: 5, title: "Resultado pós-operatório",
                                  subtitle: outcomeSubtitle(for: surgicalCase),
                                  done: surgicalCase.outcome != nil,
                                  systemImage: "checkmark.seal")
                    }
                    .disabled(surgicalCase.targetAxisDeg == nil)
                }

                Section("Transferência entre iPhones") {
                    Button {
                        startCloudExport(surgicalCase)
                    } label: {
                        Label("Salvar no iCloud Drive", systemImage: "icloud.and.arrow.up")
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Enviar (AirDrop, WhatsApp…)", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button {
                            prepareExport(surgicalCase)
                        } label: {
                            Label("Preparar envio direto", systemImage: "shippingbox")
                        }
                    }
                    Text("iCloud: salve numa pasta do iCloud Drive; no outro iPhone (mesmo Apple ID) use Importar na tela inicial ou toque no arquivo em Arquivos.")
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
            .fileExporter(isPresented: $showingExporter,
                          document: exportDocument,
                          contentType: .toricase,
                          defaultFilename: CaseTransfer.suggestedFileName(for: surgicalCase)) { result in
                switch result {
                case .success:
                    exportResultMessage = "Caso salvo. No outro iPhone: Importar (tela inicial) ou Arquivos > iCloud Drive."
                case .failure:
                    exportResultMessage = "Não foi possível salvar o arquivo. Escolha uma pasta do iCloud Drive e tente de novo."
                }
            }
            .alert("iCloud Drive", isPresented: Binding(
                get: { exportResultMessage != nil },
                set: { if !$0 { exportResultMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportResultMessage ?? "")
            }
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
