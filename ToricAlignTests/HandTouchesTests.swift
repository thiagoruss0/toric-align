import XCTest
@testable import ToricAlign

/// Cirurgia: que gesto a mão está fazendo, a partir de onde os dedos estão
/// na tela. É a conta que a camada de gestos roda a cada movimento; os
/// dedos aqui são fabricados.
///
/// Prova a regra. Não prova que o iOS entrega os dedos: isso é conferido no
/// simulador.
final class HandTouchesTests: XCTestCase {

    /// Faz o papel da camada de gestos: guarda a leitura e junta os avisos.
    private struct Layer {
        var touches = HandTouches()
        var events: [HandGestureEvent] = []
        /// A hora da última leitura (segundos) e os dedos dela. Cada leitura
        /// vem um quadro de tela depois da anterior.
        private var clock: TimeInterval = 0
        private var lastPoints: [CGPoint] = []

        /// Os dedos que estão na camada. `withAnotherOnAControl` diz que há
        /// mais um dedo na tela, em cima de um controle, que a camada não
        /// recebe.
        mutating func fingers(_ points: CGPoint..., withAnotherOnAControl: Bool = false) {
            read(points, withAnotherOnAControl: withAnotherOnAControl)
        }

        mutating func read(_ points: [CGPoint], withAnotherOnAControl: Bool = false) {
            clock += 1.0 / 60
            let step = touches.updated(to: points, fingersElsewhere: withAnotherOnAControl, at: clock)
            touches = step.touches
            events += step.events
            lastPoints = points
        }

        mutating func lift() {
            read([])
        }

        /// Os dedos ficam onde estão por um quinto de segundo: pararam. O
        /// iOS só avisa quando um dedo anda, então a leitura seguinte chega
        /// depois desse tempo, no mesmo lugar.
        mutating func rest() {
            clock += 0.2
            read(lastPoints)
        }

