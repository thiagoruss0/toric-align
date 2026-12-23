import XCTest
@testable import ToricAlign

/// Cirurgia: o que cada gesto da mão faz com o overlay (o arrasto move, a
/// pinça redimensiona, o giro de dois dedos gira). É a conta que a tela roda
/// a cada aviso de gesto; os avisos aqui são fabricados.
///
/// Que gesto os dedos estão fazendo é outra conta, com testes próprios
/// (`HandTouchesTests`).
final class OverlayHandGesturesTests: XCTestCase {

    private let start = SurgeryOverlayPlacement(center: CGPoint(x: 400, y: 300), radius: 120)

    /// Faz o papel da tela: guarda a mão, o overlay e o giro, e passa cada
    /// aviso de gesto pela mesma conta que a tela usa.
    private struct Screen {
        var hand = OverlayHandGestures()
        var placement: SurgeryOverlayPlacement
        var rotationDeg = 0.0
        var trackerOwnsPlacement = false
        var trackerOwnsRotation = false
        var remindedTrackedPlacement = false

        mutating func drag(_ dx: CGFloat, _ dy: CGFloat = 0) {
            let step = hand.dragging(placement, translation: CGSize(width: dx, height: dy),
                                     trackerOwnsPlacement: trackerOwnsPlacement)
            hand = step.hand
            placement = step.placement
        }

        mutating func endDrag(_ dx: CGFloat, _ dy: CGFloat = 0) {
            let end = hand.afterDragEnded(translation: CGSize(width: dx, height: dy),
                                          trackerOwnsPlacement: trackerOwnsPlacement)
            hand = end.hand
            remindedTrackedPlacement = end.remindsTrackedPlacement
        }

        mutating func pinch(_ magnification: CGFloat) {
            let step = hand.pinching(placement, magnification: magnification,
                                     trackerOwnsPlacement: trackerOwnsPlacement)
            hand = step.hand
            placement = step.placement
        }

        mutating func twist(_ gestureDeg: Double) {
            let step = hand.twisting(from: rotationDeg, gestureDeg: gestureDeg,
                                     trackerOwnsRotation: trackerOwnsRotation)
            hand = step.hand
            rotationDeg = MotionService.normalizeDeg(step.rotationDeg)
        }

        mutating func undoPinch() {
            let step = hand.undoingPinch(placement, trackerOwnsPlacement: trackerOwnsPlacement)
            hand = step.hand
            placement = step.placement
        }

        mutating func undoTwist() {
            let step = hand.undoingTwist(from: rotationDeg)
            hand = step.hand
            rotationDeg = MotionService.normalizeDeg(step.rotationDeg)
        }
    }

    private func newScreen() -> Screen {
        Screen(placement: start)
    }

    // MARK: arrasto

    func testTheDragMovesTheOverlayByWhatTheFingerMoved() {
        var screen = newScreen()
        screen.drag(2, 0)
        screen.drag(22, -24)
        XCTAssertEqual(screen.placement.center.x, 420, accuracy: 1e-9,
                       "anda o que o dedo andou desde o primeiro aviso")
        XCTAssertEqual(screen.placement.center.y, 276, accuracy: 1e-9)
        XCTAssertEqual(screen.placement.radius, 120, "arrastar não muda o tamanho")
    }

    /// O arrasto só avisa depois de o dedo andar um pouco. O overlay não
    /// pode saltar esse pedaço no primeiro aviso.
    func testTheOverlayDoesNotJumpOnTheFirstDragNotice() {
        var screen = newScreen()
        screen.drag(10)
        XCTAssertEqual(screen.placement.center, start.center)
    }

    func testADragStartsAgainFromWhereTheOverlayIs() {
        var screen = newScreen()
        screen.drag(0)
        screen.drag(50)
        screen.endDrag(50)

        screen.drag(0)
        screen.drag(-20)
        XCTAssertEqual(screen.placement.center.x, 430, accuracy: 1e-9)
    }

    func testWithTheEyeTrackedADragDoesNotMoveTheOverlay() {
        var screen = newScreen()
        screen.trackerOwnsPlacement = true
        screen.drag(0)
        screen.drag(70, 10)
        XCTAssertEqual(screen.placement.center, start.center)
    }

