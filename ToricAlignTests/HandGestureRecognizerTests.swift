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
