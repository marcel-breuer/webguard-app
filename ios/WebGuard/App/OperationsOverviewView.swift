import Foundation
import SwiftUI

struct OperationsOverviewView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    OverviewIntro(overview: appState.overview)
                    OverviewDataStateCard()

                    if let onCall = appState.overview.onCall,
                       !onCall.onCallNow.isEmpty || !onCall.myNextShifts.isEmpty {
                        OnCallCard(summary: onCall)
                    }

                    if appState.monitoringLoadState == .loading,
                       appState.overview.summary.total == 0 {
                        OverviewLoadingState()
                    } else if appState.overview.summary.total == 0 {
                        OverviewEmptyState()
                    } else {
                        HealthSummaryCard(summary: appState.overview.summary, state: appState.overview.overallState)

                        OverviewTrendCard(overview: appState.overview)

                        DeliveryFailureCard(count: appState.overview.failedDeliveryCount)

                        if !appState.overview.attention.isEmpty {
                            AttentionCard(items: appState.overview.attention, monitors: appState.monitors)
                        }

                        ServiceLandscapeCard(services: appState.overview.services)

                        if !appState.overview.maintenance.isEmpty {
                            MaintenanceContextCard(items: appState.overview.maintenance, monitors: appState.monitors)
                        }

                        if !appState.overview.recentIncidents.isEmpty {
                            RecentIncidentsCard(items: appState.overview.recentIncidents, monitors: appState.monitors)
                        }

                        NextActionCard(overview: appState.overview)
                    }
                }
                .padding(20)
                .webGuardContentWidth(1080)
            }
            .accessibilityIdentifier(WebGuardAccessibilityID.overview)
            .webGuardScreen()
            .refreshable {
                await appState.refreshOverview()
            }
            .task {
                if appState.overview.services.isEmpty && !appState.monitors.isEmpty {
                    await appState.refreshOverview()
                }
            }
            .navigationTitle("Übersicht")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Image(systemName: "bell.badge")
                        .foregroundStyle(Brand.accent)
                        .accessibilityLabel("Benachrichtigungen")
                }
            }
        }
    }
}

private struct OverviewDataStateCard: View {
    @EnvironmentObject private var appState: AppState

    private var state: OverviewDataState {
        if appState.isOffline {
            return .offline
        }

        switch appState.monitoringLoadState {
        case .loading, .refreshing:
            return .loading
        case .failed:
            return .failed
        case .stale:
            return .stale
        case .idle, .loaded, .empty:
            return appState.isMonitoringDataStale ? .stale : .current
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: state.symbolName)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(state.color)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(state.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Brand.text)
                Text(state.message(lastRefreshAt: appState.lastMonitoringRefreshAt))
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
            }

            Spacer(minLength: 12)

            if state.canRetry {
                Button("Aktualisieren") {
                    Task {
                        await appState.refreshOverview()
                    }
                }
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Brand.accent)
                .disabled(appState.monitoringLoadState == .refreshing)
            } else if state == .loading {
                ProgressView()
                    .tint(Brand.accent)
            }
        }
        .webGuardCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewDataState)
    }
}

private enum OverviewDataState: Equatable {
    case current
    case loading
    case stale
    case offline
    case failed

    var title: String {
        switch self {
        case .current: return String(localized: "Daten aktuell")
        case .loading: return String(localized: "Übersicht wird aktualisiert")
        case .stale: return String(localized: "Daten möglicherweise veraltet")
        case .offline: return String(localized: "Offline – letzter bekannter Stand")
        case .failed: return String(localized: "Keine aktuelle Übersicht verfügbar")
        }
    }

    var symbolName: String {
        switch self {
        case .current: return "checkmark.circle.fill"
        case .loading: return "arrow.triangle.2.circlepath"
        case .stale: return "clock.badge.exclamationmark"
        case .offline: return "wifi.slash"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .current: return Brand.successText
        case .loading: return Brand.accent
        case .stale: return Brand.degradedText
        case .offline, .failed: return Brand.dangerText
        }
    }

    var canRetry: Bool {
        switch self {
        case .stale, .offline, .failed: return true
        case .current, .loading: return false
        }
    }

    func message(lastRefreshAt: Date?) -> String {
        guard let lastRefreshAt else {
            return String(localized: "Noch keine erfolgreiche Synchronisierung.")
        }

        return String(localized: "Zuletzt synchronisiert \(lastRefreshAt.formatted(date: .abbreviated, time: .shortened))")
    }
}

