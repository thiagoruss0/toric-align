import XCTest
@testable import ToricAlign

/// Cirurgia: quando o rastreio pode levar o overlay.
///
/// O caso que estes testes guardam foi visto no simulador: com zoom alto o
/// limbo sai do quadro, o melhor círculo que sobra é a PUPILA, e o overlay
/// inteiro (anel, eixo, incisão) encolhia para ela com o botão em verde.
/// Uma segunda leitura do código achou os caminhos por onde isso ainda
/// passava: o tamanho só era conferido em trava nova. Agora é a cada leitura,
/// contra um tamanho de referência que só o cirurgião e o zoom do app mudam.
final class TrackedPlacementGateTests: XCTestCase {

    private let viewSize = CGSize(width: 800, height: 600)
    /// Limbo de 0,2 da largura: 160 pt de raio nesta tela.
    private let limbusRadius = 0.2
    private let limbusRadiusOnScreen: CGFloat = 160

    private func estimate(radius: Double, x: Double = 0.5) -> LimbusDetector.Estimate {
        LimbusDetector.Estimate(centerX: x, centerY: 0.5, radiusFraction: radius,
                                aspect: 4.0 / 3.0, contrast: 0.4, coverage: 1)
    }

    private func locked(radius: Double, x: Double = 0.5) -> LimbusTrackState {
        LimbusTrackState().updated(with: estimate(radius: radius, x: x))
            .updated(with: estimate(radius: radius, x: x))
    }

    /// Trava que os vasos da foto de referência confirmaram.
    private func confirmed(radius: Double) -> LimbusTrackState {
        var reading = estimate(radius: radius)
        reading.vesselMatch = .init(correlation: 0.9, rotationDeg: 3)
        return LimbusTrackState().updated(with: reading).updated(with: reading)
    }

    private func lost(_ state: LimbusTrackState) -> LimbusTrackState {
        state.updated(with: nil).updated(with: nil).updated(with: nil)
    }

    /// A porta vê o estado do rastreio, como na tela: só o estado atual. O
    /// que veio antes é ela quem lembra.
    private func step(_ gate: TrackedPlacementGate,
                      to state: LimbusTrackState) -> TrackedPlacementGate {
        gate.updated(to: state,
                     tracked: state.limbusOnScreen(viewSize: viewSize, flip180: false))
    }

    /// Porta que já segue o limbo: o cirurgião pôs o anel em 160 pt.
    private func gateFollowingTheLimbus() -> (gate: TrackedPlacementGate, state: LimbusTrackState) {
        let onLimbus = locked(radius: limbusRadius)
        let sizedByHand = TrackedPlacementGate().afterManualResize(to: limbusRadiusOnScreen)
        let gate = step(sizedByHand, to: onLimbus)
        return (gate, onLimbus)
    }

    /// A mesma porta depois de o olho sumir (três leituras sem nada).
    private func gateAfterLosingTheLimbus() -> TrackedPlacementGate {
        let (following, onLimbus) = gateFollowingTheLimbus()
        return step(following, to: lost(onLimbus))
    }

    func testNothingIsFollowedBeforeTheEyeLocks() {
        let afterOneDetection = LimbusTrackState().updated(with: estimate(radius: limbusRadius))
        let gate = step(TrackedPlacementGate(), to: afterOneDetection)
        XCTAssertFalse(gate.followsLock)
        XCTAssertFalse(gate.isHolding)
    }

    /// Ao abrir a tela o anel tem um tamanho qualquer, e o app não tem com que
    /// comparar a primeira trava: com a pupila dilatada, ela pode ser a pupila.
    /// Fica retida até o cirurgião dizer que é o limbo.
    func testTheFirstLockWaitsForTheSurgeonWhateverItsSize() throws {
        for share in [0.4, 1.0, 2.0] {
            let state = locked(radius: limbusRadius * share)
            let gate = step(TrackedPlacementGate(), to: state)
            XCTAssertFalse(gate.followsLock, "tamanho \(share)")
            XCTAssertTrue(gate.isHolding, "tamanho \(share)")

            let circle = try XCTUnwrap(state.limbusOnScreen(viewSize: viewSize, flip180: false))
            let accepted = gate.acceptingHeldLock(ofRadius: circle.radius)
            XCTAssertTrue(step(accepted, to: state).followsLock, "aceito, segue (\(share))")
        }
    }

