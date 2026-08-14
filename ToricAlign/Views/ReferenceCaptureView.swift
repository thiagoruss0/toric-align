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
    /// Olho aguardando confirmação (só quando já existe foto de referência).
    @State private var pendingEyeChange: Eye? = nil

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
            }
        }
        .ignoresSafeArea()
        // Os controles ficam FORA do container que ignora a área segura, na
        // mesma camada do botão voltar: assim herdam o mesmo inset e nenhum
        // painel escorrega para baixo do recorte da tela em paisagem.
        .overlay { controlsLayer }
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { backButton }
        // Feedback perceptível: trocar o olho não pode passar despercebido.
        .sensoryFeedback(.selection, trigger: surgicalCase?.eye)
        // Alerta, não confirmationDialog: em paisagem o iOS apresenta o
        // confirmationDialog como popover e DESCARTA o botão de cancelar,
        // deixando só o caminho destrutivo. O alert preserva os dois.
        .alert(
            "Trocar o olho para \(pendingEyeChange?.rawValue ?? "")?",
            isPresented: Binding(
                get: { pendingEyeChange != nil },
                set: { if !$0 { pendingEyeChange = nil } }
            )
        ) {
            Button("Cancelar", role: .cancel) { pendingEyeChange = nil }
            Button("Trocar para \(pendingEyeChange?.rawValue ?? "")", role: .destructive) {
                if let eye = pendingEyeChange, let surgicalCase {
                    applyEyeChange(eye, on: surgicalCase)
                }
                pendingEyeChange = nil
            }
        } message: {
            Text("Este caso já tem foto de referência, capturada do olho atual. Troque apenas se o caso foi criado com o olho errado.")
        }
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

    /// Camada de controles. A primeira linha é do seletor de olho (à direita,
    /// canto oposto ao botão voltar); o painel do caso só começa na segunda
    /// linha — a separação é de linhas do VStack, não de deslocamento fixo.
    private var controlsLayer: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Spacer()
                    if let surgicalCase {
                        eyePanel(for: surgicalCase)
                    }
                }
                HStack(alignment: .top) {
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
        VStack(alignment: .leading, spacing: 6) {
            if let surgicalCase {
                Text(surgicalCase.patientName.isEmpty ? "Caso" : surgicalCase.patientName)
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

    /// Olho do caso, confirmável e corrigível no momento da captura — último
    /// ponto antes de a referência ser gravada. Alvos de 44 pt (mínimo de
    /// toque da Apple) e cores iguais às da lista de casos.
    private func eyePanel(for surgicalCase: SurgicalCase) -> some View {
        HStack(spacing: 6) {
            Text("OLHO")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            ForEach(Eye.allCases) { eye in
                let selected = surgicalCase.eye == eye
                Button {
                    requestEyeChange(eye, on: surgicalCase)
                } label: {
                    Text(eye.rawValue)
                        .font(.headline.bold())
                        .frame(minWidth: 52, minHeight: 44)
                        .background(selected ? eyeColor(eye) : Color.white.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(selected ? .black : .white)
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                // Publica o estado: o VoiceOver anuncia qual olho está armado
                // e um teste de interface consegue provar exibido == modelo.
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("eye-\(eye.rawValue)")
            }
        }
        .padding(8)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
    }

    private func eyeColor(_ eye: Eye) -> Color {
        eye == .od ? .blue : .purple
    }

    /// Sem foto ainda, a troca é imediata (correção corriqueira). Com foto
    /// gravada, a referência pertence ao olho atual: exige confirmação.
    private func requestEyeChange(_ eye: Eye, on surgicalCase: SurgicalCase) {
        guard surgicalCase.eye != eye else { return }
        if surgicalCase.reference != nil {
            pendingEyeChange = eye
        } else {
            applyEyeChange(eye, on: surgicalCase)
        }
    }

    private func applyEyeChange(_ eye: Eye, on surgicalCase: SurgicalCase) {
        var updated = surgicalCase
        updated.eye = eye
        store.upsert(updated)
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