private struct OverviewLoadingState: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProgressView()
                .tint(Brand.accent)
            Text("Operative Übersicht wird geladen")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(Brand.text)
            Text("Sobald WebGuard aktuelle Daten liefert, erscheinen Zustand und nächste Aktionen hier.")
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Brand.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .webGuardCard()
        .accessibilityElement(children: .combine)
    }
}

private struct OverviewIntro: View {
    let overview: MobileOverviewPayload

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(stateColor)
                    .frame(width: 9, height: 9)
                Text("SYSTEMSIGNAL")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(stateColor)
            }

            Text("Signal Room")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundStyle(Brand.text)

            Text(overview.summary.down + overview.summary.unknown > 0
                ? String(localized: "Einige Dienste benötigen deine Aufmerksamkeit.")
                : String(localized: "Alle wichtigen Dienste sind unter Kontrolle."))
                .font(.system(size: 16, design: .rounded))
                .foregroundStyle(Brand.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .webGuardPanel()
    }

    private var stateColor: Color {
        switch overview.overallState {
        case .healthy: return Brand.successText
        case .degraded: return Brand.dangerText
        case .attention: return Brand.degradedText
        case .new: return Brand.accent
        }
    }
}

private struct OverviewEmptyState: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Brand.accent)
                .frame(width: 56, height: 56)
                .background(Brand.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: Brand.insetRadius, style: .continuous))

            Text("Noch keine Monitorings")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(Brand.text)
            Text("Sobald dein Account Monitorings enthält, erscheint hier die operative Übersicht.")
                .font(.system(size: 15, design: .rounded))
                .foregroundStyle(Brand.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .webGuardCard()
    }
}

private struct HealthSummaryCard: View {
    let summary: OverviewSummary
    let state: OverviewState

    private var percentage: Double {
        guard summary.total > 0 else { return 0 }
        return Double(summary.healthy) / Double(summary.total)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(Brand.border, lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: percentage)
                        .stroke(stateColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text("\(Int(percentage * 100))%")
                            .font(.system(size: 25, weight: .black, design: .rounded))
                            .foregroundStyle(Brand.text)
                        Text("gesund")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Brand.mutedText)
                    }
                }
                .frame(width: 110, height: 110)

                VStack(alignment: .leading, spacing: 6) {
                    Text("GESAMT · \(summary.total)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(Brand.mutedText)
                    Text(stateTitle)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(Brand.text)
                    Text(stateDescription)
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(Brand.mutedText)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                SummaryMetric(label: String(localized: "Up"), value: summary.healthy, tone: .up)
                SummaryMetric(label: String(localized: "Down"), value: summary.down, tone: .down)
                SummaryMetric(label: String(localized: "Unknown"), value: summary.unknown, tone: .unknown)
                SummaryMetric(label: String(localized: "Wartung"), value: summary.maintenance, tone: .maintenance)
                SummaryMetric(label: String(localized: "Pausiert"), value: summary.paused, tone: .unknown)
            }
        }
        .webGuardCard()
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewHealthSummary)
    }

    private var stateColor: Color {
        switch state {
        case .healthy: return Brand.successText
        case .degraded: return Brand.dangerText
        case .attention: return Brand.degradedText
        case .new: return Brand.accent
        }
    }

    private var stateTitle: String {
        switch state {
        case .healthy: return String(localized: "Alles im grünen Bereich")
        case .degraded: return String(localized: "Systemsignal beeinträchtigt")
        case .attention: return String(localized: "Prüfung empfohlen")
        case .new: return String(localized: "Übersicht wird vorbereitet")
        }
    }

    private var stateDescription: String {
        switch state {
        case .healthy: return String(localized: "Keine offenen Statusprobleme erkannt.")
        case .degraded: return String(localized: "Mindestens ein Monitoring ist derzeit ausgefallen.")
        case .attention: return String(localized: "Mindestens ein Monitoring liefert kein aktuelles Signal.")
        case .new: return String(localized: "Lege ein Monitoring an, um den Systemzustand zu sehen.")
        }
    }
}