    /// Trava confirmada pelos vasos da foto é o limbo, tenha o tamanho que
    /// tiver: leva o anel na hora, mesmo sem tamanho de referência ou depois de
    /// um degrau de aumento do microscópio.
    func testALockConfirmedByTheVesselsIsFollowedWhateverItsSize() {
        for start in [TrackedPlacementGate(), gateAfterLosingTheLimbus()] {
            for share in [0.6, 1.0, 1.6] {
                let gate = step(start, to: confirmed(radius: limbusRadius * share))
                XCTAssertTrue(gate.followsLock, "tamanho \(share)")
                XCTAssertFalse(gate.isHolding, "tamanho \(share)")
            }
        }
    }

    /// O tamanho confirmado pelos vasos passa a ser a referência: sem a
    /// confirmação, a pupila que aparecer depois é estranha.
    func testTheConfirmedSizeBecomesTheReference() {
        let onLimbus = confirmed(radius: limbusRadius)
        let following = step(TrackedPlacementGate(), to: onLimbus)
        XCTAssertEqual(following.knownRadius ?? 0, limbusRadiusOnScreen, accuracy: 1e-6)
        let afterLoss = step(following, to: lost(onLimbus))
        XCTAssertTrue(step(afterLoss, to: locked(radius: limbusRadius * 0.7)).isHolding)
        XCTAssertTrue(step(afterLoss, to: locked(radius: limbusRadius)).followsLock)
    }

    /// Olho perdido (piscada longa) e achado de novo com quase o mesmo
    /// tamanho: é o mesmo olho, o overlay volta a seguir sozinho.
    func testALockOfSimilarSizeAfterALossIsFollowed() {
        let afterLoss = gateAfterLosingTheLimbus()
        XCTAssertFalse(afterLoss.followsLock)

        let gate = step(afterLoss, to: locked(radius: limbusRadius * 1.1))
        XCTAssertTrue(gate.followsLock)
    }

    /// Pupila dilatada: 0,65 do limbo. Travar nela não pode mover o overlay.
    func testANewLockOfPupilSizeIsHeldForTheSurgeon() {
        let afterLoss = gateAfterLosingTheLimbus()
        let gate = step(afterLoss, to: locked(radius: limbusRadius * 0.65))
        XCTAssertFalse(gate.followsLock)
        XCTAssertTrue(gate.isHolding)
    }

    /// Um degrau de aumento do microscópio (1,6×) também é uma mudança que o
    /// app não tem como distinguir sozinho: fica retido, o cirurgião aceita.
    func testANewLockMuchLargerThanTheReferenceIsHeldToo() {
        let afterLoss = gateAfterLosingTheLimbus()
        let gate = step(afterLoss, to: locked(radius: limbusRadius * 1.6))
        XCTAssertTrue(gate.isHolding)
    }

    /// A pupila retida cresce aos poucos até ficar do tamanho da referência.
    /// Continua sendo a pupila: a decisão não muda enquanto o rastreio segue
    /// o mesmo alvo.
    func testAHeldLockStaysHeldWhileTheSameTargetGrows() {
        var gate = gateAfterLosingTheLimbus()

        var state = locked(radius: limbusRadius * 0.65)
        gate = step(gate, to: state)
        for share in [0.75, 0.85, 0.95, 1.0] {
            let next = state.updated(with: estimate(radius: limbusRadius * share))
            XCTAssertTrue(next.isLocked, "a pupila crescendo continua o mesmo alvo (\(share))")
            gate = step(gate, to: next)
            state = next
            XCTAssertTrue(gate.isHolding, "tamanho \(share) do limbo")
            XCTAssertFalse(gate.followsLock, "tamanho \(share) do limbo")
        }

        // Uma piscada no meio também não reabre a decisão.
        let blink = state.updated(with: nil)
        XCTAssertTrue(step(gate, to: blink).isHolding)
        XCTAssertFalse(step(gate, to: lost(state)).isHolding, "olho perdido: nada retido")
    }

