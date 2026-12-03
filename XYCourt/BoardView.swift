import SwiftUI

struct BoardView: View {
    let session: PlaySession
    @AppStorage("sampleStep") private var selected = 0

    private var play: Play { session.play }
    private var frames: [Frame] { session.frames }
    private var index: Int { min(max(selected, 0), frames.count - 1) }

    private var label: String {
        guard index > 0 else { return play.confirmed ? "Выход на площадку" : "Пустая доска" }
        let actions = play.actions[index - 1].members
        guard actions.count == 1 else { return "Групповое действие" }
        switch actions[0].type {
        case .pass: return "Передача"
        case .handoff: return "Хэндоф"
        case .move: return "Движение"
        case .dribble: return "Дриблинг"
        case .screen: return "Заслон"
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("XYCourt").bold()
                Spacer()
                Text(play.name)
            }
            .padding(.horizontal, 6)
            Divider()
            CourtView(frame: frames[index])
            HStack {
                Text(label)
                Spacer()
                Text("\(index + 1) / \(frames.count)")
            }
            if frames.count > 1 {
                Slider(value: Binding(get: { Double(index) }, set: { selected = Int($0) }),
                       in: 0...Double(frames.count - 1), step: 1)
                    .accessibilityLabel("Шаг комбинации")
            }
        }
        .font(.system(.subheadline, design: .monospaced))
        .padding(6)
        .tint(Color(red: 232/255, green: 24/255, blue: 53/255))
    }
}
