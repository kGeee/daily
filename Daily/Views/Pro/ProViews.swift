import SwiftUI
import StoreKit

enum Legal {
    /// Apple's standard EULA (used unless a custom one is set in App Store Connect).
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Where the website (`docs/`) is served. Change it here, and `SITE` in `site/build.py`, when Daily
    /// moves to its own domain. Must end with a slash.
    static let site = "https://kgeee.github.io/daily/"
    /// `docs/privacy.html`.
    static let privacy = URL(string: site + "privacy.html")!
    /// `docs/support.html`: help, FAQ and how to reach us.
    static let support = URL(string: site + "support.html")!
}

/// What Pro unlocks, in paywall order.
enum ProFeature: CaseIterable, Identifiable {
    case coach, meals, voice, planning

    var id: Self { self }

    var title: String {
        switch self {
        case .coach: return "AI gym coach"
        case .meals: return "Snap or say a meal, get macros"
        case .voice: return "Plan by voice, snap your fridge"
        case .planning: return "Meal plans, groceries and recipe ranking"
        }
    }

    var detail: String {
        switch self {
        case .coach: return "Workouts that progress with you, and a coach to ask."
        case .meals: return "Calories and protein from a photo or a sentence."
        case .voice: return "Say your day and it lands on the timeline. Turn what's in the fridge into dinners."
        case .planning: return "A week of meals, a shopping list, and recipes ranked by how much you loved them."
        }
    }

    var symbol: String {
        switch self {
        case .coach: return "dumbbell.fill"
        case .meals: return "camera.fill"
        case .voice: return "mic.fill"
        case .planning: return "cart.fill"
        }
    }

    var tint: Color {
        switch self {
        case .coach: return Palette.gym
        case .meals: return Palette.food
        case .voice: return Palette.commute
        case .planning: return Palette.water
        }
    }
}

/// The Daily Pro paywall: close button shown right away, yearly picked by default, prices from StoreKit.
struct PaywallView: View {
    var onClose: () -> Void
    var onPurchased: () -> Void = {}

    @State private var store = Store.shared
    @State private var pickYearly = true
    @State private var working = false

