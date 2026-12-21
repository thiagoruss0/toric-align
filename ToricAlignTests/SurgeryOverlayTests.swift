import XCTest
import SwiftUI
@testable import ToricAlign

/// Tela de cirurgia: o overlay (foto fantasma, anel de graus, eixos) segue o
/// limbo rastreado, e a incisão é desenhada em escala sobre ele.
///
/// Como nos testes do rastreio, os olhos aqui são DESENHADOS. Provam que a
/// conta leva o overlay ao olho que foi desenhado; nenhum prova o
/// comportamento num olho de verdade, sob o microscópio.
final class SurgeryOverlayTests: XCTestCase {

    private func estimate(x: Double = 0.5, y: Double = 0.5, radius: Double = 0.2,
                          aspect: Double = 4.0 / 3.0) -> LimbusDetector.Estimate {
        LimbusDetector.Estimate(centerX: x, centerY: y, radiusFraction: radius,
                                aspect: aspect, contrast: 0.4, coverage: 1)
    }

    private func locked(on estimate: LimbusDetector.Estimate) -> LimbusTrackState {
        LimbusTrackState().updated(with: estimate).updated(with: estimate)
    }

    // MARK: limbo rastreado na tela

    func testTrackedLimbusLandsWhereTheEyeIsOnScreen() throws {
        let state = locked(on: estimate(x: 0.6, y: 0.4, radius: 0.2))
        let limbus = try XCTUnwrap(
            state.limbusOnScreen(viewSize: CGSize(width: 800, height: 600), flip180: false))
        XCTAssertEqual(limbus.center.x, 480, accuracy: 1e-6)
        XCTAssertEqual(limbus.center.y, 240, accuracy: 1e-6)
        XCTAssertEqual(limbus.radius, 160, accuracy: 1e-6)
    }

    /// Tela do iPhone 12 Pro com quadro 4:3: sobram faixas pretas de 162 pt de
    /// cada lado, e o quadro ocupa 520 pt de largura.
    func testTrackedLimbusAccountsForTheBlackBarsBesideAFourByThreeFrame() throws {
        let state = locked(on: estimate(x: 0.6, y: 0.4, radius: 0.2))
        let limbus = try XCTUnwrap(
            state.limbusOnScreen(viewSize: CGSize(width: 844, height: 390), flip180: false))
        XCTAssertEqual(limbus.center.x, 162 + 0.6 * 520, accuracy: 1e-6)
        XCTAssertEqual(limbus.center.y, 0.4 * 390, accuracy: 1e-6)
        XCTAssertEqual(limbus.radius, 0.2 * 520, accuracy: 1e-6)
    }

    func testTrackedLimbusMirrorsWhenThePreviewIsTurned180() throws {
        let state = locked(on: estimate(x: 0.6, y: 0.4, radius: 0.2))
        let limbus = try XCTUnwrap(
            state.limbusOnScreen(viewSize: CGSize(width: 800, height: 600), flip180: true))
        XCTAssertEqual(limbus.center.x, 320, accuracy: 1e-6)
        XCTAssertEqual(limbus.center.y, 360, accuracy: 1e-6)
        XCTAssertEqual(limbus.radius, 160, accuracy: 1e-6, "o tamanho não muda com o giro")
    }

    func testThereIsNoTrackedLimbusBeforeTheLock() {
        let afterOne = LimbusTrackState().updated(with: estimate())
        XCTAssertNil(afterOne.limbusOnScreen(viewSize: CGSize(width: 800, height: 600), flip180: false),
                     "uma detecção isolada ainda não move o overlay")
    }

    /// Uma piscada (até duas leituras perdidas) não tira o overlay do lugar;
    /// na terceira o olho conta como perdido e o overlay deixa de ser levado.
    func testTrackedLimbusHoldsThroughABlinkAndEndsWhenTheEyeIsLost() throws {
        let size = CGSize(width: 800, height: 600)
        let seen = locked(on: estimate(x: 0.6, y: 0.4))
        let before = try XCTUnwrap(seen.limbusOnScreen(viewSize: size, flip180: false))

        let oneMiss = seen.updated(with: nil)
        let twoMisses = oneMiss.updated(with: nil)
        XCTAssertEqual(oneMiss.limbusOnScreen(viewSize: size, flip180: false), before)
        XCTAssertEqual(twoMisses.limbusOnScreen(viewSize: size, flip180: false), before)

        let lost = twoMisses.updated(with: nil)
        XCTAssertNil(lost.limbusOnScreen(viewSize: size, flip180: false))
    }

    func testThereIsNoTrackedLimbusWithoutAScreenSize() {
        XCTAssertNil(locked(on: estimate()).limbusOnScreen(viewSize: .zero, flip180: false))
    }

