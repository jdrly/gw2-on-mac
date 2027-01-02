import Foundation

enum GW2Motion {
  static func active(visible: Bool, enabled: Bool, reduceMotion: Bool) -> Bool {
    visible && enabled && !reduceMotion
  }

  static func decorativeActive(visible: Bool, focused: Bool, enabled: Bool, reduceMotion: Bool) -> Bool {
    focused && active(visible: visible, enabled: enabled, reduceMotion: reduceMotion)
  }

  static func elapsed(_ interval: TimeInterval) -> String {
    let seconds = max(0, Int(interval))
    return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
  }

  static let bars = [8, 12, 16, 11, 9, 14, 18, 22, 19, 14, 10, 12, 16, 13, 10, 10, 14, 18, 15, 12, 16, 20, 23,
                     19, 14, 9, 11, 15, 19, 16, 12, 13, 18, 24, 20, 15, 11, 9, 12, 15, 12, 9, 14, 19, 23, 25]
}

struct GW2ScrollThumb: Equatable {
  let viewport: CGFloat
  let height: CGFloat
  let top: CGFloat

  init?(viewport: CGFloat, content: CGFloat, offset: CGFloat) {
    guard viewport > 0, content > viewport else { return nil }
    self.viewport = viewport
    height = min(viewport, max(24, viewport * viewport / content))
    top = (viewport - height) * min(1, max(0, offset / (content - viewport)))
  }
}
