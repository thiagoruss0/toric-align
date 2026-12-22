import XCTest
@testable import ToricAlign

/// Diagnóstico dos gestos: as linhas que o app anota enquanto o cirurgião
/// mexe no overlay, para medir com dedos de verdade o que os testes só
/// simulam. Aqui se confere o texto de cada linha; gravar o arquivo é
/// conferido no aparelho.
final class GestureDiaryLineTests: XCTestCase {

    func testTheHeaderNamesEveryColumnOfALine() {
        let columns = GestureDiaryLine.header.split(separator: ";").count
        let fingers = GestureDiaryLine.fingers(atMs: 0, points: [], fingersElsewhere: false)
        let effect = GestureDiaryLine.effect(atMs: 0, event: .pinchEnded, radius: 1,
                                             rotationDeg: 0, trackerOwnsPlacement: false)

        XCTAssertEqual(fingers.split(separator: ";", omittingEmptySubsequences: false).count, columns)
        XCTAssertEqual(effect.split(separator: ";", omittingEmptySubsequences: false).count, columns)
    }

    func testTwoFingersGiveTheirGapAndTheAngleOfTheLineBetweenThem() {
        let line = GestureDiaryLine.fingers(
            atMs: 1250,
            points: [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 300)],
            fingersElsewhere: false)

        XCTAssertEqual(line, "1250;dedos;2;200.00;90.00;0;;;;;;;")
    }

    func testOneFingerHasNoGapAndNoAngle() {
        let line = GestureDiaryLine.fingers(atMs: 7, points: [CGPoint(x: 5, y: 5)],
                                            fingersElsewhere: true)

        XCTAssertEqual(line, "7;dedos;1;;;1;;;;;;;")
    }

    /// O tamanho do contato de cada dedo no vidro vai nas duas últimas
    /// colunas, na ordem dos dedos: serve para ver se um dedo que está
    /// saindo encosta cada vez menos.
    func testTheContactOfEachOfTheTwoFingersGoesInTheLastColumns() {
        let line = GestureDiaryLine.fingers(
            atMs: 1250,
            points: [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 300)],
            contactRadii: [20.5, 13.25],
            fingersElsewhere: false)

        XCTAssertEqual(line, "1250;dedos;2;200.00;90.00;0;;;;;;20.50;13.25")
    }

    func testOneFingerFillsOnlyTheFirstContactColumn() {
        let line = GestureDiaryLine.fingers(atMs: 7, points: [CGPoint(x: 5, y: 5)],
                                            contactRadii: [18], fingersElsewhere: false)

        XCTAssertEqual(line, "7;dedos;1;;;0;;;;;;18.00;")
    }

    func testTheHeaderEndsWithTheTwoContactColumns() {
        XCTAssertTrue(GestureDiaryLine.header.hasSuffix(";rastreio;contato1_pt;contato2_pt"))
    }

    func testAPinchLineCarriesHowMuchTheFingersOpenedAndWhatTheOverlayBecame() {
        let line = GestureDiaryLine.effect(atMs: 40, event: .pinch(magnification: 1.2345),
                                           radius: 144, rotationDeg: -3.5,
                                           trackerOwnsPlacement: false)

        XCTAssertEqual(line, "40;efeito;;;;;pinca;1.2345;144.00;-3.50;0;;")
    }

    func testATwistLineCarriesTheDegreesAndTheTrackerState() {
        let line = GestureDiaryLine.effect(atMs: 41, event: .twist(degrees: 12.5),
                                           radius: 150, rotationDeg: 8,
                                           trackerOwnsPlacement: true)

        XCTAssertEqual(line, "41;efeito;;;;;giro;12.5000;150.00;8.00;1;;")
    }

    func testADragLineCarriesHowFarTheFingerWent() {
        let line = GestureDiaryLine.effect(atMs: 2, event: .drag(translation: CGSize(width: 30, height: 40)),
                                           radius: 150, rotationDeg: 0,
                                           trackerOwnsPlacement: false)

        XCTAssertEqual(line, "2;efeito;;;;;arrasto;50.0000;150.00;0.00;0;;")
    }

    func testTheEndOfAGestureHasNoValue() {
        let line = GestureDiaryLine.effect(atMs: 3, event: .twistEnded, radius: 150,
                                           rotationDeg: 0, trackerOwnsPlacement: false)

        XCTAssertEqual(line, "3;efeito;;;;;giro_fim;;150.00;0.00;0;;")
    }
}
