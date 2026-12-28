import Foundation

struct StoredSession: Codable, Equatable {
    var serverURL: URL
    var accessToken: String
    var user: AuthenticatedUser
    var deviceID: String?
    var pushSetupCompleted: Bool
    var pushNotificationsEnabled: Bool
    var lastAPICallAt: Date?
    var lastTokenRefreshAt: Date?
}

struct AuthenticatedUser: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var email: String
}

enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int64.self) { self = .integer(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else if let value = try? container.decode([String: JSONValue].self) { self = .object(value) }
        else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value") }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .integer(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
    }
}

struct QuietHours: Codable, Equatable {
    var enabled: Bool
    var startsAt: String
    var endsAt: String
    var timezone: String
    var channels: [String]

    enum CodingKeys: String, CodingKey {
        case enabled, timezone, channels
        case startsAt = "starts_at"
        case endsAt = "ends_at"
    }
}

enum QuietHoursTime {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    static func date(from value: String) -> Date {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        let hour = parts.count == 2 ? min(max(parts[0], 0), 23) : 0
        let minute = parts.count == 2 ? min(max(parts[1], 0), 59) : 0
        return calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour, minute: minute)) ?? Date(timeIntervalSince1970: 0)
    }

    static func string(from date: Date) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    static var pickerCalendar: Calendar { calendar }
}

struct MobilePushDevice: Codable, Identifiable, Equatable {
    var id: String
    var platform: String
    var pushProvider: String
    var enabled: Bool
    var lastRegisteredAt: String?
    var lastSeenAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case platform
        case pushProvider = "push_provider"
        case enabled
        case lastRegisteredAt = "last_registered_at"
        case lastSeenAt = "last_seen_at"
    }
}

struct KnownMonitor: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var name: String
    var target: String
    var status: String?
    var type: String? = nil
    var keyword: String? = nil
    var checkIntervalMinutes: Int? = nil
    var ownership: MobileMonitoringOwnership? = nil
    var lastSeenAt: Date
    var lifecycleStatus: String? = nil
    var groups: [MonitoringGroupReference]? = nil
    var maintenanceActive: Bool? = nil
    var maintenanceFrom: Date? = nil
    var maintenanceUntil: Date? = nil
    var maintenanceHasRecurringWindow: Bool? = nil
    var tags: [MonitoringTag]? = nil
}

enum WebsiteCheckIntervals {
    static let options = [1, 5, 10, 15, 30, 60]
    static let defaultMinutes = 15

    static func applies(to type: String?) -> Bool {
        type == "http" || type == "keyword"
    }

    static func initialSelection(for monitor: KnownMonitor?) -> Int {
        monitor?.checkIntervalMinutes ?? defaultMinutes
    }
}

struct MonitoringGroupReference: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var name: String
}

struct MonitoringTag: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var name: String
    var color: String?
}

enum MonitoringTagFilter {
    static func matches(_ monitor: KnownMonitor, selectedTagIDs: Set<String>) -> Bool {
        guard !selectedTagIDs.isEmpty else { return true }
        let monitorTagIDs = Set(monitor.tags?.map(\.id) ?? [])
        return selectedTagIDs.isSubset(of: monitorTagIDs)
    }
}

struct MonitoringLatestCheck: Decodable, Equatable {
    var status: String?
    var checkedAt: Date?
    var responseTimeMs: Double?

    enum CodingKeys: String, CodingKey {
        case status
        case checkedAt = "checked_at"
        case responseTimeMs = "response_time_ms"
    }
}

struct MonitoringMaintenanceSummary: Decodable, Equatable {
    var startsAt: Date?
    var endsAt: Date?
    var hasRecurringWindow: Bool

    enum CodingKeys: String, CodingKey {
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case hasRecurringWindow = "has_recurring_window"
    }

    var isActive: Bool? {
        guard let startsAt else { return nil }
        let now = Date()
        return startsAt <= now && (endsAt == nil || endsAt.map { $0 > now } == true)
    }
}

struct PushEvent: Codable, Identifiable, Equatable {
    var id: String
    var eventType: String
    var severity: String
    var monitoringID: String
    var monitoringName: String
    var monitoringTarget: String
    var occurredAt: Date
    var notificationID: String
    var incidentID: String? = nil
    var receivedAt: Date
    var isFlapping: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case eventType = "event_type"
        case severity
        case monitoringID = "monitoring_id"
        case monitoringName = "monitoring_name"
        case monitoringTarget = "monitoring_target"
        case occurredAt = "occurred_at"
        case notificationID = "notification_id"
        case incidentID = "incident_id"
        case receivedAt = "received_at"
        case isFlapping = "is_flapping"
    }
}

struct MonitoringStatusPayload: Decodable {
    var status: String?
    var statusLabel: String?
    var checkedAt: String?

    enum CodingKeys: String, CodingKey {
        case status
        case statusLabel = "status_label"
        case checkedAt = "checked_at"
    }
}

struct MonitoringMutationPayload: Encodable, Equatable {
    var name: String
    var target: String
    var type: String
    var status: String
    var timeout: Int?
    var httpMethod: String?
    var expectedHTTPStatuses: String?
    var httpHeaders: [String: String]?
    var port: Int?
    var keyword: String? = nil
    var checkIntervalMinutes: Int? = nil

    enum CodingKeys: String, CodingKey {
        case name, target, type, status, timeout, port
        case httpMethod = "http_method"
        case expectedHTTPStatuses = "expected_http_statuses"
        case httpHeaders = "http_headers"
        case keyword
        case checkIntervalMinutes = "check_interval_minutes"
    }
}

struct MonitoringManagementResponse: Decodable, Equatable {
    var data: MonitoringManagementItem
}

struct MobileMonitoringGroupListResponse: Decodable, Equatable {
    var data: [MobileMonitoringGroup]
}

struct MobileMonitoringGroupResponse: Decodable, Equatable {
    var data: MobileMonitoringGroup
}

