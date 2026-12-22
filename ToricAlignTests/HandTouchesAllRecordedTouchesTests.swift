import XCTest
@testable import ToricAlign

/// Cirurgia: a regra dos dois dedos diante de todos os toques gravados no
/// iPhone 12 Pro em 21 e 22/12/2026 (185 toques, em sete sessões).
///
/// A intenção de cada toque não foi gravada. Foi deduzida do movimento maior
/// dos dedos (abrir ou fechar contra girar), menos nos toques de
/// `intentKnownFromTheSession`, em que o que a pessoa disse ter feito, ou o
/// desenho do toque, diz outra coisa.
final class HandTouchesAllRecordedTouchesTests: XCTestCase {

    /// Toques em que o movimento maior não diz a intenção.
    private enum KnownIntent {
        /// Só pinças, e a mão girou ao sair do vidro (dito por quem fez).
        case pinchesThenTheHandTurnedLeaving
        /// Pinça e giro de propósito no mesmo toque, numa ordem ou na outra.
        case pinchAndTwist
        /// Não se sabe se a pessoa quis os dois movimentos: os dedos
        /// fecharam bastante junto com o giro, ou giraram no fim de uma
        /// pinça e saíram sem parar.
        case unclear
    }

    private static let intentKnownFromTheSession: [String: KnownIntent] = [
        "2026/7": .pinchesThenTheHandTurnedLeaving,
        "1907/5": .pinchAndTwist,
        "2057/27": .pinchAndTwist, "2057/30": .pinchAndTwist, "2057/33": .pinchAndTwist,
        "2057/38": .pinchAndTwist, "2057/43": .pinchAndTwist, "2057/52": .pinchAndTwist,
        "2057/57": .pinchAndTwist, "2057/60": .pinchAndTwist,
        "2038/17": .unclear, "2057/31": .unclear, "2057/35": .unclear,
        "2057/36": .unclear, "2057/58": .unclear, "2057/61": .unclear,
        "2057/83": .unclear, "1206/21": .pinchAndTwist,
    ]

    private func pinches() throws -> [RecordedTouch] {
        try RecordedTouch.all().filter {
            switch Self.intentKnownFromTheSession[$0.name] {
            case .pinchesThenTheHandTurnedLeaving: true
            case .pinchAndTwist, .unclear: false
            case nil: $0.isMostlyAPinch
            }
        }
    }

    private func twists() throws -> [RecordedTouch] {
        try RecordedTouch.all().filter {
            Self.intentKnownFromTheSession[$0.name] == nil && !$0.isMostlyAPinch
        }
    }

    private func touch(_ name: String) throws -> RecordedTouch {
        try XCTUnwrap(try RecordedTouch.all().first { $0.name == name }, "não há toque \(name)")
    }

    // MARK: o arquivo

    func testTheFixtureHoldsEveryRecordedTouch() throws {
        let touches = try RecordedTouch.all()

        XCTAssertEqual(touches.count, 185)
        XCTAssertEqual(touches.map(\.readings.count).reduce(0, +), 19405)
        XCTAssertEqual(try pinches().count, 94)
        XCTAssertEqual(try twists().count, 74)
    }

    // MARK: o que a regra tem de garantir

    /// As pinças gravadas terminam com o eixo onde estava (a menos de
    /// 0,05°), mesmo as que tiveram arco de polegar ou a mão girando ao
    /// sair. A exceção conhecida está em "defeitos abertos".
    func testTheRecordedPinchesLeaveTheAxisWhereItWas() throws {
        for touch in try pinches() where touch.name != "1754/20" {
            let outcome = touch.replayed(from: 12.5)

            XCTAssertEqual(outcome.rotationChangeDeg, 0, accuracy: 0.05,
                           "a pinça \(touch.name) deixou o eixo girado")
        }
    }

    /// Os giros gravados não mudam o tamanho do anel (a menos de 0,5 %),
    /// mesmo com os dedos se fechando até 57 % junto com o giro.
    func testTheRecordedTwistsLeaveTheRingSizeAsItWas() throws {
        for touch in try twists() where !["2038/15", "1206/1"].contains(touch.name) {
            let outcome = touch.replayed()

            XCTAssertEqual(outcome.ringFactor, 1, accuracy: 0.005,
                           "o giro \(touch.name) mudou o tamanho do anel")
        }
    }

