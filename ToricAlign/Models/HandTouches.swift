import Foundation
import CoreGraphics

/// Um aviso de gesto da mão. Translação em pontos, giro em graus (horário
/// positivo na tela).
///
/// A translação conta de onde o dedo pousou. A pinça e o giro contam só o
/// que os dedos andaram além do que já tinham andado quando o gesto começou:
/// o primeiro aviso vale 1 e 0° (nada salta), e com os dedos de volta onde
/// pousaram o aviso volta a valer 1 e 0° (nada fica pelo caminho).
enum HandGestureEvent: Equatable {
    /// Arrasto de um dedo em curso.
    case drag(translation: CGSize)
    case dragEnded(translation: CGSize)
    /// Pinça em curso: maior que 1 abre, menor fecha.
    case pinch(magnification: CGFloat)
    /// A pinça era resto do giro: o que ela fez com o tamanho é desfeito.
    /// Os dedos continuam no vidro, e o fim dela ainda vem em `pinchEnded`.
    case pinchUndone
    /// Os dedos da pinça saíram. Vem uma vez por toque de dois dedos em que
    /// houve pinça, mesmo que ela tenha sido desfeita no meio.
    case pinchEnded
    /// Giro de dois dedos em curso.
    case twist(degrees: Double)
    /// O giro era resto da pinça: o que ele fez com o eixo é desfeito. Os
    /// dedos continuam no vidro, e o fim dele ainda vem em `twistEnded`.
    case twistUndone
    /// Os dedos do giro saíram. Vem uma vez por toque de dois dedos em que
    /// houve giro, mesmo que ele tenha sido desfeito no meio.
    case twistEnded
}

/// Lê os gestos da mão a partir de onde os dedos estão na tela.
///
/// A regra não depende de ordem nem de tempo: um dedo sozinho arrasta; dois
/// dedos fazem pinça e giro, e nunca arrastam. Depois de um gesto de dois
/// dedos, o dedo que sobra na tela não arrasta: o próximo arrasto só começa
/// com todos os dedos fora, para o anel não sair do lugar quando a mão se
/// afasta. Um dedo em cima de um controle conta como dedo na tela: a partir
/// dele, e até todos saírem, os dedos da camada não fazem gesto nenhum.
///
/// Com dois dedos, pinça e giro quase sempre vêm misturados: quem gira
/// aproxima um pouco os dedos, e quem abre a pinça gira um pouco a mão. Só
/// começa o movimento que é o maior dos dois, e o outro só entra se passar a
/// ser o maior. Assim girar o overlay não muda o tamanho do anel, e mudar o
/// tamanho não mexe no eixo. A comparação é entre o quanto os dedos andaram
/// ao longo da linha que os liga (pinça) e o quanto andaram em roda (giro):
/// afastar 1 % da distância e rodar 0,01 radiano (pouco mais de meio grau)
/// são o mesmo caminho de dedo.
///
/// O começo engana: os dedos pousam tremendo, e o tremor pode deixar entrar
/// o movimento errado antes de a mão mostrar o que veio fazer. Por isso o
/// movimento que entrou e foi ultrapassado pelo outro é desfeito na hora:
/// o anel volta ao tamanho, ou o eixo ao ângulo, de antes dele. Ele pode
/// recomeçar, do zero, se voltar a ser o maior. Um movimento que já foi
/// longe sozinho (o dobro do outro, e pelo menos 15 % ou 9°) é de propósito
/// e não é desfeito: dá para girar e depois abrir, sem tirar os dedos.
///
/// Cada gesto começa depois de um mínimo de movimento e acaba sempre que os
/// dedos dele saem: não existe gesto pendente.
///
/// O que os dedos andaram até o gesto começar fica de fora, como uma faixa
/// morta em volta de onde pousaram, igual para os dois lados: abrir 4 % e
/// voltar não deixa o anel 4 % menor, e girar e voltar não deixa o eixo
/// girado para o lado contrário.
///
/// Quem conta os dedos é `HandGestureLayer`; aqui fica a conta, que roda
/// igual nos testes. Valor imutável: cada leitura devolve uma leitura nova.
struct HandTouches: Equatable {
    /// O dedo tem de andar isto para o arrasto começar (pontos).
    static let dragStartDistance: CGFloat = 2
    /// A distância entre os dedos tem de mudar esta fração para a pinça
    /// começar. Fica acima do tremor de dois dedos pousando no vidro, para
    /// um giro não ser tomado por pinça logo no primeiro instante.
    static let pinchStartChange: CGFloat = 0.03
    /// Os dedos têm de girar isto para o giro começar (graus). É pequeno de
    /// propósito: alinhar o eixo é o ajuste fino desta tela.
    static let twistStartDeg: Double = 1
    /// O movimento que chega a `firmMovement` (15 % de abertura, ou 0,15
    /// radiano, perto de 9°) sendo este tanto de vezes o maior do outro fica
    /// firme: foi de propósito, e o que vier depois não o desfaz. Medido nos
    /// gestos gravados no iPhone: nas pinças, a abertura passou de 3 vezes o
    /// giro; nos giros, o giro passou de 2,5 vezes a abertura.
    static let firmLead: Double = 2
    static let firmMovement: Double = 0.15
    /// Abaixo disto os dois dedos estão no mesmo ponto, e não há distância
    /// nem ângulo para medir (pontos).
    private static let minimumFingerGap: CGFloat = 1

