import Foundation
import CoreGraphics

/// O diário dos gestos: grava num arquivo do aparelho as linhas de
/// `GestureDiaryLine`, para os gestos feitos com dedos de verdade poderem
/// ser lidos depois no computador.
///
/// Existe só na versão de desenvolvimento do app. Na versão de entrega não
/// grava nada. O arquivo fica na pasta interna do app (fora dos casos e fora
/// do app Arquivos) e não guarda dado de paciente.
final class GestureDiary {
    static let shared = GestureDiary()

    /// Caminho do arquivo dentro da pasta de dados do app.
    static let relativePath = "Library/Application Support/Diagnostico/gestos.csv"

    private let file: DiagnosticFile

    /// `home` é a pasta de dados do app; os testes passam uma pasta deles.
    init(home: URL = URL(fileURLWithPath: NSHomeDirectory())) {
        file = DiagnosticFile(url: home.appendingPathComponent(Self.relativePath),
                              header: GestureDiaryLine.header, name: "gestos")
    }

    /// O arquivo do diário.
    var fileURL: URL { file.url }

    /// Espera as linhas já pedidas chegarem ao arquivo.
    func waitUntilWritten() { file.waitUntilWritten() }

    /// Anota onde os dedos estão.
    func fingers(points: [CGPoint], contactRadii: [CGFloat] = [], fingersElsewhere: Bool) {
        #if DEBUG
        file.write(GestureDiaryLine.fingers(atMs: DiagnosticFile.elapsedMs, points: points,
                                            contactRadii: contactRadii,
                                            fingersElsewhere: fingersElsewhere))
        #endif
    }

    /// Anota um aviso de gesto e como o overlay ficou depois dele.
    func effect(_ event: HandGestureEvent, radius: CGFloat, rotationDeg: Double,
                trackerOwnsPlacement: Bool) {
        #if DEBUG
        file.write(GestureDiaryLine.effect(atMs: DiagnosticFile.elapsedMs, event: event, radius: radius,
                                           rotationDeg: rotationDeg,
                                           trackerOwnsPlacement: trackerOwnsPlacement))
        #endif
    }
}