struct MobileMonitoringGroup: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var description: String?
    var ownership: MobileMonitoringOwnership
    var assignableMonitoringCount: Int
    var assignments: [MobileMonitoringAssignment]

    enum CodingKeys: String, CodingKey {
        case id, name, description, ownership, assignments
        case assignableMonitoringCount = "assignable_monitoring_count"
    }
}

struct MobileMonitoringAssignment: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var target: String
    var type: String?
    var status: String?
    var ownership: MobileMonitoringOwnership
}

struct MonitoringGroupMutationPayload: Encodable {
    var name: String
    var description: String?
    var monitoringIDs: [String]

    enum CodingKeys: String, CodingKey {
        case name, description
        case monitoringIDs = "monitoring_ids"
    }
}

struct TeamSummary: Decodable, Identifiable {
    var id: String
    var name: String
    var description: String?
}

struct MobileMaintenanceListResponse: Decodable { var data: [MobileMaintenanceWindow] }
struct MobileMaintenanceResponse: Decodable { var data: MobileMaintenanceWindow }

struct MobileMaintenanceWindow: Codable, Identifiable, Equatable {
    var id: String
    var kind: String
    var state: String
    var enabled: Bool
    var target: MobileMaintenanceTarget
    var schedule: MobileMaintenanceSchedule
    var canManage: Bool

    enum CodingKeys: String, CodingKey { case id, kind, state, enabled, target, schedule; case canManage = "can_manage" }
}

struct MobileMaintenanceTarget: Codable, Equatable {
    var type: String
    var id: String
    var name: String?
    var manageableMonitoringIDs: [String]
    enum CodingKeys: String, CodingKey { case type, id, name; case manageableMonitoringIDs = "manageable_monitoring_ids" }
}

struct MobileMaintenanceSchedule: Codable, Equatable {
    var startsAt: Date?
    var endsAt: Date?
    var timezone: String
    var recurrence: String?
    var durationMinutes: Int?
    var repeatUntil: Date?
    var nextOccurrence: Date?
    enum CodingKeys: String, CodingKey {
        case timezone, recurrence
        case startsAt = "starts_at"; case endsAt = "ends_at"; case durationMinutes = "duration_minutes"
        case repeatUntil = "repeat_until"; case nextOccurrence = "next_occurrence"
    }
}

struct MobileMaintenanceCapabilitiesResponse: Decodable { var data: MobileMaintenanceCapabilities }
struct MobileMaintenanceCapabilities: Decodable, Equatable {
    var canSchedule: Bool
    var manageableMonitorings: [MobileMaintenanceMonitoring]
    var monitoringGroups: [MobileMaintenanceGroup]
    enum CodingKeys: String, CodingKey { case canSchedule = "can_schedule"; case manageableMonitorings = "manageable_monitorings"; case monitoringGroups = "monitoring_groups" }
}
struct MobileMaintenanceMonitoring: Decodable, Identifiable, Equatable { var id: String; var name: String; var ownership: String }
struct MobileMaintenanceGroup: Decodable, Identifiable, Equatable { var id: String; var name: String; var monitoringsCount: Int; enum CodingKeys: String, CodingKey { case id, name; case monitoringsCount = "monitorings_count" } }

struct MaintenanceSchedulePayload: Encodable {
    var mode: String; var scope: String; var monitoringID: String?; var monitoringGroupID: String?
    var maintenanceFrom: Date?; var maintenanceUntil: Date?; var recurringStartsAt: Date?; var recurringDurationMinutes: Int?; var recurrence: String?; var recurringTimezone: String?; var idempotencyKey: String
    enum CodingKeys: String, CodingKey {
        case mode, scope, recurrence
        case monitoringID = "monitoring_id"; case monitoringGroupID = "monitoring_group_id"
        case maintenanceFrom = "maintenance_from"; case maintenanceUntil = "maintenance_until"
        case recurringStartsAt = "recurring_starts_at"; case recurringDurationMinutes = "recurring_duration_minutes"; case recurringTimezone = "recurring_timezone"; case idempotencyKey = "idempotency_key"
    }
}

struct MonitoringManagementItem: Decodable, Equatable {
    var id: String
    var name: String?
    var target: String?
    var type: String?
    var keyword: String?
    var checkIntervalMinutes: Int?
    var lifecycleStatus: String?
    var status: String?
    var ownership: MobileMonitoringOwnership?
    var groupAssignments: [MonitoringGroupReference]?

    enum CodingKeys: String, CodingKey {
        case id, name, target, type, keyword, ownership, status
        case checkIntervalMinutes = "check_interval_minutes"
        case lifecycleStatus = "lifecycle_status"
        case groupAssignments = "group_assignments"
    }

    func knownMonitor(fallback: KnownMonitor? = nil) -> KnownMonitor {
        KnownMonitor(
            id: id,
            name: name ?? fallback?.name ?? "Monitoring",
            target: target ?? fallback?.target ?? "",
            status: lifecycleStatus ?? status ?? fallback?.status,
            type: type ?? fallback?.type,
            keyword: keyword ?? fallback?.keyword,
            checkIntervalMinutes: checkIntervalMinutes ?? fallback?.checkIntervalMinutes,
            ownership: ownership,
            lastSeenAt: fallback?.lastSeenAt ?? Date(),
            lifecycleStatus: lifecycleStatus ?? fallback?.lifecycleStatus,
            groups: groupAssignments ?? fallback?.groups,
            maintenanceActive: fallback?.maintenanceActive,
            maintenanceFrom: fallback?.maintenanceFrom,
            maintenanceUntil: fallback?.maintenanceUntil,
            maintenanceHasRecurringWindow: fallback?.maintenanceHasRecurringWindow,
            tags: fallback?.tags
        )
    }
}

struct MobileMonitoringDetailResponse: Codable, Equatable {
    var data: MobileMonitoringDetailPayload
    var meta: MobileMonitoringDetailMeta
}

