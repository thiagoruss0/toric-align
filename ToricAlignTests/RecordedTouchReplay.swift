import XCTest
@testable import ToricAlign

/// Um toque de dois dedos gravado no iPhone pelo diário de gestos, leitura
/// por leitura, e o que a regra da tela de Cirurgia faz com ele.
///
/// Os toques ficam em `Fixtures/toques-gravados.csv`. Refazer o toque passa
/// as leituras pelo mesmo código que roda no aparelho (`HandTouches` e
/// `OverlayHandGestures`): não há cópia da regra aqui.
///
/// Reproduz o que os dedos fizeram. Não reproduz o que a pessoa faria vendo
/// outra resposta na tela.
struct RecordedTouch {
    /// Uma leitura. Sem `fingers`, havia um dedo só no vidro naquele
    /// instante, e o par que vem depois é um par novo.
    struct Reading {
        let timeMs: Int
        let fingers: (gap: CGFloat, angleDeg: Double)?
    }

    /// O que a regra deixou no fim do toque.
    struct Outcome {
        /// Tamanho do anel no fim, sobre o tamanho no começo.
        let ringFactor: CGFloat
        /// O quanto o giro do overlay terminou longe de onde começou (graus).
        let rotationChangeDeg: Double
        /// O mais longe que o giro do overlay chegou a ficar de onde
        /// começou, em qualquer instante do toque (graus).
        let largestRotationChangeDeg: Double
        /// O giro do overlay depois de cada leitura, sobre o do começo.
        let rotationChangeByReading: [Double]
        let events: [HandGestureEvent]
    }

    /// Sessão (hora da abertura do app, UTC) e número do toque nela.
    let name: String
    let readings: [Reading]
    /// O instante em que o último dedo saiu do vidro.
    let liftTimeMs: Int

    // MARK: o que os dedos fizeram

    /// O maior afastamento ou aproximação dos dedos, como fração da
    /// distância do pouso, e o maior giro, em radianos: a mesma medida que
    /// a regra usa. Conta o primeiro par do toque.
    var largestFingerTravel: (gap: Double, turnRad: Double) {
        var largest = (gap: 0.0, turnRad: 0.0)
        for travel in fingerTravel {
            largest.gap = max(largest.gap, abs(travel.gap))
            largest.turnRad = max(largest.turnRad, abs(travel.turnDeg) * .pi / 180)
        }
        return largest
    }

    /// Para cada leitura do primeiro par: o instante, o quanto a distância
    /// mudou desde o pouso (fração, com sinal) e o quanto os dedos giraram
    /// (graus, com sinal).
    var fingerTravel: [(timeMs: Int, gap: Double, turnDeg: Double)] {
        var travel: [(timeMs: Int, gap: Double, turnDeg: Double)] = []
        var start: (gap: CGFloat, angleDeg: Double)?
        var lastAngleDeg = 0.0
        var turnDeg = 0.0
        for reading in readings {
            guard let fingers = reading.fingers else { break }
            let first = start ?? fingers
            if start == nil {
                start = fingers
                lastAngleDeg = fingers.angleDeg
            }
            let step = fingers.angleDeg - lastAngleDeg
            turnDeg += step - 360 * (step / 360).rounded()
            lastAngleDeg = fingers.angleDeg
            travel.append((reading.timeMs, Double(fingers.gap / first.gap) - 1, turnDeg))
        }
        return travel
    }

    /// Os dedos abriram ou fecharam mais do que giraram, na medida da regra.
    var isMostlyAPinch: Bool {
        largestFingerTravel.gap > largestFingerTravel.turnRad
    }

    // MARK: o que a regra fez

