import SwiftUI

struct WatchLineBadge: View {
    let line: String
    var fontSize: CGFloat = 13

    var body: some View {
        Text(line)
            .font(.system(size: fontSize, weight: .heavy))
            .foregroundStyle(LineStyle.foreground(for: line))
            .frame(minWidth: fontSize * 1.6)
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(LineStyle.background(for: line), in: RoundedRectangle(cornerRadius: 3))
    }
}

extension Departure {
    func minutes(from now: Date) -> Int {
        guard let epoch else { return 0 }
        return max(0, Int(ceil((epoch - now.timeIntervalSince1970) / 60)))
    }

    var delayMinutes: Int {
        guard let exp = expectedTime.flatMap(ISO8601Parser.parse),
              let aim = aimedTime.flatMap(ISO8601Parser.parse) else { return 0 }
        return Int(exp.timeIntervalSince(aim) / 60)
    }
}