struct MobileMonitoringDetailPayload: Codable, Equatable {
    var summary: MobileMonitoringDetailSummary
    var currentCheck: MobileMonitoringCurrentCheck
    var availability: MobileMonitoringAvailability
    var responseTimes: MobileMonitoringResponseTimes
    var incidents: [MobileMonitoringIncident]
    var heatmap: [MobileMonitoringHeatmapPoint]
    var maintenance: MobileMonitoringMaintenance
    var serverHealthTelemetry: MobileServerHealthTelemetry?
    var ssl: MobileMonitoringSsl?
    var domain: MobileMonitoringDomain?
    var uptimeCalendar: [String: MobileMonitoringCalendarMonth]
    var capabilities: MobileMonitoringCapabilities

    enum CodingKeys: String, CodingKey {
        case summary
        case currentCheck = "current_check"
        case availability
        case responseTimes = "response_times"
        case incidents
        case heatmap
        case maintenance
        case serverHealthTelemetry = "server_health_telemetry"
        case ssl
        case domain
        case uptimeCalendar = "uptime_calendar"
        case capabilities
    }
}

struct MobileServerHealthTelemetry: Codable, Equatable {
    var data: [MobileServerHealthSample]
    var thresholds: MobileServerHealthThresholds?
}

struct MobileServerHealthSample: Codable, Equatable, Identifiable {
    var checkedAt: Date
    var cpuUsagePercent: Double?
    var ramUsagePercent: Double?
    var storageUsagePercent: Double?
    var normalizedLoad: Double?

    var id: Date { checkedAt }

    enum CodingKeys: String, CodingKey {
        case checkedAt = "checked_at"
        case cpuUsagePercent = "cpu_usage_percent"
        case ramUsagePercent = "ram_usage_percent"
        case storageUsagePercent = "storage_usage_percent"
        case normalizedLoad = "normalized_load"
    }
}

struct MobileServerHealthThresholds: Codable, Equatable {
    var cpuUsagePercent: Double?
    var ramUsagePercent: Double?
    var storageUsagePercent: Double?
    var loadPerCPU: Double?

    enum CodingKeys: String, CodingKey {
        case cpuUsagePercent = "cpu_usage_percent"
        case ramUsagePercent = "ram_usage_percent"
        case storageUsagePercent = "storage_usage_percent"
        case loadPerCPU = "load_per_cpu"
    }
}

struct MobileMonitoringDetailSummary: Codable, Equatable {
    var id: String
    var name: String
    var target: String
    var type: String?
    var lifecycleStatus: String?
    var ownership: MobileMonitoringOwnership?
    var performance: MobileMonitoringPerformance?
    var openIncident: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case target
        case type
        case lifecycleStatus = "lifecycle_status"
        case ownership
        case performance
        case openIncident = "open_incident"
    }
}

struct MobileMonitoringOwnership: Codable, Equatable, Hashable {
    var type: String?
    var canManage: Bool?
    var teamID: String?
    var teamName: String?

    enum CodingKeys: String, CodingKey {
        case type
        case canManage = "can_manage"
        case teamID = "team_id"
        case teamName = "team_name"
    }
}

struct MobileMonitoringPerformance: Codable, Equatable {
    var status: String?
    var consecutiveBreaches: Int?
    var degradedAt: Date?

    enum CodingKeys: String, CodingKey {
        case status
        case consecutiveBreaches = "consecutive_breaches"
        case degradedAt = "degraded_at"
    }
}

struct MobileMonitoringCurrentCheck: Codable, Equatable {
    var status: String?
    var statusLabel: String?
    var checkedAt: Date?
    var responseTime: Double?

    enum CodingKeys: String, CodingKey {
        case status
        case statusLabel = "status_label"
        case checkedAt = "checked_at"
        case responseTime = "response_time"
    }
}

struct MobileMonitoringAvailability: Codable, Equatable {
    var hasData: Bool
    var trackingStartedAt: Date?
    var uptime: MobileMonitoringAvailabilitySegment
    var downtime: MobileMonitoringAvailabilitySegment
    var unknown: MobileMonitoringAvailabilitySegment

    enum CodingKeys: String, CodingKey {
        case hasData = "has_data"
        case trackingStartedAt = "tracking_started_at"
        case uptime
        case downtime
        case unknown
    }
}

struct MobileMonitoringAvailabilitySegment: Codable, Equatable {
    var minutes: Int
    var percentage: Double?
    var total: Int
    var incidentsCount: Int?

    enum CodingKeys: String, CodingKey {
        case minutes
        case percentage
        case total
        case incidentsCount = "incidents_count"
    }
}

struct MobileMonitoringResponseTimes: Codable, Equatable {
    var data: [MobileMonitoringResponseTimePoint]
    var aggregated: MobileMonitoringResponseTimeAggregate
}

struct MobileMonitoringResponseTimePoint: Codable, Identifiable, Equatable {
    var date: Date
    var avg: Double?
    var min: Double?
    var max: Double?

    var id: Date { date }
}

struct MobileMonitoringResponseTimeAggregate: Codable, Equatable {
    var avg: Double?
    var min: Double?
    var max: Double?
}

struct MobileMonitoringIncident: Codable, Identifiable, Equatable {
    var incidentID: String? = nil
    var downAt: Date
    var upAt: Date?

    var id: Date { downAt }

    enum CodingKeys: String, CodingKey {
        case incidentID = "id"
        case downAt = "down_at"
        case upAt = "up_at"
    }
}

struct MobileMonitoringHeatmapPoint: Codable, Identifiable, Equatable {
    var date: Date
    var uptime: Double
    var downtime: Double
    var unknown: Double

    var id: Date { date }
}

struct MobileMonitoringMaintenance: Codable, Equatable {
    var active: Bool
    var startsAt: Date?
    var endsAt: Date?
    var hasRecurringWindow: Bool

    enum CodingKeys: String, CodingKey {
        case active
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case hasRecurringWindow = "has_recurring_window"
    }
}

struct MobileMonitoringSsl: Codable, Equatable {
    var valid: Bool?
    var expiration: Date?
    var issuer: String?
    var issueDate: Date?

