import SwiftUI

/// Olho sintético desenhado proceduralmente — usado apenas no simulador para
/// testar captura, marcação e registro sem câmera real. Possui "vasos"
/// assimétricos para que o alinhamento rotacional seja visualmente testável.
struct SyntheticEyeView: View {
    var rotationDeg: Double = 0
    var zoom: CGFloat = 1
    /// Olho fora do centro do campo, em fração do lado menor da tela com
    /// zoom de 1× — para testar o rastreio do limbo. O campo do microscópio
    /// não se move.
    var eyeOffset: CGSize = .zero
    /// Raio da pupila ÷ raio do limbo. Dilatada para a cirurgia passa de 0,6.
    var pupilShare: Double = Self.undilatedPupilShare
    /// Quanto o olho está inclinado, no sentido de 45° da tela: é para esse lado que o
    /// limbo encolhe, e é o 0° e o 90° que mais mudam de ângulo.
    var tiltDeg: Double = 0

    nonisolated static let undilatedPupilShare = 0.38
    nonisolated static let dilatedPupilShare = 0.7

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let shortSide = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let limbusR = shortSide * 0.32 * zoom

            Canvas { ctx, _ in
                // Campo circular do microscópio (vinheta do MicroREC). O zoom é
                // digital, então amplia o campo junto com o olho: a 1,5× a
                // vinheta sai da tela, como no aparelho.
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
                let fieldR = shortSide * 0.48 * zoom
                ctx.fill(Path(ellipseIn: CGRect(x: center.x - fieldR, y: center.y - fieldR,
                                                width: fieldR * 2, height: fieldR * 2)),
                         with: .color(Color(red: 0.93, green: 0.86, blue: 0.84)))

                // O zoom digital amplia tudo a partir do centro: o olho fora do
                // centro fica mais longe dele na mesma proporção, como no
                // aparelho. Sem isso a bancada mostraria o overlay saindo do
                // olho a cada passo do zoom, o contrário do que acontece lá.
                ctx.translateBy(x: center.x + eyeOffset.width * shortSide * zoom,
                                y: center.y + eyeOffset.height * shortSide * zoom)
                ctx.concatenate(Self.tilted(byDeg: tiltDeg))
                // Sinal negativo: rotationDeg positivo = anti-horário na tela,
                // mesma convenção anatômica do overlay e do registro.
                ctx.rotate(by: .degrees(-rotationDeg))

                // Vasos conjuntivais assimétricos (marcos de registro).
                let vessels: [(Double, Double, Double)] = [
                    (15, 1.05, 1.45), (48, 1.02, 1.38), (170, 1.08, 1.5),
                    (205, 1.03, 1.35), (298, 1.06, 1.42),
                ]
                for (angle, r0, r1) in vessels {
                    var path = Path()
                    let a = Angle.degrees(angle).radians
                    let start = CGPoint(x: cos(a) * limbusR * r0, y: -sin(a) * limbusR * r0)
                    let end = CGPoint(x: cos(a + 0.18) * limbusR * r1,
                                      y: -sin(a + 0.18) * limbusR * r1)
                    let mid = CGPoint(x: cos(a + 0.05) * limbusR * (r0 + r1) / 2,
                                      y: -sin(a - 0.06) * limbusR * (r0 + r1) / 2)
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: mid)
                    ctx.stroke(path, with: .color(Color(red: 0.75, green: 0.15, blue: 0.12)),
                               lineWidth: max(1.5, limbusR * 0.015))
                }

                // Íris com textura radial.
                let irisGradient = Gradient(colors: [
                    Color(red: 0.35, green: 0.25, blue: 0.13),
                    Color(red: 0.55, green: 0.38, blue: 0.18),
                ])
                ctx.fill(Path(ellipseIn: CGRect(x: -limbusR, y: -limbusR,
                                                width: limbusR * 2, height: limbusR * 2)),
                         with: .radialGradient(irisGradient, center: .zero,
                                               startRadius: 0, endRadius: limbusR))
                for i in 0..<72 {
                    let a = Double(i) * 5 * .pi / 180
                    let jitter = (i % 7 == 0) ? 0.82 : 0.9
                    var path = Path()
                    path.move(to: CGPoint(x: cos(a) * limbusR * 0.42, y: -sin(a) * limbusR * 0.42))
                    path.addLine(to: CGPoint(x: cos(a) * limbusR * jitter,
                                             y: -sin(a) * limbusR * jitter))
                    ctx.stroke(path, with: .color(.black.opacity(i % 3 == 0 ? 0.25 : 0.12)),
                               lineWidth: 1)
                }

                // Cripta marcada (marco de íris) às 7 horas.
                let cryptA = Angle.degrees(215).radians
                ctx.fill(Path(ellipseIn: CGRect(x: cos(cryptA) * limbusR * 0.66 - limbusR * 0.05,
                                                y: -sin(cryptA) * limbusR * 0.66 - limbusR * 0.05,
                                                width: limbusR * 0.1, height: limbusR * 0.12)),
                         with: .color(.black.opacity(0.55)))

                // Pupila e reflexo.
                let pupilR = limbusR * pupilShare
                ctx.fill(Path(ellipseIn: CGRect(x: -pupilR, y: -pupilR,
                                                width: pupilR * 2, height: pupilR * 2)),
                         with: .color(.black))
                ctx.fill(Path(ellipseIn: CGRect(x: -limbusR * 0.18, y: -limbusR * 0.3,
                                                width: limbusR * 0.12, height: limbusR * 0.12)),
                         with: .color(.white.opacity(0.9)))
            }
        }
        .background(Color.black)
    }

    /// Renderiza o olho sintético como UIImage (captura simulada).
    @MainActor
    static func renderImage(size: CGSize = CGSize(width: 1920, height: 1080),
                            rotationDeg: Double = 0,
                            zoom: CGFloat = 1,
                            eyeOffset: CGSize = .zero,
                            pupilShare: Double = undilatedPupilShare,
                            tiltDeg: Double = 0) -> UIImage? {
        let renderer = ImageRenderer(content:
            SyntheticEyeView(rotationDeg: rotationDeg, zoom: zoom, eyeOffset: eyeOffset,
                             pupilShare: pupilShare, tiltDeg: tiltDeg)
                .frame(width: size.width, height: size.height)
        )
        renderer.scale = 1
        return renderer.uiImage
    }
}

extension SyntheticEyeView {
    /// Controle "Olho" do simulador: um número só move o olho na diagonal
    /// (mais na horizontal que na vertical), para o rastreio ter o que seguir.
    static let benchShiftRange = -0.15...0.15
    /// Controle "Pupila" do simulador: da fechada à mais dilatada.
    static let benchPupilRange = 0.3...0.8
    /// Controle "Inclin." do simulador.
    static let benchTiltRange = 0.0...20.0
    private static let benchVerticalShare = 0.4

    /// Encolhe a imagem no sentido de 45° (com o y para baixo), como se vê um disco
    /// inclinado.
    nonisolated static func tilted(byDeg degrees: Double) -> CGAffineTransform {
        let short = cos(degrees * .pi / 180)
        return CGAffineTransform(a: (1 + short) / 2, b: (1 - short) / 2,
                                 c: (1 - short) / 2, d: (1 + short) / 2, tx: 0, ty: 0)
    }

    static func benchOffset(shift: Double) -> CGSize {
        CGSize(width: shift, height: shift * benchVerticalShare)
    }
}
