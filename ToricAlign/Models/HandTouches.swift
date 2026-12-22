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
    /// O giro era resto da pinça, ou a mão girando ao sair do vidro: o que
    /// ele fez com o eixo é desfeito. O fim dele ainda vem em `twistEnded`.
    case twistUndone
    /// Os dedos do giro saíram. Vem uma vez por toque de dois dedos em que
    /// houve giro, mesmo que ele tenha sido desfeito no meio.
    case twistEnded
}

/// Lê os gestos da mão a partir de onde os dedos estão na tela.
///
/// Um dedo sozinho arrasta; dois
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
/// e não é desfeito.
///
/// Vale o que estava na tela quando os dedos pararam: o gesto que está em
/// curso quando os dedos ficam `restSeconds` quase sem andar também fica
/// firme, e nada do que vier depois o desfaz. Só vale para um gesto que já
/// tem tamanho de propósito (15 % ou 9°): menor que isso pode ser a mão se
/// ajeitando no vidro antes de mostrar o que veio fazer. A parada é a única
/// parte da regra que depende do tempo.
///
/// Dá para girar e depois abrir, ou abrir e depois girar, sem tirar os
/// dedos: com um gesto firme parado, o outro entra quando anda 15 % (ou
/// perto de 9°) e isso é o dobro do que o primeiro anda junto. Ele conta de
/// onde os dedos estavam parados, e não de onde pousaram; voltar por onde
/// eles já tinham passado não conta.
///
/// O giro que começa ao lado de uma pinça firme tem o mesmo desenho da mão
/// que gira ao sair do vidro. Por isso ele aparece na tela, mas só fica se
/// os dedos pararem antes de sair; se saírem sem parar, é desfeito e o eixo
/// volta para onde estava. O tamanho do anel não tem essa espera: o eixo é
/// o valor que não pode mudar sem querer. Com o olho travado a pinça não
/// age, e quem gira o dobro do que abriu não precisa parar.
///
/// Limites. Medidos no iPhone em 21/12/2026: a mão que gira com a pinça
/// parada e para antes de sair conta como giro; e a mão que desgira depois
/// de um giro e para antes de soltar conta como giro de volta. Pela conta: a
/// mão que gira ao sair depois de uma pinça de menos de 15 % desfaz a pinça
/// e gira o eixo, tenha ela parado ou não. Pela posição dos dedos, os três
/// são iguais ao gesto feito de propósito.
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
    /// Com um gesto firme, cada trecho em que ele anda pelo menos isto (3 %
    /// de abertura, ou 0,03 radiano, perto de 1,7°), e mais que o outro
    /// movimento, conta como o gesto ainda andando.
    static let stillGoingStep: Double = 0.03
    /// Os dedos estão parados quando, por este tempo, quase não andam: menos
    /// de `restMovement` (1 % de abertura, ou 0,01 radiano, perto de 0,6°).
    /// É folga para o tremor de um dedo parado, e pouco para um giro lento:
    /// só abaixo de uns 5° por segundo andar se confunde com estar parado.
    static let restSeconds: TimeInterval = 0.12
    static let restMovement: Double = 0.01
    /// Sem a hora da leitura, cada leitura conta como um quadro da tela.
    private static let frameSeconds: TimeInterval = 1.0 / 60
    /// Abaixo disto os dois dedos estão no mesmo ponto, e não há distância
    /// nem ângulo para medir (pontos).
    private static let minimumFingerGap: CGFloat = 1

    private struct OneFinger: Equatable {
        let start: CGPoint
        var translation: CGSize = .zero
        var isDragging = false
    }

    /// Onde os dedos estão num instante, contado de onde pousaram: quanto a
    /// distância mudou (fração, com sinal) e quanto giraram (radianos, com
    /// sinal).
    private struct FingerTravel: Equatable {
        let gap: Double
        let turnRad: Double
    }

    /// Onde os dedos estavam quando a pinça firme andou pela última vez, e
    /// por quais distâncias passaram desde então. A pinça que inverte o
    /// sentido volta à distância de onde parou: a diferença dá quase zero,
    /// mas os dedos andaram.
    private struct PinchStop: Equatable {
        let travel: FingerTravel
        let gapCovered: ClosedRange<Double>
    }

    private struct TwoFingers: Equatable {
        /// Dedos na tela quando o par foi tomado. Se o número muda, o par
        /// pode ser outro, e as medidas recomeçam.
        let fingerCount: Int
        let startDistance: CGFloat
        var lastAngleDeg: Double
        var twistDeg: Double = 0
        /// Por onde os dedos já passaram, contado do pouso: da maior
        /// aproximação ao maior afastamento (fração), e de um extremo do giro
        /// ao outro (graus).
        var gapCovered: ClosedRange<Double> = 0...0
        var turnCoveredDeg: ClosedRange<Double> = 0...0
        var isPinching = false
        var isTwisting = false
        /// A pinça, ou o giro, já foi longe sozinho: não é mais desfeito.
        var isPinchFirm = false
        var isTwistFirm = false
        /// Onde os dedos estavam quando o giro firme andou pela última vez.
        /// Só existe com um giro firme e sem pinça em curso.
        var twistStoppedAt: FingerTravel?
        /// O mesmo para a pinça firme. Só existe enquanto não há giro.
        var pinchStop: PinchStop?
        /// O giro começou ao lado de uma pinça firme, e os dedos ainda não
        /// pararam depois dele: pode ser só a mão girando ao sair do vidro.
        /// Se os dedos saírem assim, ele é desfeito.
        var isTwistWaitingForARest = false
        /// Alguma pinça deste toque começou com o tamanho nas mãos do
        /// cirurgião. Com o olho travado o tamanho é do rastreio, e a pinça
        /// não muda nada na tela.
        var pinchHadEffect = false
        /// Houve pinça, ou giro, neste toque, e o aviso de fim ainda não
        /// saiu. Continua valendo depois de um desfazer.
        var owesPinchEnd = false
        var owesTwistEnd = false
        /// O trecho que a pinça, ou o giro, deixa de fora: enquanto os dedos
        /// estão nele, o gesto não muda nada na tela.
        var pinchLeavesOut: ClosedRange<Double> = 0...0
        var twistLeavesOutDeg: ClosedRange<Double> = 0...0
        /// A distância entre os dedos quando a pinça partiu, sobre a do
        /// pouso: a pinça abre e fecha em proporção a ela.
        var pinchStartsFrom: Double = 1
        /// As últimas leituras, para saber se os dedos pararam.
        var recent: [Reading] = []

        /// O maior afastamento ou aproximação dos dedos até agora, como
        /// fração da distância do começo.
        var largestGapChange: Double { max(-gapCovered.lowerBound, gapCovered.upperBound) }
        /// O maior giro dos dedos até agora, em radianos.
        var largestTurnRad: Double {
            max(-turnCoveredDeg.lowerBound, turnCoveredDeg.upperBound) * .pi / 180
        }
    }

    private struct Reading: Equatable {
        let time: TimeInterval
        let travel: FingerTravel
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
    /// A hora da última leitura.
    private var lastTime: TimeInterval = 0

    init() {}

    private init(phase: Phase) {
        self.phase = phase
    }

    /// Os dedos que estão na camada agora, na ordem em que chegaram.
    /// `fingersElsewhere` diz que há mais algum dedo na tela fora dela, em
    /// cima de um controle. `trackerOwnsSize` diz que o tamanho do anel é do
    /// rastreio, e a pinça não age. Devolve a leitura nova e os avisos de
    /// gesto que ela gerou.
    func updated(to fingers: [CGPoint], fingersElsewhere: Bool = false,
                 trackerOwnsSize: Bool = false, at time: TimeInterval? = nil)
        -> (touches: HandTouches, events: [HandGestureEvent]) {
        let now = max(time ?? lastTime + Self.frameSeconds, lastTime)
        var step = read(fingers, fingersElsewhere: fingersElsewhere,
                        trackerOwnsSize: trackerOwnsSize, at: now)
        // Sem dedos a leitura volta a ser a do começo: a hora só conta
        // enquanto há dedos no vidro.
        step.touches.lastTime = step.touches.phase == .noFingers ? 0 : now
        return step
    }

    private func read(_ fingers: [CGPoint], fingersElsewhere: Bool, trackerOwnsSize: Bool,
                      at now: TimeInterval)
        -> (touches: HandTouches, events: [HandGestureEvent]) {
        // Com um dedo num controle, os dedos da camada são parte de um gesto
        // de mais dedos que ela não vê inteiro: o gesto em curso acaba, e o
        // próximo só começa com todos os dedos fora.
        if fingersElsewhere, !fingers.isEmpty {
            return (HandTouches(phase: .lockedUntilAllLift),
                    endOfGestureInProgress(fingersLeft: fingers.count, at: now))
        }
        switch phase {
        case .noFingers:
            return (HandTouches(phase: Self.firstPhase(for: fingers, at: now)), [])
        case let .oneFinger(finger):
            return Self.reading(finger, with: fingers, at: now)
        case let .twoFingers(pair):
            return Self.reading(pair, with: fingers, trackerOwnsSize: trackerOwnsSize, at: now)
        case .waitingForAllToLift:
            return (HandTouches(phase: Self.phaseAfterTwoFingers(for: fingers, at: now)), [])
        case .lockedUntilAllLift:
            return (HandTouches(phase: fingers.isEmpty ? .noFingers : .lockedUntilAllLift), [])
        }
    }

    // MARK: um dedo

    private static func reading(_ finger: OneFinger, with fingers: [CGPoint], at now: TimeInterval)
        -> (touches: HandTouches, events: [HandGestureEvent]) {
        guard fingers.count == 1 else {
            // O dedo saiu, ou chegou o segundo: nos dois casos o arrasto
            // acaba onde estava.
            return (HandTouches(phase: firstPhase(for: fingers, at: now)), end(of: finger))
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

    private static func reading(_ before: TwoFingers, with fingers: [CGPoint], trackerOwnsSize: Bool,
                                at now: TimeInterval)
        -> (touches: HandTouches, events: [HandGestureEvent]) {
        guard fingers.count == before.fingerCount else {
            return (HandTouches(phase: phaseAfterTwoFingers(for: fingers, at: now)),
                    end(of: before, fingersLeft: fingers.count, at: now))
        }
        let gap = CGVector(dx: fingers[1].x - fingers[0].x, dy: fingers[1].y - fingers[0].y)
        let distance = hypot(gap.dx, gap.dy)
        guard distance >= minimumFingerGap, before.startDistance >= minimumFingerGap else {
            return (HandTouches(phase: .twoFingers(before)), [])
        }
        // Os dedos ficaram parados até esta leitura: a parada vale antes de
        // ela contar.
        let pair = stoodStill(before, until: now) ? confirmedByRest(before) : before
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
        next.gapCovered = pair.gapCovered.reaching(Double(magnification) - 1)
        next.turnCoveredDeg = pair.turnCoveredDeg.reaching(next.twistDeg)
        let pinchBar = next.largestTurnRad
        let twistBar = next.largestGapChange
        let pinchBegins = gapChange >= Double(pinchStartChange) && gapChange >= pinchBar
        let twistBegins = abs(next.twistDeg) >= twistStartDeg && turnRad >= twistBar
        // Depois de começar, o gesto segue avisando mesmo que o movimento
        // volte para dentro do mínimo.
        next.isPinching = pair.isPinching || pinchBegins
        next.isTwisting = pair.isTwisting || twistBegins
        // O que os dedos já andaram até aqui é a faixa que o gesto que
        // começa agora deixa de fora, para os dois lados.
        if next.isPinching, !pair.isPinching { next.pinchLeavesOut = -gapChange...gapChange }
        if next.isTwisting, !pair.isTwisting {
            next.twistLeavesOutDeg = -abs(next.twistDeg)...abs(next.twistDeg)
        }
        // Um giro que começa ao lado de uma pinça firme pode ser só a mão
        // girando ao sair: fica à espera de os dedos pararem.
        if next.isTwisting, !pair.isTwisting, pair.isPinchFirm { next.isTwistWaitingForARest = true }

        let travel = FingerTravel(gap: Double(magnification) - 1, turnRad: next.twistDeg * .pi / 180)
        next.recent = recentReadings(pair.recent + [Reading(time: now, travel: travel)], at: now)
        next.isPinchFirm = pair.isPinchFirm
            || (next.isPinching && isFirm(next.largestGapChange, against: next.largestTurnRad))
        next.isTwistFirm = pair.isTwistFirm
            || (next.isTwisting && isFirm(next.largestTurnRad, against: next.largestGapChange))
        next = openingAfterTheTwistStopped(next, wasStoppedAt: pair.twistStoppedAt, at: travel)
        next = twistingAfterThePinchStopped(next, since: pair.pinchStop, at: travel)
        if isStill(next.recent, at: now) { next = confirmedByRest(next) }

        // Uma pinça sem efeito nenhum na tela não basta para pôr em dúvida um
        // giro que foi bem mais longe que ela.
        if next.isPinching, !pair.isPinching, !trackerOwnsSize { next.pinchHadEffect = true }
        if !next.pinchHadEffect, isFirm(next.largestTurnRad, against: next.largestGapChange) {
            next.isTwistWaitingForARest = false
        }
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
            let change = beyond(next.pinchLeavesOut, in: travel.gap) / next.pinchStartsFrom
            events.append(.pinch(magnification: CGFloat(1 + change)))
        }
        if twistIsUndone {
            next.isTwisting = false
            events.append(.twistUndone)
        } else if next.isTwisting {
            events.append(.twist(degrees: beyond(next.twistLeavesOutDeg, in: next.twistDeg)))
        }
        return (HandTouches(phase: .twoFingers(next)), events)
    }

    /// Girar e depois abrir, no mesmo toque. Com um giro firme e sem pinça,
    /// conta o que os dedos fizeram desde que o giro parou de andar: se dali
    /// abriram ou fecharam `firmMovement`, e isso é `firmLead` vezes o que
    /// giraram junto, é uma pinça de propósito. Ela conta dali, entra sem
    /// salto e já firme, para o giro, que é maior, não a desfazer. Enquanto o giro
    /// segue andando o ponto de partida anda com ele, e a distância que muda
    /// junto continua sendo resto do giro.
    private static func openingAfterTheTwistStopped(_ pair: TwoFingers,
                                                    wasStoppedAt stop: FingerTravel?,
                                                    at now: FingerTravel) -> TwoFingers {
        var next = pair
        guard pair.isTwistFirm, !pair.isPinching else {
            next.twistStoppedAt = nil
            return next
        }
        let from = stop ?? now
        let opened = abs(now.gap - from.gap)
        let turned = abs(now.turnRad - from.turnRad)
        if opened >= firmMovement, opened >= firmLead * turned {
            next.isPinching = true
            next.isPinchFirm = true
            next.pinchLeavesOut = leftOut(from: from.gap, to: now.gap, covered: pair.gapCovered)
            next.pinchStartsFrom = 1 + from.gap
            next.twistStoppedAt = nil
        } else if turned >= opened, turned >= stillGoingStep {
            next.twistStoppedAt = now
        } else {
            next.twistStoppedAt = from
        }
        return next
    }

    /// Abrir e depois girar, no mesmo toque: o espelho de
    /// `openingAfterTheTwistStopped`. Com uma pinça firme e sem giro, conta
    /// o que os dedos fizeram desde que a pinça parou de andar: se dali
    /// giraram `firmMovement` (perto de 9°), e isso é `firmLead` vezes o que
    /// abriram e fecharam junto, o giro entra, contando dali, sem salto e
    /// firme.
    ///
    /// O mesmo desenho é o da mão que gira ao sair do vidro depois de uma
    /// pinça: nos gestos gravados no iPhone ela girava de 25° a 34°. Por
    /// isso o giro que entra aqui fica à espera de os dedos pararem
    /// (`isTwistWaitingForARest`), e é desfeito se eles saírem antes.
    private static func twistingAfterThePinchStopped(_ pair: TwoFingers,
                                                     since stop: PinchStop?,
                                                     at now: FingerTravel) -> TwoFingers {
        var next = pair
        guard pair.isPinchFirm, !pair.isTwisting else {
            next.pinchStop = nil
            return next
        }
        let from = stop?.travel ?? now
        let gapCovered = (stop?.gapCovered ?? now.gap...now.gap).reaching(now.gap)
        let opened = gapCovered.upperBound - gapCovered.lowerBound
        let turned = abs(now.turnRad - from.turnRad)
        if turned >= firmMovement, turned >= firmLead * opened {
            next.isTwisting = true
            next.isTwistFirm = true
            next.twistLeavesOutDeg = leftOut(from: from.turnRad * 180 / .pi, to: pair.twistDeg,
                                             covered: pair.turnCoveredDeg)
            next.isTwistWaitingForARest = true
            next.pinchStop = nil
        } else if opened >= turned, opened >= stillGoingStep {
            next.pinchStop = PinchStop(travel: now, gapCovered: now.gap...now.gap)
        } else {
            next.pinchStop = PinchStop(travel: from, gapCovered: gapCovered)
        }
        return next
    }

    // MARK: a parada dos dedos

    /// Nenhuma leitura chegou por `restSeconds`: o iOS só avisa quando um
    /// dedo anda, então os dedos ficaram onde estavam.
    private static func stoodStill(_ pair: TwoFingers, until now: TimeInterval) -> Bool {
        guard let last = pair.recent.last else { return false }
        return now - last.time >= restSeconds
    }

    /// Guarda as leituras de `restSeconds` para cá, mais a última antes
    /// disso, que marca o começo do intervalo.
    private static func recentReadings(_ readings: [Reading], at now: TimeInterval) -> [Reading] {
        let firstInside = readings.firstIndex { now - $0.time < restSeconds } ?? readings.endIndex - 1
        return Array(readings[max(firstInside - 1, 0)...])
    }

    /// Por `restSeconds`, os dedos quase não saíram de onde estão agora.
    private static func isStill(_ readings: [Reading], at now: TimeInterval) -> Bool {
        guard let first = readings.first, let last = readings.last,
              now - first.time >= restSeconds else { return false }
        return readings.allSatisfy {
            abs($0.travel.gap - last.travel.gap) < restMovement
                && abs($0.travel.turnRad - last.travel.turnRad) < restMovement
        }
    }

    /// Vale o que estava na tela quando os dedos pararam: o gesto em curso
    /// numa parada, se o que ele andou já tem tamanho de propósito
    /// (`firmMovement`), fica firme, e nada do que vier depois o desfaz.
    /// Menor que isso pode ser só a mão se ajeitando no vidro: a parada não
    /// o confirma, e o outro movimento ainda pode desfazê-lo.
    private static func confirmedByRest(_ pair: TwoFingers) -> TwoFingers {
        guard let travel = pair.recent.last?.travel else { return pair }
        var next = pair
        next.isPinchFirm = pair.isPinchFirm || (pair.isPinching && abs(travel.gap) >= firmMovement)
        next.isTwistFirm = pair.isTwistFirm || (pair.isTwisting && abs(travel.turnRad) >= firmMovement)
        if pair.isTwisting { next.isTwistWaitingForARest = false }
        return next
    }

    /// O trecho que fica de fora do segundo gesto de um toque, que partiu de
    /// `start` e entrou em `entry`. No sentido em que os dedos vão, ele acaba
    /// na entrada: dali em diante tudo conta, sem salto. Para trás, vai até
    /// onde os dedos já tinham passado (`covered`), com a mesma folga da
    /// entrada: refazer um caminho já feito não é um gesto novo.
    private static func leftOut(from start: Double, to entry: Double,
                                covered: ClosedRange<Double>) -> ClosedRange<Double> {
        let sameSlackBehind = 2 * start - entry
        return entry >= start
            ? min(covered.lowerBound, sameSlackBehind)...entry
            : entry...max(covered.upperBound, sameSlackBehind)
    }

    /// O movimento já foi longe o bastante, e com folga sobre o outro, para
    /// ser o que a mão quis fazer.
    private static func isFirm(_ largest: Double, against other: Double) -> Bool {
        largest >= firmMovement && largest >= firmLead * other
    }

    /// O quanto `value` passa do trecho `leftOut`, para um lado ou para o
    /// outro. Dentro dele, zero.
    private static func beyond(_ leftOut: ClosedRange<Double>, in value: Double) -> Double {
        if value > leftOut.upperBound { return value - leftOut.upperBound }
        if value < leftOut.lowerBound { return value - leftOut.lowerBound }
        return 0
    }

    // MARK: fim de um gesto

    /// Os avisos de fim do gesto que está em curso, se houver algum.
    /// `fingersLeft` é quantos dedos ficaram na camada.
    private func endOfGestureInProgress(fingersLeft: Int, at now: TimeInterval) -> [HandGestureEvent] {
        switch phase {
        case let .oneFinger(finger): Self.end(of: finger)
        case let .twoFingers(pair): Self.end(of: pair, fingersLeft: fingersLeft, at: now)
        case .noFingers, .waitingForAllToLift, .lockedUntilAllLift: []
        }
    }

    private static func end(of finger: OneFinger) -> [HandGestureEvent] {
        finger.isDragging ? [.dragEnded(translation: finger.translation)] : []
    }

    /// O par acabou. Se foi porque um dedo saiu, um giro que começou ao lado
    /// de uma pinça firme e ainda esperava os dedos pararem era a mão girando
    /// ao sair do vidro: é desfeito antes de acabar. Se foi porque chegou mais
    /// um dedo, a mão não está saindo, e fica o que a tela mostrava.
    private static func end(of pair: TwoFingers, fingersLeft: Int, at now: TimeInterval)
        -> [HandGestureEvent] {
        let wasTheHandLeaving = fingersLeft < pair.fingerCount
            && pair.isTwisting && pair.isTwistWaitingForARest && !stoodStill(pair, until: now)
        return (wasTheHandLeaving ? [.twistUndone] : [])
            + (pair.owesPinchEnd ? [.pinchEnded] : []) + (pair.owesTwistEnd ? [.twistEnded] : [])
    }

    // MARK: passagem de uma fase para outra

    private static func firstPhase(for fingers: [CGPoint], at now: TimeInterval) -> Phase {
        switch fingers.count {
        case 0: .noFingers
        case 1: .oneFinger(OneFinger(start: fingers[0]))
        default: .twoFingers(newPair(from: fingers, at: now))
        }
    }

    private static func phaseAfterTwoFingers(for fingers: [CGPoint], at now: TimeInterval) -> Phase {
        switch fingers.count {
        case 0: .noFingers
        case 1: .waitingForAllToLift
        default: .twoFingers(newPair(from: fingers, at: now))
        }
    }

    /// O par são os dois dedos que chegaram primeiro.
    private static func newPair(from fingers: [CGPoint], at now: TimeInterval) -> TwoFingers {
        let gap = CGVector(dx: fingers[1].x - fingers[0].x, dy: fingers[1].y - fingers[0].y)
        return TwoFingers(fingerCount: fingers.count, startDistance: hypot(gap.dx, gap.dy),
                          lastAngleDeg: angleDeg(of: gap), recent: [Reading(time: now, travel: FingerTravel(gap: 0, turnRad: 0))])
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

private extension ClosedRange<Double> {
    /// O mesmo trecho, esticado até `value` se ele estiver fora.
    func reaching(_ value: Double) -> ClosedRange<Double> {
        Swift.min(lowerBound, value)...Swift.max(upperBound, value)
    }
}
