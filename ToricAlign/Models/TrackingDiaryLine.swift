import Foundation

/// Uma linha do diário do rastreio: que círculo cada quadro deu, quanto os
/// vasos dele bateram com a foto e se o anel o seguiu. Colunas separadas por
/// ponto e vírgula, número com ponto. Posições e raios em fração do quadro.
///
/// Só diagnóstico: não guarda imagem nem nada do paciente ou do caso.
enum TrackingDiaryLine {
    static let header =
        "t_ms;achado;vasos_r;giro_olho_graus;contraste;centro_x;centro_y;raio"
            + ";anel_x;anel_y;anel_raio;anel_giro_graus;segue;leitura_ms"

    /// `achado` é `vasos` (confirmado pela foto), `borda` (só pelo contraste),
    /// `girado` (os vasos batem, com o olho girado além da janela) ou `nada`.
    /// Sem círculo, `vasos_r` diz o quanto o melhor da janela chegou perto.
    static func reading(atMs: Int, _ reading: LimbusReading, ring: RingInFrame,
                        isFollowed: Bool, tookMs: Int) -> String {
        let estimate = reading.estimate
        let found = estimate.map { $0.vesselMatch == nil ? "borda" : "vasos" }
            ?? (reading.turnedEye == nil ? "nada" : "girado")
        return [
            String(atMs), found, number(reading.correlation, decimals: 3),
            number((estimate?.vesselMatch ?? reading.turnedEye)?.rotationDeg, decimals: 2),
            number(estimate?.contrast, decimals: 3),
            number(estimate?.centerX, decimals: 4), number(estimate?.centerY, decimals: 4),
            number(estimate?.radiusFraction, decimals: 4),
            number(ring.centerX, decimals: 4), number(ring.centerY, decimals: 4),
            number(ring.radiusFraction, decimals: 4), number(ring.rotationDeg, decimals: 2),
            isFollowed ? "1" : "0", String(tookMs),
        ].joined(separator: ";")
    }

    private static func number(_ value: Double?, decimals: Int) -> String {
        value.map {
            String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), $0)
        } ?? ""
    }
}
