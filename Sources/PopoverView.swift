import AppKit
import SwiftUI

enum UsageColors {
    static func bar(_ used: Double) -> Color {
        if used >= 90 { return .red }
        if used >= 75 { return .orange }
        return .accentColor
    }

    static func text(_ used: Double) -> Color {
        if used >= 90 { return .red }
        if used >= 75 { return .orange }
        return .primary
    }
}

struct PopoverView: View {
    @ObservedObject var model: AccountsModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: Updater = Updater.shared
    let onRefresh: () -> Void
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    // View state is declared without the @State attribute on purpose: newer Apple
    // command line tools treat @State as a macro whose plugin only ships with Xcode.
    private let _range = State<HistoryRange>(initialValue: .day)
    private var range: HistoryRange {
        get { _range.wrappedValue }
        nonmutating set { _range.wrappedValue = newValue }
    }
    private let _historyAccount = State<String>(initialValue: "")
    private var historyAccount: String {
        get { _historyAccount.wrappedValue }
        nonmutating set { _historyAccount.wrappedValue = newValue }
    }

    private var shown: [UsageStore] { model.displayed }
    private var now: Date { model.stores.first?.now ?? Date() }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if settings.accounts.count > 1 {
                displayPicker
            }
            updateBanner
            ForEach(Array(shown.enumerated()), id: \.element.accountId) { index, store in
                if index > 0 { Divider() }
                accountSection(store, showName: shown.count > 1)
            }
            if let store = historyStore, !store.windows.isEmpty {
                Divider()
                historySection(store)
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude usage")
                    .font(.system(size: 14, weight: .semibold))
                if shown.count == 1, let subtitle = shown.first?.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if model.isLoading {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Refreshing…")
                }
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            } else {
                Button(action: onRefresh) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text("Refresh")
                    }
                }
                .buttonStyle(BorderlessButtonStyle())
                .font(.system(size: 11))
                .help("Get the latest numbers from Claude now")
            }
        }
    }

    /// Both accounts, or just one. The menu bar follows the same choice.
    private var displayPicker: some View {
        Picker("Show", selection: $settings.display) {
            Text("Both").tag(DisplayChoice.both)
            ForEach(settings.accounts) { account in
                Text(account.displayName).tag(account.id)
            }
        }
        .pickerStyle(SegmentedPickerStyle())
        .labelsHidden()
        .help("Choose what the popover and the menu bar show")
    }

    private func accountSection(_ store: UsageStore, showName: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showName, let account = store.account {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(account.displayName)
                        .font(.system(size: 13, weight: .semibold))
                    if !store.subtitle.isEmpty {
                        Text(store.subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            if let message = store.errorMessage {
                errorBanner(message, needsSignIn: store.needsSignIn)
            }
            if store.windows.isEmpty {
                emptyState(store)
            } else {
                ForEach(store.visibleWindows) { window in
                    WindowRow(window: window, now: store.now)
                }
            }
        }
    }

    /// The account whose history the chart shows.
    private var historyStore: UsageStore? {
        if shown.count == 1 { return shown.first }
        return shown.first { $0.accountId == historyAccount && !$0.windows.isEmpty }
            ?? shown.first { !$0.windows.isEmpty }
    }

    /// Shown only while a new version is available or being installed.
    @ViewBuilder private var updateBanner: some View {
        switch updater.status {
        case .available(let version):
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundColor(.accentColor)
                Text("Leeway \(version) is available")
                    .font(.system(size: 12))
                Spacer()
                Button("Update now") { updater.installUpdate() }
                    .controlSize(.small)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
        case .downloading(let version), .installing(let version):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Installing Leeway \(version). It will reopen by itself.")
                    .font(.system(size: 12))
                Spacer()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
        case .failed(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text(message)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        default:
            EmptyView()
        }
    }

    private func errorBanner(_ message: String, needsSignIn: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                if needsSignIn {
                    Button("Open Settings", action: onOpenSettings)
                        .controlSize(.small)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
    }

    @ViewBuilder private func emptyState(_ store: UsageStore) -> some View {
        if store.isLoading {
            Text("Checking your usage…")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        } else if store.errorMessage == nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(settings.accounts.count > 1
                     ? "Connect this account to see its limits here."
                     : "Connect your Claude account to see your limits here.")
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Connect account", action: onOpenSettings)
            }
        }
    }

    private func historySection(_ store: UsageStore) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if shown.count > 1 {
                    Picker("History for", selection: Binding(
                        get: { store.accountId },
                        set: { historyAccount = $0 })) {
                        ForEach(shown.filter { !$0.windows.isEmpty }, id: \.accountId) { option in
                            Text(option.account?.displayName ?? "Account").tag(option.accountId)
                        }
                    }
                    .pickerStyle(MenuPickerStyle())
                    .labelsHidden()
                    .fixedSize()
                    .help("Whose history the chart shows")
                } else {
                    Text("History")
                        .font(.system(size: 12, weight: .semibold))
                }
                Spacer()
                Picker("History range", selection: _range.projectedValue) {
                    ForEach(HistoryRange.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(SegmentedPickerStyle())
                .labelsHidden()
                .frame(width: 150)
            }
            HistoryChart(points: store.history.samples(in: range, now: store.now), range: range, now: store.now)
                .frame(height: 90)
            HStack(spacing: 14) {
                legend(color: .accentColor, label: "Session")
                legend(color: Color.primary.opacity(0.5), label: "Weekly")
            }
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
    }

    private func legend(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Capsule()
                .fill(color)
                .frame(width: 12, height: 3)
            Text(label)
        }
    }

    private var footer: some View {
        HStack {
            Text("Leeway \(AppInfo.version) · \(TextFormat.updatedAgo(shown.compactMap { $0.lastUpdated }.max(), now: now))")
                .font(.system(size: 11))
                .lineLimit(1)
                .foregroundColor(.secondary)
            Spacer()
            Button("Settings", action: onOpenSettings)
                .controlSize(.small)
            Button("Quit", action: onQuit)
                .controlSize(.small)
        }
    }
}