    /// Girar, parar e abrir (ou fechar), sem tirar os dedos: o giro fica e o
    /// anel muda. Seis toques do iPhone, mais o primeiro em que isso falhou.
    func testTheRecordedTwistThenOpenKeepsBoth() throws {
        for name in ["1907/5", "2057/27", "2057/30", "2057/33", "2057/38", "2057/43", "2057/52"] {
            let outcome = try touch(name).replayed()

            XCTAssertGreaterThan(abs(outcome.rotationChangeDeg), 25, "\(name): o giro ficou")
            XCTAssertGreaterThan(abs(outcome.ringFactor - 1), 0.25, "\(name): o anel mudou")
        }
    }

    /// Medido no iPhone: um giro de 46° feito já abrindo um pouco os dedos,
    /// parado 0,7 s na tela, sumia inteiro quando os dedos abriam mais.
    func testTheTwistTheFingersRestedOnSurvivesTheOpeningThatFollows() throws {
        let outcome = try touch("2057/43").replayed()

        XCTAssertEqual(outcome.rotationChangeDeg, -46, accuracy: 2)
        XCTAssertEqual(outcome.ringFactor, 2.25, accuracy: 0.15,
                       "os dedos foram de 206,6 a 464,4 pontos: 2,25 vezes, menos o começo")
    }

    /// Abrir, parar e girar, sem tirar os dedos: no iPhone o giro de 92°
    /// rendia 28°, e o de 65° rendia 36°. Agora perde só o começo.
    func testTheRecordedOpenThenTwistKeepsMostOfTheTwist() throws {
        for (name, fingersTurnedDeg) in [("2057/57", 92.0), ("2057/60", 63.0)] {
            let outcome = try touch(name).replayed()

            XCTAssertEqual(abs(outcome.rotationChangeDeg), fingersTurnedDeg, accuracy: 10,
                           "\(name): o giro ficou quase inteiro")
            XCTAssertGreaterThan(outcome.ringFactor, 1.1, "\(name): a pinça também")
        }
    }

    /// Só pinças num toque de 15 s (a maior fechando 48 %), e a mão girou
    /// 34° ao sair do vidro. O eixo andava 5,9°. Agora o giro aparece na
    /// tela enquanto a mão gira, e é desfeito quando os dedos saem sem parar.
    func testTheHandTurningAsItLeavesAfterPinchesDoesNotMoveTheAxis() throws {
        let outcome = try touch("2026/7").replayed()

        XCTAssertEqual(outcome.rotationChangeDeg, 0, accuracy: 1e-9)
    }

