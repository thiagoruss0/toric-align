import XCTest
@testable import ToricAlign

/// Cirurgia: onde o anel e o eixo terminam depois de um toque inteiro de
/// dois dedos, contado em segundos, graus e distância, como a mão o faz.
///
/// Os dedos são fabricados, um quadro de tela por leitura, e passam pelo
/// mesmo caminho da tela: `HandTouches`, `OverlayHandGestures` e
/// `SurgeryOverlayPlacement`. Cada caso veio da revisão de 22/12/2026, em que
/// a regra da parada dos dedos deixava o eixo ou o anel no lugar errado.
final class TwoFingerMotionTests: XCTestCase {

    private static let startRadius: CGFloat = 150

    /// Faz o papel da mão, da camada de gestos e da tela.
    private struct Hand {
        /// Com o olho travado, o tamanho é do rastreio: a pinça não age.
        var trackerOwnsPlacement = false
        private(set) var axisDeg = 0.0
        private(set) var largestAxisDeg = 0.0
        private(set) var events: [HandGestureEvent] = []

        private var touches = HandTouches()
        private var overlay = OverlayHandGestures()
        private var placement = SurgeryOverlayPlacement(center: CGPoint(x: 400, y: 200),
                                                        radius: TwoFingerMotionTests.startRadius)
        private var clock: TimeInterval = 100
        private var gap: CGFloat = 100
        private var angleDeg = 0.0

        /// O tamanho do anel agora, sobre o do começo.
        var ringFactor: CGFloat { placement.radius / TwoFingerMotionTests.startRadius }

        init(trackerOwnsPlacement: Bool = false) {
            self.trackerOwnsPlacement = trackerOwnsPlacement
            read(fingers)
        }

        /// Os dedos vão, em linha reta e sem parar, até `gap` pontos de
        /// distância e `angleDeg` graus, em `seconds` segundos.
        mutating func move(gap endGap: CGFloat, angleDeg endAngleDeg: Double, in seconds: Double) {
            let frames = max(1, Int((seconds * 60).rounded()))
            let (startGap, startAngleDeg) = (gap, angleDeg)
            for frame in 1...frames {
                let progress = Double(frame) / Double(frames)
                gap = startGap + (endGap - startGap) * CGFloat(progress)
                angleDeg = startAngleDeg + (endAngleDeg - startAngleDeg) * progress
                clock += 1.0 / 60
                read(fingers)
            }
        }

        /// Os dedos ficam parados: o iOS não manda leitura nenhuma.
        mutating func holdStill(_ seconds: Double) {
            clock += seconds
        }

        /// Os dedos ficam onde estão, tremendo um pouco: 0,3° e meio ponto.
        mutating func holdTrembling(_ seconds: Double) {
            let (heldGap, heldAngleDeg) = (gap, angleDeg)
            for frame in 1...Int(seconds * 60) {
                gap = heldGap + (frame.isMultiple(of: 2) ? 0.5 : 0)
                angleDeg = heldAngleDeg + (frame.isMultiple(of: 3) ? 0.3 : 0)
                clock += 1.0 / 60
                read(fingers)
            }
            (gap, angleDeg) = (heldGap, heldAngleDeg)
        }

        mutating func lift() {
            clock += 1.0 / 60
            read([])
        }

        /// Mais um dedo encosta na camada, com os dois ainda no vidro.
        mutating func addAThirdFinger() {
            clock += 1.0 / 60
            read(fingers + [CGPoint(x: 700, y: 350)])
        }

        /// Mais um dedo encosta num controle, com os dois ainda no vidro.
        mutating func touchAControl() {
            clock += 1.0 / 60
            read(fingers, fingersElsewhere: true)
        }

        private var fingers: [CGPoint] {
            let angle = angleDeg * .pi / 180
            let reach = CGSize(width: CGFloat(cos(angle)) * gap / 2,
                               height: CGFloat(sin(angle)) * gap / 2)
            return [CGPoint(x: 400 - reach.width, y: 200 - reach.height),
                    CGPoint(x: 400 + reach.width, y: 200 + reach.height)]
        }

        private mutating func read(_ points: [CGPoint], fingersElsewhere: Bool = false) {
            let step = touches.updated(to: points, fingersElsewhere: fingersElsewhere,
                                       trackerOwnsSize: trackerOwnsPlacement, at: clock)
            touches = step.touches
            events += step.events
            step.events.forEach { apply($0) }
        }

