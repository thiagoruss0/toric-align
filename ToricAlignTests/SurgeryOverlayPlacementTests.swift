import XCTest
@testable import ToricAlign

/// Cirurgia: onde o overlay fica depois de cada coisa que pode movê-lo (a
/// mão, o zoom do app, as leituras do rastreio). É a conta que a tela roda;
/// ela só desenha o resultado.
///
/// Como nos outros testes do rastreio, as leituras aqui são fabricadas.
/// Provam a regra; nenhum prova o comportamento num olho de verdade.
final class SurgeryOverlayPlacementTests: XCTestCase {

    private let viewSize = CGSize(width: 800, height: 600)
    private let viewCenter = CGPoint(x: 400, y: 300)
    /// Limbo de 0,2 da largura: 160 pt de raio nesta tela.
    private let limbusRadius = 0.2
    private let limbusRadiusOnScreen: CGFloat = 160

    private func estimate(radius: Double, x: Double = 0.5) -> LimbusDetector.Estimate {
        LimbusDetector.Estimate(centerX: x, centerY: 0.5, radiusFraction: radius,
                                aspect: 4.0 / 3.0, contrast: 0.4, coverage: 1)
    }

    /// Faz o papel da tela: guarda o estado do rastreio e a posição do
    /// overlay, e passa cada leitura nova pela mesma conta que a tela usa.
    private struct Screen {
        let viewSize: CGSize
        var tracking = LimbusTrackState()
        var placement: SurgeryOverlayPlacement

        mutating func read(_ detection: LimbusDetector.Estimate?) {
            let next = tracking.updated(with: detection)
            placement = placement.afterTrackerReading(
                next, tracked: next.limbusOnScreen(viewSize: viewSize, flip180: false))
            tracking = next
        }

        mutating func loseTheEye() {
            for _ in 0..<LimbusTrackState.missesToDrop { read(nil) }
        }

        var trackedCircle: LimbusOnScreen? {
            tracking.limbusOnScreen(viewSize: viewSize, flip180: false)
        }
    }

    private func newScreen() -> Screen {
        Screen(viewSize: viewSize,
               placement: SurgeryOverlayPlacement(center: viewCenter, radius: 120))
    }

    /// Tela em que o cirurgião pôs o anel no tamanho do limbo (160 pt).
    private func screenSizedByHand() -> Screen {
        var screen = newScreen()
        screen.placement = screen.placement.resizedByHand(
            from: screen.placement.radius,
            magnification: limbusRadiusOnScreen / screen.placement.radius)
        return screen
    }

    /// Tela com o overlay já seguindo o limbo (160 pt de raio).
    private func screenFollowingTheLimbus() -> Screen {
        var screen = screenSizedByHand()
        screen.read(estimate(radius: limbusRadius))
        screen.read(estimate(radius: limbusRadius))
        return screen
    }

    // MARK: rastreio

    /// Sem tamanho posto pelo cirurgião e sem os vasos para confirmar, a
    /// primeira trava pode ser a pupila: o anel não sai do lugar.
    func testTheFirstLockDoesNotMoveARingNobodySized() throws {
        var screen = newScreen()
        screen.read(estimate(radius: limbusRadius * 0.7, x: 0.6))
        screen.read(estimate(radius: limbusRadius * 0.7, x: 0.6))
        XCTAssertTrue(screen.placement.isHolding)
        XCTAssertEqual(screen.placement.circle, newScreen().placement.circle)
    }

