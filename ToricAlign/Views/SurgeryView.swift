import SwiftUI

/// Passo 4 — Cirurgia. iPhone no split beam do microscópio (câmera para
/// baixo), paciente DEITADO. A foto de referência (sentado, horizonte real)
/// aparece como "fantasma" sobre o vídeo ao vivo; o cirurgião gira/ajusta até
/// os vasos coincidirem — essa rotação absorve a ciclotorção (média ~4°,
/// até ±12°) e o giro da montagem. O transferidor e o eixo alvo acompanham o
/// registro. A trava de giroscópio mantém o overlay estável se o iPhone ou o
/// microscópio girarem (deriva lenta; o alinhamento visual é a verdade).
struct SurgeryView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = CameraService()
    @StateObject private var motion = MotionService()

    var surgicalCase: SurgicalCase?

    // Registro do overlay sobre o olho ao vivo.
    @State private var regCenter: CGPoint = .zero
    @State private var regRadius: CGFloat = 150
    /// Rotação anatômica aplicada (graus, anti-horário positivo na tela).
    @State private var regRotation: Double = 0
    @State private var centerInitialized = false

    // Fantasma da referência.
    @State private var ghostOpacity: Double = 0.45
    @State private var showGhost = true

    // Estabilização por giroscópio (rotação em torno do eixo da câmera).
    @State private var gyroLocked = false
    @State private var gyroExtra: Double = 0
    @AppStorage("gyroInverted") private var gyroInverted = false

    // Visual.
    /// Lembrado entre usos, separado do giro da captura (ótica diferente).
    @AppStorage("surgeryFlip180") private var flip180 = false
    @State private var showRhexis = false
    @State private var rhexisFraction: Double = 0.55
    @State private var showCross = true
    @State private var freeTargetAxis: Double = 90

    // Simulador: ciclotorção falsa aplicada ao olho sintético para treinar registro.
    @State private var simCyclotorsion: Double = 8

    // Registro automático (v2).
    @State private var viewSize: CGSize = .zero
    @State private var autoBusy = false
    @State private var autoMessage: String? = nil
    @State private var autoMessageIsWarning = false
    /// Último resultado do Auto que foi aceito (aplicado ao overlay). Vai
    /// para o caso em "Gravar" como covariável da validação.
    @State private var acceptedAuto: VesselRegistration.Result? = nil

    // Gestos (padrão base + delta).
    @State private var dragStart: CGPoint? = nil
    @State private var scaleStart: CGFloat? = nil
    @State private var rotationStart: Double? = nil

    private var referenceImage: UIImage? {
        guard let surgicalCase else { return nil }
        return store.referenceImage(for: surgicalCase)
    }

    /// Eixo alvo: do planejamento (caso) ou do slider (modo livre). Nil se o
    /// caso ainda não passou pelo planejamento com biometria.
    private var targetAxis: Double? {
        if surgicalCase != nil {
            return surgicalCase?.targetAxisDeg
        }
        return freeTargetAxis
    }

    /// Rotação total do overlay (registro manual + compensação de giro).
    private var totalRotation: Double {
        MotionService.normalizeDeg(regRotation + gyroExtra)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreviewView(camera: camera, flip180: flip180,
                                  simulatedCyclotorsionDeg: simCyclotorsion)

                overlayStack

                VStack {
                    topBar
                    if let autoMessage {
                        Text(autoMessage)
                            .font(.caption.bold().monospacedDigit())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(autoMessageIsWarning ? .orange.opacity(0.85) : .green.opacity(0.75),
                                        in: Capsule())
                            .foregroundStyle(.black)
                    }
                    Spacer()
                    bottomBar
                }
                .padding(10)
            }
            .contentShape(Rectangle())
            .gesture(combinedGesture)
            .onAppear {
                viewSize = geo.size
                if !centerInitialized {
                    regCenter = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                    regRadius = min(geo.size.width, geo.size.height) * 0.3
                    centerInitialized = true
                }
            }
            .onChange(of: geo.size) { _, newSize in
                viewSize = newSize
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            camera.requestAndStart()
            motion.start()
        }
        .onDisappear {
            camera.stop()
            motion.stop()
        }
        .onReceive(motion.$twistDeg) { twist in
            guard gyroLocked else { return }
            gyroExtra = (gyroInverted ? 1 : -1) * twist
        }
    }

    // MARK: overlay registrado

    /// SwiftUI gira em sentido horário para ângulos positivos (y para baixo);
    /// nossa convenção anatômica é anti-horária, daí o sinal negativo.
    private var overlayScreenAngle: Angle { .degrees(-totalRotation) }

    @ViewBuilder
    private var overlayStack: some View {
        // Fantasma da foto de referência com marcos, ancorado no limbo.
        if showGhost, let image = referenceImage, let ref = surgicalCase?.reference,
           ref.limbusRadiusFraction > 0.01 {
            let imgSize = image.size
            let k = regRadius / (CGFloat(ref.limbusRadiusFraction) * imgSize.width)
            let w = imgSize.width * k
            let h = imgSize.height * k
            let cx = CGFloat(ref.limbusCenterX)
            let cy = CGFloat(ref.limbusCenterY)

            ZStack(alignment: .topLeading) {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: w, height: h)
                ForEach(ref.landmarks) { mark in
                    Circle()
                        .stroke(.yellow, lineWidth: 2)
                        .frame(width: 16, height: 16)
                        .position(x: CGFloat(mark.x) * w, y: CGFloat(mark.y) * h)
                }
            }
            .frame(width: w, height: h)
            .opacity(ghostOpacity)
            .rotationEffect(overlayScreenAngle, anchor: UnitPoint(x: cx, y: cy))
            .position(x: regCenter.x + (0.5 - cx) * w,
                      y: regCenter.y + (0.5 - cy) * h)
            .allowsHitTesting(false)
        }

        // Transferidor + eixos, girando junto com o registro.
        Group {
            ProtractorView(radius: regRadius, showCross: showCross)
            AxisLinesView(radius: regRadius,
                          targetAxisDeg: targetAxis,
                          incisionAxisDeg: surgicalCase?.incisionAxisDeg,
                          rhexisFraction: showRhexis ? rhexisFraction : nil)
        }
        .frame(width: regRadius * 3.4, height: regRadius * 3.4)
        .rotationEffect(overlayScreenAngle)
        .position(regCenter)
        .allowsHitTesting(false)
    }

    // MARK: barras

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3.bold())
                    .padding(10)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                if let surgicalCase {
                    Text("\(surgicalCase.patientName.isEmpty ? "Caso" : surgicalCase.patientName) · \(surgicalCase.eye.rawValue)")
                        .font(.caption.bold())
                } else {
                    Text("Modo livre").font(.caption.bold())
                    Text("Sem foto de referência aqui — crie um caso (passo 1)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(String(format: "Rotação (ciclotorção): %+.1f°", totalRotation))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(abs(totalRotation) > 12 ? .red : .secondary)
            }
            .padding(8)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))

            Spacer()

            if let target = targetAxis {
                Text(String(format: "EIXO ALVO %.1f°", target))
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(.green)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
            } else {
                Text("SEM EIXO — defina no Planejamento")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
            }

            // "Estabilizar": usa o giroscópio para manter o overlay fixo no
            // olho se o iPhone/microscópio girar. Ligado = compensação ativa.
            Toggle(isOn: gyroBinding) {
                Label(gyroLocked ? "Estabilizado" : "Estabilizar",
                      systemImage: "gyroscope")
                    .font(.caption.bold())
            }
            .toggleStyle(.button)
            .tint(.cyan)

            // "Gravar": guarda no caso a rotação aplicada e se o Auto entrou,
            // as covariáveis que o CSV da validação leva junto com o pós-op.
            if surgicalCase != nil {
                Button {
                    recordIntraop()
                } label: {
                    Label("Gravar", systemImage: "checkmark.circle")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(.green.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var gyroBinding: Binding<Bool> {
        Binding(
            get: { gyroLocked },
            set: { enable in
                if enable {
                    motion.setTwistBaseline()
                    gyroExtra = 0
                } else {
                    regRotation = MotionService.normalizeDeg(regRotation + gyroExtra)
                    gyroExtra = 0
                    motion.clearTwistBaseline()
                }
                gyroLocked = enable
            }
        )
    }

    /// Duas fileiras compactas para caber em telas de 6,1" (iPhone 12 Pro):
    /// registro em cima, câmera/visual embaixo.
    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                // Opacidade do fantasma / eixo do modo livre.
                if referenceImage != nil {
                    HStack(spacing: 6) {
                        Button {
                            showGhost.toggle()
                        } label: {
                            Image(systemName: showGhost ? "eye.fill" : "eye.slash")
                        }
                        .buttonStyle(.plain)
                        Slider(value: $ghostOpacity, in: 0.05...0.9)
                            .frame(width: 90)
                    }
                    .padding(6)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                } else if surgicalCase == nil {
                    HStack(spacing: 6) {
                        Text("Alvo").font(.caption2)
                        Slider(value: $freeTargetAxis, in: 0...180, step: 0.5)
                            .frame(width: 110)
                    }
                    .padding(6)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                }

                // Ajuste fino de rotação.
                HStack(spacing: 4) {
                    fineButton("-1", -1)
                    fineButton("-0,1", -0.1)
                    fineButton("+0,1", 0.1)
                    fineButton("+1", 1)
                }
                .padding(5)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                .fixedSize()

                // Registro automático dos vasos (v2): posicione o círculo no
                // limbo; o algoritmo resolve a rotação.
                if surgicalCase?.reference != nil {
                    Button {
                        runAutoRegistration()
                    } label: {
                        Group {
                            if autoBusy {
                                ProgressView().tint(.white)
                            } else {
                                Label("Auto", systemImage: "wand.and.stars")
                                    .font(.caption.bold())
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(.blue.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(autoBusy)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Toggle(isOn: $showCross) {
                    Text("Cruz").font(.caption.bold())
                }
                .toggleStyle(.button)
                .tint(.cyan)

                Toggle(isOn: $showRhexis) {
                    Text("Rexe").font(.caption.bold())
                }
                .toggleStyle(.button)
                .tint(.cyan)

                Toggle(isOn: $flip180) {
                    Text("180°").font(.caption.bold())
                }
                .toggleStyle(.button)

                if camera.isSimulator {
                    HStack(spacing: 4) {
                        Text("Ciclo").font(.caption2)
                        Slider(value: $simCyclotorsion, in: -15...15, step: 0.5)
                            .frame(width: 80)
                        Text(String(format: "%+.1f°", simCyclotorsion))
                            .font(.caption2.monospacedDigit())
                    }
                    .padding(6)
                    .background(.purple.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 4) {
                    Image(systemName: "plus.magnifyingglass")
                    Slider(value: $camera.zoom, in: 1...camera.maxZoom)
                        .frame(width: 90)
                }
                .padding(6)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))

                Button {
                    camera.toggleLock()
                } label: {
                    Image(systemName: camera.isLocked ? "lock.fill" : "lock.open")
                        .font(.caption.bold())
                        .padding(8)
                        .background(camera.isLocked ? .yellow.opacity(0.8) : .black.opacity(0.55),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(camera.isLocked ? .black : .white)
                }
                .buttonStyle(.plain)
                Spacer()
            }
        }
    }

    private func fineButton(_ label: String, _ delta: Double) -> some View {
        Button {
            foldGyroIntoManual()
            regRotation = MotionService.normalizeDeg(regRotation + delta)
        } label: {
            Text(label)
                .font(.caption.bold().monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    /// Ajuste manual redefine a "verdade": incorpora a compensação atual do
    /// giroscópio e re-zera o baseline (evita dupla contagem e deriva).
    private func foldGyroIntoManual() {
        guard gyroLocked else { return }
        regRotation = MotionService.normalizeDeg(regRotation + gyroExtra)
        gyroExtra = 0
        motion.setTwistBaseline()
    }

    // MARK: gravação no caso (passo 4)

    /// Grava no caso o que o app fez nesta cirurgia. Lê o caso atual do
    /// store, não a cópia recebida na navegação, para não sobrescrever um
    /// resultado pós-operatório gravado em outra tela.
    private func recordIntraop() {
        guard let surgicalCase,
              var current = store.cases.first(where: { $0.id == surgicalCase.id }) else { return }
        current.intraop = IntraopData(
            appliedRotationDeg: totalRotation,
            autoUsed: acceptedAuto != nil,
            autoRotationDeg: acceptedAuto.map { MotionService.normalizeDeg($0.rotationDeg) },
            autoCorrelation: acceptedAuto?.peakCorrelation,
            autoQuality: acceptedAuto?.quality.rawValue,
            gyroStabilized: gyroLocked,
            recordedAt: Date())
        store.upsert(current)
        autoMessage = String(format: "Rotação %+.1f° gravada no caso · %@", totalRotation,
                             acceptedAuto != nil ? "com Auto" : "sem Auto")
        autoMessageIsWarning = false
    }

    // MARK: registro automático (v2)

    /// Converte um ponto da tela para pixels do quadro da câmera
    /// (preview em aspect-fit; giro de 180° tratado por espelhamento).
    private func viewToImage(_ point: CGPoint, imageSize: CGSize) -> CGPoint {
        var p = point
        if flip180 {
            p = CGPoint(x: viewSize.width - p.x, y: viewSize.height - p.y)
        }
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let ox = (viewSize.width - imageSize.width * scale) / 2
        let oy = (viewSize.height - imageSize.height * scale) / 2
        return CGPoint(x: (p.x - ox) / scale, y: (p.y - oy) / scale)
    }

    private func runAutoRegistration() {
        guard !autoBusy, viewSize.width > 0,
              let surgicalCase, let ref = surgicalCase.reference,
              let refUI = store.referenceImage(for: surgicalCase),
              let refCG = refUI.cgImage else { return }

        let refW = Double(refCG.width)
        let refH = Double(refCG.height)
        let refCircle = VesselRegistration.LimbusCircle(
            center: CGPoint(x: ref.limbusCenterX * refW, y: ref.limbusCenterY * refH),
            radius: CGFloat(ref.limbusRadiusFraction * refW))

        let liveCG: CGImage?
        if camera.isSimulator {
            liveCG = SyntheticEyeView.renderImage(size: viewSize,
                                                  rotationDeg: simCyclotorsion)?.cgImage
        } else {
            liveCG = camera.latestFrameCGImage()
        }
        guard let liveCG else {
            autoMessage = "Câmera ainda sem imagem — aguarde e toque em Auto de novo"
            autoMessageIsWarning = true
            return
        }

        let imageSize = CGSize(width: liveCG.width, height: liveCG.height)
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let liveCircle = VesselRegistration.LimbusCircle(
            center: viewToImage(regCenter, imageSize: imageSize),
            radius: regRadius / scale)

        let searchCenter = totalRotation
        let angleOffset: Double = flip180 ? 180 : 0


        autoBusy = true
        autoMessage = nil
        Task.detached(priority: .userInitiated) {
            let result = VesselRegistration.estimateRotation(
                reference: refCG, referenceCircle: refCircle,
                live: liveCG, liveCircle: liveCircle,
                searchCenterDeg: searchCenter,
                liveAngleOffsetDeg: angleOffset)
            await MainActor.run {
                autoBusy = false
                guard let result else {
                    autoMessage = "Registro falhou: pouca textura no anel perilímbico — ajuste o círculo no limbo"
                    autoMessageIsWarning = true
                    return
                }
                if result.outsideSearchWindow {
                    // Recusa por rotação fora da janela: o número de correlação
                    // pode até estar alto, então mostrá-lo aqui pareceria bug e
                    // convidaria a aplicar o limite da janela. A ação que
                    // recupera o caso é aproximar no dedo e repetir.
                    autoMessage = "Rotação fora da janela de busca — gire o overlay para perto do eixo e toque em Auto de novo"
                    autoMessageIsWarning = true
                } else if result.quality == .baixa {
                    autoMessage = String(format: "Confiança baixa (r=%.2f) — mantenha o ajuste manual",
                                         result.peakCorrelation)
                    autoMessageIsWarning = true
                } else {
                    foldGyroIntoManual()
                    withAnimation(.easeInOut(duration: 0.4)) {
                        regRotation = MotionService.normalizeDeg(result.rotationDeg)
                    }
                    acceptedAuto = result
                    autoMessage = String(format: "Registro automático: %+.1f° · confiança %@ (r=%.2f)",
                                         result.rotationDeg, result.quality.displayName,
                                         result.peakCorrelation)
                    autoMessageIsWarning = false
                }
            }
        }
    }

    // MARK: gestos

    private var combinedGesture: some Gesture {
        let drag = DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragStart == nil { dragStart = regCenter }
                guard let start = dragStart else { return }
                regCenter = CGPoint(x: start.x + value.translation.width,
                                    y: start.y + value.translation.height)
            }
            .onEnded { _ in dragStart = nil }

        let magnify = MagnifyGesture()
            .onChanged { value in
                if scaleStart == nil { scaleStart = regRadius }
                guard let start = scaleStart else { return }
                regRadius = min(600, max(40, start * value.magnification))
            }
            .onEnded { _ in scaleStart = nil }

        let rotate = RotateGesture()
            .onChanged { value in
                if rotationStart == nil {
                    foldGyroIntoManual()
                    rotationStart = regRotation
                }
                guard let start = rotationStart else { return }
                // Gesto horário (positivo na tela) = rotação anatômica negativa.
                regRotation = MotionService.normalizeDeg(start - value.rotation.degrees)
            }
            .onEnded { _ in rotationStart = nil }

        return drag.simultaneously(with: magnify).simultaneously(with: rotate)
    }
}

private extension VesselRegistration.Quality {
    /// Nome exibível em PT-BR (o rawValue não leva acento).
    var displayName: String {
        switch self {
        case .alta: "alta"
        case .media: "média"
        case .baixa: "baixa"
        }
    }
}
