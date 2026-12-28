import Foundation
import Security
import SwiftUI
import XCTest
@testable import WebGuard

final class WebGuardTests: XCTestCase {
    func testQuietHoursUpdateGetsAndPreservesAllNotificationSettings() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let current = #"{"data":{"notification_channels":{"slack":{"enabled":true,"webhook_url":"secret"}},"quiet_hours":{"enabled":false,"starts_at":"22:00","ends_at":"07:00","timezone":"UTC","channels":[]},"group_alerts":true,"monitoring_digest_enabled":true,"monitoring_digest_frequency":"daily","unread_notifications_reminder_enabled":true,"unread_notifications_reminder_frequency":"weekly","future_setting":{"count":7}}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            if request.httpMethod == "GET" { return (response, Data(current.utf8)) }
            let patched = #"{"data":{"quiet_hours":{"enabled":true,"starts_at":"21:00","ends_at":"08:00","timezone":"UTC","channels":["email"]}}}"#
            return (response, Data(patched.utf8))
        }
        defer { URLProtocolStub.reset() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(serverURL: URL(string: "https://example.test")!, urlSession: URLSession(configuration: configuration))
        let result = try await client.updateQuietHours(QuietHours(enabled: true, startsAt: "21:00", endsAt: "08:00", timezone: "UTC", channels: ["email"]))
        XCTAssertEqual(result.startsAt, "21:00")
        let requests = URLProtocolStub.recordedRequests()
        XCTAssertEqual(requests.map(\.httpMethod), ["GET", "PATCH"])
        let patchBody = try XCTUnwrap(requests.last?.httpBody)
        let object = try JSONSerialization.jsonObject(with: patchBody) as? [String: Any]
        let slack = (object?["notification_channels"] as? [String: Any])?["slack"] as? [String: Any]
        XCTAssertEqual(slack?["enabled"] as? Bool, true)
        XCTAssertEqual(slack?["webhook_url"] as? String, "secret")
        XCTAssertEqual(object?["monitoring_digest_enabled"] as? Bool, true)
        XCTAssertEqual(object?["monitoring_digest_frequency"] as? String, "daily")
        XCTAssertEqual(object?["unread_notifications_reminder_enabled"] as? Bool, true)
        XCTAssertEqual(object?["unread_notifications_reminder_frequency"] as? String, "weekly")
        XCTAssertEqual((object?["future_setting"] as? [String: Any])?["count"] as? Int, 7)
        XCTAssertEqual(object?["group_alerts"] as? Bool, true)
        let quietHours = object?["quiet_hours"] as? [String: Any]
        XCTAssertEqual(quietHours?["enabled"] as? Bool, true)
        XCTAssertEqual(quietHours?["starts_at"] as? String, "21:00")
        XCTAssertEqual(quietHours?["ends_at"] as? String, "08:00")
        XCTAssertEqual(quietHours?["channels"] as? [String], ["email"])
    }

    func testQuietHoursMissingOrNotFoundIsUnsupportedAndUpdateDoesNotPatch() async throws {
        for status in [200, 404] {
            URLProtocolStub.reset()
            URLProtocolStub.install { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                return (response, status == 200 ? Data(#"{"data":{"notification_channels":{}}}"#.utf8) : Data())
            }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [URLProtocolStub.self]
            let client = WebGuardAPIClient(serverURL: URL(string: "https://example.test")!, urlSession: URLSession(configuration: configuration))
            let loaded = try await client.quietHours()
            XCTAssertNil(loaded)
            do {
                _ = try await client.updateQuietHours(QuietHours(enabled: true, startsAt: "22:00", endsAt: "07:00", timezone: "UTC", channels: []))
                XCTFail("Expected update to fail without quiet_hours")
            } catch {}
            XCTAssertEqual(URLProtocolStub.recordedRequests().filter { $0.httpMethod == "PATCH" }.count, 0)
        }
        URLProtocolStub.reset()
    }

    func testProductionConfigurationUsesCanonicalCoreDomain() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let files = [
            "ios/WebGuard/Config/Debug.xcconfig",
            "ios/WebGuard/Config/Release.xcconfig",
            "docs/ios-app-store.md"
        ]

        for file in files {
            let contents = try String(contentsOf: repositoryRoot.appendingPathComponent(file), encoding: .utf8)

            XCTAssertFalse(contents.contains("app.webguard.marcel-breuer.dev"), file)
            XCTAssertTrue(contents.contains("https:/$()/app.webguard.dev"), file)
        }
    }

    func testClientNormalizesBaseURL() {
        let client = WebGuardAPIClient(serverURL: URL(string: "https://webguard.example.com/api?debug=true#section")!)

        XCTAssertEqual(client.serverURL.absoluteString, "https://webguard.example.com/api")
    }

    func testAuthenticatedRequestUsesHTTPSBearerHeaderAndTimeoutBudget() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            token: "fixture-token",
            urlSession: URLSession(configuration: configuration)
        )

        try await client.logout()

        let request = try XCTUnwrap(URLProtocolStub.recordedRequests().first)
        XCTAssertEqual(request.url?.scheme, "https")
        XCTAssertNil(request.url?.query)
        XCTAssertFalse(request.url?.absoluteString.contains("fixture-token") ?? true)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-token")
        XCTAssertEqual(request.timeoutInterval, WebGuardBudgets.apiRequestTimeout)
        XCTAssertEqual(WebGuardBudgets.apiRequestTimeout, 15)
    }

    func testKeychainSessionUsesDeviceOnlyProtection() {
        let attributes = KeychainStore.sessionAttributes(for: Data())

        XCTAssertEqual(
            attributes[kSecAttrAccessible] as? String,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )
    }

    func testClientUsesConsolidatedCoreRoutes() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let path = request.url?.path ?? ""
            let body: Data

            switch path {
            case "/api/mobile/login":
                body = #"{"data":{"token":"mobile-token","token_type":"Bearer","user":{"id":"user-1","name":"Marcel","email":"marcel@example.test"}}}"#.data(using: .utf8)!
            case "/api/monitorings":
                body = #"{"data":[]}"#.data(using: .utf8)!
            case "/api/mobile/push-devices":
                body = #"{"data":{"id":"device-1","platform":"ios","push_provider":"apns","enabled":true}}"#.data(using: .utf8)!
            case "/api/mobile/status-pages/status-page-1/incidents/incident-1/updates":
                body = #"{"data":{"id":"incident-1","monitoring":{"id":"monitor-1","name":"Example","target":"https://example.test"},"lifecycle":{"state":"investigating","opened_at":null,"resolved_at":null},"readiness":{"can_publish_update":true,"requires_public_update":false,"update_count":1},"updates":[]}}"#.data(using: .utf8)!
            default:
                body = Data()
            }

            let statusCode = request.httpMethod == "DELETE" ? 204 : 200
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!

            return (response, body)
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        let unauthenticatedClient = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            urlSession: session
        )
        let authenticatedClient = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            token: "mobile-token",
            urlSession: session
        )
        let deviceContext = DeviceContext(name: "Test iPhone", appVersion: "1.0", locale: "en_US", timezone: "UTC")

        _ = try await unauthenticatedClient.login(email: "marcel@example.test", password: "password", deviceContext: deviceContext)
        _ = try await authenticatedClient.listMonitorings()
        _ = try await authenticatedClient.registerAPNsDevice(token: "apns-token", deviceContext: deviceContext)
        try await authenticatedClient.revokeMobilePushDevice(deviceID: "device-1")
        _ = try await authenticatedClient.publishIncidentUpdate(
            statusPageID: "status-page-1",
            incidentID: "incident-1",
            payload: MobileIncidentUpdatePayload(status: "investigating", message: "Investigating the incident."),
            idempotencyKey: "request-1"
        )

        let requests = URLProtocolStub.recordedRequests()

        XCTAssertEqual(requests.map { $0.url?.path }, [
            "/api/mobile/login",
            "/api/monitorings",
            "/api/mobile/push-devices",
            "/api/mobile/push-devices/device-1",
            "/api/mobile/status-pages/status-page-1/incidents/incident-1/updates"
        ])
        XCTAssertEqual(requests.map { $0.httpMethod }, ["POST", "GET", "POST", "DELETE", "POST"])
        XCTAssertEqual(requests[4].value(forHTTPHeaderField: "Idempotency-Key"), "request-1")
    }

    func testClientUsesIncidentWorkspaceRoutesAndIdempotencyHeaders() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let responseBody = #"{"data":{"id":"incident-1","monitoring":{"id":"monitor-1","name":"Example","target":"https://example.test"},"lifecycle":{"state":"open","opened_at":null,"resolved_at":null},"readiness":{"can_publish_update":true,"requires_public_update":false,"update_count":1},"updates":[]}}"#
            let statusCode = request.httpMethod == "DELETE" ? 204 : 200
            let response = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            return (response, Data(responseBody.utf8))
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            token: "mobile-token",
            urlSession: URLSession(configuration: configuration)
        )

        _ = try await client.statusPageIncident(statusPageID: "page-1", incidentID: "incident-1")
        _ = try await client.updateIncidentMetadata(
            statusPageID: "page-1",
            incidentID: "incident-1",
            payload: MobileIncidentMetadataPayload(incidentType: "dependency", severity: "high", affectedService: "Checkout", customerImpact: "degraded", contributingCategory: "dependency")
        )
        _ = try await client.updateIncidentReview(
            statusPageID: "page-1",
            incidentID: "incident-1",
            payload: MobileIncidentReviewPayload(problemDescription: "Upstream unavailable", resolutionDescription: nil)
        )
        _ = try await client.createIncidentFollowUp(
            statusPageID: "page-1",
            incidentID: "incident-1",
            payload: MobileIncidentFollowUpPayload(title: "Add fallback", description: nil, assignedUserID: nil, dueAt: nil, status: nil, externalURL: nil, idempotencyKey: nil),
            idempotencyKey: "follow-up-1"
        )
        _ = try await client.updateIncidentFollowUp(
            statusPageID: "page-1",
            incidentID: "incident-1",
            followUpID: "follow-up-1",
            payload: MobileIncidentFollowUpPayload(title: "Add fallback", description: nil, assignedUserID: nil, dueAt: nil, status: "in_progress", externalURL: nil, idempotencyKey: nil)
        )
        try await client.deleteIncidentFollowUp(statusPageID: "page-1", incidentID: "incident-1", followUpID: "follow-up-1")
        _ = try await client.createIncidentTimelineEvent(
            statusPageID: "page-1",
            incidentID: "incident-1",
            payload: MobileIncidentTimelineEventPayload(title: "Fallback enabled", description: nil, occurredAt: "2026-08-15T09:00:00Z", idempotencyKey: nil),
            idempotencyKey: "timeline-1"
        )
        _ = try await client.updateIncidentTimelineEvent(
            statusPageID: "page-1",
            incidentID: "incident-1",
            eventID: "timeline-1",
            payload: MobileIncidentTimelineEventPayload(title: "Fallback active", description: nil, occurredAt: "2026-08-15T09:00:00Z", idempotencyKey: nil)
        )
        try await client.deleteIncidentTimelineEvent(statusPageID: "page-1", incidentID: "incident-1", eventID: "timeline-1")

        let requests = URLProtocolStub.recordedRequests()
        XCTAssertEqual(requests.map { $0.url?.path }, [
            "/api/mobile/status-pages/page-1/incidents/incident-1",
            "/api/mobile/status-pages/page-1/incidents/incident-1/metadata",
            "/api/mobile/status-pages/page-1/incidents/incident-1/review",
            "/api/mobile/status-pages/page-1/incidents/incident-1/follow-ups",
            "/api/mobile/status-pages/page-1/incidents/incident-1/follow-ups/follow-up-1",
            "/api/mobile/status-pages/page-1/incidents/incident-1/follow-ups/follow-up-1",
            "/api/mobile/status-pages/page-1/incidents/incident-1/timeline",
            "/api/mobile/status-pages/page-1/incidents/incident-1/timeline/timeline-1",
            "/api/mobile/status-pages/page-1/incidents/incident-1/timeline/timeline-1"
        ])
        XCTAssertEqual(requests.map { $0.httpMethod }, ["GET", "PATCH", "PATCH", "POST", "PATCH", "DELETE", "POST", "PATCH", "DELETE"])
        XCTAssertEqual(requests[3].value(forHTTPHeaderField: "Idempotency-Key"), "follow-up-1")
        XCTAssertEqual(requests[6].value(forHTTPHeaderField: "Idempotency-Key"), "timeline-1")
        XCTAssertTrue(String(data: requests[1].httpBody ?? Data(), encoding: .utf8)?.contains("\"severity\":\"high\"") == true)
    }

    func testClientLoadsOnCallAndAcknowledgesPushIncidentWithIdempotencyHeader() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let body: String
            switch request.url?.path {
            case "/api/teams":
                body = #"{"data":{"teams":[{"id":"team-1","name":"Operations"}]}}"#
            case "/api/teams/team-1/on-call-schedules":
                body = #"{"data":[{"id":"schedule-1","name":"Primary rotation"}]}"#
            case "/api/teams/team-1/on-call-schedules/schedule-1/current":
                body = #"{"data":{"user":{"id":"user-2","name":"Current responder"}}}"#
            case "/api/teams/team-1/on-call-schedules/schedule-1/shifts":
                body = #"{"data":[{"user_id":"user-1","starts_at":"2030-01-01T09:00:00Z","ends_at":"2030-01-02T09:00:00Z"}]}"#
            case "/api/mobile/incidents/open":
                body = #"{"data":[{"incident":{"id":"incident-1","monitoring_id":"monitor-1","status":"open","down_at":"2026-12-06T09:00:00Z"},"diagnosis":null}]}"#
            case "/api/mobile/incidents/incident-1":
                body = #"{"data":{"id":"incident-1","acknowledgement":{"acknowledged_at":null,"acknowledged_by":null,"can_acknowledge":true},"escalation":{"step":1,"step_count":2,"iteration":0,"next_at":"2026-12-06T09:05:00Z","stopped_at":null},"monitoring":{"id":"monitor-1","name":"API","target":"https://example.test"},"lifecycle":{"state":"open","opened_at":"2026-12-06T09:00:00Z","resolved_at":null},"readiness":{"can_publish_update":true,"requires_public_update":false,"update_count":0},"updates":[]}}"#
            case "/api/mobile/incidents/incident-1/acknowledge":
                body = #"{"data":{"acknowledged_at":"2026-12-06T09:01:00Z"}}"#
            default:
                body = #"{}"#
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            return (response, Data(body.utf8))
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            token: "mobile-token",
            urlSession: URLSession(configuration: configuration)
        )

        let onCall = try await client.onCallSummary(userID: "user-1")
        XCTAssertEqual(onCall.onCallNow.first?.userName, "Current responder")
        XCTAssertEqual(onCall.myNextShifts.first?.scheduleName, "Primary rotation")
        let openIncidents = try await client.openIncidents()
        XCTAssertEqual(openIncidents.first?.id, "incident-1")
        let workspace = try await client.incidentWorkspace(id: "incident-1")
        XCTAssertEqual(workspace.escalation?.stepCount, 2)
        try await client.acknowledgeIncident(id: "incident-1", idempotencyKey: "notification-1")

        let requests = URLProtocolStub.recordedRequests()
        let acknowledgeRequest = try XCTUnwrap(requests.first { $0.url?.path == "/api/mobile/incidents/incident-1/acknowledge" })
        XCTAssertEqual(acknowledgeRequest.httpMethod, "POST")
        XCTAssertEqual(acknowledgeRequest.value(forHTTPHeaderField: "Idempotency-Key"), "notification-1")
        XCTAssertTrue(requests.contains { $0.url?.path == "/api/teams/team-1/on-call-schedules/schedule-1/shifts" && $0.url?.query == "count=50" })
    }

    func testClientTreatsIncidentWorkspacePermissionErrorsAsForbidden() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(serverURL: URL(string: "https://webguard.example.test")!, urlSession: URLSession(configuration: configuration))

        do {
            _ = try await client.updateIncidentMetadata(
                statusPageID: "page-1",
                incidentID: "incident-1",
                payload: MobileIncidentMetadataPayload(incidentType: nil, severity: nil, affectedService: nil, customerImpact: nil, contributingCategory: nil)
            )
            XCTFail("Expected forbidden response")
        } catch WebGuardAPIError.forbidden {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testClientMapsConsolidatedMonitoringContractAndOwnershipRoutes() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let path = request.url?.path ?? ""
            let responseBody: String

            switch (request.httpMethod, path) {
            case ("GET", "/api/monitorings"):
                responseBody = #"{"data":[{"id":"monitor-1","name":"Keyword","target":"https://example.test","type":"keyword","keyword":"healthy","check_interval_minutes":15,"lifecycle_status":"active","groups":[{"id":"group-1","name":"Production"}],"latest_check":{"status":"up","checked_at":"2026-08-22T10:30:00Z","response_time_ms":128.5},"ownership":{"type":"private","can_manage":true,"team_id":null,"team_name":null},"open_incident":false,"can_manage":true,"maintenance":{"starts_at":"2026-08-22T10:00:00Z","ends_at":"2026-08-22T11:00:00Z","has_recurring_window":true}}],"links":{"first":"https://example.test/api/monitorings?page=1","last":"https://example.test/api/monitorings?page=1","prev":null,"next":null},"meta":{"current_page":1,"last_page":1,"per_page":25,"from":1,"to":1,"total":1,"as_of":"2026-08-22T10:30:00Z"}}"#
            case ("POST", "/api/monitorings"):
                responseBody = #"{"data":{"id":"monitor-2","name":"Created","type":"keyword","keyword":"healthy","check_interval_minutes":5,"lifecycle_status":"active","public_label_enabled":false,"ownership":{"type":"private","can_manage":true,"team_id":null},"group_assignments":[]}}"#
            case ("PATCH", "/api/monitorings/monitor-2"):
                responseBody = #"{"data":{"id":"monitor-2","name":"Updated","type":"keyword","keyword":"healthy","check_interval_minutes":5,"lifecycle_status":"paused","public_label_enabled":false,"ownership":{"type":"private","can_manage":true,"team_id":null},"group_assignments":[{"id":"group-1","name":"Production"}]}}"#
            case ("POST", "/api/monitorings/monitor-1/ownership/team"):
                responseBody = #"{"data":{"id":"monitor-1","ownership":{"type":"team","can_manage":true,"team_id":"team-1","team_name":"Operations"}}}"#
            case ("POST", "/api/monitorings/monitor-1/ownership/private"):
                responseBody = #"{"data":{"id":"monitor-1","ownership":{"type":"private","can_manage":true,"team_id":null,"team_name":null}}}"#
            case ("DELETE", "/api/monitorings/monitor-2"):
                responseBody = ""
            default:
                responseBody = "{}"
            }

            let statusCode = request.httpMethod == "DELETE" ? 204 : 200
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!

            return (response, Data(responseBody.utf8))
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            token: "mobile-token",
            urlSession: URLSession(configuration: configuration)
        )
        let payload = MonitoringMutationPayload(
            name: "Created",
            target: "https://created.example.test",
            type: "keyword",
            status: "active",
            timeout: 10,
            httpMethod: "GET",
            expectedHTTPStatuses: "200-299",
            httpHeaders: [:],
            port: nil,
            keyword: "healthy",
            checkIntervalMinutes: 5
        )

        let monitors = try await client.listMonitorings()
        let created = try await client.createMonitoring(payload)
        let updated = try await client.updateMonitoring(id: "monitor-2", payload: payload)
        let movedToTeam = try await client.moveMonitoring(id: "monitor-1", toTeamID: "team-1")
        let movedToPrivate = try await client.moveMonitoring(id: "monitor-1", toTeamID: nil)
        try await client.deleteMonitoring(id: "monitor-2")

        XCTAssertEqual(monitors.first?.status, "up")
        XCTAssertEqual(monitors.first?.type, "keyword")
        XCTAssertEqual(monitors.first?.keyword, "healthy")
        XCTAssertEqual(monitors.first?.checkIntervalMinutes, 15)
        XCTAssertEqual(monitors.first?.lifecycleStatus, "active")
        XCTAssertEqual(monitors.first?.lastSeenAt ?? .distantPast, Date(timeIntervalSince1970: 1_787_394_600))
        XCTAssertEqual(monitors.first?.groups?.first?.name, "Production")
        XCTAssertEqual(monitors.first?.ownership?.type, "private")
        XCTAssertEqual(created.data.lifecycleStatus, "active")
        XCTAssertEqual(created.data.keyword, "healthy")
        XCTAssertEqual(created.data.checkIntervalMinutes, 5)
        XCTAssertEqual(updated.data.lifecycleStatus, "paused")
        XCTAssertEqual(updated.data.groupAssignments?.first?.id, "group-1")
        XCTAssertEqual(movedToTeam.data.ownership?.teamID, "team-1")
        XCTAssertEqual(movedToPrivate.data.ownership?.type, "private")

        let requests = URLProtocolStub.recordedRequests()
        XCTAssertEqual(requests.map { $0.url?.path }, [
            "/api/monitorings",
            "/api/monitorings",
            "/api/monitorings/monitor-2",
            "/api/monitorings/monitor-1/ownership/team",
            "/api/monitorings/monitor-1/ownership/private",
            "/api/monitorings/monitor-2"
        ])
        XCTAssertEqual(requests.map { $0.httpMethod }, ["GET", "POST", "PATCH", "POST", "POST", "DELETE"])

        let createBody = try XCTUnwrap(requests[1].httpBody)
        let createPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: createBody) as? [String: Any])
        XCTAssertEqual(createPayload["keyword"] as? String, "healthy")
        XCTAssertEqual(createPayload["check_interval_minutes"] as? Int, 5)

        let updateBody = try XCTUnwrap(requests[2].httpBody)
        let updatePayload = try XCTUnwrap(JSONSerialization.jsonObject(with: updateBody) as? [String: Any])
        XCTAssertEqual(updatePayload["keyword"] as? String, "healthy")
        XCTAssertEqual(updatePayload["check_interval_minutes"] as? Int, 5)
    }

    func testListMonitoringsMapsTagsAndAcceptsResponsesWithoutTags() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let responseBody = ##"{"data":[{"id":"monitor-tagged","name":"Tagged","target":"https://tagged.example.test","groups":[],"open_incident":false,"maintenance":{"has_recurring_window":false},"tags":[{"id":"tag-1","name":"Production","color":"#7E22CE"},{"id":"tag-2","name":"Critical","color":null}]},{"id":"monitor-legacy","name":"Legacy","target":"https://legacy.example.test","groups":[],"open_incident":false,"maintenance":{"has_recurring_window":false}}],"meta":{"last_page":1}}"##
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(responseBody.utf8))
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            token: "mobile-token",
            urlSession: URLSession(configuration: configuration)
        )

        let monitors = try await client.listMonitorings()

        XCTAssertEqual(monitors[0].tags, [
            MonitoringTag(id: "tag-1", name: "Production", color: "#7E22CE"),
            MonitoringTag(id: "tag-2", name: "Critical", color: nil)
        ])
        XCTAssertNil(monitors[1].tags)
    }

    func testClientLoadsEveryMonitoringPage() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let page = request.url?.query?.hasSuffix("page=2") == true ? 2 : 1
            let ids = page == 1 ? ["a", "b"] : ["b", "c"]
            let data = ids.map { id in
                #"{"id":"\#(id)","name":"\#(id)","target":"https://example.test","groups":[],"open_incident":false,"maintenance":{"has_recurring_window":false}}"#
            }.joined(separator: ",")
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            return (response, Data(#"{"data":[\#(data)],"meta":{"current_page":\#(page),"last_page":2}}"#.utf8))
        }
        defer { URLProtocolStub.reset() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(serverURL: URL(string: "https://webguard.example.test")!, token: "mobile-token", urlSession: URLSession(configuration: configuration))

        let monitors = try await client.listMonitorings()

        XCTAssertEqual(monitors.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(URLProtocolStub.recordedRequests().compactMap { $0.url?.query }, ["per_page=100&page=1", "per_page=100&page=2"])
    }

    func testClientDecodesCoreTeamsResponse() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            return (response, Data(#"{"data":{"teams":[{"id":"team-1","name":"Operations","description":null,"member_count":2,"monitoring_count":1,"role":"admin"}]}}"#.utf8))
        }
        defer { URLProtocolStub.reset() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(serverURL: URL(string: "https://webguard.example.test")!, token: "mobile-token", urlSession: URLSession(configuration: configuration))

        let teams = try await client.teams()

        XCTAssertEqual(teams.map(\.name), ["Operations"])
    }

    func testClientTreatsUnauthorizedAndUnexpectedMonitoringResponsesAsFailures() async throws {
        URLProtocolStub.reset()
        URLProtocolStub.install { request in
            let statusCode: Int
            let body: Data
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/api/monitorings"):
                statusCode = 401
                body = Data()
            case ("DELETE", "/api/monitorings/monitor-1"):
                statusCode = 403
                body = Data()
            default:
                statusCode = 200
                body = Data("{}".utf8)
            }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, body)
        }
        defer { URLProtocolStub.reset() }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = WebGuardAPIClient(
            serverURL: URL(string: "https://webguard.example.test")!,
            urlSession: URLSession(configuration: configuration)
        )

        do {
            _ = try await client.listMonitorings()
            XCTFail("Expected unauthorized response")
        } catch WebGuardAPIError.unauthorized {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            try await client.deleteMonitoring(id: "monitor-1")
            XCTFail("Expected forbidden response")
        } catch WebGuardAPIError.forbidden {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await client.createMonitoring(MonitoringMutationPayload(name: "API", target: "https://example.test", type: "http", status: "active", timeout: nil, httpMethod: nil, expectedHTTPStatuses: nil, httpHeaders: nil, port: nil))
            XCTFail("Expected decoding failure")
        } catch DecodingError.keyNotFound(_, _) {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testServerErrorDoesNotExposeResponseBody() {
        let message = WebGuardAPIError.requestFailed(503).localizedDescription

        XCTAssertEqual(message, "Der WebGuard-Dienst ist derzeit nicht erreichbar. Bitte versuche es später erneut.")
        XCTAssertFalse(message.contains("<"))
    }

    func testConfigurationRequiresValidHTTPSURLs() throws {
        XCTAssertThrowsError(try WebGuardConfiguration.validatedHTTPSURL(nil))
        XCTAssertThrowsError(try WebGuardConfiguration.validatedHTTPSURL("http://webguard.example.test"))
        XCTAssertThrowsError(try WebGuardConfiguration.validatedHTTPSURL("https://user:password@webguard.example.test"))

        let url = try WebGuardConfiguration.validatedHTTPSURL("https://webguard.example.test/register")

        XCTAssertEqual(url.host, "webguard.example.test")
    }

    func testKnownMonitorToneClassifiesCommonStatuses() {
        XCTAssertEqual(monitor(status: "down").tone, .down)
        XCTAssertEqual(monitor(status: "failed").tone, .down)
        XCTAssertEqual(monitor(status: "maintenance").tone, .maintenance)
        XCTAssertEqual(monitor(status: "active").tone, .up)
        XCTAssertEqual(monitor(status: nil).tone, .unknown)
    }

    func testMobilePushDeviceDecodesSnakeCaseFields() throws {
        let json = """
        {
          "id": "device-1",
          "platform": "ios",
          "push_provider": "apns",
          "enabled": true,
          "last_registered_at": "2026-06-27T08:00:00Z",
          "last_seen_at": "2026-06-27T08:30:00Z"
        }
        """.data(using: .utf8)!

        let device = try JSONDecoder().decode(MobilePushDevice.self, from: json)

        XCTAssertEqual(device.id, "device-1")
        XCTAssertEqual(device.pushProvider, "apns")
        XCTAssertEqual(device.lastRegisteredAt, "2026-06-27T08:00:00Z")
        XCTAssertEqual(device.lastSeenAt, "2026-06-27T08:30:00Z")
    }

    func testNotificationBoardAndEffectivePreferenceDecodeCoreContract() throws {
        let board = """
        {"data":[{"id":"notification-1","event_type":"ssl_expiring","severity":"warning","message":"Certificate expires soon","occurred_at":"2026-08-15T10:00:00Z","read":false,"delivery_status":"failed","monitoring":{"id":"monitor-1","name":"Example","target":"https://example.test"},"cursor":"opaque-cursor"}],"meta":{"next_cursor":"next","has_more":true,"unread_count":3}}
        """.data(using: .utf8)!
        let preference = """
        {"data":{"monitoring_id":"monitor-1","effective":{"notification_on_failure":true,"notification_channels":["mail","apns"],"ssl_expiry_warning_days":14},"source":"team_member","permitted_channels":["mail","apns"],"can_update":false,"updated_at":"2026-08-15T10:00:00Z"}}
        """.data(using: .utf8)!
        let decoder = WebGuardJSONCoding.makeDecoder()

        let decodedBoard = try decoder.decode(MobileNotificationBoardResponse.self, from: board)
        let decodedPreference = try decoder.decode(MonitoringNotificationPreferenceResponse.self, from: preference)

        XCTAssertEqual(decodedBoard.data.first?.eventType, "ssl_expiring")
        XCTAssertEqual(decodedBoard.meta.unreadCount, 3)
        XCTAssertEqual(decodedPreference.data.source, "team_member")
        XCTAssertFalse(decodedPreference.data.canUpdate)
        XCTAssertEqual(decodedPreference.data.sslExpiryWarningDays, 14)
    }

    func testWidgetSnapshotRoundTripsStatusData() throws {
        let snapshot = WidgetSnapshot(
            generatedAt: Date(timeIntervalSince1970: 0),
            monitors: [
                WidgetMonitorSnapshot(
                    id: "monitor-1",
                    name: "Example",
                    target: "https://example.com",
                    status: "down",
                    isDown: true,
                    isMaintenance: false
                )
            ]
        )
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let roundTripped = try decoder.decode(
            WidgetSnapshot.self,
            from: encoder.encode(snapshot)
        )

        XCTAssertEqual(roundTripped, snapshot)
        XCTAssertEqual(roundTripped.monitors[0].statusLabel, "DOWN")
    }

    func testWidgetDeepLinksResolveOverviewAndMonitoring() {
        XCTAssertEqual(WidgetDeepLink.overview.absoluteString, "webguard://monitorings")
        let monitoringURL = WidgetDeepLink.monitoring("monitor-1")!

        XCTAssertEqual(monitoringURL.absoluteString, "webguard://monitoring/monitor-1")
        XCTAssertEqual(WidgetDeepLink.monitoringID(from: monitoringURL), "monitor-1")
    }

    func testWidgetSnapshotStoreClearsAccountData() {
        WidgetSnapshotStore.clear()
        WidgetSnapshotStore.save(monitors: [])
        XCTAssertNotNil(WidgetSnapshotStore.load())

        WidgetSnapshotStore.clear()

        XCTAssertNil(WidgetSnapshotStore.load())
    }

    func testDeepLinksRejectUnknownDestinations() {
        XCTAssertNil(WidgetDeepLink.monitoringID(from: URL(string: "https://example.test/monitoring/monitor-1")!))
        XCTAssertNil(WidgetDeepLink.monitoringID(from: URL(string: "webguard://overview")!))
        XCTAssertNil(WidgetDeepLink.monitoringID(from: URL(string: "webguard://monitoring/")!))
    }

    func testAccessibilityIdentifiersExposeStableStateMatrixTargets() {
        XCTAssertEqual(WebGuardAccessibilityID.notificationNavigation, "webguard.navigation.notifications")
        XCTAssertEqual(WebGuardAccessibilityID.overview, "webguard.overview")
        XCTAssertEqual(WebGuardAccessibilityID.overviewDataState, "webguard.overview.data-state")
        XCTAssertEqual(WebGuardAccessibilityID.overviewUptimeTrend, "webguard.overview.uptime-trend")
        XCTAssertEqual(WebGuardAccessibilityID.overviewDeliveryFailures, "webguard.overview.delivery-failures")
        XCTAssertEqual(WebGuardAccessibilityID.overviewServiceLandscape, "webguard.overview.service-landscape")
        XCTAssertEqual(WebGuardAccessibilityID.service("monitor-1"), "webguard.overview.service.monitor-1")
        XCTAssertEqual(WebGuardAccessibilityID.attention("incident-1"), "webguard.overview.attention.incident-1")
        XCTAssertEqual(WebGuardAccessibilityID.monitoringDetail("monitor-1"), "webguard.monitorings.detail.monitor-1")
        XCTAssertEqual(WebGuardAccessibilityID.monitoringPerformance, "webguard.monitorings.performance")
        XCTAssertEqual(WebGuardAccessibilityID.monitoringServerHealth, "webguard.monitorings.server-health")
        XCTAssertEqual(WebGuardAccessibilityID.monitoringUptimeCalendar, "webguard.monitorings.uptime-calendar")
        XCTAssertEqual(
            WebGuardAccessibilityID.monitoringUptimeCalendarDay("2026-08-15"),
            "webguard.monitorings.uptime-calendar-day.2026-08-15"
        )
        XCTAssertEqual(WebGuardAccessibilityID.statusPageIncidentMetadata, "webguard.status-pages.incident.metadata")
        XCTAssertEqual(WebGuardAccessibilityID.statusPageIncidentTimeline, "webguard.status-pages.incident.timeline")
        XCTAssertEqual(WebGuardAccessibilityID.statusPageIncidentFollowUps, "webguard.status-pages.incident.follow-ups")
        XCTAssertEqual(WebGuardAccessibilityID.notificationRow("event-1"), "webguard.notifications.row.event-1")
        XCTAssertEqual(WebGuardAccessibilityID.pushToggle, "webguard.settings.push-toggle")
        XCTAssertEqual(WebGuardAccessibilityID.signOut, "webguard.settings.sign-out")
    }

    private func monitor(status: String?) -> KnownMonitor {
        KnownMonitor(
            id: "monitor-1",
            name: "Example",
            target: "https://example.com",
            status: status,
            lastSeenAt: Date(timeIntervalSince1970: 0)
        )
    }
}

private final class URLProtocolStub: URLProtocol {
    private static let lock = NSLock()
    private static var handler: ((URLRequest) -> (HTTPURLResponse, Data))?
    private static var requests: [URLRequest] = []

    static func install(_ handler: @escaping (URLRequest) -> (HTTPURLResponse, Data)) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        requests = []
        lock.unlock()
    }

    static func recordedRequests() -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        var recordedRequest = request
        if recordedRequest.httpBody == nil, let bodyStream = recordedRequest.httpBodyStream {
            bodyStream.open()
            defer { bodyStream.close() }

            var body = Data()
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
            defer { buffer.deallocate() }

            while bodyStream.hasBytesAvailable {
                let count = bodyStream.read(buffer, maxLength: 4096)
                guard count > 0 else { break }
                body.append(buffer, count: count)
            }
            recordedRequest.httpBody = body
        }

        Self.lock.lock()
        Self.requests.append(recordedRequest)
        let handler = Self.handler
        Self.lock.unlock()

        guard let handler else {
            fatalError("URLProtocolStub was used without a response handler.")
        }

        let (response, data) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !data.isEmpty {
            client?.urlProtocol(self, didLoad: data)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
final class AppStateTests: XCTestCase {
    func testQuietHoursAppStateLoadSaveFailuresAndLateResult() async {
        let api = MockAPIClient()
        let value = QuietHours(enabled: false, startsAt: "22:00", endsAt: "07:00", timezone: "UTC", channels: [])
        api.quietHoursResult = .success(value)
        api.updateQuietHoursResult = .success(QuietHours(enabled: true, startsAt: "22:00", endsAt: "07:00", timezone: "UTC", channels: []))
        let keychain = InMemorySessionStore(session: Fixtures.session())
        let state = AppState(keychain: keychain, cache: InMemoryCacheStore(), apnsService: .shared, clientFactory: { _ in api })
        await state.loadQuietHours()
        XCTAssertEqual(state.quietHours, value)
        let saved = await state.saveQuietHours(QuietHours(enabled: true, startsAt: "22:00", endsAt: "07:00", timezone: "UTC", channels: []))
        XCTAssertTrue(saved)
        XCTAssertEqual(state.quietHours?.enabled, true)
        api.updateQuietHoursResult = .failure(TestError.requestFailed)
        let failedSave = await state.saveQuietHours(value)
        XCTAssertFalse(failedSave)
        XCTAssertEqual(state.quietHours?.enabled, true)

        let lateAPI = MockAPIClient()
        lateAPI.quietHoursResult = .success(value)
        let gate = AsyncTestGate()
        lateAPI.quietHoursGate = gate
        let started = expectation(description: "quiet hours request started")
        lateAPI.onQuietHoursStarted = { started.fulfill() }
        let lateState = AppState(keychain: keychain, cache: InMemoryCacheStore(), apnsService: .shared, clientFactory: { _ in lateAPI })
        let load = Task { await lateState.loadQuietHours() }
        await fulfillment(of: [started], timeout: 2)
        await lateState.signOut()
        await gate.open()
        await load.value
        XCTAssertNil(lateState.quietHours)
    }

    func testQuietHoursLoadUnsupportedFailureAndAuthorizationHandling() async {
        let unsupportedAPI = MockAPIClient()
        let unsupportedState = AppState(keychain: InMemorySessionStore(session: Fixtures.session()), cache: InMemoryCacheStore(), apnsService: .shared, clientFactory: { _ in unsupportedAPI })
        await unsupportedState.loadQuietHours()
        XCTAssertEqual(unsupportedState.quietHoursLoadState, .unsupported)

        let failedAPI = MockAPIClient()
        failedAPI.quietHoursResult = .failure(TestError.requestFailed)
        let failedState = AppState(keychain: InMemorySessionStore(session: Fixtures.session()), cache: InMemoryCacheStore(), apnsService: .shared, clientFactory: { _ in failedAPI })
        await failedState.loadQuietHours()
        XCTAssertEqual(failedState.quietHoursLoadState, .failed)

        let forbiddenAPI = MockAPIClient()
        forbiddenAPI.updateQuietHoursResult = .failure(WebGuardAPIError.forbidden)
        let forbiddenState = AppState(keychain: InMemorySessionStore(session: Fixtures.session()), cache: InMemoryCacheStore(), apnsService: .shared, clientFactory: { _ in forbiddenAPI })
        let value = QuietHours(enabled: true, startsAt: "22:00", endsAt: "07:00", timezone: "UTC", channels: [])
        let forbiddenSave = await forbiddenState.saveQuietHours(value)
        XCTAssertFalse(forbiddenSave)
        XCTAssertNotNil(forbiddenState.session)

        let unauthorizedAPI = MockAPIClient()
        unauthorizedAPI.quietHoursResult = .failure(WebGuardAPIError.unauthorized)
        let unauthorizedState = AppState(keychain: InMemorySessionStore(session: Fixtures.session()), cache: InMemoryCacheStore(), apnsService: .shared, clientFactory: { _ in unauthorizedAPI })
        await unauthorizedState.loadQuietHours()
        XCTAssertNil(unauthorizedState.session)
    }

    func testAppStateLoadsCachedOverviewAndFreshnessState() {
        let monitor = Fixtures.monitor(status: "up")
        let overview = Fixtures.overview(for: monitor, recommendedAction: "notifications")
        let cache = InMemoryCacheStore(
            monitors: [monitor],
            overview: overview,
            lastRefreshAt: Date().addingTimeInterval(-600)
        )
        let sessionStore = InMemorySessionStore(session: Fixtures.session())
        let api = MockAPIClient()

        let state = AppState(
            keychain: sessionStore,
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        XCTAssertEqual(state.overview.recommendedAction, "notifications")
        XCTAssertEqual(state.monitors, [monitor])
        XCTAssertTrue(state.isMonitoringDataStale)
    }

    func testOverviewRefreshKeepsMonitorDetailsAndTheRestOfTheList() async {
        var first = Fixtures.monitor(status: "up")
        first.type = "keyword"
        first.groups = [MonitoringGroupReference(id: "group-1", name: "Production")]
        var second = first
        second.id = "monitor-2"
        var overview = Fixtures.overview(for: first, recommendedAction: "monitorings")
        overview.summary.total = 2
        let api = MockAPIClient()
        api.overviewResult = .success(overview)
        api.monitoringsResult = .success([first, second])
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: InMemoryCacheStore(monitors: [first, second]),
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshOverview()
        XCTAssertEqual(state.monitors, [first, second])

        // The full list cannot be loaded: keep what is there instead of the first page.
        api.monitoringsResult = .failure(TestError.requestFailed)
        await state.refreshOverview()
        XCTAssertEqual(state.monitors.map(\.id), [first.id, second.id])

        // The overview holds everything: it replaces the list and keeps the details.
        overview.summary.total = 1
        api.overviewResult = .success(overview)
        await state.refreshOverview()
        XCTAssertEqual(state.monitors.map(\.id), [first.id])
        XCTAssertEqual(state.monitors.first?.type, "keyword")
        XCTAssertEqual(state.monitors.first?.groups, first.groups)
    }

    func testPushEventDoesNotShrinkTheListToTheCachedLimit() async {
        let all = (0..<150).map { index in
            var monitor = Fixtures.monitor(status: "up")
            monitor.id = "monitor-\(index)"
            return monitor
        }
        let api = MockAPIClient()
        api.monitoringsResult = .success(all)
        let cache = InMemoryCacheStore()
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )
        await state.refreshMonitorings()

        NotificationCenter.default.post(name: .didReceivePushEvent, object: PushEvent(
            id: "event-1", eventType: "incident", severity: "critical", monitoringID: "monitor-120",
            monitoringName: "API", monitoringTarget: "https://example.test", occurredAt: Date(),
            notificationID: "event-1", receivedAt: Date()
        ))
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(state.monitors.count, 150)
    }

    func testMonitoringDataBecomesStaleAfterFiveMinuteBudget() {
        let monitor = Fixtures.monitor(status: "up")
        let now = Date()
        let freshState = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: InMemoryCacheStore(
                monitors: [monitor],
                lastRefreshAt: now.addingTimeInterval(-WebGuardBudgets.monitoringFreshnessWindow + 1)
            ),
            apnsService: .shared,
            clientFactory: { _ in MockAPIClient() }
        )
        let staleState = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: InMemoryCacheStore(
                monitors: [monitor],
                lastRefreshAt: now.addingTimeInterval(-WebGuardBudgets.monitoringFreshnessWindow - 1)
            ),
            apnsService: .shared,
            clientFactory: { _ in MockAPIClient() }
        )

        XCTAssertFalse(freshState.isMonitoringDataStale)
        XCTAssertTrue(staleState.isMonitoringDataStale)
    }

    func testSignInStartsMonitoringAndOverviewRequestsConcurrently() async {
        let monitor = Fixtures.monitor(status: "up")
        let cache = InMemoryCacheStore()
        let sessionStore = InMemorySessionStore()
        let api = MockAPIClient()
        api.loginResult = .success(MobileLoginData(
            token: "mobile-token",
            user: AuthenticatedUser(id: "user-1", name: "Test User", email: "test@example.test")
        ))
        api.monitoringsResult = .success([monitor])
        api.notificationBoardResult = .success(MobileNotificationBoardResponse(
            data: [],
            meta: MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 0)
        ))

        let monitoringGate = AsyncTestGate()
        api.monitoringListGate = monitoringGate
        let monitoringsStarted = expectation(description: "monitorings request started")
        let overviewStarted = expectation(description: "overview request started before monitorings finished")
        api.onMonitoringListStarted = { monitoringsStarted.fulfill() }
        api.onOverviewStarted = { overviewStarted.fulfill() }

        let state = AppState(
            keychain: sessionStore,
            cache: cache,
            apnsService: FakePushService(),
            deviceContextProvider: FakeDeviceContextProvider(),
            apiClientFactory: WebGuardAPIClientFactory(
                unauthenticatedClient: { _ in api },
                authenticatedClient: { _ in api }
            ),
            serverURLProvider: { URL(string: "https://example.test")! }
        )
        let signInTask = Task { await state.signIn(email: "test@example.test", password: "secret") }

        await fulfillment(of: [monitoringsStarted, overviewStarted], timeout: 2)
        await monitoringGate.open()
        await signInTask.value

        XCTAssertEqual(state.authenticationState, .authenticated)
        let requestCount = await api.monitoringRequestCounter.value()
        XCTAssertEqual(requestCount, 1)
    }

    func testConcurrentMonitoringRefreshesShareOneRequest() async {
        let api = MockAPIClient()
        api.monitoringsResult = .success([Fixtures.monitor(status: "up")])
        let cache = InMemoryCacheStore()
        let monitoringGate = AsyncTestGate()
        api.monitoringListGate = monitoringGate
        let refreshStarted = expectation(description: "monitoring refresh started")
        api.onMonitoringListStarted = { refreshStarted.fulfill() }
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        let firstRefresh = Task { await state.refreshMonitorings() }
        await fulfillment(of: [refreshStarted], timeout: 2)
        await state.refreshMonitorings()
        await monitoringGate.open()
        await firstRefresh.value

        let requestCount = await api.monitoringRequestCounter.value()
        XCTAssertEqual(requestCount, 1)
        XCTAssertEqual(state.monitors, [Fixtures.monitor(status: "up")])
    }

    func testOverviewFailureKeepsCachedDataAndMarksOffline() async {
        let monitor = Fixtures.monitor(status: "down")
        let overview = Fixtures.overview(for: monitor, recommendedAction: "incidents")
        let cache = InMemoryCacheStore(monitors: [monitor], overview: overview)
        let sessionStore = InMemorySessionStore(session: Fixtures.session())
        let api = MockAPIClient()
        api.overviewResult = .failure(TestError.requestFailed)

        let state = AppState(
            keychain: sessionStore,
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshOverview()

        XCTAssertTrue(state.isOffline)
        XCTAssertEqual(state.overview, overview)
        XCTAssertEqual(state.session, sessionStore.session)
        XCTAssertNotNil(state.errorMessage)
    }

    func testOverviewRefreshUpdatesFreshnessTimestamp() async {
        let monitor = Fixtures.monitor(status: "up")
        let staleRefresh = Date().addingTimeInterval(-600)
        let cache = InMemoryCacheStore(monitors: [monitor], lastRefreshAt: staleRefresh)
        let sessionStore = InMemorySessionStore(session: Fixtures.session())
        let api = MockAPIClient()
        api.overviewResult = .success(Fixtures.overview(for: monitor, recommendedAction: "notifications"))
        let state = AppState(
            keychain: sessionStore,
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshOverview()

        XCTAssertFalse(state.isMonitoringDataStale)
        XCTAssertNotNil(cache.loadLastMonitoringRefreshAt())
        XCTAssertGreaterThan(state.lastMonitoringRefreshAt ?? .distantPast, staleRefresh)
    }

    func testOverviewIsPublishedBeforeOnCallArrives() async {
        let monitor = Fixtures.monitor(status: "up")
        let overview = Fixtures.overview(for: monitor, recommendedAction: "monitorings")
        let cache = InMemoryCacheStore()
        let api = MockAPIClient()
        api.overviewResult = .success(overview)
        api.onCallSummaryResult = .success(Self.onCall("Current responder"))
        let onCallGate = AsyncTestGate()
        api.onCallGate = onCallGate
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshOverview()

        XCTAssertEqual(state.overview, overview)
        XCTAssertEqual(cache.loadOverview(), overview)
        XCTAssertEqual(state.monitoringLoadState, .loaded)

        await onCallGate.open()
        await state.onCallFill?.value

        XCTAssertEqual(state.overview.onCall, Self.onCall("Current responder"))
        XCTAssertEqual(cache.loadOverview()?.onCall, Self.onCall("Current responder"))
    }

    func testRefreshKeepsPreviousOnCallUntilNewAnswerAndClearsItOnFailure() async {
        var cached = Fixtures.overview(for: Fixtures.monitor(status: "up"), recommendedAction: "monitorings")
        cached.onCall = Self.onCall("Previous responder")
        let api = MockAPIClient()
        api.overviewResult = .success(Fixtures.overview(for: Fixtures.monitor(status: "down"), recommendedAction: "incidents"))
        api.onCallSummaryResult = .failure(TestError.requestFailed)
        let onCallGate = AsyncTestGate()
        api.onCallGate = onCallGate
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: InMemoryCacheStore(overview: cached),
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshOverview()
        XCTAssertEqual(state.overview.onCall, Self.onCall("Previous responder"))

        await onCallGate.open()
        await state.onCallFill?.value
        XCTAssertNil(state.overview.onCall)
    }

    func testLateOnCallIsDiscardedAfterSignOut() async {
        let cache = InMemoryCacheStore()
        let api = MockAPIClient()
        api.overviewResult = .success(Fixtures.overview(for: Fixtures.monitor(status: "up"), recommendedAction: "monitorings"))
        api.onCallSummaryResult = .success(Self.onCall("Old account"))
        let onCallGate = AsyncTestGate()
        api.onCallGate = onCallGate
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshOverview()
        let fill = state.onCallFill
        await state.signOut()
        await onCallGate.open()
        await fill?.value

        XCTAssertNil(state.overview.onCall)
        XCTAssertNil(cache.loadOverview())
    }

    func testOlderOverlappingRefreshDoesNotOverwriteNewerOne() async {
        let older = Fixtures.overview(for: Fixtures.monitor(status: "down"), recommendedAction: "incidents")
        let newer = Fixtures.overview(for: Fixtures.monitor(status: "up"), recommendedAction: "monitorings")
        let api = MockAPIClient()
        api.overviewResult = .success(older)
        let overviewGate = AsyncTestGate()
        api.overviewGate = overviewGate
        let olderStarted = expectation(description: "older overview request started")
        api.onOverviewStarted = { olderStarted.fulfill() }
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: InMemoryCacheStore(),
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        let olderRefresh = Task { await state.refreshOverview() }
        await fulfillment(of: [olderStarted], timeout: 2)
        api.onOverviewStarted = nil
        api.overviewGate = nil
        api.overviewResult = .success(newer)
        await state.refreshOverview()
        await overviewGate.open()
        await olderRefresh.value

        XCTAssertEqual(state.overview.recommendedAction, newer.recommendedAction)
    }

    private static func onCall(_ name: String) -> OnCallSummary {
        OnCallSummary(
            onCallNow: [OnCallAssignment(teamID: "t", teamName: "Operations", scheduleID: "s", scheduleName: "Primary", userName: name)],
            myNextShifts: []
        )
    }

    func testNotificationBoardRefreshCachesServerEntriesAndUnreadCount() async {
        let entry = MobileNotificationBoardEntry(
            id: "notification-1",
            eventType: "incident",
            severity: "critical",
            message: "Example is down",
            occurredAt: Date(),
            read: false,
            deliveryStatus: "unknown",
            monitoring: MobileNotificationBoardMonitoring(id: "monitor-1", name: "Example", target: "https://example.test"),
            cursor: "cursor-1"
        )
        let cache = InMemoryCacheStore()
        let api = MockAPIClient()
        api.notificationBoardResult = .success(MobileNotificationBoardResponse(
            data: [entry],
            meta: MobileNotificationBoardMeta(nextCursor: "next", hasMore: true, unreadCount: 1)
        ))
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshNotificationBoard()

        XCTAssertEqual(state.notificationBoard, [entry])
        XCTAssertEqual(state.notificationBoardMeta.unreadCount, 1)
        XCTAssertEqual(cache.loadNotificationBoard()?.entries, [entry])
        XCTAssertFalse(state.isNotificationBoardStale)
    }

    func testNotificationBoardUsesCachedUnreadCountWhenRefreshFails() async {
        let entry = MobileNotificationBoardEntry(
            id: "notification-cached",
            eventType: "incident",
            severity: "critical",
            message: "Example is down",
            occurredAt: Date(),
            read: false,
            deliveryStatus: "unknown",
            monitoring: MobileNotificationBoardMonitoring(id: "monitor-1", name: "Example", target: "https://example.test"),
            cursor: "cursor-cached"
        )
        let cache = InMemoryCacheStore(notificationBoard: CachedNotificationBoard(
            entries: [entry],
            meta: MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 1),
            fetchedAt: Date().addingTimeInterval(-600)
        ))
        let api = MockAPIClient()
        api.notificationBoardResult = .failure(TestError.requestFailed)
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshNotificationBoard()

        XCTAssertEqual(state.notificationBoardMeta.unreadCount, 1)
        XCTAssertEqual(state.notificationBoard, [entry])
        XCTAssertTrue(state.isOffline)
        XCTAssertTrue(state.isNotificationBoardStale)
    }

    func testPushEventIncrementsNotificationUnreadCount() async {
        let cache = InMemoryCacheStore(notificationBoard: CachedNotificationBoard(
            entries: [],
            meta: MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 1),
            fetchedAt: Date()
        ))
        let api = MockAPIClient()
        api.notificationBoardResult = .success(MobileNotificationBoardResponse(
            data: [],
            meta: MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 2)
        ))
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )
        let event = PushEvent(
            id: "push-1",
            eventType: "incident",
            severity: "critical",
            monitoringID: "monitor-1",
            monitoringName: "Example",
            monitoringTarget: "https://example.test",
            occurredAt: Date(),
            notificationID: "notification-push-1",
            receivedAt: Date()
        )

        NotificationCenter.default.post(name: .didReceivePushEvent, object: event)
        await Task.yield()
        await Task.yield()

        XCTAssertEqual(state.notificationBoardMeta.unreadCount, 2)
        XCTAssertEqual(state.notificationBoard.first?.id, "local-notification-push-1")
    }

    func testMarkingNotificationReadRollsBackUnreadCountWhenRequestFails() async {
        let entry = MobileNotificationBoardEntry(
            id: "notification-rollback",
            eventType: "incident",
            severity: "critical",
            message: "Example is down",
            occurredAt: Date(),
            read: false,
            deliveryStatus: "unknown",
            monitoring: MobileNotificationBoardMonitoring(id: "monitor-1", name: "Example", target: "https://example.test"),
            cursor: "cursor-rollback"
        )
        let cache = InMemoryCacheStore(notificationBoard: CachedNotificationBoard(
            entries: [entry],
            meta: MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 1),
            fetchedAt: Date()
        ))
        let api = MockAPIClient()
        api.markNotificationReadResult = .failure(TestError.requestFailed)
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.markNotificationRead(entry)

        XCTAssertEqual(state.notificationBoard, [entry])
        XCTAssertEqual(state.notificationBoardMeta.unreadCount, 1)
        XCTAssertNotNil(state.errorMessage)
    }

    func testMarkingAllNotificationsReadHidesUnreadCount() async {
        let entry = MobileNotificationBoardEntry(
            id: "notification-all",
            eventType: "incident",
            severity: "critical",
            message: "Example is down",
            occurredAt: Date(),
            read: false,
            deliveryStatus: "unknown",
            monitoring: MobileNotificationBoardMonitoring(id: "monitor-1", name: "Example", target: "https://example.test"),
            cursor: "cursor-all"
        )
        let cache = InMemoryCacheStore(notificationBoard: CachedNotificationBoard(
            entries: [entry],
            meta: MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 1),
            fetchedAt: Date()
        ))
        let api = MockAPIClient()
        api.markAllNotificationReadResult = .success(0)
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.markAllNotificationsRead()

        XCTAssertEqual(state.notificationBoardMeta.unreadCount, 0)
        XCTAssertTrue(state.notificationBoard.allSatisfy(\.read))
    }

    func testUnauthorizedOverviewClearsSessionCachesAndWidgetData() async {
        let monitor = Fixtures.monitor(status: "down")
        let cache = InMemoryCacheStore(
            monitors: [monitor],
            overview: Fixtures.overview(for: monitor, recommendedAction: "incidents")
        )
        let sessionStore = InMemorySessionStore(session: Fixtures.session(deviceID: "device-1"))
        let api = MockAPIClient()
        api.overviewResult = .failure(WebGuardAPIError.unauthorized)

        let state = AppState(
            keychain: sessionStore,
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )
        WidgetSnapshotStore.save(monitors: [Fixtures.widgetMonitor])

        await state.refreshOverview()

        XCTAssertNil(state.session)
        XCTAssertNil(sessionStore.session)
        XCTAssertTrue(cache.loadMonitors().isEmpty)
        XCTAssertNil(cache.loadOverview())
        XCTAssertNil(WidgetSnapshotStore.load())
        XCTAssertEqual(api.logoutCount, 1)
        XCTAssertEqual(state.errorMessage, WebGuardAPIError.unauthorized.localizedDescription)
    }

    func testForbiddenRequestKeepsSessionAndCaches() async {
        let sessionStore = InMemorySessionStore(session: Fixtures.session())
        let cache = InMemoryCacheStore(monitors: [Fixtures.monitor(status: "up")])
        let api = MockAPIClient()
        api.monitoringsResult = .failure(WebGuardAPIError.forbidden)
        let state = AppState(
            keychain: sessionStore,
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.refreshMonitorings()

        XCTAssertNotNil(state.session)
        XCTAssertNotNil(sessionStore.session)
        XCTAssertEqual(cache.loadMonitors().count, 1)
        XCTAssertEqual(api.logoutCount, 0)
        XCTAssertEqual(state.errorMessage, "Diese Aktion ist für dein Konto nicht erlaubt.")
    }

    func testForbiddenPushRegistrationKeepsSessionAndAllowsSkippingSetup() async {
        var session = Fixtures.session()
        session.pushSetupCompleted = false
        let sessionStore = InMemorySessionStore(session: session)
        let api = MockAPIClient()
        api.registerDeviceResult = .failure(WebGuardAPIError.forbidden)
        let state = AppState(
            keychain: sessionStore,
            cache: InMemoryCacheStore(),
            apnsService: FakePushService(),
            deviceContextProvider: FakeDeviceContextProvider(),
            apiClientFactory: WebGuardAPIClientFactory(
                unauthenticatedClient: { _ in api },
                authenticatedClient: { _ in api }
            ),
            serverURLProvider: { URL(string: "https://example.test")! }
        )

        await state.registerForPush()

        XCTAssertEqual(state.session?.pushSetupCompleted, false)
        XCTAssertEqual(api.logoutCount, 0)
        XCTAssertEqual(
            state.errorMessage,
            "Push-Benachrichtigungen sind für dieses Konto nicht verfügbar. Du kannst WebGuard ohne Push nutzen."
        )

        state.completePushSetupLater()

        XCTAssertEqual(state.session?.pushSetupCompleted, true)
        XCTAssertEqual(sessionStore.session?.pushSetupCompleted, true)
    }

    func testSignInUsesInjectedClientsAndPublishesExplicitStates() async {
        let monitor = Fixtures.monitor(status: "up")
        let sessionStore = InMemorySessionStore()
        let cache = InMemoryCacheStore()
        let api = MockAPIClient()
        api.loginResult = .success(MobileLoginData(
            token: "mobile-token",
            user: AuthenticatedUser(id: "user-1", name: "Test User", email: "test@example.test")
        ))
        api.monitoringsResult = .success([monitor])
        api.notificationBoardResult = .success(MobileNotificationBoardResponse(
            data: [],
            meta: MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 0)
        ))

        let state = AppState(
            keychain: sessionStore,
            cache: cache,
            apnsService: FakePushService(),
            deviceContextProvider: FakeDeviceContextProvider(),
            apiClientFactory: WebGuardAPIClientFactory(
                unauthenticatedClient: { _ in api },
                authenticatedClient: { _ in api }
            ),
            serverURLProvider: { URL(string: "https://example.test")! }
        )

        await state.signIn(email: "test@example.test", password: "secret")

        XCTAssertEqual(state.authenticationState, .authenticated)
        XCTAssertEqual(state.monitoringLoadState, .loaded)
        XCTAssertEqual(state.operationState, .idle)
        XCTAssertEqual(state.session?.accessToken, "mobile-token")
        XCTAssertEqual(cache.loadMonitors(), [monitor])
        XCTAssertNil(state.alert)
    }

    func testNotificationPreferencesLoadConcurrentlyUpToTheLimit() async {
        let limit = WebGuardBudgets.notificationPreferenceConcurrency
        let api = MockAPIClient()
        let gate = AsyncTestGate()
        let counter = TestRequestCounter()
        let saturated = expectation(description: "limit requests in flight")
        api.preferenceHandler = { id in
            await counter.increment()
            if await counter.value() == limit { saturated.fulfill() }
            await gate.wait()
            return Self.preference(id)
        }
        let cache = InMemoryCacheStore(monitors: Self.monitors(limit * 3))
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        let load = Task { await state.loadNotificationPreferences() }
        await fulfillment(of: [saturated], timeout: 2)
        try? await Task.sleep(nanoseconds: 50_000_000)
        let inFlight = await counter.value()
        XCTAssertEqual(inFlight, limit)
        await gate.open()
        await load.value

        XCTAssertEqual(state.notificationPreferences.count, limit * 3)
        XCTAssertEqual(cache.loadNotificationPreferences().count, limit * 3)
    }

    func testNotificationPreferenceFailureStopsLoadingAndShowsError() async {
        let api = MockAPIClient()
        let counter = TestRequestCounter()
        api.preferenceHandler = { _ in
            await counter.increment()
            throw TestError.requestFailed
        }
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: InMemoryCacheStore(monitors: Self.monitors(30)),
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        await state.loadNotificationPreferences()

        let requests = await counter.value()
        XCTAssertLessThanOrEqual(requests, WebGuardBudgets.notificationPreferenceConcurrency)
        XCTAssertNotNil(state.errorMessage)
        XCTAssertTrue(state.notificationPreferences.isEmpty)
    }

    func testNotificationPreferencesArrivingAfterSignOutAreDiscarded() async {
        let api = MockAPIClient()
        let gate = AsyncTestGate()
        let started = expectation(description: "preference request started")
        api.preferenceHandler = { id in
            started.fulfill()
            await gate.wait()
            return Self.preference(id)
        }
        let cache = InMemoryCacheStore(monitors: Self.monitors(1))
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        let load = Task { await state.loadNotificationPreferences() }
        await fulfillment(of: [started], timeout: 2)
        await state.signOut()
        await gate.open()
        await load.value

        XCTAssertTrue(state.notificationPreferences.isEmpty)
        XCTAssertTrue(cache.loadNotificationPreferences().isEmpty)
        XCTAssertNil(state.errorMessage)
    }

    private static func monitors(_ count: Int) -> [KnownMonitor] {
        (0..<count).map { index in
            var monitor = Fixtures.monitor(status: "up")
            monitor.id = "monitor-\(index)"
            return monitor
        }
    }

    private nonisolated static func preference(_ id: String) -> MonitoringNotificationPreference {
        let json = #"{"monitoring_id":"\#(id)","effective":{"notification_on_failure":true,"notification_channels":["push"],"ssl_expiry_warning_days":14},"source":"user","permitted_channels":["push"],"can_update":true,"updated_at":null}"#
        return try! WebGuardJSONCoding.makeDecoder().decode(MonitoringNotificationPreference.self, from: Data(json.utf8))
    }

    func testDetailRefreshKeepsCachedPayloadWhenOffline() async throws {
        let cachedDetail = try Fixtures.monitoringDetail()
        let monitor = Fixtures.monitor(status: "up")
        let cache = InMemoryCacheStore(monitors: [monitor])
        cache.monitoringDetails = [monitor.id: CachedMonitoringDetail(payload: cachedDetail, fetchedAt: Date())]
        let api = MockAPIClient()
        api.detailResult = .failure(TestError.requestFailed)
        let state = AppState(
            keychain: InMemorySessionStore(session: Fixtures.session()),
            cache: cache,
            apnsService: .shared,
            clientFactory: { _ in api }
        )

        let result = await state.refreshMonitoringDetail(monitor.id)

        XCTAssertEqual(result, cachedDetail)
        XCTAssertTrue(state.isOffline)
    }
}

