import SwiftUI

/// Hosts the UIKit/PencilKit canvas. SwiftUI re-runs `updateUIViewController`
/// whenever the model publishes, and the canvas diffs its card views.
@MainActor
struct CanvasRepresentable: UIViewControllerRepresentable {
    @ObservedObject var model: BoardModel

    func makeUIViewController(context: Context) -> CanvasViewController {
        let vc = CanvasViewController(model: model)
        model.canvas = vc
        return vc
    }

    func updateUIViewController(_ vc: CanvasViewController, context: Context) {
        vc.sync()
    }
}