    /// De ponta a ponta com o olho do simulador: desenhado fora do centro,
    /// lido na resolução do vídeo (160 px), o overlay cai sobre ele com erro
    /// menor que o limite que o próprio app usa para dizer "parado".
    @MainActor
    func testOverlayLandsOnTheSyntheticEyeAsDrawnOnScreen() throws {
        let viewSize = CGSize(width: 800, height: 500)
        let offset = CGSize(width: 0.10, height: 0.04)
        let half = CGSize(width: viewSize.width / 2, height: viewSize.height / 2)
        for zoom in [1.0, 1.5] {
            let frame = try XCTUnwrap(
                SyntheticEyeView.renderImage(size: half, rotationDeg: 8, zoom: zoom, eyeOffset: offset)?
                    .cgImage.flatMap { GrayImage(cgImage: $0, maxWidth: LimbusDetector.trackingWidth) })
            let detection = try XCTUnwrap(LimbusDetector.detect(in: frame), "zoom \(zoom)")
            let state = LimbusTrackState().updated(with: detection).updated(with: detection)

            let drawnRadius = 0.32 * 500 * zoom
            let tolerance = LimbusTrackState.steadyShareOfRadius * drawnRadius

            // O zoom digital amplia a partir do centro: o olho fora do centro
            // fica mais longe dele na mesma proporção.
            let drawnX = 400 + 0.10 * 500 * zoom
            let drawnY = 250 + 0.04 * 500 * zoom

            let upright = try XCTUnwrap(state.limbusOnScreen(viewSize: viewSize, flip180: false))
            XCTAssertEqual(upright.center.x, drawnX, accuracy: tolerance, "zoom \(zoom)")
            XCTAssertEqual(upright.center.y, drawnY, accuracy: tolerance, "zoom \(zoom)")
            XCTAssertEqual(upright.radius, drawnRadius, accuracy: tolerance, "zoom \(zoom)")

            // Com o preview girado 180° o olho aparece espelhado pelo centro.
            let turned = try XCTUnwrap(state.limbusOnScreen(viewSize: viewSize, flip180: true))
            XCTAssertEqual(turned.center.x, 800 - drawnX, accuracy: tolerance, "zoom \(zoom)")
            XCTAssertEqual(turned.center.y, 500 - drawnY, accuracy: tolerance, "zoom \(zoom)")
        }
    }

    /// A bancada do simulador tem de se comportar como o aparelho no zoom, ou
    /// a conferência do zoom nela não vale nada: o olho desenhado a 1,5× tem
    /// de cair onde a conta do overlay o põe ao ampliar o círculo de 1×.
    @MainActor
    func testTheSimulatorEyeZoomsTheWayTheOverlayDoes() throws {
        let viewSize = CGSize(width: 800, height: 500)
        let viewCenter = CGPoint(x: 400, y: 250)
        let offset = CGSize(width: 0.10, height: 0.04)
        let half = CGSize(width: viewSize.width / 2, height: viewSize.height / 2)

        func circleOnScreen(zoom: CGFloat) throws -> LimbusOnScreen {
            let frame = try XCTUnwrap(
                SyntheticEyeView.renderImage(size: half, zoom: zoom, eyeOffset: offset)?
                    .cgImage.flatMap { GrayImage(cgImage: $0, maxWidth: LimbusDetector.trackingWidth) })
            let detection = try XCTUnwrap(LimbusDetector.detect(in: frame), "zoom \(zoom)")
            let state = LimbusTrackState().updated(with: detection).updated(with: detection)
            return try XCTUnwrap(state.limbusOnScreen(viewSize: viewSize, flip180: false))
        }

        let zoom: CGFloat = 1.5
        let expected = try circleOnScreen(zoom: 1).rescaled(byZoomRatio: zoom, around: viewCenter)
        let seen = try circleOnScreen(zoom: zoom)
        let tolerance = LimbusTrackState.steadyShareOfRadius * expected.radius
        XCTAssertEqual(seen.center.x, expected.center.x, accuracy: tolerance)
        XCTAssertEqual(seen.center.y, expected.center.y, accuracy: tolerance)
        XCTAssertEqual(seen.radius, expected.radius, accuracy: tolerance)
    }

    // MARK: incisão em escala

    func testOfferedBladeWidthsAreTwoPointTwoAndTwoPointFour() {
        XCTAssertEqual(IncisionGeometry.widthsMM, [2.2, 2.4])
        XCTAssertTrue(IncisionGeometry.widthsMM.contains(IncisionGeometry.defaultWidthMM))
    }

