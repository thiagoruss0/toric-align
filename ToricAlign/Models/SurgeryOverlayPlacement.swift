import Foundation
import CoreGraphics

/// Onde o overlay da cirurgia está, e quem o pode mover.
///
/// Junta o círculo do overlay com a porta do rastreio
/// (`TrackedPlacementGate`), porque tudo o que mexe num mexe no outro: a mão
/// do cirurgião, o zoom do app e as leituras do rastreio. Valor imutável:
/// cada acontecimento devolve uma posição nova, e a tela só desenha.
struct SurgeryOverlayPlacement: Equatable {
    /// Faixa do raio no ajuste por pinça (pontos). O teto é também o maior
    /// raio que a tela desenha: acima dele o limbo é maior que a tela
    /// inteira, e o anel custaria uma superfície de desenho enorme.
    static let handRadiusRange: ClosedRange<CGFloat> = 40...600

    /// Centro e raio VERDADEIROS do overlay. O zoom os leva sem limite, para
    /// a volta do zoom devolver exatamente o tamanho de antes.
    private(set) var circle: LimbusOnScreen
    private(set) var gate: TrackedPlacementGate

    init(center: CGPoint, radius: CGFloat) {
        self.init(circle: LimbusOnScreen(center: center, radius: radius),
                  gate: TrackedPlacementGate())
    }

    private init(circle: LimbusOnScreen, gate: TrackedPlacementGate) {
        self.circle = circle
        self.gate = gate
    }

    var center: CGPoint { circle.center }
    /// Raio verdadeiro: o que o Auto lê e o que o zoom leva.
    var radius: CGFloat { circle.radius }
    /// Raio com que o anel, os eixos e a foto são desenhados.
    var drawnRadius: CGFloat { min(circle.radius, Self.handRadiusRange.upperBound) }
    /// O limbo está maior do que a tela desenha: o anel aparece menor que
    /// ele, e a tela tem de avisar.
    var isLargerThanDrawn: Bool { circle.radius > Self.handRadiusRange.upperBound }

    /// A trava atual do rastreio leva o overlay.
    var followsLock: Bool { gate.followsLock }
    /// O tamanho do limbo na tela, se alguém de confiança já o definiu.
    var knownRadius: CGFloat? { gate.knownRadius }
    /// Há um círculo retido à espera do cirurgião.
    var isHolding: Bool { gate.isHolding }

    /// O cirurgião arrastou o overlay.
    func moved(to center: CGPoint) -> SurgeryOverlayPlacement {
        SurgeryOverlayPlacement(circle: LimbusOnScreen(center: center, radius: circle.radius),
                                gate: gate)
    }

    /// A pinça do cirurgião, num ponto do gesto: `start` é o raio que o
    /// overlay tinha quando a pinça começou, e `magnification` o quanto os
    /// dedos já abriram ou fecharam desde então. O resultado passa a ser o
    /// tamanho de referência da porta.
    ///
    /// A mão trabalha dentro da faixa dela. Fora da faixa só o zoom leva, e
    /// então valem duas regras, para um giro de dois dedos (que sempre traz
    /// um pouco de pinça) não estragar o tamanho verdadeiro:
    /// - anel maior do que a tela desenha: a pinça não mexe. O anel aparece
    ///   menor do que é, e a mão mudaria um tamanho que ninguém está vendo;
    /// - anel menor que o mínimo: a mão pode aumentá-lo, e não o deixa menor
    ///   do que estava no começo do gesto.
    /// O limite sai do começo do gesto, e não do raio de agora: tirado do
    /// raio de agora, cada vaivém dos dedos apertava a faixa um pouco mais.
    func resizedByHand(from start: CGFloat, magnification: CGFloat) -> SurgeryOverlayPlacement {
        guard start > 0, magnification > 0, !isLargerThanDrawn else { return self }
        let range = Self.handRadiusRange
        let lowest = min(range.lowerBound, start)
        let radius = min(max(start * magnification, lowest), range.upperBound)
        return SurgeryOverlayPlacement(
            circle: LimbusOnScreen(center: circle.center, radius: radius),
            gate: gate.afterManualResize(to: radius))
    }

    /// O zoom digital mudou: o overlay cresce a partir do centro da tela, e o
    /// tamanho de referência da porta vai junto.
    func zoomed(byRatio ratio: CGFloat, around viewCenter: CGPoint) -> SurgeryOverlayPlacement {
        guard ratio > 0 else { return self }
        return SurgeryOverlayPlacement(
            circle: circle.rescaled(byZoomRatio: ratio, around: viewCenter),
            gate: gate.rescaled(byZoomRatio: ratio))
    }

    /// Um passo do controle de zoom: a posição nova do overlay e a razão que
    /// o rastreio tem de receber junto.
    struct ZoomStep: Equatable {
        let placement: SurgeryOverlayPlacement
        let ratio: CGFloat
    }

    /// O zoom do aparelho foi de `old` para `new` numa tela de tamanho
    /// `viewSize`. A imagem cresce a partir do meio da tela, na razão do zoom
    /// novo sobre o antigo, e o overlay vai junto. Sem zoom válido, ou antes
    /// de a tela ter tamanho, não há passo nenhum.
    func afterZoomChange(from old: CGFloat, to new: CGFloat, in viewSize: CGSize) -> ZoomStep? {
        guard old > 0, new > 0, viewSize.width > 0, viewSize.height > 0 else { return nil }
        let ratio = new / old
        let viewCenter = CGPoint(x: viewSize.width / 2, y: viewSize.height / 2)
        return ZoomStep(placement: zoomed(byRatio: ratio, around: viewCenter), ratio: ratio)
    }

    /// O estado atual do rastreio, visto agora. `tracked` é o círculo travado
    /// em pontos da tela (nil sem trava, ou com o rastreio desligado). O
    /// overlay só vai para ele se a porta deixar.
    ///
    /// É o único caminho do rastreio até o overlay. A tela o chama a cada
    /// leitura nova e também quando ela mesma muda (tamanho, giro de 180°) e
    /// o mesmo olho passa a estar noutro ponto: assim nenhum círculo chega ao
    /// overlay sem a porta conferir o tamanho dele antes.
    func afterTrackerReading(_ state: LimbusTrackState,
                             tracked: LimbusOnScreen?) -> SurgeryOverlayPlacement {
        SurgeryOverlayPlacement(circle: circle, gate: gate.updated(to: state, tracked: tracked))
            .following(tracked)
    }

    /// O mesmo overlay, posto sobre o círculo rastreado se a porta o segue.
    private func following(_ tracked: LimbusOnScreen?) -> SurgeryOverlayPlacement {
        guard gate.followsLock, let tracked else { return self }
        return SurgeryOverlayPlacement(circle: tracked, gate: gate)
    }

    /// "Usar círculo": o cirurgião conferiu o círculo retido e é o limbo.
    /// Sem nada retido não faz nada.
    func acceptingHeldCircle(_ tracked: LimbusOnScreen?) -> SurgeryOverlayPlacement {
        guard gate.isHolding, let tracked else { return self }
        return SurgeryOverlayPlacement(circle: circle,
                                       gate: gate.acceptingHeldLock(ofRadius: tracked.radius))
            .following(tracked)
    }
}
