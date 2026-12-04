import SwiftUI
import UIKit

struct CourtGestureArea {
    let bounds: CGRect
    let players: [Int: CGPoint]
    var trayPlayers: [Int: CGPoint] = [:]

    func player(at point: CGPoint) -> Int? {
        nearestPlayer(at: point, in: players)
    }

    func trayPlayer(at point: CGPoint) -> Int? {
        nearestPlayer(at: point, in: trayPlayers)
    }

    private func nearestPlayer(at point: CGPoint, in players: [Int: CGPoint]) -> Int? {
        let halfSize = BoardStyle.touchSize / 2
        return players.compactMap { id, center -> (id: Int, distance: CGFloat)? in
            let dx = abs(center.x - point.x)
            let dy = abs(center.y - point.y)
            guard dx <= halfSize, dy <= halfSize else { return nil }
            return (id, dx * dx + dy * dy)
        }.min { ($0.distance, $0.id) < ($1.distance, $1.id) }?.id
    }

    func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX),
                y: min(max(point.y, bounds.minY), bounds.maxY))
    }

    func position(at point: CGPoint) -> Position? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        return Position(x: (point.x - bounds.minX) / bounds.width * 15,
                        y: (point.y - bounds.minY) / bounds.height * 28)
    }
}

struct CourtGesture {
    static let holdDuration: TimeInterval = 0.46
    private static let dragDistance: CGFloat = 6

    enum Event: Equatable {
        case tap(Int?)
        case courtTap(CGPoint)
        case hold(Int)
        case drag(Int, CGPoint)
        case drop(Int, CGPoint)
        case clearDrag
    }

    private enum Phase {
        case idle
        case pressed(Int?, origin: CGPoint, canHold: Bool)
        case dragging(Int)
        case held
    }

    private var phase = Phase.idle

    var isWaitingForHold: Bool {
        if case .pressed(.some, _, true) = phase { return true }
        return false
    }

    mutating func begin(at point: CGPoint, in area: CourtGestureArea, contacts: Int) -> Event? {
        guard contacts == 1 else { return cancel() }
        let trayPlayer = area.trayPlayer(at: point)
        let player = trayPlayer ?? area.player(at: point)
        if player != nil || area.bounds.contains(point) {
            phase = .pressed(player, origin: point, canHold: trayPlayer == nil)
        }
        return nil
    }

    mutating func move(to point: CGPoint) -> Event? {
        switch phase {
        case let .pressed(player, origin, _) where movedFarEnough(from: origin, to: point):
            guard let player else {
                phase = .idle
                return nil
            }
            phase = .dragging(player)
            return .drag(player, point)
        case let .dragging(player):
            return .drag(player, point)
        default:
            return nil
        }
    }

    mutating func hold() -> Event? {
        guard case let .pressed(player?, _, true) = phase else { return nil }
        phase = .held
        return .hold(player)
    }

    mutating func end(at point: CGPoint, placingPlayers: Bool = false) -> Event? {
        if case let .pressed(player, origin, _) = phase {
            phase = .idle
            if !movedFarEnough(from: origin, to: point) {
                return placingPlayers && player == nil ? .courtTap(point) : .tap(player)
            }
            if placingPlayers, let player { return .drop(player, point) }
        }
        if placingPlayers, case let .dragging(player) = phase {
            phase = .idle
            return .drop(player, point)
        }
        return cancel()
    }

    mutating func cancel() -> Event? {
        defer { phase = .idle }
        if case .dragging = phase { return .clearDrag }
        return nil
    }

    private func movedFarEnough(from origin: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - origin.x, point.y - origin.y) >= Self.dragDistance
    }
}

struct CourtTouchSurface: UIViewRepresentable {
    let area: CourtGestureArea
    var placingPlayers = false
    let onEvent: (CourtGesture.Event) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.area = area
        view.placingPlayers = placingPlayers
        view.onEvent = onEvent
    }

    final class TouchView: UIView {
        var area: CourtGestureArea?
        var placingPlayers = false
        var onEvent: ((CourtGesture.Event) -> Void)?

        private var gesture = CourtGesture()
        private var holdTimer: Timer?
        private var contacts = Set<UITouch>()
        private var primary: UITouch?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window == nil else { return }
            holdTimer?.invalidate()
            holdTimer = nil
            primary = nil
            contacts.removeAll()
            _ = gesture.cancel()
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.formUnion(touches)
            guard let area, let touch = touches.first else { return }
            primary = contacts.count == 1 ? touch : nil
            deliver(gesture.begin(at: touch.location(in: self), in: area, contacts: contacts.count))
            if gesture.isWaitingForHold {
                let timer = Timer(timeInterval: CourtGesture.holdDuration, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.recognizeHold() }
                }
                holdTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let primary, touches.contains(primary) else { return }
            deliver(gesture.move(to: primary.location(in: self)))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.subtract(touches)
            guard let primary, touches.contains(primary) else { return }
            self.primary = nil
            deliver(gesture.end(at: primary.location(in: self), placingPlayers: placingPlayers))
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.subtract(touches)
            primary = nil
            deliver(gesture.cancel())
        }

        private func recognizeHold() {
            deliver(gesture.hold())
        }

        private func deliver(_ event: CourtGesture.Event?) {
            if !gesture.isWaitingForHold {
                holdTimer?.invalidate()
                holdTimer = nil
            }
            if let event { onEvent?(event) }
        }
    }
}
