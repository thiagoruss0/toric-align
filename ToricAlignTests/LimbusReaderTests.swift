import XCTest
@testable import ToricAlign

/// Cirurgia sem foto de referência (modo livre), o botão do rastreio e o
/// registro de diagnóstico: o que cerca a leitura de cada quadro.
final class LimbusReaderTests: XCTestCase {

    /// Pupila dilatada, íris clara e limbo suave: a borda da pupila ganha.
    private let dilated = DrawnEye().with {
        $0.pupilShare = 0.7
        $0.irisTone = 0.55
        $0.limbusSoftness = 0.25
        $0.noise = 3
    }

    private func frame(_ eye: DrawnEye) throws -> TrackingFrame {
        try XCTUnwrap(TrackingFrame(cgImage: try eye.image(), readsVessels: false))
    }

    private func ring(_ eye: DrawnEye) -> RingInFrame {
        RingInFrame(centerX: eye.centerX / Double(eye.width), centerY: eye.centerY / Double(eye.height),
                    radiusFraction: eye.limbusRadius / Double(eye.width), rotationDeg: 0)
    }

    private func sizeShare(_ estimate: LimbusDetector.Estimate, of eye: DrawnEye) -> Double {
        estimate.radiusFraction * Double(eye.width) / eye.limbusRadius
    }

    // MARK: sem foto

    /// Sem foto, o tamanho que o cirurgião pôs é o que separa o limbo da
    /// pupila: com ele, o detector nem olha para um círculo do tamanho dela.
    func testWithTheSizeKnownThePupilIsNotEvenConsidered() throws {
        let live = try frame(dilated)
        let free = try XCTUnwrap(LimbusReader.byEdge(knownRadius: nil)
            .read(live, after: nil, wholeFrame: true, ring: ring(dilated)).estimate)
        XCTAssertLessThan(sizeShare(free, of: dilated), 0.8, "o caso só vale se a pupila ganhar")

        let known = dilated.limbusRadius / Double(dilated.width)
        let sized = try XCTUnwrap(LimbusReader.byEdge(knownRadius: known)
            .read(live, after: nil, wholeFrame: true, ring: ring(dilated)).estimate)
        XCTAssertEqual(sizeShare(sized, of: dilated), 1, accuracy: 0.1)
        XCTAssertNil(sized.vesselMatch, "sem foto não há confirmação pelos vasos")
    }

    func testWithTheSizeKnownThePupilIsNeverReturnedAtAnyDilation() throws {
        let known = dilated.limbusRadius / Double(dilated.width)
        for pupil in [0.4, 0.6, 0.7, 0.77] {
            for tone in [0.3, 0.45, 0.55] {
                let eye = dilated.with { $0.pupilShare = pupil; $0.irisTone = tone }
                let read = LimbusReader.byEdge(knownRadius: known)
                    .read(try frame(eye), after: nil, wholeFrame: true, ring: ring(eye))
                guard let estimate = read.estimate else { continue }
                XCTAssertGreaterThan(sizeShare(estimate, of: eye), 0.84,
                                     "pupila \(pupil), íris \(tone)")
            }
        }
    }

    // MARK: posição do anel no quadro

    /// O anel vai da tela para o quadro e volta sem sair do lugar, também com
    /// a imagem girada 180° e com faixas pretas dos lados.
    func testTheRingGoesToTheFrameAndBack() {
        for flipped in [false, true] {
            let geometry = PreviewGeometry(viewSize: CGSize(width: 844, height: 390),
                                           frameAspect: 4.0 / 3.0, flip180: flipped)
            let circle = LimbusOnScreen(center: CGPoint(x: 500, y: 150), radius: 90)
            let ring = geometry.ringInFrame(circle, rotationDeg: 12)
            let back = geometry.viewPoint(normalizedX: ring.centerX, normalizedY: ring.centerY)
            XCTAssertEqual(back.x, 500, accuracy: 1e-6)
            XCTAssertEqual(back.y, 150, accuracy: 1e-6)
            XCTAssertEqual(geometry.viewLength(frameWidthFraction: ring.radiusFraction), 90, accuracy: 1e-6)
            XCTAssertEqual(ring.rotationDeg, flipped ? 192 : 12, accuracy: 1e-9,
                           "na imagem girada o olho está a 180° do que a tela mostra")
        }
    }

    // MARK: botão

    func testTheButtonSaysItIsLookingForTheVesselsOfThePhoto() {
        XCTAssertEqual(LimbusTrackingStatus.searching.label(matchesVessels: true), "Procurando vasos")
        XCTAssertEqual(LimbusTrackingStatus.searching.label(matchesVessels: false), "Procurando olho")
        XCTAssertEqual(LimbusTrackingStatus.steady.label(matchesVessels: true), "Rastreando")
    }