    private var selected: Product? { pickYearly ? store.yearly : store.monthly }
    private var showsTrial: Bool { pickYearly && store.trialEligible && store.yearly?.subscription?.introductoryOffer != nil }
    private var trialDays: Int {
        guard let period = store.yearly?.subscription?.introductoryOffer?.period else { return 7 }
        switch period.unit {
        case .day: return period.value
        case .week: return period.value * 7
        case .month: return period.value * 30
        case .year: return period.value * 365
        @unknown default: return 7
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Palette.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    features
                    plans
                    if showsTrial { timeline }
                    if let message = store.message {
                        Text(message)
                            .font(.daily(.footnote))
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 56)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) { bottomBar }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.daily(size: 14, weight: .bold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 34, height: 34)
                    .background(Palette.card, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .padding(.leading, 16)
            .padding(.top, 12)
        }
        .task { await store.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Daily Pro", color: Palette.foodText)
            Text("Your day, planned for you")
                .font(.daily(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.ink)
            Text("The timeline, habits and journal stay free. Pro adds the parts that think for you.")
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(ProFeature.allCases) { f in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: f.symbol)
                        .font(.daily(size: 15, weight: .bold))
                        .foregroundStyle(Palette.onAccent)
                        .frame(width: 34, height: 34)
                        .background(f.tint, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.title)
                            .font(.daily(.subheadline).weight(.heavy))
                            .foregroundStyle(Palette.ink)
                        Text(f.detail)
                            .font(.daily(.caption))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .card()
    }

    private var plans: some View {
        HStack(spacing: 10) {
            planChip(yearly: true)
            planChip(yearly: false)
        }
    }

    private func planChip(yearly: Bool) -> some View {
        let product = yearly ? store.yearly : store.monthly
        let on = pickYearly == yearly
        return Button {
            pickYearly = yearly
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(yearly ? "Yearly" : "Monthly")
                        .font(.daily(.subheadline).weight(.heavy))
                    Spacer(minLength: 4)
                    if yearly, let save = savings {
                        Text("Save \(save)%")
                            .font(.daily(.caption2).weight(.heavy))
                            .foregroundStyle(Palette.onAccent)
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(Palette.food, in: Capsule())
                    }
                }
                Text(product.map { $0.displayPrice + (yearly ? " / year" : " / month") } ?? "—")
                    .font(.daily(.headline).monospacedDigit())
                Text(yearly ? (perMonth.map { $0 + " a month" } ?? " ") : "Cancel any time")
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
            }
            .foregroundStyle(Palette.ink)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(on ? Palette.ink : Palette.line, lineWidth: on ? 2.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var savings: Int? {
        guard let y = store.yearly, let m = store.monthly else { return nil }
        let p = PaywallMath.savingsPercent(yearly: y.price, monthly: m.price)
        return p > 0 ? p : nil
    }

    private var perMonth: String? {
        guard let y = store.yearly else { return nil }
        return (y.price / 12).formatted(y.priceFormatStyle)
    }

    private var timeline: some View {
        let t = PaywallMath.trialTimeline(start: .now, trialDays: trialDays)
        let price = store.yearly?.displayPrice ?? ""
        return VStack(alignment: .leading, spacing: 0) {
            step("Today", "Full access to every Pro feature.", symbol: "lock.open.fill", last: false)
            step(t.reminder.formatted(.dateTime.month(.abbreviated).day()),
                 "We'll remind you that your trial is ending.", symbol: "bell.fill", last: false)
            step(t.ends.formatted(.dateTime.month(.abbreviated).day()),
                 "Trial ends. You're charged \(price) unless you cancel before.", symbol: "star.fill", last: true)
        }
        .card()
    }

    private func step(_ when: String, _ what: String, symbol: String, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.daily(size: 12, weight: .bold))
                    .foregroundStyle(Palette.onAccent)
                    .frame(width: 28, height: 28)
                    .background(Palette.food, in: Circle())
                if !last {
                    Rectangle().fill(Palette.line).frame(width: 2).frame(minHeight: 18)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(when)
                    .font(.daily(.subheadline).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                Text(what)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, last ? 0 : 12)
        }
    }

    private var finePrint: String {
        guard let p = selected else { return "Payment is charged to your Apple ID." }
        let period = pickYearly ? "year" : "month"
        let start = showsTrial ? "\(trialDays) days free, then \(p.displayPrice) a \(period)." : "\(p.displayPrice) a \(period)."
        return start + " Renews automatically until you cancel. Cancel at least 24 hours before renewal in Settings → Apple ID → Subscriptions."
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            Button {
                guard let selected else { return }
                working = true
                Task {
                    let ok = await store.purchase(selected)
                    working = false
                    if ok {
                        if showsTrial { await TrialReminder.requestPermission(); await store.refresh() }
                        onPurchased()
                    }
                }
            } label: {
                ZStack {
                    if working {
                        ProgressView().tint(Palette.bg)
                    } else {
                        Text(showsTrial ? "Start \(trialDays)-day free trial" : "Subscribe")
                    }
                }
                .font(.daily(.headline))
                .foregroundStyle(Palette.bg)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Palette.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(selected == nil || working)

            Text(finePrint)
                .font(.daily(.caption2))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Button("Restore") { Task { await store.restore(); if store.isPro { onPurchased() } } }
                Text("·")
                Link("Terms", destination: Legal.terms)
                Text("·")
                Link("Privacy", destination: Legal.privacy)
            }
            .font(.daily(.caption).weight(.semibold))
            .foregroundStyle(Palette.muted)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Palette.bg)
    }
}

/// Asked once before anything goes to Claude (App Review guideline 5.1.2(i)).
struct AIConsentSheet: View {
    var onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "sparkles")
                .font(.daily(size: 22, weight: .bold))
                .foregroundStyle(Palette.onAccent)
                .frame(width: 48, height: 48)
                .background(Palette.general, in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                Text("Turn on AI features?")
                    .font(.daily(.title2).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                Text("Daily uses Claude Haiku, an AI model made by Anthropic, to read meals, plan your day and coach workouts. Only what you send for that one request is shared, and Anthropic doesn't train on it.")
                    .font(.daily(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            list("SENT WHEN YOU USE A FEATURE", symbol: "arrow.up.circle.fill", tint: Palette.commute, items: AIConsentText.sent)
            list("NEVER SENT", symbol: "xmark.circle.fill", tint: Palette.danger, items: AIConsentText.never)
            Spacer(minLength: 0)
            Button {
                onAnswer(true)
            } label: {
                Text("Allow")
                    .font(.daily(.headline))
                    .foregroundStyle(Palette.bg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Palette.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            Button("Not now") { onAnswer(false) }
                .font(.daily(.subheadline).weight(.semibold))
                .foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity)
                .buttonStyle(.plain)
            Text("Change this any time in Settings → AI. [Privacy policy](\(Legal.privacy.absoluteString))")
                .font(.daily(.caption))
                .foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .background(Palette.bg.ignoresSafeArea())
        .presentationDetents([.large])
    }

    private func list(_ title: String, symbol: String, tint: Color, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title)
            ForEach(items, id: \.self) { item in
                Label {
                    Text(item).font(.daily(.subheadline)).foregroundStyle(Palette.ink)
                } icon: {
                    Image(systemName: symbol).foregroundStyle(tint)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

enum AIConsentText {
    static let sent = [
        "The meal, recipe, photo or words you send",
        "That day's plan, when you plan by voice",
        "Your recent sets and body weight, when you ask the coach",
        "The page text of an invite you import",
    ]
    static let never = [
        "Apple Health data (steps, sleep)",
        "Your contacts or location",
        "Your journal and check-ins",
    ]
}

/// Which `AIGateHost` answers: the most recently shown one (a sheet over the root), because SwiftUI can't
/// present from a view that already has a sheet up.
enum AIGateStack {
    private(set) static var ids: [UUID] = []
    static func push(_ id: UUID) { ids.removeAll { $0 == id }; ids.append(id) }
    static func pop(_ id: UUID) { ids.removeAll { $0 == id } }
    static func isTop(_ id: UUID) -> Bool { ids.last == id }
}

/// Shows the paywall or consent sheet when an AI call is blocked. Applied at the roots and on every sheet
/// that makes AI calls.
struct AIGateHost: ViewModifier {
    @State private var id = UUID()
    @State private var showPaywall = false
    @State private var showConsent = false

    func body(content: Content) -> some View {
        content
            .onAppear { AIGateStack.push(id) }
            .onDisappear { AIGateStack.pop(id) }
            .onReceive(NotificationCenter.default.publisher(for: .aiNeedsPro)) { _ in
                guard AIGateStack.isTop(id) else { return }
                showConsent = false
                showPaywall = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .aiNeedsConsent)) { _ in
                guard AIGateStack.isTop(id), !showPaywall else { return }
                showConsent = true
            }
            .fullScreenSheet(isPresented: $showPaywall) {
                PaywallView(onClose: { showPaywall = false }, onPurchased: {
                    showPaywall = false
                    if !AIConsent.given {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showConsent = true }
                    }
                })
            }
            .sheet(isPresented: $showConsent) {
                AIConsentSheet { allowed in
                    AIConsent.given = allowed
                    showConsent = false
                }
            }
            .task { await Store.shared.refresh() }
    }
}

extension View {
    func aiGate() -> some View { modifier(AIGateHost()) }
}
