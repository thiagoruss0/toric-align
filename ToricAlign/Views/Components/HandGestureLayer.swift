import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Camada transparente que lê os gestos da mão (arrastar, pinça, giro de
/// dois dedos) e os entrega como avisos (`HandGestureEvent`).
///
/// Fica numa camada só dela, embaixo dos controles: um toque num botão, no
/// seletor ou num controle deslizante nunca passa por aqui, e nada que
/// aconteça com um gesto consegue prender os controles.
///
/// Por que não os gestos do SwiftUI: arrasto, pinça e giro combinados num
/// gesto só, presos à tela inteira, ficavam ocupados depois de uma pinça em
/// que os dedos não giravam. Daí em diante o arrasto, o seletor da incisão e
/// os controles deslizantes não respondiam, até um toque num botão comum
/// (visto no simulador com iOS 26, também na versão 0.3.12). Aqui o iOS só
/// entrega os dedos, e a leitura deles (`HandTouches`) recomeça do zero toda
/// vez que os dedos saem da tela.
struct HandGestureLayer: UIViewRepresentable {
    /// Com o olho travado, o tamanho do anel é do rastreio e a pinça não age.
    var trackerOwnsSize: Bool
    var onEvent: (HandGestureEvent) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        let recognizer = HandGestureRecognizer()
        recognizer.onEvent = onEvent
        recognizer.trackerOwnsSize = trackerOwnsSize
        // Diagnóstico: anota onde os dedos estão a cada leitura (só na versão
        // de desenvolvimento; ver `GestureDiary`).
        recognizer.onReading = { points, contactRadii, fingersElsewhere in
            GestureDiary.shared.fingers(points: points, contactRadii: contactRadii,
                                        fingersElsewhere: fingersElsewhere)
        }
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        for case let recognizer as HandGestureRecognizer in uiView.gestureRecognizers ?? [] {
            recognizer.onEvent = onEvent
            recognizer.trackerOwnsSize = trackerOwnsSize
        }
    }
}

/// Conta os dedos que estão na camada e passa as posições deles para
/// `HandTouches`, que diz que gesto é. Não decide nada sozinho.
///
/// Começa no primeiro dedo e acaba quando o último sai. Enquanto houver um
/// dedo na camada o gesto é dele: nenhum outro reconhecedor do iOS (o de
/// voltar de tela, por exemplo) toma o toque no meio.
final class HandGestureRecognizer: UIGestureRecognizer {
    var onEvent: (HandGestureEvent) -> Void = { _ in }
    /// Recebe cada leitura dos dedos, antes dos avisos que ela gerar. Serve
    /// ao diagnóstico; não muda o gesto. Traz os pontos, o tamanho do
    /// contato de cada dedo no vidro e se há um dedo num controle.
    var onReading: ([CGPoint], [CGFloat], Bool) -> Void = { _, _, _ in }
    /// O tamanho do anel é do rastreio agora (ver `HandGestureLayer`).
    var trackerOwnsSize = false

    /// Dedos na camada, na ordem em que chegaram.
    private var fingers = LayerFingers<UITouch>()
    private var reading = HandTouches()

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers = fingers.adding(touches)
        state = state == .possible ? .began : .changed
        readFingers(with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .changed
        readFingers(with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers = fingers.removing(touches)
        readFingers(with: event)
        state = fingers.isEmpty ? .ended : .changed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        // O iOS tomou o toque (uma chamada, um gesto do sistema): acaba
        // tudo. O `reset` que vem em seguida encerra os gestos em curso.
        state = .cancelled
    }

    /// O iOS chama ao fim de cada sequência de toques, e também quando ele
    /// mesmo interrompe uma. Zerar aqui garante que nenhum dedo fica contado
    /// depois de sair, e que todo gesto em curso recebe o seu fim. Leva a hora
    /// de agora, no mesmo relógio dos eventos do iOS: sem ela, dedos parados
    /// há um segundo contariam como dedos ainda andando.
    override func reset() {
        super.reset()
        fingers = LayerFingers()
        read(fingerPoints: [], fingersElsewhere: false, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Os dedos da camada como estão agora. Um dedo que está na tela e não
    /// chegou a esta camada caiu em cima de um controle: o evento do iOS
    /// traz todos os toques da tela, e é por ali que a camada o vê.
    ///
    /// Limite: a camada só é chamada quando um dedo DELA muda. Se um dedo
    /// fica perfeitamente parado nela enquanto outro pousa num controle e
    /// sai, ela não fica sabendo.
    private func readFingers(with event: UIEvent) {
        let onScreen = event.allTouches?.filter(\.isOnScreen) ?? []
        read(fingerPoints: fingers.fingers.map { $0.location(in: view) },
             contactRadii: fingers.fingers.map(\.majorRadius),
             fingersElsewhere: fingers.hasFingerElsewhere(among: onScreen),
             at: event.timestamp)
    }

    /// Passa uma leitura dos dedos para `HandTouches` e entrega os avisos
    /// que ela gerou. Recebe pontos, e não toques, para os testes poderem
    /// entrar pelo mesmo caminho: um toque de verdade só o iOS fabrica.
    /// `contactRadii` só vai para o diagnóstico: a leitura do gesto não o usa.
    /// `time` é a hora da leitura (a do evento do iOS): a regra dos dois
    /// dedos precisa dela para saber quando os dedos pararam.
    func read(fingerPoints: [CGPoint], contactRadii: [CGFloat] = [], fingersElsewhere: Bool,
              at time: TimeInterval? = nil) {
        onReading(fingerPoints, contactRadii, fingersElsewhere)
        let step = reading.updated(to: fingerPoints, fingersElsewhere: fingersElsewhere,
                                   trackerOwnsSize: trackerOwnsSize, at: time)
        reading = step.touches
        step.events.forEach(onEvent)
    }
}

private extension UITouch {
    /// O dedo ainda está na tela (não saiu nem foi tomado pelo iOS).
    var isOnScreen: Bool { phase != .ended && phase != .cancelled }
}
