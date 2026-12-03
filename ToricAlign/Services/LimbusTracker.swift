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
    /// Mesmo alvo: centro a menos de meio raio e raio parecido.
    static let sameTargetReachOfRadius = 0.5
    static let sameTargetRadiusRatio = 0.75...(1 / 0.75)
    /// Movimento por quadro, em fração do raio, abaixo do qual o olho conta
    /// como parado (4 % de um limbo de ~6 mm ≈ 0,25 mm).
    static let steadyShareOfRadius = 0.04

    private(set) var estimate: LimbusDetector.Estimate?
    private(set) var hits = 0
    private(set) var misses = 0
    private(set) var isSteady = false

    var isLocked: Bool { estimate != nil && hits >= Self.hitsToLock }

    func updated(with detection: LimbusDetector.Estimate?) -> LimbusTrackState {
        guard let detection else {
            // Sem alvo não há o que perder: o estado vazio fica como está.
            guard estimate != nil else { return self }
            guard misses + 1 < Self.missesToDrop else { return LimbusTrackState() }
            var coasting = self
            coasting.misses += 1
            coasting.isSteady = false
            return coasting
        }
        guard let current = estimate, Self.isSameTarget(current, detection) else {
            var restarted = LimbusTrackState()
            restarted.estimate = detection
            restarted.hits = 1
            return restarted
        }
        let weight = Self.smoothing
        var next = self
        next.misses = 0
        next.hits = hits + 1
        next.isSteady = Self.movement(from: current, to: detection) < Self.steadyShareOfRadius
        next.estimate = LimbusDetector.Estimate(
            centerX: current.centerX + (detection.centerX - current.centerX) * weight,
            centerY: current.centerY + (detection.centerY - current.centerY) * weight,
            radiusFraction: current.radiusFraction
                + (detection.radiusFraction - current.radiusFraction) * weight,
            aspect: detection.aspect,
            contrast: detection.contrast,
            coverage: detection.coverage)
        return next
    }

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

    /// Laço do rastreio; termina quando a tarefa que o chamou é cancelada
    /// (a tela saiu ou o rastreio foi desligado). `frames` entrega o quadro
    /// mais recente, ou nil se a câmera não tem imagem nova para mostrar.
    func run(frames: @escaping @MainActor () async -> GrayImage?) async {
        // Cada execução começa do zero: o que estava travado antes de a tela
        // sair não descreve o que a câmera vê agora.
        reset()
        var frameIndex = 0
        var lastSearchFailed = true
        while !Task.isCancelled {
            var detection: LimbusDetector.Estimate?
            if let frame = await frames() {
                let wholeFrame = lastSearchFailed || frameIndex % Self.wholeFrameEvery == 0
                let hint = wholeFrame ? nil : state.estimate
                detection = await Task.detached(priority: .userInitiated) {
                    LimbusDetector.detect(in: frame, near: hint)
                }.value
                frameIndex += 1
            }
            if Task.isCancelled { break }
            // Quadro que não veio (câmera parada ou interrompida) conta como
            // falha de detecção. Sem isso o último anel ficaria travado, em
            // verde, sobre uma imagem congelada.
            let next = state.updated(with: detection)
            if next != state { state = next }
            lastSearchFailed = detection == nil
            try? await Task.sleep(for: lastSearchFailed ? Self.searchPause : Self.pause)
        }
    }

    func reset() {
        let empty = LimbusTrackState()
        if state != empty { state = empty }
    }
}