        /// O mesmo que `SurgeryView.handle` faz com cada aviso. O eixo aqui
        /// cresce no sentido em que os dedos giram.
        private mutating func apply(_ event: HandGestureEvent) {
            switch event {
            case let .pinch(magnification):
                let step = overlay.pinching(placement, magnification: magnification,
                                            trackerOwnsPlacement: trackerOwnsPlacement)
                (overlay, placement) = (step.hand, step.placement)
            case .pinchUndone:
                let step = overlay.undoingPinch(placement, trackerOwnsPlacement: trackerOwnsPlacement)
                (overlay, placement) = (step.hand, step.placement)
            case .pinchEnded:
                overlay = overlay.afterPinchEnded()
            case let .twist(degrees):
                let step = overlay.twisting(from: -axisDeg, gestureDeg: degrees)
                (overlay, axisDeg) = (step.hand, -step.rotationDeg)
            case .twistUndone:
                let step = overlay.undoingTwist(from: -axisDeg)
                (overlay, axisDeg) = (step.hand, -step.rotationDeg)
            case .twistEnded:
                overlay = overlay.afterTwistEnded()
            case .drag, .dragEnded:
                break
            }
            largestAxisDeg = max(largestAxisDeg, abs(axisDeg))
        }
    }

    // MARK: a parada só confirma um movimento de tamanho de propósito

