import SwiftUI

/// Passo 4 — Cirurgia. iPhone no split beam do microscópio (câmera para
/// baixo), paciente DEITADO. A foto de referência (sentado, horizonte real)
/// aparece como "fantasma" sobre o vídeo ao vivo; o cirurgião gira/ajusta até
/// os vasos coincidirem — essa rotação absorve a ciclotorção (média ~4°,
/// até ±12°) e o giro da montagem. O transferidor e o eixo alvo acompanham o
/// registro. O rastreio do limbo leva o overlay junto quando o paciente move
/// o olho: posição, tamanho e, quando os vasos provam quanto ele girou, também
/// a rotação. Sem essa prova a rotação é do cirurgião ou do Auto. A
/// trava de giroscópio mantém o overlay estável se o iPhone ou o
/// microscópio girarem (deriva lenta; o alinhamento visual é a verdade).
struct SurgeryView: View {
    @EnvironmentObject var store: CaseStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = CameraService()
    @StateObject private var motion = MotionService()

    var surgicalCase: SurgicalCase?

    // Registro do overlay sobre o olho ao vivo: onde ele está e se a trava
    // do rastreio o leva ou espera o cirurgião. O tamanho de referência vale
    // pela tela inteira, também com o rastreio desligado e religado.
    @State private var placement = SurgeryOverlayPlacement(center: .zero, radius: 150)
    /// Rotação anatômica aplicada, e quem manda nela: o rastreio, quando mede o
    /// giro do olho; senão, a mão e o Auto.
    @State private var rotation = SurgeryRotation()
    @State private var centerInitialized = false

    // Rastreio do limbo: o overlay acompanha o olho quando o paciente o move.
    // Com o olho travado, posição e tamanho são do rastreio; sem trava (ou
    // com o rastreio desligado) voltam a ser da mão do cirurgião. O giro também
    // é do rastreio enquanto os vasos provam quanto o olho girou.
    @StateObject private var tracker = LimbusTracker()
    /// Acha o limbo pelos vasos da foto de referência do caso. Nil sem foto ou
    /// se ela não tem vasos que sirvam: aí o rastreio vai só pela borda.
    @State private var vesselLocator: LimbusVesselLocator?
    /// Leituras seguidas em que os vasos não bateram com a foto.
    @State private var unmatchedReadings = 0
    /// Leituras seguidas em que o limbo é seguido sem se saber o giro do olho.
    @State private var unprovenRotations = 0
    /// Se a imagem estava girada 180° na última vez em que o rastreio falou com o
    /// overlay: um giro grande logo depois do botão é da imagem, e não do olho.
    @State private var lastSyncTurned180: Bool?
    /// Lembrado entre usos, separado do rastreio da captura.
    @AppStorage("surgeryLimbusTracking") private var trackingEnabled = true

    // Fantasma da referência. A opacidade é lembrada entre usos; o anel de
    // graus e os eixos não dependem dela e ficam sempre visíveis.
    @AppStorage("surgeryGhostOpacity") private var ghostOpacity: Double = 0.45
    @State private var showGhost = true

    /// Largura do bisturi para desenhar a incisão em escala (preferência
    /// deste iPhone, a mesma do planejamento).
    @AppStorage(IncisionGeometry.widthPreferenceKey)
    private var incisionWidthMM = IncisionGeometry.defaultWidthMM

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

    // Simulador: ciclotorção falsa aplicada ao olho sintético para treinar
    // registro, e olho fora do centro para o rastreio ter o que seguir.
    @State private var simCyclotorsion: Double = 8
    @State private var simEyeShift: Double = 0
    /// Na cirurgia o paciente está dilatado: é o caso que o rastreio tem de vencer.
    @State private var simPupilShare = SyntheticEyeView.dilatedPupilShare
    @State private var simTilt: Double = 0

