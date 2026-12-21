import SwiftUI

/// Passo 3 — Planejamento e relatório. Com a BIOMETRIA em mãos, o cirurgião
/// define eixo alvo, incisão e LIO sobre a referência já marcada, e gera o
/// relatório pré-operatório (imagem compartilhável com a foto anotada).
struct PlanningView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss

    let caseID: UUID

    @State private var hasTarget = false
    @State private var targetAxis: Double = 90
    @State private var hasIncision = false
    @State private var incisionAxis: Double = 120
    /// Largura do bisturi para desenhar a incisão em escala. Preferência deste
    /// iPhone (vale para todos os casos), a mesma que a cirurgia usa.
    @AppStorage(IncisionGeometry.widthPreferenceKey)
    private var incisionWidthMM = IncisionGeometry.defaultWidthMM
    @State private var lensNote = ""
    @State private var notes = ""
    @State private var loaded = false
    @State private var reportImage: Image? = nil

    private var surgicalCase: SurgicalCase? {
        store.cases.first { $0.id == caseID }
    }

    var body: some View {
        Group {
            if let surgicalCase {
                HStack(spacing: 0) {
                    planningForm
                        .frame(width: 400)

                    Divider()

                    VStack(spacing: 8) {
                        if let image = store.referenceImage(for: surgicalCase),
                           let ref = surgicalCase.reference {
                            AnnotatedReferenceView(
                                image: image, reference: ref,
                                targetAxisDeg: hasTarget ? targetAxis : nil,
                                incisionAxisDeg: hasIncision ? incisionAxis : nil,
                                incisionWidthMM: incisionWidthMM)
                        } else {
                            ContentUnavailableView("Capture e marque a referência primeiro",
                                                   systemImage: "camera")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                }
            } else {
                Text("Caso não encontrado")
            }
        }
        .navigationTitle("Planejamento e relatório")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") { save() }
            }
            if let reportImage {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: reportImage,
                              preview: SharePreview("Relatório ToricAlign", image: reportImage)) {
                        Label("Compartilhar", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .onAppear { loadExisting() }
    }

    private var planningForm: some View {
        Form {
            Section("Biometria — eixo alvo da LIO") {
                Toggle("Definir eixo alvo", isOn: $hasTarget)
                if hasTarget {
                    HStack {
                        Slider(value: $targetAxis, in: 0...180, step: 0.5)
                        Text(String(format: "%.1f°", targetAxis))
                            .font(.title3.bold().monospacedDigit())
                            .frame(width: 72, alignment: .trailing)
                    }
                }
                TextField("LIO (ex.: T4 / 2,25 D)", text: $lensNote)
            }

            Section("Incisão principal") {
                Toggle("Marcar incisão", isOn: $hasIncision)
                if hasIncision {
                    HStack {
                        Slider(value: $incisionAxis, in: 0...359, step: 1)
                        Text(String(format: "%.0f°", incisionAxis))
                            .font(.title3.bold().monospacedDigit())
                            .frame(width: 60, alignment: .trailing)
                    }
                    LabeledContent("Largura do bisturi (mm)") {
                        IncisionWidthPicker(widthMM: $incisionWidthMM)
                            .frame(width: 130)
                    }
                    Text("Vale para todos os casos deste iPhone. " + IncisionGeometry.scaleNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Observações") {
                TextField("Notas", text: $notes, axis: .vertical)
                    .lineLimit(2...4)
            }

            Section {
                Button {
                    generateReport()
                } label: {
                    Label("Gerar relatório", systemImage: "doc.richtext")
                }
                .disabled(surgicalCase?.reference == nil || !hasTarget)
            } footer: {
                Text("O relatório junta paciente, olho, eixos e a foto de referência anotada numa imagem para compartilhar ou arquivar. Fica disponível depois que o eixo alvo estiver definido.")
            }
        }
    }

    private func loadExisting() {
        guard !loaded, let surgicalCase else { return }
        if let target = surgicalCase.targetAxisDeg {
            hasTarget = true
            targetAxis = target
        }
        if let incision = surgicalCase.incisionAxisDeg {
            hasIncision = true
            incisionAxis = incision
        }
        lensNote = surgicalCase.lensNote
        notes = surgicalCase.notes
        loaded = true
    }

    private func save() {
        guard var surgicalCase else { return }
        surgicalCase.targetAxisDeg = hasTarget ? targetAxis : nil
        surgicalCase.incisionAxisDeg = hasIncision ? incisionAxis : nil
        surgicalCase.lensNote = lensNote
        surgicalCase.notes = notes
        store.upsert(surgicalCase)
        dismiss()
    }

    @MainActor
    private func generateReport() {
        guard let surgicalCase,
              let image = store.referenceImage(for: surgicalCase),
              let ref = surgicalCase.reference else { return }
        // Persiste antes de renderizar, para o relatório refletir o que está salvo.
        var updated = surgicalCase
        updated.targetAxisDeg = hasTarget ? targetAxis : nil
        updated.incisionAxisDeg = hasIncision ? incisionAxis : nil
        updated.lensNote = lensNote
        updated.notes = notes
        store.upsert(updated)

        let sheet = ReportSheetView(surgicalCase: updated, image: image, reference: ref,
                                    incisionWidthMM: incisionWidthMM)
            .frame(width: 1400, height: 1000)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let ui = renderer.uiImage {
            reportImage = Image(uiImage: ui)
        }
    }
}

/// Foto de referência com as marcações desenhadas (limbo, transferidor,
/// marcos, eixo alvo e incisão) — usada no preview do planejamento e no
/// relatório final.
struct AnnotatedReferenceView: View {
    let image: UIImage
    let reference: ReferenceData
    let targetAxisDeg: Double?
    let incisionAxisDeg: Double?
    /// Largura do bisturi (mm) para a incisão sair em escala; nil = só a marca.
    var incisionWidthMM: Double? = nil

    var body: some View {
        GeometryReader { geo in
            let rect = Self.fittedRect(imageSize: image.size, in: geo.size)
            let center = CGPoint(x: rect.minX + reference.limbusCenter.x * rect.width,
                                 y: rect.minY + reference.limbusCenter.y * rect.height)
            let radius = CGFloat(reference.limbusRadiusFraction) * rect.width

            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)

                Circle()
                    .stroke(.green.opacity(0.7), lineWidth: 1.5)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)

                ProtractorView(radius: radius)
                    .frame(width: radius * 3.2, height: radius * 3.2)
                    .position(center)

                AxisLinesView(radius: radius, targetAxisDeg: targetAxisDeg,
                              incisionAxisDeg: incisionAxisDeg,
                              incisionWidthMM: incisionWidthMM, rhexisFraction: nil)
                    .frame(width: radius * 3.2, height: radius * 3.2)
                    .position(center)

                ForEach(reference.landmarks) { mark in
                    Circle()
                        .stroke(.yellow, lineWidth: 2)
                        .frame(width: 14, height: 14)
                        .position(x: rect.minX + CGFloat(mark.x) * rect.width,
                                  y: rect.minY + CGFloat(mark.y) * rect.height)
                }
            }
        }
    }

    static func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              container.width > 0, container.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (container.width - size.width) / 2,
                      y: (container.height - size.height) / 2,
                      width: size.width, height: size.height)
    }
}

