import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// Validação clínica — o que o protocolo do README pede nos primeiros casos:
/// desvio entre o eixo planejado no app e o eixo em que a LIO ficou, o
/// comparador da marca manual e o cilindro residual. Tudo calculado a partir
/// dos casos com resultado pós-operatório registrado; nada é estimado.
enum Validation {

    /// Meta do sistema: erro total ≤ 3°.
    static let goalDeviationDeg = 3.0
    /// Meta de refração: cilindro residual ≤ 0,50 D em ≥ 80 % dos olhos.
    static let goalResidualCylinderD = 0.50

    struct Summary: Equatable {
        /// Casos com resultado pós-operatório registrado.
        var casesWithOutcome: Int
        /// Casos em que o desvio app → LIO é calculável (têm eixo alvo).
        var deviationCount: Int
        /// Média de |desvio| em graus.
        var meanAbsDeviationDeg: Double?
        /// Desvio padrão amostral (n − 1); nil com menos de 2 desvios.
        var sdAbsDeviationDeg: Double?
        /// Fração dos desvios com |desvio| ≤ 3°.
        var withinThreeDegreesShare: Double?
        /// Casos com cilindro residual medido.
        var residualCount: Int
        /// Fração com cilindro residual ≤ 0,50 D.
        var residualWithinHalfDiopterShare: Double?
        /// Casos com resultado que também têm a cirurgia gravada (passo 4).
        var intraopCount: Int
        /// Entre esses, quantos aceitaram o registro automático.
        var autoUsedCount: Int
    }

    static func summary(of cases: [SurgicalCase]) -> Summary {
        let withOutcome = cases.filter { $0.outcome != nil }
        let deviations = withOutcome.compactMap(\.axisDeviationDeg).map(abs)
        let residuals = withOutcome.compactMap { $0.outcome?.residualCylinderD }
        let intraops = withOutcome.compactMap(\.intraop)

        var summary = Summary(casesWithOutcome: withOutcome.count,
                              deviationCount: deviations.count,
                              meanAbsDeviationDeg: nil,
                              sdAbsDeviationDeg: nil,
                              withinThreeDegreesShare: nil,
                              residualCount: residuals.count,
                              residualWithinHalfDiopterShare: nil,
                              intraopCount: intraops.count,
                              autoUsedCount: intraops.filter(\.autoUsed).count)

        if !deviations.isEmpty {
            let n = Double(deviations.count)
            let mean = deviations.reduce(0, +) / n
            summary.meanAbsDeviationDeg = mean
            summary.withinThreeDegreesShare =
                Double(deviations.filter { $0 <= goalDeviationDeg }.count) / n
            if deviations.count >= 2 {
                let sumOfSquares = deviations.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
                summary.sdAbsDeviationDeg = sqrt(sumOfSquares / (n - 1))
            }
        }
        if !residuals.isEmpty {
            summary.residualWithinHalfDiopterShare =
                Double(residuals.filter { $0 <= goalResidualCylinderD }.count) / Double(residuals.count)
        }
        return summary
    }

    // MARK: CSV

    static let csvHeader = [
        "id", "paciente", "olho", "caso_criado_em",
        "eixo_alvo", "incisao", "lio",
        "eixo_final_lio", "desvio_app",
        "eixo_marca_manual", "desvio_manual",
        "cilindro_residual_d", "medido_em", "observacoes",
        // Passo 4 (covariáveis): o que o app fez na cirurgia. Vazias quando
        // a cirurgia não foi gravada.
        "rotacao_aplicada", "auto_usado", "auto_rotacao", "auto_correlacao",
        "auto_confianca", "correcao_pos_auto", "giroscopio", "cirurgia_em",
    ]

    /// CSV no dialeto do Excel em português (`;` separa, vírgula decimal,
    /// UTF-8 com BOM para os acentos abrirem certos). Uma linha por caso COM
    /// resultado, em ordem de criação; os demais ficam de fora. Caso sem eixo
    /// alvo sai com o desvio vazio: o número não existe, não é zero.
    static func csv(for cases: [SurgicalCase]) -> String {
        let rows = cases
            .filter { $0.outcome != nil }
            .sorted { $0.createdAt < $1.createdAt }
            .compactMap(csvRow)
        let lines = [csvHeader.joined(separator: ";")] + rows
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    static func csvData(for cases: [SurgicalCase]) -> Data {
        Data(csv(for: cases).utf8)
    }

    private static func csvRow(_ surgicalCase: SurgicalCase) -> String? {
        guard let outcome = surgicalCase.outcome else { return nil }
        let intraop = surgicalCase.intraop
        let fields: [String] = [
            surgicalCase.id.uuidString,
            surgicalCase.patientName,
            surgicalCase.eye.rawValue,
            dateString(surgicalCase.createdAt),
            number(surgicalCase.targetAxisDeg, "%.1f"),
            number(surgicalCase.incisionAxisDeg, "%.0f"),
            surgicalCase.lensNote,
            number(outcome.finalAxisDeg, "%.1f"),
            number(surgicalCase.axisDeviationDeg, "%+.1f"),
            number(outcome.manualAxisDeg, "%.1f"),
            number(surgicalCase.manualDeviationDeg, "%+.1f"),
            number(outcome.residualCylinderD, "%.2f"),
            dateString(outcome.measuredAt),
            outcome.notes,
            number(intraop?.appliedRotationDeg, "%+.1f"),
            yesNo(intraop?.autoUsed),
            number(intraop?.autoRotationDeg, "%+.1f"),
            number(intraop?.autoCorrelation, "%.2f"),
            intraop?.autoQuality ?? "",
            number(surgicalCase.autoCorrectionDeg, "%+.1f"),
            yesNo(intraop?.gyroStabilized),
            intraop.map { dateString($0.recordedAt) } ?? "",
        ]
        return fields.map(escape).joined(separator: ";")
    }

    private static func number(_ value: Double?, _ format: String) -> String {
        guard let value else { return "" }
        return String(format: format, value).replacingOccurrences(of: ".", with: ",")
    }

    /// "sim" / "não" para o Excel; vazio quando o dado não existe.
    private static func yesNo(_ value: Bool?) -> String {
        guard let value else { return "" }
        return value ? "sim" : "não"
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func dateString(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    /// Aspas só quando o campo contém `;`, aspas ou quebra de linha, com as
    /// aspas internas dobradas — a regra do RFC 4180.
    static func escape(_ field: String) -> String {
        let needsQuotes = field.contains(";") || field.contains("\"")
            || field.contains("\n") || field.contains("\r")
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Arquivo CSV da validação para o ShareLink (folha de compartilhamento:
/// AirDrop, Arquivos/iCloud Drive, e-mail). O arquivo só é escrito quando o
/// cirurgião escolhe o destino.
struct ValidationCSVFile: Transferable {
    let cases: [SurgicalCase]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("toricalign-validacao.csv")
            try Validation.csvData(for: file.cases).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
