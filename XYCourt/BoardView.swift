import SwiftUI

struct BoardView: View {
    let session: PlaySession
    @AppStorage("sampleStep") private var selected = 0

    @State private var theme: BoardTheme = .light
    @State private var accent: BoardAccent = .red

    @State private var editing = false
    @State private var speed = 1.0
    @State private var showingInfo = false
    @State private var showingJournal = false
    @State private var contextPlayer: Int?
    @State private var workingSession: PlaySession?
    @State private var workingIndex = 0
    @State private var boardGeneration = 0
    @State private var showingNewBoardConfirmation = false
    @State private var showingRemoveStepConfirmation = false
    @State private var boardError: String?

    private var palette: BoardPalette { BoardPalette(theme: theme, accent: accent) }
    private var activeSession: PlaySession { workingSession ?? session }
    private var play: Play { activeSession.play }
    private var frames: [Frame] { activeSession.frames }
    private var index: Int { min(max(workingSession == nil ? selected : workingIndex, 0), frames.count - 1) }
    private var setup: SetupDraft? { editing ? activeSession.setupDraft : nil }
    private var courtFrame: Frame {
        if let setup { return setup.frame }
        if pendingStep?.replacementIndex != nil, let inputFrame = activeSession.pendingInputFrame {
            return inputFrame
        }
        return frames[index]
    }
    private var pendingStep: PendingStep? { editing ? activeSession.pendingStep : nil }
    private var draftAction: Action? { pendingStep?.current }
    private var draftMovement: Action? {
        guard let action = draftAction, action.isMovement else { return nil }
        return action
    }
    private var draftTransfer: Action? { draftAction?.isTransfer == true ? draftAction : nil }
    private var confirmedActions: [Action] {
        guard index > 0 else { return [] }
        return play.actions[index - 1].members
    }
    private var canStartAction: Bool {
        editing && play.confirmed && index == frames.count - 1 && draftAction == nil
    }

    private var label: String {
        guard index > 0 else { return play.confirmed ? "Выход на площадку" : "Пустая доска" }
        let actions = play.actions[index - 1].members
        guard actions.count == 1 else { return "Групповое действие" }
        return actionTitle(actions[0])
    }

    private func actionTitle(_ action: Action) -> String {
        switch action.type {
        case .pass: return "Передача"
        case .handoff: return "Хэндоф"
        case .move: return "Движение"
        case .dribble: return "Дриблинг"
        case .screen: return "Заслон"
        }
    }

    private var brandTitle: some View {
        HStack(spacing: 6) {
            Image(decorative: "BrandIcon")
                .resizable()
                .frame(width: 24, height: 24)
                .clipShape(.rect(cornerRadius: 5))
            Text("XYCourt").font(BoardStyle.title)
        }
        .fixedSize()
    }