/// Folha do relatório pré-operatório renderizada como imagem.
struct ReportSheetView: View {
    let surgicalCase: SurgicalCase
    let image: UIImage
    let reference: ReferenceData
    /// Largura do bisturi (mm) escolhida no planejamento; nil = não informada.
    var incisionWidthMM: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ToricAlign — Relatório pré-operatório")
                        .font(.system(size: 34, weight: .bold))
                    Text(surgicalCase.createdAt.formatted(date: .long, time: .shortened))
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(surgicalCase.patientName) · \(surgicalCase.eye.rawValue)")
                        .font(.system(size: 28, weight: .semibold))
                    if let target = surgicalCase.targetAxisDeg {
                        Text(String(format: "Eixo alvo: %.1f°", target))
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.green)
                    }
                    if let incision = surgicalCase.incisionAxisDeg {
                        Text(IncisionGeometry.summary(axisDeg: incision, widthMM: incisionWidthMM))
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(AxisLinesView.incisionColor)
                    }
                    if !surgicalCase.lensNote.isEmpty {
                        Text("LIO: \(surgicalCase.lensNote)")
                            .font(.system(size: 20))
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            AnnotatedReferenceView(image: image, reference: reference,
                                   targetAxisDeg: surgicalCase.targetAxisDeg,
                                   incisionAxisDeg: surgicalCase.incisionAxisDeg,
                                   incisionWidthMM: incisionWidthMM)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)

            Text("Referência capturada com paciente sentado (horizonte por gravidade). Uso investigacional — não substitui julgamento clínico.")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
        }
        .background(Color(white: 0.08))
        .environment(\.colorScheme, .dark)
    }
}
