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
    /// Lembrado entre usos: a inversão vem da ótica em que o iPhone está
    /// montado, e ela não muda de um paciente para o outro. A captura e a
    /// cirurgia guardam cada uma a sua escolha, porque usam óticas diferentes.
    @AppStorage("captureFlip180") private var flip180 = false
    @State private var goToMarking = false
    @State private var didSetInitialZoom = false
    /// Olho aguardando confirmação (só quando já existe foto de referência).
    @State private var pendingEyeChange: Eye? = nil

    // Rastreio do limbo: o anel de graus segue o olho no vídeo e a foto chega
    // à marcação com o círculo já posicionado. Desligável: sem ele a tela
    // volta à guia fixa no centro.
    @StateObject private var tracker = LimbusTracker()
    @AppStorage("limbusTracking") private var trackingEnabled = true
    @State private var viewSize: CGSize = .zero
    @State private var isSaving = false
    /// A última foto saiu com o círculo do limbo posicionado pelo detector.
    @State private var limbusAutoPlaced = false
    /// Simulador: olho sintético fora do centro, para o rastreio ter o que seguir.
    @State private var simEyeShift: Double = 0.10

    /// Círculo do limbo quando o detector não acha o olho (ou está desligado):
    /// no centro da foto, com o tamanho que a marcação sempre usou de partida.
    private static let defaultLimbusCenter = 0.5
    private static let defaultLimbusRadiusFraction = 0.2
    /// Lado maior do quadro pedido à câmera para o rastreio (pixels).
    private static let trackingFrameMaxDimension: CGFloat = 480
    /// Idade máxima do quadro usado pelo rastreio (segundos). A câmera entrega
    /// um a cada ~33 ms; meio segundo sem quadro novo é câmera parada.
    private static let trackingFrameMaxAge: TimeInterval = 0.5

    private var surgicalCase: SurgicalCase? {
        store.cases.first { $0.id == caseID }
    }

    private var simEyeOffset: CGSize {
        camera.isSimulator ? CGSize(width: simEyeShift, height: simEyeShift * 0.4) : .zero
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

    /// Rotação que será aplicada à foto para nivelar o horizonte: a leitura do
    /// sensor dentro de ±30°, ou zero quando ela não é confiável. A escala de
    /// graus do preview usa o mesmo valor, para mostrar o que será salvo.
    private var levelingRollDeg: Double {
        let roll = effectiveRollDeg
        return abs(roll) <= maxBakeDeg ? roll : 0
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreviewView(camera: camera, flip180: flip180,
                                  simulatedEyeOffset: simEyeOffset)

                // Anel de graus: segue o limbo quando o rastreio travou; senão
                // fica no centro, como guia de enquadramento.
                limbusGuide(in: geo.size)
                // Cruz do horizonte verdadeiro, pelo centro da TELA. Quando o
                // olho está centrado, ela coincide com a cruz do anel.
                HorizonLine(rollDeg: effectiveRollDeg)
                    .allowsHitTesting(false)
            }
            .onAppear { viewSize = geo.size }
            .onChange(of: geo.size) { _, newSize in viewSize = newSize }
        }
        .ignoresSafeArea()
        // Liga e desliga com a tela e com o botão "Rastrear": o SwiftUI
        // cancela a tarefa quando a tela sai ou quando o valor muda.
        .task(id: trackingEnabled) {
            guard trackingEnabled else {
                tracker.reset()
                return
            }
            await tracker.run { await currentFrame() }
        }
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
            ReferenceMarkingView(caseID: caseID, limbusAutoPlaced: limbusAutoPlaced)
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

    // MARK: anel de graus e rastreio do limbo

    private struct Guide {
        var center: CGPoint
        var radius: CGFloat
        var color: Color
    }

    /// Onde desenhar o anel: no limbo rastreado (amarelo com o olho em
    /// movimento, verde com ele parado) ou, sem trava, a guia branca fixa.
    private func guide(in size: CGSize) -> Guide {
        let fixed = Guide(center: CGPoint(x: size.width / 2, y: size.height / 2),
                          radius: min(size.width, size.height) * 0.32,
                          color: .white)
        guard trackingEnabled, tracker.state.isLocked,
              let estimate = tracker.state.estimate else { return fixed }
        let geometry = PreviewGeometry(viewSize: size, frameAspect: CGFloat(estimate.aspect),
                                       flip180: flip180)
        return Guide(center: geometry.viewPoint(normalizedX: estimate.centerX,
                                                normalizedY: estimate.centerY),
                     radius: geometry.viewLength(frameWidthFraction: estimate.radiusFraction),
                     color: tracker.state.isSteady ? .green : .yellow)
    }

    private func limbusGuide(in size: CGSize) -> some View {
        let guide = guide(in: size)
        // O sinal negativo põe o 0° da escala sobre a linha do horizonte, que
        // é desenhada em −roll: é o mesmo 0–180° da foto depois de nivelada.
        return ProtractorView(radius: guide.radius, lineColor: guide.color,
                              labelStepDeg: 10, zeroOffsetDeg: -levelingRollDeg)
            .frame(width: guide.radius * 3.2, height: guide.radius * 3.2)
            .position(guide.center)
            .animation(.linear(duration: 0.1), value: guide.center)
            .animation(.linear(duration: 0.1), value: guide.radius)
    }

    private var trackingStatus: (text: String, icon: String, color: Color) {
        guard tracker.state.isLocked else {
            return ("Procurando o olho…", "magnifyingglass", .secondary)
        }
        return tracker.state.isSteady
            ? ("Olho rastreado · parado", "scope", .green)
            : ("Olho rastreado · em movimento", "scope", .yellow)
    }

    /// Quadro mais recente, reduzido, para o rastreio. No simulador é o olho
    /// sintético desenhado como está na tela (mesmo zoom e deslocamento).
    private func currentFrame() async -> GrayImage? {
        let width = LimbusDetector.trackingWidth
        if camera.isSimulator {
            guard viewSize.width > 0, viewSize.height > 0 else { return nil }
            let half = CGSize(width: viewSize.width / 2, height: viewSize.height / 2)
            return SyntheticEyeView.renderImage(size: half, zoom: camera.zoom,
                                                eyeOffset: simEyeOffset)?
                .cgImage.flatMap { GrayImage(cgImage: $0, maxWidth: width) }
        }
        let camera = camera
        let maxDimension = Self.trackingFrameMaxDimension
        let maxAge = Self.trackingFrameMaxAge
        return await Task.detached(priority: .userInitiated) {
            camera.latestFrameCGImage(maxDimension: maxDimension, maxAge: maxAge)
                .flatMap { GrayImage(cgImage: $0, maxWidth: width) }
        }.value
    }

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
            if trackingEnabled {
                Label(trackingStatus.text, systemImage: trackingStatus.icon)
                    .font(.caption2.bold())
                    .foregroundStyle(trackingStatus.color)
                    .accessibilityIdentifier("limbus-tracking-status")
            }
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
        HStack(spacing: 0) {
            // Tamanho ideal sempre. Sem isto o HStack reparte a largura em
            // fatias iguais entre os controles e espreme os textos (o "1.5x"
            // do zoom sumia), mesmo sobrando espaço na fileira.
            controlButtons
                .fixedSize()
            Spacer(minLength: 0)
        }
    }

    private var controlButtons: some View {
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

            Toggle(isOn: $trackingEnabled) {
                Label("Rastrear", systemImage: "scope").font(.caption.bold())
            }
            .toggleStyle(.button)
            .tint(.green)
            .accessibilityIdentifier("limbus-tracking-toggle")

            if camera.isSimulator {
                HStack(spacing: 4) {
                    Text("Olho").font(.caption2)
                    Slider(value: $simEyeShift, in: -0.15...0.15)
                        .frame(width: 70)
                }
                .padding(6)
                .background(.purple.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            }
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
        // Enquanto a foto anterior é processada, um segundo toque gravaria
        // outra referência por cima.
        .disabled(isSaving)
        .opacity(isSaving ? 0.5 : 1)
    }

    private func capture() {
        guard !isSaving else { return }
        // Trava de segurança: só nivela dentro de ±30° — acima disso a leitura
        // está errada (ex.: aparelho fora de posição) e assar a rotação
        // destruiria a foto, como aconteceu na v0.2.0.
        let rollAtCapture = levelingRollDeg
        let finish: (UIImage?) -> Void = { image in
            // O disparador só fica travado enquanto uma foto que JÁ chegou é
            // processada. Travar desde o toque deixaria o botão morto se a
            // câmera nunca devolvesse a foto (sessão interrompida no disparo).
            guard let image, !isSaving else { return }
            isSaving = true
            // "Assa" a correção de horizonte na imagem: a foto salva já está
            // com o horizonte verdadeiro na horizontal.
            var leveled = image.rotated(byDegreesCCW: rollAtCapture)
            if flip180 {
                leveled = leveled.rotated(byDegreesCCW: 180)
            }
            let photo = leveled
            let wantsLimbus = trackingEnabled
            Task {
                // O limbo é procurado na PRÓPRIA foto salva, já nivelada, e
                // não trazido do vídeo: assim a posição não depende de o
                // quadro de vídeo e a foto cobrirem exatamente o mesmo campo.
                let limbus: LimbusDetector.Estimate? = wantsLimbus
                    ? await Task.detached(priority: .userInitiated) {
                        photo.cgImage.flatMap { LimbusDetector.detect(inPhoto: $0) }
                    }.value
                    : nil
                saveReference(photo, rollDeg: rollAtCapture, limbus: limbus)
                isSaving = false
            }
        }

        if camera.isSimulator {
            finish(SyntheticEyeView.renderImage(size: CGSize(width: 1600, height: 1000),
                                                zoom: camera.zoom, eyeOffset: simEyeOffset))
        } else {
            camera.capturePhoto { finish($0) }
        }
    }

    /// Grava a foto e a referência do caso. Com o limbo detectado, o círculo
    /// já nasce sobre ele; sem, nasce no centro com o tamanho padrão, como
    /// sempre foi. Nos dois casos o cirurgião confere na tela de marcação.
    private func saveReference(_ photo: UIImage, rollDeg: Double,
                               limbus: LimbusDetector.Estimate?) {
        guard var surgicalCase,
              let fileName = store.saveReferenceImage(photo, for: surgicalCase.id) else { return }
        surgicalCase.reference = ReferenceData(
            imageFileName: fileName,
            gravityRollDeg: rollDeg,
            limbusCenterX: limbus?.centerX ?? Self.defaultLimbusCenter,
            limbusCenterY: limbus?.centerY ?? Self.defaultLimbusCenter,
            limbusRadiusFraction: limbus?.radiusFraction ?? Self.defaultLimbusRadiusFraction,
            landmarks: []
        )
        store.upsert(surgicalCase)
        limbusAutoPlaced = limbus != nil
        goToMarking = true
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