    /// O anel segue o limbo, mas os vasos à vista não bastam para medir o giro: o
    /// eixo está com a mão, e o botão não pode dizer só "Rastreando".
    func testTheButtonSaysWhenTheRotationIsNotTracked() {
        for status in [LimbusTrackingStatus.moving, .steady] {
            XCTAssertEqual(status.label(matchesVessels: true, tracksRotation: false), "Confira o giro")
            XCTAssertEqual(status.label(matchesVessels: true, tracksRotation: true), "Rastreando")
            XCTAssertEqual(status.label(matchesVessels: false, tracksRotation: false), "Rastreando",
                           "sem foto o rastreio nunca mede giro")
        }
        XCTAssertEqual(LimbusTrackingStatus.searching.label(matchesVessels: true, tracksRotation: false),
                       "Procurando vasos")
        XCTAssertEqual(LimbusTrackingStatus.off.label(matchesVessels: true, tracksRotation: false), "Rastrear")
    }

    // MARK: registro

    /// A linha guarda o que faltou para medir a oscilação de 22/12/2026: que
    /// círculo foi achado, quanto os vasos bateram e se o anel o seguiu.
    func testTheDiaryKeepsEachCircleFound() {
        var estimate = LimbusDetector.Estimate(centerX: 0.51, centerY: 0.48, radiusFraction: 0.18,
                                               aspect: 4.0 / 3.0, contrast: 0.31, coverage: 0.9)
        estimate.vesselMatch = .init(correlation: 0.82, rotationDeg: 6.5, isRotationReliable: true,
                                     stretch: LimbusStretch(horizontal: 0, diagonal: 0.02),
                                     pointCorrelation: 0.87)
        let line = TrackingDiaryLine.reading(
            atMs: 1200, LimbusReading(estimate: estimate, correlation: 0.82),
            ring: RingInFrame(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2, rotationDeg: 4),
            isFollowed: true, tookMs: 12)
        XCTAssertEqual(line, "1200;vasos;0.820;6.50;0.310;0.5100;0.4800;0.1800;0.5000;0.5000;0.2000;4.00;1;12;1;16.1;0.870")
        XCTAssertEqual(line.split(separator: ";", omittingEmptySubsequences: false).count,
                       TrackingDiaryLine.header.split(separator: ";").count)
    }

    /// Quando nada é confirmado, a semelhança que faltou fica anotada: é o
    /// que diz, num olho de verdade, se o limite está bem posto.
    func testTheDiaryKeepsHowCloseAnUnconfirmedReadingCame() {
        let line = TrackingDiaryLine.reading(
            atMs: 30, LimbusReading(estimate: nil, correlation: 0.41),
            ring: RingInFrame(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2, rotationDeg: 0),
            isFollowed: false, tookMs: 40)
        XCTAssertEqual(line, "30;nada;0.410;;;;;;0.5000;0.5000;0.2000;0.00;0;40;;;")
    }

    /// O giro que não passou nas provas fica anotado, mas marcado: não foi por ele
    /// que o overlay girou.
    func testTheDiaryMarksARotationThatIsNotReliable() {
        var estimate = LimbusDetector.Estimate(centerX: 0.51, centerY: 0.48, radiusFraction: 0.18,
                                               aspect: 4.0 / 3.0, contrast: 0.31, coverage: 0.9)
        estimate.vesselMatch = VesselMatch(correlation: 0.64, rotationDeg: 25.32)
        let line = TrackingDiaryLine.reading(
            atMs: 30, LimbusReading(estimate: estimate, correlation: 0.64),
            ring: RingInFrame(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2, rotationDeg: 0),
            isFollowed: true, tookMs: 40)
        XCTAssertEqual(line, "30;vasos;0.640;25.32;0.310;0.5100;0.4800;0.1800;0.5000;0.5000;0.2000;0.00;1;40;0;0.0;")
    }
}

extension LimbusReaderTests {
    func testTheTrackingDiaryWritesToItsOwnFile() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tracking-diary-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let diary = TrackingDiary(home: folder)

        diary.reading(LimbusReading(estimate: nil, correlation: nil),
                      ring: RingInFrame(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2, rotationDeg: 0),
                      isFollowed: false, tookMs: 5)

        diary.waitUntilWritten()
        let lines = try String(contentsOf: diary.fileURL, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(diary.fileURL.lastPathComponent, "rastreio.csv")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix("# abertura "))
        XCTAssertEqual(String(lines[1]), TrackingDiaryLine.header)
        XCTAssertTrue(lines[2].hasSuffix(";nada;;;;;;;0.5000;0.5000;0.2000;0.00;0;5;;;"), String(lines[2]))
    }
}