private enum TestError: Error {
    case requestFailed
    case unexpectedCall
}

private enum Fixtures {
    static let widgetMonitor = WidgetMonitorSnapshot(
        id: "monitor-1",
        name: "API",
        target: "https://example.test",
        status: "up",
        isDown: false,
        isMaintenance: false
    )

    static func session(deviceID: String? = nil) -> StoredSession {
        StoredSession(
            serverURL: URL(string: "https://example.test")!,
            accessToken: "test-token",
            user: AuthenticatedUser(id: "user-1", name: "Test User", email: "test@example.test"),
            deviceID: deviceID,
            pushSetupCompleted: true,
            pushNotificationsEnabled: true,
            lastAPICallAt: Date(),
            lastTokenRefreshAt: Date()
        )
    }

    static func monitor(status: String?) -> KnownMonitor {
        KnownMonitor(
            id: "monitor-1",
            name: "API",
            target: "https://example.test",
            status: status,
            lastSeenAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    static func overview(for monitor: KnownMonitor, recommendedAction: String) -> MobileOverviewPayload {
        var overview = MobileOverviewPayload.fallback(monitors: [monitor], events: [])
        overview.recommendedAction = recommendedAction
        return overview
    }

    static func monitoringDetail() throws -> MobileMonitoringDetailResponse {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(
            MobileMonitoringDetailResponse.self,
            from: """
            {"data":{"summary":{"id":"monitor-1","name":"API","target":"https://example.test"},"current_check":{},"availability":{"has_data":false,"uptime":{"minutes":0,"total":0},"downtime":{"minutes":0,"total":0},"unknown":{"minutes":0,"total":0}},"response_times":{"data":[],"aggregated":{}},"incidents":[],"heatmap":[],"maintenance":{"active":false,"has_recurring_window":false},"ssl":null,"domain":null,"uptime_calendar":{},"capabilities":{"can_manage":false}},"meta":{"generated_at":"2026-08-15T08:00:00Z","range":{"days":30,"from":"2026-07-16T00:00:00Z","to":"2026-08-15T08:00:00Z"},"incidents":{"limit":20,"offset":0,"has_more":false,"next_offset":null},"sections":{}}}
            """.data(using: .utf8)!
        )
    }
}

private final class InMemorySessionStore: SessionStore {
    var session: StoredSession?

    init(session: StoredSession? = nil) {
        self.session = session
    }

    func loadSession() throws -> StoredSession? { session }

    func saveSession(_ session: StoredSession) throws {
        self.session = session
    }

    func clearSession() throws {
        session = nil
    }
}

private final class InMemoryCacheStore: CacheStore {
    var monitors: [KnownMonitor]
    var events: [PushEvent]
    var overview: MobileOverviewPayload?
    var monitoringDetails: [String: CachedMonitoringDetail] = [:]
    var notificationPreferences: [String: MonitoringNotificationPreference]
    var notificationBoard: CachedNotificationBoard?
    var lastRefreshAt: Date?

    init(
        monitors: [KnownMonitor] = [],
        events: [PushEvent] = [],
        overview: MobileOverviewPayload? = nil,
        notificationPreferences: [String: MonitoringNotificationPreference] = [:],
        lastRefreshAt: Date? = nil,
        notificationBoard: CachedNotificationBoard? = nil
    ) {
        self.monitors = monitors
        self.events = events
        self.overview = overview
        self.notificationPreferences = notificationPreferences
        self.lastRefreshAt = lastRefreshAt
        self.notificationBoard = notificationBoard
    }

    func activate(for userID: String?) {}
    func loadMonitors() -> [KnownMonitor] { monitors }
    func saveMonitors(_ monitors: [KnownMonitor]) { self.monitors = Array(monitors.prefix(100)) }
    func upsertMonitor(_ monitor: KnownMonitor) {
        saveMonitors([monitor] + monitors.filter { $0.id != monitor.id })
    }
    func loadEvents() -> [PushEvent] { events }
    func addEvent(_ event: PushEvent) {
        events = Array(([event] + events.filter { $0.id != event.id }).prefix(50))
    }
    func loadNotificationPreferences() -> [String: MonitoringNotificationPreference] { notificationPreferences }
    func saveNotificationPreferences(_ preferences: [String: MonitoringNotificationPreference]) {
        notificationPreferences = preferences
    }
    func loadNotificationBoard() -> CachedNotificationBoard? { notificationBoard }
    func saveNotificationBoard(_ board: CachedNotificationBoard) { notificationBoard = board }
    func loadLastMonitoringRefreshAt() -> Date? { lastRefreshAt }
    func saveLastMonitoringRefreshAt(_ date: Date) { lastRefreshAt = date }
    func loadOverview() -> MobileOverviewPayload? { overview }
    func saveOverview(_ overview: MobileOverviewPayload) { self.overview = overview }
    func loadMonitoringDetails() -> [String: CachedMonitoringDetail] { monitoringDetails }
    func saveMonitoringDetails(_ details: [String: CachedMonitoringDetail]) { monitoringDetails = details }
    func clear() {
        monitors = []
        events = []
        overview = nil
        monitoringDetails = [:]
        notificationPreferences = [:]
        notificationBoard = nil
        lastRefreshAt = nil
    }
}

private final class MockAPIClient: WebGuardAPIClientProtocol {
    var loginResult: Result<MobileLoginData, Error> = .failure(TestError.unexpectedCall)
    var monitoringsResult: Result<[KnownMonitor], Error> = .failure(TestError.unexpectedCall)
    var overviewResult: Result<MobileOverviewPayload, Error> = .success(.fallback(monitors: [], events: []))
    var onCallSummaryResult: Result<OnCallSummary, Error> = .success(OnCallSummary(onCallNow: [], myNextShifts: []))
    var detailResult: Result<MobileMonitoringDetailResponse, Error> = .failure(TestError.unexpectedCall)
    var notificationBoardResult: Result<MobileNotificationBoardResponse, Error> = .failure(TestError.unexpectedCall)
    var markNotificationReadResult: Result<Void, Error> = .success(())
    var registerDeviceResult: Result<MobilePushDevice, Error> = .failure(TestError.unexpectedCall)
    var markAllNotificationReadResult: Result<Int, Error> = .success(0)
    var quietHoursResult: Result<QuietHours?, Error> = .success(nil)
    var updateQuietHoursResult: Result<QuietHours, Error> = .failure(TestError.unexpectedCall)
    var quietHoursGate: AsyncTestGate?
    var onQuietHoursStarted: (() -> Void)?
    var preferenceHandler: ((String) async throws -> MonitoringNotificationPreference)?
    var logoutCount = 0
    let monitoringRequestCounter = TestRequestCounter()
    var monitoringListGate: AsyncTestGate?
    var onMonitoringListStarted: (() -> Void)?
    var onOverviewStarted: (() -> Void)?
    var overviewGate: AsyncTestGate?
    var onCallGate: AsyncTestGate?

    func login(email: String, password: String, deviceContext: DeviceContext) async throws -> MobileLoginData {
        try loginResult.get()
    }

    func logout() async throws {
        logoutCount += 1
    }

    func listMonitorings() async throws -> [KnownMonitor] {
        await monitoringRequestCounter.increment()
        onMonitoringListStarted?()
        if let monitoringListGate {
            await monitoringListGate.wait()
        }
        return try monitoringsResult.get()
    }

    func operationsOverview(servicePage: Int) async throws -> MobileOverviewPayload {
        // Read before suspending so a test can change the result for a later request.
        let result = overviewResult
        let gate = overviewGate
        onOverviewStarted?()
        await gate?.wait()
        return try result.get()
    }

    func onCallSummary(userID: String) async throws -> OnCallSummary {
        await onCallGate?.wait()
        return try onCallSummaryResult.get()
    }

    func registerAPNsDevice(
        token apnsToken: String,
        deviceContext: DeviceContext
    ) async throws -> MobilePushDevice {
        try registerDeviceResult.get()
    }

    func updateMobilePushDevice(deviceID: String, enabled: Bool) async throws -> MobilePushDevice {
        throw TestError.unexpectedCall
    }

    func revokeMobilePushDevice(deviceID: String) async throws {
    }

    func monitoringStatus(monitorID: String) async throws -> MonitoringStatusPayload {
        throw TestError.unexpectedCall
    }

    func monitoringDetail(monitorID: String, days: Int, incidentOffset: Int) async throws -> MobileMonitoringDetailResponse {
        try detailResult.get()
    }

    func openIncidents() async throws -> [MobileOpenIncident] { throw TestError.unexpectedCall }
    func incidentWorkspace(id: String) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func acknowledgeIncident(id: String, idempotencyKey: String) async throws { throw TestError.unexpectedCall }

    func createMonitoring(_ payload: MonitoringMutationPayload) async throws -> MonitoringManagementResponse {
        throw TestError.unexpectedCall
    }

    func updateMonitoring(id: String, payload: MonitoringMutationPayload) async throws -> MonitoringManagementResponse {
        throw TestError.unexpectedCall
    }

    func deleteMonitoring(id: String) async throws {
        throw TestError.unexpectedCall
    }

    func monitoringGroups() async throws -> [MobileMonitoringGroup] { throw TestError.unexpectedCall }
    func saveMonitoringGroup(id: String?, payload: MonitoringGroupMutationPayload) async throws -> MobileMonitoringGroup { throw TestError.unexpectedCall }
    func deleteMonitoringGroup(id: String) async throws { throw TestError.unexpectedCall }
    func teams() async throws -> [TeamSummary] { throw TestError.unexpectedCall }
    func moveMonitoring(id: String, toTeamID: String?) async throws -> MonitoringManagementResponse { throw TestError.unexpectedCall }
    func maintenanceWindows(kind: String, state: String?) async throws -> [MobileMaintenanceWindow] { throw TestError.unexpectedCall }
    func maintenanceCapabilities() async throws -> MobileMaintenanceCapabilities { throw TestError.unexpectedCall }
    func scheduleMaintenance(_ payload: MaintenanceSchedulePayload) async throws -> MobileMaintenanceWindow { throw TestError.unexpectedCall }
    func setRecurringMaintenanceEnabled(id: String, enabled: Bool) async throws -> MobileMaintenanceWindow { throw TestError.unexpectedCall }
    func cancelOneOffMaintenance(monitoringID: String) async throws { throw TestError.unexpectedCall }
    func notificationBoard(cursor: String?, eventType: String?, showRead: Bool) async throws -> MobileNotificationBoardResponse { try notificationBoardResult.get() }
    func markNotificationRead(id: String) async throws { try markNotificationReadResult.get() }
    func markAllNotificationsRead() async throws -> Int { try markAllNotificationReadResult.get() }
    func statusPages() async throws -> [MobileStatusPage] { [] }
    func statusPageIncidents(statusPageID: String) async throws -> [MobileIncidentWorkspace] { [] }
    func statusPageIncident(statusPageID: String, incidentID: String) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func updateStatusPagePublication(id: String, isPublic: Bool) async throws -> MobileStatusPage { throw TestError.unexpectedCall }
    func publishIncidentUpdate(statusPageID: String, incidentID: String, payload: MobileIncidentUpdatePayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func updateIncidentMetadata(statusPageID: String, incidentID: String, payload: MobileIncidentMetadataPayload) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func updateIncidentReview(statusPageID: String, incidentID: String, payload: MobileIncidentReviewPayload) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func createIncidentFollowUp(statusPageID: String, incidentID: String, payload: MobileIncidentFollowUpPayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func updateIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String, payload: MobileIncidentFollowUpPayload) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func deleteIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String) async throws {}
    func createIncidentTimelineEvent(statusPageID: String, incidentID: String, payload: MobileIncidentTimelineEventPayload, idempotencyKey: String) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func updateIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String, payload: MobileIncidentTimelineEventPayload) async throws -> MobileIncidentWorkspace { throw TestError.unexpectedCall }
    func deleteIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String) async throws {}