    /// O rastreio perde o olho no meio do arrasto: a mão assume dali, de
    /// onde o overlay está, sem saltar o que o dedo já tinha andado.
    func testWhenTheTrackerLetsGoMidDragTheHandTakesOverWithoutAJump() {
        var screen = newScreen()
        screen.trackerOwnsPlacement = true
        screen.drag(0)
        screen.drag(70)

        screen.trackerOwnsPlacement = false
        screen.drag(70)
        XCTAssertEqual(screen.placement.center, start.center)
        screen.drag(82)
        XCTAssertEqual(screen.placement.center.x, 412, accuracy: 1e-9)
    }

    // MARK: lembrete de que a posição é do rastreio

    func testALongDragWithTheEyeTrackedRemindsThatPositionIsAutomatic() {
        var screen = newScreen()
        screen.trackerOwnsPlacement = true
        screen.drag(0)
        screen.drag(40)
        screen.endDrag(40)
        XCTAssertTrue(screen.remindedTrackedPlacement)
    }

    func testAShortDragWithTheEyeTrackedDoesNotRemind() {
        var screen = newScreen()
        screen.trackerOwnsPlacement = true
        screen.drag(0)
        screen.endDrag(OverlayHandGestures.trackedDragHintDistance)
        XCTAssertFalse(screen.remindedTrackedPlacement, "até o limite é um esbarrão")
    }

    func testADragWithTheTrackerOffDoesNotRemind() {
        var screen = newScreen()
        screen.drag(0)
        screen.drag(200)
        screen.endDrag(200)
        XCTAssertFalse(screen.remindedTrackedPlacement)
    }

    // MARK: pinça

    func testThePinchResizesFromTheSizeTheOverlayHad() {
        var screen = newScreen()
        screen.pinch(1.05)
        XCTAssertEqual(screen.placement.radius, 120, accuracy: 1e-9,
                       "o primeiro aviso não salta o que os dedos já tinham aberto")
        screen.pinch(1.26)
        XCTAssertEqual(screen.placement.radius, 144, accuracy: 1e-9)
        XCTAssertEqual(screen.placement.center, start.center, "a pinça não move")
    }

    func testAPinchStartsAgainFromTheSizeTheOverlayHas() {
        var screen = newScreen()
        screen.pinch(1)
        screen.pinch(1.5)
        screen.hand = screen.hand.afterPinchEnded()

        screen.pinch(1)
        screen.pinch(0.5)
        XCTAssertEqual(screen.placement.radius, 90, accuracy: 1e-9)
    }

    func testWithTheEyeTrackedThePinchDoesNotResize() {
        var screen = newScreen()
        screen.trackerOwnsPlacement = true
        screen.pinch(1)
        screen.pinch(1.8)
        XCTAssertEqual(screen.placement.radius, 120)
    }

    /// Regra decidida pelo Dr. Thiago em 2026-12-04, depois da quinta
    /// leitura: uma pinça que teve um aviso com o rastreio dono do tamanho
    /// fica sem efeito até os dedos saírem, mesmo que o rastreio perca o
    /// olho no meio. Antes a mão assumia dali, e o primeiro aviso, sem mudar
    /// o anel, trocava o tamanho com que o rastreio é comparado: uma pupila
    /// dilatada passava a ser aceita como limbo, sem aviso.
    func testAPinchTheTrackerIgnoredStaysWithoutEffectUntilTheFingersLift() {
        var screen = newScreen()
        screen.trackerOwnsPlacement = true
        screen.pinch(1)
        screen.pinch(1.5)

        screen.trackerOwnsPlacement = false
        let before = screen.placement
        screen.pinch(1.5)
        screen.pinch(1.8)
        XCTAssertEqual(screen.placement, before,
                       "nem o anel nem o tamanho de referência mudam nesta pinça")

        screen.hand = screen.hand.afterPinchEnded()
        screen.pinch(1)
        screen.pinch(1.2)
        XCTAssertEqual(screen.placement.radius, 144, accuracy: 1e-9, "a pinça seguinte vale")
    }

    func testAPinchWithNoSizeIsIgnored() {
        var screen = newScreen()
        screen.pinch(0)
        screen.pinch(-1)
        XCTAssertEqual(screen.placement, start)
    }

