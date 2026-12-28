import Foundation

enum WebGuardAPIError: LocalizedError {
    case invalidResponse
    case requestFailed(Int)
    case unauthorized
    case forbidden

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return String(localized: "Die WebGuard API hat keine gueltige Antwort geliefert.")
        case let .requestFailed(status) where (400..<500).contains(status):
            return String(localized: "Die Anfrage konnte nicht verarbeitet werden. Bitte pruefe deine Eingaben und versuche es erneut.")
        case .requestFailed:
            return String(localized: "Der WebGuard-Dienst ist derzeit nicht erreichbar. Bitte versuche es spaeter erneut.")
        case .unauthorized:
            return String(localized: "Die Anmeldung ist abgelaufen. Bitte melde dich erneut an.")
        case .forbidden:
            return String(localized: "Diese Aktion ist für dein Konto nicht erlaubt.")
        }
    }
}

protocol WebGuardAPIClientProtocol {
    func login(email: String, password: String, deviceContext: DeviceContext) async throws -> MobileLoginData
    func logout() async throws
    func listMonitorings() async throws -> [KnownMonitor]
    func operationsOverview(servicePage: Int) async throws -> MobileOverviewPayload
    func onCallSummary(userID: String) async throws -> OnCallSummary
    func registerAPNsDevice(
        token apnsToken: String,
        deviceContext: DeviceContext
    ) async throws -> MobilePushDevice
    func updateMobilePushDevice(deviceID: String, enabled: Bool) async throws -> MobilePushDevice
    func revokeMobilePushDevice(deviceID: String) async throws
    func monitoringStatus(monitorID: String) async throws -> MonitoringStatusPayload
    func monitoringDetail(monitorID: String, days: Int, incidentOffset: Int) async throws -> MobileMonitoringDetailResponse
    func openIncidents() async throws -> [MobileOpenIncident]
    func incidentWorkspace(id: String) async throws -> MobileIncidentWorkspace
    func acknowledgeIncident(id: String, idempotencyKey: String) async throws
    func createMonitoring(_ payload: MonitoringMutationPayload) async throws -> MonitoringManagementResponse
    func updateMonitoring(id: String, payload: MonitoringMutationPayload) async throws -> MonitoringManagementResponse
    func deleteMonitoring(id: String) async throws
    func monitoringGroups() async throws -> [MobileMonitoringGroup]
    func saveMonitoringGroup(id: String?, payload: MonitoringGroupMutationPayload) async throws -> MobileMonitoringGroup
    func deleteMonitoringGroup(id: String) async throws
    func teams() async throws -> [TeamSummary]
    func moveMonitoring(id: String, toTeamID: String?) async throws -> MonitoringManagementResponse
    func maintenanceWindows(kind: String, state: String?) async throws -> [MobileMaintenanceWindow]
    func maintenanceCapabilities() async throws -> MobileMaintenanceCapabilities
    func scheduleMaintenance(_ payload: MaintenanceSchedulePayload) async throws -> MobileMaintenanceWindow
    func setRecurringMaintenanceEnabled(id: String, enabled: Bool) async throws -> MobileMaintenanceWindow
    func cancelOneOffMaintenance(monitoringID: String) async throws
    func notificationBoard(cursor: String?, eventType: String?, showRead: Bool) async throws -> MobileNotificationBoardResponse
    func markNotificationRead(id: String) async throws
    func markAllNotificationsRead() async throws -> Int
    func statusPages() async throws -> [MobileStatusPage]
    func statusPageIncidents(statusPageID: String) async throws -> [MobileIncidentWorkspace]
    func statusPageIncident(statusPageID: String, incidentID: String) async throws -> MobileIncidentWorkspace
    func updateStatusPagePublication(id: String, isPublic: Bool) async throws -> MobileStatusPage
    func publishIncidentUpdate(statusPageID: String, incidentID: String, payload: MobileIncidentUpdatePayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace
    func updateIncidentMetadata(statusPageID: String, incidentID: String, payload: MobileIncidentMetadataPayload) async throws -> MobileIncidentWorkspace
    func updateIncidentReview(statusPageID: String, incidentID: String, payload: MobileIncidentReviewPayload) async throws -> MobileIncidentWorkspace
    func createIncidentFollowUp(statusPageID: String, incidentID: String, payload: MobileIncidentFollowUpPayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace
    func updateIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String, payload: MobileIncidentFollowUpPayload) async throws -> MobileIncidentWorkspace
    func deleteIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String) async throws
    func createIncidentTimelineEvent(statusPageID: String, incidentID: String, payload: MobileIncidentTimelineEventPayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace
    func updateIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String, payload: MobileIncidentTimelineEventPayload) async throws -> MobileIncidentWorkspace
    func deleteIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String) async throws
    func monitoringNotificationPreference(monitorID: String) async throws -> MonitoringNotificationPreference
    func updateMonitoringNotificationPreference(
        monitoringID: String,
        notificationOnFailure: Bool,
        notificationChannels: [String],
        sslExpiryWarningDays: Int
    ) async throws -> MonitoringNotificationPreference
    func quietHours() async throws -> QuietHours?
    func updateQuietHours(_ quietHours: QuietHours) async throws -> QuietHours
}

