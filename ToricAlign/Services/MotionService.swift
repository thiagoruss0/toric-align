import Foundation
import CoreMotion

/// Serviço de sensores de movimento com dois papéis distintos:
///
/// 1. **Lâmpada de fenda (iPhone ~vertical, câmera horizontal):** a projeção da
///    gravidade no plano do sensor define o horizonte VERDADEIRO. Isso permite
///    registrar a foto de referência com o meridiano 0–180° objetivo, mesmo que
///    o iPhone esteja levemente girado no suporte do split beam.
///
/// 2. **Cirurgia (iPhone horizontal, câmera para baixo):** a gravidade fica
///    alinhada ao eixo óptico e NÃO informa rotação em torno dele. Usamos a
///    atitude do giroscópio (fusão de sensores, referência .xArbitraryZVertical)
///    decomposta em `twistDeg` — a rotação em torno do eixo da câmera desde o
///    baseline — para estabilizar o overlay em curto prazo se o microscópio ou
///    o iPhone girar. O `yawDeg` é informativo e não entra nessa conta.
///    Há deriva lenta (tipicamente < 1°/min) — o alinhamento visual com a foto
///    de referência continua sendo a verdade; o giro é só estabilizador.
final class MotionService: ObservableObject {
    private let manager = CMMotionManager()

    /// Ângulo (graus) do horizonte verdadeiro em relação ao eixo horizontal da
    /// imagem da câmera, no modo lâmpada de fenda. Positivo = anti-horário.
    @Published var gravityRollDeg: Double = 0
    /// Yaw atual (graus) — rotação em torno da vertical do mundo (informativo).
    @Published var yawDeg: Double = 0
    /// Rotação acumulada em torno do EIXO DA CÂMERA desde o último baseline
    /// (graus). Correta em qualquer inclinação do aparelho — é esta que a
    /// estabilização do overlay usa.
    @Published var twistDeg: Double = 0

    private var baselineQuaternion: CMQuaternion?
    /// Quão "de pé" o iPhone está (1 = vertical, 0 = deitado). Usado para
    /// avisar quando a leitura de horizonte por gravidade é confiável.
    @Published var uprightness: Double = 0

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let g = motion.gravity

            // Projeção da gravidade no plano da tela (X,Y do aparelho),
            // referenciada ao RETRATO: 0° quando o iPhone está de pé e
            // nivelado. Quem soma o offset da orientação de interface atual
            // (paisagem esquerda/direita) é a tela de captura, usando a mesma
            // orientação já rastreada pela câmera.
            let rollRad = atan2(-g.x, -g.y)
            self.gravityRollDeg = MotionService.normalizeDeg(rollRad * 180 / .pi)

            // Confiabilidade: magnitude da gravidade no plano da tela.
            self.uprightness = min(1, sqrt(g.x * g.x + g.y * g.y))

            self.yawDeg = motion.attitude.yaw * 180 / .pi

            // Decomposição "twist": rotação relativa desde o baseline,
            // expressa no referencial do aparelho, projetada no eixo Z
            // (o eixo óptico da câmera).
            if let base = self.baselineQuaternion {
                let rel = MotionService.multiply(MotionService.conjugate(base),
                                                 motion.attitude.quaternion)
                let twistRad = 2 * atan2(rel.z, rel.w)
                self.twistDeg = MotionService.normalizeDeg(twistRad * 180 / .pi)
            }
        }
    }

    /// Marca a orientação atual como zero da estabilização.
    func setTwistBaseline() {
        baselineQuaternion = manager.deviceMotion?.attitude.quaternion
        twistDeg = 0
    }

    func clearTwistBaseline() {
        baselineQuaternion = nil
        twistDeg = 0
    }

    // Álgebra de quaternions (produto de Hamilton) — CMAttitude não é copiável,
    // então guardamos o quaternion (struct) e fazemos a conta manualmente.
    static func conjugate(_ q: CMQuaternion) -> CMQuaternion {
        CMQuaternion(x: -q.x, y: -q.y, z: -q.z, w: q.w)
    }

    static func multiply(_ a: CMQuaternion, _ b: CMQuaternion) -> CMQuaternion {
        CMQuaternion(
            x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
        )
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    /// Normaliza para o intervalo (-180, 180]. A conta vive em `AxisMath`,
    /// que o modelo também usa; aqui fica só o nome que a tela já conhece.
    static func normalizeDeg(_ deg: Double) -> Double {
        AxisMath.normalizedRotationDeg(deg)
    }
}
