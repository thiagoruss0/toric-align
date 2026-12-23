import Foundation

/// Uma linha do diário do rastreio: que círculo cada quadro deu, quanto os
/// vasos dele bateram com a foto e se o anel o seguiu. Colunas separadas por
/// ponto e vírgula, número com ponto. Posições e raios em fração do quadro.
///
/// Só diagnóstico: não guarda imagem nem nada do paciente ou do caso.
enum TrackingDiaryLine {
    static let header =
        "t_ms;achado;vasos_r;giro_olho_graus;contraste;centro_x;centro_y;raio"
            + ";anel_x;anel_y;anel_raio;anel_giro_graus;segue;leitura_ms;giro_provado;inclinacao_graus;pontos_r"

    /// `achado` é `vasos` (confirmado pela foto), `borda` (só pelo contraste) ou
    /// `nada`. `giro_provado` diz se o giro lido passou nas provas para levar o
    /// overlay: 1, 0, ou vazio sem giro. `inclinacao_graus` é quanto o olho aparece
    /// inclinado em relação à foto, e `pontos_r`, a semelhança ponto a ponto. Sem círculo, `vasos_r` diz o quanto o
    /// melhor chegou perto.
    static func reading(atMs: Int, _ reading: LimbusReading, ring: RingInFrame,
                        isFollowed: Bool, tookMs: Int) -> String {
        let estimate = reading.estimate
        let found = estimate.map { $0.vesselMatch == nil ? "borda" : "vasos" } ?? "nada"
        let match = estimate?.vesselMatch
        return [
            String(atMs), found, number(reading.correlation, decimals: 3),
            number(match?.rotationDeg, decimals: 2),
            number(estimate?.contrast, decimals: 3),
            number(estimate?.centerX, decimals: 4), number(estimate?.centerY, decimals: 4),
            number(estimate?.radiusFraction, decimals: 4),
            number(ring.centerX, decimals: 4), number(ring.centerY, decimals: 4),
            number(ring.radiusFraction, decimals: 4), number(ring.rotationDeg, decimals: 2),
            isFollowed ? "1" : "0", String(tookMs),
            match.map { $0.isRotationReliable ? "1" : "0" } ?? "",
            number(match?.stretch.tiltDeg, decimals: 1),
            number(match?.pointCorrelation, decimals: 3),
        ].joined(separator: ";")
    }

    private static func number(_ value: Double?, decimals: Int) -> String {
        value.map {
            String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), $0)
        } ?? ""
    }
}
