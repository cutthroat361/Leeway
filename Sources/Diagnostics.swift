import AppKit
import Foundation

/// The text that "Copy diagnostics" puts on the clipboard for a bug report. It describes
/// Leeway, the Mac, the settings and each account's last refresh. It never includes a
/// session key, a token, an email address, an account's name or an organization's name
/// or ID, and it gives only the UTC offset, not the time zone's city.
enum Diagnostics {
    static let newIssueURL = URL(string: AppInfo.projectURL + "/issues/new?template=bug_report.yml")!

    static func copy(model: AccountsModel, settings: AppSettings) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(report(model: model, settings: settings), forType: .string)
    }

    static func report(model: AccountsModel, settings: AppSettings, now: Date = Date()) -> String {
        var lines: [String] = []
        func add(_ line: String = "") { lines.append(line) }

        add("Leeway diagnostics, \(timestamp(now))")
        add()
        add("App")
        add("- Leeway \(AppInfo.version), \(signature)")
        add("- Running as \(architecture)")
        add()
        add("Mac")
        add("- macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        add("- Model \(sysctlString("hw.model") ?? "unknown")")
        add("- Region \(Locale.current.identifier), \(TextFormat.uses24HourClock ? "24-hour" : "12-hour") clock, \(utcOffset(now))")
        add()
        add("Settings")
        add("- Menu bar: \(settings.showInMenuBar ? settings.barStyle.title : "hidden")"
            + ", shows \(choice(settings.display, settings))"
            + (settings.showIcon ? ", gauge icon" : "")
            + (settings.colorWhenHigh ? ", colors at 75% and 90%" : ""))
        add("- Widget shows \(choice(settings.widgetShows, settings))")
        add("- Refreshes every \(settings.refreshMinutes) min; daily update check \(settings.checkForUpdates ? "on" : "off")")
        add("- Alerts \(alertSummary(settings))")
        add()
        for (index, account) in settings.accounts.enumerated() {
            add("Account \(index + 1) of \(settings.accounts.count)")
            lines.append(contentsOf: accountLines(account, store: model.store(for: account.id), now: now))
            add()
        }
        add("Last usage response (field names only): \(UsageParser.lastResponseShape ?? "none yet")")
        return lines.joined(separator: "\n")
    }

    private static func accountLines(_ account: Account, store: UsageStore?, now: Date) -> [String] {
        var lines: [String] = []
        let signedIn: String
        switch account.authMethod {
        case .claudeCode:
            signedIn = ClaudeCodeCredentials.read() != nil ? "Claude Code login found" : "no Claude Code login found"
        case .browser, .sessionKey:
            signedIn = (store?.client.hasSessionKey ?? false) ? "session saved" : "not signed in"
        }
        lines.append("- Sign-in: \(account.authMethod.title) (\(signedIn))")
        if account.authMethod.usesWebSession {
            let count = store?.organizations.count ?? 0
            lines.append("- Organization: \(account.orgId.isEmpty ? "none chosen" : "chosen")"
                         + (count > 0 ? ", \(count) available" : ""))
        }
        guard let store = store else {
            lines.append("- Not loaded")
            return lines
        }
        lines.append("- Last update: \(store.lastUpdated.map { ago($0, now: now) } ?? "never")"
                     + (store.isLoading ? ", refreshing now" : ""))
        if store.windows.isEmpty {
            lines.append("- Limits: none")
        } else {
            let limits = store.windows.map { window -> String in
                let reset = window.resetsAt.map { " resets in " + TextFormat.countdown(to: $0, now: now) } ?? " no reset time"
                return "\(window.id) \(Int(window.utilization.rounded()))%" + reset
            }
            lines.append("- Limits: " + limits.joined(separator: "; "))
        }
        if let error = store.errorMessage {
            lines.append("- Last error: \(scrub(error))")
        }
        return lines
    }

    // MARK: Helpers

    private static func ago(_ date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "less than a minute ago" }
        if minutes < 120 { return "\(minutes) min ago" }
        return "\(minutes / 60) h ago"
    }

    /// Blanks out anything shaped like an ID or an email address.
    static func scrub(_ text: String) -> String {
        var result = text
        let patterns = [
            "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}",
            "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}",
            "sk-ant-[A-Za-z0-9_-]+",
        ]
        for pattern in patterns {
            result = result.replacingOccurrences(of: pattern, with: "[hidden]", options: .regularExpression)
        }
        return result
    }

    private static func choice(_ value: String, _ settings: AppSettings) -> String {
        if value == DisplayChoice.both { return settings.accounts.count > 1 ? "both accounts" : "the account" }
        if let index = settings.accounts.firstIndex(where: { $0.id == value }) { return "account \(index + 1)" }
        return "both accounts"
    }

    private static func alertSummary(_ settings: AppSettings) -> String {
        guard settings.alertsEnabled else { return "off" }
        var on: [String] = []
        if settings.alertAt75 { on.append("75%") }
        if settings.alertAt90 { on.append("90%") }
        if settings.alertAtLimit { on.append("limit") }
        if settings.paceWarning { on.append("pace") }
        if settings.notifyOnReset { on.append("session reset") }
        return on.isEmpty ? "on, none chosen" : "on: " + on.joined(separator: ", ")
    }

    private static var signature: String {
        guard let info = signingInfo() else { return "signature unreadable" }
        if let team = info[kSecCodeInfoTeamIdentifier as String] as? String {
            return "signed by Developer ID team \(team)"
        }
        return "signed for this Mac only (ad-hoc)"
    }

    private static func signingInfo() -> [String: Any]? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
              let staticCode = code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return nil }
        return info as? [String: Any]
    }

    private static var architecture: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #else
        let translated = sysctlInt("sysctl.proc_translated") == 1
        return translated ? "Intel (x86_64) under Rosetta" : "Intel (x86_64)"
        #endif
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlInt(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static func utcOffset(_ date: Date) -> String {
        let seconds = TimeZone.current.secondsFromGMT(for: date)
        let sign = seconds < 0 ? "-" : "+"
        let minutes = abs(seconds) / 60
        return String(format: "UTC%@%02d:%02d", sign, minutes / 60, minutes % 60)
    }
}