    /// O zoom pode deixar o anel menor que o mínimo da pinça (40 pt). A
    /// pinça chega à tela já com um pouco de fechamento ou de abertura: o
    /// primeiro aviso não pode fazer o anel saltar, e a mão não o deixa
    /// menor do que estava quando o gesto começou.
    func testClosingAPinchOnAnOverlayBelowTheHandRangeChangesNothing() {
        var screen = Screen(placement: SurgeryOverlayPlacement(center: start.center, radius: 30))
        screen.pinch(0.97)
        XCTAssertEqual(screen.placement.radius, 30, accuracy: 1e-9, "o primeiro aviso não salta")
        screen.pinch(0.5)
        XCTAssertEqual(screen.placement.radius, 30, accuracy: 1e-9,
                       "não fica menor do que estava, nem pula para o mínimo")
        screen.pinch(0.97)
        XCTAssertEqual(screen.placement.radius, 30, accuracy: 1e-9)
    }

    func testOpeningAPinchOnAnOverlayBelowTheHandRangeGrowsItFromItsSize() {
        var screen = Screen(placement: SurgeryOverlayPlacement(center: start.center, radius: 30))
        screen.pinch(1.03)
        XCTAssertEqual(screen.placement.radius, 30, accuracy: 1e-9, "o primeiro aviso não salta")
        screen.pinch(2.06)
        XCTAssertEqual(screen.placement.radius, 60, accuracy: 1e-9)
        screen.pinch(1.03)
        XCTAssertEqual(screen.placement.radius, 30, accuracy: 1e-9,
                       "fechou de volta: o tamanho de antes, sem ficar preso no mínimo")
        screen.pinch(0.9)
        XCTAssertEqual(screen.placement.radius, 30, accuracy: 1e-9)
    }

    // MARK: giro

    /// Girar os dedos no sentido horário diminui o giro anatômico, que
    /// conta no sentido anti-horário.
    func testTwistingClockwiseTurnsTheOverlayClockwise() {
        var screen = newScreen()
        screen.rotationDeg = 5
        screen.twist(1)
        XCTAssertEqual(screen.rotationDeg, 5, accuracy: 1e-9,
                       "o primeiro aviso não salta o que os dedos já tinham girado")
        screen.twist(5.5)
        XCTAssertEqual(screen.rotationDeg, 0.5, accuracy: 1e-9)
        screen.twist(-2)
        XCTAssertEqual(screen.rotationDeg, 8, accuracy: 1e-9)
    }

    func testATwistStartsAgainFromTheRotationTheOverlayHas() {
        var screen = newScreen()
        screen.twist(0)
        screen.twist(-4)
        XCTAssertTrue(screen.hand.isTwisting)
        screen.hand = screen.hand.afterTwistEnded()
        XCTAssertFalse(screen.hand.isTwisting)

        // Entre um giro e outro o cirurgião usou o ajuste fino.
        screen.rotationDeg += 0.3
        screen.twist(0)
        screen.twist(1)
        XCTAssertEqual(screen.rotationDeg, 3.3, accuracy: 1e-9)
    }

    /// É por `isTwisting` que a tela sabe que um giro à mão começou (e que
    /// é hora de incorporar o giroscópio). Uma pinça não pode ligá-lo.
    func testAPinchDoesNotCountAsATwist() {
        var screen = newScreen()
        screen.pinch(1)
        XCTAssertFalse(screen.hand.isTwisting)
        screen.pinch(1.3)
        XCTAssertFalse(screen.hand.isTwisting)
        screen.hand = screen.hand.afterPinchEnded()
        XCTAssertFalse(screen.hand.isTwisting)
    }

    // MARK: o rastreio mexe no overlay no meio de um gesto

    /// O arrasto começou à mão. O rastreio pegou o olho e levou o overlay
    /// para outro lugar, com avisos do arrasto chegando no meio; depois
    /// largou. A mão segue de onde o rastreio deixou o overlay, e não de
    /// onde ele estava quando o arrasto começou.
    func testAfterTheTrackerTookTheOverlayMidDragTheHandGoesOnFromThere() {
        var screen = newScreen()
        screen.drag(0)
        screen.drag(30)
        XCTAssertEqual(screen.placement.center.x, 430, accuracy: 1e-9)

        screen.trackerOwnsPlacement = true
        screen.drag(30)
        let tracked = CGPoint(x: 500, y: 320)
        screen.placement = screen.placement.moved(to: tracked)

        screen.trackerOwnsPlacement = false
        screen.drag(30)
        XCTAssertEqual(screen.placement.center, tracked, "o primeiro aviso da mão não salta de volta")
        screen.drag(45)
        XCTAssertEqual(screen.placement.center.x, 515, accuracy: 1e-9)
        XCTAssertEqual(screen.placement.center.y, 320, accuracy: 1e-9)
    }

