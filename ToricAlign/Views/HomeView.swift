import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: CaseStore
    @State private var showingNewCase = false
    @State private var showDemoFree = false
    @State private var demoCase: SurgicalCase? = nil
    @State private var importMessage: String? = nil
    @State private var showingImporter = false
    @State private var demoHandled = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        SurgeryView(surgicalCase: nil)
                    } label: {
                        Label("Modo livre (transferidor digital)", systemImage: "dial.high")
                            .font(.headline)
                    }
                } footer: {
                    Text("Transferidor + eixo sem foto de referência, como um anel de Mendez digital.")
                }

                Section("Casos") {
                    if store.cases.isEmpty {
                        Text("Nenhum caso ainda. Toque em + para criar.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.cases) { surgicalCase in
                        NavigationLink {
                            CaseDetailView(caseID: surgicalCase.id)
                        } label: {
                            CaseRow(surgicalCase: surgicalCase)
                        }
                    }
                    .onDelete { indexSet in
                        for idx in indexSet {
                            store.delete(store.cases[idx])
                        }
                    }
                }

                let summary = Validation.summary(of: store.cases)
                if summary.casesWithOutcome > 0 {
                    Section {
                        ValidationSummaryRow(summary: summary)
                        ShareLink(item: ValidationCSVFile(cases: store.cases),
                                  preview: SharePreview("Validação ToricAlign (CSV)")) {
                            Label("Exportar CSV da validação", systemImage: "tablecells")
                        }
                    } header: {
                        Text("Validação clínica")
                    } footer: {
                        Text("Uma linha por caso com resultado pós-operatório: eixos, desvios e cilindro residual. Abre direto no Excel ou Numbers em português (ponto e vírgula, vírgula decimal). Leva o nome do paciente como foi digitado no caso.")
                    }
                }

                Section {
                    EmptyView()
                } footer: {
                    Text("ToricAlign é uma ferramenta de auxílio à marcação do eixo de LIO tórica em uso investigacional. Não substitui o julgamento clínico nem a biometria. Cada 1° de desalinhamento ≈ 3,3% de perda do efeito tórico.")
                        .font(.footnote)
                }
            }
            .navigationTitle("ToricAlign")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingNewCase = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Importar", systemImage: "icloud.and.arrow.down")
                    }
                }
            }
            .fileImporter(isPresented: $showingImporter,
                          allowedContentTypes: [.toricase, .json]) { result in
                if case .success(let url) = result {
                    handleIncomingFile(url)
                }
            }
            .sheet(isPresented: $showingNewCase) {
                NavigationStack {
                    CaseFormView(surgicalCase: SurgicalCase.empty(), isNew: true)
                }
            }
            .navigationDestination(isPresented: $showDemoFree) {
                SurgeryView(surgicalCase: nil)
            }
            .navigationDestination(item: $demoCase) { surgicalCase in
                SurgeryView(surgicalCase: surgicalCase)
            }
            .onAppear { handleDemoArguments() }
            .onOpenURL { url in handleIncomingFile(url) }
            .alert("Transferência de caso", isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importMessage ?? "")
            }
        }
    }

    /// Recebe um `.toricase` enviado por AirDrop de outro iPhone.
    private func handleIncomingFile(_ url: URL) {
        guard url.pathExtension.lowercased() == "toricase" else { return }
        // A cópia que o iOS deixa em Documents/Inbox sai depois de lida; o
        // arquivo original do seletor Importar fica onde está.
        defer { CaseTransfer.discardInboxCopy(at: url) }
        do {
            let package = try CaseTransfer.importPackage(from: url)
            if let imported = store.importPackage(package) {
                importMessage = "Caso \"\(imported.patientName)\" (\(imported.eye.rawValue)) importado com a referência."
            } else {
                importMessage = "Não foi possível importar o caso. Exporte o arquivo .toricase de novo no iPhone de origem."
            }
        } catch {
            importMessage = "Arquivo .toricase inválido ou incompleto. Exporte o caso de novo no iPhone de origem e tente importar outra vez."
        }
    }

    /// Argumentos de launch para demonstração/screenshots automatizados:
    /// `-demo-surgery` abre o modo livre; `-demo-case` cria um caso com
    /// referência sintética já marcada e abre a tela de cirurgia; com
    /// `-demo-outcome` junto, o caso já vem com resultado pós-operatório e o
    /// app fica na tela inicial, mostrando o resumo da validação.
    private func handleDemoArguments() {
        // onAppear dispara de novo a cada volta à tela inicial; sem a guarda,
        // cada volta criaria outro caso Demo e reabriria a cirurgia.
        guard !demoHandled else { return }
        demoHandled = true
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo-surgery") {
            showDemoFree = true
        }
        if args.contains("-demo-case") {
            var demo = SurgicalCase(patientName: "Demo", eye: .od, targetAxisDeg: 105,
                                    incisionAxisDeg: 120, lensNote: "T4 / 2,25 D",
                                    notes: "Caso de demonstração", reference: nil)
            if let image = SyntheticEyeView.renderImage(size: CGSize(width: 1600, height: 1000)),
               let fileName = store.saveReferenceImage(image, for: demo.id) {
                // Geometria conhecida do olho sintético: limbo central, raio
                // 0,32×altura → fração 0,2 da largura; vasos em 15°, 170° e 298°.
                demo.reference = ReferenceData(
                    imageFileName: fileName,
                    gravityRollDeg: 0,
                    limbusCenterX: 0.5,
                    limbusCenterY: 0.5,
                    limbusRadiusFraction: 0.2,
                    landmarks: [
                        Landmark(x: 0.732, y: 0.400),
                        Landmark(x: 0.264, y: 0.433),
                        Landmark(x: 0.613, y: 0.839),
                    ]
                )
            }
            if args.contains("-demo-outcome") {
                // Resultado de demonstração: desvio +2,5° (na meta), marca
                // manual a −4°, cilindro residual 0,50 D.
                demo.outcome = OutcomeData(finalAxisDeg: 107.5, manualAxisDeg: 101,
                                           residualCylinderD: 0.5, measuredAt: Date(),
                                           notes: "Pós-op de demonstração")
            }
            store.upsert(demo)
            if !args.contains("-demo-outcome") {
                demoCase = demo
            }
        }
    }
}

