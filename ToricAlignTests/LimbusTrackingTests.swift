import XCTest
import SwiftUI
@testable import ToricAlign

/// Rastreio do limbo na captura da referência. O detector procura o círculo
/// onde a íris (escura) encontra a esclera (clara), olhando só os arcos
/// laterais, que as pálpebras não cobrem.
///
/// Os olhos destes testes são DESENHADOS, com geometria conhecida. Eles provam
/// que a conta acha o círculo que foi desenhado; nenhum deles prova o
/// comportamento num olho de verdade, sob a luz da lâmpada de fenda.
final class LimbusTrackingTests: XCTestCase {

    // MARK: olho desenhado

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

    private struct EyeSpec {
        var width = 160
        var height = 120
        var centerX = 80.0
        var centerY = 60.0
        var radius = 36.0
        /// Tons de cinza 0–255.
        var iris = 90.0
        var sclera = 220.0
        var pupil = 12.0
        var pupilFraction = 0.28
        /// Pálpebras: cobrem acima de `centerY − lidTop·raio` e abaixo de
        /// `centerY + lidBottom·raio`.
        var lidTop: Double? = nil
        var lidBottom: Double? = nil
        var skin = 150.0
        var noise = 0.0
        var seed: UInt64 = 7
    }

    /// 0 antes da borda, 1 depois, com rampa de `2 × halfWidth` px: o limbo
    /// real é uma transição, não um degrau seco.
    private func ramp(_ signedDistance: Double, halfWidth: Double) -> Double {
        Swift.min(1, Swift.max(0, (signedDistance + halfWidth) / (2 * halfWidth)))
    }

    private func eyeImage(_ spec: EyeSpec) throws -> GrayImage {
        var rng = Rng(state: spec.seed)
        var pixels = [UInt8](repeating: 0, count: spec.width * spec.height)
        for row in 0..<spec.height {
            for col in 0..<spec.width {
                // Centro do pixel em coordenadas contínuas da imagem.
                let x = Double(col) + 0.5
                let y = Double(row) + 0.5
                let distance = hypot(x - spec.centerX, y - spec.centerY)
                let limbus = ramp(distance - spec.radius, halfWidth: 1.5)
                var value = spec.iris + (spec.sclera - spec.iris) * limbus
                let pupilEdge = ramp(distance - spec.radius * spec.pupilFraction, halfWidth: 1)
                value = spec.pupil + (value - spec.pupil) * pupilEdge
                if let top = spec.lidTop, y < spec.centerY - top * spec.radius { value = spec.skin }
                if let bottom = spec.lidBottom, y > spec.centerY + bottom * spec.radius { value = spec.skin }
                if spec.noise > 0 { value += rng.gaussian() * spec.noise }
                pixels[row * spec.width + col] = UInt8(Swift.max(0, Swift.min(255, value.rounded())))
            }
        }
        return try XCTUnwrap(GrayImage(width: spec.width, height: spec.height, pixels: pixels))
    }

    private func assertMatches(_ estimate: LimbusDetector.Estimate, _ spec: EyeSpec,
                               tolerancePixels: Double,
                               file: StaticString = #filePath, line: UInt = #line) {
        let width = Double(spec.width)
        let height = Double(spec.height)
        XCTAssertEqual(estimate.centerX * width, spec.centerX, accuracy: tolerancePixels,
                       "centro X (px)", file: file, line: line)
        XCTAssertEqual(estimate.centerY * height, spec.centerY, accuracy: tolerancePixels,
                       "centro Y (px)", file: file, line: line)
        XCTAssertEqual(estimate.radiusFraction * width, spec.radius, accuracy: tolerancePixels,
                       "raio (px)", file: file, line: line)
    }

    // MARK: detector

    func testFindsACenteredLimbus() throws {
        let spec = EyeSpec()
        let estimate = try XCTUnwrap(LimbusDetector.detect(in: try eyeImage(spec)))
        assertMatches(estimate, spec, tolerancePixels: 0.75)
        XCTAssertGreaterThan(estimate.contrast, 0.4, "degrau íris→esclera desenhado: 130/255")
        XCTAssertGreaterThan(estimate.coverage, 0.9)
    }

    func testFindsAnOffCenterLimbusUnderEyelidsAndNoise() throws {
        var spec = EyeSpec()
        spec.centerX = 92.3
        spec.centerY = 55.6
        spec.radius = 31.4
        spec.lidTop = 0.55
        spec.lidBottom = 0.8
        spec.noise = 6
        let estimate = try XCTUnwrap(LimbusDetector.detect(in: try eyeImage(spec)))
        assertMatches(estimate, spec, tolerancePixels: 1.0)
    }