        /// Os avisos desde a última vez que alguém perguntou.
        mutating func takeEvents() -> [HandGestureEvent] {
            defer { events = [] }
            return events
        }
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y)
    }

    /// Dois dedos em lados opostos de um centro, a `gap` um do outro, com a
    /// linha entre eles a `angleDeg` (horário positivo, como na tela).
    private func pair(gap: CGFloat = 100, angleDeg: Double = 0,
                      center: CGPoint = CGPoint(x: 400, y: 200)) -> (CGPoint, CGPoint) {
        let angle = angleDeg * .pi / 180
        let dx = CGFloat(cos(angle)) * gap / 2
        let dy = CGFloat(sin(angle)) * gap / 2
        return (CGPoint(x: center.x - dx, y: center.y - dy),
                CGPoint(x: center.x + dx, y: center.y + dy))
    }

    private func twoFingers(_ layer: inout Layer, gap: CGFloat = 100, angleDeg: Double = 0,
                            center: CGPoint = CGPoint(x: 400, y: 200)) {
        let fingers = pair(gap: gap, angleDeg: angleDeg, center: center)
        layer.fingers(fingers.0, fingers.1)
    }

    private func magnifications(in events: [HandGestureEvent]) -> [CGFloat] {
        events.compactMap { if case let .pinch(value) = $0 { value } else { nil } }
    }

    private func twists(in events: [HandGestureEvent]) -> [Double] {
        events.compactMap { if case let .twist(value) = $0 { value } else { nil } }
    }

    // MARK: um dedo

    func testATouchThatDoesNotMoveIsNoGesture() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(101, 100))
        layer.lift()
        XCTAssertEqual(layer.events, [])
    }

    func testOneFingerDragsOnceItHasMovedEnough() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(102, 100))
        layer.fingers(point(130, 90))
        layer.lift()
        XCTAssertEqual(layer.events, [
            .drag(translation: CGSize(width: 2, height: 0)),
            .drag(translation: CGSize(width: 30, height: -10)),
            .dragEnded(translation: CGSize(width: 30, height: -10)),
        ])
    }

    func testADragThatComesBackToTheStartIsStillADrag() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(110, 100))
        _ = layer.takeEvents()
        layer.fingers(point(100, 100))
        XCTAssertEqual(layer.takeEvents(), [.drag(translation: .zero)])
    }

    func testEachDragCountsFromItsOwnStart() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(150, 100))
        layer.lift()
        _ = layer.takeEvents()

        layer.fingers(point(300, 300))
        layer.fingers(point(300, 310))
        XCTAssertEqual(layer.takeEvents(), [.drag(translation: CGSize(width: 0, height: 10))])
    }

    // MARK: dois dedos

    func testTwoFingersMovingTogetherNeverDrag() {
        var layer = Layer()
        twoFingers(&layer)
        twoFingers(&layer, center: point(460, 240))
        layer.lift()
        XCTAssertEqual(layer.events, [], "mesma distância, mesmo ângulo: nenhum gesto")
    }

    func testSpreadingTheFingersIsAPinch() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 102.5)
        XCTAssertEqual(layer.takeEvents(), [], "dois e meio por cento ainda não é pinça")

        twoFingers(&layer, gap: 104)
        twoFingers(&layer, gap: 120)
        twoFingers(&layer, gap: 80)
        let events = layer.takeEvents()
        XCTAssertEqual(magnifications(in: events).count, 3)
        XCTAssertEqual(magnifications(in: events)[0], 1, accuracy: 1e-9, "começa aos 4 %")
        XCTAssertEqual(magnifications(in: events)[1], 1.16, accuracy: 1e-9, "20 % menos os 4 %")
        XCTAssertEqual(magnifications(in: events)[2], 0.84, accuracy: 1e-9)
        XCTAssertEqual(twists(in: events), [], "sem girar os dedos não há giro")

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded])
    }

    /// Depois de começar, a pinça segue avisando mesmo que os dedos voltem
    /// para dentro do mínimo. Sem isso o anel parava no meio do caminho de
    /// volta, e a pinça ficava sem fim.
    func testAPinchThatComesBackInsideTheThresholdKeepsReporting() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 120)
        _ = layer.takeEvents()

        twoFingers(&layer, gap: 100.2)
        let seen = magnifications(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 1, "dois décimos por cento, mas a pinça já tinha começado")
        XCTAssertEqual(seen.first ?? 0, 1, accuracy: 1e-9, "e o aviso diz: de volta ao começo")

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded])
    }

    /// A sequência de dedos que prendia a tela: uma pinça em que os dedos
    /// não giram. Aqui ela tem de acabar sozinha, e o gesto seguinte tem de
    /// funcionar.
    ///
    /// O travamento em si estava na combinação de gestos do SwiftUI, que
    /// este teste não toca: ele é conferido no simulador, com o roteiro
    /// "pinça sem girar; depois arrastar o anel, tocar no seletor da incisão
    /// e mexer no controle de zoom". Os três têm de responder.
    func testAfterAPinchWithoutATwistTheNextDragWorks() {
        var layer = Layer()
        twoFingers(&layer, gap: 70)
        twoFingers(&layer, gap: 100)
        layer.lift()
        XCTAssertEqual(layer.takeEvents().last, .pinchEnded)

        layer.fingers(point(300, 150))
        layer.fingers(point(380, 150))
        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [
            .drag(translation: CGSize(width: 80, height: 0)),
            .dragEnded(translation: CGSize(width: 80, height: 0)),
        ])
    }

    /// Com o y da tela para baixo, o ângulo cresce no sentido horário.
    func testTurningTheFingersClockwiseIsAPositiveTwist() {
        var layer = Layer()
        twoFingers(&layer, angleDeg: 0)
        twoFingers(&layer, angleDeg: 0.5)
        XCTAssertEqual(layer.takeEvents(), [], "meio grau ainda não é giro")

        twoFingers(&layer, angleDeg: 1.5)
        twoFingers(&layer, angleDeg: 4)
        twoFingers(&layer, angleDeg: -3)
        let events = layer.takeEvents()
        XCTAssertEqual(twists(in: events).count, 3)
        XCTAssertEqual(twists(in: events)[0], 0, accuracy: 1e-9, "começa a 1,5°")
        XCTAssertEqual(twists(in: events)[1], 2.5, accuracy: 1e-9, "4° menos o 1,5°")
        XCTAssertEqual(twists(in: events)[2], -1.5, accuracy: 1e-9)
        XCTAssertEqual(magnifications(in: events), [], "sem abrir os dedos não há pinça")

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.twistEnded])
    }

    /// O mesmo para o giro: depois de começar, segue avisando mesmo que os
    /// dedos voltem para dentro do mínimo.
    func testATwistThatComesBackInsideTheThresholdKeepsReporting() {
        var layer = Layer()
        twoFingers(&layer, angleDeg: 0)
        twoFingers(&layer, angleDeg: 5)
        _ = layer.takeEvents()

        twoFingers(&layer, angleDeg: 0.3)
        let seen = twists(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 1, "três décimos de grau, mas o giro já tinha começado")
        XCTAssertEqual(seen.first ?? 0, 0, accuracy: 1e-9, "e o aviso diz: de volta ao começo")

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.twistEnded])
    }

    /// A linha entre os dedos passa de 179° para −179° sem ter dado a volta.
    func testATwistAcrossTheHalfTurnKeepsCounting() {
        var layer = Layer()
        twoFingers(&layer, angleDeg: 170)
        twoFingers(&layer, angleDeg: 178)
        twoFingers(&layer, angleDeg: -174)
        let seen = twists(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen[0], 0, accuracy: 1e-9, "começa aos 8°")
        XCTAssertEqual(seen[1], 8, accuracy: 1e-9, "mais 8° em frente, e não 352° para trás")
    }

    // MARK: o mínimo de cada gesto, visto de cima e somado devagar

    /// Os testes acima dizem o que ainda NÃO é pinça nem giro. Estes dizem
    /// o que já É, para os mínimos não poderem subir sem ninguém notar.
    func testAPinchBeginsRightAboveThreePercent() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 103.5)
        XCTAssertEqual(magnifications(in: layer.takeEvents()).count, 1)
    }

    func testATwistBeginsRightAboveOneDegree() {
        var layer = Layer()
        twoFingers(&layer, angleDeg: 0)
        twoFingers(&layer, angleDeg: 1.5)
        XCTAssertEqual(twists(in: layer.takeEvents()).count, 1)
    }

    /// O mínimo do arrasto conta desde onde o dedo pousou, e não de uma
    /// leitura para a outra: um dedo que anda devagar também arrasta.
    func testASlowDragBeginsOnceTheStepsAddUp() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(101, 100))
        XCTAssertEqual(layer.takeEvents(), [])
        layer.fingers(point(102, 100))
        XCTAssertEqual(layer.takeEvents(), [.drag(translation: CGSize(width: 2, height: 0))])
    }

    /// O mesmo para o giro: os graus somam desde o começo do gesto.
    func testASlowTwistBeginsOnceTheTurnsAddUp() {
        var layer = Layer()
        twoFingers(&layer, angleDeg: 0)
        twoFingers(&layer, angleDeg: 0.4)
        twoFingers(&layer, angleDeg: 0.8)
        XCTAssertEqual(layer.takeEvents(), [])
        twoFingers(&layer, angleDeg: 1.2)
        XCTAssertEqual(twists(in: layer.takeEvents()).count, 1)
    }

    /// Uma pinça pode começar fechando, e um giro, no sentido anti-horário.
    func testClosingTheFingersIsAPinchFromTheStart() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 80)
        twoFingers(&layer, gap: 60)
        let seen = magnifications(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 2, "começa já na primeira leitura, fechando")
        XCTAssertEqual(seen[1], 0.8, accuracy: 1e-9, "40 % mais juntos menos os 20 % do começo")
    }

    func testTurningTheFingersCounterclockwiseIsANegativeTwistFromTheStart() {
        var layer = Layer()
        twoFingers(&layer, angleDeg: 0)
        twoFingers(&layer, angleDeg: -4)
        twoFingers(&layer, angleDeg: -10)
        let seen = twists(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 2, "começa já na primeira leitura, no anti-horário")
        XCTAssertEqual(seen[1], -6, accuracy: 1e-9, "10° menos os 4° do começo")
    }

    // MARK: dedos muito juntos

    /// Uma pinça que começa com os dedos quase juntos tem de funcionar: é
    /// assim que se abre um anel pequeno.
    func testFingersThatStartCloseTogetherStillPinch() {
        var layer = Layer()
        twoFingers(&layer, gap: 20)
        twoFingers(&layer, gap: 60)
        twoFingers(&layer, gap: 100)
        let seen = magnifications(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen[1], 3, accuracy: 1e-9, "cinco vezes a distância menos as duas do começo")
    }

    /// Com exatamente um ponto entre os dedos ainda há distância para medir.
    func testFingersOnePointApartAreStillMeasured() {
        var closing = Layer()
        closing.fingers(point(200, 200), point(300, 200))
        closing.fingers(point(200, 200), point(250, 200))
        closing.fingers(point(200, 200), point(201, 200))
        let closed = magnifications(in: closing.takeEvents())
        XCTAssertEqual(closed.count, 2, "fechar até um ponto de distância ainda é pinça")
        XCTAssertEqual(closed.last ?? 0, 0.51, accuracy: 1e-12, "99 % mais juntos menos os 50 %")

        var opening = Layer()
        opening.fingers(point(200, 200), point(201, 200))
        opening.fingers(point(200, 200), point(203, 200))
        opening.fingers(point(200, 200), point(205, 200))
        let opened = magnifications(in: opening.takeEvents())
        XCTAssertEqual(opened.count, 2, "abrir a partir de um ponto de distância ainda é pinça")
        XCTAssertEqual(opened.last ?? 0, 3, accuracy: 1e-12, "cinco vezes menos as duas do começo")
    }

    /// Dois dedos que se encontram no mesmo ponto no meio do gesto: sem
    /// distância não há pinça nem giro para medir.
    func testFingersThatMeetOnTheSamePointMidGestureAreIgnored() {
        var layer = Layer()
        layer.fingers(point(200, 200), point(300, 200))
        layer.fingers(point(250, 200), point(250, 200))
        XCTAssertEqual(layer.takeEvents(), [])
    }

    // MARK: o que o gesto engoliu antes de começar

    /// O primeiro aviso não muda nada: a pinça parte de 1 e o giro de 0°,
    /// por mais que os dedos já tenham andado. É o que impede o overlay de
    /// saltar quando o gesto começa.
    func testTheFirstNoticeOfAPinchAndOfATwistChangesNothing() {
        var pinch = Layer()
        twoFingers(&pinch, gap: 100)
        twoFingers(&pinch, gap: 120)
        XCTAssertEqual(pinch.takeEvents(), [.pinch(magnification: 1)])

        var twist = Layer()
        twoFingers(&twist, angleDeg: 0)
        twoFingers(&twist, angleDeg: 4)
        XCTAssertEqual(twist.takeEvents(), [.twist(degrees: 0)])
    }

    /// O achado da quinta leitura: o que a pinça engole antes de começar não
    /// era devolvido quando os dedos voltavam. Abrir 4 % e voltar para onde
    /// os dedos pousaram deixava o anel 4 % menor, e a cada vaivém mais um
    /// pouco. Dedos de volta ao começo é anel de volta ao que era, e a faixa
    /// engolida vale igual para os dois lados.
    func testAPinchThatReturnsToWhereTheFingersLandedGivesNoChange() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 104)
        twoFingers(&layer, gap: 110)
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 97)
        twoFingers(&layer, gap: 90)
        let seen = magnifications(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 5)
        XCTAssertEqual(seen[0], 1, accuracy: 1e-9, "começa aos 4 %, sem mudar nada")
        XCTAssertEqual(seen[1], 1.06, accuracy: 1e-9, "10 % menos os 4 % engolidos")
        XCTAssertEqual(seen[2], 1, accuracy: 1e-9, "dedos de volta onde pousaram")
        XCTAssertEqual(seen[3], 1, accuracy: 1e-9, "3 % para o outro lado ainda é a faixa engolida")
        XCTAssertEqual(seen[4], 0.94, accuracy: 1e-9, "10 % mais juntos menos os 4 %")
    }

    /// O mesmo para o giro: voltar os dedos ao ângulo em que pousaram
    /// devolve o eixo, em vez de deixá-lo girado para o lado contrário.
    func testATwistThatReturnsToWhereTheFingersLandedGivesNoTurn() {
        var layer = Layer()
        twoFingers(&layer, angleDeg: 0)
        twoFingers(&layer, angleDeg: 2)
        twoFingers(&layer, angleDeg: 10)
        twoFingers(&layer, angleDeg: 0)
        twoFingers(&layer, angleDeg: -1.5)
        twoFingers(&layer, angleDeg: -5)
        let seen = twists(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 5)
        XCTAssertEqual(seen[0], 0, accuracy: 1e-9, "começa aos 2°, sem girar nada")
        XCTAssertEqual(seen[1], 8, accuracy: 1e-9, "10° menos os 2° engolidos")
        XCTAssertEqual(seen[2], 0, accuracy: 1e-9, "dedos de volta ao ângulo em que pousaram")
        XCTAssertEqual(seen[3], 0, accuracy: 1e-9, "1,5° para o outro lado ainda é a faixa engolida")
        XCTAssertEqual(seen[4], -3, accuracy: 1e-9, "5° para o outro lado menos os 2°")
    }

    // MARK: pinça e giro misturados

    /// Quem gira o overlay aproxima um pouco os dedos sem querer. Enquanto
    /// o giro é o movimento maior, isso não é pinça: o anel não pode mudar
    /// de tamanho (e, com ele, o tamanho com que o rastreio é comparado).
    func testATwistWithSomePinchInItIsOnlyATwist() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 99, angleDeg: 3)
        twoFingers(&layer, gap: 97, angleDeg: 6)
        twoFingers(&layer, gap: 94, angleDeg: 10)
        let events = layer.takeEvents()
        XCTAssertEqual(magnifications(in: events), [],
                       "dedos 6 % mais juntos num giro de 10° é resto do giro")
        XCTAssertEqual(twists(in: events).count, 3)

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.twistEnded])
    }

    /// Alinhar o eixo é ir e voltar. Com os dedos de volta ao ângulo do
    /// começo, o resto de pinça continua sendo resto: conta o maior giro
    /// que o gesto já teve, e não o de agora.
    func testATwistThatComesBackDoesNotLetItsPinchIn() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 98, angleDeg: 8)
        twoFingers(&layer, gap: 96, angleDeg: 0.5)
        XCTAssertEqual(magnifications(in: layer.takeEvents()), [])
    }

    /// O espelho do teste acima, do lado que protege o eixo: uma pinça que
    /// abre e volta não deixa entrar o resto de giro. Conta a maior
    /// abertura que o gesto já teve, e não a de agora.
    func testAPinchThatComesBackDoesNotLetItsTwistIn() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 115, angleDeg: 1)
        twoFingers(&layer, gap: 100.5, angleDeg: 4)
        XCTAssertEqual(twists(in: layer.takeEvents()), [],
                       "4° é menos caminho de dedo que os 15 % que a pinça já abriu")
    }

    /// O contrário: quem abre a pinça gira um pouco a mão. Enquanto a pinça
    /// é o movimento maior, isso não é giro: o eixo não sai do lugar.
    func testAPinchWithSomeTwistInItIsOnlyAPinch() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 110, angleDeg: 0.5)
        twoFingers(&layer, gap: 125, angleDeg: 2)
        twoFingers(&layer, gap: 140, angleDeg: 4)
        let events = layer.takeEvents()
        XCTAssertEqual(twists(in: events), [], "4° numa pinça de 40 % é resto da pinça")
        XCTAssertEqual(magnifications(in: events).count, 3)

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded])
    }

    /// O outro movimento entra quando passa a ser o maior: abrindo e girando
    /// ao mesmo tempo, sem o giro parar, a pinça só vale quando a abertura
    /// passa de tudo o que os dedos já giraram. (Com o giro parado ela entra
    /// antes: ver "girar e depois abrir, no mesmo toque".)
    func testThePinchJoinsATwistStillGoingOnceItIsTheLargerMovement() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 10)
        twoFingers(&layer, gap: 118, angleDeg: 17)
        XCTAssertEqual(magnifications(in: layer.takeEvents()), [],
                       "18 % é menos caminho de dedo que os 17° já girados, e os dedos giraram junto")

        twoFingers(&layer, gap: 150, angleDeg: 25)
        twoFingers(&layer, gap: 170, angleDeg: 25)
        let events = layer.takeEvents()
        let seen = magnifications(in: events)
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen.first ?? 0, 1, accuracy: 1e-9, "entra aos 50 %, que passam dos 25°, sem salto")
        XCTAssertEqual(seen.last ?? 0, 1.2, accuracy: 1e-9, "70 % menos os 50 %")
        XCTAssertFalse(events.contains(.twistUndone), "o giro de 10° já era de propósito")

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded, .twistEnded])
    }

    /// Uma pinça pequena, que ainda não foi longe, dá lugar ao giro quando
    /// ele passa a ser o maior: o giro entra sem salto e a pinça é desfeita.
    func testTheTwistTakesOverASmallPinchOnceItIsTheLargerMovement() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 110, angleDeg: 0)
        twoFingers(&layer, gap: 110, angleDeg: 4)
        XCTAssertEqual(twists(in: layer.takeEvents()), [],
                       "4° ainda é menos caminho de dedo que os 10 % já abertos")

        twoFingers(&layer, gap: 110, angleDeg: 8)
        twoFingers(&layer, gap: 110, angleDeg: 12)
        twoFingers(&layer, gap: 110, angleDeg: 0)
        let events = layer.takeEvents()
        XCTAssertEqual(events.filter { $0 == .pinchUndone }.count, 1,
                       "10 % de abertura ficou para trás dos 8° de giro")
        let seen = twists(in: events)
        XCTAssertEqual(seen.count, 3)
        XCTAssertEqual(seen[0], 0, accuracy: 1e-9, "entra aos 8°, sem salto")
        XCTAssertEqual(seen[1], 4, accuracy: 1e-9, "12° menos os 8°")
        XCTAssertEqual(seen[2], 0, accuracy: 1e-9,
                       "de volta ao ângulo em que pousaram: o eixo não fica para o lado contrário")
    }

    // MARK: o movimento que fica para trás é desfeito

    /// O caso que o iPhone mostrou: os dedos pousam tremendo, o giro começa
    /// por 3°, e só então a mão abre a pinça. Assim que a pinça passa a ser
    /// o movimento maior, o giro era resto: é desfeito na hora, e a pinça
    /// segue sozinha.
    func testAPinchUndoesTheTwistThatALandingWobbleLetIn() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 3)
        twoFingers(&layer, gap: 104, angleDeg: 5)
        let before = layer.takeEvents()
        XCTAssertEqual(twists(in: before).last ?? 0, 2, accuracy: 1e-9, "o giro entrou aos 3° e está em 5°")
        XCTAssertFalse(before.contains(.twistUndone), "4 % ainda é menos que 5°")

        twoFingers(&layer, gap: 112, angleDeg: 6)
        XCTAssertEqual(layer.takeEvents(), [.pinch(magnification: 1), .twistUndone],
                       "12 % passa de 6°: a pinça entra sem salto e o giro é desfeito")

        twoFingers(&layer, gap: 150, angleDeg: 12)
        let after = layer.takeEvents()
        XCTAssertEqual(twists(in: after), [], "12° numa pinça de 50 % continua sendo resto")
        XCTAssertEqual(magnifications(in: after).last ?? 0, 1.38, accuracy: 1e-9, "50 % menos os 12 %")

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded, .twistEnded],
                       "o fim do giro só vem quando os dedos saem")
    }

    /// Uma pinça pequena não escapa: a mesma mão, parando em 1,3 vez, também
    /// tem o giro do pouso desfeito. Não é preciso abrir muito para valer.
    func testASmallPinchAlsoUndoesTheTwistOfTheLanding() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 3)
        twoFingers(&layer, gap: 104, angleDeg: 5)
        twoFingers(&layer, gap: 112, angleDeg: 6)
        twoFingers(&layer, gap: 130, angleDeg: 9)
        layer.lift()
        let events = layer.takeEvents()

        let undoneAt = events.firstIndex(of: .twistUndone)
        XCTAssertNotNil(undoneAt)
        XCTAssertEqual(twists(in: Array(events.suffix(from: undoneAt ?? 0))), [],
                       "depois de desfeito, o giro não volta nesta pinça")
        XCTAssertEqual(magnifications(in: events).last ?? 0, 1.18, accuracy: 1e-9)
    }

    /// O espelho: os dedos se afastam 8 % ao pousar e a mão gira. Assim que
    /// o giro passa a ser o maior, o anel volta ao tamanho que tinha.
    func testATwistUndoesThePinchThatCameFirst() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 108, angleDeg: 0)
        twoFingers(&layer, gap: 109, angleDeg: 3)
        let before = layer.takeEvents()
        XCTAssertEqual(magnifications(in: before).last ?? 0, 1.01, accuracy: 1e-9)
        XCTAssertFalse(before.contains(.pinchUndone), "3° ainda é menos que 9 %")

        twoFingers(&layer, gap: 110, angleDeg: 7)
        XCTAssertEqual(layer.takeEvents(), [.pinchUndone, .twist(degrees: 0)],
                       "7° passa de 10 %: o anel volta ao tamanho e o giro entra sem salto")

        twoFingers(&layer, gap: 110, angleDeg: 20)
        XCTAssertEqual(twists(in: layer.takeEvents()).last ?? 0, 13, accuracy: 1e-9)

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded, .twistEnded])
    }

    /// Desfeito não é proibido: se o giro voltar a ser o movimento maior, ele
    /// recomeça do zero, de onde os dedos estão.
    func testAnUndoneTwistBeginsAgainFromZeroOnceItIsTheLargerMovement() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 3)
        twoFingers(&layer, gap: 112, angleDeg: 6)
        XCTAssertTrue(layer.takeEvents().contains(.twistUndone))

        twoFingers(&layer, gap: 112, angleDeg: 10)
        twoFingers(&layer, gap: 112, angleDeg: 14)
        let again = twists(in: layer.takeEvents())
        XCTAssertEqual(again.count, 2)
        XCTAssertEqual(again.first ?? 1, 0, accuracy: 1e-9,
                       "10° passa dos 12 % da pinça: o giro recomeça dali, sem salto")
        XCTAssertEqual(again.last ?? 0, 4, accuracy: 1e-9)
    }

    /// Um giro de propósito, que já foi longe sozinho, não é resto de nada:
    /// abrir a pinça depois, sem tirar os dedos, não desfaz o eixo.
    func testATwistThatWentFarOnItsOwnIsKeptWhenAPinchFollows() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 5)
        twoFingers(&layer, gap: 100, angleDeg: 20)
        twoFingers(&layer, gap: 200, angleDeg: 20)
        let events = layer.takeEvents()
        XCTAssertFalse(events.contains(.twistEnded))
        XCTAssertEqual(twists(in: events).last ?? 0, 15, accuracy: 1e-9, "20° menos os 5° do começo")

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded, .twistEnded])
    }

    /// O mesmo para a pinça: depois de abrir bem o anel, girar sem tirar os
    /// dedos não desfaz o tamanho.
    func testAPinchThatWentFarOnItsOwnIsKeptWhenATwistFollows() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 105, angleDeg: 0)
        twoFingers(&layer, gap: 125, angleDeg: 0)
        twoFingers(&layer, gap: 125, angleDeg: 40)
        let events = layer.takeEvents()
        XCTAssertFalse(events.contains(.pinchEnded))
        XCTAssertEqual(magnifications(in: events).last ?? 0, 1.2, accuracy: 1e-9, "25 % menos os 5 % do começo")

        // O giro veio depois de uma pinça firme e os dedos saem sem parar:
        // pode ser a mão saindo do vidro, e é desfeito. A pinça fica.
        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.twistUndone, .pinchEnded, .twistEnded])
    }

    // MARK: girar e depois abrir, no mesmo toque

    /// O caso do iPhone: girar 40°, parar, e abrir a pinça sem tirar os
    /// dedos. A abertura (60 %) é menor que o giro (40° são 70 % na mesma
    /// medida), mas o giro já parou: desde que ele parou, os dedos só
    /// abriram. A pinça entra, sem salto, e o giro fica como está.
    func testOpeningAfterAFirmTwistHasStoppedIsAPinchEvenIfSmallerThanTheTwist() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 5)
        twoFingers(&layer, gap: 100, angleDeg: 20)
        twoFingers(&layer, gap: 100, angleDeg: 40)
        _ = layer.takeEvents()

        twoFingers(&layer, gap: 110, angleDeg: 40)
        XCTAssertEqual(magnifications(in: layer.takeEvents()), [],
                       "10 % ainda pode ser tremor de quem segura o giro")

        twoFingers(&layer, gap: 120, angleDeg: 40)
        twoFingers(&layer, gap: 140, angleDeg: 40)
        twoFingers(&layer, gap: 160, angleDeg: 40)
        let events = layer.takeEvents()
        let seen = magnifications(in: events)
        XCTAssertEqual(seen.count, 3)
        XCTAssertEqual(seen.first ?? 0, 1, accuracy: 1e-9, "entra aos 20 %, sem salto")
        XCTAssertEqual(seen.last ?? 0, 1.4, accuracy: 1e-9, "60 % menos os 20 %")
        XCTAssertFalse(events.contains(.twistUndone), "o giro de propósito fica")
        XCTAssertEqual(twists(in: events).last ?? 0, 35, accuracy: 1e-9)

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded, .twistEnded])
    }

    /// A pinça que entra depois do giro é de propósito: o giro, que é maior
    /// que ela, não a desfaz.
    func testThePinchThatFollowsAFirmTwistIsNotUndoneByIt() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 20)
        twoFingers(&layer, gap: 100, angleDeg: 40)
        twoFingers(&layer, gap: 120, angleDeg: 40)
        twoFingers(&layer, gap: 130, angleDeg: 41)
        XCTAssertFalse(layer.takeEvents().contains(.pinchUndone))
    }

    /// Quem gira aproxima os dedos. Enquanto o giro segue andando, a
    /// distância que muda junto é resto dele, por maior que fique no fim:
    /// girar 45° fechando 20 % aos poucos não encolhe o anel.
    func testTheGapThatChangesWhileTheTwistGoesOnIsNeverAPinch() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 10)
        twoFingers(&layer, gap: 95, angleDeg: 20)
        twoFingers(&layer, gap: 90, angleDeg: 30)
        twoFingers(&layer, gap: 85, angleDeg: 40)
        twoFingers(&layer, gap: 80, angleDeg: 45)
        XCTAssertEqual(magnifications(in: layer.takeEvents()), [])
    }

    /// Abrir e girar ao mesmo tempo, depois do giro, não é uma pinça clara:
    /// a abertura tem de ser o dobro do que os dedos giraram junto.
    func testOpeningWhileStillTurningAfterAFirmTwistIsNotAPinch() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 20)
        twoFingers(&layer, gap: 100, angleDeg: 40)
        twoFingers(&layer, gap: 110, angleDeg: 37)
        twoFingers(&layer, gap: 120, angleDeg: 33)
        XCTAssertEqual(magnifications(in: layer.takeEvents()), [],
                       "20 % de abertura com 7° de volta: 7° é mais que metade de 20 %")
    }

    // MARK: abrir e depois girar, no mesmo toque

    /// O espelho de girar e depois abrir: com a pinça parada, girar perto de
    /// 9° já é um giro, mesmo menor que a pinça. Entra sem salto.
    func testTurningAfterAFirmPinchHasStoppedIsATwistEvenIfSmallerThanThePinch() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 130, angleDeg: 0)
        twoFingers(&layer, gap: 160, angleDeg: 0)
        twoFingers(&layer, gap: 160, angleDeg: 5)
        XCTAssertEqual(twists(in: layer.takeEvents()), [], "5° ainda é o arco do polegar")

        twoFingers(&layer, gap: 160, angleDeg: 10)
        twoFingers(&layer, gap: 160, angleDeg: 20)
        let seen = twists(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen.first ?? 1, 0, accuracy: 1e-9, "entra aos 10°, sem salto")
        XCTAssertEqual(seen.last ?? 0, 10, accuracy: 1e-9)
    }

    /// Esse giro só fica se os dedos pararem antes de sair: parou, vale.
    func testTheTwistAfterAPinchStaysWhenTheFingersRestBeforeLeaving() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 130, angleDeg: 0)
        twoFingers(&layer, gap: 160, angleDeg: 0)
        twoFingers(&layer, gap: 160, angleDeg: 10)
        twoFingers(&layer, gap: 160, angleDeg: 20)
        layer.rest()
        _ = layer.takeEvents()

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded, .twistEnded])
    }

    /// Enquanto os dedos giram junto com a abertura, o giro não entra: é o
    /// arco do polegar de uma pinça grande.
    func testTurningWhileThePinchStillGoesIsNotATwist() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 130, angleDeg: 0)
        twoFingers(&layer, gap: 160, angleDeg: 4)
        twoFingers(&layer, gap: 200, angleDeg: 9)
        twoFingers(&layer, gap: 240, angleDeg: 14)
        XCTAssertEqual(twists(in: layer.takeEvents()), [])
    }

    // MARK: a mão saindo do vidro

    /// Medido no iPhone em 21/12/2026: depois de várias pinças num toque só
    /// (a maior fechando 48 %), a mão girou 34° ao sair do vidro, e o eixo
    /// andava 5,9°. O giro aparece na tela enquanto os dedos giram, mas como
    /// eles saem sem parar, é desfeito: o eixo volta para onde estava.
    func testTheHandTurningAsItLeavesAfterAPinchDoesNotMoveTheAxis() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 70, angleDeg: 0)
        twoFingers(&layer, gap: 52, angleDeg: 0)
        twoFingers(&layer, gap: 80, angleDeg: -1)
        _ = layer.takeEvents()

        twoFingers(&layer, gap: 87, angleDeg: -10)
        twoFingers(&layer, gap: 82, angleDeg: -24)
        twoFingers(&layer, gap: 80, angleDeg: -34)
        _ = layer.takeEvents()

        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [.twistUndone, .pinchEnded, .twistEnded])
    }

    // MARK: a parada dos dedos

    /// Medido no iPhone em 21/12/2026: um giro de 46° feito já abrindo um
    /// pouco os dedos, parado 0,7 s na tela, sumia inteiro quando os dedos
    /// abriam mais. Vale o que estava na tela quando os dedos pararam: o
    /// giro fica, e a abertura que vem depois entra como pinça.
    func testATwistTheFingersRestedOnIsNotUndoneByOpeningAfterwards() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 130, angleDeg: 20)
        twoFingers(&layer, gap: 160, angleDeg: 45)
        layer.rest()
        _ = layer.takeEvents()

        twoFingers(&layer, gap: 220, angleDeg: 45)
        twoFingers(&layer, gap: 300, angleDeg: 45)
        let events = layer.takeEvents()
        XCTAssertFalse(events.contains(.twistUndone), "o giro parou na tela: fica")
        XCTAssertEqual(magnifications(in: events).last ?? 0, 1.8, accuracy: 1e-9,
                       "a pinça entra aos 120 % e conta dali")
    }

    /// Sem a parada, o mesmo giro ainda é desfeito: os dedos abriram mais do
    /// que giraram, e ele era resto da pinça.
    func testTheSameTwistWithoutARestIsStillUndoneByALargerOpening() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 130, angleDeg: 20)
        twoFingers(&layer, gap: 160, angleDeg: 45)
        twoFingers(&layer, gap: 220, angleDeg: 45)
        twoFingers(&layer, gap: 300, angleDeg: 45)
        XCTAssertTrue(layer.takeEvents().contains(.twistUndone))
    }

    // MARK: de um dedo para dois, e de volta

    func testASecondFingerEndsTheDragWhereItWas() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(140, 100))
        _ = layer.takeEvents()

        layer.fingers(point(140, 100), point(240, 100))
        XCTAssertEqual(layer.takeEvents(), [.dragEnded(translation: CGSize(width: 40, height: 0))])

        layer.fingers(point(170, 100), point(270, 100))
        XCTAssertEqual(layer.takeEvents(), [], "com dois dedos o arrasto não volta")
    }

    /// Ao tirar a mão depois de uma pinça ou de um giro, um dedo quase
    /// sempre sai antes do outro. O que sobra não pode arrastar o anel.
    func testTheFingerLeftAfterTwoFingersDoesNotDrag() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 140)
        _ = layer.takeEvents()

        layer.fingers(point(330, 200))
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded])
        // Por mais que ande: uma leitura só não bastaria para um arrasto
        // começar, então o dedo anda várias vezes.
        layer.fingers(point(360, 230))
        layer.fingers(point(420, 260))
        layer.fingers(point(500, 300))
        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [])
    }

    func testAfterAllFingersLiftADragWorksAgain() {
        var layer = Layer()
        twoFingers(&layer)
        layer.fingers(point(350, 200))
        layer.lift()
        _ = layer.takeEvents()

        layer.fingers(point(100, 100))
        layer.fingers(point(100, 120))
        XCTAssertEqual(layer.takeEvents(), [.drag(translation: CGSize(width: 0, height: 20))])
    }

    func testPuttingTheSecondFingerBackStartsANewPinchFromThere() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 150)
        layer.fingers(point(325, 200))
        _ = layer.takeEvents()

        layer.fingers(point(325, 200), point(525, 200))
        layer.fingers(point(325, 200), point(545, 200))
        layer.fingers(point(325, 200), point(565, 200))
        let seen = magnifications(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen[1], 1.1, accuracy: 1e-9,
                       "conta da distância em que o dedo voltou: 20 % menos os 10 % do começo")
    }

    /// Um terceiro dedo pode mudar quem são os dois do par. As medidas
    /// recomeçam em vez de saltar.
    func testAThirdFingerEndsThePinchAndStartsTheMeasuresAgain() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 150)
        _ = layer.takeEvents()

        layer.fingers(point(325, 200), point(475, 200), point(600, 300))
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded])

        layer.fingers(point(325, 200), point(490, 200), point(600, 300))
        layer.fingers(point(325, 200), point(505, 200), point(600, 300))
        let seen = magnifications(in: layer.takeEvents())
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen[1], 1.1, accuracy: 1e-9, "20 % do par novo menos os 10 % do começo")
    }

    func testTwoFingersOnTheSamePointAreIgnored() {
        var layer = Layer()
        layer.fingers(point(200, 200), point(200, 200))
        layer.fingers(point(200, 200), point(260, 200))
        layer.lift()
        XCTAssertEqual(layer.events, [])
    }

    // MARK: um dedo em cima de um controle

    /// Numa pinça ou num giro, um dos dedos pode cair em cima de um botão
    /// ou de um letreiro da barra de controles. A camada só recebe o outro,
    /// e não pode tomá-lo por um arrasto: o anel sairia do lugar.
    func testAFingerDoesNotDragWhileAnotherFingerIsOnAControl() {
        var layer = Layer()
        layer.fingers(point(300, 150), withAnotherOnAControl: true)
        layer.fingers(point(380, 150), withAnotherOnAControl: true)
        XCTAssertEqual(layer.takeEvents(), [])

        // O dedo do controle sai primeiro: o que sobra não arrasta, por mais
        // que ande.
        layer.fingers(point(420, 150))
        layer.fingers(point(470, 150))
        layer.fingers(point(520, 190))
        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [])

        layer.fingers(point(100, 100))
        layer.fingers(point(100, 130))
        XCTAssertEqual(layer.takeEvents(), [.drag(translation: CGSize(width: 0, height: 30))],
                       "com todos os dedos fora, o arrasto volta")
    }

    func testAFingerLandingOnAControlEndsTheDragWhereItWas() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(140, 100))
        _ = layer.takeEvents()

        layer.fingers(point(150, 100), withAnotherOnAControl: true)
        XCTAssertEqual(layer.takeEvents(), [.dragEnded(translation: CGSize(width: 40, height: 0))])

        layer.fingers(point(200, 100), withAnotherOnAControl: true)
        layer.fingers(point(220, 100))
        XCTAssertEqual(layer.takeEvents(), [], "o arrasto não volta com o mesmo dedo")
    }

    func testAFingerLandingOnAControlEndsThePinchAndTheTwist() {
        var layer = Layer()
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 12)
        twoFingers(&layer, gap: 140, angleDeg: 12)
        _ = layer.takeEvents()

        let wider = pair(gap: 180, angleDeg: 30)
        layer.fingers(wider.0, wider.1, withAnotherOnAControl: true)
        XCTAssertEqual(layer.takeEvents(), [.pinchEnded, .twistEnded])
    }

    /// O dedo do controle sai e os dois da camada continuam no vidro,
    /// andando: a pinça e o giro não recomeçam. Só com todos os dedos fora.
    func testAfterAFingerOnAControlThePinchAndTheTwistDoNotRestartUntilAllLift() {
        var layer = Layer()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 140)
        twoFingers(&layer, gap: 150)
        let touched = pair(gap: 150)
        layer.fingers(touched.0, touched.1, withAnotherOnAControl: true)
        XCTAssertEqual(layer.takeEvents().last, .pinchEnded)

        twoFingers(&layer, gap: 150)
        twoFingers(&layer, gap: 200, angleDeg: 20)
        twoFingers(&layer, gap: 260, angleDeg: 45)
        layer.fingers(point(300, 200))
        layer.fingers(point(360, 260))
        XCTAssertEqual(layer.takeEvents(), [], "nada vale enquanto houver dedo na camada")

        layer.lift()
        twoFingers(&layer, gap: 100)
        twoFingers(&layer, gap: 130)
        XCTAssertEqual(magnifications(in: layer.takeEvents()).count, 1,
                       "com todos os dedos fora, a pinça volta")
    }

    /// Um dedo na camada e outro num controle; o do controle sai e um
    /// segundo dedo pousa na camada. Continua sem valer.
    func testASecondFingerLandingAfterAFingerOnAControlStartsNothing() {
        var layer = Layer()
        layer.fingers(point(300, 150), withAnotherOnAControl: true)
        layer.fingers(point(300, 150), point(400, 150))
        layer.fingers(point(280, 140), point(440, 170))
        layer.fingers(point(260, 120), point(480, 200))
        layer.lift()
        XCTAssertEqual(layer.takeEvents(), [])
    }

    /// Um toque que está só num controle não é assunto da camada.
    func testAFingerOnAControlAloneIsNoGesture() {
        var layer = Layer()
        layer.read([], withAnotherOnAControl: true)
        XCTAssertEqual(layer.events, [])
        XCTAssertEqual(layer.touches, HandTouches())

        layer.fingers(point(100, 100))
        layer.fingers(point(100, 130))
        XCTAssertEqual(layer.takeEvents(), [.drag(translation: CGSize(width: 0, height: 30))])
    }

    // MARK: nada fica pendente

    /// Confere, numa lista de avisos, que cada gesto que começou recebeu o
    /// seu fim, que nenhum fim veio sem começo, e que arrasto e gestos de
    /// dois dedos nunca correm juntos. Devolve os gestos que ficaram abertos.
    private func gesturesLeftOpen(in events: [HandGestureEvent],
                                  _ context: String) -> [String] {
        var isDragging = false
        var isPinching = false
        var isTwisting = false
        for event in events {
            switch event {
            case .drag:
                XCTAssertFalse(isPinching || isTwisting, "arrasto com dois dedos · \(context)")
                isDragging = true
            case .dragEnded:
                XCTAssertTrue(isDragging, "fim de arrasto sem arrasto · \(context)")
                isDragging = false
            case .pinch:
                XCTAssertFalse(isDragging, "pinça durante um arrasto · \(context)")
                isPinching = true
            case .pinchUndone:
                XCTAssertTrue(isPinching, "pinça desfeita sem pinça · \(context)")
            case .pinchEnded:
                XCTAssertTrue(isPinching, "fim de pinça sem pinça · \(context)")
                isPinching = false
            case .twist:
                XCTAssertFalse(isDragging, "giro durante um arrasto · \(context)")
                isTwisting = true
            case .twistUndone:
                XCTAssertTrue(isTwisting, "giro desfeito sem giro · \(context)")
            case .twistEnded:
                XCTAssertTrue(isTwisting, "fim de giro sem giro · \(context)")
                isTwisting = false
            }
        }
        return [(isDragging, "arrasto"), (isPinching, "pinça"), (isTwisting, "giro")]
            .filter(\.0).map(\.1)
    }

    /// Em sequências sorteadas de dedos (com semente fixa, para o teste dar
    /// sempre o mesmo), quando os dedos saem todo gesto que começou recebeu
    /// o seu fim, e a leitura volta ao começo.
    func testInRandomSequencesEveryGestureThatBeginsAlsoEnds() {
        var random = SeededGenerator(seed: 2026_12_03)
        var gesturesSeen = 0
        for sequence in 0..<400 {
            var layer = Layer()
            var fingerCount = 0
            for _ in 0..<Int.random(in: 1...14, using: &random) {
                // Metade das vezes os mesmos dedos só andam; na outra metade
                // o número de dedos muda.
                if Bool.random(using: &random) {
                    fingerCount = Int.random(in: 0...3, using: &random)
                }
                let points = (0..<fingerCount).map { _ in
                    point(.random(in: 0...800, using: &random), .random(in: 0...400, using: &random))
                }
                layer.read(points, withAnotherOnAControl: Int.random(in: 0..<16, using: &random) == 0)
            }
            layer.lift()

            gesturesSeen += layer.events.count
            XCTAssertEqual(gesturesLeftOpen(in: layer.events, "sequência \(sequence)"), [],
                           "sequência \(sequence)")
            XCTAssertEqual(layer.touches, HandTouches(), "sequência \(sequence)")
        }
        XCTAssertGreaterThan(gesturesSeen, 300, "o sorteio tem de gerar gestos de verdade")
    }

    /// Um exemplo passo a passo da mesma regra: arrasto; giro, e depois a
    /// pinça junto; terceiro dedo, com uma pinça nova; um dedo que sobra.
    func testEveryGestureThatBeginsAlsoEnds() {
        var layer = Layer()
        layer.fingers(point(100, 100))
        layer.fingers(point(160, 100))
        twoFingers(&layer, gap: 100, angleDeg: 0)
        twoFingers(&layer, gap: 100, angleDeg: 25)
        twoFingers(&layer, gap: 160, angleDeg: 25)
        layer.fingers(point(400, 200), point(480, 200), point(500, 320))
        layer.fingers(point(400, 200), point(520, 260), point(500, 320))
        layer.fingers(point(520, 260))
        layer.lift()

        let begun = layer.events
        XCTAssertEqual(begun.filter { if case .dragEnded = $0 { true } else { false } }.count, 1)
        XCTAssertEqual(begun.filter { $0 == .pinchEnded }.count, 2)
        XCTAssertEqual(begun.filter { $0 == .twistEnded }.count, 1)
        XCTAssertEqual(begun.last, .pinchEnded)
        XCTAssertEqual(gesturesLeftOpen(in: begun, "exemplo"), [])
        XCTAssertEqual(layer.touches, HandTouches(), "sem dedos, a leitura é a do começo")
    }
}

/// Sorteio que dá sempre a mesma sequência a partir da mesma semente
/// (SplitMix64), para um teste com dados sorteados ser repetível.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
