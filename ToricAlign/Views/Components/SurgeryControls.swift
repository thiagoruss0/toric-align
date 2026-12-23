import SwiftUI

extension View {
    /// Fundo dos controles que ficam sobre o vídeo da câmera.
    func controlChip(_ color: Color = .black.opacity(0.55)) -> some View {
        padding(6).background(color, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Liga e desliga o rastreio do limbo na cirurgia e diz o que ele está
/// fazendo: procurando o olho ou à espera de conferência (laranja), seguindo
/// um olho em movimento (amarelo) ou parado sobre ele (verde). Seguindo o limbo
/// sem saber o giro do olho, pede para conferir o eixo (laranja).
struct LimbusTrackingToggle: View {
    @Binding var isOn: Bool
    var status: LimbusTrackingStatus
    /// Há foto de referência: o rastreio procura os vasos dela.
    var matchesVessels: Bool
    /// O rastreio está medindo o giro do olho, e o overlay gira com ele.
    var tracksRotation: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Label(status.label(matchesVessels: matchesVessels, tracksRotation: tracksRotation),
                  systemImage: "scope")
                .font(.caption.bold())
        }
        .toggleStyle(.button)
        .tint(tint)
        // Fundo escuro próprio: o botão fica sobre o vídeo, e o estado do
        // rastreio precisa ser lido de relance também sobre a esclera clara.
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("surgery-tracking-toggle")
    }

    private var tint: Color {
        if matchesVessels, !tracksRotation, status.ownsPlacement { return .orange }
        return switch status {
        case .off, .steady: .green
        case .searching, .held: .orange
        case .moving: .yellow
        }
    }
}

/// Cápsula do topo da tela de cirurgia: mostra um recado (`StatusNote`).
struct StatusNoteCapsule: View {
    var note: StatusNote

    var body: some View {
        Text(note.text)
            .font(.caption.bold().monospacedDigit())
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(note.isWarning ? .orange.opacity(0.85) : .green.opacity(0.75),
                        in: Capsule())
            .foregroundStyle(.black)
    }
}

/// Círculo que o rastreio travou mas não levou o overlay, por ter outro
/// tamanho (ver `TrackedPlacementGate`). Tracejado e laranja, para não se
/// confundir com o anel de graus: é uma pergunta, não uma medida.
struct HeldCircleMarker: View {
    var limbus: LimbusOnScreen

    var body: some View {
        Circle()
            .stroke(.orange, style: StrokeStyle(lineWidth: 2.5, dash: [7, 5]))
            .frame(width: limbus.radius * 2, height: limbus.radius * 2)
            .position(limbus.center)
            .allowsHitTesting(false)
    }
}

/// O cirurgião confirma que o círculo retido é o limbo: o overlay vai para ele.
struct AcceptHeldCircleButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Usar círculo", systemImage: "checkmark.circle")
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(.orange.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("surgery-accept-held-circle")
    }
}

/// Só no simulador: gira, desloca e inclina o olho sintético, para treinar o registro
/// e dar ao rastreio o que seguir.
struct SimulatorBenchRow: View {
    @Binding var cyclotorsionDeg: Double
    @Binding var eyeShift: Double
    @Binding var pupilShare: Double
    @Binding var tiltDeg: Double

    /// Passa da janela do rastreio e do Auto (15°), para treinar também esse caso.
    private static let cyclotorsionRange = -30.0...30.0
    private static let cyclotorsionStep = 0.5

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text("Ciclo").font(.caption2)
                Slider(value: $cyclotorsionDeg, in: Self.cyclotorsionRange,
                       step: Self.cyclotorsionStep)
                    .frame(width: 80)
                Text(String(format: "%+.1f°", cyclotorsionDeg))
                    .font(.caption2.monospacedDigit())
            }
            .controlChip(.purple.opacity(0.4))

            HStack(spacing: 4) {
                Text("Olho").font(.caption2)
                Slider(value: $eyeShift, in: SyntheticEyeView.benchShiftRange)
                    .frame(width: 80)
                    .accessibilityIdentifier("sim-eye-shift-slider")
            }
            .controlChip(.purple.opacity(0.4))

            HStack(spacing: 4) {
                Text("Pupila").font(.caption2)
                Slider(value: $pupilShare, in: SyntheticEyeView.benchPupilRange)
                    .frame(width: 80)
                    .accessibilityIdentifier("sim-pupil-slider")
            }
            .controlChip(.purple.opacity(0.4))

            HStack(spacing: 4) {
                Text("Inclin.").font(.caption2)
                Slider(value: $tiltDeg, in: SyntheticEyeView.benchTiltRange, step: 1)
                    .frame(width: 80)
                    .accessibilityIdentifier("sim-tilt-slider")
                Text(String(format: "%.0f°", tiltDeg))
                    .font(.caption2.monospacedDigit())
            }
            .controlChip(.purple.opacity(0.4))
            Spacer()
        }
    }
}

/// Quanto a foto de referência aparece sobre o vídeo: de 0 a 100 %, em passos
/// de 5, com o valor escrito. O olho esconde e mostra a foto sem perder a
/// graduação escolhida.
struct GhostOpacityControl: View {
    @Binding var isShown: Bool
    /// 0 = invisível, 1 = cobre o vídeo.
    @Binding var opacity: Double

    private static let step = 0.05

    private var percent: Int { Int((opacity * 100).rounded()) }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                isShown.toggle()
            } label: {
                Image(systemName: isShown ? "eye.fill" : "eye.slash")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isShown ? "Esconder a foto de referência" : "Mostrar a foto de referência")

            Slider(value: $opacity, in: 0...1, step: Self.step)
                .frame(width: 90)
                .disabled(!isShown)
                .accessibilityLabel("Quanto a foto de referência aparece")
                .accessibilityIdentifier("ghost-opacity-slider")

            Text(isShown ? "Foto \(percent)%" : "Foto oculta")
                .font(.caption2.bold().monospacedDigit())
                .frame(width: 66, alignment: .leading)
        }
        .controlChip()
    }
}
