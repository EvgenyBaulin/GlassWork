import Foundation
import os

/// Signposts for Instruments (subsystem of the app, category "performance"), to see what wakes the app.
public enum PerfSignpost {
    private static let signposter = OSSignposter(
        subsystem: "io.github.evgenybaulin.GlassWork", category: "performance"
    )

    /// One instant event, for example a poll or a snapshot write.
    public static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }
}