    var body: some View {
        VStack(spacing: BoardStyle.inset) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    brandTitle
                    Spacer(minLength: BoardStyle.inset)
                    headerCommands
                }
                VStack(alignment: .leading, spacing: 0) {
                    brandTitle
                    headerCommands
                }
            }
            HStack {
                Text(play.name).font(BoardStyle.title)
                Spacer(minLength: 0)
                if editing {
                    iconButton("xmark", "Выйти из редактора") { editing = false }
                        .disabled(pendingStep != nil)
                }
                iconButton("list.bullet", showingJournal ? "Закрыть журнал" : "Журнал") {
                    toggleJournal()
                }
                .disabled(!play.confirmed || pendingStep != nil)
            }
            Rectangle().fill(palette.separator).frame(height: 1)
            CourtView(frame: courtFrame, palette: palette, editing: editing, contextOpen: contextPlayer != nil,
                      placement: setup.map { _ in
                          CourtView.Placement(onPlace: { workingSession?.place($0, at: $1) },
                                              onAssignBall: { workingSession?.assignBall(to: $0) })
                      }, draftMovement: draftMovement, draftTransfer: draftTransfer,
                      queuedActions: pendingStep?.queued ?? [],
                      confirmedActions: pendingStep == nil ? confirmedActions : [],
                      onMovement: canStartAction ? draftMovementByPlayer : nil,
                      onTransferRecipient: chooseTransferRecipient,
                      onRouteEdit: { reviseMovement(path: $0) }) { contextPlayer = $0 }
                .id(index)
                .id(editing)
                .id(setup != nil)
                .id(boardGeneration)
                .accessibilityHidden(showingJournal)
                .overlay(alignment: .trailing) {
                    if showingJournal {
                        GeometryReader { geometry in
                            ZStack(alignment: .trailing) {
                                Color.black.opacity(0.24)
                                    .onTapGesture { toggleJournal() }
                                    .accessibilityHidden(true)
                                journal
                                    .frame(width: geometry.size.width * 0.86)
                                    .transition(.move(edge: .trailing))
                            }
                        }
                        .clipped()
                    }
                }
                .overlay(alignment: .top) {
                    if draftMovement != nil {
                        Text("Тяни линию для изгиба, фишку — для переноса конца")
                            .font(BoardStyle.caption)
                            .multilineTextAlignment(.center)
                            .padding(6)
                            .foregroundStyle(palette.background)
                            .background(palette.ink)
                            .padding(.top, 6)
                            .allowsHitTesting(false)
                    }
                }
            if let setup {
                setupControls(setup)
            } else {
                timeline
                if let pendingStep {
                    actionControls(pendingStep)
                } else {
                    controls
                }
            }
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
        .alert("Создать новую комбинацию?", isPresented: $showingNewBoardConfirmation) {
            Button("Отмена", role: .cancel) {}
            Button("Создать", role: .destructive, action: createBoard)
        } message: {
            Text("Текущая рабочая доска будет закрыта.")
        }
        .alert("Удалить последний шаг?", isPresented: $showingRemoveStepConfirmation) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive, action: removeLastStep)
        } message: {
            Text(confirmedActions.count > 1
                 ? "Группа будет удалена целиком. Доска вернётся к предыдущему шагу."
                 : "Доска вернётся к предыдущему шагу.")
        }
        .alert("Не удалось обновить доску", isPresented: Binding(
            get: { boardError != nil }, set: { if !$0 { boardError = nil } }
        )) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text(boardError ?? "")
        }
    }

    private func toggleJournal() {
        withAnimation(.easeInOut(duration: 0.2)) { showingJournal.toggle() }
    }

    private var journal: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Действия").font(BoardStyle.title).accessibilityAddTraits(.isHeader)
                Spacer()
                iconButton("xmark", "Закрыть панель действий", action: toggleJournal)
            }
            .padding(.leading, BoardStyle.inset)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        journalRow(0, members: [])
                        ForEach(play.actions.indices, id: \.self) { offset in
                            journalRow(offset + 1, members: play.actions[offset].members)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(index, anchor: .center) }
                .onChange(of: index) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
            if editing && activeSession.canChangeLastStep(at: index) {
                journalEditingCommands
            }
        }
        .background(palette.background)
        .accessibilityAction(.escape) { toggleJournal() }
    }

    private var journalEditingCommands: some View {
        VStack(spacing: 0) {
            Divider()
            if confirmedActions.count > 1 {
                Menu {
                    ForEach(confirmedActions, id: \.player) { action in
                        Button(journalDescription(action)) { beginLastStepEdit(player: action.player) }
                    }
                } label: {
                    journalCommandLabel("Изменить действие", symbol: "pencil")
                }
            } else if let action = confirmedActions.first {
                Button {
                    beginLastStepEdit(player: action.player)
                } label: {
                    journalCommandLabel("Изменить действие", symbol: "pencil")
                }
            }
            Button(role: .destructive) {
                showingRemoveStepConfirmation = true
            } label: {
                journalCommandLabel("Удалить шаг", symbol: "trash")
                    .foregroundStyle(palette.strongAccent)
            }
        }
        .buttonStyle(.plain)
        .background(palette.background)
    }

    private func journalCommandLabel(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(BoardStyle.caption)
            .frame(maxWidth: .infinity, minHeight: BoardStyle.touchSize, alignment: .leading)
            .padding(.horizontal, BoardStyle.inset)
            .contentShape(Rectangle())
    }

    private func journalRow(_ frameIndex: Int, members: [Action]) -> some View {
        let isSelected = frameIndex == index
        return Button {
            selectFrame(frameIndex)
        } label: {
            HStack(alignment: .top, spacing: BoardStyle.inset) {
                Text((frameIndex + 1).formatted(.number.precision(.integerLength(2...))))
                    .font(BoardStyle.caption)
                    .foregroundStyle(palette.strongAccent)
                VStack(alignment: .leading, spacing: 4) {
                    if let action = members.first, members.count == 1 {
                        Text(journalDescription(action))
                    } else {
                        Text(members.isEmpty ? "Выход на площадку" : "Групповое действие")
                            .font(BoardStyle.title)
                        ForEach(members, id: \.player) { action in
                            Text(journalDescription(action)).font(BoardStyle.caption)
                        }
                    }
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark").foregroundStyle(palette.strongAccent)
                        .accessibilityHidden(true)
                }
            }
            .padding(BoardStyle.inset)
            .frame(minHeight: BoardStyle.touchSize)
            .background(isSelected ? palette.surface : palette.background)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { palette.separator.frame(height: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .id(frameIndex)
    }

    private func journalDescription(_ action: Action) -> String {
        let description = "№\(action.player) \(actionTitle(action))"
        return action.to.map { "\(description) → №\($0)" } ?? description
    }

    private var timeline: some View {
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
                Slider(value: Binding(get: { Double(index) }, set: { selectFrame(Int($0)) }),
                       in: 0...Double(frames.count - 1), step: 1)
                    .frame(minHeight: BoardStyle.touchSize)
                    .accessibilityLabel("Шаг комбинации")
                    .accessibilityValue("\(index + 1) из \(frames.count)")
                    .disabled(pendingStep != nil)
            }
        }
    }

    private func selectFrame(_ frameIndex: Int) {
        if workingSession == nil {
            selected = frameIndex
        } else {
            workingIndex = frameIndex
        }
    }

    private func enterEditor() {
        showingJournal = false
        selectFrame(frames.count - 1)
        editing = true
    }

    private func beginLastStepEdit(player: Int) {
        do {
            var candidate = activeSession
            try candidate.beginLastStepEdit(at: index, player: player)
            workingIndex = index
            workingSession = candidate
            contextPlayer = nil
            toggleJournal()
        } catch {
            boardError = "Для правки выбери действие в последнем шаге."
        }
    }

    private func removeLastStep() {
        do {
            var candidate = activeSession
            try candidate.removeLastStep(at: index)
            workingIndex = candidate.frames.count - 1
            workingSession = candidate
        } catch {
            boardError = "Для удаления выбери последний шаг."
        }
    }

    private func draftMovementByPlayer(_ player: Int, _ path: [Position]) {
        guard canStartAction, activeSession.canStartAction(by: player) else { return }
        do {
            var candidate = activeSession
            try candidate.draftMovement(by: player, along: path)
            workingIndex = index
            workingSession = candidate
        } catch {
            boardError = "Путь не подходит для этого шага. Попробуй другой путь или вернись к предыдущему действию."
        }
    }

    private func beginTransfer(by player: Int, type: Action.Kind = .pass) {
        guard canStartAction, activeSession.canStartAction(by: player) else { return }
        contextPlayer = nil
        do {
            var candidate = activeSession
            try candidate.beginTransfer(by: player, type: type)
            workingIndex = index
            workingSession = candidate
        } catch {
            boardError = "Не удалось начать передачу. Выбери игрока с мячом."
        }
    }

    private func chooseTransferRecipient(_ player: Int) {
        do {
            try workingSession?.chooseTransferRecipient(player)
        } catch {
            boardError = "Не удалось выбрать получателя. Коснись другого игрока."
        }
    }

    private func reviseMovement(path: [Position]? = nil, type: Action.Kind? = nil) {
        do {
            try workingSession?.reviseMovement(path: path, type: type)
        } catch {
            boardError = "Не удалось изменить траекторию. Предыдущий путь остался в черновике."
        }
    }

    private func actionControls(_ draft: PendingStep) -> some View {
        VStack(spacing: 0) {
            if let action = draft.current {
                actionDetails(action)
            } else {
                Text("Выбери другого игрока")
                    .frame(minHeight: BoardStyle.touchSize)
            }
            HStack(spacing: 0) {
                let cancelLabel = if draft.replacementIndex != nil { "Отменить правку" }
                    else if draft.count > 1 || draft.current == nil { "Отменить шаг" }
                    else { "Отменить действие" }
                iconButton("xmark", cancelLabel) {
                    workingSession?.cancelPendingStep()
                }
                if draft.current == nil {
                    iconButton("chevron.left", "Назад") { workingSession?.returnToPreviousAction() }
                }
                if draft.replacementIndex == nil {
                    Button {
                        workingSession?.addParallelAction()
                    } label: {
                        Text("Параллельное действие")
                            .frame(maxWidth: .infinity, minHeight: BoardStyle.touchSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(draft.canAddParallel ? 1 : 0.4)
                    .disabled(!draft.canAddParallel)
                } else {
                    Text("Правка последнего шага")
                        .frame(maxWidth: .infinity)
                }

                Button {
                    do {
                        try workingSession?.confirmPendingStep()
                        workingIndex = frames.count - 1
                    } catch {
                        boardError = "Шаг остался в черновике. Проверь детали или отмени шаг."
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                        if !draft.queued.isEmpty {
                            Text("\(draft.count)")
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(minWidth: BoardStyle.touchSize, minHeight: BoardStyle.touchSize)
                    .background(draft.canConfirm ? palette.strongAccent : palette.surface)
                    .foregroundStyle(draft.canConfirm ? palette.background : palette.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(draft.replacementIndex != nil ? "Подтвердить правку"
                                    : draft.count > 1 ? "Подтвердить группу" : "Подтвердить действие")
                .accessibilityValue(draft.queued.isEmpty ? "" : "Действий: \(draft.count)")
                .disabled(!draft.canConfirm)
            }
        }
        .font(BoardStyle.caption)
    }

    private func actionDetails(_ action: Action) -> some View {
        HStack(spacing: 0) {
            if action.isTransfer {
                Text(action.to.map { "№\(action.player) → №\($0) · \(action.type == .handoff ? "Хэндоф" : "Передача")" } ?? "Выбери получателя")
                    .foregroundStyle(palette.strongAccent)
            } else if action.type == .dribble {
                Text("№\(action.player) · Дриблинг")
                    .foregroundStyle(palette.strongAccent)
            } else {
                movementChoice("Движение", type: .move, selected: action.type == .move)
                movementChoice("Заслон", type: .screen, selected: action.type == .screen)
            }
        }
        .frame(minHeight: BoardStyle.touchSize)
    }

    private func movementChoice(_ title: String, type: Action.Kind, selected: Bool) -> some View {
        Button { reviseMovement(type: type) } label: {
            Text(title)
                .font(BoardStyle.caption)
                .padding(.horizontal, BoardStyle.inset)
                .frame(minWidth: BoardStyle.touchSize, minHeight: BoardStyle.touchSize)
                .background(selected ? palette.surface : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func setupControls(_ setup: SetupDraft) -> some View {
        let count = setup.frame.players.count
        return VStack(alignment: .leading, spacing: BoardStyle.inset) {
            Text("Расстановка")
                .foregroundStyle(palette.strongAccent)
            Text(setupHint(setup))
            HStack(spacing: BoardStyle.inset) {
                Text("На площадке \(count) / \(SetupDraft.playerNumbers.count)")
                Spacer(minLength: 0)
                Button {
                    do {
                        try workingSession?.confirmSetup()
                    } catch {
                        boardError = "Проверь позиции пяти игроков и владельца мяча."
                    }
                } label: {
                    Text("Подтвердить")
                        .padding(.horizontal, BoardStyle.inset * 1.5)
                        .frame(minHeight: BoardStyle.touchSize)
                        .foregroundStyle(setup.canConfirm ? palette.background : palette.ink)
                        .background(setup.canConfirm ? palette.strongAccent : palette.surface)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!setup.canConfirm)
            }
        }
        .font(BoardStyle.caption)
    }

    private func setupHint(_ setup: SetupDraft) -> String {
        if setup.frame.players.count < SetupDraft.playerNumbers.count {
            return "Перетащи либо выбери номер и точку"
        }
        return setup.canConfirm ? "Подтверди выход на площадку" : "Коснись игрока, чтобы дать мяч"
    }

    private func requestNewBoard() {
        let draft = workingSession?.setupDraft
        if workingSession?.play.confirmed == true || draft?.frame.players.isEmpty == false {
            showingNewBoardConfirmation = true
        } else {
            createBoard()
        }
    }

    private func createBoard() {
        showingJournal = false
        do {
            workingSession = try PlaySession.newBoard(court: session.play.court)
            workingIndex = 0
            boardGeneration += 1
            contextPlayer = nil
            editing = true
        } catch {
            boardError = "Проверь параметры площадки."
        }
    }

    private func playerContext(_ id: Int) -> some View {
        let hasBall = courtFrame.owner == id
        return ZStack(alignment: .bottom) {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture { contextPlayer = nil }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: BoardStyle.inset) {
                    Text("№\(id) · \(hasBall ? "с мячом" : "без мяча")")
                        .font(BoardStyle.title)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    iconButton("xmark", "Закрыть действия игрока") { contextPlayer = nil }
                }
                if setup != nil && !hasBall {
                    Button {
                        workingSession?.assignBall(to: id)
                        contextPlayer = nil
                    } label: {
                        Label("Дать мяч", systemImage: "basketball")
                            .frame(maxWidth: .infinity, minHeight: BoardStyle.touchSize, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else if hasBall && canStartAction {
                    Button {
                        beginTransfer(by: id)
                    } label: {
                        Label("Передача", systemImage: "arrow.right")
                            .frame(maxWidth: .infinity, minHeight: BoardStyle.touchSize, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button {
                        beginTransfer(by: id, type: .handoff)
                    } label: {
                        Label("Хэндоф · до \(Int(Frame.handoffRadius)) м", systemImage: "line.diagonal")
                            .frame(maxWidth: .infinity, minHeight: BoardStyle.touchSize, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(courtFrame.recipients(for: Action(type: .handoff, player: id, path: nil, to: nil),
                                                    alongside: pendingStep?.queued ?? []).isEmpty)
                }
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
            iconButton("plus", "Новая комбинация", action: requestNewBoard)
            Group {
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
                Button(action: enterEditor) {
                    Label("Изменить", systemImage: "pencil")
                        .font(BoardStyle.caption)
                        .frame(minHeight: BoardStyle.touchSize)
                }
                .buttonStyle(.plain)
                Spacer(minLength: BoardStyle.inset)
                iconButton("backward.end", "В начало") { selectFrame(0) }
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
