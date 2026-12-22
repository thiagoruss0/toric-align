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
    /// Como entregar o zoom à câmera. Só existe depois de ela estar
    /// configurada; lido e escrito apenas na thread principal.
    private var sendZoomToCamera: ((CGFloat) -> Void)?
    private var photoCompletion: ((UIImage?) -> Void)?
    private let sessionQueue = DispatchQueue(label: "toricalign.camera")
    private let frameQueue = DispatchQueue(label: "toricalign.frames")
    private let frameLock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?
    /// Quando o último quadro chegou, no relógio de `CACurrentMediaTime`.
    private var latestFrameArrival: CFTimeInterval = 0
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

                let sessionQueue = self.sessionQueue
                DispatchQueue.main.async {
                    self.maxZoom = min(camera.activeFormat.videoMaxZoomFactor, 12)
                    self.cameraBecameReadyForZoom { factor in
                        sessionQueue.async {
                            if (try? camera.lockForConfiguration()) != nil {
                                camera.videoZoomFactor = factor
                                camera.unlockForConfiguration()
                            }
                        }
                    }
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
        sendZoomToCamera?(max(1, min(zoom, maxZoom)))
    }

    /// A câmera ficou pronta para receber zoom; `send` entrega o fator a ela.
    /// O zoom já escolhido é aplicado na hora: a tela de captura pede 1,5× ao
    /// abrir, antes de a câmera existir, e sem isto o pedido ficava só no
    /// mostrador, com a câmera em 1×.
    func cameraBecameReadyForZoom(_ send: @escaping (CGFloat) -> Void) {
        sendZoomToCamera = send
        applyZoom()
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
        latestFrameArrival = CACurrentMediaTime()
        frameLock.unlock()
    }

    /// Um quadro só serve ao rastreio ao vivo se chegou há pouco. Com a sessão
    /// parada ou interrompida (ligação entrando, outra tela aberta) o último
    /// quadro continua guardado, mas já não mostra o que a câmera vê. Sem
    /// `maxAge`, qualquer quadro guardado serve.
    static func isFresh(arrivedAt: CFTimeInterval, now: CFTimeInterval,
                        maxAge: TimeInterval?) -> Bool {
        guard let maxAge else { return true }
        return now - arrivedAt <= maxAge
    }

    /// Último quadro de vídeo como CGImage. Sem `maxDimension` vem em tamanho
    /// cheio (registro automático dos vasos); com ele, já reduzido para o lado
    /// maior caber nesse valor — o rastreio do limbo lê vários quadros por
    /// segundo e não precisa de mais que isso. Com `maxAge`, devolve nil se o
    /// quadro guardado for mais velho que isso.
    func latestFrameCGImage(maxDimension: CGFloat? = nil,
                            maxAge: TimeInterval? = nil) -> CGImage? {
        frameLock.lock()
        let buffer = latestPixelBuffer
        let arrival = latestFrameArrival
        frameLock.unlock()
        guard let buffer,
              Self.isFresh(arrivedAt: arrival, now: CACurrentMediaTime(), maxAge: maxAge)
        else { return nil }
        var ciImage = CIImage(cvPixelBuffer: buffer)
        let longest = max(ciImage.extent.width, ciImage.extent.height)
        if let maxDimension, maxDimension > 0, longest > maxDimension {
            // Lanczos faz a média dos pixels ao reduzir; uma redução simples
            // deixaria serrilhado, que o detector leria como textura.
            ciImage = ciImage.applyingFilter("CILanczosScaleTransform", parameters: [
                kCIInputScaleKey: maxDimension / longest,
                kCIInputAspectRatioKey: 1.0,
            ])
        }
        return Self.ciContext.createCGImage(ciImage, from: ciImage.extent.integral)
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

// MARK: quadro para o rastreio do limbo

extension CameraService {
    /// Lado maior do quadro pedido à câmera para o rastreio (pixels).
    static let trackingFrameMaxDimension: CGFloat = 480
    /// Idade máxima do quadro usado pelo rastreio (segundos). A câmera entrega
    /// um a cada ~33 ms; meio segundo sem quadro novo é câmera parada.
    static let trackingFrameMaxAge: TimeInterval = 0.5

    /// Quadro mais recente da câmera, reduzido, para o rastreio da cirurgia:
    /// tons de cinza e, se `readsVessels`, a vermelhidão dos vasos.
    func latestTrackingFrame(readsVessels: Bool) async -> TrackingFrame? {
        await Task.detached(priority: .userInitiated) { [self] in
            latestFrameCGImage(maxDimension: Self.trackingFrameMaxDimension,
                               maxAge: Self.trackingFrameMaxAge)
                .flatMap { TrackingFrame(cgImage: $0, readsVessels: readsVessels) }
        }.value
    }

    /// Quadro mais recente da câmera, reduzido e em tons de cinza, para o
    /// rastreio do limbo. Nil se a câmera não tem imagem recente. A conversão
    /// roda fora da thread principal. Usado pela captura.
    func latestTrackingFrame() async -> GrayImage? {
        await Task.detached(priority: .userInitiated) { [self] in
            latestFrameCGImage(maxDimension: Self.trackingFrameMaxDimension,
                               maxAge: Self.trackingFrameMaxAge)
                .flatMap { GrayImage(cgImage: $0, maxWidth: LimbusDetector.trackingWidth) }
        }.value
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
