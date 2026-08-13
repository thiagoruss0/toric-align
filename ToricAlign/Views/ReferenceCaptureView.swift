import SwiftUI

/// Passo 1 — Foto de referência na lâmpada de fenda (paciente SENTADO, cabeça
/// alinhada no apoio). O iPhone está acoplado ao split beam em paisagem; a
/// gravidade define o horizonte verdadeiro, gravado junto com a foto para que
/// o meridiano 0–180° seja objetivo mesmo com o suporte levemente girado.
struct ReferenceCaptureView: View {
    @EnvironmentObject var store: CaseStore
    @StateObject private var camera = CameraService()
    @StateObject private var motion = MotionService()

    let caseID: UUID

    @AppStorage("horizonInverted") private var horizonInverted = false
    @State private var flip180 = false
    @State private var goToMarking = false
    @State private var didSetInitialZoom = false

    private var surgicalCase: SurgicalCase? {
        store.cases.first { $0.id == caseID }
    }

    /// Ângulo (graus, CCW) que a imagem precisa girar para nivelar o horizonte.
    /// O roll vem referenciado ao retrato; o offset converte para a paisagem
    /// atual (mesma orientação que o preview da câmera já segue).
    private var effectiveRollDeg: Double {
        let offset: Double = camera.rotationAngle == 180 ? 90 : -90
        let roll = MotionService.normalizeDeg(motion.gravityRollDeg + offset)
        return horizonInverted ? -roll : roll
    }

    /// Rotações acima disso indicam leitura ruim (iPhone fora de posição);
    /// a foto é salva sem nivelamento e o cirurgião é avisado.
    private let maxBakeDeg: Double = 30

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreviewView(camera: camera, flip180: flip180)

                // Guia de centralização + linha de horizonte verdadeira.
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let guideR = min(geo.size.width, geo.size.height) * 0.32
                Circle()
                    .stroke(.white.opacity(0.35), lineWidth: 1)
                    .frame(width: guideR * 2, height: guideR * 2)
                    .position(center)
                HorizonLine(rollDeg: effectiveRollDeg)
                    .allowsHitTesting(false)

