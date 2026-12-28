import Foundation
import UIKit
import UserNotifications

extension Notification.Name {
    static let didReceiveAPNsToken = Notification.Name("WebGuard.didReceiveAPNsToken")
    static let didReceivePushEvent = Notification.Name("WebGuard.didReceivePushEvent")
    static let didOpenPushEvent = Notification.Name("WebGuard.didOpenPushEvent")
}

enum IncidentPushResolver {
    static func incidentID(for event: PushEvent, openIncidents: [MobileOpenIncident]) -> String? {
        guard event.eventType == "incident" else { return nil }
        if let incidentID = event.incidentID { return incidentID }

        let matches = openIncidents.filter {
            $0.monitoringID == event.monitoringID && $0.downAt == event.occurredAt
        }
        return matches.count == 1 ? matches.first?.id : nil
    }
}

enum APNsServiceError: LocalizedError {
    case permissionDenied
    case missingToken

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return String(localized: "Push-Berechtigung wurde nicht erteilt.")
        case .missingToken:
            return String(localized: "APNs hat noch keinen Device Token geliefert.")
        }
    }
}

@MainActor
final class APNsService: ObservableObject {
    static let shared = APNsService()

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var deviceToken: String?

    private init() {
        NotificationCenter.default.addObserver(
            forName: .didReceiveAPNsToken,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                self?.deviceToken = notification.object as? String
            }
        }
    }

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func requestAuthorizationAndRegister() async throws -> String {
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])

        guard granted else {
            authorizationStatus = .denied
            throw APNsServiceError.permissionDenied
        }

        authorizationStatus = .authorized
        UIApplication.shared.registerForRemoteNotifications()

        if let deviceToken {
            return deviceToken
        }

        for _ in 0..<30 {
            try await Task.sleep(nanoseconds: 100_000_000)

            if let deviceToken {
                return deviceToken
            }
        }

        throw APNsServiceError.missingToken
    }
}

@MainActor
struct SystemDeviceContextProvider: DeviceContextProviding {
    func currentDeviceContext() -> DeviceContext {
        DeviceContext(
            name: UIDevice.current.name,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            locale: Locale.current.identifier,
            timezone: TimeZone.current.identifier
        )
    }
}

extension APNsService: PushAuthorizing {}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let acknowledge = UNNotificationAction(
            identifier: "ACKNOWLEDGE_INCIDENT",
            title: String(localized: "Bestätigen"),
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(
                identifier: "INCIDENT_ALERT",
                actions: [acknowledge],
                intentIdentifiers: [],
                options: []
            )
        ])
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        NotificationCenter.default.post(name: .didReceiveAPNsToken, object: token)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        _ = error
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        postPushEventIfPresent(notification.request.content.userInfo, opened: false)
        return [.banner, .list, .sound, .badge]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        if response.actionIdentifier == "ACKNOWLEDGE_INCIDENT" {
            await acknowledgeIncident(response.notification.request.content.userInfo)
            return
        }

        postPushEventIfPresent(response.notification.request.content.userInfo, opened: true)
    }

    private func acknowledgeIncident(_ userInfo: [AnyHashable: Any]) async {
        guard let event = PushEvent(userInfo: userInfo),
              event.eventType == "incident",
              let session = try? KeychainStore.shared.loadSession() else { return }

        let client = WebGuardAPIClient(serverURL: session.serverURL, token: session.accessToken)
        do {
            let incidentID: String?
            if let payloadIncidentID = event.incidentID {
                incidentID = payloadIncidentID
            } else {
                incidentID = IncidentPushResolver.incidentID(for: event, openIncidents: try await client.openIncidents())
            }
            guard let incidentID else { return }
            try await client.acknowledgeIncident(id: incidentID, idempotencyKey: event.notificationID)
        } catch {
            return
        }
    }

    private func postPushEventIfPresent(_ userInfo: [AnyHashable: Any], opened: Bool) {
        guard let event = PushEvent(userInfo: userInfo) else {
            return
        }

        NotificationCenter.default.post(name: .didReceivePushEvent, object: event)

        if opened {
            NotificationCenter.default.post(name: .didOpenPushEvent, object: event)
        }
    }
}

extension PushEvent {
    init?(userInfo: [AnyHashable: Any]) {
        guard let monitoringID = userInfo["monitoring_id"] as? String,
              !monitoringID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let monitoringName = userInfo["monitoring_name"] as? String else {
            return nil
        }

        let occurredAtString = userInfo["occurred_at"] as? String
        let occurredAt = occurredAtString.flatMap(WebGuardJSONCoding.date(from:)) ?? Date()
        let notificationID = userInfo["notification_id"] as? String ?? UUID().uuidString
        let aps = userInfo["aps"] as? [String: Any]
        let alert = aps?["alert"] as? [String: Any]
        let isFlapping = (userInfo["is_flapping"] as? Bool)
            ?? ((alert?["title"] as? String) == "Monitoring flapping" ? true : nil)

        self.init(
            id: notificationID,
            eventType: userInfo["event_type"] as? String ?? "incident",
            severity: userInfo["severity"] as? String ?? "critical",
            monitoringID: monitoringID,
            monitoringName: monitoringName,
            monitoringTarget: userInfo["monitoring_target"] as? String ?? "",
            occurredAt: occurredAt,
            notificationID: notificationID,
            incidentID: userInfo["incident_id"] as? String,
            receivedAt: Date(),
            isFlapping: isFlapping
        )
    }
}
