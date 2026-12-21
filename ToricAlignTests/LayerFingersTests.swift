import XCTest
@testable import ToricAlign

/// Cirurgia: a lista dos dedos que estão na camada de gestos, e a pergunta
/// "há na tela algum dedo que não é dela?". No app os dedos são os toques do
/// iOS; aqui são números.
///
/// Prova a conta. Que o iOS põe o toque de um botão na lista de toques da
/// tela é conferido no simulador.
final class LayerFingersTests: XCTestCase {

    func testFingersAreKeptInTheOrderTheyArrived() {
        let fingers = LayerFingers<Int>().adding([7]).adding([3]).adding([9])
        XCTAssertEqual(fingers.fingers, [7, 3, 9])
        XCTAssertFalse(fingers.isEmpty)
    }

    func testAFingerThatIsAlreadyThereDoesNotEnterTwice() {
        let fingers = LayerFingers<Int>().adding([7]).adding([7, 3])
        XCTAssertEqual(fingers.fingers, [7, 3])
    }

    func testAFingerThatLeavesKeepsTheOthersInOrder() {
        let fingers = LayerFingers<Int>().adding([7]).adding([3]).adding([9])
        XCTAssertEqual(fingers.removing([3]).fingers, [7, 9])
        XCTAssertEqual(fingers.removing([7, 9]).fingers, [3])
        XCTAssertEqual(fingers.removing([4]).fingers, [7, 3, 9], "quem nunca esteve não muda nada")
        XCTAssertTrue(fingers.removing([7, 3, 9]).isEmpty)
    }

    /// O dedo num botão está na tela e não está na camada.
    func testAFingerOnScreenThatIsNotOfTheLayerIsElsewhere() {
        let fingers = LayerFingers<Int>().adding([7])
        XCTAssertFalse(fingers.hasFingerElsewhere(among: [7]))
        XCTAssertTrue(fingers.hasFingerElsewhere(among: [7, 50]))
        XCTAssertTrue(fingers.hasFingerElsewhere(among: [50]))
        XCTAssertFalse(fingers.hasFingerElsewhere(among: []))
    }

    /// Dois dedos na camada e um num botão; no mesmo instante um dos dois
    /// sai da tela. Contando só quantos são, daria dois na tela e dois na
    /// camada, e o do botão passava sem ser visto.
    func testAFingerElsewhereIsSeenEvenWhenTheCountsMatch() {
        let fingers = LayerFingers<Int>().adding([7]).adding([3])
        XCTAssertTrue(fingers.hasFingerElsewhere(among: [7, 50]))
    }

    func testWithNoFingersOnTheLayerAnyFingerOnScreenIsElsewhere() {
        XCTAssertTrue(LayerFingers<Int>().hasFingerElsewhere(among: [50]))
        XCTAssertFalse(LayerFingers<Int>().hasFingerElsewhere(among: []))
    }
}
