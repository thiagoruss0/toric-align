import XCTest
@testable import ToricAlign

/// Cirurgia: a regra dos dois dedos diante de gestos de verdade, gravados
/// no iPhone 12 Pro em 21/12/2026 pelo diário de gestos (versão 0.3.13).
/// Cada par é a distância entre os dois dedos (pontos) e o ângulo da linha
/// que os liga (graus), leitura por leitura, do pouso até a saída.
///
/// Prova que a regra aguenta a mão real nestes dois gestos. Não prova a
/// intenção de quem fez o gesto: ela foi deduzida do movimento maior.
final class HandTouchesRecordedGesturesTests: XCTestCase {

    /// Refaz o gesto com dois dedos em volta de um centro fixo e devolve
    /// os avisos, com os da saída dos dedos no fim.
    private func events(replaying samples: [(gap: CGFloat, angleDeg: Double)]) -> [HandGestureEvent] {
        var touches = HandTouches()
        var events: [HandGestureEvent] = []
        let center = CGPoint(x: 400, y: 200)
        for sample in samples {
            let angle = sample.angleDeg * .pi / 180
            let reach = CGSize(width: CGFloat(cos(angle)) * sample.gap / 2,
                               height: CGFloat(sin(angle)) * sample.gap / 2)
            let step = touches.updated(to: [
                CGPoint(x: center.x - reach.width, y: center.y - reach.height),
                CGPoint(x: center.x + reach.width, y: center.y + reach.height),
            ])
            touches = step.touches
            events += step.events
        }
        return events + touches.updated(to: []).events
    }

    private func lastTwist(in events: [HandGestureEvent]) -> Double? {
        events.compactMap { if case let .twist(value) = $0 { value } else { nil } }.last
    }

    private func lastMagnification(in events: [HandGestureEvent]) -> CGFloat? {
        events.compactMap { if case let .pinch(value) = $0 { value } else { nil } }.last
    }

    /// O giro do overlay ao longo de um gesto, aviso por aviso, pela conta
    /// que a tela de Cirurgia usa. O último é o giro com que o gesto acaba.
    private func overlayRotations(through events: [HandGestureEvent],
                                  from startDeg: Double) -> [Double] {
        var hand = OverlayHandGestures()
        var rotationDeg = startDeg
        var seen = [startDeg]
        for event in events {
            switch event {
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
            case .drag, .dragEnded, .pinch, .pinchUndone, .pinchEnded:
                break
            }
            seen.append(rotationDeg)
        }
        return seen
    }

    /// Uma pinça que abriu os dedos até 2,7 vezes. O polegar pousou
    /// tremendo 3° e fez um arco de 27° ao abrir a mão. Com a primeira
    /// regra o eixo girava até 23,6° no meio do gesto.
    func testARecordedPinchLeavesTheAxisWhereItWas() throws {
        let events = events(replaying: Self.pinchWithAThumbArc)
        let rotations = overlayRotations(through: events, from: 12.5)

        XCTAssertTrue(events.contains(.twistUndone),
                      "o giro que o tremor do pouso deixou entrar tem de ser desfeito")
        XCTAssertEqual(try XCTUnwrap(rotations.last), 12.5, accuracy: 1e-9,
                       "o eixo termina no ângulo em que começou")
        XCTAssertLessThan(rotations.map { abs($0 - 12.5) }.max() ?? 0, 5,
                          "e, no meio do gesto, não chega a sair 5° do lugar")
        XCTAssertEqual(try XCTUnwrap(lastMagnification(in: events)), 1.43, accuracy: 0.01,
                       "a pinça continua valendo o que os dedos abriram")
    }

    /// A mesma pinça, parando em 1,5 vez: as 6 primeiras leituras e os dedos
    /// saem. Com a regra que esperava a pinça chegar ao dobro do giro, este
    /// gesto deixava o eixo 11,8° fora (achado da revisão de 21/12/2026).
    func testTheSameRecordedPinchStoppedEarlyAlsoLeavesTheAxisWhereItWas() throws {
        let events = events(replaying: Array(Self.pinchWithAThumbArc.prefix(6)))
        let rotations = overlayRotations(through: events, from: 12.5)

        XCTAssertEqual(try XCTUnwrap(rotations.last), 12.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(lastMagnification(in: events)), 1.24, accuracy: 0.01)
    }

