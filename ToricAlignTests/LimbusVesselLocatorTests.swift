import XCTest
@testable import ToricAlign

/// Cirurgia: achar o limbo pelos vasos da foto de referência.
///
/// O defeito que estes testes guardam foi visto no iPhone em 22/12/2026: com a
/// pupila dilatada o rastreio oscilava entre a borda da pupila e o limbo, e o
/// círculo laranja ia parar na pupila. O detector escolhe a borda de maior
/// contraste, e a pupila dilatada tem borda seca enquanto o limbo é uma
/// passagem suave. Os vasos em volta do limbo só batem com a foto quando o
/// círculo está no limbo: são eles que dizem qual círculo é o certo.
final class LimbusVesselLocatorTests: XCTestCase {

    /// Pupila dilatada e íris clara, com o limbo suave: o caso em que a borda
    /// da pupila ganha do limbo em contraste.
    private let dilated = DrawnEye().with {
        $0.pupilShare = 0.7
        $0.irisTone = 0.55
        $0.limbusSoftness = 0.25
        $0.torsionDeg = 7
        $0.noise = 4
    }

    private func locator(photo: DrawnEye = DrawnEye()) throws -> LimbusVesselLocator {
        try XCTUnwrap(LimbusVesselLocator(reference: try photo.image(), circle: photo.limbusCircle))
    }

    private func frame(_ eye: DrawnEye) throws -> TrackingFrame {
        try XCTUnwrap(TrackingFrame(cgImage: try eye.image(), readsVessels: true))
    }

    /// O anel como o cirurgião o deixou: perto do limbo, sem estar exato.
    private func ring(near eye: DrawnEye, sizeShare: Double = 1.08, shiftShare: Double = 0.07,
                      rotationDeg: Double = 0) -> RingInFrame {
        RingInFrame(centerX: (eye.centerX + shiftShare * eye.limbusRadius) / Double(eye.width),
                    centerY: (eye.centerY - shiftShare * eye.limbusRadius) / Double(eye.height),
                    radiusFraction: eye.limbusRadius * sizeShare / Double(eye.width),
                    rotationDeg: rotationDeg)
    }

    private func assertOnLimbus(_ estimate: LimbusDetector.Estimate, of eye: DrawnEye,
                                _ message: String = "",
                                file: StaticString = #filePath, line: UInt = #line) {
        let shift = hypot(estimate.centerX * Double(eye.width) - eye.centerX,
                          estimate.centerY * Double(eye.height) - eye.centerY) / eye.limbusRadius
        let size = estimate.radiusFraction * Double(eye.width) / eye.limbusRadius
        XCTAssertLessThan(shift, 0.06, "centro fora do limbo \(message)", file: file, line: line)
        XCTAssertEqual(size, 1, accuracy: 0.08, "tamanho ÷ limbo \(message)", file: file, line: line)
    }

    // MARK: achar

    /// O caso do iPhone: sozinho, o detector fica com a pupila. Com a foto, o
    /// círculo achado é o limbo.
    func testFindsTheLimbusWhereTheEdgeAloneFindsTheDilatedPupil() throws {
        let live = try frame(dilated)
        let byEdge = try XCTUnwrap(LimbusDetector.detect(in: live.gray))
        XCTAssertLessThan(byEdge.radiusFraction * Double(dilated.width) / dilated.limbusRadius, 0.8,
                          "o caso só vale se a borda sozinha ficar com a pupila")

        let found = try locator().find(in: live, around: ring(near: dilated))
        assertOnLimbus(try XCTUnwrap(found.estimate), of: dilated)
        XCTAssertEqual(try XCTUnwrap(found.estimate?.vesselMatch).rotationDeg, 7, accuracy: 1.5)
    }

    /// O tamanho da pupila não pode mudar o resultado, da normal à mais
    /// dilatada (0,77 do limbo: 9 mm em 11,7 mm), com íris escura e clara.
    func testThePupilSizeNeverMatters() throws {
        let locator = try locator()
        for pupil in [0.4, 0.6, 0.7, 0.77] {
            for tone in [0.3, 0.55] {
                let eye = dilated.with { $0.pupilShare = pupil; $0.irisTone = tone }
                let found = locator.find(in: try frame(eye), around: ring(near: eye))
                let estimate = try XCTUnwrap(found.estimate, "pupila \(pupil), íris \(tone)")
                assertOnLimbus(estimate, of: eye, "pupila \(pupil), íris \(tone)")
            }
        }
    }

    /// Pupila de 0,82 a 0,9 do limbo suave: quase não sobra íris entre as duas
    /// bordas, e a do limbo some. O rastreio pode não confirmar, mas não pode
    /// dar a pupila no lugar do limbo.
    func testAPupilThatHidesTheIrisIsNeverTakenForTheLimbus() throws {
        let locator = try locator()
        for pupil in [0.82, 0.85, 0.9] {
            for tone in [0.3, 0.55] {
                let eye = dilated.with { $0.pupilShare = pupil; $0.irisTone = tone }
                let found = locator.find(in: try frame(eye), around: ring(near: eye))
                guard let estimate = found.estimate else { continue }
                XCTAssertGreaterThan(estimate.radiusFraction * Double(eye.width) / eye.limbusRadius, 0.92,
                                     "pupila \(pupil), íris \(tone)")
            }
        }
    }

