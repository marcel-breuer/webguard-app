import SwiftUI

enum Brand {
    static let background = Color(red: 0.965, green: 0.973, blue: 0.984)
    static let surface = Color.white
    static let text = Color(red: 0.06, green: 0.07, blue: 0.12)
    static let mutedText = Color(red: 0.34, green: 0.38, blue: 0.46)
    static let border = Color(red: 0.87, green: 0.89, blue: 0.93)
    static let accent = Color(red: 0.49, green: 0.14, blue: 0.77)
    static let accentDeep = Color(red: 0.23, green: 0.02, blue: 0.39)
    static let accentSoft = Color(red: 0.96, green: 0.93, blue: 1.0)
    static let success = Color(red: 0.18, green: 0.62, blue: 0.33)
    static let successMuted = Color(red: 0.92, green: 0.98, blue: 0.94)
    static let danger = Color(red: 0.94, green: 0.27, blue: 0.27)
    static let dangerMuted = Color(red: 1.0, green: 0.93, blue: 0.93)
    static let warning = Color(red: 0.85, green: 0.60, blue: 0.0)
    static let warningMuted = Color(red: 1.0, green: 0.97, blue: 0.84)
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
    static let notifications = "webguard.notifications"
    static let settings = "webguard.settings"
    static let pushToggle = "webguard.settings.push-toggle"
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

// Keep opaque brand-colored content readable over the system material in every appearance.
struct WebGuardGlassSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var cornerRadius: CGFloat = 16

    private var opaque: Bool { reduceTransparency || contrast == .increased }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if opaque {
                shape.fill(Brand.surface)
            } else {
                shape.fill(.regularMaterial)
                shape.fill(Brand.surface.opacity(0.82))
            }
        }
        .overlay {
            shape.strokeBorder(Brand.border, lineWidth: contrast == .increased ? 2 : 1)
        }
        .shadow(color: Brand.text.opacity(opaque ? 0 : 0.04), radius: 12, x: 0, y: 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WebGuardBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Brand.background
            .overlay {
                if !reduceTransparency && contrast != .increased {
                    LinearGradient(
                        colors: [Brand.surface.opacity(0.75), .clear, Brand.border.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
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
            .webGuardGlass()
    }
}

struct WebGuardStatusBadge: View {
    let tone: MonitorTone
    let label: String?

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tone.color)
                .frame(width: 7, height: 7)
            Text(label ?? tone.displayName)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .textCase(.uppercase)
        }
        .foregroundStyle(tone.color)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(tone.background)
        .clipShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label ?? tone.displayName)
    }
}

extension MonitorTone {
    var color: Color {
        switch self {
        case .up: return Brand.success
        case .down: return Brand.danger
        case .maintenance: return Brand.warning
        case .unknown: return Brand.mutedText
        }
    }

    var background: Color {
        switch self {
        case .up: return Brand.successMuted
        case .down: return Brand.dangerMuted
        case .maintenance: return Brand.warningMuted
        case .unknown: return Brand.border
        }
    }

    var displayName: String {
        switch self {
        case .up: return "Up"
        case .down: return "Down"
        case .maintenance: return "Maintenance"
        case .unknown: return "Unknown"
        }
    }
}

extension View {
    func webGuardGlass(cornerRadius: CGFloat = 16) -> some View {
        background { WebGuardGlassSurface(cornerRadius: cornerRadius) }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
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
