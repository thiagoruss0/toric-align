import XCTest
import SwiftUI
@testable import ToricAlign

/// Defeito de segurança encontrado em 2026-08-14 por crítica cega: quando a
/// ciclotorção verdadeira cai FORA da janela de busca de ±15°, o pico encosta
/// na borda e o algoritmo devolvia o limite da janela com confiança ALTA. Um
/// caso medido daria 42,5° de erro aplicado em verde na tela de cirurgia.
///
/// Correção: pico na borda da janela significa confiança baixa, sempre — a
/// tela de cirurgia então recusa aplicar e pede ajuste manual.
final class SearchWindowTests: XCTestCase {

    private struct Rng {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(UInt64(1) << 53)
        }
        mutating func gaussian() -> Double {
            let u1 = Swift.max(next(), 1e-12)
            let u2 = next()
            return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
        }
    }

    private func circularDelta(_ deg: Double) -> Double {
        var d = deg.truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }

    /// Sinal sintético de anel: gaussianas nos ângulos dos vasos.
    private func ringSignal(vessels: [Double]) -> [Double] {
        var signal = [Double](repeating: 0, count: 360)
        for vessel in vessels {
            for bin in 0..<360 {
                let d = circularDelta(Double(bin) - vessel)
                signal[bin] += exp(-(d * d) / 72)
            }
        }
        return signal
    }

    /// Rotação real fora da janela precisa sair como confiança baixa, para a
    /// tela de cirurgia recusar em vez de aplicar o limite da janela.
    func testRotationOutsideSearchWindowIsNeverTrusted() throws {
        var rng = Rng(state: 7_654_321)
        var edgeCases = 0

        for _ in 0..<200 {
            let vessels = (0..<4).map { _ in rng.next() * 360 }
            let trueShift = (rng.next() < 0.5 ? -1.0 : 1.0) * (25 + rng.next() * 20)
            let reference = ringSignal(vessels: vessels)
            var live = [Double](repeating: 0, count: 360)
            for bin in 0..<360 {
                let source = ((bin - Int(trueShift.rounded())) % 360 + 360) % 360
                live[bin] = reference[source] + 0.05 * rng.gaussian()
            }

            guard let result = VesselRegistration.correlate(
                reference: reference, live: live,
                searchCenterDeg: 0, searchHalfWidthDeg: 15) else { continue }

            if abs(result.rotationDeg) >= 14 {
                edgeCases += 1
                XCTAssertEqual(result.quality, .baixa,
                               "rotação real \(trueShift)° fora da janela devolveu \(result.rotationDeg)° com confiança \(result.quality.rawValue)")
                XCTAssertTrue(result.outsideSearchWindow,
                              "a recusa precisa vir marcada como fora da janela, para a tela dar a instrução certa")
            }
        }
        print("MEDIDO rotação fora da janela — casos de borda: \(edgeCases) de 200")
        XCTAssertGreaterThan(edgeCases, 50,
                             "a varredura precisa produzir casos de borda para o teste valer")
    }

    /// Rotação DENTRO da janela continua sendo aceita normalmente: a guarda de
    /// borda não pode tornar o registro inútil.
    func testRotationInsideWindowKeepsFullConfidence() throws {
        var rng = Rng(state: 13_579)
        var trusted = 0

        for _ in 0..<100 {
            let vessels = (0..<4).map { _ in rng.next() * 360 }
            let trueShift = (-10 + rng.next() * 20).rounded()
            let reference = ringSignal(vessels: vessels)
            var live = [Double](repeating: 0, count: 360)
            for bin in 0..<360 {
                let source = ((bin - Int(trueShift)) % 360 + 360) % 360
                live[bin] = reference[source] + 0.02 * rng.gaussian()
            }

            guard let result = VesselRegistration.correlate(
                reference: reference, live: live,
                searchCenterDeg: 0, searchHalfWidthDeg: 15) else { continue }

            XCTAssertEqual(result.rotationDeg, trueShift, accuracy: 1.0)
            if result.quality != .baixa { trusted += 1 }
        }
        XCTAssertGreaterThan(trusted, 80,
                             "a guarda de borda está recusando registros bons dentro da janela")
    }

    /// A mensagem na tela manda "girar o overlay para perto do eixo e tocar em
    /// Auto de novo". Este teste prova que essa instrução funciona: recentrar a
    /// janela recupera o caso que foi recusado.
    func testRecenteringTheWindowRecoversARefusedRegistration() throws {
        var rng = Rng(state: 24_680)
        var recovered = 0
        var refused = 0

        for _ in 0..<60 {
            let vessels = (0..<4).map { _ in rng.next() * 360 }
            let trueShift = (rng.next() < 0.5 ? -1.0 : 1.0) * (20 + rng.next() * 8)
            let reference = ringSignal(vessels: vessels)
            var live = [Double](repeating: 0, count: 360)
            for bin in 0..<360 {
                let source = ((bin - Int(trueShift.rounded())) % 360 + 360) % 360
                live[bin] = reference[source] + 0.03 * rng.gaussian()
            }

            guard let first = VesselRegistration.correlate(
                reference: reference, live: live,
                searchCenterDeg: 0, searchHalfWidthDeg: 15),
                  first.outsideSearchWindow else { continue }
            refused += 1

            // O cirurgião gira até perto e toca Auto de novo: a janela passa a
            // ficar centrada no novo ajuste manual.
            let manual = trueShift.rounded()
            guard let second = VesselRegistration.correlate(
                reference: reference, live: live,
                searchCenterDeg: manual, searchHalfWidthDeg: 15) else { continue }
            if !second.outsideSearchWindow, second.quality != .baixa,
               abs(second.rotationDeg - trueShift.rounded()) < 1.5 {
                recovered += 1
            }
        }

        print("MEDIDO recuperação — recusados: \(refused) · recuperados ao recentrar: \(recovered)")
        XCTAssertGreaterThan(refused, 30, "a varredura precisa produzir recusas para o teste valer")
        XCTAssertGreaterThan(Double(recovered), Double(refused) * 0.8,
                             "recentrar a janela não recuperou a maioria: \(recovered) de \(refused)")
    }

    /// Valores de referência do commit 6d7ff8e no caso limpo (pico bem dentro
    /// da janela, portanto não afetado pela guarda de borda).
    @MainActor
    func testCleanRegistrationMatchesGoldenValues() throws {
        let circle = VesselRegistration.LimbusCircle(center: CGPoint(x: 600, y: 400),
                                                     radius: 0.32 * 800)
        let size = CGSize(width: 1200, height: 800)
        let reference = try XCTUnwrap(SyntheticEyeView.renderImage(size: size, rotationDeg: 0)?.cgImage)
        let live = try XCTUnwrap(SyntheticEyeView.renderImage(size: size, rotationDeg: 7)?.cgImage)

        let result = try XCTUnwrap(
            VesselRegistration.estimateRotation(reference: reference, referenceCircle: circle,
                                                live: live, liveCircle: circle,
                                                searchCenterDeg: 0))
        XCTAssertEqual(result.rotationDeg, 6.998149642026816, accuracy: 1e-12)
        XCTAssertEqual(result.peakCorrelation, 0.9947965246677329, accuracy: 1e-12)
        XCTAssertEqual(result.margin, 0.6364509533411432, accuracy: 1e-12)
        XCTAssertEqual(result.quality, .alta)
    }
}