    /// Os dedos pousam girando 2°, param um instante e abrem 60 %, com a mão
    /// girando junto até 12°, como numa pinça comum. O eixo não muda: ficava
    /// 10,7° fora, porque a parada confirmava os 2° e o giro seguia ligado.
    func testAPinchAfterATinyTurnAndARestLeavesTheAxisWhereItWas() {
        var hand = Hand()
        hand.move(gap: 100, angleDeg: 2, in: 0.1)
        hand.holdStill(0.2)
        hand.move(gap: 160, angleDeg: 12, in: 0.6)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 0, accuracy: 1e-9)
        XCTAssertGreaterThan(hand.ringFactor, 1.4, "a pinça vale")
    }

    /// Os dedos fecham 5 % ao pousar, param, e giram 60° de propósito. O giro
    /// fica e o anel não muda: o giro sumia ao soltar, e o anel encolhia.
    func testATwistAfterATinyClosingAndARestStays() {
        var hand = Hand()
        hand.move(gap: 95, angleDeg: 0, in: 0.1)
        hand.holdStill(0.2)
        hand.move(gap: 80, angleDeg: 60, in: 0.6)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 55, accuracy: 1)
        XCTAssertEqual(hand.ringFactor, 1, accuracy: 1e-9)
    }

    /// O outro lado da mesma regra: um giro grande em que os dedos pararam
    /// continua confirmado, mesmo que a abertura depois o ultrapasse.
    func testATwistOfPurposefulSizeIsStillConfirmedByTheRest() {
        var hand = Hand()
        hand.move(gap: 160, angleDeg: 45, in: 0.5)
        hand.holdStill(0.3)
        hand.move(gap: 300, angleDeg: 45, in: 0.5)
        hand.lift()

        XCTAssertGreaterThan(hand.axisDeg, 40)
    }

    // MARK: andar devagar não é estar parado

    /// Abrir, parar, girar devagar e soltar ainda girando: os dedos não
    /// pararam, então o eixo volta. A 8° e 11° por segundo ele ficava 21°
    /// fora, porque a lentidão contava como parada.
    func testASlowTurnThatNeverStopsIsNotARest() {
        for degreesPerSecond in [6.0, 8, 11, 14, 20] {
            var hand = Hand()
            hand.move(gap: 160, angleDeg: 0, in: 0.4)
            hand.holdStill(0.3)
            hand.move(gap: 160, angleDeg: 30, in: 30 / degreesPerSecond)
            XCTAssertGreaterThan(hand.axisDeg, 15, "o giro aparece na tela")
            hand.lift()

            XCTAssertEqual(hand.axisDeg, 0, accuracy: 1e-9, "a \(degreesPerSecond)° por segundo")
        }
    }

    /// Pousar girando a 5° por segundo e emendar na pinça, sem parar.
    func testAPinchAfterASlowLandingTurnLeavesTheAxisWhereItWas() {
        var hand = Hand()
        hand.move(gap: 101, angleDeg: 2, in: 0.4)
        hand.move(gap: 160, angleDeg: 12, in: 0.6)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 0, accuracy: 1e-9)
    }

    /// Dedo parado treme. O tremor continua contando como parada, senão o
    /// giro feito depois de uma pinça sumiria mesmo com a mão firme.
    func testFingersThatOnlyTrembleAreAtRest() {
        var hand = Hand()
        hand.move(gap: 160, angleDeg: 0, in: 0.4)
        hand.holdStill(0.3)
        hand.move(gap: 160, angleDeg: 40, in: 0.4)
        hand.holdTrembling(0.3)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 30, accuracy: 1)
    }

    // MARK: o segundo gesto do toque conta de onde ele partiu

    /// Abrir girando 20° para um lado, parar, e girar 35° para o outro. O
    /// eixo anda o mesmo que andaria se a abertura tivesse sido reta: rendia
    /// 4,3° em vez de 26°.
    func testATwistAfterAPinchThatTurnedTheOtherWayIsNotSwallowed() {
        var crooked = Hand()
        crooked.move(gap: 200, angleDeg: -20, in: 0.6)
        crooked.holdStill(0.3)
        crooked.move(gap: 200, angleDeg: 15, in: 0.5)
        crooked.holdStill(0.3)
        crooked.lift()

        var straight = Hand()
        straight.move(gap: 200, angleDeg: 0, in: 0.6)
        straight.holdStill(0.3)
        straight.move(gap: 200, angleDeg: 35, in: 0.5)
        straight.holdStill(0.3)
        straight.lift()

        XCTAssertGreaterThan(straight.axisDeg, 24)
        XCTAssertEqual(crooked.axisDeg, straight.axisDeg, accuracy: 2)
    }

    /// Numa pinça a mão faz um arco até 20°, vai a 35° com a pinça parada, e
    /// volta ao ângulo do pouso. Os dedos só refizeram o caminho que já
    /// tinham feito: o eixo não muda. (Pinça 1754/9 do iPhone.)
    func testGoingBackOverTheArcOfThePinchIsNotATwist() {
        var hand = Hand()
        hand.move(gap: 280, angleDeg: 20, in: 0.8)
        hand.move(gap: 280, angleDeg: 35, in: 0.2)
        hand.move(gap: 270, angleDeg: 0, in: 0.6)
        hand.holdStill(0.3)
        hand.lift()

        XCTAssertGreaterThan(hand.largestAxisDeg, 1, "o giro chega a aparecer")
        XCTAssertEqual(hand.axisDeg, 0, accuracy: 1e-9)
    }

    /// Fechar os dedos, parar, e abrir de novo, com a mão fazendo um arco de
    /// 10° no caminho. Ao inverter o sentido a pinça passa outra vez pela
    /// distância de onde parou: a diferença dá quase zero, mas os dedos
    /// andaram. O arco é resto da pinça, e o eixo não muda. (Pinça 1206/14.)
    func testTheArcWhileThePinchReversesIsNotATwist() {
        var hand = Hand()
        hand.move(gap: 44, angleDeg: 3, in: 0.5)
        hand.move(gap: 41, angleDeg: 6, in: 0.15)
        hand.holdStill(0.7)
        hand.move(gap: 49, angleDeg: 13, in: 0.2)
        hand.move(gap: 80, angleDeg: 16, in: 0.3)
        hand.holdStill(0.3)
        hand.lift()

        XCTAssertLessThan(hand.ringFactor, 0.9, "a pinça valeu")
        XCTAssertEqual(hand.largestAxisDeg, 0, accuracy: 1e-9)
    }

    /// Fechar os dedos, parar, girar de propósito e parar: o giro continua
    /// valendo, mesmo com os dedos juntos e se afastando um pouco no caminho.
    func testATwistOnPurposeWithTheFingersCloseTogetherStays() {
        var hand = Hand()
        hand.move(gap: 40, angleDeg: 0, in: 0.5)
        hand.holdStill(0.3)
        hand.move(gap: 45, angleDeg: 40, in: 0.6)
        hand.holdStill(0.3)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 31, accuracy: 4)
    }

    /// Girar fechando os dedos 30 %, parar, e abrir 64 % de onde pararam. O
    /// anel cresce perto do que cresceria sem o fechamento de antes: ficava
    /// em 1,015.
    func testAnOpeningAfterATwistThatClosedTheFingersIsNotSwallowed() {
        var closing = Hand()
        closing.move(gap: 70, angleDeg: 45, in: 0.6)
        closing.holdStill(0.3)
        closing.move(gap: 115, angleDeg: 45, in: 0.5)
        closing.lift()

        var straight = Hand()
        straight.move(gap: 100, angleDeg: 45, in: 0.6)
        straight.holdStill(0.3)
        straight.move(gap: 164, angleDeg: 45, in: 0.5)
        straight.lift()

        XCTAssertGreaterThan(straight.ringFactor, 1.4)
        XCTAssertEqual(closing.ringFactor, straight.ringFactor, accuracy: 0.07)
    }

    /// Girar abrindo os dedos ao dobro, parar, e fechar a um quarto disso. O
    /// anel encolhe perto do que os dedos fecharam: não mudava nada.
    func testAClosingAfterATwistThatOpenedTheFingersIsNotSwallowed() {
        var hand = Hand()
        hand.move(gap: 200, angleDeg: 90, in: 0.6)
        hand.holdStill(0.3)
        hand.move(gap: 50, angleDeg: 90, in: 0.5)
        hand.lift()

        XCTAssertEqual(hand.ringFactor, 0.25, accuracy: 0.12)
        XCTAssertGreaterThan(hand.axisDeg, 80, "o giro fica")
    }

    /// O anel nunca cresce mais do que os dedos abriram desde que pararam.
    func testTheRingNeverGrowsMoreThanTheFingersOpenedSinceTheyStopped() {
        var hand = Hand()
        hand.move(gap: 160, angleDeg: 60, in: 0.6)
        hand.holdStill(0.3)
        hand.move(gap: 320, angleDeg: 60, in: 0.6)
        hand.lift()

        XCTAssertLessThanOrEqual(hand.ringFactor, 2)
        XCTAssertGreaterThan(hand.ringFactor, 1.75)
    }

    /// O segundo gesto também desfaz a si mesmo: com os dedos de volta onde
    /// ele partiu, o eixo volta ao que era.
    func testTheSecondGestureComesBackToWhereItBegan() {
        var hand = Hand()
        hand.move(gap: 200, angleDeg: -20, in: 0.6)
        hand.holdStill(0.3)
        hand.move(gap: 200, angleDeg: 15, in: 0.5)
        XCTAssertGreaterThan(hand.axisDeg, 20)
        hand.move(gap: 200, angleDeg: -20, in: 0.5)
        hand.holdStill(0.3)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 0, accuracy: 1e-9)
    }

    // MARK: um dedo a mais não é a mão saindo

    /// Abrir, parar, girar, e um terceiro dedo encosta no vidro, na camada ou
    /// num controle. Os dedos não saíram: o eixo fica onde a tela mostrava.
    func testAnExtraFingerDoesNotUndoTheTwistOnTheScreen() {
        for (name, addFinger) in [("na camada", { (hand: inout Hand) in hand.addAThirdFinger() }),
                                  ("num controle", { (hand: inout Hand) in hand.touchAControl() })] {
            var hand = Hand()
            hand.move(gap: 160, angleDeg: 0, in: 0.4)
            hand.holdStill(0.3)
            hand.move(gap: 160, angleDeg: 40, in: 0.4)
            let shown = hand.axisDeg
            XCTAssertGreaterThan(shown, 25)

            addFinger(&hand)

            XCTAssertEqual(hand.axisDeg, shown, accuracy: 1e-9, "um dedo \(name)")
            XCTAssertEqual(hand.events.suffix(2), [.pinchEnded, .twistEnded], "um dedo \(name)")
        }
    }

    // MARK: com o olho travado, a pinça não age

    /// Rastreio ligado e olho travado: ajeitar os dedos 18 % mais abertos e
    /// girar 40°. A pinça não muda nada na tela, então não pode fazer o giro
    /// voltar ao soltar: o eixo voltava a 0° sem motivo à vista.
    func testWithTheEyeTrackedAPinchWithoutEffectDoesNotUndoTheTwist() {
        var hand = Hand(trackerOwnsPlacement: true)
        hand.move(gap: 118, angleDeg: 0, in: 0.25)
        hand.move(gap: 118, angleDeg: 40, in: 0.5)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 30, accuracy: 2)
        XCTAssertEqual(hand.ringFactor, 1, "o tamanho é do rastreio")
    }

    /// A proteção não some com o rastreio: quem tenta pinçar 40 % com o olho
    /// travado e gira a mão 28° ao sair não quis girar. O eixo volta.
    func testWithTheEyeTrackedTheHandLeavingAfterALargePinchDoesNotMoveTheAxis() {
        var hand = Hand(trackerOwnsPlacement: true)
        hand.move(gap: 140, angleDeg: 0, in: 0.4)
        hand.holdStill(0.3)
        hand.move(gap: 140, angleDeg: 28, in: 0.15)
        XCTAssertGreaterThan(hand.largestAxisDeg, 10, "o giro aparece na tela")
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 0, accuracy: 1e-9)
    }

    /// Com o rastreio desligado a pinça de 18 % mudou o anel, e nada muda na
    /// regra: o giro que vem depois só fica se os dedos pararem.
    func testWithoutTheTrackerTheTwistAfterAPinchStillWaitsForARest() {
        var hand = Hand()
        hand.move(gap: 118, angleDeg: 0, in: 0.25)
        hand.move(gap: 118, angleDeg: 40, in: 0.5)
        hand.lift()

        XCTAssertEqual(hand.axisDeg, 0, accuracy: 1e-9)
    }
}
