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
        let locator: LimbusVesselLocator?
        var flip180 = false
        var rotationDeg = 0.0
        var tracking = LimbusTrackState()
        var placement: SurgeryOverlayPlacement

        mutating func read(_ eye: DrawnEye, wholeFrame: Bool = true) throws {
            let frame = try XCTUnwrap(TrackingFrame(cgImage: try eye.image(),
                                                    readsVessels: locator != nil))
            let reader = SurgeryFrameReader(locator: locator, placement: placement,
                                            rotationDeg: rotationDeg, viewSize: viewSize, flip180: flip180)
            let reading = reader.read(frame, after: tracking.estimate, wholeFrame: wholeFrame)
            tracking = tracking.updated(with: reading.estimate)
            placement = placement.afterTrackerReading(
                tracking, tracked: tracking.limbusOnScreen(viewSize: viewSize, flip180: flip180))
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
        screen.rotationDeg = 4
        let eye = dilated.with { $0.torsionDeg = 187; $0.centerX = 225; $0.centerY = 170 }
        try screen.read(eye)
        try screen.read(eye)
        assertRing(screen, isOnLimbusOf: eye)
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