    private struct OneFinger: Equatable {
        let start: CGPoint
        var translation: CGSize = .zero
        var isDragging = false
    }

    private struct TwoFingers: Equatable {
        /// Dedos na tela quando o par foi tomado. Se o número muda, o par
        /// pode ser outro, e as medidas recomeçam.
        let fingerCount: Int
        let startDistance: CGFloat
        var lastAngleDeg: Double
        var twistDeg: Double = 0
        /// O maior afastamento ou aproximação dos dedos até agora, como
        /// fração da distância do começo.
        var largestGapChange: Double = 0
        /// O maior giro dos dedos até agora, em radianos.
        var largestTurnRad: Double = 0
        var isPinching = false
        var isTwisting = false
        /// A pinça, ou o giro, já foi longe sozinho: não é mais desfeito.
        var isPinchFirm = false
        var isTwistFirm = false
        /// Houve pinça, ou giro, neste toque, e o aviso de fim ainda não
        /// saiu. Continua valendo depois de um desfazer.
        var owesPinchEnd = false
        var owesTwistEnd = false
        /// Quanto a distância já tinha mudado quando a pinça começou
        /// (fração). É a faixa que a pinça deixa de fora.
        var pinchBand: Double = 0
        /// Quanto os dedos já tinham girado quando o giro começou (graus).
        /// É a faixa que o giro deixa de fora.
        var twistBandDeg: Double = 0
    }

    private enum Phase: Equatable {
        case noFingers
        case oneFinger(OneFinger)
        case twoFingers(TwoFingers)
        /// Já houve dois dedos e sobrou um: ele não arrasta. Se o segundo
        /// voltar, é um gesto de dois dedos novo.
        case waitingForAllToLift
        /// Houve um dedo em cima de um controle: nada vale até todos os
        /// dedos saírem da camada.
        case lockedUntilAllLift
    }

    private var phase = Phase.noFingers

    init() {}

    private init(phase: Phase) {
        self.phase = phase
    }

    /// Os dedos que estão na camada agora, na ordem em que chegaram.
    /// `fingersElsewhere` diz que há mais algum dedo na tela fora dela, em
    /// cima de um controle. Devolve a leitura nova e os avisos de gesto que
    /// ela gerou.
    func updated(to fingers: [CGPoint], fingersElsewhere: Bool = false)
        -> (touches: HandTouches, events: [HandGestureEvent]) {
        // Com um dedo num controle, os dedos da camada são parte de um gesto
        // de mais dedos que ela não vê inteiro: o gesto em curso acaba, e o
        // próximo só começa com todos os dedos fora.
        if fingersElsewhere, !fingers.isEmpty {
            return (HandTouches(phase: .lockedUntilAllLift), endOfGestureInProgress)
        }
        switch phase {
        case .noFingers:
            return (HandTouches(phase: Self.firstPhase(for: fingers)), [])
        case let .oneFinger(finger):
            return Self.reading(finger, with: fingers)
        case let .twoFingers(pair):
            return Self.reading(pair, with: fingers)
        case .waitingForAllToLift:
            return (HandTouches(phase: Self.phaseAfterTwoFingers(for: fingers)), [])
        case .lockedUntilAllLift:
            return (HandTouches(phase: fingers.isEmpty ? .noFingers : .lockedUntilAllLift), [])
        }
    }

