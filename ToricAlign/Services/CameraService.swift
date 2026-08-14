import Foundation
import AVFoundation
import CoreImage
import UIKit

/// Sessão da câmera traseira otimizada para uso com o split beam MicroREC:
/// zoom digital ajustável, trava de foco/exposição (a luz coaxial do
/// microscópio engana o AE) e captura de foto em alta resolução.
final class CameraService: NSObject, ObservableObject {
    let session = AVCaptureSession()

    @Published var zoom: CGFloat = 1.0 {
        didSet { applyZoom() }
    }
    @Published var isLocked = false
    @Published var isAuthorized = false
    @Published var isRunning = false
    /// Ângulo de rotação aplicado às saídas (0 = paisagem "direita",
    /// 180 = paisagem oposta). Alimentado pelo preview; a tela de captura usa
    /// para converter o roll retrato-referenciado em roll da imagem.
    @Published var rotationAngle: CGFloat = 0

    var maxZoom: CGFloat = 10

    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var photoCompletion: ((UIImage?) -> Void)?
    private let sessionQueue = DispatchQueue(label: "toricalign.camera")
    private let frameQueue = DispatchQueue(label: "toricalign.frames")
    private let frameLock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?
    /// Último ângulo pedido (acessado só na sessionQueue). Reaplicado quando a
    /// sessão termina de configurar — a saída de foto nasce em RETRATO por
    /// padrão e o preview pode ter feito layout antes de as saídas existirem.
    private var appliedRotationAngle: CGFloat = 0
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    func requestAndStart() {
        guard !isSimulator else {
            isAuthorized = true
            isRunning = true
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isAuthorized = true
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.isAuthorized = granted
                    if granted { self?.configureAndStart() }
                }
            }
        default:
            isAuthorized = false
        }
    }

    private var configured = false

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera,
                                                           for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: camera),
                      self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    return
                }
                self.session.addInput(input)
                self.device = camera

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                }
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.setSampleBufferDelegate(self, queue: self.frameQueue)
                if self.session.canAddOutput(self.videoOutput) {
                    self.session.addOutput(self.videoOutput)
                }
                self.session.commitConfiguration()

                // As saídas acabaram de nascer (em retrato, padrão do iOS):
                // reaplica a orientação que o preview já conhece.
                self.applyRotationToOutputs()

                DispatchQueue.main.async {
                    self.maxZoom = min(camera.activeFormat.videoMaxZoomFactor, 12)
                }
                self.configured = true
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async { self.isRunning = self.session.isRunning }
        }
    }

    func stop() {
        guard !isSimulator else { return }
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
            DispatchQueue.main.async { self?.isRunning = false }
        }
    }

    private func applyZoom() {
        guard let device else { return }
        let factor = max(1, min(zoom, maxZoom))
        sessionQueue.async {
            if (try? device.lockForConfiguration()) != nil {
                device.videoZoomFactor = factor
                device.unlockForConfiguration()
            }
        }
    }

    /// Aplica o mesmo ângulo de rotação a TODAS as saídas (foto e vídeo),
    /// para que a foto de referência salva e o quadro usado pelo registro
    /// automático fiquem na mesma orientação do preview que o cirurgião vê.
    func setRotationAngle(_ angle: CGFloat) {
        DispatchQueue.main.async { [weak self] in
            if self?.rotationAngle != angle { self?.rotationAngle = angle }
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.appliedRotationAngle = angle
            self.applyRotationToOutputs()
        }
    }

    /// Deve rodar na sessionQueue.
    private func applyRotationToOutputs() {
        for output in [photoOutput as AVCaptureOutput, videoOutput] {
            if let connection = output.connection(with: .video),
               connection.isVideoRotationAngleSupported(appliedRotationAngle) {
                connection.videoRotationAngle = appliedRotationAngle
            }
        }
    }

    /// Trava/destrava foco e exposição no estado atual — essencial sob a luz
    /// coaxial do microscópio para a imagem não "pulsar".
    func toggleLock() {
        guard let device else {
            isLocked.toggle()
            return
        }
        let willLock = !isLocked
        sessionQueue.async { [weak self] in
            guard (try? device.lockForConfiguration()) != nil else { return }
            if willLock {
                if device.isFocusModeSupported(.locked) { device.focusMode = .locked }
                if device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
            } else {
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
            }
            device.unlockForConfiguration()
            DispatchQueue.main.async { self?.isLocked = willLock }
        }
    }

    func capturePhoto(completion: @escaping (UIImage?) -> Void) {
        guard !isSimulator else {
            completion(nil)
            return
        }
        // Sem conexão de vídeo ativa — permissão negada, ou disparador tocado
        // antes de a sessão terminar de configurar (a configuração roda async
        // na sessionQueue) — o AVCapturePhotoOutput aborta com exceção
        // Objective-C, que o Swift não captura. Devolve nil, o mesmo caminho
        // que a tela de captura já trata.
        guard photoOutput.connection(with: .video)?.isActive == true else {
            completion(nil)
            return
        }
        photoCompletion = completion
        let settings = AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }
}

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameLock.lock()
        latestPixelBuffer = buffer
        frameLock.unlock()
    }

    /// Último quadro de vídeo como CGImage (para o registro automático).
    func latestFrameCGImage() -> CGImage? {
        frameLock.lock()
        let buffer = latestPixelBuffer
        frameLock.unlock()
        guard let buffer else { return nil }
        let ciImage = CIImage(cvPixelBuffer: buffer)
        return Self.ciContext.createCGImage(ciImage, from: ciImage.extent)
    }
}

extension CameraService: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        var image: UIImage?
        if error == nil, let data = photo.fileDataRepresentation() {
            image = UIImage(data: data)?.normalizedUp()
        }
        DispatchQueue.main.async { [weak self] in
            self?.photoCompletion?(image)
            self?.photoCompletion = nil
        }
    }
}

extension UIImage {
    /// Redesenha a imagem com orientação .up para que as coordenadas
    /// normalizadas dos marcos anatômicos sejam estáveis.
    func normalizedUp() -> UIImage {
        if imageOrientation == .up { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