    /// "Usar círculo": o círculo aceito passa a ser a referência. O overlay o
    /// segue, e o tamanho antigo é que passa a ser estranho.
    func testTheSurgeonCanAcceptAHeldLock() throws {
        let afterLoss = gateAfterLosingTheLimbus()
        let magnified = locked(radius: limbusRadius * 1.6)
        let held = step(afterLoss, to: magnified)
        let heldCircle = try XCTUnwrap(magnified.limbusOnScreen(viewSize: viewSize, flip180: false))

        let accepted = held.acceptingHeldLock(ofRadius: heldCircle.radius)
        XCTAssertTrue(accepted.followsLock)
        XCTAssertFalse(accepted.isHolding)

        // Continua seguindo nas leituras seguintes do mesmo alvo.
        let next = magnified.updated(with: estimate(radius: limbusRadius * 1.6))
        XCTAssertTrue(step(accepted, to: next).followsLock)

        // Perdido e achado no tamanho de antes do aceite: agora é retido.
        let goneAgain = lost(next)
        let afterSecondLoss = step(accepted, to: goneAgain)
        XCTAssertTrue(step(afterSecondLoss, to: locked(radius: limbusRadius)).isHolding)
    }

    func testAcceptingWithNothingHeldChangesNothing() {
        let (following, _) = gateFollowingTheLimbus()
        XCTAssertEqual(following.acceptingHeldLock(ofRadius: 300), following)
        XCTAssertEqual(TrackedPlacementGate().acceptingHeldLock(ofRadius: 300), TrackedPlacementGate())
    }

    /// O cirurgião ajustou o tamanho do overlay com a pinça antes de o
    /// rastreio achar o olho: o tamanho dele é a verdade, e uma trava de
    /// tamanho diferente não passa por cima.
    func testASizeSetByHandIsWhatALockIsComparedAgainst() {
        let byHand = TrackedPlacementGate().afterManualResize(to: limbusRadiusOnScreen)
        XCTAssertTrue(step(byHand, to: locked(radius: limbusRadius * 0.65)).isHolding)
        XCTAssertTrue(step(byHand, to: locked(radius: limbusRadius)).followsLock)
    }

    /// Do limbo direto para outro alvo, sem passar por "olho perdido": o
    /// rastreio recomeça a contagem, e isso também é uma trava nova.
    func testAJumpStraightToAnotherTargetIsANewLock() {
        let (following, onLimbus) = gateFollowingTheLimbus()
        let firstSight = onLimbus.updated(with: estimate(radius: limbusRadius * 0.5))
        XCTAssertFalse(firstSight.isLocked)
        let between = step(following, to: firstSight)
        XCTAssertFalse(between.followsLock)

        let onPupil = firstSight.updated(with: estimate(radius: limbusRadius * 0.5))
        XCTAssertTrue(onPupil.isLocked)
        XCTAssertTrue(step(between, to: onPupil).isHolding)
    }

    /// A trava que o overlay já segue muda de tamanho aos poucos (aumento
    /// contínuo do microscópio, ou o rastreio escorregando para outro
    /// círculo). O rastreio vê sempre "o mesmo alvo"; a porta confere o
    /// tamanho assim mesmo, a cada leitura.
    func testAFollowedLockThatDriftsOutOfSizeIsHeld() {
        let (following, onLimbus) = gateFollowingTheLimbus()
        var gate = following
        var state = onLimbus
        for share in [1.1, 1.2, 1.3, 1.4, 1.5] {
            let next = state.updated(with: estimate(radius: limbusRadius * share))
            XCTAssertTrue(next.isLocked, "crescendo aos poucos continua o mesmo alvo (\(share))")
            gate = step(gate, to: next)
            state = next
        }
        XCTAssertTrue(gate.isHolding, "30 % maior que o tamanho aceito: espera o cirurgião")
        XCTAssertFalse(gate.followsLock)
    }

    /// A tela pode receber duas leituras do rastreio numa só: saiu do limbo,
    /// travou noutro círculo, e a contagem de acertos ficou igual. Sem a
    /// leitura do meio não dá para saber que a trava é nova, e o tamanho tem
    /// de ser conferido do mesmo jeito.
    func testALockSwappedBetweenTwoReadingsIsStillSizeChecked() {
        let (following, onLimbus) = gateFollowingTheLimbus()
        let onPupil = locked(radius: limbusRadius * 0.65)
        XCTAssertEqual(onPupil.hits, onLimbus.hits)
        let gate = step(following, to: onPupil)
        XCTAssertTrue(gate.isHolding)
        XCTAssertFalse(gate.followsLock)
    }

