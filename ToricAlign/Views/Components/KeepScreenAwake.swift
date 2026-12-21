import SwiftUI

extension View {
    /// Impede o iPhone de escurecer e bloquear a tela enquanto esta tela está
    /// aberta. Na captura e na cirurgia ninguém toca no aparelho por minutos,
    /// e o bloqueio automático apagaria o overlay no meio do procedimento.
    /// Ao sair da tela o comportamento normal volta.
    func keepsScreenAwake() -> some View {
        onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
