import Foundation

/// O diário do rastreio: grava num arquivo do aparelho as linhas de
/// `TrackingDiaryLine`, para o que o rastreio achou num olho de verdade poder
/// ser conferido depois no computador. Existe só na versão de desenvolvimento.
final class TrackingDiary {
    static let shared = TrackingDiary()

    /// Caminho do arquivo dentro da pasta de dados do app.
    static let relativePath = "Library/Application Support/Diagnostico/rastreio.csv"

    private let file: DiagnosticFile

    /// `home` é a pasta de dados do app; os testes passam uma pasta deles.
    init(home: URL = URL(fileURLWithPath: NSHomeDirectory())) {
        file = DiagnosticFile(url: home.appendingPathComponent(Self.relativePath),
                              header: TrackingDiaryLine.header, name: "rastreio")
    }

    /// O arquivo do diário.
    var fileURL: URL { file.url }

    func waitUntilWritten() { file.waitUntilWritten() }

    /// Anota uma leitura e o que o anel fez dela.
    func reading(_ reading: LimbusReading, ring: RingInFrame, isFollowed: Bool, tookMs: Int) {
        #if DEBUG
        file.write(TrackingDiaryLine.reading(atMs: DiagnosticFile.elapsedMs, reading, ring: ring,
                                             isFollowed: isFollowed, tookMs: tookMs))
        #endif
    }
}
