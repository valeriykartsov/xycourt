import SwiftUI

struct CourtView: View {
    let frame: Frame
    let palette: BoardPalette

    var body: some View {
        GeometryReader { geo in
            let unit = min(geo.size.width / 15, geo.size.height / 28)
            ZStack(alignment: .topLeading) {
                markings(unit: unit).stroke(palette.courtLine, lineWidth: 1)
                ForEach(frame.players.keys.sorted(), id: \.self) { id in
                    if let p = frame.players[id] {
                        player(id)
                            .position(x: CGFloat(p.x) * unit, y: CGFloat(p.y) * unit)
                    }
                }
            }
            .frame(width: 15 * unit, height: 28 * unit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func player(_ id: Int) -> some View {
        let hasBall = frame.owner == id
        return Text(String(id))
            .font(BoardStyle.playerNumber)
            .foregroundStyle(palette.background)
            .frame(width: BoardStyle.playerSize, height: BoardStyle.playerSize)
            .background(hasBall ? palette.strongAccent : palette.ink)
            .overlay(alignment: .topTrailing) {
                if hasBall {
                    Image(systemName: "basketball.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.strongAccent)
                        .padding(2)
                        .background(palette.background, in: Circle())
                        .offset(x: 8, y: -8)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: BoardStyle.touchSize, height: BoardStyle.touchSize)
            .accessibilityLabel("Игрок \(id)" + (hasBall ? ", с мячом" : ""))
    }

    private func markings(unit: CGFloat) -> Path {
        var court = Path()
        court.addRect(CGRect(x: 0, y: 0, width: 15, height: 28))
        court.move(to: CGPoint(x: 0, y: 14))
        court.addLine(to: CGPoint(x: 15, y: 14))
        court.addEllipse(in: CGRect(x: 5.7, y: 12.2, width: 3.6, height: 3.6))

        var end = Path()
        end.addRect(CGRect(x: 5.05, y: 0, width: 4.9, height: 5.8))
        end.addEllipse(in: CGRect(x: 7.275, y: 1.35, width: 0.45, height: 0.45))
        end.move(to: CGPoint(x: 6.6, y: 1.2))
        end.addLine(to: CGPoint(x: 8.4, y: 1.2))
        end.move(to: CGPoint(x: 9.3, y: 5.8))
        end.addArc(center: CGPoint(x: 7.5, y: 5.8), radius: 1.8,
                   startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        end.move(to: CGPoint(x: 14.1, y: 0))
        end.addArc(center: CGPoint(x: 7.5, y: 1.575), radius: 6.75,
                   startAngle: .degrees(12.1), endAngle: .degrees(167.9), clockwise: false)
        end.addLine(to: CGPoint(x: 0.9, y: 0))
        court.addPath(end)
        court.addPath(end, transform: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 15, ty: 28))
        return court.applying(CGAffineTransform(scaleX: unit, y: unit))
    }
}