private struct SummaryMetric: View {
    let label: String
    let value: Int
    let tone: MonitorTone

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)")
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundStyle(tone.textColor)
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Brand.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct OverviewTrendCard: View {
    @EnvironmentObject private var appState: AppState
    let overview: MobileOverviewPayload

    private var points: [OverviewTrendPoint] {
        Array(overview.trend.sorted { $0.date < $1.date }.suffix(7))
    }

    var body: some View {
        DashboardSection(title: String(localized: "Live-Uptime-Trend"), subtitle: String(localized: "Letzte 7 Tage")) {
            if points.isEmpty {
                Text("Für diesen Zeitraum liegen noch keine Trenddaten vor.")
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(points) { point in
                        VStack(spacing: 6) {
                            if let uptimePercentage = point.uptimePercentage, point.hasData {
                                Text(uptimeLabel(uptimePercentage))
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(pointColor(point))
                                    .lineLimit(1)
                            } else {
                                Text("—")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(pointColor(point))
                            }

                            RoundedRectangle(cornerRadius: 5)
                                .fill(pointColor(point).opacity(point.hasData ? 0.9 : 0.25))
                                .frame(maxWidth: .infinity)
                                .frame(height: barHeight(point))

                            Text(point.label)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(Brand.mutedText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(accessibilityLabel(for: point))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 100, alignment: .bottom)
            }

            if let freshnessMessage {
                Label(freshnessMessage, systemImage: appState.isOffline ? "wifi.slash" : "clock.arrow.circlepath")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Brand.degradedText)
                    .padding(.top, 4)
            }
        }
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewUptimeTrend)
    }

    private var freshnessMessage: String? {
        if appState.isOffline {
            return String(localized: "Offline: zuletzt synchronisierte Trendwerte")
        }

        if appState.isMonitoringDataStale {
            return String(localized: "Trendwerte möglicherweise veraltet")
        }

        return nil
    }

    private func uptimeLabel(_ percentage: Double) -> String {
        "\(percentage.formatted(.number.precision(.fractionLength(1))))%"
    }

    private func barHeight(_ point: OverviewTrendPoint) -> CGFloat {
        guard point.hasData, let percentage = point.uptimePercentage else {
            return 8
        }

        return max(8, min(100, CGFloat(max(0, percentage)) / 100 * 64))
    }

    private func pointColor(_ point: OverviewTrendPoint) -> Color {
        guard point.hasData, let percentage = point.uptimePercentage else {
            return Brand.noDataFill
        }

        if percentage >= 99 {
            return Brand.successFill
        }

        if percentage >= 95 {
            return Brand.degradedFill
        }

        return Brand.dangerFill
    }

    private func accessibilityLabel(for point: OverviewTrendPoint) -> String {
        guard point.hasData, let percentage = point.uptimePercentage else {
            return String(localized: "\(point.label): keine Daten")
        }

        return String(localized: "\(point.label): \(uptimeLabel(percentage)) Uptime")
    }
}

private struct DeliveryFailureCard: View {
    let count: Int