    enum CodingKeys: String, CodingKey {
        case valid
        case expiration
        case issuer
        case issueDate = "issue_date"
    }
}

struct MobileMonitoringDomain: Codable, Equatable {
    var valid: Bool?
    var expiresAt: Date?
    var registrar: String?
    var checkedAt: Date?

    enum CodingKeys: String, CodingKey {
        case valid
        case expiresAt = "expires_at"
        case registrar
        case checkedAt = "checked_at"
    }
}

struct MobileMonitoringCalendarMonth: Codable, Equatable {
    var days: [MobileMonitoringCalendarDay]
    var monthlyAverageUptime: Double?

    enum CodingKeys: String, CodingKey {
        case days
        case monthlyAverageUptime = "monthly_average_uptime"
    }
}

struct MobileMonitoringCalendarDay: Codable, Identifiable, Equatable {
    var date: String
    var uptimePercentage: Double?

    var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date
        case uptimePercentage = "uptime_percentage"
    }
}

enum MonitoringCalendarPresentation {
    static func sortedMonths(_ months: [String: MobileMonitoringCalendarMonth]) -> [(key: String, month: MobileMonitoringCalendarMonth)] {
        months
            .filter { !$0.value.days.isEmpty }
            .sorted { $0.key < $1.key }
            .map { (key: $0.key, month: $0.value) }
    }

    static func sortedDays(in month: MobileMonitoringCalendarMonth) -> [MobileMonitoringCalendarDay] {
        month.days.sorted { $0.date < $1.date }
    }

    static func dayTitle(for dateKey: String) -> String {
        guard let date = date(from: dateKey) else {
            return dateKey
        }

        return localizedFormatter(template: "EEEEdMMMMyyyy").string(from: date)
    }

    static func dayNumber(for dateKey: String) -> String {
        guard let date = date(from: dateKey) else {
            return String(dateKey.suffix(2))
        }

        return formatter(format: "d", locale: .current).string(from: date)
    }

    static func monthTitle(for monthKey: String) -> String {
        guard let date = date(from: "\(monthKey)-01") else {
            return monthKey
        }

        return localizedFormatter(template: "MMMMyyyy").string(from: date)
    }

    static func statusLabel(for uptimePercentage: Double?) -> String {
        guard let uptimePercentage else {
            return String(localized: "Keine Daten")
        }

        if uptimePercentage >= 99.9 {
            return String(localized: "Stabil")
        }
        if uptimePercentage >= 95 {
            return String(localized: "Eingeschränkt")
        }
        return String(localized: "Ausfallrisiko")
    }

    private static func date(from dateKey: String) -> Date? {
        formatter(format: "yyyy-MM-dd", locale: Locale(identifier: "en_US_POSIX")).date(from: dateKey)
    }

    private static func localizedFormatter(template: String) -> DateFormatter {
        let formatter = formatter(format: "", locale: .current)
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    private static func formatter(format: String, locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = locale
        formatter.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
        formatter.dateFormat = format
        return formatter
    }
}

struct MobileMonitoringCapabilities: Codable, Equatable {
    var canManage: Bool

    enum CodingKeys: String, CodingKey {
        case canManage = "can_manage"
    }
}

struct MobileMonitoringDetailMeta: Codable, Equatable {
    var generatedAt: Date
    var range: MobileMonitoringDetailRange
    var incidents: MobileMonitoringIncidentPagination
    var sections: [String: MobileMonitoringDetailSection]

    enum CodingKeys: String, CodingKey {
        case generatedAt = "generated_at"
        case range
        case incidents
        case sections
    }
}

struct MobileMonitoringDetailRange: Codable, Equatable {
    var days: Int
    var from: Date
    var to: Date
}

struct MobileMonitoringIncidentPagination: Codable, Equatable {
    var limit: Int
    var offset: Int
    var hasMore: Bool
    var nextOffset: Int?

    enum CodingKeys: String, CodingKey {
        case limit
        case offset
        case hasMore = "has_more"
        case nextOffset = "next_offset"
    }
}

enum MobileMonitoringDetailSectionState: String, Codable {
    case current
    case stale
    case empty
    case unavailable
}

struct MobileMonitoringDetailSection: Codable, Equatable {
    var state: MobileMonitoringDetailSectionState
    var generatedAt: Date

    enum CodingKeys: String, CodingKey {
        case state
        case generatedAt = "generated_at"
    }
}

struct CachedMonitoringDetail: Codable, Equatable {
    var payload: MobileMonitoringDetailResponse
    var fetchedAt: Date
}

enum OverviewState: String, Codable {
    case healthy
    case degraded
    case attention
    case new
}

struct MobileOverviewResponse: Decodable {
    var data: MobileOverviewPayload
    var meta: MobileOverviewMeta
}

struct MobileOverviewMeta: Decodable {
    var generatedAt: Date?
    var servicePagination: ServicePagination

    enum CodingKeys: String, CodingKey {
        case generatedAt = "generated_at"
        case servicePagination = "service_pagination"
    }
}

struct MobileOverviewPayload: Codable, Equatable {
    var overallState: OverviewState
    var summary: OverviewSummary
    var services: [OverviewService]
    var attention: [OverviewAttention]
    var maintenance: [OverviewMaintenance]
    var recentIncidents: [OverviewIncident]
    var trend: [OverviewTrendPoint]
    var failedDeliveryCount: Int
    var recommendedAction: String
    var capabilities: OverviewCapabilities
    var onCall: OnCallSummary? = nil

    enum CodingKeys: String, CodingKey {
        case overallState = "overall_state"
        case summary
        case services
        case attention
        case maintenance
        case recentIncidents = "recent_incidents"
        case trend
        case failedDeliveryCount = "failed_delivery_count"
        case recommendedAction = "recommended_action"
        case capabilities
        case onCall = "on_call"
    }