private struct NotificationSettingsResponse: Decodable {
    var data: JSONValue
}

final class WebGuardAPIClient: WebGuardAPIClientProtocol {
    let serverURL: URL
    private let token: String?
    private let urlSession: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init(serverURL: URL, token: String? = nil, urlSession: URLSession = .shared) {
        self.serverURL = serverURL.normalizedWebGuardBaseURL()
        self.token = token
        self.urlSession = urlSession
        decoder = WebGuardJSONCoding.makeDecoder()
        encoder = WebGuardJSONCoding.makeEncoder()
    }

    func login(email: String, password: String, deviceContext: DeviceContext) async throws -> MobileLoginData {
        let payload = MobileLoginPayload(email: email, password: password, deviceName: deviceContext.name)
        let response: MobileLoginResponse = try await request("/login", apiPrefix: "/api/mobile", method: "POST", body: payload)

        return response.data
    }

    func logout() async throws {
        try await requestNoResponse("/logout", apiPrefix: "/api/mobile", method: "POST")
    }

    func listMonitorings() async throws -> [KnownMonitor] {
        var summaries: [MonitoringSummary] = []
        var seenIDs: Set<String> = []
        var page = 1
        var lastPage = 1
        repeat {
            let response: MonitoringListResponse = try await request("/monitorings?per_page=100&page=\(page)", method: "GET")
            // Offset pages can repeat an entry when the list changes between requests.
            summaries += response.data.filter { seenIDs.insert($0.id).inserted }
            lastPage = response.data.isEmpty ? page : response.meta?.lastPage ?? page
            page += 1
        } while page <= lastPage

        return summaries.map { monitoring in
            KnownMonitor(
                id: monitoring.id,
                name: monitoring.name,
                target: monitoring.target,
                status: monitoring.latestCheck?.status ?? monitoring.lifecycleStatus,
                type: monitoring.type,
                keyword: monitoring.keyword,
                checkIntervalMinutes: monitoring.checkIntervalMinutes,
                ownership: monitoring.ownership,
                lastSeenAt: monitoring.latestCheck?.checkedAt ?? Date(),
                lifecycleStatus: monitoring.lifecycleStatus,
                groups: monitoring.groups,
                maintenanceActive: monitoring.maintenance.isActive,
                maintenanceFrom: monitoring.maintenance.startsAt,
                maintenanceUntil: monitoring.maintenance.endsAt,
                maintenanceHasRecurringWindow: monitoring.maintenance.hasRecurringWindow,
                tags: monitoring.tags
            )
        }
    }

    func operationsOverview(servicePage: Int = 1) async throws -> MobileOverviewPayload {
        let response: MobileOverviewResponse = try await request(
            "/mobile/overview?service_page=\(max(1, servicePage))",
            method: "GET"
        )

        return response.data
    }

