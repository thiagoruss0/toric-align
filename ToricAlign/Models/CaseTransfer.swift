import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

extension UTType {
    /// Tipo declarado no Info.plist (extensão .toricase).
    static let toricase = UTType(exportedAs: "com.thiagorusso.toricalign.case")
}

/// Documento para o fileExporter (salvar no iCloud Drive / Arquivos).
struct ToricaseDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.toricase] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Pacote de transferência de caso entre iPhones (ex.: 12 Pro na lâmpada de
/// fenda → 14 Pro no microscópio), via AirDrop. Tudo local, sem nuvem:
/// um arquivo `.toricase` = JSON com o caso e a foto de referência embutida.
struct CaseTransferPackage: Codable {
    var formatVersion: Int = 1
    var surgicalCase: SurgicalCase
    var imageJPEGBase64: String?
}

enum CaseTransfer {
    /// Serializa o caso + foto num pacote `.toricase`.
    static func exportData(for surgicalCase: SurgicalCase, image: UIImage?) throws -> Data {
        let package = CaseTransferPackage(
            surgicalCase: surgicalCase,
            imageJPEGBase64: image?.jpegData(compressionQuality: 0.9)?.base64EncodedString()
        )
        return try JSONEncoder().encode(package)
    }

    static func suggestedFileName(for surgicalCase: SurgicalCase) -> String {
        let safeName = surgicalCase.patientName.isEmpty ? "caso" :
            surgicalCase.patientName.replacingOccurrences(of: "/", with: "-")
        return "\(safeName)-\(surgicalCase.eye.rawValue)"
    }

    /// Cria o arquivo `.toricase` em tmp e devolve a URL para o ShareLink.
    static func exportURL(for surgicalCase: SurgicalCase, image: UIImage?) throws -> URL {
        let data = try exportData(for: surgicalCase, image: image)
        let safeName = surgicalCase.patientName.isEmpty ? "caso" :
            surgicalCase.patientName.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeName)-\(surgicalCase.eye.rawValue).toricase")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func importPackage(from url: URL) throws -> CaseTransferPackage {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(CaseTransferPackage.self, from: data)
    }
}

extension CaseStore {
    /// Importa um pacote recebido: salva a foto no disco local e insere ou
    /// atualiza o caso (mesmo id = reimportação substitui).
    @discardableResult
    func importPackage(_ package: CaseTransferPackage) -> SurgicalCase? {
        var surgicalCase = package.surgicalCase
        if let base64 = package.imageJPEGBase64,
           let data = Data(base64Encoded: base64),
           let image = UIImage(data: data),
           surgicalCase.reference != nil {
            if let fileName = saveReferenceImage(image, for: surgicalCase.id) {
                surgicalCase.reference?.imageFileName = fileName
            }
        }
        upsert(surgicalCase)
        return surgicalCase
    }
}