    var body: some View {
        DashboardSection(
            title: String(localized: "Zustellqualität"),
            subtitle: count > 0 ? String(localized: "Aufmerksamkeit erforderlich") : String(localized: "Keine fehlgeschlagenen Zustellungen")
        ) {
            if count > 0 {
                NavigationLink {
                    NotificationsView()
                } label: {
                    metricContent
                }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet das Benachrichtigungscenter")
            } else {
                metricContent
            }
        }
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewDeliveryFailures)
    }

    private var metricContent: some View {
        HStack(spacing: 12) {
            Image(systemName: count > 0 ? "exclamationmark.arrow.triangle.2.circlepath" : "checkmark.circle.fill")
                .foregroundStyle(count > 0 ? Brand.dangerText : Brand.successText)
                .frame(width: 38, height: 38)
                .background(count > 0 ? Brand.dangerBackground : Brand.successBackground)
                .clipShape(RoundedRectangle(cornerRadius: Brand.controlRadius, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("\(count)")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(count > 0 ? Brand.dangerText : Brand.successText)
                Text(count == 1 ? String(localized: "fehlgeschlagene Zustellung") : String(localized: "fehlgeschlagene Zustellungen"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
            }

            Spacer()

            if count > 0 {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.mutedText)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(count == 0 ? String(localized: "Keine fehlgeschlagenen Zustellungen") : String(localized: "\(count) fehlgeschlagene Zustellungen"))
    }
}

private struct AttentionCard: View {
    let items: [OverviewAttention]
    let monitors: [KnownMonitor]

    var body: some View {
        DashboardSection(title: String(localized: "Aufmerksamkeit"), subtitle: String(localized: "Nächste sinnvolle Aktion")) {
            ForEach(items) { item in
                if let monitor = monitor(for: item) {
                    NavigationLink {
                        MonitoringDetailView(monitor: monitor)
                    } label: {
                        AttentionRow(item: item)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(WebGuardAccessibilityID.attention(item.id))
                } else {
                    AttentionRow(item: item)
                        .accessibilityIdentifier(WebGuardAccessibilityID.attention(item.id))
                }
            }
        }
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewAttention)
    }

    private func monitor(for item: OverviewAttention) -> KnownMonitor? {
        guard let id = item.monitoringID else { return nil }
        return monitors.first { $0.id == id }
    }
}

private struct AttentionRow: View {
    let item: OverviewAttention

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.type == "incident" || item.type == "down" ? "exclamationmark.triangle.fill" : "questionmark.circle.fill")
                .foregroundStyle(item.type == "incident" || item.type == "down" ? Brand.dangerText : Brand.degradedText)
                .frame(width: 34, height: 34)
                .background(item.type == "incident" || item.type == "down" ? Brand.dangerBackground : Brand.degradedBackground)
                .clipShape(RoundedRectangle(cornerRadius: Brand.controlRadius, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.monitoringName ?? String(localized: "Benachrichtigungszustellung"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Brand.text)
                Text(item.monitoringTarget ?? (item.count.map { String(localized: "\($0) fehlgeschlagene Zustellungen") } ?? String(localized: "Status prüfen")))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
                    .lineLimit(1)
            }

            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.mutedText)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

private struct ServiceLandscapeCard: View {
    let services: [OverviewService]

    var body: some View {
        DashboardSection(title: String(localized: "Service-Landkarte"), subtitle: String(localized: "\(services.count) sichtbare Monitorings")) {
            ForEach(groupedServices, id: \.key) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.key)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(Brand.mutedText)
                    ForEach(group.value) { service in
                        NavigationLink {
                            MonitoringDetailView(monitor: KnownMonitor(
                                id: service.id,
                                name: service.name,
                                target: service.target,
                                status: service.status,
                                lastSeenAt: service.lastCheckedAt ?? Date()
                            ))
                        } label: {
                            ServiceLandscapeRow(service: service)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(WebGuardAccessibilityID.service(service.id))
                    }
                }
                .padding(.bottom, 5)
            }
        }
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewServiceLandscape)
    }

    private var groupedServices: [(key: String, value: [OverviewService])] {
        Dictionary(grouping: services, by: \.group)
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
    }
}

private struct ServiceLandscapeRow: View {
    let service: OverviewService

    var body: some View {
        HStack(spacing: 11) {
            Circle()
                .fill(service.tone.fillColor)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(service.name)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Brand.text)
                    .lineLimit(1)
                Text(service.target)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                WebGuardStatusBadge(tone: service.tone, label: nil)
                if let responseTimeMs = service.responseTimeMs {
                    Text("\(Int(responseTimeMs)) ms")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Brand.mutedText)
                }
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.mutedText)
        }
        .padding(12)
        .background(Brand.mutedSurface)
        .clipShape(RoundedRectangle(cornerRadius: Brand.insetRadius, style: .continuous))
    }
}

private struct MaintenanceContextCard: View {
    let items: [OverviewMaintenance]
    let monitors: [KnownMonitor]

    var body: some View {
        DashboardSection(title: String(localized: "Maintenance"), subtitle: String(localized: "Aktiv und bevorstehend")) {
            ForEach(items) { item in
                NavigationLink {
                    MonitoringDetailView(monitor: monitor(for: item))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "calendar.badge.clock")
                            .foregroundStyle(Brand.maintenanceText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.monitoringName)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(Brand.text)
                            Text(item.startsAt?.formatted(date: .abbreviated, time: .shortened) ?? String(localized: "Zeitplan nicht verfügbar"))
                                .font(.system(size: 12, design: .rounded))
                                .foregroundStyle(Brand.mutedText)
                        }
                        Spacer()
                        Text(item.status == "active" ? String(localized: "Aktiv") : String(localized: "Bevorstehend"))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Brand.maintenanceText)
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func monitor(for item: OverviewMaintenance) -> KnownMonitor {
        monitors.first { $0.id == item.monitoringID }
            ?? KnownMonitor(id: item.monitoringID, name: item.monitoringName, target: item.monitoringTarget, status: "maintenance", lastSeenAt: item.startsAt ?? Date())
    }
}

private struct OnCallCard: View {
    let summary: OnCallSummary

