import Foundation
import CoreGraphics

/// Decide quando o rastreio pode levar o overlay da cirurgia.
///
/// O detector acha o melhor círculo do quadro. Quando o limbo sai do quadro
/// (zoom alto, olho virado), o melhor círculo que sobra pode ser a PUPILA, e
/// o overlay inteiro encolheria para ela, com a incisão desenhada no lugar
/// errado. O mesmo acontece com a pupila dilatada, que tem a borda mais nítida
/// que a do limbo. Por isso a porta só abre de dois jeitos:
/// - os VASOS em volta do círculo são os da foto de referência
///   (`LimbusVesselLocator`). É o limbo, e ele leva o overlay;
/// - sem essa confirmação, o círculo tem o TAMANHO DE REFERÊNCIA: o último raio em
///   que alguém de confiança pôs o overlay (um limbo confirmado, a pinça do
///   cirurgião, o "Usar círculo"). Antes disso a trava fica retida.
///
/// Na segunda forma o rastreio só leva o overlay enquanto o
/// círculo travado tem tamanho parecido com essa referência, e isso é
/// conferido a CADA leitura, não só quando a trava é nova: assim o overlay
/// não muda de tamanho mais do que a faixa permite sem um toque do cirurgião,
/// venha a mudança de uma trava nova, de um alvo que o rastreio trocou sem
/// avisar ou de um círculo que foi crescendo aos poucos. Só o zoom do próprio
/// app muda a referência sozinho, porque o app sabe quanto ampliou.
///
/// Uma trava retida fica retida enquanto o rastreio segue o mesmo alvo: uma
/// pupila retida não passa a ser aceita só porque cresceu.
///
/// A porta guarda ela mesma a última trava que viu. Quem a chama só entrega
/// o estado ATUAL do rastreio: a tela recebe as leituras por um aviso que
/// pode chegar atrasado ou fora de ordem em relação ao zoom e ao giro de
/// 180°, e um "estado anterior" vindo de fora poderia não ser o que a porta
/// conferiu por último.
///
/// Limite conhecido: sem foto, a regra olha só o tamanho, e um círculo errado
/// de tamanho parecido passa.
/// Valor imutável: cada leitura do rastreio produz uma porta nova.
struct TrackedPlacementGate: Equatable {
    /// Tamanho do círculo travado ÷ tamanho de referência que ainda conta
    /// como o mesmo olho. É a mesma faixa com que o rastreio decide se duas
    /// leituras são do mesmo alvo: uma pupila dilatada tem de 0,6 a 0,77 do
    /// limbo e fica de fora nas duas contas; a variação de uma leitura para
    /// outra do mesmo limbo fica dentro.
    static let acceptedSizeRatio = LimbusTrackState.sameTargetRadiusRatio

    private enum Decision: Equatable {
        /// Sem olho travado.
        case none
        /// A trava atual leva o overlay.
        case follow
        /// A trava atual tem outro tamanho, ou é a primeira: espera o cirurgião.
        case hold
    }

    private var decision = Decision.none
    /// Raio de referência, em pontos da tela. Nil até a primeira confirmação ou
    /// a primeira pinça: antes disso o tamanho do overlay é arbitrário.
    private var referenceRadius: CGFloat?
    /// Acertos seguidos da trava na última leitura que a porta viu. Nil se
    /// essa leitura não tinha trava.
    private var lastLockHits: Int?

    init() {}

    private init(decision: Decision, referenceRadius: CGFloat?, lastLockHits: Int?) {
        self.decision = decision
        self.referenceRadius = referenceRadius
        self.lastLockHits = lastLockHits
    }

    /// A trava atual leva o overlay.
    var followsLock: Bool { decision == .follow }
    /// O tamanho do limbo na tela, como alguém de confiança o deixou. Nil
    /// antes disso.
    var knownRadius: CGFloat? { referenceRadius }
    /// Há uma trava não confirmada à espera do cirurgião.
    var isHolding: Bool { decision == .hold }

    /// A porta depois de ver o estado atual do rastreio. `tracked` é o
    /// círculo travado em pontos da tela (nil sem trava). Ver o mesmo estado
    /// duas vezes dá a mesma porta.
    func updated(to state: LimbusTrackState, tracked: LimbusOnScreen?) -> TrackedPlacementGate {
        guard state.isLocked, let tracked, tracked.radius > 0 else {
            return TrackedPlacementGate(decision: .none, referenceRadius: referenceRadius,
                                        lastLockHits: nil)
        }
        // Os vasos em volta do círculo são os da foto: é o limbo, do tamanho
        // que for (um degrau de aumento do microscópio, por exemplo).
        guard state.estimate?.vesselMatch == nil else {
            return TrackedPlacementGate(decision: .follow, referenceRadius: tracked.radius,
                                        lastLockHits: state.hits)
        }
        // Ninguém disse ainda que tamanho o limbo tem na tela. Com a pupila
        // dilatada esta trava pode ser a pupila: quem diz é o cirurgião.
        guard let reference = referenceRadius else {
            return TrackedPlacementGate(decision: .hold, referenceRadius: nil,
                                        lastLockHits: state.hits)
        }
        // Trava nova: não havia trava, ou o rastreio recomeçou a contagem
        // noutro alvo. Só serve para soltar uma retenção; o tamanho é
        // conferido de qualquer jeito, então uma troca de alvo que a porta
        // não viu (duas leituras entregues numa só) não passa sem conferência.
        let isNewLock = lastLockHits.map { state.hits < $0 } ?? true
        let staysHeld = decision == .hold && !isNewLock
        let sizeMatches = Self.acceptedSizeRatio.contains(Double(tracked.radius / reference))
        return TrackedPlacementGate(decision: staysHeld || !sizeMatches ? .hold : .follow,
                                    referenceRadius: reference, lastLockHits: state.hits)
    }

    /// O cirurgião olhou o círculo retido e mandou usar: o tamanho dele
    /// passa a ser a referência.
    func acceptingHeldLock(ofRadius radius: CGFloat) -> TrackedPlacementGate {
        guard isHolding, radius > 0 else { return self }
        return TrackedPlacementGate(decision: .follow, referenceRadius: radius,
                                    lastLockHits: lastLockHits)
    }

    /// O cirurgião definiu o tamanho do overlay com a pinça.
    func afterManualResize(to radius: CGFloat) -> TrackedPlacementGate {
        guard radius > 0 else { return self }
        return TrackedPlacementGate(decision: decision, referenceRadius: radius,
                                    lastLockHits: lastLockHits)
    }

    /// O zoom digital do app mudou: o olho aparece maior ou menor na mesma
    /// proporção, e a referência vai junto, sem limite de tamanho.
    func rescaled(byZoomRatio ratio: CGFloat) -> TrackedPlacementGate {
        guard ratio > 0, let reference = referenceRadius else { return self }
        return TrackedPlacementGate(decision: decision, referenceRadius: reference * ratio,
                                    lastLockHits: lastLockHits)
    }
}
