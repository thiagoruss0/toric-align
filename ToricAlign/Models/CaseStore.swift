import Foundation
import UIKit

/// Persistência local simples: JSON em Documents/cases.json e fotos de
/// referência em Documents/references/*.jpg. Nenhum dado sai do aparelho.
@MainActor
final class CaseStore: ObservableObject {
    @Published var cases: [SurgicalCase] = []

    private let fm = FileManager.default

    private var documentsURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var casesURL: URL { documentsURL.appendingPathComponent("cases.json") }
    private var referencesDir: URL {
        let url = documentsURL.appendingPathComponent("references", isDirectory: true)
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: casesURL) else { return }
        if let decoded = try? JSONDecoder().decode([SurgicalCase].self, from: data) {
            cases = decoded.sorted { $0.createdAt > $1.createdAt }
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(cases) {
            try? data.write(to: casesURL, options: .atomic)
        }
    }

    func upsert(_ surgicalCase: SurgicalCase) {
        if let idx = cases.firstIndex(where: { $0.id == surgicalCase.id }) {
            cases[idx] = surgicalCase
        } else {
            cases.insert(surgicalCase, at: 0)
        }
        save()
    }

    func delete(_ surgicalCase: SurgicalCase) {
        if let ref = surgicalCase.reference {
            try? fm.removeItem(at: referencesDir.appendingPathComponent(ref.imageFileName))
        }
        cases.removeAll { $0.id == surgicalCase.id }
        save()
    }

    /// Salva a foto de referência em disco e devolve o nome do arquivo.
    func saveReferenceImage(_ image: UIImage, for caseID: UUID) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.92) else { return nil }
        let name = "ref-\(caseID.uuidString).jpg"
        do {
            try data.write(to: referencesDir.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    func referenceImage(for surgicalCase: SurgicalCase) -> UIImage? {
        guard let ref = surgicalCase.reference else { return nil }
        let url = referencesDir.appendingPathComponent(ref.imageFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}
