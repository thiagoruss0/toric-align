import XCTest
import UIKit.UIGestureRecognizerSubclass
@testable import ToricAlign

/// Cirurgia: a ponte entre os toques do iOS e a leitura dos gestos
/// (`HandGestureRecognizer`).
///
/// Um toque de verdade só o iOS fabrica, então aqui o reconhecedor recebe
/// pontos pelo mesmo caminho por onde os toques chegam. Prova o que ele faz
/// quando o iOS interrompe os toques. Que o iOS entrega os dedos, e quais,
/// é conferido no simulador.
@MainActor
final class HandGestureRecognizerTests: XCTestCase {

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y)
    }

    /// Um reconhecedor que guarda os avisos que entregou.
    private func recognizerCollecting(into events: EventLog) -> HandGestureRecognizer {
        let recognizer = HandGestureRecognizer()
        recognizer.onEvent = { events.all.append($0) }
        return recognizer
    }

    private final class EventLog {
        var all: [HandGestureEvent] = []
    }

    /// Uma chamada, um gesto do sistema: o iOS toma os toques e zera o
    /// reconhecedor, sem dizer que os dedos saíram. O gesto em curso tem de
    /// receber o fim mesmo assim, para o arrasto seguinte não partir da base
    /// do anterior.
    func testWhenTheSystemTakesTheTouchesTheDragInProgressEnds() {
        let events = EventLog()
        let recognizer = recognizerCollecting(into: events)

        recognizer.read(fingerPoints: [point(100, 100)], fingersElsewhere: false)
        recognizer.read(fingerPoints: [point(140, 100)], fingersElsewhere: false)
        recognizer.reset()

        XCTAssertEqual(events.all, [
            .drag(translation: CGSize(width: 40, height: 0)),
            .dragEnded(translation: CGSize(width: 40, height: 0)),
        ])
    }

    func testWhenTheSystemTakesTheTouchesThePinchInProgressEnds() {
        let events = EventLog()
        let recognizer = recognizerCollecting(into: events)

        recognizer.read(fingerPoints: [point(350, 200), point(450, 200)], fingersElsewhere: false)
        recognizer.read(fingerPoints: [point(330, 200), point(470, 200)], fingersElsewhere: false)
        recognizer.reset()

        // O primeiro aviso de uma pinça vale 1: ela conta de onde começou.
        XCTAssertEqual(events.all, [.pinch(magnification: 1), .pinchEnded])
    }

    func testWhenTheSystemTakesTheTouchesTheTwistInProgressEnds() {
        let events = EventLog()
        let recognizer = recognizerCollecting(into: events)

        recognizer.read(fingerPoints: [point(350, 200), point(450, 200)], fingersElsewhere: false)
        recognizer.read(fingerPoints: [point(400, 150), point(400, 250)], fingersElsewhere: false)
        recognizer.reset()

        XCTAssertEqual(events.all.count, 2)
        XCTAssertEqual(events.all.last, .twistEnded)
    }

    private typealias FingerPose = (gap: Double, angleDeg: Double)

    /// Passa dois dedos por cada ponto de `path`, um quadro de tela por
    /// leitura. A última leitura é a de `end`, na hora do sistema.
    private func moveTwoFingers(_ recognizer: HandGestureRecognizer, through path: [FingerPose],
                                lastReadingAt end: TimeInterval) {
        for (index, pose) in path.enumerated() {
            let angle = pose.angleDeg * .pi / 180
            let reach = CGSize(width: cos(angle) * pose.gap / 2, height: sin(angle) * pose.gap / 2)
            recognizer.read(fingerPoints: [point(400 - reach.width, 200 - reach.height),
                                           point(400 + reach.width, 200 + reach.height)],
                            fingersElsewhere: false, at: end - Double(path.count - 1 - index) / 60)
        }
    }

    /// Abrir a pinça e depois girar 40°: esse giro só fica se os dedos
    /// pararem antes de sair.
    private let openThenTwist: [FingerPose] = [(100, 0), (130, 0), (160, 0), (160, 10), (160, 25), (160, 40)]

    /// Uma chamada chega com os dedos parados no vidro há um segundo: o giro
    /// que a tela mostrava fica, como ficaria se os dedos tivessem saído.
    func testWhenTheSystemTakesTheTouchesOfFingersAtRestTheTwistStays() {
        let events = EventLog()
        let recognizer = recognizerCollecting(into: events)

        moveTwoFingers(recognizer, through: openThenTwist, lastReadingAt: ProcessInfo.processInfo.systemUptime - 1)
        recognizer.reset()

        XCTAssertFalse(events.all.contains(.twistUndone))
        XCTAssertEqual(events.all.suffix(2), [.pinchEnded, .twistEnded])
    }

    /// A chamada chega com os dedos ainda girando: ninguém parou no giro, e
    /// ele é desfeito. A última leitura vem um pouco à frente do relógio para
    /// a demora do teste não contar como parada.
    func testWhenTheSystemTakesTheTouchesOfMovingFingersTheWaitingTwistIsUndone() {
        let events = EventLog()
        let recognizer = recognizerCollecting(into: events)

        moveTwoFingers(recognizer, through: openThenTwist, lastReadingAt: ProcessInfo.processInfo.systemUptime + 10)
        recognizer.reset()

        XCTAssertEqual(events.all.suffix(3), [.twistUndone, .pinchEnded, .twistEnded])
    }

    /// Com o olho travado a pinça não age, e quem sabe disso é a tela: o
    /// reconhecedor passa o recado para a leitura dos dedos.
    func testTheRecognizerTellsTheReadingThatTheTrackerOwnsTheSize() {
        for trackerOwnsSize in [false, true] {
            let events = EventLog()
            let recognizer = recognizerCollecting(into: events)
            recognizer.trackerOwnsSize = trackerOwnsSize

            moveTwoFingers(recognizer, through: [(100, 0), (118, 0), (118, 15), (118, 40)],
                           lastReadingAt: 100)
            recognizer.read(fingerPoints: [], fingersElsewhere: false, at: 100 + 1.0 / 60)

            XCTAssertEqual(events.all.contains(.twistUndone), !trackerOwnsSize)
        }
    }

    func testAfterTheSystemTookTheTouchesTheNextDragCountsFromItsOwnStart() {
        let events = EventLog()
        let recognizer = recognizerCollecting(into: events)

        recognizer.read(fingerPoints: [point(100, 100)], fingersElsewhere: false)
        recognizer.read(fingerPoints: [point(140, 100)], fingersElsewhere: false)
        recognizer.reset()
        events.all = []

        recognizer.read(fingerPoints: [point(300, 300)], fingersElsewhere: false)
        recognizer.read(fingerPoints: [point(300, 320)], fingersElsewhere: false)
        XCTAssertEqual(events.all, [.drag(translation: CGSize(width: 0, height: 20))])
    }
}
