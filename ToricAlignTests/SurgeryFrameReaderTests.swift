import XCTest
@testable import ToricAlign

/// Cirurgia: o caminho inteiro de um quadro da câmera até o anel na tela,
/// com a mesma conta que a tela roda. Olhos desenhados, como nos outros
/// testes do rastreio.
final class SurgeryFrameReaderTests: XCTestCase {

    /// Tela do iPhone 12 Pro com quadro 4:3: sobram faixas pretas dos lados.
    private let viewSize = CGSize(width: 844, height: 390)

    private let dilated = DrawnEye().with {
        $0.pupilShare = 0.72
        $0.irisTone = 0.5
        $0.limbusSoftness = 0.2
        $0.noise = 4
    }

    /// Faz o papel da tela: lê quadros e leva o anel quando a porta deixa.
    private struct Screen {
        let viewSize: CGSize
        var locator: LimbusVesselLocator?
        var flip180 = false
        var rotation = SurgeryRotation()
        var tracking = LimbusTrackState()
        var placement: SurgeryOverlayPlacement

        mutating func read(_ eye: DrawnEye, wholeFrame: Bool = true) throws {
            let frame = try XCTUnwrap(TrackingFrame(cgImage: try eye.image(),
                                                    readsVessels: locator != nil))
            let reader = SurgeryFrameReader(locator: locator, placement: placement,
                                            rotationDeg: rotation.appliedDeg, viewSize: viewSize,
                                            flip180: flip180)
            let reading = reader.read(frame, after: tracking.estimate, wholeFrame: wholeFrame)
            tracking = tracking.updated(with: reading.estimate)
            placement = placement.afterTrackerReading(
                tracking, tracked: tracking.limbusOnScreen(viewSize: viewSize, flip180: flip180))
            rotation = rotation.afterTrackerReading(
                placement.followsLock ? tracking.eyeRotationOnScreen(flip180: flip180) : nil)
        }

        /// Onde o limbo desenhado aparece na tela.
        func limbus(of eye: DrawnEye) -> LimbusOnScreen {
            let geometry = PreviewGeometry(viewSize: viewSize,
                                           frameAspect: CGFloat(eye.width) / CGFloat(eye.height),
                                           flip180: flip180)
            return LimbusOnScreen(
                center: geometry.viewPoint(normalizedX: eye.centerX / Double(eye.width),
                                           normalizedY: eye.centerY / Double(eye.height)),
                radius: geometry.viewLength(frameWidthFraction: eye.limbusRadius / Double(eye.width)))
        }
    }

    private func screen(withPhoto: Bool) throws -> Screen {
        let photo = DrawnEye()
        let locator = withPhoto
            ? try XCTUnwrap(LimbusVesselLocator(reference: try photo.image(), circle: photo.limbusCircle))
            : nil
        return Screen(viewSize: viewSize, locator: locator,
                      placement: SurgeryOverlayPlacement(center: CGPoint(x: 422, y: 195), radius: 117))
    }

    private func assertRing(_ screen: Screen, isOnLimbusOf eye: DrawnEye,
                            file: StaticString = #filePath, line: UInt = #line) {
        let limbus = screen.limbus(of: eye)
        XCTAssertTrue(screen.placement.followsLock, "o anel segue", file: file, line: line)
        XCTAssertEqual(screen.placement.center.x, limbus.center.x, accuracy: limbus.radius * 0.06,
                       file: file, line: line)
        XCTAssertEqual(screen.placement.center.y, limbus.center.y, accuracy: limbus.radius * 0.06,
                       file: file, line: line)
        XCTAssertEqual(screen.placement.radius, limbus.radius, accuracy: limbus.radius * 0.08,
                       file: file, line: line)
    }

    /// Com a foto, o anel que ninguém ajustou vai para o limbo da pupila
    /// dilatada, e fica nele enquanto o olho anda.
    func testWithThePhotoTheRingGoesToTheLimbusAndStaysOnIt() throws {
        var screen = try screen(withPhoto: true)
        var eye = dilated
        for step in 0..<8 {
            eye.centerX = 250 + Double(step) * 3
            eye.noiseSeed = UInt64(step + 1)
            try screen.read(eye, wholeFrame: step == 0)
            XCTAssertFalse(screen.placement.isHolding, "nunca há círculo laranja na pupila")
        }
        // Parado de novo: a média do rastreio alcança o olho.
        for _ in 0..<4 { try screen.read(eye, wholeFrame: false) }
        assertRing(screen, isOnLimbusOf: eye)
    }

    /// Imagem girada 180° pelo divisor de feixe: no quadro o olho está a 187°
    /// da foto, na tela a 7°, e o cirurgião deixou o anel em 4°.
    func testTheTurnedImageStillMatchesThePhoto() throws {
        var screen = try screen(withPhoto: true)
        screen.flip180 = true
        screen.rotation = SurgeryRotation().turnedByHand(toDeg: 4)
        let eye = dilated.with { $0.torsionDeg = 187; $0.centerX = 225; $0.centerY = 170 }
        try screen.read(eye)
        try screen.read(eye)
        assertRing(screen, isOnLimbusOf: eye)
    }

