import SwiftUI

struct BoardView: View {
    let session: PlaySession
    @AppStorage("sampleStep") private var selected = 0

    @State private var theme: BoardTheme = .light
    @State private var accent: BoardAccent = .red

    private var palette: BoardPalette { BoardPalette(theme: theme, accent: accent) }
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
        VStack(spacing: BoardStyle.inset) {
            HStack(spacing: BoardStyle.inset) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: BoardStyle.inset) {
                        Text("XYCourt").font(BoardStyle.title)
                        Text(play.name)
                    }
                    Text(play.name).lineLimit(2)
                }
                Spacer(minLength: 0)
                appearanceMenu
            }
            Rectangle().fill(palette.separator).frame(height: 1)
            CourtView(frame: frames[index], palette: palette)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(label)
                    Spacer(minLength: BoardStyle.inset)
                    Text("\(index + 1) / \(frames.count)")
                        .foregroundStyle(palette.strongAccent)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .font(BoardStyle.caption)
                if frames.count > 1 {
                    Slider(value: Binding(get: { Double(index) }, set: { selected = Int($0) }),
                           in: 0...Double(frames.count - 1), step: 1)
                        .frame(minHeight: BoardStyle.touchSize)
                        .accessibilityLabel("Шаг комбинации")
                        .accessibilityValue("\(index + 1) из \(frames.count)")
                }
            }
        }
        .font(BoardStyle.text)
        .foregroundStyle(palette.ink)
        .padding(.horizontal, BoardStyle.inset)
        .padding(.bottom, BoardStyle.inset)
        .background(palette.background.ignoresSafeArea())
        .tint(palette.highlight)
        .preferredColorScheme(theme.colorScheme)
    }

    private var appearanceMenu: some View {
        Menu {
            Picker("Тема", selection: $theme) {
                ForEach(BoardTheme.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Акцент", selection: $accent) {
                ForEach(BoardAccent.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 18))
                .foregroundStyle(palette.strongAccent)
                .frame(width: BoardStyle.touchSize, height: BoardStyle.touchSize)
                .background(palette.surface)
        }
        .accessibilityLabel("Оформление")
        .accessibilityValue("\(theme.rawValue), \(accent.rawValue)")
    }
}