    func monitoringNotificationPreference(monitorID: String) async throws -> MonitoringNotificationPreference {
        guard let preferenceHandler else { throw TestError.unexpectedCall }
        return try await preferenceHandler(monitorID)
    }

    func updateMonitoringNotificationPreference(
        monitoringID: String,
        notificationOnFailure: Bool,
        notificationChannels: [String],
        sslExpiryWarningDays: Int
    ) async throws -> MonitoringNotificationPreference {
        throw TestError.unexpectedCall
    }

    func quietHours() async throws -> QuietHours? {
        onQuietHoursStarted?()
        await quietHoursGate?.wait()
        return try quietHoursResult.get()
    }
    func updateQuietHours(_ quietHours: QuietHours) async throws -> QuietHours { try updateQuietHoursResult.get() }
}

private actor AsyncTestGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume() }
    }
}

private actor TestRequestCounter {
    private var count = 0

    func increment() {
        count += 1
    }

    func value() -> Int {
        count
    }
}

@MainActor
private final class FakePushService: PushAuthorizing {
    func requestAuthorizationAndRegister() async throws -> String {
        "apns-token"
    }
}

@MainActor
private final class FakeDeviceContextProvider: DeviceContextProviding {
    func currentDeviceContext() -> DeviceContext {
        DeviceContext(name: "Test iPhone", appVersion: "1.0", locale: "en_US", timezone: "UTC")
    }
}

