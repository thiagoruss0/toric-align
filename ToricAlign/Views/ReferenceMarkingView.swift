import SwiftUI

/// Passo 2 — Marcação da referência sobre a foto nivelada: ajuste do círculo
/// do limbo, marcação de vasos conjuntivais/episclerais (a íris dilata na
/// cirurgia — prefira vasos perilímbicos!) e conferência do eixo alvo.
struct ReferenceMarkingView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss

    let caseID: UUID

    @State private var limbusCenterNorm = CGPoint(x: 0.5, y: 0.5)
    @State private var limbusRadiusFraction: Double = 0.2
    @State private var landmarks: [Landmark] = []
    @State private var addingLandmarks = true
    @State private var loaded = false
    @State private var dragStartCenter: CGPoint? = nil
    /// Zoom de visualização da imagem (pinça). Não altera a foto salva.
    @State private var imageZoom: CGFloat = 1
    @State private var zoomStart: CGFloat? = nil

    private var surgicalCase: SurgicalCase? {
        store.cases.first { $0.id == caseID }
    }

    var body: some View {
        Group {
            if let surgicalCase, let image = store.referenceImage(for: surgicalCase) {
                GeometryReader { geo in
                    let rect = fittedRect(imageSize: image.size, in: geo.size)
                    ZStack {
                        Color.black.ignoresSafeArea()
                        Image(uiImage: image)
                            .resizable()
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)

                        markingOverlay(rect: rect, targetAxis: surgicalCase.targetAxisDeg,
                                       incision: surgicalCase.incisionAxisDeg)

                        VStack {
                            Spacer()
                            controls(rect: rect)
                        }
                        .padding()
                    }
                    .contentShape(Rectangle())
                    .gesture(dragGesture(rect: rect))
                    .simultaneousGesture(tapGesture(rect: rect))
                    .simultaneousGesture(pinchGesture())
                }
            } else {
                ContentUnavailableView("Capture a foto de referência primeiro",
                                       systemImage: "camera")
            }
        }
        .navigationTitle("Marcar referência")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") { save() }
            }
        }
        .onAppear { loadExisting() }
    }

    // MARK: geometria

    private func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
            * imageZoom
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (container.width - size.width) / 2,
                      y: (container.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    private func displayPoint(_ norm: CGPoint, rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + norm.x * rect.width, y: rect.minY + norm.y * rect.height)
    }

    private func normPoint(_ display: CGPoint, rect: CGRect) -> CGPoint {
        CGPoint(x: (display.x - rect.minX) / rect.width,
                y: (display.y - rect.minY) / rect.height)
    }

    // MARK: overlay

    @ViewBuilder
    private func markingOverlay(rect: CGRect, targetAxis: Double?, incision: Double?) -> some View {
        let center = displayPoint(limbusCenterNorm, rect: rect)
        let radius = CGFloat(limbusRadiusFraction) * rect.width

        Circle()
            .stroke(.green.opacity(0.9), lineWidth: 2)
            .frame(width: radius * 2, height: radius * 2)
            .position(center)
            .allowsHitTesting(false)

        ProtractorView(radius: radius)
            .frame(width: radius * 3.2, height: radius * 3.2)
            .position(center)

        AxisLinesView(radius: radius, targetAxisDeg: targetAxis,
                      incisionAxisDeg: incision, rhexisFraction: nil)
            .frame(width: radius * 3.2, height: radius * 3.2)
            .position(center)

        ForEach(Array(landmarks.enumerated()), id: \.element.id) { idx, mark in
            let p = displayPoint(CGPoint(x: mark.x, y: mark.y), rect: rect)
            ZStack {
                Circle().stroke(.yellow, lineWidth: 2).frame(width: 18, height: 18)
                Text("\(idx + 1)").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.yellow)
                    .offset(y: -16)
            }
            .position(p)
            .allowsHitTesting(false)
        }
    }

    // MARK: gestos

    private func dragGesture(rect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if dragStartCenter == nil { dragStartCenter = limbusCenterNorm }
                guard let start = dragStartCenter, rect.width > 0 else { return }
                limbusCenterNorm = CGPoint(
                    x: min(1, max(0, start.x + value.translation.width / rect.width)),
                    y: min(1, max(0, start.y + value.translation.height / rect.height))
                )
            }
            .onEnded { _ in dragStartCenter = nil }
    }

    private func pinchGesture() -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if zoomStart == nil { zoomStart = imageZoom }
                guard let start = zoomStart else { return }
                imageZoom = min(5, max(1, start * value.magnification))
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func tapGesture(rect: CGRect) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                guard addingLandmarks else { return }
                let norm = normPoint(value.location, rect: rect)
                guard (0...1).contains(norm.x), (0...1).contains(norm.y) else { return }
                // Toque perto de um marco existente remove-o.
                if let hit = landmarks.firstIndex(where: { mark in
                    let p = displayPoint(CGPoint(x: mark.x, y: mark.y), rect: rect)
                    return hypot(p.x - value.location.x, p.y - value.location.y) < 22
                }) {
                    landmarks.remove(at: hit)
                } else if landmarks.count < 6 {
                    landmarks.append(Landmark(x: norm.x, y: norm.y))
                }
            }
    }

    // MARK: controles

    private func controls(rect: CGRect) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "circle.dashed")
                Slider(value: $limbusRadiusFraction, in: 0.03...0.6)
                    .frame(width: 180)
            }
            .padding(8)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))

            Toggle(isOn: $addingLandmarks) {
                Label("Marcos (\(landmarks.count)/6)", systemImage: "mappin.circle")
                    .font(.caption.bold())
            }
            .toggleStyle(.button)

            Button(role: .destructive) {
                landmarks.removeAll()
            } label: {
                Image(systemName: "trash")
            }
            .disabled(landmarks.isEmpty)

            Spacer()

            Text("Arraste = centro · Slider = raio · Pinça = zoom · Toque = marco")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(8)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: dados

    private func loadExisting() {
        guard !loaded, let ref = surgicalCase?.reference else { return }
        limbusCenterNorm = CGPoint(x: ref.limbusCenterX, y: ref.limbusCenterY)
        limbusRadiusFraction = ref.limbusRadiusFraction
        landmarks = ref.landmarks
        loaded = true
    }

    private func save() {
        guard var surgicalCase, var ref = surgicalCase.reference else { return }
        ref.limbusCenterX = limbusCenterNorm.x
        ref.limbusCenterY = limbusCenterNorm.y
        ref.limbusRadiusFraction = limbusRadiusFraction
        ref.landmarks = landmarks
        surgicalCase.reference = ref
        store.upsert(surgicalCase)
        dismiss()
    }
}
