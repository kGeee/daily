import Foundation
import Observation
import StoreKit
import UserNotifications

/// The two Daily Pro subscriptions (create both in App Store Connect, one subscription group).
enum ProProduct {
    static let yearly = "com.kgeee.daily.pro.yearly"
    static let monthly = "com.kgeee.daily.pro.monthly"
    static let all = [yearly, monthly]
}

/// The last known Pro state, cached in UserDefaults so AI calls can check it without waiting on StoreKit.
/// `Store.refresh()` keeps it current.
enum Pro {
    static let activeKey = "pro.active"
    static let transactionKey = "pro.originalTransactionID"

    static var isActive: Bool { UserDefaults.standard.bool(forKey: activeKey) }

    /// Sent to the Daily server, which checks it with Apple before calling Claude.
    static var originalTransactionID: String? {
        let id = UserDefaults.standard.string(forKey: transactionKey) ?? ""
        return id.isEmpty ? nil : id
    }

    static func save(active: Bool, transactionID: String?) {
        UserDefaults.standard.set(active, forKey: activeKey)
        UserDefaults.standard.set(transactionID ?? "", forKey: transactionKey)
    }
}

/// Numbers on the paywall that don't need StoreKit (so they can be tested).
enum PaywallMath {
    /// Whole-percent saving of the yearly plan over twelve months of the monthly one (rounded down).
    static func savingsPercent(yearly: Decimal, monthly: Decimal) -> Int {
        let twelve = NSDecimalNumber(decimal: monthly).doubleValue * 12
        guard twelve > 0 else { return 0 }
        let saving = 1 - NSDecimalNumber(decimal: yearly).doubleValue / twelve
        return max(0, Int((saving * 100).rounded(.down)))
    }

    /// Today, the reminder (two days before the end) and the day the trial ends.
    static func trialTimeline(start: Date, trialDays: Int, calendar: Calendar = .current)
        -> (today: Date, reminder: Date, ends: Date) {
        let ends = calendar.date(byAdding: .day, value: trialDays, to: start) ?? start
        return (start, reminderDate(trialEnds: ends, calendar: calendar), ends)
    }

    static func reminderDate(trialEnds: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -2, to: trialEnds) ?? trialEnds
    }
}

/// StoreKit 2: loads the Pro products, buys, restores and keeps `Pro` in step with the user's entitlements.
/// The class isn't actor-bound (so views and AIClient can reach `shared` anywhere); every method that
/// changes state runs on the main actor.
@Observable
final class Store {
    static let shared = Store()

    private(set) var products: [Product] = []
    private(set) var isPro = Pro.isActive
    private(set) var trialEligible = true
    private(set) var loading = false
    var message: String?

    @ObservationIgnored private var updates: Task<Void, Never>?

    private init() {
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
    }

    var yearly: Product? { products.first { $0.id == ProProduct.yearly } }
    var monthly: Product? { products.first { $0.id == ProProduct.monthly } }

    @MainActor
    func load() async {
        guard products.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            products = try await Product.products(for: ProProduct.all)
            if let sub = yearly?.subscription {
                trialEligible = await sub.isEligibleForIntroOffer
            }
            if products.isEmpty { message = "Plans aren't available right now. Try again later." }
        } catch {
            message = "Couldn't load plans: \(error.localizedDescription)"
        }
        await refresh()
    }

    /// Returns true when the purchase went through.
    @MainActor
    func purchase(_ product: Product) async -> Bool {
        message = nil
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    message = "Apple couldn't verify that purchase."
                    return false
                }
                await transaction.finish()
                await refresh()
                return isPro
            case .pending:
                message = "Waiting for approval. Pro turns on once it's approved."
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    @MainActor
    func restore() async {
        message = nil
        do {
            try await AppStore.sync()
        } catch {
            message = error.localizedDescription
        }
        await refresh()
        if !isPro && message == nil { message = "No Daily Pro subscription found for this Apple ID." }
    }

    /// Re-reads the current entitlements and schedules the trial reminder if a trial is running.
    @MainActor
    func refresh() async {
        var active = false
        var originalID: String?
        var trialEnds: Date?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let t) = result, ProProduct.all.contains(t.productID),
                  t.revocationDate == nil else { continue }
            if let expires = t.expirationDate, expires < .now { continue }
            active = true
            originalID = String(t.originalID)
            if t.offerType == .introductory { trialEnds = t.expirationDate }
        }
        Pro.save(active: active, transactionID: originalID)
        isPro = active
        TrialReminder.update(trialEnds: trialEnds)
    }
}

/// "Your trial ends in 2 days" — promised on the paywall timeline.
enum TrialReminder {
    static let id = "pro.trialReminder"

    static func update(trialEnds: Date?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let trialEnds else { return }
        let fire = PaywallMath.reminderDate(trialEnds: trialEnds)
        guard fire > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your Daily Pro trial ends in 2 days"
        content.body = "It renews on " + trialEnds.formatted(date: .abbreviated, time: .omitted)
            + ". Cancel any time in Settings → Apple ID → Subscriptions."
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }
}