    var body: some View {
        DashboardSection(title: String(localized: "Bereitschaft"), subtitle: String(localized: "Aktuell und als Nächstes")) {
            ForEach(summary.onCallNow) { assignment in
                HStack(spacing: 12) {
                    Image(systemName: "person.fill")
                        .foregroundStyle(Brand.accent)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(assignment.userName)
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Brand.text)
                        Text("\(assignment.scheduleName) · \(assignment.teamName)")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(Brand.mutedText)
                    }
                    Spacer(minLength: 8)
                    Text("Jetzt")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Brand.successText)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("\(WebGuardAccessibilityID.overviewOnCall).\(assignment.scheduleID)")
            }

            if !summary.myNextShifts.isEmpty {
                Text("Meine nächsten Schichten")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Brand.text)

                ForEach(summary.myNextShifts) { shift in
                    HStack(spacing: 12) {
                        Image(systemName: "calendar")
                            .foregroundStyle(Brand.accent)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(shift.scheduleName) · \(shift.teamName)")
                                .font(.system(size: 12, design: .rounded))
                                .foregroundStyle(Brand.mutedText)
                            Text("\(shift.startsAt.formatted(date: .abbreviated, time: .shortened))–\(shift.endsAt.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 12, design: .rounded))
                                .foregroundStyle(Brand.mutedText)
                        }
                        Spacer(minLength: 8)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("\(WebGuardAccessibilityID.overviewOnCall).\(shift.id)")
                }
            }
        }
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewOnCall)
    }
}

private struct RecentIncidentsCard: View {
    let items: [OverviewIncident]
    let monitors: [KnownMonitor]

    var body: some View {
        DashboardSection(title: String(localized: "Letzte Incidents"), subtitle: String(localized: "Aktuelle Vorfälle und Recoveries")) {
            ForEach(items) { item in
                if let monitor = monitors.first(where: { $0.id == item.monitoringID }) {
                    NavigationLink {
                        MonitoringDetailView(monitor: monitor)
                    } label: {
                        incidentRow(item)
                    }
                    .buttonStyle(.plain)
                } else {
                    incidentRow(item)
                }
            }
        }
    }

    private func incidentRow(_ item: OverviewIncident) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.resolved ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(item.resolved ? Brand.successText : Brand.dangerText)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.monitoringName ?? String(localized: "Unbekanntes Monitoring"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Brand.text)
                Text(item.resolved ? String(localized: "Wiederhergestellt") : String(localized: "Offener Incident"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
            }
            Spacer()
            Text((item.upAt ?? item.downAt)?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Brand.mutedText)
        }
        .padding(.vertical, 8)
    }
}

private struct NextActionCard: View {
    let overview: MobileOverviewPayload

    var body: some View {
        Group {
            if overview.recommendedAction == "notifications" {
                NavigationLink {
                    NotificationsView()
                } label: {
                    cardContent
                }
                .buttonStyle(.plain)
            } else {
                cardContent
            }
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NÄCHSTE AKTION")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(Brand.accent)
                    Text(actionTitle)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Brand.text)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .foregroundStyle(Brand.accent)
                    .frame(width: 38, height: 38)
                    .background(Brand.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: Brand.controlRadius, style: .continuous))
            }
            Text("Nutze die Übersicht, um den operativen Zustand deines Accounts schnell zu beurteilen.")
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Brand.mutedText)
        }
        .padding(20)
        .webGuardPanel()
        .accessibilityIdentifier(WebGuardAccessibilityID.overviewNextAction)
    }

    private var actionTitle: String {
        switch overview.recommendedAction {
        case "incidents": return String(localized: "Offene Incidents prüfen")
        case "unknown": return String(localized: "Unklare Monitorings prüfen")
        case "notifications": return String(localized: "Benachrichtigungszustellung prüfen")
        case "maintenance": return String(localized: "Maintenance-Zeitplan prüfen")
        case "create": return String(localized: "Erstes Monitoring anlegen")
        default: return String(localized: "Monitorings beobachten")
        }
    }
}

private struct DashboardSection<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(Brand.text)
                Text(subtitle)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
            }
            .padding(.bottom, 10)

            content
        }
        .webGuardCard()
    }
}
