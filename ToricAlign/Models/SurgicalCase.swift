import Foundation
import CoreGraphics

enum Eye: String, Codable, CaseIterable, Identifiable {
    case od = "OD"
    case os = "OE"
    var id: String { rawValue }
}

/// Ponto de referência anatômico (vaso conjuntival, cripta de íris) em
/// coordenadas normalizadas da imagem de referência (0–1, origem no canto
/// superior esquerdo da imagem já normalizada para "cima" real).
struct Landmark: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var x: Double
    var y: Double
}

/// Dados da foto de referência capturada na lâmpada de fenda (paciente sentado).
struct ReferenceData: Codable, Equatable, Hashable {
    /// Nome do arquivo JPEG dentro de Documents/references.
    var imageFileName: String
    /// Ângulo (graus, sentido anti-horário positivo) que a imagem precisa ser
    /// girada para que o horizonte VERDADEIRO (gravidade no momento da captura)
    /// fique horizontal na tela. 0 se o iPhone estava perfeitamente nivelado.
    var gravityRollDeg: Double
    /// Centro do limbo em coordenadas normalizadas da imagem (0–1).
    var limbusCenterX: Double
    var limbusCenterY: Double
    /// Raio do limbo como fração da LARGURA da imagem.
    var limbusRadiusFraction: Double
    /// Pontos de referência anatômicos marcados pelo cirurgião.
    var landmarks: [Landmark]

    var limbusCenter: CGPoint { CGPoint(x: limbusCenterX, y: limbusCenterY) }
}

struct SurgicalCase: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var patientName: String
    var eye: Eye
    /// Eixo alvo da LIO tórica (0–180°, convenção TABO). Preenchido no passo
    /// de PLANEJAMENTO, quando a biometria estiver disponível — o caso nasce
    /// na lâmpada de fenda só com nome e olho.
    var targetAxisDeg: Double?
    /// Eixo da incisão principal (opcional, também do planejamento).
    var incisionAxisDeg: Double?
    /// Cilindro da LIO (informativo, ex.: "T4 / 2,25 D").
    var lensNote: String
    var notes: String
    var createdAt = Date()
    var reference: ReferenceData?

    static func empty() -> SurgicalCase {
        SurgicalCase(patientName: "", eye: .od, targetAxisDeg: nil,
                     incisionAxisDeg: nil, lensNote: "", notes: "", reference: nil)
    }
}
