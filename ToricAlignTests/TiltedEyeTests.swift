import SwiftUI
import XCTest
@testable import ToricAlign

/// Cirurgia com o iPhone (ou o olho) inclinado.
///
/// Visto no iPhone 12 Pro em 23/12/2026: em 19 s de olho virtual, 103 de 161 leituras
/// não provaram o giro, e o eixo ficou até 2° atrás do olho. De lado, o limbo é uma
/// elipse, e o app procurava os vasos em volta de um círculo. Mesmo com o giro certo,
/// um overlay redondo sobre um limbo oval põe o eixo fora do lugar: até 1,0° com 15°
/// de inclinação e 1,8° com 20°.
final class TiltedEyeTests: XCTestCase {

    /// Dilatado, como na cirurgia, e girado 7° em relação à foto.
    private let dilated = DrawnEye().with {
        $0.pupilShare = 0.7; $0.irisTone = 0.4; $0.limbusSoftness = 0.2; $0.torsionDeg = 7
    }
    private let axes = Array(stride(from: 0.0, to: 180, by: 15))

    private func locator() throws -> LimbusVesselLocator {
        let photo = DrawnEye()
        return try XCTUnwrap(LimbusVesselLocator(reference: try photo.image(), circle: photo.limbusCircle))
    }

    private func match(_ view: TiltedEye, _ locator: LimbusVesselLocator) throws -> VesselMatch {
        let frame = try XCTUnwrap(TrackingFrame(cgImage: try view.image(), readsVessels: true))
        let ring = RingInFrame(centerX: (view.eye.centerX + 6) / Double(view.eye.width),
                               centerY: (view.eye.centerY - 6) / Double(view.eye.height),
                               radiusFraction: view.eye.limbusRadius * 1.08 / Double(view.eye.width),
                               rotationDeg: 0)
        return try XCTUnwrap(locator.find(in: frame, around: ring).estimate?.vesselMatch, "limbo não achado")
    }

    /// Quanto o pior eixo desenhado fica longe de onde ele está no olho.
    private func worstAxisError(_ match: VesselMatch, _ view: TiltedEye, stretched: Bool = true) -> Double {
        axes.map { axis in
            let turn = match.rotationDeg + (stretched ? match.stretch.turnDeg(atDeg: axis) : 0)
            return abs(AxisMath.normalizedRotationDeg(axis + turn - view.seenAngle(axis + view.eye.torsionDeg)))
        }.max() ?? .infinity
    }

    // MARK: medida

    /// Inclinado para qualquer lado, o giro continua provado e certo. Perto de 20° nem
    /// sempre: o limbo já é tão oval que a busca, que é por um círculo, às vezes não o
    /// acha.
    func testATiltedEyeStillProvesItsRotation() throws {
        let locator = try locator()
        for tilt in [5.0, 10, 15] {
            for toward in [0.0, 60, 135, 250] {
                let view = TiltedEye(eye: dilated, tiltDeg: tilt, towardDeg: toward, noise: 4)
                let match = try match(view, locator)
                XCTAssertTrue(match.isRotationReliable, "\(tilt)° para \(toward)°")
                XCTAssertEqual(match.rotationDeg, 7, accuracy: 0.3, "\(tilt)° para \(toward)°")
            }
        }
    }

    /// Cada eixo desenhado cai em cima do eixo do olho, e não só o giro médio.
    func testEveryDrawnAxisFallsOnTheAxisOfTheTiltedEye() throws {
        let locator = try locator()
        for toward in [0.0, 60, 135, 250] {
            let view = TiltedEye(eye: dilated, tiltDeg: 15, towardDeg: toward, noise: 4)
            let match = try match(view, locator)
            XCTAssertLessThan(worstAxisError(match, view), 0.4, "para \(toward)°")
            XCTAssertGreaterThan(worstAxisError(match, view, stretched: false), 0.9,
                                 "o caso só vale se um overlay redondo errar")
        }
    }

