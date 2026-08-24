import SwiftUI

/// A free-team install stops opening after seven days, silently — the worst
/// possible way to find out. The expiry date is sitting in the embedded
/// provisioning profile, so the app reads it and says so BEFORE it happens,
/// with enough lead to plug in: prevention beats a dead icon on a gym morning.
enum Provisioning {
    static let expiry: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1) else { return nil }
        guard let r = text.range(of: "<key>ExpirationDate</key>") else { return nil }
        let after = text[r.upperBound...]
        guard let open = after.range(of: "<date>"),
              let close = after.range(of: "</date>") else { return nil }
        let f = ISO8601DateFormatter()
        return f.date(from: String(after[open.upperBound..<close.lowerBound]))
    }()

    /// Days until this install stops opening, or nil when unknown/plenty.
    static var daysLeft: Int? {
        guard let e = expiry else { return nil }
        let d = Calendar.current.dateComponents([.day], from: Date(), to: e).day ?? 0
        return d <= 3 ? max(0, d) : nil
    }
}

struct ExpiryBanner: View {
    let days: Int
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "cable.connector")
                .font(.system(size: 15, weight: .bold)).foregroundStyle(.orange)
            Text(days == 0
                 ? "This install expires today — plug the phone into the Mac to renew it."
                 : "This install expires in \(days) day\(days == 1 ? "" : "s") — plug into the Mac when convenient.")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Color.orange.opacity(0.14))
        .overlay(Rectangle().fill(Color.orange.opacity(0.5)).frame(height: 1), alignment: .bottom)
    }
}