                // Painéis de controle.
                VStack {
                    HStack {
                        infoPanel
                        Spacer()
                        if motion.uprightness < 0.5 {
                            Label("iPhone muito deitado — horizonte não confiável",
                                  systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.bold())
                                .padding(8)
                                .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    Spacer()
                    controls
                        .padding(.trailing, 96)   // reserva espaço para o disparador
                }
                .padding()

                // Disparador grande, ancorado na borda direita (padrão de app
                // de câmera em paisagem) — nunca sai da tela.
                HStack {
                    Spacer()
                    captureButton
                        .padding(.trailing, 28)
                }
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { backButton }
        .navigationDestination(isPresented: $goToMarking) {
            ReferenceMarkingView(caseID: caseID)
        }
        .onAppear {
            camera.requestAndStart()
            motion.start()
            if !didSetInitialZoom {
                camera.zoom = 1.5   // recorta o campo circular do MicroREC
                didSetInitialZoom = true
            }
        }
        .onDisappear {
            camera.stop()
            motion.stop()
        }
    }

    @Environment(\.dismiss) private var dismiss

    private var backButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
                .font(.title3.bold())
                .padding(10)
                .background(.black.opacity(0.5), in: Circle())
        }
        .padding(.leading, 8)
        .padding(.top, 8)
        .buttonStyle(.plain)
    }

    private var infoPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let surgicalCase {
                Text("\(surgicalCase.patientName.isEmpty ? "Caso" : surgicalCase.patientName) · \(surgicalCase.eye.rawValue)")
                    .font(.headline)
            }
            Text(String(format: "Horizonte: %+.1f°", effectiveRollDeg))
                .font(.caption.monospacedDigit())
            Text("Paciente sentado · fixação ao longe")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
    }

    /// Controles compactos (cabem na tela de 6,1" do iPhone 12 Pro); o
    /// disparador fica fora, ancorado na borda direita.
    private var controls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Image(systemName: "plus.magnifyingglass")
                Slider(value: $camera.zoom, in: 1...camera.maxZoom)
                    .frame(width: 90)
                Text(String(format: "%.1fx", camera.zoom))
                    .font(.caption2.monospacedDigit())
            }
            .padding(6)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))

            Button {
                camera.toggleLock()
            } label: {
                Label("AE/AF", systemImage: camera.isLocked ? "lock.fill" : "lock.open")
                    .font(.caption.bold())
                    .padding(8)
                    .background(camera.isLocked ? .yellow.opacity(0.8) : .black.opacity(0.55),
                                in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(camera.isLocked ? .black : .white)
            }
            .buttonStyle(.plain)

            Toggle(isOn: $flip180) {
                Text("180°").font(.caption.bold())
            }
            .toggleStyle(.button)

            Toggle(isOn: $horizonInverted) {
                Image(systemName: "arrow.left.arrow.right").font(.caption)
            }
            .toggleStyle(.button)
            .help("Inverter sinal do horizonte")

            Spacer()
        }
    }

    private var captureButton: some View {
        Button {
            capture()
        } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 4).frame(width: 68, height: 68)
                Circle().fill(.white).frame(width: 54, height: 54)
            }
        }
        .buttonStyle(.plain)
    }

    private func capture() {
        // Trava de segurança: só nivela dentro de ±30° — acima disso a leitura
        // está errada (ex.: aparelho fora de posição) e assar a rotação
        // destruiria a foto, como aconteceu na v0.2.0.
        let rawRoll = effectiveRollDeg
        let rollAtCapture = abs(rawRoll) <= maxBakeDeg ? rawRoll : 0
        let finish: (UIImage?) -> Void = { image in
            guard var surgicalCase, let image else { return }
            // "Assa" a correção de horizonte na imagem: a foto salva já está
            // com o horizonte verdadeiro na horizontal.
            var leveled = image.rotated(byDegreesCCW: rollAtCapture)
            if flip180 {
                leveled = leveled.rotated(byDegreesCCW: 180)
            }
            guard let fileName = store.saveReferenceImage(leveled, for: surgicalCase.id) else { return }
            surgicalCase.reference = ReferenceData(
                imageFileName: fileName,
                gravityRollDeg: rollAtCapture,
                limbusCenterX: 0.5,
                limbusCenterY: 0.5,
                limbusRadiusFraction: 0.2,
                landmarks: []
            )
            store.upsert(surgicalCase)
            goToMarking = true
        }

        if camera.isSimulator {
            finish(SyntheticEyeView.renderImage(size: CGSize(width: 1600, height: 1000)))
        } else {
            camera.capturePhoto { finish($0) }
        }
    }
}

/// Cruz que marca o horizonte VERDADEIRO (0–180°) e a vertical verdadeira
/// (90–270°) pela gravidade, sobre o preview.
private struct HorizonLine: View {
    var rollDeg: Double

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let reach = max(geo.size.width, geo.size.height)
            ZStack {
                Path { path in
                    path.move(to: AngleMath.point(center: center, radius: reach, meridianDeg: -rollDeg))
                    path.addLine(to: AngleMath.point(center: center, radius: reach, meridianDeg: -rollDeg + 180))
                }
                .stroke(.cyan.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [10, 6]))
                Path { path in
                    path.move(to: AngleMath.point(center: center, radius: reach, meridianDeg: -rollDeg + 90))
                    path.addLine(to: AngleMath.point(center: center, radius: reach, meridianDeg: -rollDeg + 270))
                }
                .stroke(.cyan.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [6, 8]))
            }
        }
    }
}

extension UIImage {
    /// Rotação anti-horária (em graus na tela), expandindo o canvas.
    func rotated(byDegreesCCW deg: Double) -> UIImage {
        guard abs(deg) > 0.01 else { return self }
        let radians = CGFloat(deg * .pi / 180)
        let newSize = CGRect(origin: .zero, size: size)
            .applying(CGAffineTransform(rotationAngle: radians))
            .integral.size
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { ctx in
            let c = ctx.cgContext
            c.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            c.rotate(by: -radians)
            draw(in: CGRect(x: -size.width / 2, y: -size.height / 2,
                            width: size.width, height: size.height))
        }
    }
}
