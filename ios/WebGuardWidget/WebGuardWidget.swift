import AppIntents
import SwiftUI
import WidgetKit

private enum WidgetPalette {
    static let canvas = Color(red: 243.0 / 255.0, green: 244.0 / 255.0, blue: 249.0 / 255.0)
    static let text = Color(red: 19.0 / 255.0, green: 20.0 / 255.0, blue: 29.0 / 255.0)
    static let mutedText = Color(red: 76.0 / 255.0, green: 80.0 / 255.0, blue: 104.0 / 255.0)
    static let successText = Color(red: 23.0 / 255.0, green: 97.0 / 255.0, blue: 62.0 / 255.0)
    static let successFill = Color(red: 21.0 / 255.0, green: 147.0 / 255.0, blue: 90.0 / 255.0)
    static let dangerText = Color(red: 163.0 / 255.0, green: 45.0 / 255.0, blue: 41.0 / 255.0)
    static let dangerFill = Color(red: 217.0 / 255.0, green: 45.0 / 255.0, blue: 42.0 / 255.0)
    static let maintenanceText = Color(red: 80.0 / 255.0, green: 84.0 / 255.0, blue: 109.0 / 255.0)
    static let maintenanceFill = maintenanceText
    static let noDataFill = Color(red: 211.0 / 255.0, green: 214.0 / 255.0, blue: 226.0 / 255.0)
}

struct WidgetMonitoringEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Monitoring")
    static var defaultQuery = WidgetMonitoringQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct WidgetMonitoringQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetMonitoringEntity] {
        let monitors = WidgetSnapshotStore.load()?.monitors ?? []
        return monitors
            .filter { identifiers.contains($0.id) }
            .map { WidgetMonitoringEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [WidgetMonitoringEntity] {
        let monitors = WidgetSnapshotStore.load()?.monitors ?? []
        return monitors.map { WidgetMonitoringEntity(id: $0.id, name: $0.name) }
    }
}

struct WebGuardWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Monitoring anzeigen"
    static var description = IntentDescription("Zeigt den aktuellen WebGuard-Status an.")

    @Parameter(title: "Monitoring")
    var monitoring: WidgetMonitoringEntity?
}

struct WebGuardWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let selectedMonitoringID: String?
}

struct WebGuardWidgetProvider: AppIntentTimelineProvider {
    typealias Entry = WebGuardWidgetEntry
    typealias Intent = WebGuardWidgetConfiguration

    func placeholder(in context: Context) -> WebGuardWidgetEntry {
        WebGuardWidgetEntry(
            date: Date(),
            snapshot: WidgetSnapshot(
                generatedAt: Date(),
                monitors: [
                    WidgetMonitorSnapshot(
                        id: "placeholder",
                        name: "WebGuard",
                        target: "example.com",
                        status: "up",
                        isDown: false,
                        isMaintenance: false
                    )
                ]
            ),
            selectedMonitoringID: nil
        )
    }

    func snapshot(for configuration: WebGuardWidgetConfiguration, in context: Context) async -> WebGuardWidgetEntry {
        makeEntry(for: configuration)
    }

    func timeline(for configuration: WebGuardWidgetConfiguration, in context: Context) async -> Timeline<WebGuardWidgetEntry> {
        let entry = makeEntry(for: configuration)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60)))
    }

    private func makeEntry(for configuration: WebGuardWidgetConfiguration) -> WebGuardWidgetEntry {
        WebGuardWidgetEntry(
            date: Date(),
            snapshot: WidgetSnapshotStore.load(),
            selectedMonitoringID: configuration.monitoring?.id
        )
    }
}

