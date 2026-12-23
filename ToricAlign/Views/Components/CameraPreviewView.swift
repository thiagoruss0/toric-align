import SwiftUI
import AVFoundation

/// Preview da câmera (AVCaptureVideoPreviewLayer). No simulador, renderiza um
/// olho sintético para permitir testar toda a interface sem hardware.
struct CameraPreviewView: View {
    @ObservedObject var camera: CameraService
    /// Giro de 180° para compensar inversão óptica do beam splitter ou
    /// montagem invertida do iPhone.
    var flip180: Bool = false
    /// Rotação extra simulada (só usada no simulador, para testar registro).
    var simulatedCyclotorsionDeg: Double = 0
    /// Olho fora do centro (só no simulador, para testar o rastreio do limbo).
    var simulatedEyeOffset: CGSize = .zero
    /// Pupila do olho simulado, em fração do limbo.
    var simulatedPupilShare = SyntheticEyeView.undilatedPupilShare
    /// Inclinação do olho simulado, em graus.
    var simulatedTiltDeg: Double = 0

    var body: some View {
        Group {
            if camera.isSimulator {
                SyntheticEyeView(rotationDeg: simulatedCyclotorsionDeg,
                                 zoom: camera.zoom,
                                 eyeOffset: simulatedEyeOffset,
                                 pupilShare: simulatedPupilShare,
                                 tiltDeg: simulatedTiltDeg)
            } else {
                PreviewLayerView(camera: camera)
            }
        }
        .rotationEffect(.degrees(flip180 ? 180 : 0))
        .ignoresSafeArea()
    }
}

private struct PreviewLayerView: UIViewRepresentable {
    let camera: CameraService

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.camera = camera
        view.videoPreviewLayer.session = camera.session
        view.videoPreviewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}
}

final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var videoPreviewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    weak var camera: CameraService?

    /// Acompanha a orientação da interface: o preview (e as saídas de foto e
    /// vídeo, via CameraService) giram junto quando o iPhone assenta na outra
    /// paisagem. layoutSubviews roda a cada rotação da tela.
    override func layoutSubviews() {
        super.layoutSubviews()
        let angle: CGFloat
        switch window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: angle = 180
        case .portrait: angle = 90
        case .portraitUpsideDown: angle = 270
        default: angle = 0   // .landscapeRight e desconhecido
        }
        if let connection = videoPreviewLayer.connection,
           connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        camera?.setRotationAngle(angle)
    }
}
