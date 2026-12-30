#if os(iOS)
import SwiftUI

// Rows shared by the settings pages and setup.

/// A name with a time; tapping it opens a time wheel right below.
struct OneSettingTimeRow: View {
    let title: String
    @Binding var minutes: Int
    let isOpen: Bool
    let onTap: () -> Void

    private var date: Binding<Date> {
        Binding(
            get: { ClockTime(minutes: minutes).on(Date()) },
            set: { new in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
                minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTap) {
                OneRow(title) { OneSettingValue(text: ClockTime(minutes: minutes).label, isOpen: isOpen) }
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Closes the time picker" : "Opens a time picker")
            if isOpen {
                DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
            }
        }
    }
}

/// A name with an amount; tapping it opens − and + right below.
struct OneSettingStepRow: View {
    let title: String
    var detail: String? = nil
    let value: String
    let isOpen: Bool
    let onTap: () -> Void
    /// Gets -1 or 1.
    let onStep: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTap) {
                OneRow(title, detail: detail) { OneSettingValue(text: value, isOpen: isOpen) }
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Closes minus and plus" : "Opens minus and plus")
            if isOpen {
                HStack {
                    OneSettingRound(symbol: "minus", label: title + ", less") { onStep(-1) }
                    Spacer(minLength: 8)
                    Text(value)
                        .font(.daily(size: 21, weight: .bold))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                    Spacer(minLength: 8)
                    OneSettingRound(symbol: "plus", label: title + ", more") { onStep(1) }
                }
                .padding(.bottom, 14)
            }
        }
    }
}

/// The quiet value at the end of a row; darker while its editor is open.
struct OneSettingValue: View {
    let text: String
    var isOpen = false

    var body: some View {
        Text(text)
            .font(.daily(size: 15, weight: isOpen ? .bold : .regular))
            .monospacedDigit()
            .foregroundStyle(isOpen ? Palette.ink : Palette.muted)
            .multilineTextAlignment(.trailing)
    }
}

/// A round − or +. Hold it to keep going.
struct OneSettingRound: View {
    @Environment(\.oneOnFill) private var onFill
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.daily(size: 16, weight: .bold))
                .foregroundStyle(onFill ? Palette.heroOn : Palette.ink)
                .frame(width: 46, height: 46)
                .background(onFill ? Palette.heroOn.opacity(0.16) : Palette.card2, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// Shown when iPhone said no: why something is off, and the way to change it.
struct OneSettingRefused: View {
    @Environment(\.openURL) private var openURL
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OneNote(text)
            Button("Open iPhone Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(SpotPillStyle(fill: Palette.ink, ink: Palette.bg))
        }
    }
}
#endif
