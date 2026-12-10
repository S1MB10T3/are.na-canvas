import SwiftUI

@main
struct ArenaCanvasApp: App {
    @StateObject private var model = BoardModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.slug != nil {
                    BoardScreen(model: model)
                } else {
                    PickerView(model: model)
                }
            }
            .preferredColorScheme(.light)
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { model.save() }
            }
        }
    }
}