    /// Confirmado pelos vasos, o limbo leva o anel na hora, do tamanho que for.
    func testALimbusConfirmedByTheVesselsTakesTheRingAtOnce() {
        var screen = newScreen()
        var reading = estimate(radius: limbusRadius * 1.5, x: 0.6)
        reading.vesselMatch = .init(correlation: 0.9, rotationDeg: 0)
        screen.read(reading)
        screen.read(reading)
        XCTAssertTrue(screen.placement.followsLock)
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen * 1.5, accuracy: 1e-6)
    }

    func testTheOverlayGoesToTheEyeOnTheFirstLock() {
        var screen = screenSizedByHand()
        screen.read(estimate(radius: limbusRadius, x: 0.6))
        XCTAssertEqual(screen.placement.center, viewCenter, "uma leitura só ainda não trava")

        screen.read(estimate(radius: limbusRadius, x: 0.6))
        XCTAssertTrue(screen.placement.followsLock)
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)
        XCTAssertEqual(screen.placement.center.x, 0.6 * 800, accuracy: 1e-6)
    }

    func testTheOverlayFollowsTheEyeAsItMoves() {
        var screen = screenFollowingTheLimbus()
        screen.read(estimate(radius: limbusRadius, x: 0.54))
        XCTAssertEqual(screen.placement.center.x, 0.52 * 800, accuracy: 1e-6,
                       "metade do caminho: o rastreio suaviza cada leitura")
    }

    /// O achado da segunda leitura do código: a pupila mais dilatada (0,77 do
    /// limbo) aparece no lugar do limbo. O overlay não pode encolher nem um
    /// ponto sem o cirurgião.
    func testADilatedPupilInPlaceOfTheLimbusNeverShrinksTheOverlay() {
        var screen = screenFollowingTheLimbus()
        for _ in 0..<8 {
            screen.read(estimate(radius: limbusRadius * 0.77))
            XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)
        }
        XCTAssertTrue(screen.placement.isHolding)
        XCTAssertFalse(screen.placement.followsLock)
    }

    /// Círculos encadeados, cada um pouco menor que o anterior, que o
    /// rastreio toma pelo mesmo alvo. O overlay acompanha só até a beira da
    /// faixa aceita em torno do tamanho de referência, e aí espera.
    func testAChainOfSlightlySmallerCirclesStopsAtTheEdgeOfTheAcceptedSize() {
        var screen = screenFollowingTheLimbus()
        let lowestAccepted = limbusRadiusOnScreen * CGFloat(TrackedPlacementGate.acceptedSizeRatio.lowerBound)
        for share in [0.84, 0.84, 0.84, 0.70, 0.70, 0.70, 0.60, 0.60, 0.60] {
            screen.read(estimate(radius: limbusRadius * share))
            XCTAssertGreaterThanOrEqual(screen.placement.radius, lowestAccepted - 1e-6,
                                        "leitura de \(share) do limbo")
        }
        XCTAssertTrue(screen.placement.isHolding)
    }

    func testAHeldCircleMovesTheOverlayOnlyWhenTheSurgeonAcceptsIt() throws {
        var screen = screenFollowingTheLimbus()
        let before = screen.placement
        screen.loseTheEye()
        screen.read(estimate(radius: limbusRadius * 0.65, x: 0.55))
        screen.read(estimate(radius: limbusRadius * 0.65, x: 0.55))

        XCTAssertTrue(screen.placement.isHolding)
        XCTAssertEqual(screen.placement.center, before.center)
        XCTAssertEqual(screen.placement.radius, before.radius)

        let held = try XCTUnwrap(screen.trackedCircle)
        screen.placement = screen.placement.acceptingHeldCircle(held)
        XCTAssertTrue(screen.placement.followsLock)
        XCTAssertEqual(screen.placement.center, held.center)
        XCTAssertEqual(screen.placement.radius, held.radius)

        // O círculo aceito é a referência nova: as leituras seguintes seguem.
        screen.read(estimate(radius: limbusRadius * 0.65, x: 0.55))
        XCTAssertTrue(screen.placement.followsLock)
    }

    func testAcceptingWithNothingHeldLeavesTheOverlayAlone() {
        let screen = screenFollowingTheLimbus()
        XCTAssertEqual(screen.placement.acceptingHeldCircle(nil), screen.placement)
        let elsewhere = LimbusOnScreen(center: CGPoint(x: 100, y: 100), radius: 300)
        XCTAssertEqual(newScreen().placement.acceptingHeldCircle(elsewhere), newScreen().placement,
                       "sem nada retido, o botão não existe e a conta não move nada")
    }

    /// Com a trava retida o overlay é da mão; a mesma tela muda (giro de
    /// 180°) e o overlay não vai atrás do círculo retido.
    func testAScreenChangeDoesNotPullTheOverlayToAHeldCircle() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()
        screen.read(estimate(radius: limbusRadius * 0.65, x: 0.6))
        screen.read(estimate(radius: limbusRadius * 0.65, x: 0.6))
        let held = screen.placement
        XCTAssertTrue(held.isHolding)

        let turned = screen.tracking.limbusOnScreen(viewSize: viewSize, flip180: true)
        XCTAssertNotEqual(turned, screen.trackedCircle, "girada, a pupila aparece do outro lado")
        XCTAssertEqual(held.afterTrackerReading(screen.tracking, tracked: turned), held)
    }

    /// A tela gira 180° e o overlay acompanha o olho, que passou para o outro
    /// lado. O estado do rastreio é o mesmo; só o lugar na tela mudou.
    func testAScreenChangeTakesAFollowedOverlayToWhereTheEyeNowIs() throws {
        var screen = screenSizedByHand()
        screen.read(estimate(radius: limbusRadius, x: 0.6))
        screen.read(estimate(radius: limbusRadius, x: 0.6))
        XCTAssertEqual(screen.placement.center.x, 480, accuracy: 1e-6)

        let turned = try XCTUnwrap(screen.tracking.limbusOnScreen(viewSize: viewSize, flip180: true))
        let after = screen.placement.afterTrackerReading(screen.tracking, tracked: turned)
        XCTAssertTrue(after.followsLock)
        XCTAssertEqual(after.center.x, 320, accuracy: 1e-6)
        XCTAssertEqual(after.radius, limbusRadiusOnScreen, accuracy: 1e-6)
    }

    /// O giro de 180° pode chegar à tela junto com uma leitura que a porta
    /// ainda não viu. A mudança de tela passa pela mesma porta: o círculo
    /// novo tem o tamanho conferido antes de levar o overlay, em vez de
    /// entrar de carona na decisão da leitura anterior.
    func testAScreenChangeNeverBringsInACircleNobodyChecked() {
        var screen = screenFollowingTheLimbus()
        screen.read(estimate(radius: limbusRadius * 1.2))
        screen.read(estimate(radius: limbusRadius * 1.3))
        XCTAssertTrue(screen.placement.followsLock)
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen * 1.2, accuracy: 1e-6)
        let before = screen.placement

        // A leitura seguinte leva a trava a 1,34 do tamanho de referência,
        // fora da faixa, e o giro chega antes de a porta vê-la.
        let unseen = screen.tracking.updated(with: estimate(radius: limbusRadius * 1.48))
        XCTAssertTrue(unseen.isLocked, "para o rastreio continua o mesmo alvo")
        let turned = unseen.limbusOnScreen(viewSize: viewSize, flip180: true)

        let after = before.afterTrackerReading(unseen, tracked: turned)
        XCTAssertTrue(after.isHolding)
        XCTAssertEqual(after.circle, before.circle, "o overlay não foi para o círculo sem conferência")
    }

    // MARK: zoom do app

    /// O outro achado da segunda leitura: o raio era cortado em 600 pt a cada
    /// passo do zoom, e a volta devolvia um anel menor. Agora o tamanho
    /// verdadeiro segue o zoom sem limite; só o desenho para no teto.
    func testAZoomRoundTripPastTheDrawingLimitGivesTheSameOverlayBack() {
        let start = SurgeryOverlayPlacement(center: CGPoint(x: 500, y: 280), radius: 130)
        let zoomedIn = start.zoomed(byRatio: 6, around: viewCenter)
        XCTAssertEqual(zoomedIn.radius, 780, accuracy: 1e-6)
        XCTAssertEqual(zoomedIn.drawnRadius, 600, "o desenho para no maior raio que a tela desenha")
        XCTAssertTrue(zoomedIn.isLargerThanDrawn, "e a tela avisa que o anel está menor que o limbo")

        let back = zoomedIn.zoomed(byRatio: 1.0 / 6, around: viewCenter)
        XCTAssertEqual(back.radius, 130, accuracy: 1e-6)
        XCTAssertEqual(back.center.x, 500, accuracy: 1e-6)
        XCTAssertEqual(back.center.y, 280, accuracy: 1e-6)
        XCTAssertEqual(back.drawnRadius, back.radius)
        XCTAssertFalse(back.isLargerThanDrawn)
    }

    /// O mesmo para baixo: tamanho acertado com zoom de 3×, zoom de volta a
    /// 1× (o raio cai abaixo do mínimo da pinça) e outra vez a 3×.
    func testZoomingOutBelowTheHandRangeKeepsTheTrueSize() {
        let atThreeTimes = SurgeryOverlayPlacement(center: viewCenter, radius: 100)
        let atOne = atThreeTimes.zoomed(byRatio: 1.0 / 3, around: viewCenter)
        XCTAssertEqual(atOne.radius, 100.0 / 3, accuracy: 1e-6)
        XCTAssertEqual(atOne.drawnRadius, atOne.radius, "pequeno, o anel é desenhado do tamanho que tem")
        XCTAssertEqual(atOne.zoomed(byRatio: 3, around: viewCenter).radius, 100, accuracy: 1e-6)
    }

    /// A regra inteira depois de um zoom de ida e volta além do teto: a
    /// pupila continua retida e o limbo volta a ser seguido sozinho.
    func testAfterAZoomRoundTripThePupilIsHeldAndTheLimbusIsFollowed() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()
        screen.placement = screen.placement.zoomed(byRatio: 6, around: viewCenter)
        screen.placement = screen.placement.zoomed(byRatio: 1.0 / 6, around: viewCenter)
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)

        var onPupil = screen
        onPupil.read(estimate(radius: limbusRadius * 0.7))
        onPupil.read(estimate(radius: limbusRadius * 0.7))
        XCTAssertTrue(onPupil.placement.isHolding)
        XCTAssertEqual(onPupil.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)

        var onLimbus = screen
        onLimbus.read(estimate(radius: limbusRadius))
        onLimbus.read(estimate(radius: limbusRadius))
        XCTAssertTrue(onLimbus.placement.followsLock)
    }

    func testAnImpossibleZoomRatioChangesNothing() {
        let placement = SurgeryOverlayPlacement(center: viewCenter, radius: 130)
        XCTAssertEqual(placement.zoomed(byRatio: 0, around: viewCenter), placement)
        XCTAssertEqual(placement.zoomed(byRatio: -1, around: viewCenter), placement)
    }

    /// A conta que a tela faz quando o controle de zoom anda: a razão é o
    /// zoom novo sobre o antigo, e o overlay cresce a partir do meio da tela.
    /// Razão invertida ou pivô no canto deixariam anel, eixo e incisão de
    /// outro tamanho e noutro lugar, sem aviso nenhum.
    func testAZoomStepGrowsTheOverlayFromTheMiddleOfTheScreen() throws {
        let start = SurgeryOverlayPlacement(center: CGPoint(x: 500, y: 280), radius: 100)

        let step = try XCTUnwrap(start.afterZoomChange(from: 1, to: 2, in: viewSize))
        XCTAssertEqual(step.ratio, 2, accuracy: 1e-9, "é a razão que o rastreio recebe")
        XCTAssertEqual(step.placement.radius, 200, accuracy: 1e-6)
        XCTAssertEqual(step.placement.center.x, 600, accuracy: 1e-6)
        XCTAssertEqual(step.placement.center.y, 260, accuracy: 1e-6)

        let back = try XCTUnwrap(step.placement.afterZoomChange(from: 2, to: 1, in: viewSize))
        XCTAssertEqual(back.ratio, 0.5, accuracy: 1e-9)
        XCTAssertEqual(back.placement.radius, 100, accuracy: 1e-6)
        XCTAssertEqual(back.placement.center.x, 500, accuracy: 1e-6)
        XCTAssertEqual(back.placement.center.y, 280, accuracy: 1e-6)
    }

    /// O tamanho de referência do rastreio vai no mesmo passo do zoom.
    func testAZoomStepTakesTheReferenceSizeAlong() throws {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()
        let step = try XCTUnwrap(screen.placement.afterZoomChange(from: 1, to: 1.5, in: viewSize))
        screen.placement = step.placement

        // A 1,5× o limbo mede 0,3 da largura; a pupila de 0,7 dele, 0,21.
        var onLimbus = screen
        onLimbus.read(estimate(radius: limbusRadius * 1.5))
        onLimbus.read(estimate(radius: limbusRadius * 1.5))
        XCTAssertTrue(onLimbus.placement.followsLock)

        var onPupil = screen
        onPupil.read(estimate(radius: limbusRadius * 1.5 * 0.7))
        onPupil.read(estimate(radius: limbusRadius * 1.5 * 0.7))
        XCTAssertTrue(onPupil.placement.isHolding)
    }

    func testAZoomStepWithoutAZoomOrAScreenIsNoStep() {
        let placement = SurgeryOverlayPlacement(center: viewCenter, radius: 130)
        XCTAssertNil(placement.afterZoomChange(from: 0, to: 2, in: viewSize))
        XCTAssertNil(placement.afterZoomChange(from: 1, to: 0, in: viewSize))
        XCTAssertNil(placement.afterZoomChange(from: 1, to: 2, in: .zero),
                     "antes de a tela ter tamanho não há centro para ampliar")
    }

    // MARK: mão do cirurgião

    /// Uma pinça vista pela conta do overlay: vários avisos no mesmo gesto,
    /// cada um aplicado sobre o que o anterior deixou, todos medidos a
    /// partir do raio que o overlay tinha no começo. Cada valor é o quanto
    /// os dedos abriram em relação ao primeiro aviso.
    ///
    /// Quem guarda esse raio e faz essa divisão na tela é
    /// `OverlayHandGestures`, e é lá (`OverlayHandGesturesTests`) que a
    /// pinça inteira é provada, com os avisos como chegam dos dedos.
    private func pinch(_ placement: SurgeryOverlayPlacement,
                       _ magnifications: [CGFloat]) -> SurgeryOverlayPlacement {
        let start = placement.radius
        return magnifications.reduce(placement) {
            $0.resizedByHand(from: start, magnification: $1)
        }
    }

    func testThePinchKeepsTheOverlayInsideTheHandRange() {
        let placement = SurgeryOverlayPlacement(center: viewCenter, radius: 130)
        XCTAssertEqual(pinch(placement, [0.05]).radius, 40)
        XCTAssertEqual(pinch(placement, [40]).radius, 600)
        XCTAssertEqual(pinch(placement, [1.5]).radius, 195, accuracy: 1e-6)
    }

    func testAPinchThatOpensAndClosesGivesTheSameSizeBack() {
        let placement = SurgeryOverlayPlacement(center: viewCenter, radius: 130)
        XCTAssertEqual(pinch(placement, [1.0, 0.7, 1.0]).radius, 130, accuracy: 1e-6)
        XCTAssertEqual(pinch(placement, [1.0, 0.1, 1.0]).radius, 130, accuracy: 1e-6,
                       "bateu no mínimo no meio do gesto e voltou")
        XCTAssertEqual(pinch(placement, [1.0, 9, 1.0]).radius, 130, accuracy: 1e-6,
                       "bateu no teto no meio do gesto e voltou")
    }

    /// O achado da terceira leitura: com o zoom alto o anel verdadeiro (780
    /// pt) é maior do que a tela desenha (600 pt). Uma pinça, ou o resto de
    /// pinça que todo giro de dois dedos traz, cortava o raio para 600 sem
    /// nada mudar na tela, e na volta do zoom o anel ficava 23 % menor que o
    /// limbo. Com o anel desenhado menor do que é, a mão não mexe no tamanho.
    func testAPinchCannotChangeASizeTheScreenIsNotShowing() {
        let large = SurgeryOverlayPlacement(center: viewCenter, radius: 130)
            .zoomed(byRatio: 6, around: viewCenter)
        XCTAssertTrue(large.isLargerThanDrawn)

        let gestures: [[CGFloat]] = [[1.0, 0.7, 1.0], [0.97, 1.03], [1.0, 0.5], [3]]
        for gesture in gestures {
            XCTAssertEqual(pinch(large, gesture), large, "pinça \(gesture)")
        }
        let back = pinch(large, [1.0, 0.7, 1.0]).zoomed(byRatio: 1.0 / 6, around: viewCenter)
        XCTAssertEqual(back.radius, 130, accuracy: 1e-6, "a volta do zoom devolve o mesmo anel")
    }

    /// Do outro lado: o zoom deixou o anel menor que o mínimo da pinça. Ele
    /// aparece do tamanho que tem, então a mão pode aumentá-lo; só não o
    /// deixa menor do que estava quando o gesto começou.
    func testAPinchOnAnOverlayBelowTheHandRangeCanOnlyGrowIt() {
        let small = SurgeryOverlayPlacement(center: viewCenter, radius: 100)
            .zoomed(byRatio: 0.3, around: viewCenter)
        XCTAssertEqual(small.radius, 30, accuracy: 1e-6)

        XCTAssertEqual(pinch(small, [1.0, 1.5, 1.0]).radius, 30, accuracy: 1e-6,
                       "abriu e fechou: volta ao que era, sem ficar preso no mínimo")
        XCTAssertEqual(pinch(small, [0.97, 1.03, 1.0]).radius, 30, accuracy: 1e-6,
                       "o resto de pinça de um giro de dois dedos não muda nada")
        XCTAssertEqual(pinch(small, [0.5]).radius, 30, accuracy: 1e-6)
        XCTAssertEqual(pinch(small, [2]).radius, 60, accuracy: 1e-6)
        XCTAssertEqual(pinch(small, [40]).radius, 600)
    }

    func testAnImpossiblePinchChangesNothing() {
        let placement = SurgeryOverlayPlacement(center: viewCenter, radius: 130)
        XCTAssertEqual(placement.resizedByHand(from: 130, magnification: 0), placement)
        XCTAssertEqual(placement.resizedByHand(from: 0, magnification: 1.2), placement)
        XCTAssertEqual(placement.resizedByHand(from: 130, magnification: -1), placement)
    }

    /// O tamanho que a mão deixou é a referência do rastreio a seguir.
    func testASizeSetByHandIsWhatTheNextLockIsComparedAgainst() {
        var screen = newScreen()
        screen.placement = screen.placement.resizedByHand(
            from: screen.placement.radius,
            magnification: limbusRadiusOnScreen / screen.placement.radius)
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)
        var onPupil = screen
        onPupil.read(estimate(radius: limbusRadius * 0.65))
        onPupil.read(estimate(radius: limbusRadius * 0.65))
        XCTAssertTrue(onPupil.placement.isHolding)
        XCTAssertEqual(onPupil.placement.radius, limbusRadiusOnScreen)

        var onLimbus = screen
        onLimbus.read(estimate(radius: limbusRadius * 1.05))
        onLimbus.read(estimate(radius: limbusRadius * 1.05))
        XCTAssertTrue(onLimbus.placement.followsLock)
    }

    func testDraggingMovesTheOverlayAndKeepsItsSize() {
        let placement = SurgeryOverlayPlacement(center: viewCenter, radius: 130)
        let moved = placement.moved(to: CGPoint(x: 120, y: 90))
        XCTAssertEqual(moved.center, CGPoint(x: 120, y: 90))
        XCTAssertEqual(moved.radius, 130)
    }

    // MARK: dos dedos até a porta do rastreio

    /// Um ponto do caminho de dois dedos: a distância entre eles, como
    /// fração da distância com que pousaram, e o ângulo da linha que os liga
    /// (horário positivo, como na tela).
    private struct FingerPose {
        let gapRatio: CGFloat
        let angleDeg: Double
    }

    /// Dois dedos que pousam e vão, aos poucos, de um ponto de `path` para o
    /// seguinte, e depois saem da tela. Passa pela conta inteira que a tela
    /// faz: dedos, gesto (`HandTouches`), overlay (`OverlayHandGestures`). O
    /// rastreio está sem o olho, então quem mexe no overlay é a mão. Devolve
    /// o giro com que o overlay fica, partindo de `rotationDeg`.
    @discardableResult
    private func moveTwoFingers(_ screen: inout Screen, through path: [FingerPose],
                                rotationDeg: Double = 0, stepsPerLeg: Int = 40) -> Double {
        let startGap: CGFloat = 150
        let stops = [FingerPose(gapRatio: 1, angleDeg: 0)] + path
        let poses: [FingerPose] = [stops[0]] + zip(stops, stops.dropFirst()).flatMap { leg in
            (1...stepsPerLeg).map { step -> FingerPose in
                let progress = CGFloat(step) / CGFloat(stepsPerLeg)
                return FingerPose(
                    gapRatio: leg.0.gapRatio + (leg.1.gapRatio - leg.0.gapRatio) * progress,
                    angleDeg: leg.0.angleDeg + (leg.1.angleDeg - leg.0.angleDeg) * Double(progress))
            }
        }
        let moving: [[CGPoint]] = poses.map { pose in
            let gap = startGap * pose.gapRatio
            let angle = pose.angleDeg * .pi / 180
            let dx = CGFloat(cos(angle)) * gap / 2
            let dy = CGFloat(sin(angle)) * gap / 2
            return [CGPoint(x: viewCenter.x - dx, y: viewCenter.y - dy),
                    CGPoint(x: viewCenter.x + dx, y: viewCenter.y + dy)]
        }
        var touches = HandTouches()
        var hand = OverlayHandGestures()
        var rotation = rotationDeg
        for fingers in moving + [[]] {
            let reading = touches.updated(to: fingers)
            touches = reading.touches
            for event in reading.events {
                switch event {
                case let .pinch(magnification):
                    let resized = hand.pinching(screen.placement, magnification: magnification,
                                                trackerOwnsPlacement: false)
                    hand = resized.hand
                    screen.placement = resized.placement
                case .pinchUndone:
                    let restored = hand.undoingPinch(screen.placement, trackerOwnsPlacement: false)
                    hand = restored.hand
                    screen.placement = restored.placement
                case .pinchEnded:
                    hand = hand.afterPinchEnded()
                case let .twist(degrees):
                    let turned = hand.twisting(from: rotation, gestureDeg: degrees)
                    hand = turned.hand
                    rotation = turned.rotationDeg
                case .twistUndone:
                    let restored = hand.undoingTwist(from: rotation)
                    hand = restored.hand
                    rotation = restored.rotationDeg
                case .twistEnded:
                    hand = hand.afterTwistEnded()
                case .drag, .dragEnded:
                    break // dois dedos não arrastam
                }
            }
        }
        return rotation
    }

    /// Dois dedos girando `turnDeg`, com a distância entre eles indo aos
    /// poucos até `endingGapRatio` da distância do começo.
    private func twistWithTwoFingers(_ screen: inout Screen, turnDeg: Double,
                                     endingGapRatio: CGFloat) {
        moveTwoFingers(&screen, through: [FingerPose(gapRatio: endingGapRatio, angleDeg: turnDeg)])
    }

    /// O achado da quarta leitura: quem gira o overlay com dois dedos
    /// aproxima um pouco os dedos sem querer. Isso contava como pinça, o
    /// anel encolhia, e o tamanho com que o rastreio é comparado encolhia
    /// junto: com os dedos 6 % mais juntos, uma pupila dilatada (0,77 do
    /// limbo) passava a ser aceita como se fosse o limbo, sem aviso. Girar
    /// não pode mudar o tamanho.
    func testTwistingTheOverlayDoesNotLetADilatedPupilThrough() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()

        twistWithTwoFingers(&screen, turnDeg: 10, endingGapRatio: 0.94)
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6,
                       "girar não muda o tamanho do anel")

        screen.read(estimate(radius: limbusRadius * 0.77))
        screen.read(estimate(radius: limbusRadius * 0.77))
        XCTAssertTrue(screen.placement.isHolding, "a pupila continua retida")
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)
    }

    /// Alinhar o eixo são vários giros curtos, um atrás do outro. O anel
    /// não pode ir encolhendo um pouco a cada um.
    func testSeveralTwistsInARowDoNotShrinkTheOverlay() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()

        for _ in 0..<5 {
            twistWithTwoFingers(&screen, turnDeg: 6, endingGapRatio: 0.96)
            twistWithTwoFingers(&screen, turnDeg: -4, endingGapRatio: 0.97)
        }
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)
    }

    /// O achado da quinta leitura. A pinça só começa depois de os dedos
    /// abrirem 3 %, e o que ela engole até ali não era devolvido quando os
    /// dedos voltavam: abrir um pouco, girar e terminar com os dedos quase
    /// onde pousaram deixava o anel 4 % menor, e a pupila dilatada (0,77 do
    /// limbo) passava como se fosse o limbo. Dedos de volta é anel de volta.
    func testFingersThatOpenALittleAndComeBackWhileTwistingLeaveTheSizeAlone() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()

        moveTwoFingers(&screen, through: [FingerPose(gapRatio: 1.032, angleDeg: 1),
                                          FingerPose(gapRatio: 0.99, angleDeg: 8)])
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6,
                       "os dedos terminaram a 1 % de onde pousaram: o anel é o mesmo")

        screen.read(estimate(radius: limbusRadius * 0.77))
        screen.read(estimate(radius: limbusRadius * 0.77))
        XCTAssertTrue(screen.placement.isHolding, "a pupila continua retida")
    }

    /// Abrir e voltar, duas vezes: o anel não pode sair menor a cada vaivém.
    func testOpeningAndComingBackTwiceGivesTheSameSizeBack() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()

        for _ in 0..<2 {
            moveTwoFingers(&screen, through: [FingerPose(gapRatio: 1.04, angleDeg: 0),
                                              FingerPose(gapRatio: 1, angleDeg: 0)])
        }
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen, accuracy: 1e-6)

        screen.read(estimate(radius: limbusRadius * 0.77))
        screen.read(estimate(radius: limbusRadius * 0.77))
        XCTAssertTrue(screen.placement.isHolding, "a pupila continua retida")
    }

    /// O mesmo no giro. Depois de uma pinça, o giro só começa quando passa
    /// a ser o movimento maior, e o que ele engole até ali não era
    /// devolvido: girar 8° e voltar deixava o eixo quase 6° para o lado
    /// contrário. Cada grau fora custa perto de 3 % da correção do cilindro.
    /// A pinça aqui é de 25 %, de propósito: uma pinça pequena seria desfeita
    /// pelo giro (ver o teste seguinte).
    func testATwistThatComesBackAfterAPinchLeavesTheAxisWhereItWas() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()

        let rotation = moveTwoFingers(&screen, through: [FingerPose(gapRatio: 1.25, angleDeg: 0),
                                                         FingerPose(gapRatio: 1.25, angleDeg: 20),
                                                         FingerPose(gapRatio: 1.25, angleDeg: 0)],
                                      rotationDeg: 12)
        XCTAssertEqual(rotation, 12, accuracy: 1e-9, "os dedos voltaram ao ângulo em que pousaram")
        XCTAssertGreaterThan(screen.placement.radius, limbusRadiusOnScreen * 1.15,
                             "a pinça de 25 % continua valendo")
    }

    /// Uma pinça pequena seguida de um giro maior era resto do pouso: o giro
    /// a desfaz, e o anel e o tamanho de referência voltam ao que eram.
    func testATwistLargerThanASmallPinchPutsTheRingBackAsItWas() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()
        let before = screen.placement

        moveTwoFingers(&screen, through: [FingerPose(gapRatio: 1.1, angleDeg: 0),
                                          FingerPose(gapRatio: 1.1, angleDeg: 8)])
        XCTAssertEqual(screen.placement, before)
    }

    /// A pinça de propósito continua valendo pelo mesmo caminho: os dedos
    /// abrem bem mais do que giram, e o anel acompanha.
    func testADeliberatePinchStillResizesTheOverlayThroughTheWholePath() {
        var screen = screenFollowingTheLimbus()
        screen.loseTheEye()

        twistWithTwoFingers(&screen, turnDeg: 2, endingGapRatio: 1.25)
        // A pinça só começa aos 3 % de abertura, e esses 3 % ficam de fora.
        XCTAssertEqual(screen.placement.radius, limbusRadiusOnScreen * (1.25 - 0.03), accuracy: 1.5)
        XCTAssertGreaterThan(screen.placement.radius, limbusRadiusOnScreen * 1.18)
    }
}
