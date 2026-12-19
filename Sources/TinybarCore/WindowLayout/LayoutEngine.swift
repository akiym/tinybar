import Foundation

#if canImport(CoreGraphics)
// macOS 27 SDK では Foundation が CoreGraphics を再エクスポートしないため、CGRect の minX などを使うには明示的に import する
import CoreGraphics
#endif

public enum LayoutAction: Equatable, Sendable {
    case left, right, up, down, maximize
}

extension WindowCommand {
    public var layoutAction: LayoutAction? {
        switch self {
        case .left: .left
        case .right: .right
        case .up: .up
        case .down: .down
        case .maximize: .maximize
        case .nextDisplay: nil
        }
    }
}

/// 左上原点・下向き y の矩形だけを扱う。座標系の変換は呼び出し側の責務
public enum LayoutEngine {
    public static let cycleFractions: [CGFloat] = [1.0 / 2.0, 2.0 / 3.0, 1.0 / 3.0]
    public static let tolerance: CGFloat = 2

    public static func frame(for action: LayoutAction, current: CGRect, screen: CGRect) -> CGRect {
        if action == .maximize {
            return rounded(screen)
        }
        let candidates = cycleFractions.map { rounded(candidate(for: action, fraction: $0, screen: screen)) }
        if let index = candidates.firstIndex(where: { matches($0, current) }) {
            return candidates[(index + 1) % candidates.count]
        }
        return candidates[0]
    }

    public static func frameMovingToDisplay(current: CGRect, from: CGRect, to: CGRect) -> CGRect {
        let relativeX = from.width > 0 ? (current.minX - from.minX) / from.width : 0
        let relativeY = from.height > 0 ? (current.minY - from.minY) / from.height : 0
        let width = min(current.width, to.width)
        let height = min(current.height, to.height)
        let x = min(max(to.minX + relativeX * to.width, to.minX), to.maxX - width)
        let y = min(max(to.minY + relativeY * to.height, to.minY), to.maxY - height)
        return rounded(CGRect(x: x, y: y, width: width, height: height))
    }

    /// screens は current と同じ座標系の visibleFrame で、先頭が主ディスプレイ。
    /// screens が空のときと、画面が 1 つで next_display のときは動かす先が無いので nil
    public static func target(for command: WindowCommand, current: CGRect, screens: [CGRect]) -> CGRect? {
        guard !screens.isEmpty else { return nil }
        let index = screenIndex(containing: current, in: screens)
        if let action = command.layoutAction {
            return frame(for: action, current: current, screen: screens[index])
        }
        guard screens.count > 1 else { return nil }
        return frameMovingToDisplay(current: current, from: screens[index], to: screens[(index + 1) % screens.count])
    }

    /// 交差面積が最大のスクリーン。どれとも交差しなければ主ディスプレイ
    static func screenIndex(containing frame: CGRect, in screens: [CGRect]) -> Int {
        let areas = screens.map { intersectionArea($0, frame) }
        guard let best = areas.indices.max(by: { areas[$0] < areas[$1] }), areas[best] > 0 else { return 0 }
        return best
    }

    private static func intersectionArea(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }

    private static func candidate(for action: LayoutAction, fraction: CGFloat, screen: CGRect) -> CGRect {
        switch action {
        case .left:
            return CGRect(x: screen.minX, y: screen.minY, width: screen.width * fraction, height: screen.height)
        case .right:
            let width = screen.width * fraction
            return CGRect(x: screen.maxX - width, y: screen.minY, width: width, height: screen.height)
        case .up:
            return CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height * fraction)
        case .down:
            let height = screen.height * fraction
            return CGRect(x: screen.minX, y: screen.maxY - height, width: screen.width, height: height)
        case .maximize:
            return screen
        }
    }

    private static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= tolerance
            && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance
            && abs(a.height - b.height) <= tolerance
    }

    private static func rounded(_ rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX.rounded(), y: rect.minY.rounded(), width: rect.width.rounded(), height: rect.height.rounded())
    }
}