    /// Passa o toque pela regra, com o overlay girado em `startDeg`. Com
    /// `trackerOwnsSize`, o olho estava travado e a pinça não agia.
    func replayed(from startDeg: Double = 0, trackerOwnsSize: Bool = false) -> Outcome {
        var touches = HandTouches()
        var hand = OverlayHandGestures()
        var rotationDeg = startDeg
        var ringFactor: CGFloat = 1
        var ringBeforePinch: CGFloat?
        var events: [HandGestureEvent] = []
        var rotationByReading: [Double] = []
        var largest = 0.0

        func apply(_ event: HandGestureEvent) {
            switch event {
            case let .pinch(magnification):
                let base = ringBeforePinch ?? ringFactor
                ringBeforePinch = base
                ringFactor = base * magnification
            case .pinchUndone:
                ringFactor = ringBeforePinch ?? ringFactor
                ringBeforePinch = nil
            case .pinchEnded:
                ringBeforePinch = nil
            case let .twist(degrees):
                let step = hand.twisting(from: rotationDeg, gestureDeg: degrees)
                hand = step.hand
                rotationDeg = step.rotationDeg
            case .twistUndone:
                let step = hand.undoingTwist(from: rotationDeg)
                hand = step.hand
                rotationDeg = step.rotationDeg
            case .twistEnded:
                hand = hand.afterTwistEnded()
            case .drag, .dragEnded:
                break
            }
            largest = max(largest, abs(rotationDeg - startDeg))
        }

        let center = CGPoint(x: 400, y: 200)
        for reading in readings {
            let step = touches.updated(to: Self.points(for: reading.fingers, around: center),
                                       trackerOwnsSize: trackerOwnsSize, at: Double(reading.timeMs) / 1000)
            touches = step.touches
            step.events.forEach(apply)
            events += step.events
            rotationByReading.append(rotationDeg - startDeg)
        }
        let lift = touches.updated(to: [], at: Double(liftTimeMs) / 1000)
        lift.events.forEach(apply)
        events += lift.events
        return Outcome(ringFactor: ringFactor, rotationChangeDeg: rotationDeg - startDeg,
                       largestRotationChangeDeg: largest,
                       rotationChangeByReading: rotationByReading, events: events)
    }

    private static func points(for fingers: (gap: CGFloat, angleDeg: Double)?,
                               around center: CGPoint) -> [CGPoint] {
        guard let fingers else { return [center] }
        let angle = fingers.angleDeg * .pi / 180
        let reach = CGSize(width: CGFloat(cos(angle)) * fingers.gap / 2,
                           height: CGFloat(sin(angle)) * fingers.gap / 2)
        return [CGPoint(x: center.x - reach.width, y: center.y - reach.height),
                CGPoint(x: center.x + reach.width, y: center.y + reach.height)]
    }

    // MARK: leitura do arquivo

    /// Todos os toques gravados, na ordem em que foram feitos.
    static func all() throws -> [RecordedTouch] {
        let bundle = Bundle(for: RecordedTouchFixtureAnchor.self)
        let url = try XCTUnwrap(bundle.url(forResource: "toques-gravados", withExtension: "csv"),
                                "o arquivo dos toques gravados não está no pacote de testes")
        let text = try String(contentsOf: url, encoding: .utf8)
        var touches: [RecordedTouch] = []
        var name = ""
        var readings: [Reading] = []
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: ";", omittingEmptySubsequences: false)
            guard fields.count == 5, let timeMs = Int(fields[2]) else {
                throw FixtureError.badLine(String(line))
            }
            let lineName = "\(fields[0])/\(fields[1])"
            if lineName != name {
                guard readings.isEmpty else { throw FixtureError.touchWithoutItsEnd(name) }
                name = lineName
            }
            if fields[3] == "saida" {
                touches.append(RecordedTouch(name: name, readings: readings, liftTimeMs: timeMs))
                readings = []
            } else if let gap = Double(fields[3]), let angleDeg = Double(fields[4]) {
                readings.append(Reading(timeMs: timeMs, fingers: (CGFloat(gap), angleDeg)))
            } else if fields[3].isEmpty, fields[4].isEmpty {
                readings.append(Reading(timeMs: timeMs, fingers: nil))
            } else {
                throw FixtureError.badLine(String(line))
            }
        }
        guard readings.isEmpty else { throw FixtureError.touchWithoutItsEnd(name) }
        return touches
    }

    enum FixtureError: Error {
        case badLine(String)
        case touchWithoutItsEnd(String)
    }
}

/// Só serve para achar o pacote de testes, onde está o arquivo dos toques.
private final class RecordedTouchFixtureAnchor {}