    /// A incisão é uma corda no círculo do limbo. Num limbo de 11,7 mm, a de
    /// 2,2 mm ocupa asin(1,1 / 5,85) = 10,84° para cada lado do meridiano.
    func testIncisionHalfAngleForTheTwoBladeWidths() throws {
        XCTAssertEqual(try XCTUnwrap(IncisionGeometry.halfAngleDeg(widthMM: 2.2)), 10.84, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(IncisionGeometry.halfAngleDeg(widthMM: 2.4)), 11.84, accuracy: 0.01)
    }

    /// Limbo de 117 pt de raio representa 11,7 mm de diâmetro: 20 pt por mm.
    func testIncisionOnScreenHasTheBladeWidthInScale() throws {
        let center = CGPoint(x: 300, y: 200)
        let ends = try XCTUnwrap(
            IncisionGeometry.endpoints(center: center, limbusRadius: 117, meridianDeg: 90, widthMM: 2.2))
        XCTAssertEqual(hypot(ends.end.x - ends.start.x, ends.end.y - ends.start.y), 44, accuracy: 1e-6)
        for point in [ends.start, ends.end] {
            XCTAssertEqual(hypot(point.x - center.x, point.y - center.y), 117, accuracy: 1e-6,
                           "as pontas ficam sobre o limbo")
        }
        // Meridiano de 90° é em cima na tela: a incisão fica acima do centro,
        // dividida ao meio pelo meridiano.
        XCTAssertEqual((ends.start.x + ends.end.x) / 2, center.x, accuracy: 1e-6)
        XCTAssertLessThan(ends.start.y, center.y)
        XCTAssertLessThan(ends.end.y, center.y)
    }

    func testIncisionGeometryRefusesImpossibleWidths() {
        XCTAssertNil(IncisionGeometry.halfAngleDeg(widthMM: 0))
        XCTAssertNil(IncisionGeometry.halfAngleDeg(widthMM: -2.2))
        XCTAssertNil(IncisionGeometry.halfAngleDeg(widthMM: 12),
                     "incisão maior que o diâmetro do limbo não existe")
        XCTAssertNil(IncisionGeometry.endpoints(center: .zero, limbusRadius: 0, meridianDeg: 90, widthMM: 2.2))
    }

    func testIncisionLabelUsesTheDecimalComma() {
        XCTAssertEqual(IncisionGeometry.label(widthMM: 2.2), "2,2 mm")
        XCTAssertEqual(IncisionGeometry.label(widthMM: 2.4), "2,4 mm")
    }

    // MARK: o que o rastreio está fazendo

    func testTrackingStatusIsOffWhenSwitchedOffEvenWithTheEyeLocked() {
        let status = LimbusTrackingStatus(enabled: false, state: locked(on: estimate()))
        XCTAssertEqual(status, .off)
        XCTAssertFalse(status.ownsPlacement, "desligado, o overlay é da mão do cirurgião")
    }

    func testTrackingStatusIsSearchingUntilTheEyeLocks() {
        XCTAssertEqual(LimbusTrackingStatus(enabled: true, state: LimbusTrackState()), .searching)

        let afterOneDetection = LimbusTrackState().updated(with: estimate())
        let status = LimbusTrackingStatus(enabled: true, state: afterOneDetection)
        XCTAssertEqual(status, .searching)
        XCTAssertFalse(status.ownsPlacement, "sem trava, o overlay fica onde estava")
    }

    /// Olho parado: duas leituras iguais. Olho em movimento: a leitura
    /// seguinte veio deslocada 15 % do raio, acima dos 4 % que contam como
    /// parado.
    func testTrackingStatusTellsASteadyEyeFromAMovingOne() {
        let still = locked(on: estimate(x: 0.5, radius: 0.2))
        XCTAssertEqual(LimbusTrackingStatus(enabled: true, state: still), .steady)

        let moved = still.updated(with: estimate(x: 0.53, radius: 0.2))
        let status = LimbusTrackingStatus(enabled: true, state: moved)
        XCTAssertEqual(status, .moving)
        XCTAssertTrue(status.ownsPlacement, "em movimento o overlay continua seguindo o olho")
    }

    /// Durante a piscada o overlay continua com o rastreio; perdido o olho,
    /// a posição volta para a mão.
    func testTrackingOwnsPlacementThroughABlinkAndReleasesItWhenTheEyeIsLost() {
        let blinking = locked(on: estimate()).updated(with: nil).updated(with: nil)
        XCTAssertTrue(LimbusTrackingStatus(enabled: true, state: blinking).ownsPlacement)

        let lost = blinking.updated(with: nil)
        let status = LimbusTrackingStatus(enabled: true, state: lost)
        XCTAssertEqual(status, .searching)
        XCTAssertFalse(status.ownsPlacement)
    }

