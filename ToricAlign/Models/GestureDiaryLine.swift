import Foundation
import CoreGraphics

/// Uma linha do diário dos gestos: o texto que o app anota para medir, com
/// dedos de verdade, o que a mão faz com o overlay da cirurgia.
///
/// Há dois tipos de linha, com as mesmas colunas. `dedos` diz onde os dedos
/// estão (quantos, a abertura entre os dois primeiros e o ângulo da linha
/// que os liga). `efeito` diz que aviso de gesto saiu e como o overlay ficou
/// depois dele. Colunas separadas por ponto e vírgula, número com ponto.
///
/// Só diagnóstico: não guarda nada do paciente nem do caso.
enum GestureDiaryLine {
    static let header =
        "t_ms;tipo;dedos;abertura_pt;angulo_graus;em_controle;aviso;valor;raio_pt;giro_graus;rastreio"
            + ";contato1_pt;contato2_pt"

    /// Onde os dedos da camada estão agora. `contactRadii` é o tamanho do
    /// contato de cada dedo no vidro (o raio maior que o iOS mede, em
    /// pontos), na ordem dos dedos; só os dois primeiros são anotados.
    /// `fingersElsewhere` diz se há um dedo em cima de um controle.
    static func fingers(atMs: Int, points: [CGPoint], contactRadii: [CGFloat] = [],
                        fingersElsewhere: Bool) -> String {
        let pair = points.count >= 2 ? (points[0], points[1]) : nil
        let gap = pair.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
        let angleDeg = pair.map { atan2($0.1.y - $0.0.y, $0.1.x - $0.0.x) * 180 / .pi }
        let contacts = (0..<2).map { finger in
            finger < contactRadii.count ? number(contactRadii[finger], decimals: 2) : ""
        }
        return joined([
            String(atMs), "dedos", String(points.count),
            gap.map { number($0, decimals: 2) } ?? "",
            angleDeg.map { number($0, decimals: 2) } ?? "",
            flag(fingersElsewhere), "", "", "", "", "",
        ] + contacts)
    }

    /// Um aviso de gesto e como o overlay ficou depois dele.
    static func effect(atMs: Int, event: HandGestureEvent, radius: CGFloat,
                       rotationDeg: Double, trackerOwnsPlacement: Bool) -> String {
        let (name, value) = described(event)
        return joined([
            String(atMs), "efeito", "", "", "", "", name,
            value.map { number($0, decimals: 4) } ?? "",
            number(radius, decimals: 2), number(rotationDeg, decimals: 2),
            flag(trackerOwnsPlacement), "", "",
        ])
    }

    /// O nome do aviso e o seu valor: pontos andados no arrasto, o quanto os
    /// dedos abriram na pinça, graus no giro. O fim de um gesto não tem valor.
    private static func described(_ event: HandGestureEvent) -> (name: String, value: Double?) {
        switch event {
        case let .drag(translation):
            ("arrasto", hypot(translation.width, translation.height))
        case let .dragEnded(translation):
            ("arrasto_fim", hypot(translation.width, translation.height))
        case let .pinch(magnification):
            ("pinca", magnification)
        case .pinchUndone:
            ("pinca_desfeita", nil)
        case .pinchEnded:
            ("pinca_fim", nil)
        case let .twist(degrees):
            ("giro", degrees)
        case .twistUndone:
            ("giro_desfeito", nil)
        case .twistEnded:
            ("giro_fim", nil)
        }
    }

    private static func joined(_ columns: [String]) -> String {
        columns.joined(separator: ";")
    }

    private static func flag(_ isOn: Bool) -> String { isOn ? "1" : "0" }

    /// Número com ponto decimal, igual em qualquer idioma do aparelho.
    private static func number(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
