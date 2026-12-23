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

/// Resultado pós-operatório — o dado da validação clínica. Registrado na
/// lâmpada de fenda depois da cirurgia (pupila dilatada, marcas da LIO
/// visíveis) e comparado ao eixo alvo do planejamento.
struct OutcomeData: Codable, Equatable, Hashable {
    /// Eixo em que a LIO ficou de fato (0–180°, TABO), medido no pós-op.
    var finalAxisDeg: Double
    /// Eixo da marca feita pelo método habitual (caneta / anel de Mendez) no
    /// mesmo olho, quando a cirurgia também foi marcada assim — o comparador
    /// dos primeiros casos.
    var manualAxisDeg: Double?
    /// Cilindro residual da refração pós-operatória (D), se já medido.
    var residualCylinderD: Double?
    /// Data da medida pós-operatória.
    var measuredAt: Date
    var notes: String
}

/// Registro do passo 4 — o que o app fez na cirurgia. Gravado pelo botão
/// "Gravar" da tela de cirurgia quando o cirurgião dá o overlay por alinhado.
/// É a covariável da validação: quanta rotação o app aplicou e se ela veio do
/// registro automático dos vasos ou da mão.
struct IntraopData: Codable, Equatable, Hashable {
    /// Rotação total aplicada ao overlay (graus, anti-horário positivo), em
    /// (−180°, 180°]: ciclotorção + giro da montagem.
    var appliedRotationDeg: Double
    /// O giro veio do registro automático dos vasos nesta cirurgia: do rastreio,
    /// que o aplica sozinho, ou do Auto aceito.
    var autoUsed: Bool
    /// Rotação que o registro mediu, sem a correção do cirurgião.
    var autoRotationDeg: Double?
    /// Correlação (r) dessa medida.
    var autoCorrelation: Double?
    /// Confiança dela ("alta" ou "media", como o algoritmo nomeia).
    var autoQuality: String?
    /// Estabilização por giroscópio ligada no momento da gravação.
    var gyroStabilized: Bool
    var recordedAt: Date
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
    /// Passo 5. Ausente nos casos gravados até a 0.3.7 (chave opcional no
    /// JSON), por isso `cases.json` e `.toricase` antigos continuam abrindo.
    var outcome: OutcomeData?
    /// Passo 4, gravado na cirurgia. Opcional pelo mesmo motivo: casos até a
    /// 0.3.8 não têm a chave.
    var intraop: IntraopData?

    /// Desvio assinado entre o eixo alvo e o eixo em que a LIO ficou, em
    /// [−90°, +90°) — positivo = LIO anti-horária ao alvo. Só existe com
    /// alvo e resultado.
    var axisDeviationDeg: Double? {
        guard let target = targetAxisDeg, let outcome else { return nil }
        return AxisMath.signedDifferenceDeg(from: target, to: outcome.finalAxisDeg)
    }

    /// Desvio da marca manual (caneta / Mendez) em relação ao alvo, quando houve.
    var manualDeviationDeg: Double? {
        guard let target = targetAxisDeg, let manual = outcome?.manualAxisDeg else { return nil }
        return AxisMath.signedDifferenceDeg(from: target, to: manual)
    }

    /// Quanto o cirurgião corrigiu à mão depois do Auto (aplicada − proposta),
    /// em (−180°, 180°]. Só existe quando o Auto foi aceito.
    var autoCorrectionDeg: Double? {
        guard let intraop, let auto = intraop.autoRotationDeg else { return nil }
        return AxisMath.normalizedRotationDeg(intraop.appliedRotationDeg - auto)
    }

    static func empty() -> SurgicalCase {
        SurgicalCase(patientName: "", eye: .od, targetAxisDeg: nil,
                     incisionAxisDeg: nil, lensNote: "", notes: "", reference: nil)
    }
}
