import Game
import SwiftUI

/// The board's edge pulsing once the replay hands you the move: `introPulse`, 0.9s.
struct IntroPulse: View {
  var cornerRadius: CGFloat = 14
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var played = false

  struct Ring {
    var inner: CGFloat = 3
    var outer: CGFloat = 0
    var outerAlpha: Double = 0
  }

  var body: some View {
    if !reduce {
      Color.clear.keyframeAnimator(initialValue: Ring(), trigger: played) { view, ring in
        view.overlay {
          RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Theme.accent.opacity(ring.inner > 0 ? 1 : 0), lineWidth: max(ring.inner, 0.01))
          RoundedRectangle(cornerRadius: cornerRadius + ring.outer)
            .stroke(Theme.accent.opacity(ring.outerAlpha), lineWidth: max(ring.outer, 0.01))
            .padding(-ring.outer / 2)
        }
      } keyframes: { _ in
        KeyframeTrack(\.outer) {
          LinearKeyframe(6, duration: 0.36, timingCurve: .easeOut)
          LinearKeyframe(14, duration: 0.54, timingCurve: .easeOut)
        }
        KeyframeTrack(\.outerAlpha) {
          LinearKeyframe(1, duration: 0.36, timingCurve: .easeOut)
          LinearKeyframe(0, duration: 0.54, timingCurve: .easeOut)
        }
        KeyframeTrack(\.inner) {
          LinearKeyframe(3, duration: 0.36)
          LinearKeyframe(0, duration: 0.54, timingCurve: .easeOut)
        }
      }
      .onAppear { played = true }
      .allowsHitTesting(false)
    }
  }
}
