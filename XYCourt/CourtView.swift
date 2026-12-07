import SwiftUI

struct CourtView: View {
    let frame: Frame
    let palette: BoardPalette
    let editing: Bool
    let contextOpen: Bool
    var placement: Placement?
    var draftMovement: Action?
    var draftTransfer: Action?
    var queuedActions: [Action] = []
    var confirmedActions: [Action] = []
    var onMovement: ((Int, [Position]) -> Void)?
    var onTransferRecipient: ((Int) -> Void)?
    var onRouteEdit: (([Position]) -> Void)?
    let onPlayerHold: (Int) -> Void

    @State private var selectedPlayer: Int?
    @State private var preview: DragPreview?
    @State private var routePreview: [CGPoint]?
    @State private var traySelection: Int?
    @State private var placementPreview: (player: Int, center: CGPoint)?

    struct Placement {
        let onPlace: (Int, Position) -> Void
        let onAssignBall: (Int) -> Void
    }

    private struct DragPreview {
        let player: Int
        var points: [CGPoint]
    }

    private var recipients: Set<Int> {
        draftTransfer.map { frame.recipients(for: $0, alongside: queuedActions) } ?? []
    }

    private func isQueued(_ player: Int) -> Bool {
        queuedActions.contains { $0.player == player }
    }

