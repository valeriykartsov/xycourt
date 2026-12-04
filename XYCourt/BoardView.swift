import SwiftUI

struct BoardView: View {
    let session: PlaySession
    @AppStorage("sampleStep") private var selected = 0

    @State private var theme: BoardTheme = .light
    @State private var accent: BoardAccent = .red

    @State private var editing = false
    @State private var speed = 1.0
    @State private var showingInfo = false
    @State private var contextPlayer: Int?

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
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    Text("XYCourt").font(BoardStyle.title).fixedSize()
                    Spacer(minLength: BoardStyle.inset)
                    headerCommands
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("XYCourt").font(BoardStyle.title)
                    headerCommands
                }
            }
            HStack {
                Text(play.name).font(BoardStyle.title)
                Spacer(minLength: 0)
                if editing {
                    iconButton("xmark", "Выйти из редактора") { editing = false }
                }
                iconButton("list.bullet", "Журнал") {}.disabled(true)
            }
            Rectangle().fill(palette.separator).frame(height: 1)
            CourtView(frame: frames[index], palette: palette, editing: editing,
                      contextOpen: contextPlayer != nil) { contextPlayer = $0 }
                .id(index)
                .id(editing)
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
            controls
        }
        .font(BoardStyle.text)
        .foregroundStyle(palette.ink)
        .padding(.horizontal, BoardStyle.inset)
        .padding(.bottom, BoardStyle.inset)
        .background(palette.background.ignoresSafeArea())
        .accessibilityHidden(contextPlayer != nil)
        .overlay {
            if let contextPlayer {
                playerContext(contextPlayer)
            }
        }
        .tint(palette.highlight)
        .preferredColorScheme(theme.colorScheme)
        .onChange(of: index) { contextPlayer = nil }
        .onChange(of: editing) { contextPlayer = nil }
    }

    private func playerContext(_ id: Int) -> some View {
        let possession = frames[index].owner == id ? "с мячом" : "без мяча"
        return ZStack(alignment: .bottom) {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture { contextPlayer = nil }
                .accessibilityHidden(true)

            HStack(spacing: BoardStyle.inset) {
                Text("№\(id) · \(possession)")
                    .font(BoardStyle.title)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                iconButton("xmark", "Закрыть действия игрока") { contextPlayer = nil }
            }
            .padding(.horizontal, BoardStyle.inset)
            .foregroundStyle(palette.ink)
            .background(palette.background)
            .overlay(alignment: .top) {
                Rectangle().fill(palette.separator).frame(height: 1)
            }
            .accessibilityAction(.escape) { contextPlayer = nil }
        }
    }

    private var headerCommands: some View {
        HStack(spacing: 0) {
            Group {
                iconButton("plus", "Новая комбинация") {}
                iconButton("plus.square.on.square", "Копировать") {}
                iconButton("trash", "Удалить комбинацию") {}
                iconButton("square.and.arrow.down", "Сохранить") {}
            }
            .disabled(true)
            boardMenu
        }
        .fixedSize()
    }

    private var controls: some View {
        HStack(spacing: 0) {
            if editing {
                iconButton("arrow.uturn.backward", "Отменить") {}.disabled(true)
                iconButton("arrow.uturn.forward", "Повторить") {}.disabled(true)
                Spacer(minLength: BoardStyle.inset)
                Text("Один шаг").font(BoardStyle.caption)
            } else {
                Button {
                    editing = true
                } label: {
                    Label("Изменить", systemImage: "pencil")
                        .font(BoardStyle.caption)
                        .frame(minHeight: BoardStyle.touchSize)
                }
                .buttonStyle(.plain)
                Spacer(minLength: BoardStyle.inset)
                iconButton("backward.end", "В начало") { selected = 0 }
                    .disabled(index == 0)
                Menu {
                    Picker("Скорость", selection: $speed) {
                        ForEach([0.5, 1, 1.5, 2], id: \.self) { rate in
                            Text(speedLabel(rate)).tag(rate)
                        }
                    }
                } label: {
                    Text(speedLabel(speed))
                        .font(BoardStyle.caption)
                        .frame(minWidth: BoardStyle.touchSize, minHeight: BoardStyle.touchSize)
                }
                .accessibilityLabel("Скорость")
                .accessibilityValue(speedLabel(speed))
            }

            iconButton("play.fill", editing ? "Воспроизвести шаг" : "Воспроизвести комбинацию") {}
                .foregroundStyle(palette.strongAccent)
                .background(palette.surface)
                .disabled(true)
        }
    }

    private func speedLabel(_ rate: Double) -> String {
        rate.formatted() + "×"
    }

    private func iconButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { controlIcon(symbol) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }

    private func controlIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17))
            .frame(width: BoardStyle.touchSize, height: BoardStyle.touchSize)
            .contentShape(Rectangle())
    }

    private var boardMenu: some View {
        Menu {
            Button("Плейбук", systemImage: "book") {}.disabled(true)
            Button("Экспорт", systemImage: "square.and.arrow.up") {}.disabled(true)
            Picker("Акцент", selection: $accent) {
                ForEach(BoardAccent.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Тема", selection: $theme) {
                ForEach(BoardTheme.allCases) { Text($0.rawValue).tag($0) }
            }
            Button("О программе", systemImage: "info.circle") { showingInfo = true }
        } label: {
            controlIcon("line.3.horizontal")
                .foregroundStyle(palette.strongAccent)
                .background(palette.surface)
        }
        .accessibilityLabel("Меню")
        .alert("XYCourt", isPresented: $showingInfo) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text("Баскетбольная доска · IBM Plex Mono")
        }
    }
}
