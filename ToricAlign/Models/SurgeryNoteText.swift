import Foundation

/// Os recados que a tela de cirurgia mostra na cápsula do topo.
enum SurgeryNoteText {
    static let trackedPlacementHint =
        "Rastreio ligado: a posição segue o olho. Desligue Rastrear para mover à mão."
    static let heldLockNote =
        "Confira o círculo tracejado laranja: se for o limbo, toque em Usar círculo. Se for a pupila, ajuste o anel à mão."
    static let unmatchedVesselsNote =
        "Os vasos ainda não batem com a foto. Ponha o anel no limbo e gire até a foto coincidir: ele passa a seguir sozinho."
    /// Dois dedos girando com o eixo do rastreio.
    static let trackedRotationHint =
        "Rastreio ligado: o giro segue o olho. Corrija nos botões -1 a +1, ou desligue Rastrear para girar à mão."
    /// O overlay deu um giro grande sozinho: o cirurgião tem de saber.
    static let turnedEyeNote =
        "O olho está girado em relação à foto, e o overlay girou junto. Confira pelos vasos."
    static let unprovenRotationNote =
        "O anel segue o limbo, mas os vasos à vista não bastam para medir o giro. Confira pela foto e gire com dois dedos."
    /// Resposta do Auto com o giro já rastreado.
    static func trackedRotation(deg: Double) -> String {
        String(format: "O giro já segue o olho: %+.1f°", deg)
    }
    static let oversizedOverlayNote =
        "Zoom alto: o limbo não cabe na tela e o anel aparece menor que ele. Diminua o zoom para conferir tamanho e incisão."
    static let turnedImageNote = "Imagem girada 180°: confira de novo a rotação."
    static let turnedImageWithIncisionNote =
        "Imagem girada 180°: confira de novo a rotação e o lado da incisão."
}