struct WebGuardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WebGuardWidgetEntry

    private var selectedMonitor: WidgetMonitorSnapshot? {
        guard let selectedMonitoringID = entry.selectedMonitoringID else {
            return nil
        }

        return entry.snapshot?.monitors.first { $0.id == selectedMonitoringID }
    }

    private var monitors: [WidgetMonitorSnapshot] {
        entry.snapshot?.monitors ?? []
    }

    private var downCount: Int {
        monitors.filter(\.isDown).count
    }

    private var maintenanceCount: Int {
        monitors.filter(\.isMaintenance).count
    }

    var body: some View {
        Group {
            if let selectedMonitor {
                selectedMonitoringView(selectedMonitor)
            } else {
                overviewView
            }
        }
        .containerBackground(for: .widget) {
            WidgetPalette.canvas
        }
        .widgetURL(widgetURL)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var widgetURL: URL {
        if let selectedMonitoringID = entry.selectedMonitoringID,
           let url = WidgetDeepLink.monitoring(selectedMonitoringID) {
            return url
        }

        return WidgetDeepLink.overview
    }

    private var accessibilityLabel: String {
        if let selectedMonitor {
            return "\(selectedMonitor.name), \(selectedMonitor.statusLabel)"
        }

        if entry.snapshot == nil {
            return "WebGuard, nicht verbunden"
        }

        return "WebGuard, \(monitors.count) Monitorings, \(downCount) Down, \(maintenanceCount) in Wartung"
    }

    private var overviewView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("WebGuard", systemImage: "shield.checkered")
                .font(.headline)
                .foregroundStyle(WidgetPalette.text)

            if entry.snapshot == nil {
                statusLine(title: "Nicht verbunden", textColor: WidgetPalette.maintenanceText, fillColor: WidgetPalette.noDataFill)
            } else if downCount > 0 {
                statusLine(title: "\(downCount) Down", textColor: WidgetPalette.dangerText, fillColor: WidgetPalette.dangerFill)
            } else if maintenanceCount > 0 {
                statusLine(title: "\(maintenanceCount) Wartung", textColor: WidgetPalette.maintenanceText, fillColor: WidgetPalette.maintenanceFill)
            } else {
                statusLine(title: "Alle Systeme stabil", textColor: WidgetPalette.successText, fillColor: WidgetPalette.successFill)
            }

            HStack(spacing: 12) {
                metric(value: monitors.count, label: "Monitorings")
                metric(value: downCount, label: "Down")
            }

            updatedLabel
        }
        .padding()
    }

    private func selectedMonitoringView(_ monitor: WidgetMonitorSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("WebGuard", systemImage: "shield.checkered")
                .font(.headline)
                .foregroundStyle(WidgetPalette.text)

            Text(monitor.name)
                .font(.title3.bold())
                .foregroundStyle(WidgetPalette.text)
                .lineLimit(2)

            statusLine(
                title: monitor.statusLabel,
                textColor: textColor(for: monitor),
                fillColor: fillColor(for: monitor)
            )

            Text(monitor.target.isEmpty ? monitor.id : monitor.target)
                .font(.caption)
                .foregroundStyle(WidgetPalette.mutedText)
                .lineLimit(1)

            updatedLabel
        }
        .padding()
    }

    private func textColor(for monitor: WidgetMonitorSnapshot) -> Color {
        if monitor.isDown { return WidgetPalette.dangerText }
        if monitor.isMaintenance { return WidgetPalette.maintenanceText }
        return monitor.statusLabel == "UP" ? WidgetPalette.successText : WidgetPalette.maintenanceText
    }

    private func fillColor(for monitor: WidgetMonitorSnapshot) -> Color {
        if monitor.isDown { return WidgetPalette.dangerFill }
        if monitor.isMaintenance { return WidgetPalette.maintenanceFill }
        return monitor.statusLabel == "UP" ? WidgetPalette.successFill : WidgetPalette.noDataFill
    }

    private var updatedLabel: some View {
        Group {
            if let generatedAt = entry.snapshot?.generatedAt {
                Text("Sync \(generatedAt, style: .relative)")
            } else {
                Text("Noch keine Daten")
            }
        }
        .font(.caption2)
        .foregroundStyle(WidgetPalette.mutedText)
    }

    private func statusLine(title: String, textColor: Color, fillColor: Color) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(fillColor)
                .frame(width: 9, height: 9)
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(textColor)
        }
    }

    private func metric(value: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.title2.bold())
                .foregroundStyle(WidgetPalette.text)
            Text(label)
                .font(.caption2)
                .foregroundStyle(WidgetPalette.mutedText)
        }
    }
}

struct WebGuardWidget: Widget {
    let kind = "WebGuardWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: WebGuardWidgetConfiguration.self,
            provider: WebGuardWidgetProvider()
        ) { entry in
            WebGuardWidgetView(entry: entry)
        }
        .configurationDisplayName("WebGuard Status")
        .description("Gesamtstatus oder ein ausgewähltes Monitoring auf dem Home-Bildschirm.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct WebGuardWidgetBundle: WidgetBundle {
    var body: some Widget {
        WebGuardWidget()
    }
}

#Preview(as: .systemSmall) {
    WebGuardWidget()
} timeline: {
    WebGuardWidgetEntry(
        date: Date(),
        snapshot: WidgetSnapshot(
            generatedAt: Date(),
            monitors: [
                WidgetMonitorSnapshot(
                    id: "preview",
                    name: "Production",
                    target: "example.com",
                    status: "up",
                    isDown: false,
                    isMaintenance: false
                )
            ]
        ),
        selectedMonitoringID: nil
    )
}
