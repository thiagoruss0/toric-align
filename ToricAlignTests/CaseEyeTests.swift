import XCTest
@testable import ToricAlign

/// O olho do caso é dado de segurança: marcar o lado errado é o pior erro
/// possível deste app. Estes testes travam o rótulo clínico e a preservação
/// do olho no caminho que atravessa aparelhos (.toricase).
final class CaseEyeTests: XCTestCase {

    func testEyeRawValuesAreClinicalLabels() {
        XCTAssertEqual(Eye.od.rawValue, "OD")
        XCTAssertEqual(Eye.os.rawValue, "OE")
        XCTAssertEqual(Eye.allCases.count, 2)
    }

    /// Um caso exportado no iPhone da lâmpada de fenda e importado no do
    /// microscópio precisa chegar com o MESMO olho.
    func testEyeSurvivesTransferRoundTrip() throws {
        for eye in Eye.allCases {
            var surgicalCase = SurgicalCase.empty()
            surgicalCase.patientName = "Teste"
            surgicalCase.eye = eye

            let data = try CaseTransfer.exportData(for: surgicalCase, image: nil)
            let package = try JSONDecoder().decode(CaseTransferPackage.self, from: data)

            XCTAssertEqual(package.surgicalCase.eye, eye,
                           "o olho mudou no trânsito entre iPhones (\(eye.rawValue))")
            XCTAssertEqual(package.surgicalCase.id, surgicalCase.id,
                           "o id do caso mudou: a reimportação criaria um caso duplicado")
        }
    }

    /// Trocar o olho é uma edição do mesmo caso, nunca a criação de outro.
    func testChangingEyeKeepsCaseIdentity() {
        var surgicalCase = SurgicalCase.empty()
        surgicalCase.patientName = "Teste"
        XCTAssertEqual(surgicalCase.eye, .od, "o caso nasce em OD por padrão")

        let originalID = surgicalCase.id
        surgicalCase.eye = .os

        XCTAssertEqual(surgicalCase.eye, .os)
        XCTAssertEqual(surgicalCase.id, originalID)
    }
}
