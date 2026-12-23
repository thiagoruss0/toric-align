import Foundation
import SwiftUI

/// O que o rastreio sabe entre um quadro e o seguinte: onde o limbo está
/// (suavizado), se já dá para confiar ("travado") e se o olho está parado.
/// Valor imutável: cada quadro produz um estado novo.
struct LimbusTrackState: Equatable {
    /// Detecções seguidas do mesmo alvo para travar; falhas seguidas para soltar.
    /// Duas falhas equivalem a uma piscada e não soltam a trava.
    static let hitsToLock = 2
    static let missesToDrop = 3
    /// Peso da medida nova na média (0,5 = metade nova, metade anterior).
    static let smoothing = 0.5
    /// Mesmo alvo: centro a menos de meio raio e raio parecido. A faixa do
    /// raio deixa de fora a pupila mais dilatada (0,77 do limbo): se ela
    /// contasse como o mesmo alvo, a média levaria o anel do limbo para a
    /// pupila aos poucos. A tela de cirurgia usa a mesma faixa para decidir
    /// se a trava pode levar o overlay (`TrackedPlacementGate`).
    static let sameTargetReachOfRadius = 0.5
    static let sameTargetRadiusRatio = 0.8...1.25
    /// Movimento por quadro, em fração do raio, abaixo do qual o olho conta
    /// como parado (4 % de um limbo de ~6 mm ≈ 0,25 mm).
    static let steadyShareOfRadius = 0.04

    private(set) var estimate: LimbusDetector.Estimate?
    private(set) var hits = 0
    private(set) var misses = 0
    private(set) var isSteady = false
    /// Quanto o olho está girado em relação à foto.
    private(set) var rotation = EyeRotationTrack()

    var isLocked: Bool { estimate != nil && hits >= Self.hitsToLock }

    func updated(with detection: LimbusDetector.Estimate?) -> LimbusTrackState {
        guard let detection else {
            // Sem alvo não há o que perder: o estado vazio fica como está.
            guard estimate != nil else { return self }
            guard misses + 1 < Self.missesToDrop else { return LimbusTrackState() }
            var coasting = self
            coasting.misses += 1
            coasting.isSteady = false
            coasting.rotation = rotation.updated(with: nil)
            return coasting
        }
        guard let current = estimate, Self.isSameTarget(current, detection) else {
            var restarted = LimbusTrackState()
            restarted.estimate = detection
            restarted.hits = 1
            restarted.rotation = EyeRotationTrack().updated(with: detection.vesselMatch)
            return restarted
        }
        let weight = Self.smoothing
        var next = self
        next.misses = 0
        next.hits = hits + 1
        next.rotation = rotation.updated(with: detection.vesselMatch)
        next.isSteady = Self.movement(from: current, to: detection) < Self.steadyShareOfRadius
        next.estimate = LimbusDetector.Estimate(
            centerX: current.centerX + (detection.centerX - current.centerX) * weight,
            centerY: current.centerY + (detection.centerY - current.centerY) * weight,
            radiusFraction: current.radiusFraction
                + (detection.radiusFraction - current.radiusFraction) * weight,
            aspect: detection.aspect,
            contrast: detection.contrast,
            coverage: detection.coverage,
            vesselMatch: detection.vesselMatch)
        return next
    }

    /// O mesmo estado depois de o zoom digital da câmera mudar. O zoom amplia
    /// o quadro a partir do centro, então o que o rastreio guardava passa a
    /// estar mais longe do centro e maior, na mesma proporção. Sem isto o
    /// rastreio compararia a leitura nova com o tamanho antigo e tomaria a
    /// pupila ampliada pelo mesmo alvo que o limbo de antes. A contagem de
    /// acertos fica como está: mudar o zoom não solta a trava. Uma razão que
    /// não é positiva não muda nada.
    func rescaled(byZoomRatio ratio: Double) -> LimbusTrackState {
        guard ratio > 0, let current = estimate else { return self }
        var next = self
        next.estimate = LimbusDetector.Estimate(
            centerX: Self.frameCenter + (current.centerX - Self.frameCenter) * ratio,
            centerY: Self.frameCenter + (current.centerY - Self.frameCenter) * ratio,
            radiusFraction: current.radiusFraction * ratio,
            aspect: current.aspect,
            contrast: current.contrast,
            coverage: current.coverage,
            vesselMatch: current.vesselMatch)
        return next
    }

    /// Centro do quadro, nas frações 0–1 em que o detector mede.
    private static let frameCenter = 0.5

    /// Quanto o limbo mudou entre duas medidas, em fração do raio: o maior
    /// entre o deslocamento do centro e a mudança do raio.
    private static func movement(from old: LimbusDetector.Estimate,
                                 to new: LimbusDetector.Estimate) -> Double {
        guard old.radiusFraction > 0, new.aspect > 0 else { return .infinity }
        // centerY é fração da ALTURA; dividir pela proporção leva à mesma
        // unidade do X e do raio (fração da largura).
        let shift = hypot(new.centerX - old.centerX, (new.centerY - old.centerY) / new.aspect)
        let resize = abs(new.radiusFraction - old.radiusFraction)
        return max(shift, resize) / old.radiusFraction
    }