    static func fallback(monitors: [KnownMonitor], events: [PushEvent]) -> MobileOverviewPayload {
        let services = monitors.map { monitor in
            OverviewService(
                id: monitor.id,
                name: monitor.name,
                target: monitor.target,
                type: nil,
                group: "Ungrouped",
                status: monitor.tone.rawValue,
                openIncident: monitor.tone == .down,
                lastCheckedAt: monitor.lastSeenAt,
                responseTimeMs: nil
            )
        }
        let downCount = services.filter { $0.status == MonitorTone.down.rawValue }.count
        let unknownCount = services.filter { $0.status == MonitorTone.unknown.rawValue }.count
        let maintenanceCount = services.filter { $0.status == MonitorTone.maintenance.rawValue }.count
        let healthyCount = services.filter { $0.status == MonitorTone.up.rawValue }.count
        let state: OverviewState = services.isEmpty
            ? .new
            : downCount > 0
                ? .degraded
                : unknownCount > 0
                    ? .attention
                    : .healthy
        let attention = services
            .filter { $0.status == MonitorTone.down.rawValue || $0.status == MonitorTone.unknown.rawValue }
            .prefix(5)
            .map { service in
                OverviewAttention(
                    type: service.status == MonitorTone.down.rawValue ? "down" : "unknown",
                    count: nil,
                    monitoringID: service.id,
                    monitoringName: service.name,
                    monitoringTarget: service.target,
                    statusPageID: nil,
                    statusPageName: nil
                )
            }
        let incidents = events
            .filter { $0.eventType == "incident" || $0.eventType == "recovery" }
            .prefix(5)
            .map { event in
                OverviewIncident(
                    id: event.id,
                    monitoringID: event.monitoringID,
                    monitoringName: event.monitoringName,
                    monitoringTarget: event.monitoringTarget,
                    downAt: event.eventType == "incident" ? event.occurredAt : nil,
                    upAt: event.eventType == "recovery" ? event.occurredAt : nil,
                    resolved: event.eventType == "recovery"
                )
            }

        return MobileOverviewPayload(
            overallState: state,
            summary: OverviewSummary(
                total: services.count,
                healthy: healthyCount,
                down: downCount,
                unknown: unknownCount,
                paused: 0,
                maintenance: maintenanceCount
            ),
            services: services,
            attention: Array(attention),
            maintenance: [],
            recentIncidents: Array(incidents),
            trend: [],
            failedDeliveryCount: 0,
            recommendedAction: downCount > 0 ? "incidents" : unknownCount > 0 ? "unknown" : "monitorings",
            capabilities: OverviewCapabilities(canCreateMonitoring: false, canManageMaintenance: false)
        )
    }
}

struct OnCallSummary: Codable, Equatable {
    var onCallNow: [OnCallAssignment]
    var myNextShifts: [OnCallShift]

    enum CodingKeys: String, CodingKey {
        case onCallNow = "on_call_now"
        case myNextShifts = "my_next_shifts"
    }
}

struct OnCallAssignment: Codable, Identifiable, Equatable {
    var teamID: String
    var teamName: String
    var scheduleID: String
    var scheduleName: String
    var userName: String

    var id: String { scheduleID }
}

struct OnCallShift: Codable, Identifiable, Equatable {
    var teamID: String
    var teamName: String
    var scheduleID: String
    var scheduleName: String
    var startsAt: Date
    var endsAt: Date

    var id: String { "\(scheduleID)-\(startsAt.timeIntervalSince1970)" }
}

struct MobileOpenIncidentResponse: Decodable {
    var data: [MobileOpenIncidentEnvelope]
}

struct MobileOpenIncidentEnvelope: Decodable {
    var incident: MobileOpenIncident
}

struct MobileOpenIncident: Decodable, Identifiable, Equatable {
    var id: String
    var monitoringID: String
    var status: String
    var downAt: Date

    enum CodingKeys: String, CodingKey {
        case id, status
        case monitoringID = "monitoring_id"
        case downAt = "down_at"
    }
}

struct MobileIncidentAcknowledgementResponse: Decodable {
    var data: AcknowledgementResult
}

struct AcknowledgementResult: Decodable {
    var acknowledgedAt: Date?

    enum CodingKeys: String, CodingKey {
        case acknowledgedAt = "acknowledged_at"
    }
}

struct MobileOnCallSchedulesResponse: Decodable {
    var data: [MobileOnCallSchedule]
}

struct MobileTeamsResponse: Decodable {
    var data: Data

    struct Data: Decodable {
        var teams: [TeamSummary]
    }
}

struct MobileOnCallSchedule: Decodable, Identifiable {
    var id: String
    var name: String
}

struct MobileCurrentOnCallResponse: Decodable {
    var data: MobileCurrentOnCall
}

struct MobileCurrentOnCall: Decodable {
    var user: MobileIncidentAssignedUser?
}

struct MobileOnCallShiftsResponse: Decodable {
    var data: [MobileOnCallShiftRecord]
}

struct MobileOnCallShiftRecord: Decodable {
    var userID: String
    var startsAt: Date
    var endsAt: Date

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
    }
}

struct OverviewSummary: Codable, Equatable {
    var total: Int
    var healthy: Int
    var down: Int
    var unknown: Int
    var paused: Int
    var maintenance: Int
}

struct OverviewService: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var target: String
    var type: String?
    var group: String
    var status: String
    var openIncident: Bool
    var lastCheckedAt: Date?
    var responseTimeMs: Double?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case target
        case type
        case group
        case status
        case openIncident = "open_incident"
        case lastCheckedAt = "last_checked_at"
        case responseTimeMs = "response_time_ms"
    }

    var tone: MonitorTone {
        MonitorTone(rawValue: status) ?? .unknown
    }
}

struct OverviewAttention: Codable, Identifiable, Equatable {
    var type: String
    var count: Int?
    var monitoringID: String?
    var monitoringName: String?
    var monitoringTarget: String?
    var statusPageID: String?
    var statusPageName: String?

    var id: String {
        "\(type)-\(monitoringID ?? count.map(String.init) ?? "delivery")"
    }