    /// Doze giros de 70° a 100°, soltos do jeito natural (sessão das 20:57):
    /// o giro fica onde a mão o deixou, descontado o começo do gesto.
    func testTheTwistsReleasedNaturallyStayWhereTheHandLeftThem() throws {
        let released = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "12", "13"]
        for number in released {
            let touch = try touch("2057/\(number)")
            let fingersTurnedDeg = try XCTUnwrap(touch.fingerTravel.last).turnDeg

            let outcome = touch.replayed()

            XCTAssertEqual(abs(outcome.rotationChangeDeg), abs(fingersTurnedDeg), accuracy: 10,
                           "o giro 2057/\(number) não ficou onde a mão o deixou")
        }
    }

    /// Nove giros de 20° a 123° feitos com a regra da parada já no iPhone
    /// (sessão das 12:06 de 22/12): também ficam onde a mão os deixou.
    func testTheTwistsOfTheCheckingSessionStayWhereTheHandLeftThem() throws {
        for number in ["8", "10", "16", "17", "18", "19", "22", "24", "25"] {
            let touch = try touch("1206/\(number)")
            let fingersTurnedDeg = try XCTUnwrap(touch.fingerTravel.last).turnDeg

            let outcome = touch.replayed()

            XCTAssertEqual(abs(outcome.rotationChangeDeg), abs(fingersTurnedDeg), accuracy: 10,
                           "o giro 1206/\(number) não ficou onde a mão o deixou")
        }
    }

    /// Um dedo saiu e voltou 0,1 s depois do pouso, e o giro veio com o par
    /// novo. O iPhone mostrou 130,69° de giro, e refazer o toque dá o mesmo.
    func testATwistWhoseFingerLeftAndCameBackStays() throws {
        let outcome = try touch("1206/9").replayed()

        XCTAssertEqual(outcome.rotationChangeDeg, 130.69, accuracy: 0.05)
    }

    /// Três giros levados a perto de 95° e trazidos de volta de propósito,
    /// com os dedos firmes no vidro: o eixo volta para perto de onde estava.
    /// Guarda contra uma regra de saída da mão que tome isto por desgiro.
    func testTheTwistsBroughtBackOnPurposeEndNearWhereTheyBegan() throws {
        for number in ["14", "15", "16"] {
            let outcome = try touch("2057/\(number)").replayed()

            XCTAssertGreaterThan(outcome.largestRotationChangeDeg, 75, "2057/\(number) girou")
            XCTAssertLessThan(abs(outcome.rotationChangeDeg), 5, "e 2057/\(number) voltou")
        }
    }

    /// Abrir e fechar várias vezes num toque de 22 s, com os dedos chegando a
    /// 35 % da distância do pouso. A mão girou no máximo 17°, sempre junto
    /// com a pinça. O eixo andava até 6,1° na tela e ficava até 1° fora nas
    /// paradas; só terminava no lugar porque a mão também voltava.
    func testTheLongRunOfPinchesNeverMovesTheAxisOnTheScreen() throws {
        let outcome = try touch("1206/14").replayed()

        XCTAssertLessThan(outcome.ringFactor, 0.85, "as pinças valeram")
        XCTAssertEqual(outcome.largestRotationChangeDeg, 0, accuracy: 0.05)
    }

    /// Os dois giros gravados com o olho travado, soltos do jeito natural.
    func testTheTwistsRecordedWithTheEyeTrackedStay() throws {
        for name in ["1206/5", "1206/6"] {
            let touch = try touch(name)
            let fingersTurnedDeg = try XCTUnwrap(touch.fingerTravel.last).turnDeg

            let outcome = touch.replayed(trackerOwnsSize: true)

            XCTAssertEqual(abs(outcome.rotationChangeDeg), abs(fingersTurnedDeg), accuracy: 10,
                           "o giro \(name) não ficou onde a mão o deixou")
        }
    }

    // MARK: defeitos abertos, medidos no aparelho em 21 e 22/12/2026

    /// Uma pinça da primeira sessão em que a mão girou com a pinça parada e
    /// os dedos pararam antes de sair: o eixo fica 3,6° fora. Pela posição
    /// dos dedos isso é igual a abrir, parar e girar de propósito.
    func testOpenDefect_APinchWhoseHandTurnedAndRestedLeavesTheAxisTurned() throws {
        let outcome = try touch("1754/20").replayed()

        XCTAssertLessThan(abs(outcome.rotationChangeDeg), 4, "o defeito não pode crescer")
        XCTExpectFailure("defeito aberto: giro com a pinça parada, seguido de parada, vale como giro")
        XCTAssertEqual(outcome.rotationChangeDeg, 0, accuracy: 0.05)
    }

    /// Giro de 72° em que os dedos fecharam 18 % em 0,2 s ao pousar. A regra
    /// toma o fechamento por pinça de propósito: o anel muda 4 %.
    func testOpenDefect_ATwistThatLandsClosingTheFingersChangesTheRing() throws {
        let outcome = try touch("2038/15").replayed()

        XCTExpectFailure("defeito aberto: a pinça fica firme nos primeiros instantes do toque")
        XCTAssertEqual(outcome.ringFactor, 1, accuracy: 0.005)
    }

    /// Quatro giros de ida e volta num toque só: no fim de um deles os dedos
    /// se abriram de 22 % a 64 % além do pouso, e a regra tomou isso por
    /// pinça. O anel termina 4,5 % menor; o eixo fica certo.
    func testOpenDefect_TheFingersSpreadingAtTheEndOfATwistChangeTheRing() throws {
        let outcome = try touch("1206/1").replayed()

        XCTAssertEqual(outcome.ringFactor, 1, accuracy: 0.05, "o defeito não pode crescer")
        XCTExpectFailure("defeito aberto: abrir os dedos no fim de um giro vale como pinça")
        XCTAssertEqual(outcome.ringFactor, 1, accuracy: 0.005)
    }

    /// Giro levado a 88° e parado; a mão desgirou 70° ao sair, e os dedos
    /// ainda pararam antes de soltar. O eixo termina em 17°. Pela posição
    /// dos dedos não dá para separar isto de um giro de volta de propósito.
    func testOpenDefect_TheHandUntwistingAsItLeavesTakesTheTwistBack() throws {
        let outcome = try touch("2038/18").replayed()

        XCTExpectFailure("defeito aberto: a saída da mão depois de um giro desfaz o giro")
        XCTAssertGreaterThan(abs(outcome.rotationChangeDeg), 80)
    }
}