    // MARK: um dedo

    private static func reading(_ finger: OneFinger, with fingers: [CGPoint])
        -> (touches: HandTouches, events: [HandGestureEvent]) {
        guard fingers.count == 1 else {
            // O dedo saiu, ou chegou o segundo: nos dois casos o arrasto
            // acaba onde estava.
            return (HandTouches(phase: firstPhase(for: fingers)), end(of: finger))
        }
        var next = finger
        next.translation = CGSize(width: fingers[0].x - finger.start.x,
                                  height: fingers[0].y - finger.start.y)
        let distance = hypot(next.translation.width, next.translation.height)
        next.isDragging = finger.isDragging || distance >= dragStartDistance
        return (HandTouches(phase: .oneFinger(next)),
                next.isDragging ? [.drag(translation: next.translation)] : [])
    }

    // MARK: dois dedos

    private static func reading(_ pair: TwoFingers, with fingers: [CGPoint])
        -> (touches: HandTouches, events: [HandGestureEvent]) {
        guard fingers.count == pair.fingerCount else {
            return (HandTouches(phase: phaseAfterTwoFingers(for: fingers)), end(of: pair))
        }
        let gap = CGVector(dx: fingers[1].x - fingers[0].x, dy: fingers[1].y - fingers[0].y)
        let distance = hypot(gap.dx, gap.dy)
        guard distance >= minimumFingerGap, pair.startDistance >= minimumFingerGap else {
            return (HandTouches(phase: .twoFingers(pair)), [])
        }
        let angleDeg = angleDeg(of: gap)
        let magnification = distance / pair.startDistance
        var next = pair
        next.twistDeg = pair.twistDeg + shortestTurnDeg(from: pair.lastAngleDeg, to: angleDeg)
        next.lastAngleDeg = angleDeg

        // Quanto os dedos andaram ao longo da linha que os liga, e quanto
        // andaram em roda, na mesma medida. Cada gesto só começa enquanto é
        // o maior dos dois, contando o máximo que o outro já chegou a ter.
        let gapChange = Double(abs(magnification - 1))
        let turnRad = abs(next.twistDeg) * .pi / 180
        next.largestGapChange = max(pair.largestGapChange, gapChange)
        next.largestTurnRad = max(pair.largestTurnRad, turnRad)
        let pinchBegins = gapChange >= Double(pinchStartChange) && gapChange >= next.largestTurnRad
        let twistBegins = abs(next.twistDeg) >= twistStartDeg && turnRad >= next.largestGapChange
        // Depois de começar, o gesto segue avisando mesmo que o movimento
        // volte para dentro do mínimo.
        next.isPinching = pair.isPinching || pinchBegins
        next.isTwisting = pair.isTwisting || twistBegins
        // O que os dedos já andaram até aqui é a faixa que o gesto que
        // começa agora deixa de fora, para os dois lados.
        if next.isPinching, !pair.isPinching { next.pinchBand = gapChange }
        if next.isTwisting, !pair.isTwisting { next.twistBandDeg = abs(next.twistDeg) }

        next.isPinchFirm = pair.isPinchFirm
            || (next.isPinching && isFirm(next.largestGapChange, against: next.largestTurnRad))
        next.isTwistFirm = pair.isTwistFirm
            || (next.isTwisting && isFirm(next.largestTurnRad, against: next.largestGapChange))
        // Enquanto não ficou firme, o gesto só vive sendo o maior dos dois:
        // ultrapassado pelo outro, era resto dele, e é desfeito.
        let pinchIsUndone = next.isPinching && !next.isPinchFirm
            && next.largestTurnRad > next.largestGapChange
        let twistIsUndone = next.isTwisting && !next.isTwistFirm
            && next.largestGapChange > next.largestTurnRad
        next.owesPinchEnd = pair.owesPinchEnd || next.isPinching
        next.owesTwistEnd = pair.owesTwistEnd || next.isTwisting

        var events: [HandGestureEvent] = []
        if pinchIsUndone {
            next.isPinching = false
            events.append(.pinchUndone)
        } else if next.isPinching {
            let change = beyond(next.pinchBand, in: Double(magnification) - 1)
            events.append(.pinch(magnification: CGFloat(1 + change)))
        }
        if twistIsUndone {
            next.isTwisting = false
            events.append(.twistUndone)
        } else if next.isTwisting {
            events.append(.twist(degrees: beyond(next.twistBandDeg, in: next.twistDeg)))
        }
        return (HandTouches(phase: .twoFingers(next)), events)
    }

