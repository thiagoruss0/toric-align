import XCTest
@testable import ToricAlign

/// O registro de validação é o dado que decide se o app cumpre a meta de
/// ≤ 3° de erro. Estes testes travam: o desvio como menor rotação entre dois
/// meridianos (círculo de 180°), o resultado sobrevivendo ao trânsito entre
/// iPhones, casos salvos antes do resultado existir continuando a abrir, o
/// resumo (média ± DP e frações na meta) e o CSV no dialeto que o Excel em
/// português lê sem conversão.
final class ValidationTests: XCTestCase {

    func testAxisDifferenceIsTheSmallestRotationOnA180Circle() {
        XCTAssertEqual(AxisMath.signedDifferenceDeg(from: 175, to: 3), 8, accuracy: 1e-9,
                       "175° → 3° é um giro de 8°, não de 172°")
        XCTAssertEqual(AxisMath.signedDifferenceDeg(from: 3, to: 175), -8, accuracy: 1e-9)
        XCTAssertEqual(AxisMath.signedDifferenceDeg(from: 90, to: 90), 0, accuracy: 1e-9)
        XCTAssertEqual(AxisMath.signedDifferenceDeg(from: 0, to: 180), 0, accuracy: 1e-9,
                       "0° e 180° são o mesmo meridiano")
        XCTAssertEqual(AxisMath.signedDifferenceDeg(from: 105, to: 107.5), 2.5, accuracy: 1e-9)
        XCTAssertEqual(abs(AxisMath.signedDifferenceDeg(from: 45, to: 135)), 90, accuracy: 1e-9)

        let fromOneEighty = AxisMath.signedDifferenceDeg(from: 180, to: 0)
        XCTAssertEqual(fromOneEighty, 0, accuracy: 1e-9)
        XCTAssertEqual(fromOneEighty.sign, .plus, "−0,0 sairia com sinal errado no CSV")

        XCTAssertEqual(AxisMath.estimatedToricLossPercent(forDeviationDeg: 3), 10, accuracy: 1e-9)
        XCTAssertEqual(AxisMath.estimatedToricLossPercent(forDeviationDeg: -30), 100, accuracy: 1e-9)
        XCTAssertEqual(AxisMath.estimatedToricLossPercent(forDeviationDeg: 45), 100, accuracy: 1e-9,
                       "acima de 30° a perda satura em 100 %")

        // Rotação do overlay (ciclotorção) vive no círculo de 360°, em (−180°, 180°].
        XCTAssertEqual(AxisMath.normalizedRotationDeg(190), -170, accuracy: 1e-9)
        XCTAssertEqual(AxisMath.normalizedRotationDeg(-180), 180, accuracy: 1e-9)
        XCTAssertEqual(AxisMath.normalizedRotationDeg(180), 180, accuracy: 1e-9)
        XCTAssertEqual(AxisMath.normalizedRotationDeg(-4.2), -4.2, accuracy: 1e-9)
    }

    /// O resultado registrado no iPhone da lâmpada de fenda tem de chegar
    /// intacto ao outro aparelho — e vice-versa — pelo `.toricase`.
    func testOutcomeSurvivesTransferRoundTrip() throws {
        var surgicalCase = SurgicalCase.empty()
        surgicalCase.patientName = "Teste"
        surgicalCase.targetAxisDeg = 105
        let outcome = OutcomeData(finalAxisDeg: 107.5, manualAxisDeg: 101,
                                  residualCylinderD: 0.5,
                                  measuredAt: Date(timeIntervalSince1970: 1_700_000_000),
                                  notes: "pós-op 30 dias")
        surgicalCase.outcome = outcome
        let intraop = IntraopData(appliedRotationDeg: 4.2, autoUsed: true,
                                  autoRotationDeg: 4.0, autoCorrelation: 0.83,
                                  autoQuality: "alta", gyroStabilized: true,
                                  recordedAt: Date(timeIntervalSince1970: 1_699_000_000))
        surgicalCase.intraop = intraop

        let data = try CaseTransfer.exportData(for: surgicalCase, image: nil)
        let package = try JSONDecoder().decode(CaseTransferPackage.self, from: data)

        XCTAssertEqual(package.surgicalCase.outcome, outcome)
        XCTAssertEqual(package.surgicalCase.intraop, intraop)
        XCTAssertEqual(package.surgicalCase.autoCorrectionDeg ?? .nan, 0.2, accuracy: 1e-9,
                       "correção manual depois do Auto = aplicada − proposta")
        XCTAssertEqual(package.surgicalCase.axisDeviationDeg ?? .nan, 2.5, accuracy: 1e-9)
        XCTAssertEqual(package.surgicalCase.manualDeviationDeg ?? .nan, -4, accuracy: 1e-9)
    }

