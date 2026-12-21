import XCTest
import SwiftUI
@testable import ToricAlign

/// Cirurgia: o recorte que tira a íris da foto de referência sobreposta.
/// Com a pupila dilatada a íris da foto não ajuda a alinhar e tapa o
/// cristalino e a capsulorrexe; o que alinha são os vasos fora do limbo.
///
/// Prova a forma do recorte. Não prova como ele fica na tela: isso é
/// conferido no simulador.
final class GhostIrisCutoutTests: XCTestCase {

    private let photo = CGRect(x: 0, y: 0, width: 400, height: 300)
    private let limbusCenter = CGPoint(x: 210, y: 140)
    private let limbusRadius: CGFloat = 100

    private func showsPhoto(at point: CGPoint) -> Bool {
        let cutout = GhostIrisCutout(limbusCenter: limbusCenter, limbusRadius: limbusRadius)
        return cutout.path(in: photo).contains(point, eoFill: true)
    }

    func testTheMiddleOfTheEyeIsLeftClear() {
        XCTAssertFalse(showsPhoto(at: limbusCenter), "o centro é onde ficam o cristalino e a rexe")
    }

    func testTheIrisIsLeftClearUpToNearTheLimbus() {
        XCTAssertFalse(showsPhoto(at: CGPoint(x: limbusCenter.x + 90, y: limbusCenter.y)),
                       "a 90 % do raio ainda é íris")
        XCTAssertFalse(showsPhoto(at: CGPoint(x: limbusCenter.x, y: limbusCenter.y - 90)))
    }

    func testAThinRimInsideTheLimbusKeepsThePhoto() {
        XCTAssertTrue(showsPhoto(at: CGPoint(x: limbusCenter.x + 98, y: limbusCenter.y)),
                      "a borda do limbo da foto fica à vista, para casar com o limbo ao vivo")
    }

    func testTheScleraOutsideTheLimbusKeepsThePhoto() {
        XCTAssertTrue(showsPhoto(at: CGPoint(x: limbusCenter.x + 130, y: limbusCenter.y)),
                      "os vasos da esclera são a referência do alinhamento")
        XCTAssertTrue(showsPhoto(at: CGPoint(x: 5, y: 5)))
    }

    func testTheClearRadiusFollowsTheLimbus() {
        XCTAssertEqual(GhostIrisCutout.clearRadius(forLimbusRadius: 100), 95, accuracy: 1e-9)
        XCTAssertEqual(GhostIrisCutout.clearRadius(forLimbusRadius: 60), 57, accuracy: 1e-9)
    }

    func testALimbusWithoutSizeCutsNothing() {
        let cutout = GhostIrisCutout(limbusCenter: limbusCenter, limbusRadius: 0)
        XCTAssertTrue(cutout.path(in: photo).contains(limbusCenter, eoFill: true))
    }
}