    func onCallSummary(userID: String) async throws -> OnCallSummary {
        let teams: MobileTeamsResponse = try await request("/teams", method: "GET")
        var onCallNow: [OnCallAssignment] = []
        var myNextShifts: [OnCallShift] = []
        let now = Date()

        for team in teams.data.teams {
            let schedules: MobileOnCallSchedulesResponse = try await request(
                "/teams/\(team.id)/on-call-schedules",
                method: "GET"
            )

            for schedule in schedules.data {
                async let current: MobileCurrentOnCallResponse = request(
                    "/teams/\(team.id)/on-call-schedules/\(schedule.id)/current",
                    method: "GET"
                )
                async let shifts: MobileOnCallShiftsResponse = request(
                    "/teams/\(team.id)/on-call-schedules/\(schedule.id)/shifts?count=50",
                    method: "GET"
                )

                let currentResponse = try await current
                let shiftsResponse = try await shifts
                if let user = currentResponse.data.user {
                    onCallNow.append(OnCallAssignment(
                        teamID: team.id,
                        teamName: team.name,
                        scheduleID: schedule.id,
                        scheduleName: schedule.name,
                        userName: user.name
                    ))
                }

                myNextShifts += shiftsResponse.data
                    .filter { $0.userID == userID && $0.startsAt > now }
                    .map { shift in OnCallShift(
                        teamID: team.id,
                        teamName: team.name,
                        scheduleID: schedule.id,
                        scheduleName: schedule.name,
                        startsAt: shift.startsAt,
                        endsAt: shift.endsAt
                    ) }
            }
        }

        return OnCallSummary(
            onCallNow: onCallNow,
            myNextShifts: Array(myNextShifts.sorted { $0.startsAt < $1.startsAt }.prefix(5))
        )
    }

    func registerAPNsDevice(
        token apnsToken: String,
        deviceContext: DeviceContext
    ) async throws -> MobilePushDevice {
        let payload = APNsRegistrationPayload(
            pushToken: apnsToken,
            deviceName: deviceContext.name,
            appVersion: deviceContext.appVersion,
            locale: deviceContext.locale,
            timezone: deviceContext.timezone,
            notificationsAuthorizedAt: WebGuardJSONCoding.string(from: Date())
        )

        let response: MobilePushDeviceResponse = try await request("/mobile/push-devices", method: "POST", body: payload)
        return response.data
    }

    func updateMobilePushDevice(deviceID: String, enabled: Bool) async throws -> MobilePushDevice {
        let response: MobilePushDeviceResponse = try await request(
            "/mobile/push-devices/\(deviceID)",
            method: "PATCH",
            body: ["enabled": enabled]
        )

        return response.data
    }

    func revokeMobilePushDevice(deviceID: String) async throws {
        try await requestNoResponse("/mobile/push-devices/\(deviceID)", method: "DELETE")
    }

    func monitoringStatus(monitorID: String) async throws -> MonitoringStatusPayload {
        try await request("/monitorings/\(monitorID)/status", method: "GET")
    }

    func monitoringDetail(monitorID: String, days: Int = 30, incidentOffset: Int = 0) async throws -> MobileMonitoringDetailResponse {
        let normalizedDays = min(max(days, 1), 90)
        let normalizedOffset = max(incidentOffset, 0)

        return try await request(
            "/mobile/monitorings/\(monitorID)?days=\(normalizedDays)&incident_limit=20&incident_offset=\(normalizedOffset)",
            method: "GET"
        )
    }

    func openIncidents() async throws -> [MobileOpenIncident] {
        let response: MobileOpenIncidentResponse = try await request("/mobile/incidents/open", method: "GET")
        return response.data.map(\.incident)
    }