    /// Íris clara com pupila dilatada: o degrau pupila→íris é MAIOR que o
    /// degrau íris→esclera. Sem a regra do círculo de fora, o detector
    /// travaria na pupila.
    func testPrefersTheLimbusOverADilatedPupilInALightIris() throws {
        var spec = EyeSpec()
        spec.iris = 150
        spec.sclera = 225
        spec.pupil = 10
        spec.pupilFraction = 0.6
        let estimate = try XCTUnwrap(LimbusDetector.detect(in: try eyeImage(spec)))
        assertMatches(estimate, spec, tolerancePixels: 1.0)
    }

    func testReportsNothingWhenThereIsNoEye() throws {
        // Só ruído em torno de um cinza médio.
        var rng = Rng(state: 11)
        let noisePixels = (0..<(160 * 120)).map { _ in
            UInt8(Swift.max(0, Swift.min(255, (128 + rng.gaussian() * 10).rounded())))
        }
        let noise = try XCTUnwrap(GrayImage(width: 160, height: 120, pixels: noisePixels))
        XCTAssertNil(LimbusDetector.detect(in: noise))

        // Campo do microscópio sem olho: disco CLARO sobre fundo preto. O
        // contraste está invertido (claro dentro, escuro fora) e não é limbo.
        var field = EyeSpec()
        field.iris = 220
        field.sclera = 8
        field.pupilFraction = 0
        field.pupil = 220
        XCTAssertNil(LimbusDetector.detect(in: try eyeImage(field)))
    }

    func testNearSearchFollowsTheEyeBetweenFrames() throws {
        let first = EyeSpec()
        let locked = try XCTUnwrap(LimbusDetector.detect(in: try eyeImage(first)))

        var second = first
        second.centerX += 6
        second.centerY -= 4
        second.radius += 1.5
        second.noise = 4
        let followed = try XCTUnwrap(LimbusDetector.detect(in: try eyeImage(second), near: locked))
        assertMatches(followed, second, tolerancePixels: 1.0)
    }

    func testNearSearchDoesNotInventATargetWhenTheEyeLeft() throws {
        let locked = try XCTUnwrap(LimbusDetector.detect(in: try eyeImage(EyeSpec())))
        let blank = try XCTUnwrap(GrayImage(width: 160, height: 120,
                                            pixels: [UInt8](repeating: 200, count: 160 * 120)))
        XCTAssertNil(LimbusDetector.detect(in: blank, near: locked))
    }

    /// As unidades são as de `ReferenceData`: centro em fração da largura e da
    /// altura, raio em fração da LARGURA.
    func testEstimateUsesTheReferenceDataUnits() throws {
        var spec = EyeSpec()
        spec.width = 200
        spec.height = 100
        spec.centerX = 120
        spec.centerY = 40
        spec.radius = 30
        let estimate = try XCTUnwrap(LimbusDetector.detect(in: try eyeImage(spec)))
        XCTAssertEqual(estimate.centerX, 0.6, accuracy: 0.005)
        XCTAssertEqual(estimate.centerY, 0.4, accuracy: 0.01)
        XCTAssertEqual(estimate.radiusFraction, 0.15, accuracy: 0.005)
        XCTAssertEqual(estimate.aspect, 2.0, accuracy: 1e-9)
    }

