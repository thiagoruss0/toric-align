import Foundation
import CoreGraphics

/// O que a mão do cirurgião faz com o overlay da cirurgia: o arrasto move,
/// a pinça redimensiona, o giro de dois dedos gira.
///
/// Guarda só o que um gesto em curso precisa lembrar: o ponto, o raio e o
/// giro de onde ele partiu (padrão base + delta). Cada base é tirada de onde
/// o overlay ESTÁ no primeiro aviso do gesto. Assim o overlay nunca salta:
/// parte de onde está e anda o que os dedos andarem dali em diante.
///
/// Outras coisas mexem no overlay no meio de um gesto: o zoom do app, o
/// rastreio do olho, o Auto, os botões de ajuste fino. Os dedos podem estar
/// parados no vidro nessa hora, sem mandar aviso nenhum. Por isso a mão
/// guarda também como ela mesma deixou o overlay no último aviso: se no
/// aviso seguinte ele chega diferente, foi outra coisa que o mexeu, e as
/// bases são refeitas a partir de onde ele está. Ninguém precisa avisar a
/// mão; ela vê sozinha.
///
/// Os avisos de gesto vêm de `HandTouches`; aqui fica o que cada um faz com
/// o overlay. Valor imutável: cada aviso devolve uma mão nova.
struct OverlayHandGestures: Equatable {
    /// Arrasto maior que isto, com o olho rastreado, ganha o lembrete de
    /// que a posição é automática (pontos).
    static let trackedDragHintDistance: CGFloat = 24
    /// Dois giros a menos disto um do outro são o mesmo giro (graus). Só
    /// absorve o arredondamento de quem guarda o giro entre −180° e 180°.
    private static let sameRotationToleranceDeg = 1e-6
    /// Giro de dois dedos maior que isto, com o giro do olho rastreado, ganha o
    /// lembrete de que o eixo é automático (graus).
    static let trackedTwistHintDeg = 5.0

    /// Centro do overlay no começo do arrasto, descontado o que o dedo já
    /// tinha andado.
    private var dragBase: CGPoint?

    /// De onde a pinça partiu: o overlay como estava no primeiro aviso dela
    /// (o raio, e também o tamanho de referência do rastreio, para a pinça
    /// poder ser desfeita por inteiro), e o quanto os dedos já tinham aberto
    /// ou fechado nesse aviso.
    private struct PinchBase: Equatable {
        let placement: SurgeryOverlayPlacement
        let magnification: CGFloat

        var radius: CGFloat { placement.radius }
    }

    private var pinchBase: PinchBase?
    /// A pinça em curso teve um aviso com o rastreio dono do tamanho: fica
    /// sem efeito até os dedos saírem, mesmo que o rastreio perca o olho no
    /// meio. Senão ela voltava a valer com os dedos já abertos, e trocava o
    /// tamanho com que o rastreio é comparado sem o cirurgião ter pedido.
    private var isPinchOffUntilItEnds = false
    /// Giro do overlay no começo do giro de dois dedos, descontado o que os
    /// dedos já tinham girado.
    private var twistBaseDeg: Double?
    /// O giro que o overlay tinha quando `twistBaseDeg` foi tirada: é para
    /// ele que o overlay volta se o giro for desfeito.
    private var rotationBeforeTwistDeg: Double?

    /// O giro em curso teve um aviso com o rastreio dono do eixo: fica sem efeito
    /// até os dedos saírem, pela mesma razão que a pinça.
    private var isTwistOffUntilItEnds = false
    /// Quanto os dedos já giraram sem efeito nesse giro.
    private var ignoredTwistDeg = 0.0

    /// O círculo do overlay como a mão o deixou no último aviso de arrasto
    /// ou de pinça.
    private var circleLeftByHand: LimbusOnScreen?
    /// O giro do overlay como a mão o deixou no último aviso de giro.
    private var rotationLeftByHandDeg: Double?

    /// Um giro de propósito não agiu porque o eixo é do rastreio: ao acabar, a
    /// tela deve dizer isso.
    var remindsTrackedRotation: Bool { abs(ignoredTwistDeg) > Self.trackedTwistHintDeg }
    /// Há um giro de dois dedos em curso.
    var isTwisting: Bool { twistBaseDeg != nil }

