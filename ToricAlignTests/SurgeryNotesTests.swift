import XCTest
@testable import ToricAlign

/// Os recados da tela de cirurgia: o resultado, que fica, e os lembretes,
/// que passam por cima dele e saem. O que está em jogo é o cirurgião não
/// perder um aviso porque outro recado apareceu depois.
final class SurgeryNotesTests: XCTestCase {

    private let lowConfidence = StatusNote.warning("Confiança baixa (r=0.41) — mantenha o ajuste manual")
    private let turnedImage = StatusNote.warning("Imagem girada 180°: confira de novo a rotação")
    private let heldLock = StatusNote.warning("O rastreio achou um círculo de outro tamanho")
    private let dragHint = StatusNote.warning("Rastreio ligado: a posição segue o olho")

    /// O que a tela faz quando o tempo do lembrete à vista vence.
    private func timedOut(_ notes: SurgeryNotes) -> SurgeryNotes {
        notes.afterReminderTimedOut(turn: notes.reminderTurn)
    }

    func testNothingIsShownUntilSomethingIsSaid() {
        XCTAssertNil(SurgeryNotes().shown)
    }

    func testAResultStaysUntilTheNextOne() {
        let first = SurgeryNotes().settingResult(lowConfidence)
        XCTAssertEqual(first.shown, lowConfidence)

        let accepted = StatusNote.result("Registro automático: +7.8° · confiança alta (r=0.67)")
        XCTAssertEqual(first.settingResult(accepted).shown, accepted)
        XCTAssertNil(first.settingResult(nil).shown, "o Auto apaga o recado antigo ao recomeçar")
    }

    func testAReminderCoversTheResultAndGivesItBack() {
        // O defeito que isto guarda: o recado da trava retida tomava o lugar
        // do aviso do Auto, e quando saía a cápsula ficava vazia.
        let warned = SurgeryNotes().settingResult(lowConfidence)

        let held = warned.reminding(heldLock)
        XCTAssertEqual(held.shown, heldLock, "o lembrete aparece por cima")
        XCTAssertEqual(held.result, lowConfidence, "e o aviso do Auto continua guardado")

        XCTAssertEqual(held.withoutReminder(heldLock).shown, lowConfidence,
                       "a retenção acabou: o aviso do Auto está de volta")
        XCTAssertEqual(timedOut(held).shown, lowConfidence,
                       "o tempo do lembrete venceu: o aviso do Auto está de volta")
    }

    func testAResultThatArrivesUnderAReminderWaitsItsTurn() {
        let reminded = SurgeryNotes().reminding(dragHint)

        let withResult = reminded.settingResult(lowConfidence)
        XCTAssertEqual(withResult.shown, dragHint, "o lembrete não é cortado pelo resultado")
        XCTAssertEqual(withResult.reminderTurn, reminded.reminderTurn,
                       "e o tempo dele não recomeça por causa do resultado")
        XCTAssertEqual(timedOut(withResult).shown, lowConfidence)
    }

    /// O achado da terceira leitura: o cirurgião gira a imagem 180° e, um
    /// segundo depois, o rastreio retém um círculo. O recado da retenção
    /// tomava o lugar do aviso do giro, e quando a retenção acabava o aviso
    /// não voltava: sobrava o resultado verde do Auto, com a incisão
    /// desenhada do lado errado.
    func testAReminderCoveredByAnotherComesBackWhenThatOneLeaves() {
        let auto = StatusNote.result("Registro automático: +6.0° · confiança alta")
        let turned = SurgeryNotes().settingResult(auto).reminding(turnedImage)

        let held = turned.reminding(heldLock)
        XCTAssertEqual(held.shown, heldLock)

        let released = held.withoutReminder(heldLock)
        XCTAssertEqual(released.shown, turnedImage, "o aviso do giro volta")
        XCTAssertNotEqual(released.reminderTurn, held.reminderTurn,
                          "e o tempo dele recomeça, inteiro")
        XCTAssertEqual(timedOut(released).shown, auto, "só depois dele o resultado reaparece")
    }

    func testAReminderCoveredByAnotherComesBackWhenThatOneTimesOut() {
        let covered = SurgeryNotes().reminding(turnedImage).reminding(dragHint)
        XCTAssertEqual(covered.shown, dragHint)

        let afterTheHint = timedOut(covered)
        XCTAssertEqual(afterTheHint.shown, turnedImage)
        XCTAssertNotEqual(afterTheHint.reminderTurn, covered.reminderTurn)
        XCTAssertNil(timedOut(afterTheHint).shown)
    }

    /// O mesmo lembrete dado de novo (segundo arrasto, segundo toque no
    /// 180°) recomeça o tempo. Antes ele sumia cinco segundos depois da
    /// PRIMEIRA vez, às vezes uma fração de segundo depois da segunda.
    func testTheSameReminderGivenAgainStartsItsTimeOver() {
        let once = SurgeryNotes().reminding(dragHint)
        let twice = once.reminding(dragHint)

        XCTAssertEqual(twice.shown, dragHint)
        XCTAssertNotEqual(twice.reminderTurn, once.reminderTurn, "a tela recomeça a contar")
        XCTAssertEqual(twice.afterReminderTimedOut(turn: once.reminderTurn), twice,
                       "o prazo da primeira vez já não tira o lembrete")
        XCTAssertNil(timedOut(twice).shown, "e ele não fica guardado em dobro")
    }

    func testALateTimeoutTakesNothingDown() {
        let first = SurgeryNotes().reminding(turnedImage)
        let second = first.reminding(heldLock)

        XCTAssertEqual(second.afterReminderTimedOut(turn: first.reminderTurn), second,
                       "o prazo era do lembrete que já foi coberto")
        XCTAssertEqual(SurgeryNotes().afterReminderTimedOut(turn: 0), SurgeryNotes(),
                       "sem lembrete não há o que tirar")
    }

    func testAReminderWhoseReasonEndedLeavesEvenWhileCovered() {
        // A retenção acabou enquanto outro lembrete estava por cima: o
        // recado dela não pode voltar depois, falando de algo que já passou.
        let covered = SurgeryNotes().reminding(heldLock).reminding(dragHint)

        let released = covered.withoutReminder(heldLock)
        XCTAssertEqual(released.shown, dragHint)
        XCTAssertEqual(released.reminderTurn, covered.reminderTurn,
                       "o lembrete à vista não mudou: o tempo dele continua")
        XCTAssertNil(timedOut(released).shown)
    }

    func testTakingDownAReminderNeverTouchesTheResult() {
        let warned = SurgeryNotes().settingResult(lowConfidence)

        XCTAssertEqual(warned.withoutReminder(heldLock), warned, "sem lembrete não há o que tirar")
        XCTAssertEqual(warned.withoutReminder(lowConfidence), warned,
                       "o resultado não sai por ter o mesmo texto de um lembrete")
        XCTAssertEqual(timedOut(warned), warned)
    }
}