    // Registro automático (v2).
    @State private var viewSize: CGSize = .zero
    @State private var autoBusy = false
    /// Recados da cápsula do topo: o resultado, que fica, e os lembretes, que
    /// passam por cima dele por alguns segundos (ver `SurgeryNotes`).
    @State private var notes = SurgeryNotes()

    /// Gestos da mão em curso sobre o overlay (ver `OverlayHandGestures`).
    @State private var hand = OverlayHandGestures()

    /// Ciano vivo do anel de graus: contrasta com o vermelho dos vasos e do
    /// reflexo da pupila, e não se confunde com o verde do eixo alvo nem com
    /// o amarelo da incisão.
    private static let ringColor = Color(red: 0.2, green: 0.95, blue: 1.0)
    /// Duração da transição do overlay entre duas leituras do rastreio.
    private static let trackingStepSeconds = 0.1
    /// Quantas leituras sem os vasos baterem até o app dizer o que fazer, e quantas
    /// seguindo o limbo sem saber o giro. Dão ~4 s nos dois casos: seguindo, as
    /// leituras vêm umas três vezes mais rápido.
    private static let unmatchedReadingsToWarn = 10
    private static let unprovenRotationsToWarn = 30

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
        MotionService.normalizeDeg(rotation.appliedDeg + gyroExtra)
    }

    private var simEyeOffset: CGSize {
        camera.isSimulator ? SyntheticEyeView.benchOffset(shift: simEyeShift) : .zero
    }

    private var trackingStatus: LimbusTrackingStatus {
        LimbusTrackingStatus(enabled: trackingEnabled, state: tracker.state,
                             isHeld: placement.isHolding)
    }

    /// Onde o rastreio vê o círculo travado, na tela. Nil sem trava ou com o
    /// rastreio desligado.
    private var trackedLimbus: LimbusOnScreen? {
        trackedLimbus(for: tracker.state, in: viewSize, turned180: flip180)
    }

    private func trackedLimbus(for state: LimbusTrackState, in size: CGSize,
                               turned180: Bool) -> LimbusOnScreen? {
        guard trackingEnabled else { return nil }
        return state.limbusOnScreen(viewSize: size, flip180: turned180)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreviewView(camera: camera, flip180: flip180,
                                  simulatedCyclotorsionDeg: simCyclotorsion,
                                  simulatedEyeOffset: simEyeOffset,
                                  simulatedPupilShare: simPupilShare,
                                  simulatedTiltDeg: simTilt)

                overlayStack

                // Os gestos da mão têm uma camada só deles, embaixo dos
                // controles: nenhum toque num controle passa por ela.
                HandGestureLayer(trackerOwnsSize: trackingStatus.ownsPlacement) { handle($0) }

                VStack {
                    topBar
                    // Os recados só informam: um gesto pode começar em cima
                    // deles, como em qualquer área livre da tela.
                    Group {
                        if placement.isLargerThanDrawn {
                            StatusNoteCapsule(note: .warning(SurgeryNoteText.oversizedOverlayNote))
                        }
                        if let note = notes.shown {
                            StatusNoteCapsule(note: note)
                        }
                    }
                    .allowsHitTesting(false)
                    Spacer()
                    bottomBar
                }
                .padding(10)
            }
            .onAppear {
                viewSize = geo.size
                if !centerInitialized {
                    placement = SurgeryOverlayPlacement(
                        center: CGPoint(x: geo.size.width / 2, y: geo.size.height / 2),
                        radius: min(geo.size.width, geo.size.height) * 0.3)
                    centerInitialized = true
                }
            }
            .onChange(of: geo.size) { _, newSize in
                viewSize = newSize
                syncWithTracker(in: newSize, turned180: flip180)
            }
        }
        .ignoresSafeArea()
        .keepsScreenAwake()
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
        .task(id: trackingEnabled) {
            guard trackingEnabled else {
                tracker.reset()
                return
            }
            await prepareVesselLocator()
            unmatchedReadings = 0
            unprovenRotations = 0
            await tracker.run(frames: { await currentFrame() }, reader: {
                let reader = frameReader
                return { reader.read($0, after: $1, wholeFrame: $2) }
            }, onReading: { handleReading($0, $1, tookMs: $2) })
        }
        .task(id: notes.reminderTurn) {
            // Conta o tempo do lembrete à vista. Cada lembrete novo, ou o
            // mesmo dado de novo, muda a vez e recomeça a contagem.
            let turn = notes.reminderTurn
            guard notes.reminder != nil else { return }
            try? await Task.sleep(for: StatusNote.reminderDuration)
            guard !Task.isCancelled else { return }
            notes = notes.afterReminderTimedOut(turn: turn)
        }
        .onChange(of: tracker.state) { _, _ in
            syncWithTracker(in: viewSize, turned180: flip180)
        }
        .onChange(of: camera.zoom) { old, new in
            rescaleOverlay(fromZoom: old, toZoom: new)
        }
        .onChange(of: flip180) { _, turned in
            syncWithTracker(in: viewSize, turned180: turned)
            // Com o giro rastreado o overlay vira junto com a imagem. Sem ele, a
            // imagem virou e o overlay não: o giro acertado antes e o lado
            // da incisão deixam de valer. Com o rastreio o anel volta sozinho
            // para cima do olho, então nada mais na tela denuncia isso.
            guard !trackerOwnsRotation else { return }
            notes = notes.reminding(.warning(surgicalCase?.incisionAxisDeg == nil
                ? SurgeryNoteText.turnedImageNote : SurgeryNoteText.turnedImageWithIncisionNote))
        }
    }

    // MARK: overlay registrado

    /// SwiftUI gira em sentido horário para ângulos positivos (y para baixo);
    /// nossa convenção anatômica é anti-horária, daí o sinal negativo.
    /// Sem cortar em ±180°, para a transição ir pelo caminho curto.
    private var overlayScreenAngle: Angle { .degrees(-(rotation.appliedDeg + gyroExtra)) }

    @ViewBuilder
    private var overlayStack: some View {
        // Tudo aqui é desenhado com o raio que cabe na tela; o verdadeiro
        // pode ser maior com zoom alto (ver `SurgeryOverlayPlacement`).
        let regCenter = placement.center
        let regRadius = placement.drawnRadius

        // Fantasma da foto de referência com marcos, ancorado no limbo. Os
        // marcos ficam inteiros, mesmo os de dentro do limbo.
        if showGhost, let image = referenceImage, let ref = surgicalCase?.reference,
           ref.limbusRadiusFraction > 0.01 {
            let imgSize = image.size
            let k = regRadius / (CGFloat(ref.limbusRadiusFraction) * imgSize.width)
            let w = imgSize.width * k
            let h = imgSize.height * k
            let cx = CGFloat(ref.limbusCenterX)
            let cy = CGFloat(ref.limbusCenterY)

            ZStack(alignment: .topLeading) {
                // A íris da foto fica de fora: com a pupila dilatada ela não
                // alinha nada e tapa o cristalino e a capsulorrexe.
                Image(uiImage: image)
                    .resizable()
                    .frame(width: w, height: h)
                    .mask {
                        GhostIrisCutout(limbusCenter: CGPoint(x: cx * w, y: cy * h),
                                        limbusRadius: regRadius)
                            .fill(style: FillStyle(eoFill: true))
                    }
                ForEach(ref.landmarks) { mark in
                    Circle()
                        .stroke(.yellow, lineWidth: 2)
                        .frame(width: 16, height: 16)
                        .position(x: CGFloat(mark.x) * w, y: CGFloat(mark.y) * h)
                }
            }
            .frame(width: w, height: h)
            .opacity(ghostOpacity)
            .modifier(LimbusStretchEffect(stretch: rotation.stretch, anchor: UnitPoint(x: cx, y: cy)))
            .rotationEffect(overlayScreenAngle, anchor: UnitPoint(x: cx, y: cy))
            .position(x: regCenter.x + (0.5 - cx) * w,
                      y: regCenter.y + (0.5 - cy) * h)
            .allowsHitTesting(false)
        }

        // Transferidor + eixos, girando junto com o registro. Ficam por cima
        // da foto e não dependem da opacidade dela: cor cheia e contorno
        // escuro, para continuarem legíveis com a foto em 100 %.
        Group {
            ProtractorView(radius: regRadius, lineColor: Self.ringColor,
                           showCross: showCross, highContrast: true)
            AxisLinesView(radius: regRadius,
                          targetAxisDeg: targetAxis,
                          incisionAxisDeg: surgicalCase?.incisionAxisDeg,
                          incisionWidthMM: incisionWidthMM,
                          rhexisFraction: showRhexis ? rhexisFraction : nil,
                          highContrast: true)
        }
        .frame(width: regRadius * 3.4, height: regRadius * 3.4)
        .modifier(LimbusStretchEffect(stretch: rotation.stretch, anchor: .center))
        .rotationEffect(overlayScreenAngle)
        .position(regCenter)
        .allowsHitTesting(false)

        // Círculo que o rastreio travou mas não levou o overlay: fica à
        // vista para o cirurgião decidir se é o limbo.
        if trackingStatus == .held, let candidate = trackedLimbus {
            HeldCircleMarker(limbus: candidate)
        }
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
                Text(rotation.label(totalDeg: totalRotation))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(abs(totalRotation) > 12 ? .red : .secondary)
                if let incision = surgicalCase?.incisionAxisDeg {
                    Text(IncisionGeometry.summary(axisDeg: incision, widthMM: incisionWidthMM))
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(AxisLinesView.incisionColor)
                }
            }
            .padding(8)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
            // Letreiro: só informa, e um gesto pode começar em cima dele.
            .allowsHitTesting(false)

            Spacer()

            Group {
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
            }
            .allowsHitTesting(false)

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
                    rotation = rotation.absorbingGyro(gyroExtra)
                    gyroExtra = 0
                    motion.clearTwistBaseline()
                }
                gyroLocked = enable
            }
        )
    }

    /// Fileiras compactas para caber em telas de 6,1" (iPhone 12 Pro):
    /// registro em cima, câmera/visual embaixo.
    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            registrationRow
            visualRow
            if camera.isSimulator {
                SimulatorBenchRow(cyclotorsionDeg: $simCyclotorsion, eyeShift: $simEyeShift,
                                  pupilShare: $simPupilShare, tiltDeg: $simTilt)
            }
        }
    }

    /// Foto fantasma (ou eixo do modo livre), rastreio, giro fino e Auto.
    private var registrationRow: some View {
        HStack(spacing: 8) {
            if referenceImage != nil {
                GhostOpacityControl(isShown: $showGhost, opacity: $ghostOpacity)
            } else if surgicalCase == nil {
                HStack(spacing: 6) {
                    Text("Alvo").font(.caption2)
                    Slider(value: $freeTargetAxis, in: 0...180, step: 0.5)
                        .frame(width: 110)
                }
                .controlChip()
            }

            LimbusTrackingToggle(isOn: $trackingEnabled, status: trackingStatus,
                                 matchesVessels: vesselLocator != nil,
                                 tracksRotation: rotation.followsEye)
            if trackingStatus == .held {
                AcceptHeldCircleButton { acceptHeldCircle() }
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

            // Registro automático dos vasos (v2): com o círculo no limbo (pelo
            // rastreio ou à mão), o algoritmo resolve a rotação.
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
    }

    /// Guias (cruz, rexe), giro de 180°, largura da incisão, zoom e trava.
    private var visualRow: some View {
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

            // Só quando o caso tem incisão marcada no planejamento.
            if surgicalCase?.incisionAxisDeg != nil {
                HStack(spacing: 6) {
                    Text("Incisão")
                        .font(.caption2.bold())
                        .foregroundStyle(AxisLinesView.incisionColor)
                    IncisionWidthPicker(widthMM: $incisionWidthMM)
                        .frame(width: 96)
                    Text("mm").font(.caption2)
                }
                .controlChip()
            }

            HStack(spacing: 4) {
                Image(systemName: "plus.magnifyingglass")
                Slider(value: $camera.zoom, in: 1...camera.maxZoom)
                    .frame(width: 90)
            }
            .controlChip()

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

    private func fineButton(_ label: String, _ delta: Double) -> some View {
        Button {
            foldGyroIntoRotation()
            rotation = rotation.nudged(byDeg: delta)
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
    private func foldGyroIntoRotation() {
        guard gyroLocked else { return }
        rotation = rotation.absorbingGyro(gyroExtra)
        gyroExtra = 0
        motion.setTwistBaseline()
    }

    // MARK: rastreio do limbo

    /// Aplica a posição e o giro novos do overlay vindos do rastreio. Quando eles
    /// mudam, a passagem é suave; o recado da trava retida entra e sai junto com
    /// a retenção.
    private func apply(_ next: SurgeryOverlayPlacement, turned nextRotation: SurgeryRotation) {
        if next.isHolding != placement.isHolding {
            showHeldLockNote(next.isHolding)
        }
        guard next.circle != placement.circle || nextRotation.appliedDeg != rotation.appliedDeg
            || nextRotation.stretch != rotation.stretch else {
            placement = next
            rotation = nextRotation
            return
        }
        // Um dedo pode estar parado no vidro, com um gesto em curso, enquanto
        // o rastreio leva o anel. A mão percebe sozinha, no próximo aviso,
        // que o anel não está onde ela o deixou (ver `OverlayHandGestures`).
        withAnimation(.linear(duration: Self.trackingStepSeconds)) {
            placement = next
            rotation = nextRotation
        }
    }

    /// Mostra à porta o estado do rastreio como ele está AGORA: ela diz se
    /// esta trava leva o overlay ou fica retida (ver `TrackedPlacementGate`).
    ///
    /// É chamado a cada leitura nova e também quando a própria tela muda
    /// (tamanho, giro de 180°) e o mesmo olho passa a estar noutro ponto.
    /// Lê `tracker.state` na hora, e não o valor que veio no aviso da
    /// mudança: os avisos de leitura, zoom e giro podem chegar juntos e em
    /// qualquer ordem, e um valor guardado no aviso pode já estar noutra
    /// escala que a referência da porta.
    private func syncWithTracker(in size: CGSize, turned180: Bool) {
        let state = tracker.state
        let imageJustTurned = lastSyncTurned180.map { $0 != turned180 } ?? false
        lastSyncTurned180 = turned180
        let next = placement.afterTrackerReading(
            state, tracked: trackedLimbus(for: state, in: size, turned180: turned180))
        let eye = next.followsLock && trackingEnabled
            ? state.eyeRotationOnScreen(flip180: turned180) : nil
        guard let eye else {
            apply(next, turned: rotation.afterTrackerReading(nil))
            return
        }
        // A medida já inclui o que o aparelho girou: a compensação do giroscópio
        // recomeça do zero, para não contar duas vezes.
        foldGyroIntoRotation()
        let turned = rotation.afterTrackerReading(eye)
        let turnedBy = abs(turned.appliedDeg - rotation.appliedDeg)
        if !imageJustTurned, turnedBy > Double(LimbusVesselLocator.rotationWindowDeg) {
            notes = notes.reminding(.warning(SurgeryNoteText.turnedEyeNote))
        }
        apply(next, turned: turned)
    }

    /// "Usar círculo": o cirurgião conferiu o círculo retido e é o limbo.
    private func acceptHeldCircle() {
        apply(placement.acceptingHeldCircle(trackedLimbus), turned: rotation)
    }

    /// O recado da trava retida só vale enquanto ela está retida: sai junto
    /// com o círculo tracejado, sem esperar o tempo do lembrete.
    private func showHeldLockNote(_ isHolding: Bool) {
        let note = StatusNote.warning(SurgeryNoteText.heldLockNote)
        notes = isHolding ? notes.reminding(note) : notes.withoutReminder(note)
    }

    /// O zoom digital amplia a imagem a partir do centro da tela, e o overlay
    /// vai junto: continua sobre o olho e do tamanho dele, sem limite, para a
    /// volta do zoom devolver o mesmo anel. O tamanho de referência da porta
    /// vai na mesma conta, e o rastreio é avisado no mesmo passo, para a
    /// estimativa dele e a referência nunca ficarem em escalas diferentes.
    private func rescaleOverlay(fromZoom old: CGFloat, toZoom new: CGFloat) {
        guard let step = placement.afterZoomChange(from: old, to: new, in: viewSize) else { return }
        // Um gesto em curso media a partir da escala antiga: a mão refaz as
        // bases sozinha no próximo aviso, a partir de onde o overlay está.
        placement = step.placement
        tracker.zoomChanged(byRatio: Double(step.ratio))
    }

    /// Olho do simulador desenhado como está na tela (mesmo giro, zoom e
    /// deslocamento), para o rastreio e o Auto lerem o que o cirurgião vê.
    private func simulatedLiveImage(size: CGSize) -> UIImage? {
        SyntheticEyeView.renderImage(size: size, rotationDeg: simCyclotorsion,
                                     zoom: camera.zoom, eyeOffset: simEyeOffset,
                                     pupilShare: simPupilShare, tiltDeg: simTilt)
    }

    /// O que a leitura do próximo quadro precisa saber da tela.
    private var frameReader: SurgeryFrameReader {
        SurgeryFrameReader(locator: vesselLocator, placement: placement,
                           rotationDeg: totalRotation, viewSize: viewSize, flip180: flip180)
    }

    /// Lê os vasos da foto uma vez, fora da fila principal: a foto é grande.
    private func prepareVesselLocator() async {
        guard vesselLocator == nil, let reference = surgicalCase?.reference,
              let photo = referenceImage?.cgImage else { return }
        vesselLocator = await Task.detached(priority: .userInitiated) {
            LimbusVesselLocator(photo: photo, reference: reference)
        }.value
    }

    /// Cada leitura do rastreio, já no estado dele: leva o anel se for o caso,
    /// diz o que fazer se os vasos não estão batendo e anota no diário.
    private func handleReading(_ frame: TrackingFrame, _ reading: LimbusReading, tookMs: Int) {
        let ring = frameReader.ring(in: frame)
        syncWithTracker(in: viewSize, turned180: flip180)
        TrackingDiary.shared.reading(reading, ring: ring, isFollowed: placement.followsLock,
                                     tookMs: tookMs)
        guard vesselLocator != nil else { return }
        unmatchedReadings = reading.estimate == nil ? unmatchedReadings + 1 : 0
        unprovenRotations = placement.followsLock && !rotation.followsEye ? unprovenRotations + 1 : 0
        if unmatchedReadings == Self.unmatchedReadingsToWarn {
            notes = notes.reminding(.warning(SurgeryNoteText.unmatchedVesselsNote))
        } else if unprovenRotations == Self.unprovenRotationsToWarn {
            notes = notes.reminding(.warning(SurgeryNoteText.unprovenRotationNote))
        }
    }

    /// O eixo é do rastreio: os dedos não o giram, e só os botões finos corrigem.
    private var trackerOwnsRotation: Bool {
        trackingStatus.ownsPlacement && rotation.followsEye
    }

    /// Quadro mais recente, reduzido, para o rastreio.
    private func currentFrame() async -> TrackingFrame? {
        let readsVessels = vesselLocator != nil
        guard camera.isSimulator else {
            return await camera.latestTrackingFrame(readsVessels: readsVessels)
        }
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let half = CGSize(width: viewSize.width / 2, height: viewSize.height / 2)
        return simulatedLiveImage(size: half)?
            .cgImage.flatMap { TrackingFrame(cgImage: $0, readsVessels: readsVessels) }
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
            autoUsed: rotation.proposal != nil,
            autoRotationDeg: rotation.proposal.map { MotionService.normalizeDeg($0.rotationDeg) },
            autoCorrelation: rotation.proposal?.correlation,
            autoQuality: rotation.proposal?.quality.rawValue,
            gyroStabilized: gyroLocked,
            recordedAt: Date())
        store.upsert(current)
        notes = notes.settingResult(.result(String(
            format: "Rotação %+.1f° gravada no caso · %@", totalRotation,
            rotation.followsEye ? "pelo rastreio" : rotation.proposal != nil ? "com Auto" : "sem Auto")))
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
        // Com o olho seguido a medida já está aplicada a cada leitura: Auto só
        // tira a correção que o cirurgião tinha posto por cima.
        guard !trackerOwnsRotation else {
            goBackToTrackedRotation()
            return
        }
        guard !autoBusy, viewSize.width > 0,
              let surgicalCase, let ref = surgicalCase.reference,
              let refUI = store.referenceImage(for: surgicalCase),
              let refCG = refUI.cgImage else { return }

        let refW = Double(refCG.width)
        let refH = Double(refCG.height)
        let refCircle = VesselRegistration.LimbusCircle(
            center: CGPoint(x: ref.limbusCenterX * refW, y: ref.limbusCenterY * refH),
            radius: CGFloat(ref.limbusRadiusFraction * refW))

        let liveCG = camera.isSimulator
            ? simulatedLiveImage(size: viewSize)?.cgImage
            : camera.latestFrameCGImage()
        guard let liveCG else {
            notes = notes.settingResult(.warning("Câmera ainda sem imagem — aguarde e toque em Auto de novo"))
            return
        }

        let imageSize = CGSize(width: liveCG.width, height: liveCG.height)
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let liveCircle = VesselRegistration.LimbusCircle(
            center: viewToImage(placement.center, imageSize: imageSize),
            radius: placement.radius / scale)

        let searchCenter = totalRotation
        let angleOffset: Double = flip180 ? 180 : 0

        autoBusy = true
        notes = notes.settingResult(nil)
        Task.detached(priority: .userInitiated) {
            let result = VesselRegistration.estimateRotation(
                reference: refCG, referenceCircle: refCircle,
                live: liveCG, liveCircle: liveCircle,
                searchCenterDeg: searchCenter,
                liveAngleOffsetDeg: angleOffset)
            await MainActor.run {
                autoBusy = false
                // O rastreio assumiu o giro enquanto a conta rodava: vale a dele.
                guard !trackerOwnsRotation else {
                    goBackToTrackedRotation()
                    return
                }
                guard let result else {
                    notes = notes.settingResult(.warning("Registro falhou: pouca textura no anel perilímbico — ajuste o círculo no limbo"))
                    return
                }
                if result.outsideSearchWindow {
                    // Recusa por rotação fora da janela: o número de correlação
                    // pode até estar alto, então mostrá-lo aqui pareceria bug e
                    // convidaria a aplicar o limite da janela. A ação que
                    // recupera o caso é aproximar no dedo e repetir.
                    notes = notes.settingResult(.warning("Rotação fora da janela de busca — gire o overlay para perto do eixo e toque em Auto de novo"))
                } else if result.quality == .baixa {
                    notes = notes.settingResult(.warning(String(
                        format: "Confiança baixa (r=%.2f) — mantenha o ajuste manual",
                        result.peakCorrelation)))
                } else {
                    foldGyroIntoRotation()
                    let proposal = SurgeryRotation.Proposal(
                        rotationDeg: result.rotationDeg, correlation: result.peakCorrelation,
                        quality: result.quality)
                    withAnimation(.easeInOut(duration: 0.4)) {
                        rotation = rotation.applying(proposal)
                    }
                    notes = notes.settingResult(.result(String(
                        format: "Registro automático: %+.1f° · confiança %@ (r=%.2f)",
                        result.rotationDeg, result.quality.displayName,
                        result.peakCorrelation)))
                }
            }
        }
    }

    private func goBackToTrackedRotation() {
        rotation = rotation.withoutTrim()
        notes = notes.settingResult(.result(SurgeryNoteText.trackedRotation(deg: totalRotation)))
    }

    // MARK: gestos

    /// Um dedo arrasta, a pinça redimensiona, dois dedos giram. Com o olho
    /// rastreado, mover e redimensionar ficam com o rastreio, e girar também
    /// enquanto ele mede o giro. Os avisos vêm da camada `HandGestureLayer`, que
    /// lê os dedos com `HandTouches`; o que cada um faz com o overlay está em
    /// `OverlayHandGestures`.
    private func handle(_ event: HandGestureEvent) {
        let trackerOwnsPlacement = trackingStatus.ownsPlacement
        switch event {
        case let .drag(translation):
            let step = hand.dragging(placement, translation: translation,
                                     trackerOwnsPlacement: trackerOwnsPlacement)
            hand = step.hand
            placement = step.placement
        case let .dragEnded(translation):
            let end = hand.afterDragEnded(translation: translation,
                                          trackerOwnsPlacement: trackerOwnsPlacement)
            hand = end.hand
            if end.remindsTrackedPlacement {
                notes = notes.reminding(.warning(SurgeryNoteText.trackedPlacementHint))
            }
        case let .pinch(magnification):
            // A pinça mexe no tamanho verdadeiro, e ele passa a ser a
            // referência com que o rastreio é comparado.
            let step = hand.pinching(placement, magnification: magnification,
                                     trackerOwnsPlacement: trackerOwnsPlacement)
            hand = step.hand
            placement = step.placement
        case .pinchUndone:
            let step = hand.undoingPinch(placement, trackerOwnsPlacement: trackerOwnsPlacement)
            hand = step.hand
            placement = step.placement
        case .pinchEnded:
            hand = hand.afterPinchEnded()
        case let .twist(degrees):
            // O giro à mão redefine a "verdade": a compensação do
            // giroscópio entra nele antes de a mão começar a contar.
            if !hand.isTwisting { foldGyroIntoRotation() }
            let step = hand.twisting(from: rotation.appliedDeg, gestureDeg: degrees,
                                     trackerOwnsRotation: trackerOwnsRotation)
            hand = step.hand
            turnByHand(toDeg: step.rotationDeg)
        case .twistUndone:
            let step = hand.undoingTwist(from: rotation.appliedDeg)
            hand = step.hand
            turnByHand(toDeg: step.rotationDeg)
        case .twistEnded:
            if hand.remindsTrackedRotation {
                notes = notes.reminding(.warning(SurgeryNoteText.trackedRotationHint))
            }
            hand = hand.afterTwistEnded()
        }
        GestureDiary.shared.effect(event, radius: placement.radius,
                                   rotationDeg: MotionService.normalizeDeg(rotation.appliedDeg),
                                   trackerOwnsPlacement: trackerOwnsPlacement)
    }

    /// Onde os dedos puseram o giro. Se eles não o mudaram, nada acontece: o giro
    /// continua de quem é.
    private func turnByHand(toDeg degrees: Double) {
        guard degrees != rotation.appliedDeg else { return }
        rotation = rotation.turnedByHand(toDeg: degrees)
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