    // MARK: arrasto

    /// Um aviso do arrasto. `translation` é quanto o dedo andou desde o
    /// começo do gesto. Com o olho rastreado a posição é do rastreio, e o
    /// arrasto não move.
    func dragging(_ placement: SurgeryOverlayPlacement, translation: CGSize,
                  trackerOwnsPlacement: Bool)
        -> (hand: OverlayHandGestures, placement: SurgeryOverlayPlacement) {
        var next = startingAgainIfOthersMoved(placement)
        guard !trackerOwnsPlacement else {
            next.dragBase = nil
            return (next, placement)
        }
        let base = next.dragBase ?? CGPoint(x: placement.center.x - translation.width,
                                            y: placement.center.y - translation.height)
        let moved = placement.moved(to: CGPoint(x: base.x + translation.width,
                                                y: base.y + translation.height))
        next.dragBase = base
        next.circleLeftByHand = moved.circle
        return (next, moved)
    }

    /// O arrasto acabou. `remindsTrackedPlacement` diz se a tela deve
    /// lembrar que a posição é do rastreio: só depois de um arrasto longo o
    /// bastante para ter sido de propósito, com o olho rastreado.
    func afterDragEnded(translation: CGSize, trackerOwnsPlacement: Bool)
        -> (hand: OverlayHandGestures, remindsTrackedPlacement: Bool) {
        let distance = hypot(translation.width, translation.height)
        var next = self
        next.dragBase = nil
        return (next, trackerOwnsPlacement && distance > Self.trackedDragHintDistance)
    }

    // MARK: pinça

    /// Um aviso da pinça. `magnification` é o quanto os dedos já abriram
    /// (maior que 1) ou fecharam desde o começo do gesto. Com o olho
    /// rastreado o tamanho é do rastreio, e a pinça não mexe: nem neste
    /// aviso nem nos seguintes, até os dedos saírem.
    func pinching(_ placement: SurgeryOverlayPlacement, magnification: CGFloat,
                  trackerOwnsPlacement: Bool)
        -> (hand: OverlayHandGestures, placement: SurgeryOverlayPlacement) {
        var next = startingAgainIfOthersMoved(placement)
        if trackerOwnsPlacement { next.isPinchOffUntilItEnds = true }
        guard !next.isPinchOffUntilItEnds, magnification > 0 else {
            next.pinchBase = nil
            return (next, placement)
        }
        // A base é o raio que o overlay TEM no primeiro aviso, e daí em
        // diante conta só o que os dedos abrirem ou fecharem além do que já
        // tinham nesse aviso. É desse raio que saem os limites da mão (ver
        // `SurgeryOverlayPlacement.resizedByHand`): calculá-lo para trás, a
        // partir do que os dedos já abriram, dava um raio que o overlay
        // nunca teve, e um anel menor que o mínimo saltava no primeiro aviso.
        let base = next.pinchBase
            ?? PinchBase(placement: placement, magnification: magnification)
        let resized = placement.resizedByHand(from: base.radius,
                                              magnification: magnification / base.magnification)
        next.pinchBase = base
        next.circleLeftByHand = resized.circle
        return (next, resized)
    }

    /// A pinça era resto de um giro: o overlay volta a ser o que era quando
    /// ela partiu, com o raio e o tamanho de referência do rastreio. Se
    /// outra coisa mexeu no círculo depois do último aviso, ou se o tamanho
    /// é do rastreio, não há o que desfazer. Os dedos continuam no vidro: o
    /// que vale "até os dedos saírem" segue valendo.
    func undoingPinch(_ placement: SurgeryOverlayPlacement, trackerOwnsPlacement: Bool)
        -> (hand: OverlayHandGestures, placement: SurgeryOverlayPlacement) {
        var next = startingAgainIfOthersMoved(placement)
        let base = next.pinchBase
        next.pinchBase = nil
        guard let base, !trackerOwnsPlacement else { return (next, placement) }
        next.circleLeftByHand = base.placement.circle
        return (next, base.placement)
    }