    /// O mesmo com o dedo parado no vidro: nenhum aviso do arrasto chega
    /// enquanto o rastreio leva o overlay, e ninguém avisa a mão. Ela tem
    /// de ver sozinha, no aviso seguinte, que o overlay não está onde o
    /// deixou.
    func testAfterTheTrackerTookTheOverlayUnderARestingFingerTheHandGoesOnFromThere() {
        var screen = newScreen()
        screen.drag(0)
        screen.drag(30)

        let tracked = CGPoint(x: 500, y: 320)
        screen.placement = screen.placement.moved(to: tracked)

        screen.drag(30)
        XCTAssertEqual(screen.placement.center, tracked, "o primeiro aviso da mão não salta de volta")
        screen.drag(45)
        XCTAssertEqual(screen.placement.center.x, 515, accuracy: 1e-9)
    }

    /// O rastreio pegou o olho no meio de uma pinça que já valia. Essa pinça
    /// acaba ali: o que os dedos fizerem até saírem não mexe mais no anel,
    /// nem depois de o rastreio soltar. A pinça seguinte parte do tamanho
    /// que o rastreio deixou.
    func testAfterTheTrackerTookTheOverlayMidPinchThatPinchIsOverAndTheNextGoesOnFromItsSize() {
        var screen = newScreen()
        screen.pinch(1)
        screen.pinch(1.2)
        XCTAssertEqual(screen.placement.radius, 144, accuracy: 1e-9)

        screen.trackerOwnsPlacement = true
        screen.pinch(1.2)
        screen.placement = SurgeryOverlayPlacement(center: start.center, radius: 100)

        screen.trackerOwnsPlacement = false
        screen.pinch(1.2)
        screen.pinch(1.32)
        XCTAssertEqual(screen.placement.radius, 100, accuracy: 1e-9,
                       "a pinça que o rastreio interrompeu não volta a valer")

        screen.hand = screen.hand.afterPinchEnded()
        screen.pinch(1)
        screen.pinch(1.1)
        XCTAssertEqual(screen.placement.radius, 110, accuracy: 1e-9,
                       "a pinça seguinte parte do tamanho do rastreio")
    }

    func testAfterTheTrackerTookTheOverlayUnderRestingFingersThePinchGoesOnFromItsSize() {
        var screen = newScreen()
        screen.pinch(1)
        screen.pinch(1.2)

        screen.placement = SurgeryOverlayPlacement(center: start.center, radius: 100)

        screen.pinch(1.2)
        XCTAssertEqual(screen.placement.radius, 100, accuracy: 1e-9,
                       "o primeiro aviso da mão não salta de volta")
        screen.pinch(1.32)
        XCTAssertEqual(screen.placement.radius, 110, accuracy: 1e-9)
    }

    // MARK: zoom do app no meio de um gesto

    /// O zoom leva o overlay para outro lugar e tamanho. O gesto em curso
    /// continua de onde o overlay ficou, e não de onde ele estava antes.
    func testAfterAZoomStepTheGesturesGoOnFromWhereTheOverlayIs() throws {
        var screen = newScreen()
        screen.drag(0)
        screen.drag(30)
        screen.pinch(1)
        screen.pinch(1.1)

        let zoom = try XCTUnwrap(screen.placement.afterZoomChange(
            from: 1, to: 2, in: CGSize(width: 800, height: 600)))
        screen.placement = zoom.placement
        let zoomed = screen.placement

        // O próximo aviso de cada gesto só refaz a base. A comparação tem
        // folga porque dividir e multiplicar o raio pode mexer no último bit.
        screen.drag(30)
        screen.pinch(1.1)
        XCTAssertEqual(screen.placement.center.x, zoomed.center.x, accuracy: 1e-9)
        XCTAssertEqual(screen.placement.center.y, zoomed.center.y, accuracy: 1e-9)
        XCTAssertEqual(screen.placement.radius, zoomed.radius, accuracy: 1e-6)

        screen.drag(40)
        XCTAssertEqual(screen.placement.center.x, zoomed.center.x + 10, accuracy: 1e-9)
        screen.pinch(1.21)
        XCTAssertEqual(screen.placement.radius, zoomed.radius * 1.1, accuracy: 1e-6)
    }

