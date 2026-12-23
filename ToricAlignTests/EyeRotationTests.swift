import XCTest
@testable import ToricAlign

/// Cirurgia: o rastreio mede quanto o olho girou em relação à foto, e o overlay
/// gira junto.
///
/// Pedido do Dr. Thiago em 23/12/2026. No teste daquela manhã, no iPhone, o
/// overlay girado à mão ficou em 24,7° com o olho medido em 21 a 22°: uns 3° de
/// erro no eixo, com a medida certa já disponível.
final class EyeRotationTests: XCTestCase {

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

    private func errorDeg(_ match: VesselMatch, of eye: DrawnEye) -> Double {
        abs(AxisMath.normalizedRotationDeg(match.rotationDeg - eye.torsionDeg))
    }

    // MARK: medir

    /// O eixo da LIO sai daqui: um grau inteiro de passo já custaria 3 % do
    /// efeito tórico.
    func testMeasuresTheRotationToAFractionOfADegree() throws {
        let locator = try locator()
        let turns = [-13.6, -7.5, -2.3, 0.4, 3.5, 6.7, 11.5]
        let errors = try turns.map { torsion -> Double in
            let eye = dilated.with { $0.torsionDeg = torsion }
            let match = try XCTUnwrap(try reading(locator, of: eye).estimate?.vesselMatch, "olho a \(torsion)°")
            XCTAssertTrue(match.isRotationReliable, "olho a \(torsion)°")
            XCTAssertLessThan(errorDeg(match, of: eye), 0.7, "olho a \(torsion)°, lido \(match.rotationDeg)°")
            return errorDeg(match, of: eye)
        }
        XCTAssertLessThan(errors.reduce(0, +) / Double(errors.count), 0.3, "erro médio: \(errors)")
    }

    /// Olho girado além da janela do anel (15°), em qualquer sentido: o limbo é
    /// achado e o giro, medido. Antes o app só dizia para onde girar à mão.
    func testFindsAndMeasuresAnEyeTurnedBeyondTheWindow() throws {
        let locator = try locator()
        for torsion in [25.0, 40, -30, 90, -140, 180] {
            let eye = dilated.with { $0.torsionDeg = torsion }
            let match = try XCTUnwrap(try reading(locator, of: eye).estimate?.vesselMatch, "olho a \(torsion)°")
            XCTAssertTrue(match.isRotationReliable, "olho a \(torsion)°")
            XCTAssertLessThan(errorDeg(match, of: eye), 0.7, "olho a \(torsion)°, lido \(match.rotationDeg)°")
        }
    }

    /// Olho que gira aos poucos: a medida vai junto, sem limite de janela.
    func testKeepsMeasuringAnEyeThatKeepsTurning() throws {
        let locator = try locator()
        var estimate = try XCTUnwrap(try reading(locator, of: dilated).estimate)
        for torsion in stride(from: 5.0, through: 45, by: 5) {
            let eye = dilated.with { $0.torsionDeg = torsion; $0.noiseSeed = UInt64(torsion) }
            let frame = try XCTUnwrap(TrackingFrame(cgImage: try eye.image(), readsVessels: true))
            estimate = try XCTUnwrap(locator.follow(in: frame, from: estimate).estimate, "olho a \(torsion)°")
            let match = try XCTUnwrap(estimate.vesselMatch)
            XCTAssertTrue(match.isRotationReliable, "olho a \(torsion)°")
            XCTAssertLessThan(errorDeg(match, of: eye), 0.7, "olho a \(torsion)°, lido \(match.rotationDeg)°")
        }
    }

    // MARK: não inventar giro

    /// Com as pálpebras tapando boa parte dos vasos, uma coincidência já deu
    /// giros até 26° errados. O limbo pode ser confirmado mesmo assim; o giro só
    /// vale se os dois lados do olho disserem o mesmo.
    func testLidsNeverMakeAWrongRotationReliable() throws {
        var reliable = 0
        for person in UInt64(1)...12 {
            let locator = try locator(photo: DrawnEye().with { $0.person = person; $0.lidOverlap = 0.1 })
            for torsion in [-11.0, 8] {
                let eye = dilated.with { $0.person = person; $0.lidOverlap = 0.25; $0.torsionDeg = torsion }
                guard let match = try reading(locator, of: eye).estimate?.vesselMatch,
                      match.isRotationReliable else { continue }
                reliable += 1
                XCTAssertLessThan(errorDeg(match, of: eye), 2, "pessoa \(person), olho a \(torsion)°")
            }
        }
        XCTAssertGreaterThan(reliable, 0, "a prova não pode recusar tudo")
    }

