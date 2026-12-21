import Foundation

/// A lista dos dedos que estão na camada de gestos, na ordem em que
/// chegaram, e a pergunta que a camada faz a cada evento do iOS: há na tela
/// algum dedo que não é dela?
///
/// O iOS só entrega a uma camada os toques que caíram nela. Um dedo em cima
/// de um botão ou de um letreiro da barra de controles nunca chega aqui; ele
/// só aparece na lista de todos os toques da tela, que vem junto em cada
/// evento. É por essa diferença que a camada o vê.
///
/// `Finger` é o que identifica um dedo: no app, o toque do iOS; nos testes,
/// um número. Valor imutável: cada passo devolve uma lista nova.
struct LayerFingers<Finger: Hashable>: Equatable {
    /// Dedos na camada, na ordem em que chegaram.
    private(set) var fingers: [Finger] = []

    init() {}

    private init(fingers: [Finger]) {
        self.fingers = fingers
    }

    var isEmpty: Bool { fingers.isEmpty }

    /// Chegaram dedos à camada. Um dedo que já estava na lista não entra
    /// duas vezes.
    func adding(_ arrived: some Sequence<Finger>) -> LayerFingers {
        LayerFingers(fingers: arrived.reduce(into: fingers) { list, finger in
            if !list.contains(finger) { list.append(finger) }
        })
    }

    /// Saíram dedos da camada. Os que ficam mantêm a ordem.
    func removing(_ left: Set<Finger>) -> LayerFingers {
        LayerFingers(fingers: fingers.filter { !left.contains($0) })
    }

    /// Entre os dedos que estão na tela agora, há algum que não é da camada?
    func hasFingerElsewhere(among fingersOnScreen: some Sequence<Finger>) -> Bool {
        fingersOnScreen.contains { !fingers.contains($0) }
    }
}