    var body: some View {
        GeometryReader { geo in
            let courtHeight = max(0, geo.size.height - (placement == nil ? 0 : BoardStyle.touchSize))
            let unit = min(geo.size.width / 15, courtHeight / 28)
            let width = 15 * unit
            let height = 28 * unit
            let bounds = CGRect(x: (geo.size.width - width) / 2, y: (courtHeight - height) / 2,
                                width: width, height: height)
            let players = displayedPlayers(in: bounds)
            let draftPath = draftMovement?.path?.map { screenPoint($0, in: bounds) }
            let movingPlayer = preview?.player ?? draftMovement?.player
            let visiblePath = routePreview ?? preview?.points ?? draftPath
            let endpoints = if let movingPlayer, let end = visiblePath?.last {
                players.merging([movingPlayer: end]) { _, new in new }
            } else {
                players
            }
            let preparedActions = movingPlayer != nil || draftTransfer != nil || !queuedActions.isEmpty
                ? queuedActions + (draftTransfer.map { [$0] } ?? [])
                : confirmedActions
            let trayPlayers = trayCenters(width: geo.size.width, courtHeight: courtHeight)
            let area = CourtGestureArea(bounds: bounds, players: draftTransfer?.type == .handoff
                                        ? players.filter { recipients.contains($0.key) } : players,
                                        trayPlayers: trayPlayers.filter { players[$0.key] == nil },
                                        route: draftPath.map(CourtRoute.init(points:)))

            ZStack {
                ZStack {
                    dotGrid(unit: unit)
                    markings(unit: unit).stroke(palette.courtLine, lineWidth: 1)
                }
                .opacity(draftTransfer == nil ? 1 : 0.34)
                .frame(width: width, height: height)
                .position(x: bounds.midX, y: bounds.midY)

                if let movingPlayer, let visiblePath {
                    actionLine(visiblePath, type: draftMovement?.type ?? (frame.owner == movingPlayer ? .dribble : .move))
                }
                ForEach(preparedActions, id: \.player) { action in
                    if let path = action.path {
                        actionLine(path.map { screenPoint($0, in: bounds) }, type: action.type)
                    } else if action.isTransfer {
                        transferLine(action, players: endpoints)
                    }
                }

                ForEach(endpoints.keys.sorted(), id: \.self) { id in
                    if let center = endpoints[id], placementPreview?.player != id {
                        player(id)
                            .position(center)
                    }
                }

                ForEach(preparedActions, id: \.player) { action in
                    if action.type == .handoff, let recipient = action.to,
                       let start = endpoints[action.player], let end = endpoints[recipient] {
                        handoffContact(from: start, to: end)
                    }
                }

                if placement != nil {
                    if players.count == SetupDraft.playerNumbers.count {
                        Text(frame.owner.map { "Мяч · №\($0)" } ?? "Мяч · не назначен")
                            .font(BoardStyle.caption)
                            .position(x: geo.size.width / 2, y: courtHeight + BoardStyle.touchSize / 2)
                    } else {
                        ForEach(SetupDraft.playerNumbers, id: \.self) { id in
                            if let center = trayPlayers[id] {
                                trayMarker(id)
                                    .position(center)
                            }
                        }
                    }
                    if let placementPreview {
                        player(placementPreview.player)
                            .position(placementPreview.center)
                            .accessibilityHidden(true)
                    }
                }

                if editing && !contextOpen {
                    CourtTouchSurface(area: area, placingPlayers: placement != nil) { handle($0, in: area) }
                        .id([bounds.minX, bounds.minY, width, height])
                        .id(draftMovement != nil)
                        .id(draftTransfer != nil)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: bounds) {
                preview = nil
                routePreview = nil
                placementPreview = nil
            }
            .onChange(of: draftMovement != nil) { routePreview = nil }
            .onChange(of: contextOpen) {
                if contextOpen {
                    preview = nil
                    routePreview = nil
                    placementPreview = nil
                    traySelection = nil
                }
            }
        }
    }

    private func handle(_ event: CourtGesture.Event, in area: CourtGestureArea) {
        if draftTransfer != nil {
            if case let .tap(id?) = event, recipients.contains(id) {
                onTransferRecipient?(id)
            }
            return
        }
        if let placement {
            handlePlacement(event, in: area, using: placement)
            return
        }
        switch event {
        case let .tap(id):
            selectedPlayer = id.flatMap { isQueued($0) ? nil : $0 }
        case let .hold(id):
            guard !isQueued(id) else { return }
            onPlayerHold(id)
        case let .drag(id, location):
            guard onMovement != nil, !isQueued(id) else { return }
            let point = area.clamped(location)
            if let last = preview?.points.last {
                if hypot(point.x - last.x, point.y - last.y) >= 2 {
                    preview?.points.append(point)
                }
            } else if let start = area.players[id] {
                preview = DragPreview(player: id, points: [start, point])
            }
        case let .drop(id, location):
            defer { preview = nil }
            guard let onMovement, !isQueued(id), let start = frame.players[id],
                  let center = area.players[id] else { return }
            let samples = preview.map { Array($0.points.dropFirst()) } ?? []
            let end = area.clamped(location)
            let points = samples + [end]
            guard points.contains(where: { hypot($0.x - center.x, $0.y - center.y) >= 2 }) else { return }
            var path = [start]
            for sample in points {
                if let position = area.position(at: sample), position != path.last {
                    path.append(position)
                }
            }
            guard path.count >= 2 else { return }
            onMovement(id, path)
        case .clearDrag:
            preview = nil
            routePreview = nil
        case let .editRoute(target, origin, location, finished):
            guard let route = area.route, let original = draftMovement?.path else { return }
            let points = route.dragging(target, from: origin, to: location).map(area.clamped)
            if finished {
                routePreview = nil
                guard location != origin, let end = points.last.flatMap(area.position(at:)) else { return }
                switch target {
                case .endpoint:
                    onRouteEdit?(Array(original.dropLast()) + [end])
                case .bend:
                    guard let start = original.first, let originalEnd = original.last else { return }
                    let interior = points.dropFirst().dropLast().compactMap(area.position(at:))
                    onRouteEdit?([start] + interior + [originalEnd])
                }
            } else {
                routePreview = points
            }
        case .courtTap:
            break
        }
    }

    private func displayedPlayers(in bounds: CGRect) -> [Int: CGPoint] {
        var positions = frame.players
        for action in queuedActions {
            if let end = action.path?.last {
                positions[action.player] = end
            }
        }
        return positions.mapValues { screenPoint($0, in: bounds) }
    }

    private func screenPoint(_ position: Position, in bounds: CGRect) -> CGPoint {
        CGPoint(x: bounds.minX + position.x / 15 * bounds.width,
                y: bounds.minY + position.y / 28 * bounds.height)
    }

    @ViewBuilder
    private func transferLine(_ action: Action, players: [Int: CGPoint]) -> some View {
        if let recipient = action.to, let start = players[action.player], let end = players[recipient] {
            actionLine([start, end], type: action.type)
        }
    }

    private func handoffContact(from start: CGPoint, to end: CGPoint) -> some View {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = hypot(dx, dy)
        let normal = distance > 0 ? CGPoint(x: -dy / distance, y: dx / distance) : CGPoint(x: 0, y: -1)
        let center = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        return Path { path in
            path.move(to: CGPoint(x: center.x - normal.x * 20, y: center.y - normal.y * 20))
            path.addLine(to: CGPoint(x: center.x + normal.x * 20, y: center.y + normal.y * 20))
        }
        .stroke(palette.highlight, style: StrokeStyle(lineWidth: 2.9, lineCap: .round))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func actionLine(_ points: [CGPoint], type: Action.Kind) -> some View {
        let isPass = type == .pass
        let color = isPass || type == .handoff || type == .dribble ? palette.highlight : palette.ink
        return Canvas { context, _ in
            let points = CourtRoute.smoothed(points)
            guard let start = points.first else { return }
            let joints = zip(points, points.dropFirst())
            let segments = joints.map { hypot($1.x - $0.x, $1.y - $0.y) }
            let length = segments.reduce(0, +)
            guard length > 0 else { return }

            var line = Path()
            line.addLines(points)
            let stroke = StrokeStyle(lineWidth: 2.9, lineCap: .round, lineJoin: .round)
            let lineStroke = isPass ? StrokeStyle(lineWidth: 2.9, dash: [6, 5]) : stroke
            context.stroke(line, with: .color(color), style: lineStroke)

            var distanceFromEnd = min(25, length / 2)
            for ((from, to), distance) in zip(joints, segments).reversed() where distance > 0 {
                if distanceFromEnd > distance {
                    distanceFromEnd -= distance
                    continue
                }
                let dx = (to.x - from.x) / distance
                let dy = (to.y - from.y) / distance
                let tip = CGPoint(x: to.x - dx * distanceFromEnd, y: to.y - dy * distanceFromEnd)
                var marker = Path()
                if type == .handoff { break }
                if type == .screen {
                    marker.move(to: CGPoint(x: tip.x - dy * 10, y: tip.y + dx * 10))
                    marker.addLine(to: CGPoint(x: tip.x + dy * 10, y: tip.y - dx * 10))
                } else {
                    marker.move(to: CGPoint(x: tip.x - dx * 8 - dy * 6, y: tip.y - dy * 8 + dx * 6))
                    marker.addLine(to: tip)
                    marker.addLine(to: CGPoint(x: tip.x - dx * 8 + dy * 6, y: tip.y - dy * 8 - dx * 6))
                }
                context.stroke(marker, with: .color(color), style: stroke)
                break
            }

            if !isPass && type != .handoff {
                let origin = Path(CGRect(x: start.x - 3.5, y: start.y - 3.5, width: 7, height: 7))
                context.fill(origin, with: .color(palette.background))
                context.stroke(origin, with: .color(color), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func handlePlacement(_ event: CourtGesture.Event, in area: CourtGestureArea, using placement: Placement) {
        switch event {
        case let .tap(id?):
            if frame.players[id] == nil {
                traySelection = id
            } else {
                placement.onAssignBall(id)
                traySelection = nil
            }
        case let .courtTap(point):
            if let traySelection, let position = area.position(at: point) {
                placement.onPlace(traySelection, position)
                self.traySelection = nil
            }
        case let .hold(id):
            onPlayerHold(id)
        case let .drag(id, point):
            placementPreview = (id, point)
        case let .drop(id, point):
            if let position = area.position(at: point) {
                placement.onPlace(id, position)
                traySelection = nil
            }
            placementPreview = nil
        case .clearDrag:
            placementPreview = nil
        case .tap(nil), .editRoute:
            break
        }
    }

    private func trayCenters(width: CGFloat, courtHeight: CGFloat) -> [Int: CGPoint] {
        guard placement != nil else { return [:] }
        let stride = BoardStyle.touchSize + 4
        return Dictionary(uniqueKeysWithValues: SetupDraft.playerNumbers.map { id in
            (id, CGPoint(x: width / 2 + CGFloat(id - 3) * stride,
                         y: courtHeight + BoardStyle.touchSize / 2))
        })
    }

    private func trayMarker(_ id: Int) -> some View {
        let placed = frame.players[id] != nil
        let selected = traySelection == id
        return Button {
            traySelection = id
        } label: {
            Text(String(id))
                .font(BoardStyle.playerNumber)
                .frame(width: BoardStyle.playerSize, height: BoardStyle.playerSize)
                .background(selected ? palette.strongAccent : palette.surface)
                .foregroundStyle(selected ? palette.background : palette.ink)
                .opacity(placed || placementPreview?.player == id ? 0.35 : 1)
                .frame(width: BoardStyle.touchSize, height: BoardStyle.touchSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(placed)
        .accessibilityLabel("Выбрать игрока \(id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func player(_ id: Int) -> some View {
        let hasBall = frame.owner == id
        let isRecipient = recipients.contains(id)
        let isSelected = draftTransfer == nil
            ? id == (placementPreview?.player ?? preview?.player ?? draftMovement?.player ?? selectedPlayer)
                && !isQueued(id)
            : draftTransfer?.to == id
        let halfSize = BoardStyle.playerSize / 2
        let marker = Text(String(id))
            .font(BoardStyle.playerNumber)
            .foregroundStyle(palette.background)
            .frame(width: BoardStyle.playerSize, height: BoardStyle.playerSize)
            .background(hasBall ? palette.strongAccent : palette.ink)
            .overlay {
                if isSelected || isRecipient {
                    Rectangle()
                        .strokeBorder(isSelected ? palette.strongAccent : palette.ink,
                                      lineWidth: isSelected ? (isRecipient ? 3 : 1.5) : 1)
                        .frame(width: 40, height: 40)
                        .allowsHitTesting(false)
                }
                if hasBall {
                    Image(systemName: "basketball.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.strongAccent)
                        .frame(width: 20, height: 20)
                        .background(palette.background, in: Circle())
                        .offset(x: halfSize, y: -halfSize)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: BoardStyle.touchSize, height: BoardStyle.touchSize)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Игрок \(id)" + (hasBall ? ", с мячом" : ""))
            .accessibilityAddTraits(isSelected ? .isSelected : [])

        if draftTransfer != nil {
            if isRecipient {
                marker
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Выбрать получателем")
                    .accessibilityAction { onTransferRecipient?(id) }
            } else {
                marker.opacity(hasBall ? 1 : 0.35)
            }
        } else if isQueued(id) {
            marker.opacity(0.38)
                .accessibilityHint("Действие уже подготовлено")
        } else if let placement {
            marker
                .accessibilityAction { placement.onAssignBall(id) }
                .accessibilityAction(named: Text("Действия игрока")) { onPlayerHold(id) }
        } else if editing {
            marker
                .accessibilityAction { selectedPlayer = id }
                .accessibilityAction(named: Text("Действия игрока")) { onPlayerHold(id) }
        } else {
            marker
        }
    }

    private func dotGrid(unit: CGFloat) -> some View {
        Canvas { context, size in
            let spacing = unit * 7 / 25.2
            guard spacing > 0 else { return }
            let diameter = 0.84 * unit / 25.2
            var dots = Path()
            for y in stride(from: spacing / 2, to: size.height, by: spacing) {
                for x in stride(from: spacing / 2, to: size.width, by: spacing) {
                    dots.addEllipse(in: CGRect(x: x - diameter / 2, y: y - diameter / 2,
                                               width: diameter, height: diameter))
                }
            }
            context.fill(dots, with: .color(palette.courtDot))
        }
        .accessibilityHidden(true)
    }

    private func markings(unit: CGFloat) -> Path {
        var court = Path()
        court.addRect(CGRect(x: 0, y: 0, width: 15, height: 28))
        court.move(to: CGPoint(x: 0, y: 14))
        court.addLine(to: CGPoint(x: 15, y: 14))
        court.addEllipse(in: CGRect(x: 5.7, y: 12.2, width: 3.6, height: 3.6))

        var end = Path()
        end.addLines([CGPoint(x: 5.05, y: 0), CGPoint(x: 5.05, y: 5.8),
                      CGPoint(x: 9.95, y: 5.8), CGPoint(x: 9.95, y: 0)])
        for y in [44.0, 65, 87, 109].map({ $0 / 25.2 }) {
            end.move(to: CGPoint(x: 5.05 - 0.16, y: y))
            end.addLine(to: CGPoint(x: 5.05, y: y))
            end.move(to: CGPoint(x: 9.95, y: y))
            end.addLine(to: CGPoint(x: 9.95 + 0.16, y: y))
        }

        let basketY = 39.7 / 25.2
        let rimRadius = 0.225
        end.addEllipse(in: CGRect(x: 7.5 - rimRadius, y: basketY - rimRadius,
                                  width: 2 * rimRadius, height: 2 * rimRadius))
        end.move(to: CGPoint(x: 6.6, y: 1.2))
        end.addLine(to: CGPoint(x: 8.4, y: 1.2))
        end.move(to: CGPoint(x: 7.5, y: 1.2))
        end.addLine(to: CGPoint(x: 7.5, y: basketY - rimRadius))
        end.move(to: CGPoint(x: 8.75, y: 1.2))
        end.addLine(to: CGPoint(x: 8.75, y: basketY))
        end.addArc(center: CGPoint(x: 7.5, y: basketY), radius: 1.25,
                   startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        end.addLine(to: CGPoint(x: 6.25, y: 1.2))
        end.move(to: CGPoint(x: 9.3, y: 5.8))
        end.addArc(center: CGPoint(x: 7.5, y: 5.8), radius: 1.8,
                   startAngle: .zero, endAngle: .degrees(180), clockwise: false)

        let threePointRadius = 6.75
        let cornerX = 6.6
        let angle = acos(cornerX / threePointRadius)
        let joinY = basketY + threePointRadius * sin(angle)
        end.move(to: CGPoint(x: 7.5 + cornerX, y: 0))
        end.addLine(to: CGPoint(x: 7.5 + cornerX, y: joinY))
        end.addArc(center: CGPoint(x: 7.5, y: basketY), radius: threePointRadius,
                   startAngle: .radians(angle), endAngle: .radians(.pi - angle), clockwise: false)
        end.addLine(to: CGPoint(x: 7.5 - cornerX, y: 0))
        court.addPath(end)
        court.addPath(end, transform: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 15, ty: 28))
        return court.applying(CGAffineTransform(scaleX: unit, y: unit))
    }
}
