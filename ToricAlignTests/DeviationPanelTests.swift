import SwiftUI
import XCTest
@testable import ToricAlign

/// O painel do resultado pós-operatório tem de mostrar todos os números, em
/// qualquer iPhone. Ele já escondeu o desvio da marca manual atrás de
/// reticências ("Marca manual 101.0° → desvio…").
///
/// O texto escondido continua inteiro na acessibilidade, então o teste olha a
/// imagem: dois resultados que só diferem num número têm de sair diferentes.
@MainActor
final class DeviationPanelTests: XCTestCase {
    private struct Screen {
        let name: String
        let size: CGSize
        var typeSize: DynamicTypeSize = .large
    }

    /// O que sobra para o painel ao lado do formulário de 400 pt, já sem as
    /// margens do aparelho, a barra do título e a barra de baixo.
    private let screens = [
        Screen(name: "iPhone 17 Pro", size: CGSize(width: 349, height: 304)),
        Screen(name: "iPhone 12 Pro", size: CGSize(width: 349, height: 291)),
        Screen(name: "iPhone SE", size: CGSize(width: 266, height: 300)),
        Screen(name: "iPhone 12 Pro, letra grande", size: CGSize(width: 349, height: 291),
               typeSize: .accessibility1),
    ]

    func testTheManualMarkDeviationIsNeverHidden() throws {
        // Alvo e marca mudam menos que o arredondamento: na tela, só o desvio
        // da marca manual muda, de -4.0° para -4.1°.
        let shown = DeviationPanel(targetAxisDeg: 105, finalAxisDeg: 107.5,
                                   manualAxisDeg: 101, residualCylinderD: 0.5)
        let changed = DeviationPanel(targetAxisDeg: 105.04, finalAxisDeg: 107.5,
                                     manualAxisDeg: 100.96, residualCylinderD: 0.5)
        for screen in screens {
            XCTAssertNotEqual(try picture(of: shown, on: screen), try picture(of: changed, on: screen),
                              "desvio da marca manual escondido: \(screen.name)")
        }
    }

    func testTheResidualCylinderIsNeverHidden() throws {
        let shown = DeviationPanel(targetAxisDeg: 105, finalAxisDeg: 107.5,
                                   manualAxisDeg: 101, residualCylinderD: 0.25)
        let changed = DeviationPanel(targetAxisDeg: 105, finalAxisDeg: 107.5,
                                     manualAxisDeg: 101, residualCylinderD: 0.5)
        for screen in screens {
            XCTAssertNotEqual(try picture(of: shown, on: screen), try picture(of: changed, on: screen),
                              "cilindro residual escondido: \(screen.name)")
        }
    }

    /// Sem isto, uma foto que saísse sempre diferente aprovaria os outros testes.
    func testTheSamePanelAlwaysGivesTheSamePicture() throws {
        let panel = DeviationPanel(targetAxisDeg: 105, finalAxisDeg: 107.5,
                                   manualAxisDeg: 101, residualCylinderD: 0.5)
        for screen in screens {
            XCTAssertEqual(try picture(of: panel, on: screen), try picture(of: panel, on: screen), screen.name)
        }
    }

    // MARK: apoio

    /// Foto do painel no tamanho da tela. Se ele rola, a foto é do fim, onde
    /// ficam a marca manual e o cilindro.
    private func picture(of panel: DeviationPanel, on screen: Screen) throws -> Data {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: screen.size)
        let host = UIHostingController(rootView: panel
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .environment(\.dynamicTypeSize, screen.typeSize)
            .environment(\.colorScheme, .dark))
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        if let scroll = Self.scrollView(in: host.view) {
            scroll.showsVerticalScrollIndicator = false
            let bottom = max(0, scroll.contentSize.height - scroll.bounds.height)
            scroll.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
            window.layoutIfNeeded()
        }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
        }
        let data = try XCTUnwrap(image.pngData())
        let attachment = XCTAttachment(image: image)
        attachment.name = screen.name
        attachment.lifetime = .keepAlways
        add(attachment)
        return data
    }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap(scrollView(in:)).first
    }
}