    enum CodingKeys: String, CodingKey {
        case type
        case count
        case monitoringID = "monitoring_id"
        case monitoringName = "monitoring_name"
        case monitoringTarget = "monitoring_target"
        case statusPageID = "status_page_id"
        case statusPageName = "status_page_name"
    }
}

struct OverviewMaintenance: Codable, Identifiable, Equatable {
    var monitoringID: String
    var monitoringName: String
    var monitoringTarget: String
    var status: String
    var startsAt: Date?
    var endsAt: Date?

    var id: String { monitoringID }

    enum CodingKeys: String, CodingKey {
        case monitoringID = "monitoring_id"
        case monitoringName = "monitoring_name"
        case monitoringTarget = "monitoring_target"
        case status
        case startsAt = "starts_at"
        case endsAt = "ends_at"
    }
}

struct OverviewIncident: Codable, Identifiable, Equatable {
    var id: String
    var monitoringID: String?
    var monitoringName: String?
    var monitoringTarget: String?
    var downAt: Date?
    var upAt: Date?
    var resolved: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case monitoringID = "monitoring_id"
        case monitoringName = "monitoring_name"
        case monitoringTarget = "monitoring_target"
        case downAt = "down_at"
        case upAt = "up_at"
        case resolved
    }
}

struct OverviewTrendPoint: Codable, Identifiable, Equatable {
    var date: String
    var label: String
    var uptimePercentage: Double?
    var hasData: Bool

    var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date
        case label
        case uptimePercentage = "uptime_percentage"
        case hasData = "has_data"
    }
}

struct OverviewCapabilities: Codable, Equatable {
    var canCreateMonitoring: Bool
    var canManageMaintenance: Bool

    enum CodingKeys: String, CodingKey {
        case canCreateMonitoring = "can_create_monitoring"
        case canManageMaintenance = "can_manage_maintenance"
    }
}

struct ServicePagination: Codable, Equatable {
    var currentPage: Int
    var lastPage: Int
    var total: Int
    var from: Int?
    var to: Int?

    enum CodingKeys: String, CodingKey {
        case currentPage = "current_page"
        case lastPage = "last_page"
        case total
        case from
        case to
    }
}

struct MonitoringListResponse: Decodable {
    var data: [MonitoringSummary]
    var meta: Meta?

    struct Meta: Decodable {
        var lastPage: Int?

        enum CodingKeys: String, CodingKey {
            case lastPage = "last_page"
        }
    }
}

struct MonitoringSummary: Decodable, Identifiable {
    var id: String
    var name: String
    var target: String
    var type: String?
    var keyword: String?
    var checkIntervalMinutes: Int?
    var lifecycleStatus: String?
    var groups: [MonitoringGroupReference]
    var latestCheck: MonitoringLatestCheck?
    var ownership: MobileMonitoringOwnership?
    var openIncident: Bool
    var canManage: Bool?
    var maintenance: MonitoringMaintenanceSummary
    var tags: [MonitoringTag]?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case target
        case type
        case keyword
        case checkIntervalMinutes = "check_interval_minutes"
        case lifecycleStatus = "lifecycle_status"
        case groups
        case latestCheck = "latest_check"
        case ownership
        case openIncident = "open_incident"
        case canManage = "can_manage"
        case maintenance
        case tags
    }
}

struct MonitoringNotificationPreference: Codable, Identifiable, Equatable, Hashable {
    var monitoringID: String
    var notificationOnFailure: Bool
    var notificationChannels: [String]
    var sslExpiryWarningDays: Int
    var source: String
    var permittedChannels: [String]
    var canUpdate: Bool
    var updatedAt: Date?

    var id: String {
        monitoringID
    }

    enum CodingKeys: String, CodingKey {
        case monitoringID = "monitoring_id"
        case effective, source
        case permittedChannels = "permitted_channels"
        case canUpdate = "can_update"
        case updatedAt = "updated_at"
    }

    private enum EffectiveKeys: String, CodingKey {
        case notificationOnFailure = "notification_on_failure"
        case notificationChannels = "notification_channels"
        case sslExpiryWarningDays = "ssl_expiry_warning_days"
    }

    init(
        monitoringID: String,
        notificationOnFailure: Bool,
        notificationChannels: [String],
        sslExpiryWarningDays: Int,
        source: String,
        permittedChannels: [String],
        canUpdate: Bool,
        updatedAt: Date?
    ) {
        self.monitoringID = monitoringID
        self.notificationOnFailure = notificationOnFailure
        self.notificationChannels = notificationChannels
        self.sslExpiryWarningDays = sslExpiryWarningDays
        self.source = source
        self.permittedChannels = permittedChannels
        self.canUpdate = canUpdate
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let effective = try container.nestedContainer(keyedBy: EffectiveKeys.self, forKey: .effective)
        monitoringID = try container.decode(String.self, forKey: .monitoringID)
        notificationOnFailure = try effective.decode(Bool.self, forKey: .notificationOnFailure)
        notificationChannels = try effective.decode([String].self, forKey: .notificationChannels)
        sslExpiryWarningDays = try effective.decode(Int.self, forKey: .sslExpiryWarningDays)
        source = try container.decode(String.self, forKey: .source)
        permittedChannels = try container.decode([String].self, forKey: .permittedChannels)
        canUpdate = try container.decode(Bool.self, forKey: .canUpdate)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(monitoringID, forKey: .monitoringID)
        var effective = container.nestedContainer(keyedBy: EffectiveKeys.self, forKey: .effective)
        try effective.encode(notificationOnFailure, forKey: .notificationOnFailure)
        try effective.encode(notificationChannels, forKey: .notificationChannels)
        try effective.encode(sslExpiryWarningDays, forKey: .sslExpiryWarningDays)
        try container.encode(source, forKey: .source)
        try container.encode(permittedChannels, forKey: .permittedChannels)
        try container.encode(canUpdate, forKey: .canUpdate)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }
}

struct MonitoringNotificationPreferenceResponse: Decodable {
    var data: MonitoringNotificationPreference
}