struct WindowRow: View {
    let window: UsageWindow
    let now: Date

    var body: some View {
        let pace = window.pace(now: now)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(TextFormat.percent(window.used)) used")
                    .font(Font.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundColor(UsageColors.text(window.used))
            }
            UsageBar(value: window.used, marker: window.elapsedFraction(now: now))
            footer(pace: pace)
                .font(.system(size: 11))
        }
    }

    /// The reset time, with the pace beside it. A long warning such as "Runs out around
    /// Sun 8:59 AM" goes on a line of its own, so the reset time never wraps.
    @ViewBuilder private func footer(pace: Pace?) -> some View {
        let reset = resetText
        if let pace = pace {
            let paceText = PaceText.text(for: pace, now: now)
            if WindowRow.fitsOnOneLine(reset, paceText) {
                HStack(alignment: .firstTextBaseline) {
                    Text(reset)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(paceText)
                        .foregroundColor(PaceText.color(for: pace.level))
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(reset)
                        .foregroundColor(.secondary)
                    Text(paceText)
                        .foregroundColor(PaceText.color(for: pace.level))
                }
            }
        } else {
            Text(reset)
                .foregroundColor(.secondary)
        }
    }

    /// The popover is 340 points wide with 16 points of padding on each side.
    private static let lineWidth: CGFloat = 340 - 32

    private static func fitsOnOneLine(_ left: String, _ right: String) -> Bool {
        let font = NSFont.systemFont(ofSize: 11)
        let width = { (text: String) in (text as NSString).size(withAttributes: [.font: font]).width }
        return width(left) + width(right) + 16 <= lineWidth
    }

    private var resetText: String {
        guard let reset = window.resetsAt, reset > now else { return TextFormat.resetLine(nil, now: now) }
        return "\(TextFormat.resetLine(reset, now: now)), in \(TextFormat.countdown(to: reset, now: now))"
    }
}

/// A usage bar with a tick that marks how much of the window has passed.
/// Fill to the left of the tick means you're under pace.
struct UsageBar: View {
    let value: Double
    let marker: Double?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(UsageColors.bar(value))
                    .frame(width: CGFloat(min(max(value, 0), 100) / 100) * geometry.size.width)
                if let marker = marker {
                    Rectangle()
                        .fill(Color.primary.opacity(0.6))
                        .frame(width: 2, height: geometry.size.height + 6)
                        .offset(x: CGFloat(marker) * geometry.size.width - 1)
                }
            }
        }
        .frame(height: 6)
        .help("The tick shows how much of this window has passed. Staying left of it means you're under pace.")
    }
}

enum PaceText {
    static func text(for pace: Pace, now: Date) -> String {
        switch pace.level {
        case .atLimit:
            return "Limit reached"
        case .runningOut:
            if let hit = pace.limitDate {
                return "Runs out around \(TextFormat.when(hit, now: now))"
            }
            return "Ahead of pace"
        case .tight:
            return "Cutting it close"
        case .steady:
            return "On pace"
        case .relaxed:
            return "Plenty left"
        }
    }

    static func color(for level: Pace.Level) -> Color {
        switch level {
        case .atLimit, .runningOut: return .red
        case .tight: return .orange
        case .steady, .relaxed: return .secondary
        }
    }
}

struct HistoryChart: View {
    let points: [HistoryPoint]
    let range: HistoryRange
    let now: Date

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                ForEach([0.0, 50.0, 100.0], id: \.self) { level in
                    gridLine(level, size: geometry.size)
                        .stroke(Color.primary.opacity(level == 0 ? 0.25 : 0.08), lineWidth: 1)
                }
                Text("100%")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                    .position(x: geometry.size.width - 14, y: yPosition(100, geometry.size) + 7)
                Text("50%")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                    .position(x: geometry.size.width - 12, y: yPosition(50, geometry.size) + 7)
                line(\.w, size: geometry.size)
                    .stroke(Color.primary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                line(\.s, size: geometry.size)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                if points.count < 2 {
                    Text("The chart fills in as Leeway runs.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
        }
    }

    private func gridLine(_ level: Double, size: CGSize) -> Path {
        Path { path in
            let y = yPosition(level, size)
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
        }
    }

    private func line(_ key: KeyPath<HistoryPoint, Double?>, size: CGSize) -> Path {
        Path { path in
            let start = now.addingTimeInterval(-range.seconds)
            let gapLimit = max(3600, range.seconds / 48)
            var drawing = false
            var lastTime: Date? = nil
            for point in points {
                guard let value = point[keyPath: key] else {
                    drawing = false
                    continue
                }
                let x = CGFloat(point.t.timeIntervalSince(start) / range.seconds) * size.width
                let location = CGPoint(x: x, y: yPosition(value, size))
                let isGap = lastTime.map { point.t.timeIntervalSince($0) > gapLimit } ?? false
                if !drawing || isGap {
                    path.move(to: location)
                    drawing = true
                } else {
                    path.addLine(to: location)
                }
                lastTime = point.t
            }
        }
    }

    private func yPosition(_ value: Double, _ size: CGSize) -> CGFloat {
        let inset: CGFloat = 3
        let clamped = CGFloat(min(max(value, 0), 100))
        return inset + (size.height - inset * 2) * (1 - clamped / 100)
    }
}
