import SwiftUI

struct CourtView: View {
    let frame: Frame
    let palette: BoardPalette
    let editing: Bool
    let contextOpen: Bool
    var placement: Placement?
    let onPlayerHold: (Int) -> Void

    @State private var selectedPlayer: Int?
    @State private var preview: DragPreview?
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

    var body: some View {
        GeometryReader { geo in
            let courtHeight = max(0, geo.size.height - (placement == nil ? 0 : BoardStyle.touchSize))
            let unit = min(geo.size.width / 15, courtHeight / 28)
            let width = 15 * unit
            let height = 28 * unit
            let bounds = CGRect(x: (geo.size.width - width) / 2, y: (courtHeight - height) / 2,
                                width: width, height: height)
            let players = frame.players.mapValues {
                CGPoint(x: bounds.minX + $0.x * unit, y: bounds.minY + $0.y * unit)
            }
            let trayPlayers = trayCenters(width: geo.size.width, courtHeight: courtHeight)
            let area = CourtGestureArea(bounds: bounds, players: players,
                                        trayPlayers: trayPlayers.filter { players[$0.key] == nil })

            ZStack {
                ZStack {
                    dotGrid(unit: unit)
                    markings(unit: unit).stroke(palette.courtLine, lineWidth: 1)
                }
                .frame(width: width, height: height)
                .position(x: bounds.midX, y: bounds.midY)

                if let preview {
                    Path { $0.addLines(preview.points) }
                        .stroke(preview.player == frame.owner ? palette.strongAccent : palette.ink,
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .accessibilityHidden(true)
                }

                ForEach(players.keys.sorted(), id: \.self) { id in
                    if let center = players[id], placementPreview?.player != id {
                        player(id)
                            .position(center)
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
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: bounds) {
                preview = nil
                placementPreview = nil
            }
            .onChange(of: contextOpen) {
                if contextOpen {
                    preview = nil
                    placementPreview = nil
                    traySelection = nil
                }
            }
        }
    }

    private func handle(_ event: CourtGesture.Event, in area: CourtGestureArea) {
        if let placement {
            handlePlacement(event, in: area, using: placement)
            return
        }
        switch event {
        case let .tap(id):
            selectedPlayer = id
        case let .hold(id):
            onPlayerHold(id)
        case let .drag(id, location):
            let point = area.clamped(location)
            if let last = preview?.points.last {
                if hypot(point.x - last.x, point.y - last.y) >= 2 {
                    preview?.points.append(point)
                }
            } else if let start = area.players[id] {
                preview = DragPreview(player: id, points: [start, point])
            }
        case .clearDrag:
            preview = nil
        case .courtTap, .drop:
            break
        }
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
        case .tap(nil):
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
        let isSelected = id == (placementPreview?.player ?? preview?.player ?? selectedPlayer)
        let halfSize = BoardStyle.playerSize / 2
        let marker = Text(String(id))
            .font(BoardStyle.playerNumber)
            .foregroundStyle(palette.background)
            .frame(width: BoardStyle.playerSize, height: BoardStyle.playerSize)
            .background(hasBall ? palette.strongAccent : palette.ink)
            .overlay {
                if isSelected {
                    Rectangle()
                        .strokeBorder(palette.strongAccent, lineWidth: 1.5)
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

        if let placement {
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
