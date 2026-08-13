import XCTest
import SwiftUI
@testable import ToricAlign

/// Testa o registro automático com o olho sintético: renderiza a mesma
/// anatomia com rotações conhecidas e exige que o algoritmo as recupere.
final class VesselRegistrationTests: XCTestCase {

    @MainActor
    private func syntheticEye(rotationDeg: Double) -> CGImage? {
        SyntheticEyeView.renderImage(size: CGSize(width: 1200, height: 800),
                                     rotationDeg: rotationDeg)?.cgImage
    }

    /// Geometria conhecida do olho sintético: limbo no centro,
    /// raio = 0,32 × min(largura, altura).
    private var circle: VesselRegistration.LimbusCircle {
        .init(center: CGPoint(x: 600, y: 400), radius: 0.32 * 800)
    }

    @MainActor
    func testRecoversKnownRotations() throws {
        let reference = try XCTUnwrap(syntheticEye(rotationDeg: 0))
        for expected in [-12.0, -5.0, 0.0, 3.5, 8.0, 12.0] {
            let live = try XCTUnwrap(syntheticEye(rotationDeg: expected))
            let result = try XCTUnwrap(
                VesselRegistration.estimateRotation(reference: reference,
                                                    referenceCircle: circle,
                                                    live: live,
                                                    liveCircle: circle,
                                                    searchCenterDeg: 0),
                "registro falhou para \(expected)°"
            )
            XCTAssertEqual(result.rotationDeg, expected, accuracy: 0.75,
                           "rotação estimada divergiu para \(expected)°")
            XCTAssertNotEqual(result.quality, .baixa,
                              "confiança baixa demais para \(expected)°")
        }
    }

    @MainActor
    func testSearchWindowCenteredAwayFromZero() throws {
        // Cirurgião pré-alinhou grosseiramente em +6°; olho está a +9°.
        let reference = try XCTUnwrap(syntheticEye(rotationDeg: 0))
        let live = try XCTUnwrap(syntheticEye(rotationDeg: 9))
        let result = try XCTUnwrap(
            VesselRegistration.estimateRotation(reference: reference,
                                                referenceCircle: circle,
                                                live: live,
                                                liveCircle: circle,
                                                searchCenterDeg: 6)
        )
        XCTAssertEqual(result.rotationDeg, 9, accuracy: 0.75)
    }

    @MainActor
    func testBlankImageFailsGracefully() throws {
        let reference = try XCTUnwrap(syntheticEye(rotationDeg: 0))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800),
                                            format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        }
        let result = VesselRegistration.estimateRotation(
            reference: reference, referenceCircle: circle,
            live: try XCTUnwrap(blank.cgImage), liveCircle: circle,
            searchCenterDeg: 0)
        XCTAssertNil(result, "imagem sem textura deve devolver nil, não um palpite")
    }
}
