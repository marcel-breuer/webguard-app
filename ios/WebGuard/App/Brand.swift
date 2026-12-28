import SwiftUI

enum Brand {
    static let background = Color(red: 243.0 / 255.0, green: 244.0 / 255.0, blue: 249.0 / 255.0)
    static let surface = Color.white
    static let mutedSurface = Color(red: 238.0 / 255.0, green: 240.0 / 255.0, blue: 246.0 / 255.0)
    static let selectedSurface = Color(red: 231.0 / 255.0, green: 233.0 / 255.0, blue: 243.0 / 255.0)
    static let text = Color(red: 19.0 / 255.0, green: 20.0 / 255.0, blue: 29.0 / 255.0)
    static let mutedText = Color(red: 76.0 / 255.0, green: 80.0 / 255.0, blue: 104.0 / 255.0)
    static let border = Color(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 45.0 / 255.0).opacity(0.08)
    static let controlBorder = Color(red: 136.0 / 255.0, green: 138.0 / 255.0, blue: 153.0 / 255.0)
    static let increasedContrastBorder = Color(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 45.0 / 255.0).opacity(0.22)
    static let panelHairline = Color(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 45.0 / 255.0).opacity(0.05)
    static let panelShadow = Color(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 45.0 / 255.0)
    static let accent = Color(red: 126.0 / 255.0, green: 34.0 / 255.0, blue: 206.0 / 255.0)
    static let accentStrong = Color(red: 107.0 / 255.0, green: 33.0 / 255.0, blue: 168.0 / 255.0)
    static let accentSoft = Color(red: 126.0 / 255.0, green: 34.0 / 255.0, blue: 206.0 / 255.0).opacity(0.06)

    static let successBackground = Color(red: 228.0 / 255.0, green: 243.0 / 255.0, blue: 235.0 / 255.0)
    static let successText = Color(red: 23.0 / 255.0, green: 97.0 / 255.0, blue: 62.0 / 255.0)
    static let successFill = Color(red: 21.0 / 255.0, green: 147.0 / 255.0, blue: 90.0 / 255.0)
    static let dangerBackground = Color(red: 251.0 / 255.0, green: 235.0 / 255.0, blue: 234.0 / 255.0)
    static let dangerText = Color(red: 163.0 / 255.0, green: 45.0 / 255.0, blue: 41.0 / 255.0)
    static let dangerFill = Color(red: 217.0 / 255.0, green: 45.0 / 255.0, blue: 42.0 / 255.0)
    static let degradedBackground = Color(red: 248.0 / 255.0, green: 240.0 / 255.0, blue: 220.0 / 255.0)
    static let degradedText = Color(red: 118.0 / 255.0, green: 82.0 / 255.0, blue: 10.0 / 255.0)
    static let degradedFill = Color(red: 194.0 / 255.0, green: 124.0 / 255.0, blue: 0.0)
    static let maintenanceBackground = Color(red: 235.0 / 255.0, green: 235.0 / 255.0, blue: 240.0 / 255.0)
    static let maintenanceText = Color(red: 80.0 / 255.0, green: 84.0 / 255.0, blue: 109.0 / 255.0)
    static let maintenanceFill = maintenanceText
    static let noDataFill = Color(red: 211.0 / 255.0, green: 214.0 / 255.0, blue: 226.0 / 255.0)

    static func monitoringTagDot(_ value: String?) -> Color {
        guard let value, value.count == 7, value.hasPrefix("#"),
              let hex = UInt32(value.dropFirst(), radix: 16) else {
            return maintenanceFill
        }

        return Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    static let panelRadius: CGFloat = 18
    static let insetRadius: CGFloat = 12
    static let controlRadius: CGFloat = 10
}

enum WebGuardAccessibilityID {
    static let mainNavigation = "webguard.navigation.main"
    static let notificationNavigation = "webguard.navigation.notifications"
    static let overview = "webguard.overview"
    static let overviewDataState = "webguard.overview.data-state"
    static let overviewHealthSummary = "webguard.overview.health-summary"
    static let overviewUptimeTrend = "webguard.overview.uptime-trend"
    static let overviewDeliveryFailures = "webguard.overview.delivery-failures"
    static let overviewAttention = "webguard.overview.attention"
    static let overviewServiceLandscape = "webguard.overview.service-landscape"
    static let overviewOnCall = "webguard.overview.on-call"
    static let overviewNextAction = "webguard.overview.next-action"
    static let monitoringList = "webguard.monitorings"
    static let monitoringSearch = "webguard.monitorings.search"
    static let monitoringTagFilter = "webguard.monitorings.tag-filter"
    static let notifications = "webguard.notifications"
    static let settings = "webguard.settings"
    static let pushToggle = "webguard.settings.push-toggle"
    static let quietHoursEnabled = "webguard.settings.quiet-hours.enabled"
    static let quietHoursStart = "webguard.settings.quiet-hours.start"
    static let quietHoursEnd = "webguard.settings.quiet-hours.end"
    static let quietHoursTimezone = "webguard.settings.quiet-hours.timezone"
    static func quietHoursChannel(_ channel: String) -> String { "webguard.settings.quiet-hours.channel.\(channel)" }
    static let quietHoursSave = "webguard.settings.quiet-hours.save"
    static let signOut = "webguard.settings.sign-out"