    /// Na imagem girada o overlay gira para o que se vê na tela, e não para os 187°
    /// do quadro.
    func testTheOverlayTurnsWithTheEyeInTheTurnedImage() throws {
        var screen = try screen(withPhoto: true)
        screen.flip180 = true
        let eye = dilated.with { $0.torsionDeg = 187 }
        for _ in 0..<2 { try screen.read(eye) }
        XCTAssertTrue(screen.rotation.followsEye)
        XCTAssertEqual(AxisMath.normalizedRotationDeg(screen.rotation.appliedDeg), 7, accuracy: 0.7)
    }

    /// O teste do Dr. Thiago de 23/12/2026: overlay em 0°, olho a 25°. O overlay
    /// tem de ir para o olho sozinho, e continuar com ele quando ele gira.
    func testTheOverlayTurnsToAnEyeTurnedTwentyFiveDegreesAndStaysWithIt() throws {
        var screen = try screen(withPhoto: true)
        var eye = dilated.with { $0.torsionDeg = 25 }
        for _ in 0..<2 { try screen.read(eye) }
        XCTAssertTrue(screen.rotation.followsEye)
        XCTAssertEqual(screen.rotation.appliedDeg, 25, accuracy: 0.7)
        assertRing(screen, isOnLimbusOf: eye)

        for step in 1...4 {
            eye.torsionDeg = 25 - Double(step)
            eye.noiseSeed = UInt64(step)
            try screen.read(eye, wholeFrame: false)
        }
        for _ in 0..<4 { try screen.read(eye, wholeFrame: false) }
        XCTAssertEqual(screen.rotation.appliedDeg, 21, accuracy: 0.7)
    }

    /// Pálpebras sobre os vasos: o anel pode seguir o limbo, mas um giro que não
    /// passou nas provas não mexe no eixo que o cirurgião acertou.
    func testARotationThatIsNotReliableLeavesTheAxisWithTheSurgeon() throws {
        var unreliable = 0
        for person in UInt64(1)...16 {
            let photo = DrawnEye().with { $0.person = person; $0.lidOverlap = 0.1 }
            var screen = try screen(withPhoto: true)
            screen.locator = try XCTUnwrap(LimbusVesselLocator(reference: try photo.image(),
                                                               circle: photo.limbusCircle))
            screen.rotation = SurgeryRotation().turnedByHand(toDeg: 3.3)
            let eye = dilated.with { $0.person = person; $0.lidOverlap = 0.28; $0.torsionDeg = 9 }
            for _ in 0..<2 { try screen.read(eye) }
            guard let match = screen.tracking.estimate?.vesselMatch, !match.isRotationReliable else { continue }
            unreliable += 1
            XCTAssertFalse(screen.rotation.followsEye, "pessoa \(person)")
            XCTAssertEqual(screen.rotation.appliedDeg, 3.3, accuracy: 1e-9, "pessoa \(person)")
        }
        XCTAssertGreaterThan(unreliable, 0, "o caso tem de acontecer para o teste valer")
    }

    /// Vasos que não aparecem: o anel fica exatamente onde o cirurgião o pôs.
    func testWithoutVisibleVesselsTheRingStaysWhereTheSurgeonPutIt() throws {
        var screen = try screen(withPhoto: true)
        let before = screen.placement.circle
        let eye = dilated.with { $0.vesselStrength = 0 }
        for _ in 0..<4 { try screen.read(eye) }
        XCTAssertFalse(screen.placement.followsLock)
        XCTAssertFalse(screen.placement.isHolding, "nem círculo laranja aparece")
        XCTAssertEqual(screen.placement.circle, before)
    }

    /// Sem foto, com o anel posto no tamanho do limbo, a pupila não o leva.
    func testWithoutAPhotoTheSizeSetByHandKeepsTheRingOffThePupil() throws {
        var screen = try screen(withPhoto: false)
        let limbus = screen.limbus(of: dilated)
        screen.placement = screen.placement.resizedByHand(
            from: screen.placement.radius, magnification: limbus.radius / screen.placement.radius)
        for _ in 0..<4 { try screen.read(dilated) }
        assertRing(screen, isOnLimbusOf: dilated)
    }

    /// Sem foto e sem tamanho posto, o círculo achado espera o cirurgião.
    func testWithoutAPhotoTheFirstCircleWaitsForTheSurgeon() throws {
        var screen = try screen(withPhoto: false)
        let before = screen.placement.circle
        for _ in 0..<3 { try screen.read(dilated) }
        XCTAssertTrue(screen.placement.isHolding)
        XCTAssertEqual(screen.placement.circle, before)
    }
}