    func incidentWorkspace(id: String) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await request("/mobile/incidents/\(id)", method: "GET")
        return response.data
    }

    func acknowledgeIncident(id: String, idempotencyKey: String) async throws {
        let _: MobileIncidentAcknowledgementResponse = try await performRequest(
            "/mobile/incidents/\(id)/acknowledge",
            apiPrefix: "/api",
            method: "POST",
            bodyData: nil,
            headers: ["Idempotency-Key": idempotencyKey]
        )
    }

    func createMonitoring(_ payload: MonitoringMutationPayload) async throws -> MonitoringManagementResponse {
        try await request("/monitorings", method: "POST", body: payload)
    }

    func updateMonitoring(id: String, payload: MonitoringMutationPayload) async throws -> MonitoringManagementResponse {
        try await request("/monitorings/\(id)", method: "PATCH", body: payload)
    }

    func deleteMonitoring(id: String) async throws {
        try await requestNoResponse("/monitorings/\(id)", method: "DELETE")
    }

    func monitoringGroups() async throws -> [MobileMonitoringGroup] {
        let response: MobileMonitoringGroupListResponse = try await request("/mobile/monitoring-groups?per_page=100", method: "GET")
        return response.data
    }

    func saveMonitoringGroup(id: String?, payload: MonitoringGroupMutationPayload) async throws -> MobileMonitoringGroup {
        let response: MobileMonitoringGroupResponse = if let id {
            try await request("/mobile/monitoring-groups/\(id)", method: "PATCH", body: payload)
        } else {
            try await request("/mobile/monitoring-groups", method: "POST", body: payload)
        }
        return response.data
    }

    func deleteMonitoringGroup(id: String) async throws {
        try await requestNoResponse("/mobile/monitoring-groups/\(id)", method: "DELETE")
    }

    func teams() async throws -> [TeamSummary] {
        let response: MobileTeamsResponse = try await request("/teams", method: "GET")
        return response.data.teams
    }

    func moveMonitoring(id: String, toTeamID: String?) async throws -> MonitoringManagementResponse {
        if let toTeamID {
            return try await request("/monitorings/\(id)/ownership/team", method: "POST", body: ["team_id": toTeamID])
        }
        return try await request("/monitorings/\(id)/ownership/private", method: "POST")
    }

    func maintenanceWindows(kind: String, state: String? = nil) async throws -> [MobileMaintenanceWindow] {
        let filter = state.map { "&state=\($0)" } ?? ""
        let response: MobileMaintenanceListResponse = try await request("/mobile/maintenance/\(kind)?per_page=100\(filter)", method: "GET")
        return response.data
    }

    func maintenanceCapabilities() async throws -> MobileMaintenanceCapabilities {
        let response: MobileMaintenanceCapabilitiesResponse = try await request("/mobile/maintenance/capabilities", method: "GET")
        return response.data
    }

    func scheduleMaintenance(_ payload: MaintenanceSchedulePayload) async throws -> MobileMaintenanceWindow {
        let response: MobileMaintenanceResponse = try await request("/mobile/maintenance", method: "POST", body: payload)
        return response.data
    }

    func setRecurringMaintenanceEnabled(id: String, enabled: Bool) async throws -> MobileMaintenanceWindow {
        let response: MobileMaintenanceResponse = try await request("/mobile/maintenance/recurring/\(id)", method: "PATCH", body: ["enabled": enabled])
        return response.data
    }

    func cancelOneOffMaintenance(monitoringID: String) async throws {
        try await requestNoResponse("/mobile/maintenance/one-off/\(monitoringID)", method: "DELETE")
    }

    func notificationBoard(cursor: String? = nil, eventType: String? = nil, showRead: Bool) async throws -> MobileNotificationBoardResponse {
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "show_read", value: showRead ? "true" : "false")
        ]
        if let cursor {
            components.queryItems?.append(URLQueryItem(name: "cursor", value: cursor))
        }
        if let eventType {
            components.queryItems?.append(URLQueryItem(name: "event_type", value: eventType))
        }
        let query = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        return try await request("/mobile/notification-board\(query)", method: "GET")
    }

    func markNotificationRead(id: String) async throws {
        try await requestNoResponse("/mobile/notification-board/\(id)/read", method: "PATCH")
    }

    func markAllNotificationsRead() async throws -> Int {
        let response: MobileNotificationReadResponse = try await request("/mobile/notification-board/read-all", method: "PATCH")
        return response.meta?.unreadCount ?? 0
    }

    func statusPages() async throws -> [MobileStatusPage] {
        let response: MobileStatusPageListResponse = try await request("/mobile/status-pages?per_page=100", method: "GET")
        return response.data
    }
    func statusPageIncidents(statusPageID: String) async throws -> [MobileIncidentWorkspace] {
        let response: MobileIncidentWorkspaceListResponse = try await request("/mobile/status-pages/\(statusPageID)/incidents?state=open&per_page=100", method: "GET")
        return response.data
    }
    func statusPageIncident(statusPageID: String, incidentID: String) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await request("/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)", method: "GET")
        return response.data
    }
    func updateStatusPagePublication(id: String, isPublic: Bool) async throws -> MobileStatusPage {
        let response: MobileStatusPageResponse = try await request("/mobile/status-pages/\(id)/publication", method: "PATCH", body: ["is_public": isPublic])
        return response.data
    }
    func publishIncidentUpdate(statusPageID: String, incidentID: String, payload: MobileIncidentUpdatePayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await performRequest("/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/updates", apiPrefix: "/api", method: "POST", bodyData: encoder.encode(payload), headers: ["Idempotency-Key": idempotencyKey])
        return response.data
    }
    func updateIncidentMetadata(statusPageID: String, incidentID: String, payload: MobileIncidentMetadataPayload) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await request(
            "/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/metadata",
            method: "PATCH",
            body: payload
        )
        return response.data
    }
    func updateIncidentReview(statusPageID: String, incidentID: String, payload: MobileIncidentReviewPayload) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await request(
            "/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/review",
            method: "PATCH",
            body: payload
        )
        return response.data
    }
    func createIncidentFollowUp(statusPageID: String, incidentID: String, payload: MobileIncidentFollowUpPayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await performRequest(
            "/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/follow-ups",
            apiPrefix: "/api",
            method: "POST",
            bodyData: encoder.encode(payload),
            headers: ["Idempotency-Key": idempotencyKey]
        )
        return response.data
    }
    func updateIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String, payload: MobileIncidentFollowUpPayload) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await request(
            "/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/follow-ups/\(followUpID)",
            method: "PATCH",
            body: payload
        )
        return response.data
    }
    func deleteIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String) async throws {
        try await requestNoResponse("/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/follow-ups/\(followUpID)", method: "DELETE")
    }
    func createIncidentTimelineEvent(statusPageID: String, incidentID: String, payload: MobileIncidentTimelineEventPayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await performRequest(
            "/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/timeline",
            apiPrefix: "/api",
            method: "POST",
            bodyData: encoder.encode(payload),
            headers: ["Idempotency-Key": idempotencyKey]
        )
        return response.data
    }
    func updateIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String, payload: MobileIncidentTimelineEventPayload) async throws -> MobileIncidentWorkspace {
        let response: MobileIncidentWorkspaceResponse = try await request(
            "/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/timeline/\(eventID)",
            method: "PATCH",
            body: payload
        )
        return response.data
    }
    func deleteIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String) async throws {
        try await requestNoResponse("/mobile/status-pages/\(statusPageID)/incidents/\(incidentID)/timeline/\(eventID)", method: "DELETE")
    }

    func monitoringNotificationPreference(monitorID: String) async throws -> MonitoringNotificationPreference {
        let response: MonitoringNotificationPreferenceResponse = try await request(
            "/mobile/monitorings/\(monitorID)/notification-preferences",
            method: "GET"
        )
        return response.data
    }

    func updateMonitoringNotificationPreference(
        monitoringID: String,
        notificationOnFailure: Bool,
        notificationChannels: [String],
        sslExpiryWarningDays: Int
    ) async throws -> MonitoringNotificationPreference {
        let payload = MonitoringNotificationPreferenceUpdatePayload(
            notificationOnFailure: notificationOnFailure,
            notificationChannels: notificationChannels,
            sslExpiryWarningDays: sslExpiryWarningDays
        )
        let response: MonitoringNotificationPreferenceResponse = try await request(
            "/mobile/monitorings/\(monitoringID)/notification-preferences",
            method: "PATCH",
            body: payload
        )
        return response.data
    }

    func quietHours() async throws -> QuietHours? {
        do {
            let response: NotificationSettingsResponse = try await request("/profile/notification-settings", method: "GET")
            guard case let .object(settings) = response.data,
                  let value = settings["quiet_hours"] else { return nil }
            return try decoder.decode(QuietHours.self, from: encoder.encode(value))
        } catch WebGuardAPIError.requestFailed(404) {
            return nil
        }
    }

    func updateQuietHours(_ quietHours: QuietHours) async throws -> QuietHours {
        let encodedQuietHours = try encoder.encode(quietHours)
        let quietHoursValue = try decoder.decode(JSONValue.self, from: encodedQuietHours)

        // A structured flapping field identifies servers that preserve omitted notification settings.
        let supportsPartialUpdates = (try? await notificationBoard(showRead: true))?
            .supportsPartialNotificationSettingsUpdates == true
        let body: JSONValue
        if supportsPartialUpdates {
            body = .object(["quiet_hours": quietHoursValue])
        } else {
            let current: NotificationSettingsResponse = try await request("/profile/notification-settings", method: "GET")
            guard case var .object(settings) = current.data,
                  settings["quiet_hours"] != nil else {
                throw WebGuardAPIError.invalidResponse
            }
            settings["quiet_hours"] = quietHoursValue
            body = .object(settings)
        }

        let response: NotificationSettingsResponse = try await request(
            "/profile/notification-settings",
            method: "PATCH",
            body: body
        )
        guard case let .object(updatedSettings) = response.data,
              let value = updatedSettings["quiet_hours"] else {
            throw WebGuardAPIError.invalidResponse
        }
        return try decoder.decode(QuietHours.self, from: encoder.encode(value))
    }

    private func request<Response: Decodable>(
        _ path: String,
        method: String
    ) async throws -> Response {
        try await performRequest(path, apiPrefix: "/api", method: method, bodyData: nil)
    }

    private func request<Response: Decodable>(
        _ path: String,
        apiPrefix: String,
        method: String
    ) async throws -> Response {
        try await performRequest(path, apiPrefix: apiPrefix, method: method, bodyData: nil)
    }

    private func requestNoResponse(
        _ path: String,
        method: String
    ) async throws {
        let _: EmptyResponse = try await performRequest(path, apiPrefix: "/api", method: method, bodyData: nil)
    }

    private func requestNoResponse(
        _ path: String,
        apiPrefix: String,
        method: String
    ) async throws {
        let _: EmptyResponse = try await performRequest(path, apiPrefix: apiPrefix, method: method, bodyData: nil)
    }

    private func request<Response: Decodable, Body: Encodable>(
        _ path: String,
        method: String,
        body: Body
    ) async throws -> Response {
        try await performRequest(path, apiPrefix: "/api", method: method, bodyData: encoder.encode(body))
    }

    private func request<Response: Decodable, Body: Encodable>(
        _ path: String,
        apiPrefix: String,
        method: String,
        body: Body
    ) async throws -> Response {
        try await performRequest(path, apiPrefix: apiPrefix, method: method, bodyData: encoder.encode(body))
    }

    private func performRequest<Response: Decodable>(
        _ path: String,
        apiPrefix: String,
        method: String,
        bodyData: Data?,
        headers: [String: String] = [:]
    ) async throws -> Response {
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        let normalizedPrefix = apiPrefix.hasPrefix("/") ? apiPrefix : "/\(apiPrefix)"
        let urlString = serverURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + normalizedPrefix + normalizedPath

        guard let url = URL(string: urlString) else {
            throw WebGuardAPIError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = WebGuardBudgets.apiRequestTimeout
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }

        request.httpBody = bodyData

        let (data, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw WebGuardAPIError.invalidResponse
        }

        if httpResponse.statusCode == 204 {
            guard let emptyResponse = EmptyResponse() as? Response else {
                throw WebGuardAPIError.invalidResponse
            }

            return emptyResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            if httpResponse.statusCode == 401 {
                throw WebGuardAPIError.unauthorized
            }

            if httpResponse.statusCode == 403 {
                throw WebGuardAPIError.forbidden
            }

            throw WebGuardAPIError.requestFailed(httpResponse.statusCode)
        }

        return try decoder.decode(Response.self, from: data)
    }

}

private struct EmptyResponse: Decodable {}

private extension URL {
    func normalizedWebGuardBaseURL() -> URL {
        var components = URLComponents(url: self, resolvingAgainstBaseURL: false)
        let trimmedPath = components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        components?.path = trimmedPath.isEmpty ? "" : "/\(trimmedPath)"
        components?.query = nil
        components?.fragment = nil
        return components?.url ?? self
    }
}
