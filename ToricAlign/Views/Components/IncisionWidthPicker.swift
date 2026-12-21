import SwiftUI

/// Escolha da largura do bisturi (2,2 ou 2,4 mm) para desenhar a incisão em
/// escala. Usado no planejamento e na cirurgia, sobre a mesma preferência.
struct IncisionWidthPicker: View {
    @Binding var widthMM: Double

    var body: some View {
        Picker("Largura da incisão", selection: $widthMM) {
            ForEach(IncisionGeometry.widthsMM, id: \.self) { width in
                Text(IncisionGeometry.shortLabel(widthMM: width)).tag(width)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("incision-width-picker")
    }
}
