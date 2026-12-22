import XCTest
@testable import ToricAlign

/// Diagnóstico dos gestos: a gravação do diário em arquivo. Roda na versão
/// de desenvolvimento, que é a única em que o diário grava.
final class GestureDiaryTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("gesture-diary-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func written(by diary: GestureDiary) throws -> [String] {
        diary.waitUntilWritten()
        let text = try String(contentsOf: diary.fileURL, encoding: .utf8)
        return text.split(separator: "\n").map(String.init)
    }

    func testTheFirstLineWrittenCreatesTheFileWithAnOpeningMarkAndTheHeader() throws {
        let diary = GestureDiary(home: folder)

        diary.fingers(points: [CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 40)],
                      fingersElsewhere: false)

        let lines = try written(by: diary)
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix("# abertura "), lines[0])
        XCTAssertEqual(lines[1], GestureDiaryLine.header)
        XCTAssertTrue(lines[2].hasSuffix(";dedos;2;50.00;53.13;0;;;;;;;"), lines[2])
    }

    func testLinesAreKeptInTheOrderTheyHappened() throws {
        let diary = GestureDiary(home: folder)

        diary.fingers(points: [], fingersElsewhere: false)
        diary.effect(.pinch(magnification: 1.1), radius: 165, rotationDeg: 2,
                     trackerOwnsPlacement: false)
        diary.effect(.pinchEnded, radius: 165, rotationDeg: 2, trackerOwnsPlacement: false)

        let kinds = try written(by: diary).dropFirst(2).map {
            $0.split(separator: ";", omittingEmptySubsequences: false)
        }
        XCTAssertEqual(kinds.map { String($0[1]) }, ["dedos", "efeito", "efeito"])
        XCTAssertEqual(kinds.map { String($0[6]) }, ["", "pinca", "pinca_fim"])
    }

    func testASecondOpeningOfTheAppAddsToTheSameFile() throws {
        let first = GestureDiary(home: folder)
        first.fingers(points: [], fingersElsewhere: false)
        first.waitUntilWritten()

        let second = GestureDiary(home: folder)
        second.fingers(points: [], fingersElsewhere: false)

        let openings = try written(by: second).filter { $0.hasPrefix("# abertura ") }
        XCTAssertEqual(openings.count, 2)
    }
}
