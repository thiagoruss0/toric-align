import Foundation
import CoreGraphics
import os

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

    private let queue = DispatchQueue(label: "com.thiagorusso.ToricAlign.gesture-diary")
    private let log = Logger(subsystem: "com.thiagorusso.ToricAlign", category: "gestos")
    private let startedAt = ProcessInfo.processInfo.systemUptime
    private var handle: FileHandle?
    private var hasFailed = false

    private let home: URL

    /// `home` é a pasta de dados do app; os testes passam uma pasta deles.
    init(home: URL = URL(fileURLWithPath: NSHomeDirectory())) {
        self.home = home
    }

    /// O arquivo do diário.
    var fileURL: URL { home.appendingPathComponent(Self.relativePath) }

    /// Espera as linhas já pedidas chegarem ao arquivo.
    func waitUntilWritten() {
        queue.sync {}
    }

    /// Anota onde os dedos estão.
    func fingers(points: [CGPoint], fingersElsewhere: Bool) {
        #if DEBUG
        write(GestureDiaryLine.fingers(atMs: elapsedMs, points: points,
                                       fingersElsewhere: fingersElsewhere))
        #endif
    }

    /// Anota um aviso de gesto e como o overlay ficou depois dele.
    func effect(_ event: HandGestureEvent, radius: CGFloat, rotationDeg: Double,
                trackerOwnsPlacement: Bool) {
        #if DEBUG
        write(GestureDiaryLine.effect(atMs: elapsedMs, event: event, radius: radius,
                                      rotationDeg: rotationDeg,
                                      trackerOwnsPlacement: trackerOwnsPlacement))
        #endif
    }

    private var elapsedMs: Int {
        Int(((ProcessInfo.processInfo.systemUptime - startedAt) * 1000).rounded())
    }

    private func write(_ line: String) {
        queue.async { [self] in
            guard !hasFailed else { return }
            do {
                let file = try handle ?? opened()
                handle = file
                try file.write(contentsOf: Data((line + "\n").utf8))
            } catch {
                // Diagnóstico não pode atrapalhar a cirurgia: falhou uma
                // vez, para de tentar e deixa o motivo no registro do sistema.
                hasFailed = true
                log.error("diário dos gestos parou: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Abre o arquivo para acrescentar no fim, criando a pasta e o arquivo se
    /// faltarem, e marca o começo desta abertura do app.
    private func opened() throws -> FileHandle {
        let url = fileURL
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(),
                                    withIntermediateDirectories: true)
        if !manager.fileExists(atPath: url.path) {
            manager.createFile(atPath: url.path, contents: nil)
        }
        let file = try FileHandle(forWritingTo: url)
        try file.seekToEnd()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let opening = "# abertura \(ISO8601DateFormatter().string(from: Date())) versao \(version)\n"
            + GestureDiaryLine.header + "\n"
        try file.write(contentsOf: Data(opening.utf8))
        return file
    }
}