struct MonitoringNotificationPreferenceUpdatePayload: Encodable {
    var notificationOnFailure: Bool
    var notificationChannels: [String]
    var sslExpiryWarningDays: Int

    enum CodingKeys: String, CodingKey {
        case notificationOnFailure = "notification_on_failure"
        case notificationChannels = "notification_channels"
        case sslExpiryWarningDays = "ssl_expiry_warning_days"
    }
}

struct MobileNotificationBoardResponse: Decodable {
    var data: [MobileNotificationBoardEntry]
    var meta: MobileNotificationBoardMeta
}

struct MobileNotificationBoardMeta: Codable, Equatable {
    var nextCursor: String?
    var hasMore: Bool
    var unreadCount: Int

    enum CodingKeys: String, CodingKey {
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
        case unreadCount = "unread_count"
    }
}

struct MobileNotificationBoardEntry: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var eventType: String
    var severity: String
    var message: String
    var occurredAt: Date
    var read: Bool
    var deliveryStatus: String
    var monitoring: MobileNotificationBoardMonitoring
    var cursor: String
    var isFlappingValue: Bool? = nil

    var isFlapping: Bool {
        if let isFlappingValue { return isFlappingValue }
        return message.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("FLAPPING") == .orderedSame
    }

    enum CodingKeys: String, CodingKey {
        case id, message, read, monitoring, cursor, severity
        case eventType = "event_type"
        case occurredAt = "occurred_at"
        case deliveryStatus = "delivery_status"
        case isFlappingValue = "is_flapping"
    }
}

extension MobileNotificationBoardResponse {
    var supportsPartialNotificationSettingsUpdates: Bool {
        data.contains { $0.isFlappingValue != nil }
    }
}

struct MobileNotificationBoardMonitoring: Codable, Equatable, Hashable {
    var id: String
    var name: String
    var target: String
}

struct MobileNotificationReadResponse: Decodable {
    var meta: MobileNotificationReadMeta?
}

struct MobileNotificationReadMeta: Decodable {
    var unreadCount: Int

    enum CodingKeys: String, CodingKey {
        case unreadCount = "unread_count"
    }
}

struct MobileStatusPageListResponse: Decodable { var data: [MobileStatusPage] }
struct MobileStatusPageResponse: Decodable { var data: MobileStatusPage }
struct MobileStatusPage: Codable, Identifiable, Equatable {
    var id: String; var name: String; var description: String?; var publication: MobileStatusPagePublication
    var componentCount: Int; var verifiedSubscriberCount: Int; var openIncidentCount: Int
    enum CodingKeys: String, CodingKey { case id, name, description, publication; case componentCount = "component_count"; case verifiedSubscriberCount = "verified_subscriber_count"; case openIncidentCount = "open_incident_count" }
}
struct MobileStatusPagePublication: Codable, Equatable { var isPublic: Bool; var canChange: Bool; enum CodingKeys: String, CodingKey { case isPublic = "is_public"; case canChange = "can_change" } }
struct MobileIncidentWorkspaceListResponse: Decodable { var data: [MobileIncidentWorkspace] }
struct MobileIncidentWorkspaceResponse: Decodable { var data: MobileIncidentWorkspace }
struct MobileIncidentWorkspace: Codable, Identifiable, Equatable {
    var id: String
    var acknowledgement: MobileIncidentAcknowledgement?
    var escalation: MobileIncidentEscalation?
    var monitoring: MobileNotificationBoardMonitoring
    var lifecycle: MobileIncidentLifecycle
    var metadata: MobileIncidentMetadata?
    var readiness: MobileIncidentReadiness
    var updates: [MobileIncidentUpdate]
    var followUps: [MobileIncidentFollowUp]?
    var timeline: [MobileIncidentTimelineEntry]?
    var customTimelineEvents: [MobileIncidentCustomTimelineEvent]?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, acknowledgement, escalation, monitoring, lifecycle, metadata, readiness, updates
        case followUps = "follow_ups"
        case timeline
        case customTimelineEvents = "custom_timeline_events"
        case updatedAt = "updated_at"
    }
}
struct MobileIncidentAcknowledgement: Codable, Equatable {
    var acknowledgedAt: Date?
    var acknowledgedBy: String?
    var canAcknowledge: Bool

    enum CodingKeys: String, CodingKey {
        case acknowledgedAt = "acknowledged_at"
        case acknowledgedBy = "acknowledged_by"
        case canAcknowledge = "can_acknowledge"
    }
}

struct MobileIncidentEscalation: Codable, Equatable {
    var step: Int?
    var stepCount: Int?
    var iteration: Int?
    var nextAt: Date?
    var stoppedAt: Date?

    enum CodingKeys: String, CodingKey {
        case step, iteration
        case stepCount = "step_count"
        case nextAt = "next_at"
        case stoppedAt = "stopped_at"
    }
}

struct MobileIncidentLifecycle: Codable, Equatable { var state: String; var openedAt: Date?; var resolvedAt: Date?; enum CodingKeys: String, CodingKey { case state; case openedAt = "opened_at"; case resolvedAt = "resolved_at" } }
struct MobileIncidentMetadata: Codable, Equatable {
    var incidentType: String?
    var severity: String?
    var affectedService: String?
    var customerImpact: String?
    var contributingCategory: String?
    var problemDescription: String?
    var resolutionDescription: String?

    enum CodingKeys: String, CodingKey {
        case incidentType = "incident_type"
        case severity
        case affectedService = "affected_service"
        case customerImpact = "customer_impact"
        case contributingCategory = "contributing_category"
        case problemDescription = "problem_description"
        case resolutionDescription = "resolution_description"
    }
}
struct MobileIncidentReadiness: Codable, Equatable { var canPublishUpdate: Bool; var requiresPublicUpdate: Bool; var updateCount: Int; enum CodingKeys: String, CodingKey { case canPublishUpdate = "can_publish_update"; case requiresPublicUpdate = "requires_public_update"; case updateCount = "update_count" } }
struct MobileIncidentUpdate: Codable, Identifiable, Equatable { var id: String; var status: String; var message: String; var publishedAt: Date?; enum CodingKeys: String, CodingKey { case id, status, message; case publishedAt = "published_at" } }
struct MobileIncidentUpdatePayload: Encodable { var status: String; var message: String }
struct MobileIncidentAssignedUser: Codable, Equatable {
    var id: String
    var name: String
}

