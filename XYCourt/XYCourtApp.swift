import SwiftUI

@main
struct XYCourtApp: App {
    private let sample = Result { try PlaySession(play: BundledPlaySource.load()) }

    var body: some Scene {
        WindowGroup {
            switch sample {
            case .success(let session):
                BoardView(session: session)
            case .failure(let error):
                ContentUnavailableView("Проверь PressBreak.json", systemImage: "doc",
                                       description: Text(String(describing: error)))
            }
        }
    }
}
