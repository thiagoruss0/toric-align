import Foundation

/// Os recados que a tela de cirurgia mostra na cápsula do topo.
enum SurgeryNoteText {
    static let trackedPlacementHint =
        "Rastreio ligado: a posição segue o olho. Desligue Rastrear para mover à mão."
    static let heldLockNote =
        "Confira o círculo tracejado laranja: se for o limbo, toque em Usar círculo. Se for a pupila, ajuste o anel à mão."
    static let unmatchedVesselsNote =
        "Os vasos ainda não batem com a foto. Ponha o anel no limbo e gire até a foto coincidir: ele passa a seguir sozinho."
    static let oversizedOverlayNote =
        "Zoom alto: o limbo não cabe na tela e o anel aparece menor que ele. Diminua o zoom para conferir tamanho e incisão."
    static let turnedImageNote = "Imagem girada 180°: confira de novo a rotação."
    static let turnedImageWithIncisionNote =
        "Imagem girada 180°: confira de novo a rotação e o lado da incisão."
}
