import Foundation
import os

/// Arquivo de diagnóstico do aparelho, ao qual se acrescentam linhas de texto.
/// Fica na pasta interna do app (fora dos casos e fora do app Arquivos).
/// Quem escreve decide o que anotar; aqui nada é do paciente.
final class DiagnosticFile {
    let url: URL
    private let header: String
    private let queue: DispatchQueue
    private let log: Logger
    private var handle: FileHandle?
    private var hasFailed = false

    private static let startedAt = ProcessInfo.processInfo.systemUptime

    /// Milissegundos desde que o diagnóstico começou: um relógio só para
    /// todos os arquivos, para as linhas de um poderem ser postas ao lado das
    /// do outro.
    static var elapsedMs: Int {
        Int(((ProcessInfo.processInfo.systemUptime - startedAt) * 1000).rounded())
    }

    /// `name` identifica o arquivo no registro do sistema.
    init(url: URL, header: String, name: String) {
        self.url = url
        self.header = header
        queue = DispatchQueue(label: "com.thiagorusso.ToricAlign.\(name)")
        log = Logger(subsystem: "com.thiagorusso.ToricAlign", category: name)
    }

    /// Espera as linhas já pedidas chegarem ao arquivo.
    func waitUntilWritten() {
        queue.sync {}
    }

    func write(_ line: String) {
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
                log.error("diagnóstico parou: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Abre o arquivo para acrescentar no fim, criando a pasta e o arquivo se
    /// faltarem, e marca o começo desta abertura do app.
    private func opened() throws -> FileHandle {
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
            + header + "\n"
        try file.write(contentsOf: Data(opening.utf8))
        return file
    }
}
