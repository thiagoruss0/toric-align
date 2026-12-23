import XCTest
@testable import ToricAlign

/// Cirurgia: quem manda no giro do overlay. Com o olho rastreado, o rastreio;
/// o cirurgião corrige nos botões finos, e a correção vai junto com o olho.
final class SurgeryRotationTests: XCTestCase {

    private func eye(_ degrees: Double) -> VesselMatch {
        VesselMatch(correlation: 0.88, rotationDeg: degrees, isRotationReliable: true)
    }

    // MARK: seguir

    /// O overlay vai para o giro medido, venha de onde vier.
    func testTheOverlayGoesToTheMeasuredRotation() {
        let followed = SurgeryRotation().turnedByHand(toDeg: 9).afterTrackerReading(eye(21.4))
        XCTAssertTrue(followed.followsEye)
        XCTAssertEqual(followed.appliedDeg, 21.4, accuracy: 1e-9)
        XCTAssertEqual(followed.trimDeg, 0, "o que a mão tinha girado antes não vira erro")
    }

    func testTheOverlayTurnsWithTheEye() {
        let followed = [21.4, 22, 19.5, 2].reduce(SurgeryRotation()) { $0.afterTrackerReading(eye($1)) }
        XCTAssertEqual(followed.appliedDeg, 2, accuracy: 1e-9)
    }

    /// De 179° para −179° o overlay anda 2°, e não uma volta quase inteira na
    /// tela.
    func testTheOverlayTakesTheShortWay() {
        let followed = SurgeryRotation().afterTrackerReading(eye(179)).afterTrackerReading(eye(-179))
        XCTAssertEqual(followed.appliedDeg, 181, accuracy: 1e-9)
    }

    /// Sem medida, o overlay fica onde estava e o giro volta para a mão.
    func testWithoutAMeasureTheOverlayStaysWhereItWas() {
        let lost = SurgeryRotation().afterTrackerReading(eye(21.4)).afterTrackerReading(nil)
        XCTAssertFalse(lost.followsEye)
        XCTAssertEqual(lost.appliedDeg, 21.4, accuracy: 1e-9)
    }

    // MARK: ajuste do cirurgião

    /// O cirurgião vê que falta um grau e corrige: a correção continua valendo
    /// quando o olho gira, e também depois de o rastreio perder o olho e achar.
    func testAFineStepStaysOnTopOfTheMeasure() {
        let corrected = SurgeryRotation().afterTrackerReading(eye(20)).nudged(byDeg: 1)
        XCTAssertEqual(corrected.appliedDeg, 21, accuracy: 1e-9)
        XCTAssertEqual(corrected.trimDeg, 1, accuracy: 1e-9)
        XCTAssertEqual(corrected.afterTrackerReading(eye(25)).appliedDeg, 26, accuracy: 1e-9)
        let foundAgain = corrected.afterTrackerReading(nil).afterTrackerReading(eye(25))
        XCTAssertEqual(foundAgain.appliedDeg, 26, accuracy: 1e-9)
    }

    /// Girar à mão sem o rastreio é outra história: não sobra correção para somar
    /// à próxima medida.
    func testTurningByHandLeavesNoCorrectionBehind() {
        let corrected = SurgeryRotation().afterTrackerReading(eye(20)).nudged(byDeg: 1).afterTrackerReading(nil)
        for byHand in [corrected.turnedByHand(toDeg: 40), corrected.nudged(byDeg: 1)] {
            XCTAssertEqual(byHand.afterTrackerReading(eye(25)).appliedDeg, 25, accuracy: 1e-9)
        }
    }

    /// Auto, com o olho seguido, é a própria medida: tira a correção.
    func testRemovingTheCorrectionGoesBackToTheMeasure() {
        let corrected = SurgeryRotation().afterTrackerReading(eye(20)).nudged(byDeg: -0.5)
        XCTAssertEqual(corrected.withoutTrim().appliedDeg, 20, accuracy: 1e-9)
        XCTAssertEqual(corrected.withoutTrim().trimDeg, 0)
    }

    // MARK: Auto e giroscópio

    func testAutoAppliesItsProposalWhenTheEyeIsNotFollowed() {
        let proposal = SurgeryRotation.Proposal(rotationDeg: 8, correlation: 0.76, quality: .alta)
        let applied = SurgeryRotation().turnedByHand(toDeg: 3).applying(proposal)
        XCTAssertEqual(applied.appliedDeg, 8, accuracy: 1e-9)
        XCTAssertEqual(applied.proposal, proposal)
    }

    /// O giroscópio compensa entre duas leituras; quando a leitura chega, é ela
    /// que vale, e nada é contado duas vezes.
    func testTheGyroscopeIsNotCountedTwice() {
        let moved = SurgeryRotation().afterTrackerReading(eye(20)).absorbingGyro(3)
        XCTAssertEqual(moved.appliedDeg, 23, accuracy: 1e-9)
        XCTAssertEqual(moved.trimDeg, 0, "a compensação não é correção do cirurgião")
        XCTAssertEqual(moved.afterTrackerReading(eye(23)).appliedDeg, 23, accuracy: 1e-9)
    }

    // MARK: o que vai para o caso

    /// "Gravar" separa o giro medido da correção do cirurgião: o olho que gira
    /// depois da medida não pode virar "correção".
    func testTheProposalFollowsTheEyeAndTheCorrectionIsOnlyTheSurgeons() throws {
        let followed = SurgeryRotation().afterTrackerReading(eye(20)).nudged(byDeg: 0.5)
            .afterTrackerReading(eye(24))
        let proposal = try XCTUnwrap(followed.proposal)
        XCTAssertEqual(proposal.rotationDeg, 24, accuracy: 1e-9)
        XCTAssertEqual(proposal.correlation, 0.88, accuracy: 1e-9)
        XCTAssertEqual(proposal.quality, .alta)
        XCTAssertEqual(followed.appliedDeg - proposal.rotationDeg, 0.5, accuracy: 1e-9)
    }

    // MARK: letreiro

    func testTheLabelSaysWhoTurnsTheOverlay() {
        let byHand = SurgeryRotation().turnedByHand(toDeg: 8)
        XCTAssertEqual(byHand.label(totalDeg: 8), "Rotação (ciclotorção): +8.0°")
        let followed = SurgeryRotation().afterTrackerReading(eye(21.4))
        XCTAssertEqual(followed.label(totalDeg: 21.4), "Rotação (ciclotorção): +21.4° · segue o olho")
        XCTAssertEqual(followed.nudged(byDeg: -1).label(totalDeg: 20.4),
                       "Rotação (ciclotorção): +20.4° · segue o olho, ajuste -1.0°")
    }
}