    /// Um arrasto e uma pinça em curso ao mesmo tempo não acontecem na tela
    /// (dois dedos nunca arrastam), mas a conta não depende disso: quando o
    /// overlay foi mexido por outra coisa, as duas bases são refeitas, seja
    /// qual for o gesto que avise primeiro.
    func testWhenOthersMovedTheOverlayBothTheDragAndThePinchStartAgain() {
        var screen = newScreen()
        screen.drag(0)
        screen.drag(30)
        screen.pinch(1)
        screen.pinch(1.2)

        screen.placement = SurgeryOverlayPlacement(center: CGPoint(x: 500, y: 320), radius: 100)
        screen.drag(30)
        screen.pinch(1.2)
        XCTAssertEqual(screen.placement.center, CGPoint(x: 500, y: 320))
        XCTAssertEqual(screen.placement.radius, 100, accuracy: 1e-9,
                       "a pinça não volta ao tamanho de antes só porque o arrasto avisou primeiro")
    }

    // MARK: outra coisa muda o giro no meio de um giro de dois dedos

    /// O resultado do Auto (ou um toque no ajuste fino) pode chegar com os
    /// dedos no vidro, no meio de um giro. A mão segue a partir do giro
    /// novo, em vez de desfazê-lo no movimento seguinte.
    func testARotationSetByOthersMidTwistIsNotUndoneByTheHand() {
        var screen = newScreen()
        screen.twist(0)
        screen.twist(2)
        XCTAssertEqual(screen.rotationDeg, -2, accuracy: 1e-9)

        screen.rotationDeg = 9.4
        screen.twist(2.2)
        XCTAssertEqual(screen.rotationDeg, 9.4, accuracy: 1e-9,
                       "o primeiro aviso depois do Auto não o apaga")
        screen.twist(3.2)
        XCTAssertEqual(screen.rotationDeg, 8.4, accuracy: 1e-9)
    }

    /// O menor passo que outra coisa dá no giro é o do ajuste fino, 0,1°.
    /// Ele também tem de ser visto como mudança de fora: se a mão o tomasse
    /// por arredondamento, o toque no botão sumia no movimento seguinte.
    func testAFineStepByOthersMidTwistIsNotUndoneByTheHand() {
        var screen = newScreen()
        screen.twist(0)
        screen.twist(2)
        XCTAssertEqual(screen.rotationDeg, -2, accuracy: 1e-9)

        screen.rotationDeg = -1.9
        screen.twist(2.5)
        XCTAssertEqual(screen.rotationDeg, -1.9, accuracy: 1e-9, "o 0,1° do botão fica")
        screen.twist(3.5)
        XCTAssertEqual(screen.rotationDeg, -2.9, accuracy: 1e-9)
    }

    /// A tela guarda o giro entre −180° e 180°. Quando o giro à mão passa
    /// dessa emenda, o corte não pode ser tomado por uma mudança de outra
    /// coisa: o giro continua contando, sem perder o passo.
    func testATwistAcrossTheHalfTurnSeamGoesOnCounting() {
        var screen = newScreen()
        screen.rotationDeg = 178
        screen.twist(0)
        screen.twist(-5)
        XCTAssertEqual(screen.rotationDeg, -177, accuracy: 1e-9, "183° guardado como −177°")
        screen.twist(-6)
        XCTAssertEqual(screen.rotationDeg, -176, accuracy: 1e-9)
        screen.twist(-2)
        XCTAssertEqual(screen.rotationDeg, 180, accuracy: 1e-9)
    }

    /// Depois que o giro acaba, o próximo parte do giro que o overlay tem,
    /// mesmo que ninguém o tenha mudado no intervalo.
    func testAfterATwistEndsTheHandHoldsNoRotation() {
        var screen = newScreen()
        screen.twist(0)
        screen.twist(4)
        screen.hand = screen.hand.afterTwistEnded()
        XCTAssertEqual(screen.hand, OverlayHandGestures(),
                       "sem gesto em curso e sem ter mexido no círculo, a mão é a do começo")
    }