    func testIncisionScaleNoteNamesTheAssumedLimbusDiameter() {
        XCTAssertTrue(IncisionGeometry.scaleNote.contains("11,7 mm"),
                      "quem escolhe a largura precisa ver em que medida a escala se apoia")
    }

    /// O meridiano e a largura aparecem escritos fora do olho (na cirurgia e
    /// no relatório), para a marca amarela não disputar espaço com o rótulo
    /// do eixo alvo quando os dois caem no mesmo meridiano.
    func testIncisionSummaryNamesTheMeridianAndTheWidthWhenItIsKnown() {
        XCTAssertEqual(IncisionGeometry.summary(axisDeg: 120, widthMM: 2.4), "Incisão: 120° · 2,4 mm")
        XCTAssertEqual(IncisionGeometry.summary(axisDeg: 120, widthMM: nil), "Incisão: 120°")
    }

    /// Trava retida (outro tamanho): o botão avisa e o overlay não é levado.
    func testTrackingStatusSaysWhenALockIsHeld() {
        let status = LimbusTrackingStatus(enabled: true, state: locked(on: estimate()), isHeld: true)
        XCTAssertEqual(status, .held)
        XCTAssertFalse(status.ownsPlacement, "retido, o overlay fica onde estava e aceita a mão")
        XCTAssertEqual(LimbusTrackingStatus(enabled: false, state: locked(on: estimate()), isHeld: true), .off)
    }

    // MARK: zoom digital

    /// O zoom digital amplia a imagem a partir do centro da tela: um círculo
    /// fora do centro se afasta dele na mesma proporção em que cresce.
    func testOverlayGrowsFromTheScreenCenterWhenTheDigitalZoomChanges() {
        let before = LimbusOnScreen(center: CGPoint(x: 500, y: 280), radius: 100)
        let after = before.rescaled(byZoomRatio: 2, around: CGPoint(x: 400, y: 300))
        XCTAssertEqual(after.center.x, 600, accuracy: 1e-6)
        XCTAssertEqual(after.center.y, 260, accuracy: 1e-6)
        XCTAssertEqual(after.radius, 200, accuracy: 1e-6)

        let back = after.rescaled(byZoomRatio: 0.5, around: CGPoint(x: 400, y: 300))
        XCTAssertEqual(back.center.x, before.center.x, accuracy: 1e-6)
        XCTAssertEqual(back.radius, before.radius, accuracy: 1e-6)
    }

    func testOverlayIgnoresAnImpossibleZoomRatio() {
        let circle = LimbusOnScreen(center: CGPoint(x: 500, y: 280), radius: 100)
        XCTAssertEqual(circle.rescaled(byZoomRatio: 0, around: .zero), circle)
        XCTAssertEqual(circle.rescaled(byZoomRatio: -2, around: .zero), circle)
    }

    /// O rastreio também acompanha o zoom: a estimativa cresce a partir do
    /// centro do quadro, e a trava continua.
    func testTrackerEstimateFollowsTheDigitalZoom() throws {
        let state = locked(on: estimate(x: 0.6, y: 0.4, radius: 0.2)).rescaled(byZoomRatio: 2)
        let zoomed = try XCTUnwrap(state.estimate)
        XCTAssertEqual(zoomed.centerX, 0.7, accuracy: 1e-9)
        XCTAssertEqual(zoomed.centerY, 0.3, accuracy: 1e-9)
        XCTAssertEqual(zoomed.radiusFraction, 0.4, accuracy: 1e-9)
        XCTAssertTrue(state.isLocked, "mudar o zoom não solta a trava")

        XCTAssertEqual(LimbusTrackState().rescaled(byZoomRatio: 2), LimbusTrackState())
        let untouched = locked(on: estimate())
        XCTAssertEqual(untouched.rescaled(byZoomRatio: 0), untouched)
    }

    /// O caso visto no simulador: limbo de 0,2 travado, zoom de 3×. O limbo
    /// passa a 0,6 e sai do quadro; a leitura seguinte acha um círculo de 0,2,
    /// que é a pupila ampliada, do tamanho que o limbo tinha. Sem saber do
    /// zoom o rastreio tomaria os dois pelo mesmo alvo.
    func testAfterZoomingInACircleOfTheOldLimbusSizeIsAnotherTarget() {
        let onLimbus = locked(on: estimate(radius: 0.2))
        XCTAssertTrue(onLimbus.updated(with: estimate(radius: 0.2)).isLocked,
                      "sem zoom, o mesmo tamanho é o mesmo alvo")

        let afterZoom = onLimbus.rescaled(byZoomRatio: 3)
        XCTAssertFalse(afterZoom.updated(with: estimate(radius: 0.2)).isLocked,
                       "com zoom de 3×, a trava recomeça: é outro círculo")
    }
}
