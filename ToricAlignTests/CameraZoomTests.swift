import XCTest
@testable import ToricAlign

/// O zoom pedido antes de a câmera existir não pode se perder: a tela de
/// captura pede 1,5× ao abrir, e a câmera só fica pronta um instante depois.
final class CameraZoomTests: XCTestCase {

    func testZoomChosenBeforeTheCameraIsReadyReachesItOnceReady() {
        // Arrange
        let camera = CameraService()
        var sent: [CGFloat] = []
        camera.zoom = 1.5

        // Act
        camera.cameraBecameReadyForZoom { sent.append($0) }

        // Assert
        XCTAssertEqual(sent, [1.5])
    }

    func testZoomChangesAfterTheCameraIsReadyReachItWithinLimits() {
        // Arrange
        let camera = CameraService()
        var sent: [CGFloat] = []
        camera.cameraBecameReadyForZoom { sent.append($0) }

        // Act
        camera.zoom = 2
        camera.zoom = 99   // acima do máximo da câmera

        // Assert
        XCTAssertEqual(Array(sent.suffix(2)), [2, camera.maxZoom])
    }
}