    // MARK: gesto desfeito

    /// Um giro que era resto de uma pinça é desfeito: o overlay volta ao
    /// giro que tinha antes de a mão começar, e o giro acaba.
    func testAnUndoneTwistPutsTheOverlayBackAtTheRotationItHad() {
        var screen = newScreen()
        screen.rotationDeg = 12.5
        screen.twist(0)
        screen.twist(4.8)
        XCTAssertEqual(screen.rotationDeg, 7.7, accuracy: 1e-9)

        screen.undoTwist()
        XCTAssertEqual(screen.rotationDeg, 12.5, accuracy: 1e-9)
        XCTAssertFalse(screen.hand.isTwisting)
    }

    /// O resultado do Auto chega no meio do giro que depois é desfeito. A
    /// mão desfaz só o que ela girou depois dele: o overlay fica no giro do
    /// Auto, e não a alguns graus dele.
    func testAnUndoneTwistKeepsTheRotationOthersSetMidTwist() {
        var screen = newScreen()
        screen.twist(0)
        screen.twist(4.8)

        screen.rotationDeg = 9.4
        screen.twist(4.8)
        screen.twist(8)
        XCTAssertEqual(screen.rotationDeg, 6.2, accuracy: 1e-9, "a mão seguiu a partir do Auto")

        screen.undoTwist()
        XCTAssertEqual(screen.rotationDeg, 9.4, accuracy: 1e-9)
    }

    /// O Auto chega com os dedos parados, depois do último aviso do giro, e
    /// o giro é desfeito em seguida: o que o Auto pôs não é tocado.
    func testAnUndoneTwistDoesNotTouchARotationSetAfterItsLastNotice() {
        var screen = newScreen()
        screen.twist(0)
        screen.twist(4.8)

        screen.rotationDeg = 9.4
        screen.undoTwist()
        XCTAssertEqual(screen.rotationDeg, 9.4, accuracy: 1e-9)
    }

    /// Uma pinça que era resto de um giro é desfeita: o anel e o tamanho de
    /// referência do rastreio voltam ao que eram.
    func testAnUndonePinchPutsTheRingBackAtTheSizeItHad() {
        var screen = newScreen()
        screen.pinch(1)
        screen.pinch(1.1)
        XCTAssertEqual(screen.placement.radius, 132, accuracy: 1e-9)

        screen.undoPinch()
        XCTAssertEqual(screen.placement, start, "anel e tamanho de referência como no começo")
    }

    /// O zoom do app mexe no anel no meio da pinça que depois é desfeita. A
    /// mão desfaz só o que ela abriu depois dele.
    func testAnUndonePinchKeepsTheSizeOthersSetMidPinch() {
        var screen = newScreen()
        screen.pinch(1)
        screen.pinch(1.2)

        screen.placement = SurgeryOverlayPlacement(center: start.center, radius: 200)
        screen.pinch(1.2)
        screen.pinch(1.5)
        XCTAssertEqual(screen.placement.radius, 250, accuracy: 1e-9, "a mão seguiu a partir dos 200")

        screen.undoPinch()
        XCTAssertEqual(screen.placement.radius, 200, accuracy: 1e-9)
    }

    /// Desfazer não é os dedos saírem. A pinça que o rastreio ignorou segue
    /// sem efeito depois de desfeita, se recomeçar no mesmo toque; só o fim
    /// do toque a libera.
    func testAnUndonePinchTheTrackerIgnoredStaysWithoutEffectUntilTheFingersLift() {
        var screen = newScreen()
        screen.trackerOwnsPlacement = true
        screen.pinch(1)
        screen.pinch(1.04)
        screen.undoPinch()

        screen.trackerOwnsPlacement = false
        screen.pinch(1)
        screen.pinch(1.18)
        XCTAssertEqual(screen.placement, start, "nem o anel nem o tamanho de referência mudam")

        screen.hand = screen.hand.afterPinchEnded()
        screen.pinch(1)
        screen.pinch(1.2)
        XCTAssertEqual(screen.placement.radius, 144, accuracy: 1e-9, "a pinça seguinte vale")
    }

    // MARK: lembrete e avisos sem tamanho