    /// O movimento já foi longe o bastante, e com folga sobre o outro, para
    /// ser o que a mão quis fazer.
    private static func isFirm(_ largest: Double, against other: Double) -> Bool {
        largest >= firmMovement && largest >= firmLead * other
    }

    /// O quanto `value` passa da faixa `band`, para um lado ou para o outro.
    /// Dentro dela, zero.
    private static func beyond(_ band: Double, in value: Double) -> Double {
        let excess = abs(value) - band
        guard excess > 0 else { return 0 }
        return value < 0 ? -excess : excess
    }

    // MARK: fim de um gesto

    /// Os avisos de fim do gesto que está em curso, se houver algum.
    private var endOfGestureInProgress: [HandGestureEvent] {
        switch phase {
        case let .oneFinger(finger): Self.end(of: finger)
        case let .twoFingers(pair): Self.end(of: pair)
        case .noFingers, .waitingForAllToLift, .lockedUntilAllLift: []
        }
    }

    private static func end(of finger: OneFinger) -> [HandGestureEvent] {
        finger.isDragging ? [.dragEnded(translation: finger.translation)] : []
    }

    private static func end(of pair: TwoFingers) -> [HandGestureEvent] {
        (pair.owesPinchEnd ? [.pinchEnded] : []) + (pair.owesTwistEnd ? [.twistEnded] : [])
    }

    // MARK: passagem de uma fase para outra

    private static func firstPhase(for fingers: [CGPoint]) -> Phase {
        switch fingers.count {
        case 0: .noFingers
        case 1: .oneFinger(OneFinger(start: fingers[0]))
        default: .twoFingers(newPair(from: fingers))
        }
    }

    private static func phaseAfterTwoFingers(for fingers: [CGPoint]) -> Phase {
        switch fingers.count {
        case 0: .noFingers
        case 1: .waitingForAllToLift
        default: .twoFingers(newPair(from: fingers))
        }
    }

    /// O par são os dois dedos que chegaram primeiro.
    private static func newPair(from fingers: [CGPoint]) -> TwoFingers {
        let gap = CGVector(dx: fingers[1].x - fingers[0].x, dy: fingers[1].y - fingers[0].y)
        return TwoFingers(fingerCount: fingers.count, startDistance: hypot(gap.dx, gap.dy),
                          lastAngleDeg: angleDeg(of: gap))
    }

    /// Ângulo da linha entre os dois dedos. Com o y da tela para baixo, ele
    /// cresce no sentido horário.
    private static func angleDeg(of gap: CGVector) -> Double {
        Double(atan2(gap.dy, gap.dx)) * 180 / .pi
    }

    /// De um ângulo para outro pelo caminho mais curto, entre −180° e 180°:
    /// a linha dos dedos pode passar de 179° para −179° sem ter dado a volta.
    private static func shortestTurnDeg(from: Double, to: Double) -> Double {
        let turn = to - from
        return turn - 360 * (turn / 360).rounded()
    }
}