    static func attention(_ id: String) -> String {
        "webguard.overview.attention.\(id)"
    }

    static func service(_ id: String) -> String {
        "webguard.overview.service.\(id)"
    }

    static func monitoringRow(_ id: String) -> String {
        "webguard.monitorings.row.\(id)"
    }

    static func monitoringDetail(_ id: String) -> String {
        "webguard.monitorings.detail.\(id)"
    }

    static let monitoringPerformance = "webguard.monitorings.performance"
    static let monitoringServerHealth = "webguard.monitorings.server-health"
    static let monitoringUptimeCalendar = "webguard.monitorings.uptime-calendar"
    static let statusPageIncidentMetadata = "webguard.status-pages.incident.metadata"
    static let statusPageIncidentTimeline = "webguard.status-pages.incident.timeline"
    static let statusPageIncidentFollowUps = "webguard.status-pages.incident.follow-ups"

    static func notificationRow(_ id: String) -> String {
        "webguard.notifications.row.\(id)"
    }

    static func notificationPreference(_ id: String) -> String {
        "webguard.settings.notification-preference.\(id)"
    }

    static func incidentAcknowledgement(_ id: String) -> String {
        "webguard.monitorings.incident.acknowledgement.\(id)"
    }

    static func monitoringUptimeCalendarDay(_ date: String) -> String {
        "webguard.monitorings.uptime-calendar-day.\(date)"
    }
}

// Keep panels opaque and readable when accessibility contrast settings are enabled.
struct WebGuardPanelSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var cornerRadius: CGFloat = Brand.panelRadius

    private var opaque: Bool { reduceTransparency || contrast == .increased }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(Brand.surface)
        .overlay {
            shape.strokeBorder(
                contrast == .increased ? Brand.increasedContrastBorder : Brand.panelHairline,
                lineWidth: contrast == .increased ? 2 : 1
            )
        }
        .shadow(color: Brand.panelShadow.opacity(opaque ? 0 : 0.07), radius: 14, x: 0, y: 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WebGuardBackground: View {
    var body: some View {
        Brand.background
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct WebGuardScreenModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { WebGuardBackground() }
            .toolbarBackground(
                reduceTransparency || contrast == .increased
                    ? AnyShapeStyle(Brand.surface) : AnyShapeStyle(.regularMaterial),
                for: .navigationBar, .tabBar
            )
            .toolbarBackground(.visible, for: .navigationBar, .tabBar)
            .presentationBackground {
                WebGuardBackground()
            }
    }
}

struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .webGuardPanel()
    }
}

struct WebGuardStatusBadge: View {
    let tone: MonitorTone
    let label: String?

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tone.fillColor)
                .frame(width: 7, height: 7)
            Text(label ?? tone.displayName)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .textCase(.uppercase)
        }
        .foregroundStyle(tone.textColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(tone.backgroundColor)
        .clipShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label ?? tone.displayName)
    }
}

extension MonitorTone {
    var textColor: Color {
        switch self {
        case .up: return Brand.successText
        case .down: return Brand.dangerText
        case .degraded: return Brand.degradedText
        case .maintenance, .unknown: return Brand.maintenanceText
        }
    }

    var fillColor: Color {
        switch self {
        case .up: return Brand.successFill
        case .down: return Brand.dangerFill
        case .degraded: return Brand.degradedFill
        case .maintenance, .unknown: return Brand.maintenanceFill
        }
    }

    var backgroundColor: Color {
        switch self {
        case .up: return Brand.successBackground
        case .down: return Brand.dangerBackground
        case .degraded: return Brand.degradedBackground
        case .maintenance, .unknown: return Brand.maintenanceBackground
        }
    }

    var displayName: String {
        switch self {
        case .up: return String(localized: "Up")
        case .down: return String(localized: "Down")
        case .degraded: return String(localized: "Degraded")
        case .maintenance: return String(localized: "Maintenance")
        case .unknown: return String(localized: "Unknown")
        }
    }
}

extension View {
    func webGuardPanel(cornerRadius: CGFloat = Brand.panelRadius) -> some View {
        clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background { WebGuardPanelSurface(cornerRadius: cornerRadius) }
    }

    func webGuardScreen() -> some View {
        modifier(WebGuardScreenModifier())
    }

    func webGuardCard() -> some View {
        modifier(CardModifier())
    }

    func webGuardContentWidth(_ maxWidth: CGFloat = 860) -> some View {
        frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}
