import DynoCore
import SwiftUI

struct DynoLogoView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @EnvironmentObject private var store: DynoStore
    var animated = true

    private var motionEnabled: Bool { animated && !systemReduceMotion && !store.state.preferences.reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !motionEnabled)) { timeline in
            let time = motionEnabled ? timeline.date.timeIntervalSinceReferenceDate : 0
            Canvas { context, size in
                context.withCGContext { graphics in
                    DinosaurPortrait.draw(in: graphics, rect: CGRect(origin: .zero, size: size), eyeOpenness: DinosaurMark.eyeOpenness(at: time), tilt: DinosaurMark.tilt(at: time))
                }
            }
        }
        .accessibilityLabel("Dyno dinosaur logo")
    }
}