    /// Um giro de quase 60°. Os dedos se juntaram 11 % logo no pouso, antes
    /// de girar. O tamanho do anel não pode ficar com esse resto.
    func testARecordedTwistLeavesTheRingSizeWhereItWas() throws {
        let events = events(replaying: Self.twistWithAPinchAtLanding)

        let undoneAt = try XCTUnwrap(events.firstIndex(of: .pinchUndone),
                                     "a pinça do pouso tem de ser desfeita")
        let pinchesAfter = events.suffix(from: undoneAt).filter {
            if case .pinch = $0 { true } else { false }
        }
        XCTAssertEqual(pinchesAfter, [], "e não volta neste giro")
        XCTAssertEqual(try XCTUnwrap(lastTwist(in: events)), -11.4, accuracy: 0.1,
                       "o giro continua valendo o que os dedos giraram")
    }

    // MARK: gestos gravados

    /// Toque 4 do registro.
    private static let pinchWithAThumbArc: [(gap: CGFloat, angleDeg: Double)] = [
        (116.94, -105.54), (117.11, -102.49), (131.53, -97.72), (148.03, -94.00), (162.42, -91.88),
        (175.68, -90.65), (188.01, -89.39), (200.11, -88.09), (232.01, -84.64), (250.28, -83.50),
        (263.95, -83.04), (278.21, -82.77), (282.81, -82.41), (288.31, -81.76), (295.27, -81.04),
        (302.39, -80.23), (307.95, -79.71), (311.65, -79.40), (312.17, -79.23), (313.01, -79.07),
        (313.40, -79.02), (313.79, -78.98), (313.85, -78.92), (314.18, -78.93), (314.57, -78.88),
        (308.43, -79.92), (297.13, -81.68), (287.10, -83.06), (277.59, -83.86), (268.50, -84.66),
        (259.49, -85.43), (250.91, -86.12), (244.38, -86.79), (239.93, -87.29), (234.49, -87.88),
        (232.75, -88.44), (229.67, -89.75), (227.68, -90.59), (225.08, -91.53), (222.49, -92.15),
        (220.27, -92.86), (218.39, -93.41), (214.91, -94.18), (213.98, -94.47), (213.43, -94.84),
        (213.51, -95.11), (213.27, -95.38), (213.04, -95.66), (211.85, -96.05), (210.63, -96.36),
        (209.50, -96.85), (209.00, -97.24), (204.42, -98.82), (202.38, -99.38), (201.01, -99.93),
        (200.20, -100.26), (199.07, -100.61), (199.13, -100.71), (199.20, -100.80), (199.26, -100.90),
        (199.32, -100.99), (199.39, -101.08), (199.45, -101.18), (199.52, -101.27), (199.58, -101.37),
        (199.25, -101.39), (199.32, -101.48), (199.39, -101.57), (199.06, -101.59), (199.13, -101.69),
        (199.01, -101.99), (198.89, -102.29), (198.96, -102.38), (199.03, -102.48), (198.78, -102.59),
        (198.85, -102.69), (198.53, -102.71), (198.60, -102.80), (198.68, -102.89), (198.75, -102.99),
        (198.83, -103.08)
    ]

    /// Toque 21 do registro.
    private static let twistWithAPinchAtLanding: [(gap: CGFloat, angleDeg: Double)] = [
        (114.21, -111.40), (101.28, -106.05), (103.66, -103.01), (104.73, -101.38), (104.23, -99.94),
        (107.23, -95.89), (109.54, -93.49), (113.46, -87.31), (115.99, -83.90), (117.77, -80.06),
        (119.33, -76.43), (120.69, -73.97), (128.13, -68.64), (135.57, -65.14), (142.10, -62.17),
        (149.99, -57.62), (151.80, -56.55), (153.67, -55.52), (155.58, -54.51), (157.14, -53.71),
        (157.93, -53.32), (158.33, -53.13), (158.33, -53.13), (158.13, -53.23), (158.54, -53.64),
        (159.76, -54.25), (155.54, -57.60), (152.65, -59.85), (149.24, -62.46), (141.94, -68.80),
        (140.51, -71.61), (138.64, -74.09), (133.72, -79.95), (131.23, -83.29), (127.92, -86.41),
        (124.13, -92.62), (123.32, -95.90), (122.58, -101.77), (122.33, -103.39), (121.85, -105.06),
        (121.62, -105.26), (121.62, -105.26), (121.66, -105.90), (122.12, -106.65), (122.71, -107.55),
        (123.33, -108.43), (123.44, -109.07), (123.66, -109.36), (123.88, -109.65), (124.00, -109.80),
        (123.60, -110.19), (123.83, -110.48), (123.87, -110.97), (122.90, -113.16), (122.05, -114.18),
        (122.10, -115.73), (122.55, -117.54), (123.55, -119.05), (124.29, -120.28), (124.80, -121.57),
        (125.30, -122.51), (125.46, -123.18), (125.56, -124.62), (125.82, -125.84), (126.47, -126.75),
        (126.62, -127.84), (126.61, -128.80), (126.84, -129.88), (126.62, -131.16)
    ]
}