    /// Atrás do microscópio não há lado mais perto, e a elipse é a mesma.
    func testTheMicroscopeViewIsMeasuredToo() throws {
        let view = TiltedEye(eye: dilated, tiltDeg: 15, towardDeg: 40, perspective: 0.01, noise: 4)
        let match = try match(view, try locator())
        XCTAssertTrue(match.isRotationReliable)
        XCTAssertLessThan(worstAxisError(match, view), 0.4)
    }

    /// No olho os vasos estão numa esfera: a medida perde precisão, mas o eixo fica
    /// bem mais perto que com o overlay redondo.
    func testACurvedEyeIsMeasuredWithSmallError() throws {
        let locator = try locator()
        for toward in [20.0, 110, 200, 290] {
            let view = TiltedEye(eye: dilated, tiltDeg: 12, towardDeg: toward, perspective: 0.01,
                                 isCurved: true, noise: 4)
            let match = try match(view, locator)
            XCTAssertTrue(match.isRotationReliable, "para \(toward)°")
            XCTAssertLessThan(worstAxisError(match, view), 0.5, "para \(toward)°")
        }
    }

    /// De frente, o overlay continua redondo.
    func testAnEyeSeenFromTheFrontIsNotStretched() throws {
        let locator = try locator()
        for seed in UInt64(1)...4 {
            let view = TiltedEye(eye: dilated.with { $0.noiseSeed = seed }, noise: 6)
            let match = try match(view, locator)
            XCTAssertEqual(match.rotationDeg, 7, accuracy: 0.2)
            XCTAssertLessThan(axes.map { abs(match.stretch.turnDeg(atDeg: $0)) }.max() ?? 1, 0.2)
        }
    }

    // MARK: a elipse

