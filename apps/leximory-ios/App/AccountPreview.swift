#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import LeximoryCore

struct AccountPreview: View {
    let playback: PlaybackController
    @State private var session = AccountSession(configuration: AppConfiguration(apiURL: URL(string: "https://account-preview.invalid")!, supabaseURL: URL(string: "https://account-preview.invalid")!, anonKey: "preview"))
    @State private var wallpapers = HomeWallpaperStore(namespace: "account-fixture")
    var body: some View {
        if let url = Bundle.main.url(forResource: "account-preview", withExtension: "json"),
           let data = try? Data(contentsOf: url), let details = try? previewDetails(data) {
            SettingsView(session: session, workspace: SettingsWorkspace(owner: ObjectIdentifier(wallpapers), wallpapers: wallpapers,
                webPage: { nil }, clearHistory: {}), preview: details)
                .onAppear { if ProcessInfo.processInfo.arguments.contains("--vocabulary-level-preview") { session.settingsPath = [.vocabularyLevel] } }
        }
    }
    private func previewDetails(_ data: Data) throws -> AccountSettings {
        var value = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--account-quota-reset"), var definitions = value["definitions"] as? [String: Any] {
            definitions["used"] = 0
            definitions["resetsIn"] = -2
            value["definitions"] = definitions
        }
        if arguments.contains("--membership-active") || arguments.contains("--membership-cancelled") || arguments.contains("--membership-grace") || arguments.contains("--membership-retry") {
            value["plan"] = "bilingual"
            value["planLabel"] = "Bilingual—双语者"
        }
        if arguments.contains(where: { $0.hasPrefix("--membership-") }) {
            let status = arguments.contains("--membership-grace") ? "gracePeriod" : arguments.contains("--membership-retry") ? "billingRetry" : arguments.contains("--membership-expired") ? "expired" : arguments.contains("--membership-revoked") ? "revoked" : "active"
            value["membership"] = ["provider": "appStore", "status": status, "expiresAt": "2026-11-17T12:00:00Z", "autoRenews": !arguments.contains("--membership-cancelled")]
        }
        return try JSONDecoder().decode(AccountSettings.self, from: JSONSerialization.data(withJSONObject: value))
    }
}
#endif