    func afterPinchEnded() -> OverlayHandGestures {
        var next = self
        next.pinchBase = nil
        next.isPinchOffUntilItEnds = false
        return next
    }

    /// A mão como fica ao ver o overlay: se o círculo não é o que ela deixou
    /// no último aviso, outra coisa o mexeu (o zoom, o rastreio), e o
    /// arrasto e a pinça recomeçam de onde ele está.
    private func startingAgainIfOthersMoved(_ placement: SurgeryOverlayPlacement)
        -> OverlayHandGestures {
        guard circleLeftByHand != placement.circle else { return self }
        var next = self
        next.dragBase = nil
        next.pinchBase = nil
        return next
    }

    // MARK: giro

    /// Um aviso do giro de dois dedos. `rotationDeg` é o giro anatômico que
    /// o overlay tem agora (anti-horário positivo), e `gestureDeg`, quanto
    /// os dedos giraram na tela desde o começo do gesto (horário positivo).
    /// Devolve o giro novo do overlay, sem normalizar: girar os dedos no
    /// sentido horário diminui o giro anatômico.
    ///
    /// Se o giro que chega não é o que a mão deixou no último aviso, outra
    /// coisa o mudou no meio do gesto (o Auto, um botão de ajuste fino), e a
    /// mão segue a partir dele em vez de desfazê-lo.
    ///
    /// Com o olho rastreado e o giro medido o eixo é do rastreio, e os dedos não
    /// giram: nem neste aviso nem nos seguintes, até saírem.
    func twisting(from rotationDeg: Double, gestureDeg: Double,
                  trackerOwnsRotation: Bool = false)
        -> (hand: OverlayHandGestures, rotationDeg: Double) {
        if trackerOwnsRotation || isTwistOffUntilItEnds {
            var ignoring = withoutTwistBase()
            ignoring.isTwistOffUntilItEnds = true
            ignoring.ignoredTwistDeg = gestureDeg
            return (ignoring, rotationDeg)
        }
        let othersChangedIt = rotationLeftByHandDeg.map {
            !Self.isSameRotation($0, rotationDeg)
        } ?? true
        let keptBase = othersChangedIt ? nil : twistBaseDeg
        let base = keptBase ?? rotationDeg + gestureDeg
        var next = self
        next.twistBaseDeg = base
        if keptBase == nil { next.rotationBeforeTwistDeg = rotationDeg }
        next.rotationLeftByHandDeg = base - gestureDeg
        return (next, base - gestureDeg)
    }

    /// O giro era resto de uma pinça: o overlay volta ao giro de onde a mão
    /// partiu. Se outra coisa mudou o giro depois do último aviso (o Auto,
    /// um botão de ajuste fino), fica o que ela deixou. Os dedos continuam
    /// no vidro.
    func undoingTwist(from rotationDeg: Double)
        -> (hand: OverlayHandGestures, rotationDeg: Double) {
        let handLeftIt = rotationLeftByHandDeg.map { Self.isSameRotation($0, rotationDeg) } ?? false
        let restored = handLeftIt ? rotationBeforeTwistDeg ?? rotationDeg : rotationDeg
        var next = withoutTwistBase()
        next.ignoredTwistDeg = 0
        return (next, restored)
    }

    func afterTwistEnded() -> OverlayHandGestures {
        var next = withoutTwistBase()
        next.isTwistOffUntilItEnds = false
        next.ignoredTwistDeg = 0
        return next
    }

    private func withoutTwistBase() -> OverlayHandGestures {
        var next = self
        next.twistBaseDeg = nil
        next.rotationBeforeTwistDeg = nil
        next.rotationLeftByHandDeg = nil
        return next
    }

    /// Dois giros são o mesmo se diferem de voltas inteiras: a tela guarda o
    /// giro entre −180° e 180°, e a mão o devolve sem esse corte.
    private static func isSameRotation(_ first: Double, _ second: Double) -> Bool {
        let difference = first - second
        let withoutFullTurns = difference - 360 * (difference / 360).rounded()
        return abs(withoutFullTurns) < sameRotationToleranceDeg
    }
}