    /// Inclinado 20° para a direita, o limbo encolhe na horizontal: o eixo de 45° fica
    /// mais em pé, o de 135° também, e os de 0° e 90° não se mexem.
    func testTheStretchTurnsEachAxisItsOwnWay() {
        let shrink = cos(20 * Double.pi / 180)
        let stretch = LimbusStretch(horizontal: (shrink - 1) / (shrink + 1), diagonal: 0)
        let expected = atan(1 / shrink) * 180 / .pi - 45
        XCTAssertEqual(stretch.turnDeg(atDeg: 45), expected, accuracy: 1e-9)
        XCTAssertEqual(stretch.turnDeg(atDeg: 135), -expected, accuracy: 1e-9)
        XCTAssertEqual(stretch.turnDeg(atDeg: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(stretch.turnDeg(atDeg: 90), 0, accuracy: 1e-9)
        XCTAssertEqual(stretch.tiltDeg, 20, accuracy: 1e-9)
        XCTAssertEqual(LimbusStretch.none.tiltDeg, 0)
    }

    /// O que a tela desenha gira cada eixo tanto quanto a conta diz. Na tela o y é
    /// para baixo, e trocar esse sinal inclinaria o eixo para o lado errado.
    func testTheScreenEffectTurnsTheAxesAsTheStretchSays() {
        let stretch = LimbusStretch(horizontal: -0.02, diagonal: 0.013)
        let size = CGSize(width: 300, height: 200)
        let anchor = UnitPoint(x: 0.4, y: 0.7)
        let center = CGPoint(x: 120, y: 140)
        let effect = LimbusStretchEffect(stretch: stretch, anchor: anchor).effectValue(size: size)
        XCTAssertEqual(apply(effect, to: center).x, center.x, accuracy: 1e-6)
        XCTAssertEqual(apply(effect, to: center).y, center.y, accuracy: 1e-6)
        for axis in axes {
            let radians = axis * .pi / 180
            let point = apply(effect, to: CGPoint(x: center.x + 80 * cos(radians), y: center.y - 80 * sin(radians)))
            let drawn = atan2(center.y - point.y, point.x - center.x) * 180 / .pi
            XCTAssertEqual(AxisMath.normalizedRotationDeg(drawn - axis), stretch.turnDeg(atDeg: axis),
                           accuracy: 1e-6, "eixo \(axis)")
        }
    }

    private func apply(_ effect: ProjectionTransform, to point: CGPoint) -> CGPoint {
        CGPoint(x: effect.m11 * point.x + effect.m21 * point.y + effect.m31,
                y: effect.m12 * point.x + effect.m22 * point.y + effect.m32)
    }

    /// O controle "Inclin." do simulador inclina mesmo o olho desenhado, e no sentido
    /// que diz: é com ele que se confere o overlay na tela.
    @MainActor
    func testTheSimulatorEyeIsTiltedAsItsControlSays() throws {
        let size = CGSize(width: 800, height: 500), tilt = 12.0
        let photo = try XCTUnwrap(SyntheticEyeView.renderImage(size: size)?.cgImage)
        let circle = VesselRegistration.LimbusCircle(center: CGPoint(x: 400, y: 250), radius: 160)
        let locator = try XCTUnwrap(LimbusVesselLocator(reference: photo, circle: circle))
        let live = try XCTUnwrap(SyntheticEyeView.renderImage(size: size, rotationDeg: 8, pupilShare: 0.7,
                                                              tiltDeg: tilt)?.cgImage)
        let frame = try XCTUnwrap(TrackingFrame(cgImage: live, readsVessels: true))
        let ring = RingInFrame(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2, rotationDeg: 0)
        let match = try XCTUnwrap(locator.find(in: frame, around: ring).estimate?.vesselMatch, "limbo não achado")
        XCTAssertTrue(match.isRotationReliable)
        for axis in axes {
            let toward = (axis + 8 - 45) * .pi / 180
            let seen = atan2(sin(toward), cos(toward) * cos(tilt * .pi / 180)) * 180 / .pi + 45
            let drawn = axis + match.rotationDeg + match.stretch.turnDeg(atDeg: axis)
            XCTAssertLessThan(abs(AxisMath.normalizedRotationDeg(drawn - seen)), 0.4, "eixo \(axis)")
        }
    }

    // MARK: de uma leitura para a outra

    private func eye(_ rotation: Double, stretch: LimbusStretch) -> VesselMatch {
        VesselMatch(correlation: 0.9, rotationDeg: rotation, isRotationReliable: true, stretch: stretch)
    }

    /// A elipse entra na mesma média do giro, e a imagem virada 180° não a muda.
    func testTheStretchIsAveragedLikeTheRotation() throws {
        let tilted = LimbusStretch(horizontal: -0.03, diagonal: 0.01)
        let track = EyeRotationTrack().updated(with: eye(10, stretch: .none)).updated(with: eye(10, stretch: tilted))
        let match = try XCTUnwrap(track.match)
        XCTAssertEqual(match.stretch.horizontal, -0.015, accuracy: 1e-9)
        XCTAssertEqual(match.stretch.diagonal, 0.005, accuracy: 1e-9)

        let seen = LimbusDetector.Estimate(centerX: 0.5, centerY: 0.5, radiusFraction: 0.2, aspect: 4 / 3,
                                           contrast: 0.4, coverage: 1, vesselMatch: eye(10, stretch: tilted))
        let state = LimbusTrackState().updated(with: seen).updated(with: seen)
        for flip in [false, true] {
            XCTAssertEqual(try XCTUnwrap(state.eyeRotationOnScreen(flip180: flip)).stretch, tilted)
        }
    }

    /// O overlay estica com o olho. Quando a medida some, ele não se mexe; quando a
    /// mão ou o Auto giram, volta a ser redondo, porque ninguém mais mede a inclinação.
    func testTheOverlayKeepsTheStretchUntilSomeoneElseTurnsIt() {
        let tilted = LimbusStretch(horizontal: -0.03, diagonal: 0.01)
        let followed = SurgeryRotation().afterTrackerReading(eye(20, stretch: tilted))
        XCTAssertEqual(followed.stretch, tilted)
        XCTAssertEqual(followed.nudged(byDeg: 1).stretch, tilted)
        XCTAssertEqual(followed.withoutTrim().stretch, tilted)
        XCTAssertEqual(followed.afterTrackerReading(nil).stretch, tilted)
        XCTAssertEqual(followed.turnedByHand(toDeg: 5).stretch, .none)
        let auto = SurgeryRotation.Proposal(rotationDeg: 8, correlation: 0.8, quality: .alta)
        XCTAssertEqual(followed.applying(auto).stretch, .none)
    }
}