    /// A tela mostra o mesmo estado à porta mais de uma vez (o aviso da
    /// leitura, depois o do giro de 180° ou do zoom). Ver de novo não muda a
    /// decisão: quem segue continua seguindo, e quem está retido não é solto.
    func testSeeingTheSameStateAgainChangesNothing() {
        let (following, onLimbus) = gateFollowingTheLimbus()
        XCTAssertEqual(step(following, to: onLimbus), following)

        let onPupil = locked(radius: limbusRadius * 0.65)
        let held = step(gateAfterLosingTheLimbus(), to: onPupil)
        XCTAssertTrue(held.isHolding)
        XCTAssertEqual(step(held, to: onPupil), held)

        let nothing = gateAfterLosingTheLimbus()
        XCTAssertEqual(step(nothing, to: LimbusTrackState()), nothing)
    }

    /// Uma retenção só se solta com trava nova, e quem sabe se a trava é
    /// nova é a porta, pelo que ela mesma viu. O zoom do app no meio não
    /// apaga essa lembrança: a pupila retida continua retida depois dele,
    /// mesmo com o tamanho já dentro da faixa.
    func testAHeldLockSurvivesAZoomStepWithoutBeingReopened() {
        var gate = step(gateAfterLosingTheLimbus(), to: locked(radius: limbusRadius * 0.7))
        XCTAssertTrue(gate.isHolding)

        // Zoom de 0,8×: a referência cai para 128 pt, e a pupila (112 pt
        // antes) passa a medir 89,6 pt. A razão não muda: 0,7.
        gate = gate.rescaled(byZoomRatio: 0.8)
        let sameTargetAfterZoom = locked(radius: limbusRadius * 0.7)
            .rescaled(byZoomRatio: 0.8)
            .updated(with: estimate(radius: limbusRadius * 0.7 * 0.8))
        gate = step(gate, to: sameTargetAfterZoom)
        XCTAssertTrue(gate.isHolding)

        // O mesmo alvo cresce até o tamanho da referência: continua retido.
        var grown = sameTargetAfterZoom
        for share in [0.85, 0.94, 1.0] {
            grown = grown.updated(with: estimate(radius: limbusRadius * 0.8 * share))
            XCTAssertTrue(grown.isLocked, "crescendo aos poucos continua o mesmo alvo (\(share))")
            gate = step(gate, to: grown)
            XCTAssertTrue(gate.isHolding, "tamanho \(share) do limbo")
        }
    }

    /// O zoom do app leva a referência junto, sem limite: ida a 6× e volta,
    /// a pupila continua retida e o limbo continua aceito. (Com a referência
    /// cortada num teto, a volta do zoom invertia a regra.)
    func testTheReferenceSizeFollowsTheDigitalZoomBothWays() {
        let afterLoss = gateAfterLosingTheLimbus()
        let zoomedIn = afterLoss.rescaled(byZoomRatio: 6)
        XCTAssertTrue(step(zoomedIn, to: locked(radius: limbusRadius)).isHolding,
                      "com 6× de zoom, um círculo do tamanho antigo do limbo é outra coisa")

        let backAgain = zoomedIn.rescaled(byZoomRatio: 1.0 / 6)
        XCTAssertTrue(step(backAgain, to: locked(radius: limbusRadius * 0.7)).isHolding,
                      "pupila")
        XCTAssertTrue(step(backAgain, to: locked(radius: limbusRadius)).followsLock,
                      "limbo")
    }

    func testAnImpossibleZoomRatioOrHandSizeChangesNothing() {
        let (following, _) = gateFollowingTheLimbus()
        XCTAssertEqual(following.rescaled(byZoomRatio: 0), following)
        XCTAssertEqual(following.rescaled(byZoomRatio: -2), following)
        XCTAssertEqual(following.afterManualResize(to: 0), following)
        XCTAssertEqual(TrackedPlacementGate().rescaled(byZoomRatio: 3), TrackedPlacementGate(),
                       "sem referência ainda, o zoom não inventa uma")
    }

    func testSizeRatioLeavesADilatedPupilOutAndABlinkJitterIn() {
        XCTAssertFalse(TrackedPlacementGate.acceptedSizeRatio.contains(0.77),
                       "pupila muito dilatada (9 mm num limbo de 11,7 mm)")
        XCTAssertTrue(TrackedPlacementGate.acceptedSizeRatio.contains(0.9))
        XCTAssertTrue(TrackedPlacementGate.acceptedSizeRatio.contains(1.15))
    }
}