struct MobileIncidentFollowUp: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var description: String?
    var status: String
    var assignedUser: MobileIncidentAssignedUser?
    var dueAt: String?
    var completedAt: Date?
    var externalURL: String?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, description, status
        case assignedUser = "assigned_user"
        case dueAt = "due_at"
        case completedAt = "completed_at"
        case externalURL = "external_url"
        case updatedAt = "updated_at"
    }
}

struct MobileIncidentTimelineEntry: Codable, Identifiable, Equatable {
    var id: String?
    var title: String
    var description: String?
    var occurredAt: Date
    var sourceType: String
    var canEdit: Bool

    var identity: String {
        id ?? "\(sourceType)-\(occurredAt.timeIntervalSince1970)-\(title)"
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description
        case occurredAt = "occurred_at"
        case sourceType = "source_type"
        case canEdit = "can_edit"
    }
}

struct MobileIncidentCustomTimelineEvent: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var description: String?
    var occurredAt: Date
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, description
        case occurredAt = "occurred_at"
        case updatedAt = "updated_at"
    }
}

struct MobileIncidentMetadataPayload: Encodable {
    var incidentType: String?
    var severity: String?
    var affectedService: String?
    var customerImpact: String?
    var contributingCategory: String?

    enum CodingKeys: String, CodingKey {
        case incidentType = "incident_type"
        case severity
        case affectedService = "affected_service"
        case customerImpact = "customer_impact"
        case contributingCategory = "contributing_category"
    }
}

struct MobileIncidentReviewPayload: Encodable {
    var problemDescription: String?
    var resolutionDescription: String?

    enum CodingKeys: String, CodingKey {
        case problemDescription = "problem_description"
        case resolutionDescription = "resolution_description"
    }
}

struct MobileIncidentFollowUpPayload: Encodable {
    var title: String
    var description: String?
    var assignedUserID: String?
    var dueAt: String?
    var status: String?
    var externalURL: String?
    var idempotencyKey: String?

    enum CodingKeys: String, CodingKey {
        case title, description
        case assignedUserID = "assigned_user_id"
        case dueAt = "due_at"
        case status
        case externalURL = "external_url"
        case idempotencyKey = "idempotency_key"
    }
}

struct MobileIncidentTimelineEventPayload: Encodable {
    var title: String
    var description: String?
    var occurredAt: String
    var idempotencyKey: String?

    enum CodingKeys: String, CodingKey {
        case title, description
        case occurredAt = "occurred_at"
        case idempotencyKey = "idempotency_key"
    }
}

struct CachedNotificationBoard: Codable, Equatable {
    var entries: [MobileNotificationBoardEntry]
    var meta: MobileNotificationBoardMeta
    var fetchedAt: Date
}

struct MobileLoginPayload: Encodable {
    var email: String
    var password: String
    var deviceName: String?

    enum CodingKeys: String, CodingKey {
        case email
        case password
        case deviceName = "device_name"
    }
}

struct MobileLoginResponse: Decodable {
    var data: MobileLoginData
}

struct MobileLoginData: Decodable {
    var token: String
    var user: AuthenticatedUser

    enum CodingKeys: String, CodingKey {
        case token
        case user
    }
}

struct APNsRegistrationPayload: Encodable {
    var platform = "ios"
    var pushProvider = "apns"
    var pushToken: String
    var deviceName: String?
    var appVersion: String?
    var locale: String?
    var timezone: String?
    var enabled = true
    var notificationsAuthorizedAt: String?

    enum CodingKeys: String, CodingKey {
        case platform
        case pushProvider = "push_provider"
        case pushToken = "push_token"
        case deviceName = "device_name"
        case appVersion = "app_version"
        case locale
        case timezone
        case enabled
        case notificationsAuthorizedAt = "notifications_authorized_at"
    }
}

struct MobilePushDeviceResponse: Decodable {
    var data: MobilePushDevice
}

enum MonitorTone {
    case up
    case down
    case degraded
    case maintenance
    case unknown
}

extension MonitorTone {
    var rawValue: String {
        switch self {
        case .up: return "up"
        case .down: return "down"
        case .degraded: return "degraded"
        case .maintenance: return "maintenance"
        case .unknown: return "unknown"
        }
    }

    init?(rawValue: String) {
        switch rawValue.lowercased() {
        case "up", "active", "healthy": self = .up
        case "down", "fail", "failed": self = .down
        case "degraded": self = .degraded
        case "maintenance": self = .maintenance
        default: self = .unknown
        }
    }
}

enum MaintenanceWindowState: Equatable {
    case active
    case upcoming

    var title: String {
        switch self {
        case .active:
            return String(localized: "Aktiv")
        case .upcoming:
            return String(localized: "Geplant")
        }
    }
}

extension KnownMonitor {
    var tone: MonitorTone {
        let value = (status ?? "").lowercased()

        if maintenanceWindowState == .active {
            return .maintenance
        }

        if value.contains("down") || value.contains("fail") {
            return .down
        }

        if value.contains("maintenance") {
            return .maintenance
        }

        if value.contains("up") || value == "active" {
            return .up
        }

        return .unknown
    }

    var maintenanceWindowState: MaintenanceWindowState? {
        let now = Date()

        if maintenanceActive == true
            || (maintenanceFrom.map { $0 <= now } == true
                && (maintenanceUntil == nil || maintenanceUntil.map { $0 > now } == true)) {
            return .active
        }

        if maintenanceFrom.map({ $0 > now }) == true {
            return .upcoming
        }

        if maintenanceHasRecurringWindow == true {
            return .upcoming
        }

        return nil
    }
}
