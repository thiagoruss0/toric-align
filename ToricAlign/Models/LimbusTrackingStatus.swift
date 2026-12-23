import Foundation

/// O que o rastreio do limbo está fazendo agora, do ponto de vista de quem
/// opera: é o que a tela de cirurgia mostra no botão "Rastrear" e o que
/// decide se a posição do overlay é do rastreio ou da mão.
enum LimbusTrackingStatus: Equatable {
    /// Desligado: o overlay é posicionado à mão.
    case off
    /// Ligado, mas sem olho travado: o overlay fica onde estava.
    case searching
    /// Travado num círculo que ninguém confirmou, à espera do cirurgião (ver
    /// `TrackedPlacementGate`): o overlay fica onde estava.
    case held
    /// Olho travado e em movimento (ou piscando): o overlay vai junto.
    case moving
    /// Olho travado e parado.
    case steady

    init(enabled: Bool, state: LimbusTrackState, isHeld: Bool = false) {
        guard enabled else {
            self = .off
            return
        }
        guard state.isLocked else {
            self = .searching
            return
        }
        guard !isHeld else {
            self = .held
            return
        }
        self = state.isSteady ? .steady : .moving
    }

    /// Posição e tamanho do overlay são do rastreio, não dos gestos.
    var ownsPlacement: Bool {
        self == .moving || self == .steady
    }

    /// Texto do botão. `matchesVessels` diz se há foto de referência para
    /// comparar: aí o que se procura são os vasos dela, e com o limbo achado o
    /// giro do overlay também é do rastreio. `tracksRotation` diz se ele está
    /// mesmo medindo o giro; se não está, o eixo está com a mão.
    func label(matchesVessels: Bool, tracksRotation: Bool = true) -> String {
        switch self {
        case .off: "Rastrear"
        case .searching: matchesVessels ? "Procurando vasos" : "Procurando olho"
        case .held: "Confira o círculo"
        case .moving, .steady: matchesVessels && !tracksRotation ? "Confira o giro" : "Rastreando"
        }
    }
}
