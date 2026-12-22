import XCTest
@testable import ToricAlign

/// Cirurgia: o olho está girado em relação à foto mais do que a janela em que o
/// rastreio procura (15° do giro do anel).
///
/// Visto no iPhone em 22/12/2026, com o olho virtual a 25° e o anel em 0°: a
/// tela ficou em "Procurando vasos" sem dizer o motivo. O anel não deve ir
/// sozinho para um olho tão girado, mas o app sabe quanto ele girou e tem de
/// dizer para onde girar o overlay.
final class TurnedEyeTests: XCTestCase {

    private let dilated = DrawnEye().with {
        $0.pupilShare = 0.7
        $0.irisTone = 0.55
        $0.limbusSoftness = 0.25
        $0.noise = 4
    }

    private func locator(photo: DrawnEye = DrawnEye()) throws -> LimbusVesselLocator {
        try XCTUnwrap(LimbusVesselLocator(reference: try photo.image(), circle: photo.limbusCircle))
    }

    private func reading(_ locator: LimbusVesselLocator, of eye: DrawnEye,
                         ringRotationDeg: Double = 0) throws -> LimbusReading {
        let frame = try XCTUnwrap(TrackingFrame(cgImage: try eye.image(), readsVessels: true))
        let ring = RingInFrame(centerX: (eye.centerX + 6) / Double(eye.width),
                               centerY: (eye.centerY - 6) / Double(eye.height),
                               radiusFraction: eye.limbusRadius * 1.08 / Double(eye.width),
                               rotationDeg: ringRotationDeg)
        return locator.find(in: frame, around: ring)
    }

    // MARK: medir o giro

    func testMeasuresHowFarTheEyeIsTurnedOutsideTheWindow() throws {
        let locator = try locator()
        for torsion in [25.0, 40, -30, 90, -140, 180] {
            let found = try reading(locator, of: dilated.with { $0.torsionDeg = torsion })
            XCTAssertNil(found.estimate, "o anel não vai para um olho a \(torsion)°")
            let turned = try XCTUnwrap(found.turnedEye, "olho a \(torsion)°")
            XCTAssertEqual(AxisMath.normalizedRotationDeg(turned.rotationDeg - torsion), 0, accuracy: 2,
                           "olho a \(torsion)°")
        }
    }

    /// Girado o overlay para perto do que o app disse, o rastreio confirma o
    /// limbo: é o que o aviso promete.
    func testTurningTheOverlayAsToldLetsTheRingFollow() throws {
        let locator = try locator()
        let eye = dilated.with { $0.torsionDeg = 25 }
        let told = try XCTUnwrap(try reading(locator, of: eye).turnedEye).rotationDeg
        for miss in [-10.0, 0, 10] {
            let after = try reading(locator, of: eye, ringRotationDeg: told + miss)
            XCTAssertNotNil(after.estimate, "overlay a \(miss)° do que o app disse")
            XCTAssertNil(after.turnedEye)
        }
    }

    // MARK: não inventar giro

    func testAnotherEyeIsNeverReportedAsTurned() throws {
        let locator = try locator()
        for person in UInt64(2)...25 {
            let found = try reading(locator, of: dilated.with { $0.person = person })
            XCTAssertNil(found.turnedEye, "pessoa \(person): \(found.turnedEye?.correlation ?? -1)")
        }
    }

    /// As pálpebras não giram com o olho e estão na foto e ao vivo: elas não
    /// podem passar por um giro, nem no próprio paciente.
    func testLidsAreNeverReadAsATurn() throws {
        let locator = try locator(photo: DrawnEye().with { $0.lidOverlap = 0.05 })
        for person in UInt64(1)...12 {
            let found = try reading(locator, of: dilated.with { $0.person = person; $0.lidOverlap = 0.05 })
            XCTAssertNil(found.turnedEye, "pessoa \(person): \(found.turnedEye?.correlation ?? -1)")
        }
    }

    func testAnEyeWithoutVisibleVesselsHasNoTurn() throws {
        let found = try reading(try locator(), of: dilated.with { $0.vesselStrength = 0 })
        XCTAssertNil(found.turnedEye)
    }

    // MARK: quando dizer

    private let ring = RingInFrame(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2, rotationDeg: 2)

    private func turned(_ degrees: Double) -> LimbusReading {
        LimbusReading(estimate: nil, correlation: 0.4,
                      turnedEye: VesselMatch(correlation: 0.9, rotationDeg: degrees))
    }

    private func followed(_ degrees: Double) -> LimbusReading {
        var estimate = LimbusDetector.Estimate(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2,
                                               aspect: 4.0 / 3.0, contrast: 0.3, coverage: 0.9)
        estimate.vesselMatch = VesselMatch(correlation: 0.9, rotationDeg: degrees)
        return LimbusReading(estimate: estimate, correlation: 0.9)
    }

    private let nothing = LimbusReading(estimate: nil, correlation: 0.4)

    private func watch(_ readings: [LimbusReading]) -> TurnedEyeWatch {
        readings.reduce(TurnedEyeWatch()) { $0.after($1, ring: ring) }
    }

    /// Uma leitura só pode ser coincidência: duas que concordam, não.
    func testTellsTheTurnOnlyWhenTwoReadingsAgree() throws {
        XCTAssertNil(watch([turned(25)]).eyeRotationDeg)
        XCTAssertNil(watch([turned(25), turned(120)]).eyeRotationDeg)
        XCTAssertEqual(try XCTUnwrap(watch([turned(25), turned(26)]).eyeRotationDeg), 26)
        XCTAssertEqual(try XCTUnwrap(watch([turned(179), turned(-179)]).eyeRotationDeg), -179,
                       "179° e −179° são vizinhos")
    }

    /// Uma piscada não apaga o aviso; o olho que some, apaga.
    func testKeepsTheTurnThroughABlinkAndForgetsItWhenTheEyeIsGone() {
        XCTAssertNotNil(watch([turned(25), turned(25), nothing, nothing]).eyeRotationDeg)
        XCTAssertNil(watch([turned(25), turned(25), nothing, nothing, nothing]).eyeRotationDeg)
    }

    /// Seguindo o olho, o anel pode ficar sobre o limbo enquanto o eixo fica
    /// para trás: foi o que o iPhone registrou, com o olho a 28° e o anel em 0°.
    func testTellsTheTurnAlsoWhileTheRingFollowsTheEye() throws {
        XCTAssertNil(watch([followed(16), followed(16)]).eyeRotationDeg, "14° do anel: dentro da janela")
        XCTAssertEqual(try XCTUnwrap(watch([followed(27), followed(28)]).eyeRotationDeg), 28)
        XCTAssertNil(watch([followed(28), followed(28), followed(10)]).eyeRotationDeg,
                     "o olho voltou: nada a girar")
    }
}