    /// Casos em que tudo o mais passava: os vasos somados por direção batem, os dois
    /// lados concordam, nenhum outro giro chega perto, e o giro lido estava errado em
    /// até 178° (ou o olho era de outra pessoa). Ponto a ponto, o desenho não bate.
    func testLidsThatMatchOnlyByDirectionAreRefused() throws {
        struct Coincidence {
            let photoPerson: UInt64, eyePerson: UInt64
            let lidOverlap: Double, torsionDeg: Double
        }
        let coincidences = [
            Coincidence(photoPerson: 273, eyePerson: 273, lidOverlap: 0.25, torsionDeg: -11),
            Coincidence(photoPerson: 382, eyePerson: 382, lidOverlap: 0.25, torsionDeg: 8),
            Coincidence(photoPerson: 373, eyePerson: 373, lidOverlap: 0.05, torsionDeg: 60),
            Coincidence(photoPerson: 518, eyePerson: 518, lidOverlap: 0.25, torsionDeg: 175),
            Coincidence(photoPerson: 214, eyePerson: 215, lidOverlap: 0.05, torsionDeg: 8),
            Coincidence(photoPerson: 484, eyePerson: 485, lidOverlap: 0.15, torsionDeg: 8),
        ]
        for coincidence in coincidences {
            let locator = try locator(photo: DrawnEye().with {
                $0.person = coincidence.photoPerson; $0.lidOverlap = coincidence.lidOverlap
            })
            let eye = DrawnEye().with {
                $0.pupilShare = 0.7; $0.irisTone = 0.4; $0.limbusSoftness = 0.2
                $0.person = coincidence.eyePerson; $0.lidOverlap = coincidence.lidOverlap
                $0.torsionDeg = coincidence.torsionDeg
            }
            // Recusado o giro errado, a busca segue e pode achar o certo.
            guard let match = try reading(locator, of: eye).estimate?.vesselMatch,
                  match.isRotationReliable else { continue }
            XCTAssertEqual(coincidence.photoPerson, coincidence.eyePerson, "\(coincidence)")
            XCTAssertLessThan(errorDeg(match, of: eye), 1, "\(coincidence)")
        }
    }

    func testAnotherEyeNeverTurnsTheOverlay() throws {
        let locator = try locator()
        for person in UInt64(2)...25 {
            let found = try reading(locator, of: dilated.with { $0.person = person })
            XCTAssertNil(found.estimate, "pessoa \(person): \(found.correlation ?? -1)")
        }
    }

    /// As pálpebras não giram com o olho e estão na foto e ao vivo: elas não
    /// podem passar por um olho girado além da janela.
    func testLidsAreNeverReadAsALargeTurn() throws {
        let locator = try locator(photo: DrawnEye().with { $0.lidOverlap = 0.05 })
        for person in UInt64(1)...12 {
            let found = try reading(locator, of: dilated.with { $0.person = person; $0.lidOverlap = 0.05 })
            guard let match = found.estimate?.vesselMatch, match.isRotationReliable else { continue }
            XCTAssertLessThan(abs(match.rotationDeg), 15.5, "pessoa \(person)")
        }
    }

    func testAnEyeWithoutVisibleVesselsHasNoRotation() throws {
        XCTAssertNil(try reading(try locator(), of: dilated.with { $0.vesselStrength = 0 }).estimate)
    }

    // MARK: de uma leitura para a outra

    private func match(_ degrees: Double, reliable: Bool = true) -> VesselMatch {
        VesselMatch(correlation: 0.9, rotationDeg: degrees, isRotationReliable: reliable)
    }

    private func track(_ matches: [VesselMatch?]) -> EyeRotationTrack {
        matches.reduce(EyeRotationTrack()) { $0.updated(with: $1) }
    }

    /// Uma leitura só pode ser coincidência: duas que concordam, não.
    func testTheRotationIsKnownOnlyWhenTwoReadingsAgree() throws {
        XCTAssertNil(track([match(25)]).match)
        XCTAssertNil(track([match(25), match(120)]).match)
        XCTAssertNil(track([match(25, reliable: false), match(25, reliable: false)]).match,
                     "leituras que não passaram nas provas não contam")
        XCTAssertEqual(try XCTUnwrap(track([match(25), match(26)]).match).rotationDeg, 25.5, accuracy: 1e-9,
                       "a média tira o tremor de uma leitura para a outra")
    }

    func testTheAverageCrossesTheHalfTurn() throws {
        let known = try XCTUnwrap(track([match(179), match(-179)]).match).rotationDeg
        XCTAssertEqual(abs(AxisMath.normalizedRotationDeg(known)), 180, accuracy: 1e-9)
    }

    /// Um instrumento passa na frente dos vasos: o giro fica como estava. Se a
    /// falta dura, ninguém mais sabe o giro, e ele volta para a mão.
    func testKeepsTheRotationThroughABlinkAndForgetsItAfterThat() {
        let known = [match(25), match(25)]
        XCTAssertEqual(track(known + [nil, match(3, reliable: false)]).match?.rotationDeg, 25)
        XCTAssertNil(track(known + [nil, nil, nil]).match)
    }

    /// O olho que salta de giro recomeça a contagem: nenhuma média entre os dois.
    func testAJumpStartsOver() throws {
        XCTAssertNil(track([match(2), match(2), match(30)]).match)
        XCTAssertEqual(try XCTUnwrap(track([match(2), match(2), match(30), match(30)]).match).rotationDeg, 30)
    }

    /// O giro vai com a trava: some quando ela solta, e na imagem girada 180° é
    /// o que aparece na tela.
    func testTheLockCarriesTheRotationToTheScreen() throws {
        var estimate = LimbusDetector.Estimate(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2,
                                               aspect: 4.0 / 3.0, contrast: 0.3, coverage: 0.9)
        estimate.vesselMatch = match(-173)
        let locked = LimbusTrackState().updated(with: estimate).updated(with: estimate)
        XCTAssertEqual(try XCTUnwrap(locked.eyeRotationOnScreen(flip180: false)).rotationDeg, -173, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(locked.eyeRotationOnScreen(flip180: true)).rotationDeg, 7, accuracy: 1e-9)
        let lost = locked.updated(with: nil).updated(with: nil).updated(with: nil)
        XCTAssertNil(lost.eyeRotationOnScreen(flip180: false))
    }
}