    private static func isSameTarget(_ old: LimbusDetector.Estimate,
                                     _ new: LimbusDetector.Estimate) -> Bool {
        guard old.radiusFraction > 0, new.aspect > 0 else { return false }
        let shift = hypot(new.centerX - old.centerX, (new.centerY - old.centerY) / new.aspect)
        return shift < sameTargetReachOfRadius * old.radiusFraction
            && sameTargetRadiusRatio.contains(new.radiusFraction / old.radiusFraction)
    }
}

/// Roda o detector do limbo sobre o vídeo, um quadro depois do outro, e
/// publica o estado para a tela desenhar o anel de graus no lugar do olho.
@MainActor
final class LimbusTracker: ObservableObject {
    @Published private(set) var state = LimbusTrackState()

    /// A cada tantos quadros a busca volta a olhar o quadro inteiro, em vez
    /// de só a vizinhança do quadro anterior — para não ficar presa num alvo
    /// errado (a pupila, por exemplo). A busca inteira custa bem mais que a
    /// de vizinhança, por isso é rara: a cada ~3 s.
    private static let wholeFrameEvery = 20
    private static let pause: Duration = .milliseconds(90)
    /// Sem olho à vista não há pressa: a busca no quadro inteiro é a parte
    /// cara, e repeti-la sem folga só esquentaria o aparelho.
    private static let searchPause: Duration = .milliseconds(400)

    /// O que a tela faz com um quadro: a leitura, a partir da estimativa que o
    /// rastreio guarda. O terceiro valor pede a busca no quadro inteiro.
    typealias Read<Frame> = @Sendable (Frame, LimbusDetector.Estimate?, Bool) -> LimbusReading

    /// Rastreio só pela borda, com o que o detector achar melhor.
    func run(frames: @escaping @MainActor () async -> GrayImage?) async {
        await run(frames: frames, reader: {
            { frame, previous, wholeFrame in
                LimbusReading(estimate: LimbusDetector.detect(in: frame, near: wholeFrame ? nil : previous),
                              correlation: nil)
            }
        })
    }

    /// Laço do rastreio; termina quando a tarefa que o chamou é cancelada
    /// (a tela saiu ou o rastreio foi desligado). `frames` entrega o quadro
    /// mais recente, ou nil se a câmera não tem imagem nova para mostrar.
    ///
    /// `reader` é pedido de novo a cada quadro, na fila principal, para a
    /// leitura saber onde o anel está agora; ela mesma roda fora dessa fila.
    /// `onReading` recebe cada quadro lido, a leitura (já contada no estado) e
    /// quanto ela demorou, em ms.
    func run<Frame: Sendable>(frames: @escaping @MainActor () async -> Frame?,
                              reader: @escaping @MainActor () -> Read<Frame>,
                              onReading: (@MainActor (Frame, LimbusReading, Int) -> Void)? = nil) async {
        // Cada execução começa do zero: o que estava travado antes de a tela
        // sair não descreve o que a câmera vê agora.
        reset()
        var frameIndex = 0
        var lastSearchFailed = true
        while !Task.isCancelled {
            let zoomChangesAtStart = zoomChanges
            var readFrame: (frame: Frame, reading: LimbusReading)?
            var elapsedMs = 0
            if let frame = await frames() {
                let wholeFrame = lastSearchFailed || frameIndex % Self.wholeFrameEvery == 0
                let read = reader()
                let previous = state.estimate
                let startedAt = ProcessInfo.processInfo.systemUptime
                let reading = await Task.detached(priority: .userInitiated) {
                    read(frame, previous, wholeFrame)
                }.value
                elapsedMs = Int(((ProcessInfo.processInfo.systemUptime - startedAt) * 1000).rounded())
                readFrame = (frame, reading)
                frameIndex += 1
            }
            if Task.isCancelled { break }
            // O zoom mudou enquanto este quadro era lido: a medida está na
            // escala antiga, e a estimativa já foi para a nova. Misturar as
            // duas puxaria o anel de volta a cada leitura. A medida vai fora
            // sem contar como falha, e o laço lê outro quadro. (Um quadro que
            // a câmera capturou logo antes de aplicar o zoom ainda pode
            // entrar na leitura seguinte; o erro é de um passo do controle e
            // some na leitura depois dela.)
            guard zoomChanges == zoomChangesAtStart else {
                try? await Task.sleep(for: Self.pause)
                continue
            }
            // Quadro que não veio (câmera parada ou interrompida) conta como
            // falha de detecção. Sem isso o último anel ficaria travado, em
            // verde, sobre uma imagem congelada.
            let next = state.updated(with: readFrame?.reading.estimate)
            if next != state { state = next }
            if let readFrame { onReading?(readFrame.frame, readFrame.reading, elapsedMs) }
            lastSearchFailed = readFrame?.reading.estimate == nil
            try? await Task.sleep(for: lastSearchFailed ? Self.searchPause : Self.pause)
        }
    }

    func reset() {
        let empty = LimbusTrackState()
        if state != empty { state = empty }
    }

    /// O zoom digital da câmera mudou: o que estava travado continua
    /// travado, agora no tamanho e na posição que tem no quadro ampliado.
    func zoomChanged(byRatio ratio: Double) {
        zoomChanges += 1
        let next = state.rescaled(byZoomRatio: ratio)
        if next != state { state = next }
    }

    /// Quantas vezes o zoom mudou. O laço compara o valor de antes e de
    /// depois de ler um quadro para saber se a medida ainda vale.
    private var zoomChanges = 0
}