/// Resumo da validação clínica: quantos casos têm resultado, desvio médio ±
/// DP e as frações dentro das metas (≤ 3°; cilindro residual ≤ 0,50 D).
private struct ValidationSummaryRow: View {
    let summary: Validation.Summary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(summary.casesWithOutcome) caso(s) com resultado pós-operatório")
                .font(.headline)
            if let mean = summary.meanAbsDeviationDeg, let share = summary.withinThreeDegreesShare {
                Text(deviationLine(mean: mean, sd: summary.sdAbsDeviationDeg, share: share))
            }
            if let share = summary.residualWithinHalfDiopterShare {
                let percent = String(format: "%.0f", share * 100)
                Text("Cilindro residual ≤ 0,50 D em \(percent) % (n = \(summary.residualCount))")
            }
            if summary.intraopCount > 0 {
                Text("Cirurgia gravada em \(summary.intraopCount) · Auto aceito em \(summary.autoUsedCount)")
            }
        }
        .font(.subheadline.monospacedDigit())
    }

    private func deviationLine(mean: Double, sd: Double?, share: Double) -> String {
        let meanText = String(format: "%.1f°", mean)
        let spread = sd.map { String(format: " ± %.1f°", $0) } ?? ""
        let percent = String(format: "%.0f", share * 100)
        return "Desvio app → LIO: média \(meanText)\(spread) · ≤ 3° em \(percent) % (n = \(summary.deviationCount))"
    }
}

private struct CaseRow: View {
    let surgicalCase: SurgicalCase

    var body: some View {
        HStack(spacing: 12) {
            Text(surgicalCase.eye.rawValue)
                .font(.caption.bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(surgicalCase.eye == .od ? Color.blue.opacity(0.3) : Color.purple.opacity(0.3))
                .clipShape(Capsule())
            VStack(alignment: .leading, spacing: 2) {
                Text(surgicalCase.patientName.isEmpty ? "Sem nome" : surgicalCase.patientName)
                    .font(.headline)
                HStack(spacing: 8) {
                    if let target = surgicalCase.targetAxisDeg {
                        Text(String(format: "Alvo %.1f°", target))
                    } else {
                        Text("Sem eixo alvo")
                    }
                    if surgicalCase.reference != nil {
                        Label("Referência OK", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("Sem referência", systemImage: "circle.dashed")
                            .foregroundStyle(.secondary)
                    }
                    if let deviation = surgicalCase.axisDeviationDeg {
                        Label(String(format: "Desvio %+.1f°", deviation), systemImage: "checkmark.seal.fill")
                            .foregroundStyle(abs(deviation) <= Validation.goalDeviationDeg ? .green : .orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}