    /// A primeira linha do buffer é o TOPO da imagem; se viesse invertida, o
    /// círculo detectado cairia espelhado na vertical.
    func testGrayImageKeepsTheTopRowFirst() throws {
        let size = CGSize(width: 40, height: 20)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 10))
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 10, width: 40, height: 10))
        }
        let gray = try XCTUnwrap(GrayImage(cgImage: try XCTUnwrap(image.cgImage), maxWidth: 40))
        XCTAssertEqual(gray.width, 40)
        XCTAssertEqual(gray.height, 20)
        XCTAssertGreaterThan(gray.pixels[2 * 40 + 20], 200, "topo deveria ser branco")
        XCTAssertLessThan(gray.pixels[17 * 40 + 20], 50, "base deveria ser preta")
    }

    /// O olho sintético do simulador, fora do centro e em dois zooms, achado
    /// onde foi desenhado: limbo de raio 0,32 × altura × zoom. O zoom é
    /// digital, amplia a imagem a partir do centro: o olho fora do centro
    /// fica também mais longe dele, na mesma proporção, como no aparelho.
    @MainActor
    func testFindsTheSyntheticEyeWhereItWasDrawn() throws {
        let size = CGSize(width: 800, height: 500)
        let offset = CGSize(width: 0.10, height: 0.04)
        for zoom in [1.0, 1.5] {
            let image = try XCTUnwrap(
                SyntheticEyeView.renderImage(size: size, zoom: zoom, eyeOffset: offset)?.cgImage)
            let estimate = try XCTUnwrap(LimbusDetector.detect(inPhoto: image), "zoom \(zoom)")
            XCTAssertEqual(estimate.centerX, (400 + 0.10 * 500 * zoom) / 800, accuracy: 0.005,
                           "zoom \(zoom)")
            XCTAssertEqual(estimate.centerY, (250 + 0.04 * 500 * zoom) / 500, accuracy: 0.008,
                           "zoom \(zoom)")
            XCTAssertEqual(estimate.radiusFraction, 0.32 * 500 * zoom / 800, accuracy: 0.005,
                           "zoom \(zoom)")
        }
    }

    // MARK: estado do rastreio

    private func estimate(x: Double = 0.5, y: Double = 0.5,
                          radius: Double = 0.2) -> LimbusDetector.Estimate {
        LimbusDetector.Estimate(centerX: x, centerY: y, radiusFraction: radius,
                                aspect: 4.0 / 3.0, contrast: 0.4, coverage: 1)
    }

    func testLockNeedsTwoAgreeingDetections() {
        let afterOne = LimbusTrackState().updated(with: estimate())
        XCTAssertFalse(afterOne.isLocked, "uma detecção isolada ainda não trava")
        let afterTwo = afterOne.updated(with: estimate(x: 0.502))
        XCTAssertTrue(afterTwo.isLocked)
    }

    func testCoastsThroughABriefLossThenDrops() {
        let locked = LimbusTrackState().updated(with: estimate()).updated(with: estimate())
        let oneMiss = locked.updated(with: nil)
        let twoMisses = oneMiss.updated(with: nil)
        XCTAssertTrue(twoMisses.isLocked, "duas falhas seguidas (piscada) não soltam a trava")
        XCTAssertEqual(twoMisses.estimate, locked.estimate, "sem medida nova, o círculo fica onde estava")
        let threeMisses = twoMisses.updated(with: nil)
        XCTAssertFalse(threeMisses.isLocked)
        XCTAssertNil(threeMisses.estimate)
    }

    func testSmoothingHalvesFrameToFrameJitter() throws {
        let locked = LimbusTrackState().updated(with: estimate()).updated(with: estimate())
        let nudged = locked.updated(with: estimate(x: 0.52, radius: 0.21))
        let smoothed = try XCTUnwrap(nudged.estimate)
        XCTAssertEqual(smoothed.centerX, 0.51, accuracy: 1e-9)
        XCTAssertEqual(smoothed.radiusFraction, 0.205, accuracy: 1e-9)
    }

    func testAJumpToADifferentTargetRestartsTheLock() throws {
        let locked = LimbusTrackState().updated(with: estimate()).updated(with: estimate())
        // Centro a mais de meio raio de distância: outro alvo, não o mesmo olho.
        let jumped = locked.updated(with: estimate(x: 0.7))
        XCTAssertFalse(jumped.isLocked)
        XCTAssertEqual(try XCTUnwrap(jumped.estimate).centerX, 0.7, accuracy: 1e-9,
                       "alvo novo entra sem média com o antigo")
    }

    /// Pupila muito dilatada: 9 mm num limbo de 11,7 mm, 0,77 do tamanho. Se
    /// o rastreio a tomasse pelo mesmo alvo, a média puxaria o anel do limbo
    /// para ela aos poucos, sem a tela de cirurgia ser consultada.
    func testADilatedPupilIsNotTheSameTargetAsTheLimbus() {
        let onLimbus = LimbusTrackState().updated(with: estimate()).updated(with: estimate())
        XCTAssertFalse(onLimbus.updated(with: estimate(radius: 0.2 * 0.77)).isLocked,
                       "0,77 do limbo é outro círculo: a trava recomeça")
        XCTAssertTrue(onLimbus.updated(with: estimate(radius: 0.2 * 0.9)).isLocked,
                      "variação pequena de tamanho continua sendo o mesmo olho")
    }

    func testSteadyOnlyWhenTheEyeStopsMoving() {
        let locked = LimbusTrackState().updated(with: estimate()).updated(with: estimate())
        XCTAssertTrue(locked.isSteady)
        // 0,03 da largura num raio de 0,2 = 15 % do raio num quadro: movimento.
        let moving = locked.updated(with: estimate(x: 0.53))
        XCTAssertTrue(moving.isLocked)
        XCTAssertFalse(moving.isSteady)
    }

    // MARK: laço do rastreio

    /// Faz o papel da câmera: entrega o quadro que estiver guardado, ou nada.
    @MainActor
    private final class FrameSource {
        var frame: GrayImage?
        init(_ frame: GrayImage?) { self.frame = frame }
    }

    /// Espera uma condição do rastreador sem prender a fila principal.
    @MainActor
    private func waitUntil(_ what: String, timeout: TimeInterval = 6,
                           _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertTrue(condition(), what)
    }

    @MainActor
    func testTrackerDropsTheLockWhenFramesStopArriving() async throws {
        // Câmera parada ou interrompida deixa de entregar quadros. O anel não
        // pode continuar "travado" sobre a última imagem que viu.
        let camera = FrameSource(try eyeImage(EyeSpec()))
        let tracker = LimbusTracker()
        let loop = Task { await tracker.run { camera.frame } }
        defer { loop.cancel() }

        await waitUntil("trava com o olho no quadro") { tracker.state.isLocked }
        camera.frame = nil
        await waitUntil("solta quando os quadros param") { tracker.state.estimate == nil }
    }

    @MainActor
    func testTrackerStartsEveryRunFromScratch() async throws {
        // Voltar para a tela reinicia o laço. O que estava travado antes não
        // descreve o que a câmera vê agora.
        let camera = FrameSource(try eyeImage(EyeSpec()))
        let tracker = LimbusTracker()
        let first = Task { await tracker.run { camera.frame } }
        await waitUntil("trava na primeira execução") { tracker.state.isLocked }
        first.cancel()
        await first.value

        // A segunda execução anota o estado no primeiro pedido de quadro,
        // antes de qualquer leitura. Esperar a trava cair não serviria de
        // prova: sem quadros ela cai sozinha em menos de um segundo.
        XCTAssertTrue(tracker.state.isLocked, "a primeira execução deixa a trava para trás")
        camera.frame = nil
        let notes = SecondRun()
        let second = Task {
            await tracker.run {
                if notes.stateAtFirstRead == nil { notes.stateAtFirstRead = tracker.state }
                return camera.frame
            }
        }
        defer { second.cancel() }
        await waitUntil("pede o primeiro quadro") { notes.stateAtFirstRead != nil }
        XCTAssertEqual(notes.stateAtFirstRead, LimbusTrackState(),
                       "a trava antiga some antes da primeira leitura")
    }

    /// O que o teste do recomeço anota de dentro do laço do rastreio.
    @MainActor
    private final class SecondRun {
        var stateAtFirstRead: LimbusTrackState?
    }

    /// O que o teste do zoom anota de dentro do laço do rastreio.
    @MainActor
    private final class ZoomDuringRead {
        var radiusBeforeZoom: Double?
        var stateRightAfterZoom: LimbusTrackState?
        var stateAfterTheLateFrame: LimbusTrackState?
    }

    /// O zoom muda enquanto um quadro é lido: a medida desse quadro está na
    /// escala antiga. Misturá-la com a estimativa, que já foi para a escala
    /// nova, puxaria o anel de volta a cada leitura enquanto o zoom se move.
    @MainActor
    func testAMeasurementTakenAcrossAZoomChangeIsThrownAway() async throws {
        let eye = try eyeImage(EyeSpec())
        let tracker = LimbusTracker()
        let notes = ZoomDuringRead()
        let zoomRatio = 1.1
        let loop = Task {
            await tracker.run {
                if notes.radiusBeforeZoom != nil {
                    // Primeira leitura depois do quadro atrasado: guarda o que
                    // ele deixou. Daqui em diante a câmera não entrega mais nada.
                    if notes.stateAfterTheLateFrame == nil {
                        notes.stateAfterTheLateFrame = tracker.state
                    }
                    return nil
                }
                if tracker.state.isLocked, let radius = tracker.state.estimate?.radiusFraction {
                    // O zoom muda aqui, e o quadro entregue ainda é o de antes.
                    notes.radiusBeforeZoom = radius
                    tracker.zoomChanged(byRatio: zoomRatio)
                    notes.stateRightAfterZoom = tracker.state
                }
                return eye
            }
        }
        defer { loop.cancel() }

        await waitUntil("lê o quadro seguinte ao do zoom") { notes.stateAfterTheLateFrame != nil }
        let before = try XCTUnwrap(notes.radiusBeforeZoom)
        let after = try XCTUnwrap(notes.stateAfterTheLateFrame?.estimate)
        XCTAssertEqual(after.radiusFraction, before * zoomRatio, accuracy: 1e-9,
                       "a estimativa fica na escala nova, sem média com o quadro antigo")
        // Nem acerto nem falha: se o quadro atrasado contasse como falha, três
        // passos seguidos do controle de zoom soltariam a trava.
        XCTAssertEqual(notes.stateAfterTheLateFrame, notes.stateRightAfterZoom,
                       "o quadro atrasado não muda nada: nem acerto, nem falha")
    }

    func testAnEmptyTrackStaysEmptyWhileNothingIsFound() {
        // Procurando sem achar, o estado não muda: a tela não precisa
        // redesenhar a cada tentativa.
        let empty = LimbusTrackState()
        XCTAssertEqual(empty.updated(with: nil), empty)
        XCTAssertEqual(empty.updated(with: nil).updated(with: nil), empty)
    }

    func testALiveFrameMustBeRecent() {
        // Sem limite de idade qualquer quadro guardado serve (registro dos vasos).
        XCTAssertTrue(CameraService.isFresh(arrivedAt: 10, now: 500, maxAge: nil))
        XCTAssertTrue(CameraService.isFresh(arrivedAt: 10, now: 10.2, maxAge: 0.5))
        XCTAssertFalse(CameraService.isFresh(arrivedAt: 10, now: 11, maxAge: 0.5),
                       "quadro de um segundo atrás é imagem congelada")
    }

    // MARK: geometria do preview

    func testPreviewGeometryLetterboxesAFourByThreeFrame() {
        let geometry = PreviewGeometry(viewSize: CGSize(width: 844, height: 390),
                                       frameAspect: 4.0 / 3.0, flip180: false)
        XCTAssertEqual(geometry.frameRect.minX, 162, accuracy: 1e-6)
        XCTAssertEqual(geometry.frameRect.width, 520, accuracy: 1e-6)
        XCTAssertEqual(geometry.frameRect.height, 390, accuracy: 1e-6)
        let origin = geometry.viewPoint(normalizedX: 0, normalizedY: 0)
        XCTAssertEqual(origin.x, 162, accuracy: 1e-6)
        XCTAssertEqual(origin.y, 0, accuracy: 1e-6)
        let middle = geometry.viewPoint(normalizedX: 0.5, normalizedY: 0.5)
        XCTAssertEqual(middle.x, 422, accuracy: 1e-6)
        XCTAssertEqual(middle.y, 195, accuracy: 1e-6)
        XCTAssertEqual(geometry.viewLength(frameWidthFraction: 0.25), 130, accuracy: 1e-6)
    }

    func testPreviewGeometryMirrorsWhenThePreviewIsTurned180() {
        let geometry = PreviewGeometry(viewSize: CGSize(width: 844, height: 390),
                                       frameAspect: 4.0 / 3.0, flip180: true)
        let origin = geometry.viewPoint(normalizedX: 0, normalizedY: 0)
        XCTAssertEqual(origin.x, 682, accuracy: 1e-6)
        XCTAssertEqual(origin.y, 390, accuracy: 1e-6)
    }

    func testPreviewGeometryBarsGoOnTopWhenTheFrameIsWiderThanTheView() {
        let geometry = PreviewGeometry(viewSize: CGSize(width: 600, height: 400),
                                       frameAspect: 3, flip180: false)
        XCTAssertEqual(geometry.frameRect.minY, 100, accuracy: 1e-6)
        XCTAssertEqual(geometry.frameRect.height, 200, accuracy: 1e-6)
    }

    // MARK: escala de graus

    func testDegreeLabelsFallBackToThirtyWhenTheRingIsTooSmall() {
        XCTAssertEqual(ProtractorView.effectiveLabelStep(requested: 10, radius: 120), 10)
        XCTAssertEqual(ProtractorView.effectiveLabelStep(requested: 10, radius: 60), 30,
                       "anel pequeno: números de 10 em 10 se sobrepõem")
        XCTAssertEqual(ProtractorView.effectiveLabelStep(requested: 30, radius: 120), 30)
    }
}