    /// Um aviso de pinça sem tamanho não pode ficar guardado como base: o
    /// aviso válido seguinte é que marca o começo.
    func testAPinchWithNoSizeDoesNotSpoilTheNextNotices() {
        var screen = newScreen()
        screen.pinch(0)
        screen.pinch(1.2)
        XCTAssertEqual(screen.placement.radius, 120, accuracy: 1e-9,
                       "o primeiro aviso válido só marca a base")
        screen.pinch(1.5)
        XCTAssertEqual(screen.placement.radius, 150, accuracy: 1e-9)
    }

    /// Fixa a distância do lembrete em pontos: os outros testes usam a
    /// própria constante, e ela poderia mudar de valor sem ninguém notar.
    func testTheTrackedPlacementReminderStartsPastTwentyFourPoints() {
        let hand = OverlayHandGestures()
        XCTAssertFalse(hand.afterDragEnded(translation: CGSize(width: 20, height: 0),
                                           trackerOwnsPlacement: true).remindsTrackedPlacement)
        XCTAssertTrue(hand.afterDragEnded(translation: CGSize(width: 25, height: 0),
                                          trackerOwnsPlacement: true).remindsTrackedPlacement)
    }

    /// O lembrete conta a distância inteira do arrasto, em qualquer direção.
    func testALongVerticalOrDiagonalDragWithTheEyeTrackedRemindsToo() {
        let hand = OverlayHandGestures()
        XCTAssertTrue(hand.afterDragEnded(translation: CGSize(width: 0, height: 40),
                                          trackerOwnsPlacement: true).remindsTrackedPlacement)
        XCTAssertTrue(hand.afterDragEnded(translation: CGSize(width: 20, height: -20),
                                          trackerOwnsPlacement: true).remindsTrackedPlacement,
                      "20 para o lado e 20 para cima são 28 pontos")
    }
}

// MARK: giro com o olho rastreado

extension OverlayHandGesturesTests {
    /// Com o rastreio medindo o giro, dois dedos não mexem no eixo: um giro sem
    /// querer viraria erro no eixo da LIO.
    func testWithTheRotationTrackedATwistDoesNotTurnTheOverlay() {
        var screen = newScreen()
        screen.rotationDeg = 21.4
        screen.trackerOwnsRotation = true
        screen.twist(0)
        screen.twist(-12)
        XCTAssertEqual(screen.rotationDeg, 21.4, accuracy: 1e-9)
        XCTAssertTrue(screen.hand.remindsTrackedRotation, "o gesto não agiu: a tela tem de dizer por quê")
        XCTAssertFalse(screen.hand.afterTwistEnded().remindsTrackedRotation)
    }

    func testASmallIgnoredTwistDoesNotRemind() {
        var screen = newScreen()
        screen.trackerOwnsRotation = true
        screen.twist(2)
        XCTAssertFalse(screen.hand.remindsTrackedRotation, "dois graus são um esbarrão")
    }

    /// O rastreio assume no meio do giro (foi assim no iPhone em 23/12/2026) e
    /// perde o olho em seguida: os dedos, já girados, não voltam a valer até
    /// saírem do vidro.
    func testATwistTheTrackerTookOverStaysWithoutEffectUntilTheFingersLift() {
        var screen = newScreen()
        screen.twist(0)
        screen.twist(-9)
        XCTAssertEqual(screen.rotationDeg, 9, accuracy: 1e-9)

        screen.trackerOwnsRotation = true
        screen.rotationDeg = 25
        screen.twist(-10)
        screen.trackerOwnsRotation = false
        screen.twist(-20)
        XCTAssertEqual(screen.rotationDeg, 25, accuracy: 1e-9)

        screen.hand = screen.hand.afterTwistEnded()
        screen.twist(0)
        screen.twist(-2)
        XCTAssertEqual(screen.rotationDeg, 27, accuracy: 1e-9, "um toque novo volta a girar")
    }

    /// Resto de giro numa pinça: ele é desfeito, e não há o que lembrar.
    func testAnUndoneTwistTheTrackerIgnoredChangesNothingAndDoesNotRemind() {
        var screen = newScreen()
        screen.rotationDeg = 21.4
        screen.trackerOwnsRotation = true
        screen.twist(0)
        screen.twist(8)
        screen.undoTwist()
        XCTAssertEqual(screen.rotationDeg, 21.4, accuracy: 1e-9)
        XCTAssertFalse(screen.hand.remindsTrackedRotation)
    }
}
