import Foundation

/// Recado que a tela de cirurgia mostra na cápsula do topo.
struct StatusNote: Equatable {
    /// Quanto tempo um lembrete fica na tela antes de sair sozinho.
    static let reminderDuration: Duration = .seconds(5)

    let text: String
    let isWarning: Bool

    static func result(_ text: String) -> StatusNote {
        StatusNote(text: text, isWarning: false)
    }

    static func warning(_ text: String) -> StatusNote {
        StatusNote(text: text, isWarning: true)
    }
}

/// Os recados da tela de cirurgia, e qual deles aparece.
///
/// O resultado (ou aviso) fica até o próximo, porque o cirurgião pode não
/// estar olhando quando ele chega. Um lembrete passa por cima dele por
/// alguns segundos e sai, deixando-o à vista de novo.
///
/// Dois lembretes podem coincidir (a imagem foi girada 180° e logo depois o
/// rastreio reteve um círculo). O mais novo aparece, e o anterior espera a
/// vez: quando o de cima sai, ele volta e tem o tempo dele inteiro. Assim
/// nenhum lembrete é engolido por outro.
///
/// Valor imutável: cada acontecimento devolve recados novos. A tela só
/// mostra `shown` e conta o tempo do lembrete à vista, por `reminderTurn`.
struct SurgeryNotes: Equatable {
    private(set) var result: StatusNote?
    /// Lembretes à espera, o mais novo por último. Só o último aparece.
    private var reminders: [StatusNote] = []
    /// Muda toda vez que o lembrete à vista muda ou é dado de novo. É por
    /// este número que a tela recomeça a contar o tempo.
    private(set) var reminderTurn = 0

    init() {}

    private init(result: StatusNote?, reminders: [StatusNote], reminderTurn: Int) {
        self.result = result
        self.reminders = reminders
        self.reminderTurn = reminderTurn
    }

    /// O lembrete à vista, se houver.
    var reminder: StatusNote? { reminders.last }

    /// O que a cápsula mostra agora.
    var shown: StatusNote? { reminder ?? result }

    /// Resultado ou aviso novo no lugar do anterior; nil só apaga o anterior.
    /// Não mexe nos lembretes.
    func settingResult(_ note: StatusNote?) -> SurgeryNotes {
        SurgeryNotes(result: note, reminders: reminders, reminderTurn: reminderTurn)
    }

    /// Lembrete novo, por cima dos outros. Dado de novo, o mesmo lembrete
    /// volta para cima e o tempo dele recomeça.
    func reminding(_ note: StatusNote) -> SurgeryNotes {
        SurgeryNotes(result: result, reminders: reminders.filter { $0 != note } + [note],
                     reminderTurn: reminderTurn + 1)
    }

    /// O motivo de um lembrete acabou (a trava deixou de estar retida): ele
    /// sai, esteja à vista ou à espera. Sem ele na lista nada muda.
    func withoutReminder(_ note: StatusNote) -> SurgeryNotes {
        guard reminders.contains(note) else { return self }
        let wasShown = reminder == note
        return SurgeryNotes(result: result, reminders: reminders.filter { $0 != note },
                            reminderTurn: wasShown ? reminderTurn + 1 : reminderTurn)
    }

    /// O tempo do lembrete que estava à vista na vez `turn` venceu. Se a vez
    /// já é outra, este aviso está atrasado e não tira nada.
    func afterReminderTimedOut(turn: Int) -> SurgeryNotes {
        guard turn == reminderTurn, !reminders.isEmpty else { return self }
        return SurgeryNotes(result: result, reminders: Array(reminders.dropLast()),
                            reminderTurn: reminderTurn + 1)
    }
}