    /// A cópia que o iOS deixa em Documents/Inbox é descartada depois da
    /// importação; o arquivo original escolhido em Importar nunca é tocado.
    func testInboxCopyIsDiscardedAndOtherFilesAreLeftAlone() throws {
        let documents = FileManager.default.temporaryDirectory
            .appendingPathComponent("toricalign-docs-\(UUID().uuidString)", isDirectory: true)
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true)
        let sibling = documents.appendingPathComponent("InboxOld", isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: documents) }

        let inboxCopy = inbox.appendingPathComponent("caso-OD.toricase")
        let siblingFile = sibling.appendingPathComponent("caso-OD.toricase")
        let rootFile = documents.appendingPathComponent("caso-OD.toricase")
        for url in [inboxCopy, siblingFile, rootFile] {
            try Data("{}".utf8).write(to: url)
        }

        XCTAssertTrue(CaseTransfer.isInboxCopy(inboxCopy, documents: documents))
        XCTAssertFalse(CaseTransfer.isInboxCopy(siblingFile, documents: documents),
                       "InboxOld não é Inbox: o prefixo precisa da barra")
        XCTAssertFalse(CaseTransfer.isInboxCopy(rootFile, documents: documents))
        XCTAssertFalse(CaseTransfer.isInboxCopy(
            URL(fileURLWithPath: "/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/caso.toricase"),
            documents: documents), "arquivo do seletor Importar fica fora do sandbox")

        for url in [inboxCopy, siblingFile, rootFile] {
            CaseTransfer.discardInboxCopy(at: url, documents: documents)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: inboxCopy.path), "a cópia do Inbox some")
        XCTAssertTrue(FileManager.default.fileExists(atPath: siblingFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: rootFile.path))
    }

    /// `cases.json` e `.toricase` gravados até a 0.3.7 não têm a chave
    /// `outcome`: precisam continuar abrindo, com o resultado vazio.
    func testCaseSavedBeforeOutcomesExistedStillOpens() throws {
        let legacy = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","patientName":"Legado","eye":"OE","lensNote":"","notes":"","createdAt":0}
        """
        let decoded = try JSONDecoder().decode(SurgicalCase.self, from: Data(legacy.utf8))

        XCTAssertEqual(decoded.eye, .os)
        XCTAssertNil(decoded.outcome)
        XCTAssertNil(decoded.intraop)
        XCTAssertNil(decoded.autoCorrectionDeg)
        XCTAssertNil(decoded.axisDeviationDeg)
        XCTAssertNil(decoded.manualDeviationDeg)
    }

    func testSummaryReportsMeanSDAndGoalShares() {
        // |desvios| 2, 4, 3 → média 3, DP amostral 1, ≤ 3° em 2 de 3;
        // cilindros 0,25 e 0,75 → ≤ 0,50 D em 1 de 2.
        // Dois casos com a cirurgia gravada, um deles com Auto aceito.
        let finals: [(Double, Double?, Bool?)] = [(92, 0.25, true), (86, 0.75, false), (93, nil, nil)]
        var cases = finals.map { final, residual, autoUsed in
            var surgicalCase = SurgicalCase.empty()
            surgicalCase.patientName = "V"
            surgicalCase.targetAxisDeg = 90
            surgicalCase.outcome = OutcomeData(finalAxisDeg: final, manualAxisDeg: nil,
                                               residualCylinderD: residual,
                                               measuredAt: Date(), notes: "")
            if let autoUsed {
                surgicalCase.intraop = IntraopData(appliedRotationDeg: 3, autoUsed: autoUsed,
                                                   autoRotationDeg: autoUsed ? 3 : nil,
                                                   autoCorrelation: autoUsed ? 0.8 : nil,
                                                   autoQuality: autoUsed ? "alta" : nil,
                                                   gyroStabilized: false, recordedAt: Date())
            }
            return surgicalCase
        }
        var pending = SurgicalCase.empty()
        pending.patientName = "Sem resultado"
        pending.targetAxisDeg = 90
        cases.append(pending)

        let summary = Validation.summary(of: cases)
        XCTAssertEqual(summary.casesWithOutcome, 3)
        XCTAssertEqual(summary.deviationCount, 3)
        XCTAssertEqual(summary.meanAbsDeviationDeg ?? .nan, 3, accuracy: 1e-9)
        XCTAssertEqual(summary.sdAbsDeviationDeg ?? .nan, 1, accuracy: 1e-9)
        XCTAssertEqual(summary.withinThreeDegreesShare ?? .nan, 2.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(summary.residualCount, 2)
        XCTAssertEqual(summary.residualWithinHalfDiopterShare ?? .nan, 0.5, accuracy: 1e-9)
        XCTAssertEqual(summary.intraopCount, 2)
        XCTAssertEqual(summary.autoUsedCount, 1)

        let empty = Validation.summary(of: [pending])
        XCTAssertEqual(empty.casesWithOutcome, 0)
        XCTAssertEqual(empty.intraopCount, 0)
        XCTAssertNil(empty.meanAbsDeviationDeg)
        XCTAssertNil(empty.sdAbsDeviationDeg)
        XCTAssertNil(empty.withinThreeDegreesShare)
        XCTAssertNil(empty.residualWithinHalfDiopterShare)
    }

    func testCSVHasOneRowPerCaseWithOutcomeInPortugueseExcelDialect() throws {
        var withTarget = SurgicalCase.empty()
        withTarget.patientName = "A; \"B\""
        withTarget.eye = .od
        withTarget.targetAxisDeg = 175
        withTarget.lensNote = "T4 / 2,25 D"
        withTarget.createdAt = Date(timeIntervalSince1970: 1_000)
        // Meio-dia UTC de 2023-11-14: cai em 14/11 em qualquer fuso (o CSV usa
        // o calendário local do aparelho, o mesmo do seletor de data).
        let noonUTC = Date(timeIntervalSince1970: 1_699_963_200)
        withTarget.outcome = OutcomeData(finalAxisDeg: 3, manualAxisDeg: 170,
                                         residualCylinderD: 0.5,
                                         measuredAt: noonUTC, notes: "ok")
        withTarget.intraop = IntraopData(appliedRotationDeg: 4.2, autoUsed: true,
                                         autoRotationDeg: 4.0, autoCorrelation: 0.83,
                                         autoQuality: "alta", gyroStabilized: true,
                                         recordedAt: noonUTC)

        var withoutTarget = SurgicalCase.empty()
        withoutTarget.patientName = "C"
        withoutTarget.createdAt = Date(timeIntervalSince1970: 2_000)
        withoutTarget.outcome = OutcomeData(finalAxisDeg: 90, manualAxisDeg: nil,
                                            residualCylinderD: nil,
                                            measuredAt: Date(timeIntervalSince1970: 0), notes: "")

        var noOutcome = SurgicalCase.empty()
        noOutcome.patientName = "D"
        noOutcome.targetAxisDeg = 90
        noOutcome.createdAt = Date(timeIntervalSince1970: 3_000)

        // Entra fora de ordem; sai em ordem de criação.
        let csv = Validation.csv(for: [noOutcome, withoutTarget, withTarget])

        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"), "sem BOM o Excel troca os acentos")
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, 3, "cabeçalho + 2 casos com resultado; o caso sem resultado fica de fora")
        XCTAssertEqual(lines[0], "\u{FEFF}" + Validation.csvHeader.joined(separator: ";"))

        let first = lines[1]
        XCTAssertTrue(first.contains("\"A; \"\"B\"\"\""), "nome com ; e aspas vai entre aspas, aspas dobradas")
        XCTAssertTrue(first.contains(";OD;"))
        XCTAssertTrue(first.contains(";175,0;;T4 / 2,25 D;3,0;+8,0;170,0;-5,0;0,50;2023-11-14;ok"),
                      "vírgula decimal, desvio assinado e incisão vazia: \(first)")
        XCTAssertTrue(first.hasSuffix(";ok;+4,2;sim;+4,0;0,83;alta;+0,2;sim;2023-11-14"),
                      "covariáveis da cirurgia no fim da linha: \(first)")

        let second = lines[2].split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(second.count, Validation.csvHeader.count)
        XCTAssertEqual(second[4], "", "sem eixo alvo o campo fica vazio")
        XCTAssertEqual(second[7], "90,0")
        XCTAssertEqual(second[8], "", "sem eixo alvo o desvio não existe — não é zero")
        XCTAssertEqual(Set(second[14...]), [""], "sem a cirurgia gravada as oito colunas ficam vazias")
    }
}