/// Throwaway: renders the real screens with synthetic data and prints them as base64 PNG.
final class SimulatorScreenshotTests: XCTestCase {
    @MainActor
    func testRenderScreens() async throws {
        let now = Date()
        let production = MonitoringTag(id: "t1", name: "Production", color: "#0ea5e9")
        let payments = MonitoringTag(id: "t2", name: "Payments", color: "#22c55e")
        let rows: [(String, String, String, String, [MonitoringTag])] = [
            ("campaign-hub", "Campaign Hub", "https://campaign.example.test/health", "http", [production]),
            ("payment-api", "Payment API", "https://payments.example.test/health", "http", [production, payments]),
            ("identity-gateway", "Identity Gateway", "https://identity.example.test/ready", "keyword", [production]),
            ("billing-worker", "Billing Worker", "billing-worker.example.test", "heartbeat", [payments]),
            ("message-queue", "Message Queue", "queue.example.test", "port", [production]),
            ("edge-dns", "Edge DNS", "dns.example.test", "dns_record", [])
        ]
        let monitors = rows.map {
            KnownMonitor(id: $0.0, name: $0.1, target: $0.2, status: "up", type: $0.3, lastSeenAt: now.addingTimeInterval(-60), lifecycleStatus: "active", tags: $0.4)
        }
        var overview = MobileOverviewPayload.fallback(monitors: monitors, events: [])
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let weekday = DateFormatter()
        weekday.locale = Locale(identifier: language)
        weekday.dateFormat = "EEE"
        let uptimes = [100, 100, 99.6, 100, 100, 99.9, 100]
        overview.trend = uptimes.enumerated().map { index, value in
            let date = now.addingTimeInterval(Double(index - 6) * 86_400)
            return OverviewTrendPoint(date: "day-\(index)", label: weekday.string(from: date), uptimePercentage: value, hasData: true)
        }
        overview.recentIncidents = [
            OverviewIncident(id: "i1", monitoringID: "payment-api", monitoringName: "Payment API", monitoringTarget: "https://payments.example.test/health", downAt: now.addingTimeInterval(-346_000), upAt: now.addingTimeInterval(-345_000), resolved: true)
        ]
        func entry(_ id: String, _ type: String, _ severity: String, _ message: String, _ monitor: KnownMonitor, _ hours: Double, _ read: Bool) -> MobileNotificationBoardEntry {
            MobileNotificationBoardEntry(id: id, eventType: type, severity: severity, message: message, occurredAt: now.addingTimeInterval(-hours * 3600), read: read, deliveryStatus: "sent", monitoring: MobileNotificationBoardMonitoring(id: monitor.id, name: monitor.name, target: monitor.target), cursor: id)
        }
        let entries = [
            entry("n1", "recovery", "info", "UP", monitors[1], 1, false),
            entry("n2", "incident", "critical", "DOWN", monitors[1], 1.3, false),
            entry("n3", "incident", "warning", "FLAPPING", monitors[4], 5, false),
            entry("n4", "recovery", "info", "UP", monitors[3], 26, true),
            entry("n5", "incident", "critical", "DOWN", monitors[3], 26.4, true)
        ]
        let meta = MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 3)
        let client = MockAPIClient()
        client.monitoringsResult = .success(monitors)
        client.overviewResult = .success(overview)
        client.notificationBoardResult = .success(MobileNotificationBoardResponse(data: entries, meta: meta))
        let session = StoredSession(serverURL: URL(string: "https://example.test")!, accessToken: "sample", user: AuthenticatedUser(id: "u1", name: "Demo Operator", email: "demo.operator@example.test"), deviceID: nil, pushSetupCompleted: true, pushNotificationsEnabled: true, lastAPICallAt: now, lastTokenRefreshAt: nil)
        let state = AppState(
            keychain: InMemorySessionStore(session: session),
            cache: InMemoryCacheStore(monitors: monitors, overview: overview, lastRefreshAt: now),
            apnsService: APNsService.shared,
            clientFactory: { _ in client }
        )
        await state.refreshNotificationBoard()

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView().environmentObject(state).tint(Brand.accent))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(3))
        try shoot(window, "\(language)-overview")

        let tabs = try XCTUnwrap(find(UITabBarController.self, in: window.rootViewController))
        for (index, name) in [(1, "monitorings"), (2, "notifications")] {
            tabs.selectedIndex = index
            if let selected = tabs.selectedViewController { tabs.delegate?.tabBarController?(tabs, didSelect: selected) }
            try await Task.sleep(for: .seconds(3))
            try shoot(window, "\(language)-\(name)")
            if index == 1, let scroll = scrollView(in: tabs.selectedViewController?.view) {
                scroll.setContentOffset(CGPoint(x: 0, y: 260), animated: false)
                try await Task.sleep(for: .seconds(1))
                try shoot(window, "\(language)-\(name)-scrolled")
            }
        }
    }

    @MainActor
    private func shoot(_ window: UIWindow, _ name: String) throws {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let text = Array(try XCTUnwrap(image.pngData()).base64EncodedString().utf8)
        let size = 3000
        let total = (text.count + size - 1) / size
        for part in 0..<total {
            let slice = text[(part * size)..<min(text.count, (part + 1) * size)]
            print("SHOT|\(name)|\(part)|\(total)|\(String(decoding: slice, as: UTF8.self))|END")
        }
    }

    @MainActor
    private func find<T: UIViewController>(_ type: T.Type, in controller: UIViewController?) -> T? {
        guard let controller else { return nil }
        if let match = controller as? T { return match }
        for child in controller.children { if let match = find(type, in: child) { return match } }
        return nil
    }

    @MainActor
    private func scrollView(in view: UIView?) -> UIScrollView? {
        guard let view else { return nil }
        if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
        for sub in view.subviews { if let match = scrollView(in: sub) { return match } }
        return nil
    }
}
