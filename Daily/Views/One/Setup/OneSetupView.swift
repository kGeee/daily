#if os(iOS)
import SwiftUI
import SwiftData

/// First run in the new look: a few taps, then today.
struct OneSetupView: View {
    let onDone: () -> Void

    var body: some View { Button("Set up my day", action: onDone) }
}

#endif