    /// O anel ainda no tamanho com que a tela abre, longe do olho: a pupila
    /// que o detector acha serve de ponto de partida, e a busca sai dela.
    func testFindsTheLimbusStartingFromThePupilWhenTheRingIsFarAway() throws {
        let eye = dilated.with { $0.centerX = 200; $0.centerY = 190 }
        let far = RingInFrame(centerX: 0.75, centerY: 0.3, radiusFraction: 0.1, rotationDeg: 0)
        let found = try locator().find(in: try frame(eye), around: far)
        assertOnLimbus(try XCTUnwrap(found.estimate), of: eye)
    }

    // MARK: não achar

    /// Vasos contraídos pelo colírio ou encobertos: sem o que conferir, o
    /// rastreio não confirma nada, e o anel fica onde o cirurgião o pôs.
    func testAnEyeWithoutVisibleVesselsIsNeverConfirmed() throws {
        let bare = dilated.with { $0.vesselStrength = 0 }
        let found = try locator().find(in: try frame(bare), around: ring(near: bare))
        XCTAssertNil(found.estimate)
    }

    func testAnotherEyeIsNeverConfirmed() throws {
        let locator = try locator()
        for person in UInt64(2)...9 {
            let other = dilated.with { $0.person = person }
            let found = locator.find(in: try frame(other), around: ring(near: other))
            XCTAssertNil(found.estimate, "pessoa \(person): semelhança \(found.correlation ?? -1)")
        }
    }

    /// Pálpebra é parecida em todo olho e, na foto e ao vivo ao mesmo tempo, pode
    /// até fazer outra pessoa passar pelo paciente: o rastreio não confere
    /// identidade. O que ela não pode é confirmar um círculo fora do limbo,
    /// venha a busca de um anel no limbo ou de um anel na pupila.
    func testLidsNeverConfirmACircleOffTheLimbus() throws {
        let locator = try locator(photo: DrawnEye().with { $0.lidOverlap = 0.05 })
        for person in UInt64(1)...9 {
            let eye = dilated.with { $0.person = person; $0.lidOverlap = 0.05 }
            let live = try frame(eye)
            for size in [1.08, 0.7] {
                let found = locator.find(in: live, around: ring(near: eye, sizeShare: size))
                if person == 1 { XCTAssertNotNil(found.estimate, "o próprio paciente, anel \(size)") }
                guard let estimate = found.estimate else { continue }
                assertOnLimbus(estimate, of: eye, "pessoa \(person), anel \(size)")
            }
        }
    }

    /// Perto do giro do anel os vasos têm de bater 0,70 com a foto; longe dele, em
    /// qualquer outro giro, 0,80 e com o giro medido dos dois lados do olho. Até
    /// 22/12/2026 o olho a 40° não era achado; desde 23/12 o overlay gira junto.
    func testTheLimbusIsFoundAtAnyRotationOfTheEye() throws {
        let locator = try locator()
        let turned = dilated.with { $0.torsionDeg = 40 }
        let live = try frame(turned)
        for ringRotation in [0.0, 33] {
            let found = locator.find(in: live, around: ring(near: turned, rotationDeg: ringRotation))
            assertOnLimbus(try XCTUnwrap(found.estimate, "anel a \(ringRotation)°"), of: turned)
            XCTAssertEqual(try XCTUnwrap(found.estimate?.vesselMatch).rotationDeg, 40, accuracy: 0.7)
        }
    }

    /// Foto sem vaso nenhum não serve de referência, e o app tem de saber.
    func testAPhotoWithoutVesselsMakesNoLocator() throws {
        let bare = DrawnEye().with { $0.vesselStrength = 0 }
        XCTAssertNil(LimbusVesselLocator(reference: try bare.image(), circle: bare.limbusCircle))
    }

    // MARK: seguir

    func testFollowsTheEyeFromWhereItWas() throws {
        let locator = try locator()
        let before = try XCTUnwrap(locator.find(in: try frame(dilated),
                                                    around: ring(near: dilated)).estimate)
        let moved = dilated.with {
            $0.centerX += 7; $0.centerY -= 5; $0.limbusRadius *= 1.03; $0.torsionDeg += 1
        }
        let after = locator.follow(in: try frame(moved), from: before)
        assertOnLimbus(try XCTUnwrap(after.estimate), of: moved)
    }

    func testStopsFollowingWhenTheVesselsAreCovered() throws {
        let locator = try locator()
        let before = try XCTUnwrap(locator.find(in: try frame(dilated),
                                                    around: ring(near: dilated)).estimate)
        let covered = dilated.with { $0.vesselStrength = 0 }
        XCTAssertNil(locator.follow(in: try frame(covered), from: before).estimate)
    }

    /// Vinte quadros seguidos do mesmo olho parado, cada um com o seu ruído:
    /// o rastreio trava uma vez e não troca de círculo nem uma vez.
    func testAStillEyeIsNeverSwappedForThePupil() throws {
        let reading = LimbusReader.byVessels(try locator())
        var state = LimbusTrackState()
        for index in 0..<20 {
            let eye = dilated.with { $0.noiseSeed = UInt64(100 + index) }
            let read = reading.read(try frame(eye), after: state.estimate, wholeFrame: index % 20 == 0,
                                    ring: ring(near: eye))
            state = state.updated(with: read.estimate)
            XCTAssertEqual(state.hits, index + 1, "quadro \(index): perdeu ou trocou o alvo")
            assertOnLimbus(try XCTUnwrap(state.estimate), of: eye, "quadro \(index)")
        }
        XCTAssertTrue(state.isLocked)
        XCTAssertNotNil(state.estimate?.vesselMatch, "a trava sai confirmada pelos vasos")
    }
}
