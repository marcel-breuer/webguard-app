import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    enum QuietHoursLoadState: Equatable { case loading, unsupported, failed, loaded }
    @Published var session: StoredSession?
    @Published var monitors: [KnownMonitor] = []
    @Published var overview = MobileOverviewPayload.fallback(monitors: [], events: [])
    @Published var events: [PushEvent] = []
    @Published private(set) var notificationBoard: [MobileNotificationBoardEntry] = []
    @Published private(set) var notificationBoardMeta = MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 0)
    @Published private(set) var notificationBoardFetchedAt: Date?
    @Published private(set) var isNotificationBoardRefreshing = false
    @Published var notificationPreferences: [String: MonitoringNotificationPreference] = [:]
    @Published private(set) var quietHours: QuietHours?
    @Published private(set) var quietHoursLoadState: QuietHoursLoadState = .loading
    @Published private(set) var isSavingQuietHours = false
    @Published private(set) var monitoringDetails: [String: CachedMonitoringDetail] = [:]
    @Published private(set) var incidentWorkspaces: [String: MobileIncidentWorkspace] = [:]
    @Published private(set) var monitoringGroups: [MobileMonitoringGroup] = []
    @Published private(set) var teams: [TeamSummary] = []
    @Published private(set) var oneOffMaintenance: [MobileMaintenanceWindow] = []
    @Published private(set) var recurringMaintenance: [MobileMaintenanceWindow] = []
    @Published private(set) var maintenanceCapabilities: MobileMaintenanceCapabilities?
    @Published private(set) var statusPages: [MobileStatusPage] = []
    @Published private(set) var statusPageIncidents: [String: [MobileIncidentWorkspace]] = [:]
    @Published var pendingMonitoringID: String?
    @Published var isOffline = false
    @Published var lastMonitoringRefreshAt: Date?
    @Published private(set) var authenticationState: AuthenticationState = .signedOut
    @Published private(set) var monitoringLoadState: MonitoringLoadState = .idle
    @Published private(set) var operationState: AppOperationState = .idle
    @Published private(set) var alert: AppAlert?

    private let keychain: SessionStore
    private let cache: CacheStore
    private let apnsService: any PushAuthorizing
    private let deviceContextProvider: any DeviceContextProviding
    private let apiClientFactory: WebGuardAPIClientFactory
    private let serverURLProvider: () throws -> URL
    private var notificationObservers: [NSObjectProtocol] = []
    private var isMonitoringRefreshInFlight = false
    // Overview refreshes may overlap: only one newer than what is shown may publish.
    private var overviewRefreshCount = 0
    private var shownOverviewRefresh = 0
    /// Fills in on-call data after `refreshOverview` has already returned.
    private(set) var onCallFill: Task<Void, Never>?

    convenience init() {
        self.init(
            keychain: KeychainStore.shared,
            cache: LocalCache.shared,
            apnsService: APNsService.shared,
            deviceContextProvider: SystemDeviceContextProvider(),
            apiClientFactory: .live,
            serverURLProvider: { try WebGuardConfiguration.serverURL() }
        )
    }

    init(
        keychain: SessionStore,
        cache: CacheStore,
        apnsService: any PushAuthorizing,
        deviceContextProvider: any DeviceContextProviding,
        apiClientFactory: WebGuardAPIClientFactory,
        serverURLProvider: @escaping () throws -> URL
    ) {
        let initializationInterval = WebGuardPerformance.begin("AppStateInitialization")
        defer { WebGuardPerformance.end("AppStateInitialization", initializationInterval) }

        self.keychain = keychain
        self.cache = cache
        self.apnsService = apnsService
        self.deviceContextProvider = deviceContextProvider
        self.apiClientFactory = apiClientFactory
        self.serverURLProvider = serverURLProvider
        session = try? keychain.loadSession()
        cache.activate(for: session?.user.id)
        monitors = cache.loadMonitors()
        events = cache.loadEvents()
        overview = cache.loadOverview() ?? .fallback(monitors: monitors, events: events)
        notificationPreferences = cache.loadNotificationPreferences()
        if let cachedBoard = cache.loadNotificationBoard() {
            notificationBoard = cachedBoard.entries
            notificationBoardMeta = cachedBoard.meta
            notificationBoardFetchedAt = cachedBoard.fetchedAt
        }
        monitoringDetails = cache.loadMonitoringDetails()
        lastMonitoringRefreshAt = cache.loadLastMonitoringRefreshAt()
        authenticationState = session == nil ? .signedOut : .authenticated
        monitoringLoadState = monitors.isEmpty ? .empty : (isMonitoringDataStale ? .stale : .loaded)
        if session == nil {
            WidgetSnapshotStore.clear()
        } else {
            saveWidgetSnapshot()
        }

        registerNotificationObservers()
    }

    convenience init(
        keychain: SessionStore,
        cache: CacheStore,
        apnsService: APNsService,
        clientFactory: @escaping (StoredSession) -> WebGuardAPIClientProtocol = { session in
            WebGuardAPIClient(serverURL: session.serverURL, token: session.accessToken)
        }
    ) {
        self.init(
            keychain: keychain,
            cache: cache,
            apnsService: apnsService,
            deviceContextProvider: SystemDeviceContextProvider(),
            apiClientFactory: WebGuardAPIClientFactory(
                unauthenticatedClient: { WebGuardAPIClient(serverURL: $0) },
                authenticatedClient: clientFactory
            ),
            serverURLProvider: { try WebGuardConfiguration.serverURL() }
        )
    }

    private func registerNotificationObservers() {
        let receiveObserver = NotificationCenter.default.addObserver(
            forName: .didReceivePushEvent,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.object as? PushEvent else {
                return
            }

            Task { @MainActor in
                self?.handlePushEvent(event)
            }
        }

        notificationObservers.append(receiveObserver)

        let openObserver = NotificationCenter.default.addObserver(
            forName: .didOpenPushEvent,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.object as? PushEvent else {
                return
            }

            Task { @MainActor in
                self?.pendingMonitoringID = event.monitoringID
            }
        }

        notificationObservers.append(openObserver)
    }

    deinit {
        notificationObservers.forEach(NotificationCenter.default.removeObserver)
    }

    var isBusy: Bool {
        operationState != .idle
    }

    var errorMessage: String? {
        alert?.message
    }

    var apiClient: (any WebGuardAPIClientProtocol)? {
        session.map(apiClientFactory.authenticatedClient)
    }

    func signIn(email: String, password: String) async {
        guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else {
            alert = AppAlert(message: String(localized: "E-Mail und Passwort sind erforderlich."))
            return
        }

        let serverURL: URL
        do {
            serverURL = try serverURLProvider()
        } catch {
            show(error)
            return
        }

        authenticationState = .signingIn
        monitoringLoadState = .loading
        operationState = .signingIn
        defer { operationState = .idle }

        do {
            let loginClient = apiClientFactory.unauthenticatedClient(serverURL)
            let loginData = try await loginClient.login(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password,
                deviceContext: deviceContextProvider.currentDeviceContext()
            )
            let authenticatedClient = apiClientFactory.authenticatedClient(
                StoredSession(
                    serverURL: serverURL,
                    accessToken: loginData.token,
                    user: loginData.user,
                    deviceID: nil,
                    pushSetupCompleted: false,
                    pushNotificationsEnabled: false,
                    lastAPICallAt: nil,
                    lastTokenRefreshAt: nil
                )
            )
            async let monitoringsRequest = authenticatedClient.listMonitorings()
            async let overviewRequest = try? await authenticatedClient.operationsOverview(servicePage: 1)
            let monitorings = try await monitoringsRequest
            let remoteOverview = await overviewRequest

            let next = StoredSession(
                serverURL: serverURL,
                accessToken: loginData.token,
                user: loginData.user,
                deviceID: nil,
                pushSetupCompleted: false,
                pushNotificationsEnabled: false,
                lastAPICallAt: Date(),
                lastTokenRefreshAt: nil
            )

            try keychain.saveSession(next)
            cache.activate(for: next.user.id)
            session = next
            events = cache.loadEvents()
            notificationPreferences = cache.loadNotificationPreferences()
            if let cachedBoard = cache.loadNotificationBoard() {
                notificationBoard = cachedBoard.entries
                notificationBoardMeta = cachedBoard.meta
                notificationBoardFetchedAt = cachedBoard.fetchedAt
            }
            monitoringDetails = cache.loadMonitoringDetails()
            cache.saveMonitors(monitorings)
            let refreshedAt = Date()
            cache.saveLastMonitoringRefreshAt(refreshedAt)
            lastMonitoringRefreshAt = refreshedAt
            isOffline = false
            monitors = monitorings
            overview = remoteOverview ?? .fallback(monitors: monitorings, events: events)
            if let remoteOverview {
                cache.saveOverview(remoteOverview)
            }
            saveWidgetSnapshot()
            authenticationState = .authenticated
            monitoringLoadState = monitorings.isEmpty ? .empty : .loaded
            await refreshNotificationBoard()
        } catch {
            authenticationState = .signedOut
            monitoringLoadState = .failed
            show(error)
        }
    }

    func completePushSetupLater() {
        guard var next = session else {
            return
        }

        next.pushSetupCompleted = true
        persist(next)
    }

    func registerForPush() async {
        guard var next = session,
              let client = apiClient else {
            return
        }

        operationState = .registeringPush
        defer { operationState = .idle }

        do {
            let token = try await apnsService.requestAuthorizationAndRegister()
            let device = try await client.registerAPNsDevice(
                token: token,
                deviceContext: deviceContextProvider.currentDeviceContext()
            )

            next.deviceID = device.id
            next.pushSetupCompleted = true
            next.pushNotificationsEnabled = device.enabled
            next.lastAPICallAt = Date()
            next.lastTokenRefreshAt = Date()
            persist(next)
        } catch WebGuardAPIError.forbidden {
            present(message: String(localized: "Push-Benachrichtigungen sind für dieses Konto nicht verfügbar. Du kannst WebGuard ohne Push nutzen."))
        } catch {
            show(error)
        }
    }

    func setPushNotificationsEnabled(_ enabled: Bool) async {
        guard var next = session else {
            return
        }

        if next.deviceID == nil && enabled {
            await registerForPush()
            return
        }

        guard let deviceID = next.deviceID,
              let client = apiClient else {
            next.pushNotificationsEnabled = false
            persist(next)
            return
        }

        operationState = .updatingPushPreference
        defer { operationState = .idle }

        do {
            let device = try await client.updateMobilePushDevice(deviceID: deviceID, enabled: enabled)
            next.pushNotificationsEnabled = device.enabled
            next.lastAPICallAt = Date()
            persist(next)
        } catch {
            show(error)
        }
    }

    func refreshMonitorings() async {
        guard let client = apiClient, !isMonitoringRefreshInFlight else {
            return
        }

        isMonitoringRefreshInFlight = true
        defer { isMonitoringRefreshInFlight = false }
        let refreshInterval = WebGuardPerformance.begin("MonitoringRefresh")
        defer { WebGuardPerformance.end("MonitoringRefresh", refreshInterval) }

        monitoringLoadState = monitors.isEmpty ? .loading : .refreshing
        do {
            let monitorings = try await client.listMonitorings()
            cache.saveMonitors(monitorings)
            monitors = monitorings
            let refreshedAt = Date()
            cache.saveLastMonitoringRefreshAt(refreshedAt)
            lastMonitoringRefreshAt = refreshedAt
            isOffline = false
            overview = .fallback(monitors: monitorings, events: events)
            saveWidgetSnapshot()
            updateLastAPICallAt()
            monitoringLoadState = monitorings.isEmpty ? .empty : .loaded
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            isOffline = true
            monitoringLoadState = monitors.isEmpty ? .failed : .stale
            show(error)
        }
    }

    var isMonitoringDataStale: Bool {
        guard let lastMonitoringRefreshAt else {
            return !monitors.isEmpty
        }

        return Date().timeIntervalSince(lastMonitoringRefreshAt) > WebGuardBudgets.monitoringFreshnessWindow
    }

    var isNotificationBoardStale: Bool {
        guard let notificationBoardFetchedAt else {
            return !notificationBoard.isEmpty
        }
        return Date().timeIntervalSince(notificationBoardFetchedAt) > WebGuardBudgets.notificationBoardFreshnessWindow
    }

    func refreshMonitoring(_ monitoringID: String) async -> KnownMonitor? {
        guard let client = apiClient else {
            return nil
        }

        do {
            let payload = try await client.monitoringStatus(monitorID: monitoringID)
            guard let index = monitors.firstIndex(where: { $0.id == monitoringID }) else {
                return nil
            }

            var monitor = monitors[index]
            monitor.status = payload.status ?? payload.statusLabel ?? monitor.status
            if let checkedAt = payload.checkedAt,
               let date = WebGuardJSONCoding.date(from: checkedAt) {
                monitor.lastSeenAt = date
            } else {
                monitor.lastSeenAt = Date()
            }

            monitors[index] = monitor
            cache.upsertMonitor(monitor)
            saveWidgetSnapshot()
            updateLastAPICallAt()
            return monitor
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            show(error)
        }

        return nil
    }

    func monitoringDetail(for monitoringID: String) -> CachedMonitoringDetail? {
        monitoringDetails[monitoringID]
    }

    func incidentWorkspace(for incidentID: String) -> MobileIncidentWorkspace? {
        incidentWorkspaces[incidentID]
    }

    func refreshIncidentWorkspace(_ incidentID: String) async {
        guard let client = apiClient else { return }
        do {
            incidentWorkspaces[incidentID] = try await client.incidentWorkspace(id: incidentID)
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            show(error)
        }
    }

    func acknowledgeIncident(_ incidentID: String) async {
        guard let client = apiClient else { return }
        do {
            try await client.acknowledgeIncident(id: incidentID, idempotencyKey: UUID().uuidString)
            await refreshIncidentWorkspace(incidentID)
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            show(error)
        }
    }

    func refreshMonitoringDetail(_ monitoringID: String, incidentOffset: Int = 0) async -> MobileMonitoringDetailResponse? {
        guard let client = apiClient else {
            return monitoringDetails[monitoringID]?.payload
        }

        do {
            let detail = try await client.monitoringDetail(
                monitorID: monitoringID,
                days: 30,
                incidentOffset: incidentOffset
            )
            let cached = CachedMonitoringDetail(payload: detail, fetchedAt: Date())
            monitoringDetails[monitoringID] = cached
            cache.saveMonitoringDetails(monitoringDetails)
            isOffline = false
            updateLastAPICallAt()
            return detail
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            isOffline = true
            show(error)
        }

        return monitoringDetails[monitoringID]?.payload
    }

    func saveMonitoring(id: String?, payload: MonitoringMutationPayload) async -> KnownMonitor? {
        guard let client = apiClient else { return nil }
        operationState = .savingMonitoring
        defer { operationState = .idle }
        do {
            let response: MonitoringManagementResponse
            if let id {
                response = try await client.updateMonitoring(id: id, payload: payload)
            } else {
                response = try await client.createMonitoring(payload)
            }
            var fallback = id.flatMap { existingID in monitors.first { $0.id == existingID } }
                ?? KnownMonitor(
                    id: response.data.id,
                    name: payload.name,
                    target: payload.target,
                    status: payload.status,
                    type: payload.type,
                    keyword: payload.keyword,
                    checkIntervalMinutes: payload.checkIntervalMinutes,
                    lastSeenAt: Date(),
                    lifecycleStatus: payload.status
                )
            fallback.keyword = payload.type == "keyword" ? payload.keyword : nil
            fallback.checkIntervalMinutes = WebsiteCheckIntervals.applies(to: payload.type) ? payload.checkIntervalMinutes : nil
            let updated = response.data.knownMonitor(fallback: fallback)
            monitors.removeAll { $0.id == updated.id }
            monitors.insert(updated, at: 0)
            cache.saveMonitors(monitors)
            updateLastAPICallAt()
            return updated
        } catch WebGuardAPIError.unauthorized {
            await signOut(); show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
        return nil
    }

    func deleteMonitoring(_ id: String) async -> Bool {
        guard let client = apiClient else { return false }
        operationState = .deletingMonitoring
        defer { operationState = .idle }
        do {
            try await client.deleteMonitoring(id: id)
            monitors.removeAll { $0.id == id }
            monitoringDetails[id] = nil
            cache.saveMonitors(monitors)
            cache.saveMonitoringDetails(monitoringDetails)
            updateLastAPICallAt()
            return true
        } catch WebGuardAPIError.unauthorized {
            await signOut(); show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
        return false
    }

    func refreshCollaboration() async {
        guard let client = apiClient else { return }
        do {
            async let groups = client.monitoringGroups()
            async let teamList = client.teams()
            monitoringGroups = try await groups
            teams = try await teamList
        } catch WebGuardAPIError.unauthorized { await signOut(); show(WebGuardAPIError.unauthorized) }
        catch { show(error) }
    }

    func saveMonitoringGroup(id: String?, payload: MonitoringGroupMutationPayload) async -> Bool {
        guard let client = apiClient else { return false }
        do {
            let group = try await client.saveMonitoringGroup(id: id, payload: payload)
            monitoringGroups.removeAll { $0.id == group.id }; monitoringGroups.append(group)
            monitoringGroups.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return true
        } catch { show(error); return false }
    }

    func deleteMonitoringGroup(_ id: String) async -> Bool {
        guard let client = apiClient else { return false }
        do { try await client.deleteMonitoringGroup(id: id); monitoringGroups.removeAll { $0.id == id }; return true }
        catch { show(error); return false }
    }

    func setMonitoringOwnership(_ monitoring: KnownMonitor, teamID: String?) async -> KnownMonitor? {
        guard let client = apiClient else { return nil }
        do {
            let response = try await client.moveMonitoring(id: monitoring.id, toTeamID: teamID)
            let updated = response.data.knownMonitor(fallback: monitoring)
            if let index = monitors.firstIndex(where: { $0.id == updated.id }) { monitors[index] = updated }
            cache.saveMonitors(monitors)
            return updated
        } catch { show(error); return nil }
    }

    func refreshMaintenance() async {
        guard let client = apiClient else { return }
        do {
            async let oneOff = client.maintenanceWindows(kind: "one-off", state: nil)
            async let recurring = client.maintenanceWindows(kind: "recurring", state: nil)
            async let capabilities = client.maintenanceCapabilities()
            oneOffMaintenance = try await oneOff; recurringMaintenance = try await recurring; maintenanceCapabilities = try await capabilities
        } catch { show(error) }
    }

    func scheduleMaintenance(_ payload: MaintenanceSchedulePayload) async -> Bool {
        guard let client = apiClient else { return false }
        do { _ = try await client.scheduleMaintenance(payload); await refreshMaintenance(); return true } catch { show(error); return false }
    }

    func setRecurringMaintenanceEnabled(_ window: MobileMaintenanceWindow, enabled: Bool) async {
        guard let client = apiClient else { return }
        do { let updated = try await client.setRecurringMaintenanceEnabled(id: window.id, enabled: enabled); if let i = recurringMaintenance.firstIndex(where: { $0.id == updated.id }) { recurringMaintenance[i] = updated } } catch { show(error) }
    }

    func cancelOneOffMaintenance(_ window: MobileMaintenanceWindow) async {
        guard let client = apiClient else { return }
        do { try await client.cancelOneOffMaintenance(monitoringID: window.target.id); oneOffMaintenance.removeAll { $0.id == window.id } } catch { show(error) }
    }

    func refreshOverview() async {
        guard let client = apiClient else {
            return
        }

        overviewRefreshCount += 1
        let refresh = overviewRefreshCount
        let userID = session?.user.id ?? ""
        monitoringLoadState = monitors.isEmpty ? .loading : .refreshing
        // On-call takes one request per team and schedule, so the overview must not wait for it.
        let onCallRequest = Task { try? await client.onCallSummary(userID: userID) }
        do {
            var nextOverview = try await client.operationsOverview(servicePage: 1)
            guard refresh > shownOverviewRefresh, session?.user.id == userID else {
                onCallRequest.cancel()
                return
            }
            shownOverviewRefresh = refresh
            onCallFill?.cancel()
            nextOverview.onCall = overview.onCall
            overview = nextOverview
            cache.saveOverview(nextOverview)
            let known = Dictionary(monitors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var nextMonitors = nextOverview.services.map { service in
                // Keep what only the monitor list knows: type, groups, ownership, maintenance window.
                var monitor = known[service.id]
                    ?? KnownMonitor(id: service.id, name: service.name, target: service.target, lastSeenAt: Date())
                monitor.name = service.name
                monitor.target = service.target
                monitor.status = service.status
                monitor.type = service.type ?? monitor.type
                monitor.lastSeenAt = service.lastCheckedAt ?? Date()
                monitor.maintenanceActive = service.status == "maintenance"
                return monitor
            }
            if nextOverview.summary.total > nextMonitors.count {
                // The overview carries only its first page, which must not replace the whole list.
                let userID = session?.user.id
                let allMonitors = try? await client.listMonitorings()
                guard session?.user.id == userID else {
                    return
                }
                nextMonitors = allMonitors ?? monitors
            }
            if !nextMonitors.isEmpty {
                cache.saveMonitors(nextMonitors)
                monitors = nextMonitors
            }
            let refreshedAt = Date()
            cache.saveLastMonitoringRefreshAt(refreshedAt)
            lastMonitoringRefreshAt = refreshedAt
            isOffline = false
            updateLastAPICallAt()
            monitoringLoadState = monitors.isEmpty ? .empty : .loaded
            onCallFill = Task {
                let onCall = await withTaskCancellationHandler {
                    await onCallRequest.value
                } onCancel: {
                    onCallRequest.cancel()
                }
                guard !Task.isCancelled, shownOverviewRefresh == refresh, session?.user.id == userID else {
                    return
                }

                overview.onCall = onCall
                // `overview` may be a local fallback by now, so only patch the cached server overview.
                if var cached = cache.loadOverview() {
                    cached.onCall = onCall
                    cache.saveOverview(cached)
                }
            }
        } catch {
            onCallRequest.cancel()
            // A late failure must not overwrite newer data or sign out another session.
            guard refresh > shownOverviewRefresh, session?.user.id == userID else {
                return
            }

            if case WebGuardAPIError.unauthorized = error {
                await signOut()
                show(error)
                return
            }

            isOffline = true
            if overview.services.isEmpty {
                overview = .fallback(monitors: monitors, events: events)
            }
            monitoringLoadState = monitors.isEmpty ? .failed : .stale
            show(error)
        }
    }

    func refreshStatusPages() async {
        guard let client = apiClient else { return }
        do { statusPages = try await client.statusPages(); isOffline = false; updateLastAPICallAt() }
        catch WebGuardAPIError.unauthorized { await signOut(); show(WebGuardAPIError.unauthorized) }
        catch { isOffline = true; show(error) }
    }

    func refreshStatusPageIncidents(_ statusPageID: String) async {
        guard let client = apiClient else { return }
        do { statusPageIncidents[statusPageID] = try await client.statusPageIncidents(statusPageID: statusPageID); updateLastAPICallAt() }
        catch WebGuardAPIError.unauthorized { await signOut(); show(WebGuardAPIError.unauthorized) }
        catch { show(error) }
    }

    func refreshStatusPageIncident(_ statusPageID: String, incidentID: String) async {
        guard let client = apiClient else { return }
        do {
            replaceStatusPageIncident(try await client.statusPageIncident(statusPageID: statusPageID, incidentID: incidentID), statusPageID: statusPageID)
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            isOffline = true
            show(error)
        }
    }

    func updateStatusPageIncidentMetadata(statusPageID: String, incidentID: String, payload: MobileIncidentMetadataPayload) async {
        guard let client = apiClient else { return }
        do {
            replaceStatusPageIncident(try await client.updateIncidentMetadata(statusPageID: statusPageID, incidentID: incidentID, payload: payload), statusPageID: statusPageID)
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func updateStatusPageIncidentReview(statusPageID: String, incidentID: String, payload: MobileIncidentReviewPayload) async {
        guard let client = apiClient else { return }
        do {
            replaceStatusPageIncident(try await client.updateIncidentReview(statusPageID: statusPageID, incidentID: incidentID, payload: payload), statusPageID: statusPageID)
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func createStatusPageIncidentFollowUp(statusPageID: String, incidentID: String, payload: MobileIncidentFollowUpPayload) async {
        guard let client = apiClient else { return }
        do {
            replaceStatusPageIncident(
                try await client.createIncidentFollowUp(statusPageID: statusPageID, incidentID: incidentID, payload: payload, idempotencyKey: UUID().uuidString),
                statusPageID: statusPageID
            )
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func updateStatusPageIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String, payload: MobileIncidentFollowUpPayload) async {
        guard let client = apiClient else { return }
        do {
            replaceStatusPageIncident(
                try await client.updateIncidentFollowUp(statusPageID: statusPageID, incidentID: incidentID, followUpID: followUpID, payload: payload),
                statusPageID: statusPageID
            )
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func deleteStatusPageIncidentFollowUp(statusPageID: String, incidentID: String, followUpID: String) async {
        guard let client = apiClient else { return }
        do {
            try await client.deleteIncidentFollowUp(statusPageID: statusPageID, incidentID: incidentID, followUpID: followUpID)
            await refreshStatusPageIncident(statusPageID, incidentID: incidentID)
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func createStatusPageIncidentTimelineEvent(statusPageID: String, incidentID: String, payload: MobileIncidentTimelineEventPayload) async {
        guard let client = apiClient else { return }
        do {
            replaceStatusPageIncident(
                try await client.createIncidentTimelineEvent(statusPageID: statusPageID, incidentID: incidentID, payload: payload, idempotencyKey: UUID().uuidString),
                statusPageID: statusPageID
            )
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func updateStatusPageIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String, payload: MobileIncidentTimelineEventPayload) async {
        guard let client = apiClient else { return }
        do {
            replaceStatusPageIncident(
                try await client.updateIncidentTimelineEvent(statusPageID: statusPageID, incidentID: incidentID, eventID: eventID, payload: payload),
                statusPageID: statusPageID
            )
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func deleteStatusPageIncidentTimelineEvent(statusPageID: String, incidentID: String, eventID: String) async {
        guard let client = apiClient else { return }
        do {
            try await client.deleteIncidentTimelineEvent(statusPageID: statusPageID, incidentID: incidentID, eventID: eventID)
            await refreshStatusPageIncident(statusPageID, incidentID: incidentID)
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch { show(error) }
    }

    func setStatusPagePublication(_ statusPage: MobileStatusPage, isPublic: Bool) async {
        guard let client = apiClient, statusPage.publication.canChange else { return }
        do { let updated = try await client.updateStatusPagePublication(id: statusPage.id, isPublic: isPublic); statusPages = statusPages.map { $0.id == updated.id ? updated : $0 }; updateLastAPICallAt() }
        catch { show(error) }
    }

    func publishIncidentUpdate(statusPageID: String, incidentID: String, status: String, message: String, idempotencyKey: String) async {
        guard let client = apiClient else { return }
        do {
            let updated = try await client.publishIncidentUpdate(statusPageID: statusPageID, incidentID: incidentID, payload: MobileIncidentUpdatePayload(status: status, message: message), idempotencyKey: idempotencyKey)
            statusPageIncidents[statusPageID] = (statusPageIncidents[statusPageID] ?? []).map { $0.id == updated.id ? updated : $0 }
            updateLastAPICallAt()
        } catch { show(error) }
    }

    private func replaceStatusPageIncident(_ incident: MobileIncidentWorkspace, statusPageID: String) {
        statusPageIncidents[statusPageID] = (statusPageIncidents[statusPageID] ?? []).map { $0.id == incident.id ? incident : $0 }
    }

    func refreshNotificationBoard() async {
        guard let client = apiClient, !isNotificationBoardRefreshing else {
            return
        }

        isNotificationBoardRefreshing = true
        defer { isNotificationBoardRefreshing = false }

        do {
            let response = try await client.notificationBoard(cursor: nil, eventType: nil, showRead: true)
            applyNotificationBoard(response, replacing: true)
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            isOffline = true
            show(error)
        }
    }

    func loadMoreNotificationBoard() async {
        guard let client = apiClient,
              let cursor = notificationBoardMeta.nextCursor,
              notificationBoardMeta.hasMore,
              !isNotificationBoardRefreshing else {
            return
        }

        isNotificationBoardRefreshing = true
        defer { isNotificationBoardRefreshing = false }

        do {
            let response = try await client.notificationBoard(cursor: cursor, eventType: nil, showRead: true)
            applyNotificationBoard(response, replacing: false)
            isOffline = false
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            isOffline = true
            show(error)
        }
    }

    func markNotificationRead(_ entry: MobileNotificationBoardEntry) async {
        guard let client = apiClient, !entry.id.hasPrefix("local-") else {
            return
        }

        let original = notificationBoard
        notificationBoard = notificationBoard.map { item in
            guard item.id == entry.id else { return item }
            var updated = item
            updated.read = true
            return updated
        }
        notificationBoardMeta.unreadCount = max(0, notificationBoardMeta.unreadCount - (entry.read ? 0 : 1))
        saveNotificationBoardCache()

        do {
            try await client.markNotificationRead(id: entry.id)
            updateLastAPICallAt()
            await refreshNotificationBoard()
        } catch WebGuardAPIError.unauthorized {
            notificationBoard = original
            notificationBoardMeta.unreadCount = original.filter { !$0.read }.count
            saveNotificationBoardCache()
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            notificationBoard = original
            notificationBoardMeta.unreadCount = original.filter { !$0.read }.count
            saveNotificationBoardCache()
            show(error)
        }
    }

    func markAllNotificationsRead() async {
        guard let client = apiClient else {
            return
        }

        let original = notificationBoard
        notificationBoard = notificationBoard.map { item in
            var updated = item
            updated.read = true
            return updated
        }
        notificationBoardMeta.unreadCount = 0
        saveNotificationBoardCache()

        do {
            notificationBoardMeta.unreadCount = try await client.markAllNotificationsRead()
            saveNotificationBoardCache()
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            notificationBoard = original
            notificationBoardMeta.unreadCount = original.filter { !$0.read }.count
            saveNotificationBoardCache()
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            notificationBoard = original
            notificationBoardMeta.unreadCount = original.filter { !$0.read }.count
            saveNotificationBoardCache()
            show(error)
        }
    }

    func loadNotificationPreferences() async {
        guard let client = apiClient, let userID = session?.user.id else {
            return
        }

        var pending = monitors.map(\.id).makeIterator()
        do {
            // One request per monitor; the first failure cancels the rest.
            try await withThrowingTaskGroup(of: (String, MonitoringNotificationPreference).self) { group in
                func loadNext() {
                    guard let id = pending.next() else { return }
                    group.addTask { @MainActor in
                        (id, try await client.monitoringNotificationPreference(monitorID: id))
                    }
                }

                for _ in 0..<WebGuardBudgets.notificationPreferenceConcurrency {
                    loadNext()
                }

                while let (id, preference) = try await group.next() {
                    // Signed out or switched account meanwhile: drop what is left.
                    guard session?.user.id == userID else { return }
                    notificationPreferences[id] = preference
                    cache.saveNotificationPreferences(notificationPreferences)
                    loadNext()
                }
            }
        } catch {
            guard session?.user.id == userID else { return }
            if case WebGuardAPIError.unauthorized = error {
                await signOut()
            }
            show(error)
        }
    }

    func setMonitoringNotificationEnabled(_ enabled: Bool, monitoringID: String) async {
        guard let client = apiClient,
              let previous = notificationPreferences[monitoringID] else {
            return
        }

        var optimistic = previous
        optimistic.notificationOnFailure = enabled
        notificationPreferences[monitoringID] = optimistic
        cache.saveNotificationPreferences(notificationPreferences)

        operationState = .updatingMonitoringPreference
        defer { operationState = .idle }

        do {
            let updated = try await client.updateMonitoringNotificationPreference(
                monitoringID: monitoringID,
                notificationOnFailure: enabled,
                notificationChannels: previous.notificationChannels,
                sslExpiryWarningDays: previous.sslExpiryWarningDays
            )
            notificationPreferences[monitoringID] = updated
            cache.saveNotificationPreferences(notificationPreferences)
            updateLastAPICallAt()
        } catch WebGuardAPIError.unauthorized {
            notificationPreferences[monitoringID] = previous
            cache.saveNotificationPreferences(notificationPreferences)
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            notificationPreferences[monitoringID] = previous
            cache.saveNotificationPreferences(notificationPreferences)
            show(error)
        }
    }

    func loadQuietHours() async {
        guard let client = apiClient, let userID = session?.user.id else { return }
        if quietHours == nil { quietHoursLoadState = .loading }
        do {
            let value = try await client.quietHours()
            guard session?.user.id == userID, authenticationState == .authenticated else { return }
            quietHours = value
            quietHoursLoadState = value == nil ? .unsupported : .loaded
        } catch WebGuardAPIError.unauthorized {
            guard session?.user.id == userID, authenticationState == .authenticated else { return }
            quietHours = nil
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            guard session?.user.id == userID, authenticationState == .authenticated else { return }
            // The settings card shows this state with a retry; an alert would repeat it.
            quietHoursLoadState = .failed
        }
    }

    func saveQuietHours(_ value: QuietHours) async -> Bool {
        guard let client = apiClient, let userID = session?.user.id else { return false }
        isSavingQuietHours = true
        defer { isSavingQuietHours = false }
        do {
            let updated = try await client.updateQuietHours(value)
            guard session?.user.id == userID, authenticationState == .authenticated else { return false }
            quietHours = updated
            quietHoursLoadState = .loaded
            updateLastAPICallAt()
            return true
        } catch WebGuardAPIError.unauthorized {
            guard session?.user.id == userID, authenticationState == .authenticated else { return false }
            await signOut()
            show(WebGuardAPIError.unauthorized)
        } catch {
            guard session?.user.id == userID, authenticationState == .authenticated else { return false }
            show(error)
        }
        return false
    }

    func signOut() async {
        authenticationState = .signingOut
        if let client = apiClient {
            if let deviceID = session?.deviceID {
                try? await client.revokeMobilePushDevice(deviceID: deviceID)
            }

            try? await client.logout()
        }

        // Anything still in flight belongs to the session being cleared.
        shownOverviewRefresh = overviewRefreshCount
        onCallFill?.cancel()

        try? keychain.clearSession()
        cache.clear()
        cache.activate(for: nil)
        session = nil
        monitors = []
        events = []
        notificationBoard = []
        notificationBoardMeta = MobileNotificationBoardMeta(nextCursor: nil, hasMore: false, unreadCount: 0)
        notificationBoardFetchedAt = nil
        overview = .fallback(monitors: [], events: [])
        notificationPreferences = [:]
        quietHours = nil
        quietHoursLoadState = .loading
        isSavingQuietHours = false
        monitoringDetails = [:]
        pendingMonitoringID = nil
        isOffline = false
        lastMonitoringRefreshAt = nil
        monitoringLoadState = .empty
        authenticationState = .signedOut
        operationState = .idle
        WidgetSnapshotStore.clear()
    }

    func dismissAlert() {
        alert = nil
    }

    func present(message: String) {
        alert = AppAlert(message: message)
    }

    func handleDeepLink(_ url: URL) {
        if let monitoringID = WidgetDeepLink.monitoringID(from: url) {
            pendingMonitoringID = monitoringID
        }
    }

    private func handlePushEvent(_ event: PushEvent) {
        cache.addEvent(event)
        events = cache.loadEvents()
        if !notificationBoard.contains(where: { $0.id == event.notificationID }) {
            notificationBoard.insert(localNotificationEntry(from: event), at: 0)
            notificationBoardMeta.unreadCount += 1
            saveNotificationBoardCache()
        }
        // The cache keeps a bounded number of monitors; don't shrink the list in memory to that.
        let cached = cache.loadMonitors()
        let cachedIDs = Set(cached.map(\.id))
        monitors = cached + monitors.filter { !cachedIDs.contains($0.id) }
        var fallback = MobileOverviewPayload.fallback(monitors: monitors, events: events)
        fallback.onCall = overview.onCall
        overview = fallback
        monitoringLoadState = monitors.isEmpty ? .empty : .loaded
        saveWidgetSnapshot()
        Task { await refreshNotificationBoard() }
    }

    private func applyNotificationBoard(_ response: MobileNotificationBoardResponse, replacing: Bool) {
        let existingRemoteEntries = replacing ? [] : notificationBoard.filter { !$0.id.hasPrefix("local-") }
        let remoteEntries = existingRemoteEntries + response.data
        let uniqueRemote = Dictionary(grouping: remoteEntries, by: \.id)
            .compactMap { $0.value.first }
        let localEntries = events
            .filter { event in !uniqueRemote.contains(where: { $0.id == event.notificationID }) }
            .map(localNotificationEntry)
        notificationBoard = (uniqueRemote + localEntries)
            .sorted { $0.occurredAt > $1.occurredAt }
        notificationBoardMeta = response.meta
        notificationBoardFetchedAt = Date()
        saveNotificationBoardCache()
    }

    private func localNotificationEntry(from event: PushEvent) -> MobileNotificationBoardEntry {
        MobileNotificationBoardEntry(
            id: "local-\(event.notificationID)",
            eventType: event.eventType,
            severity: event.severity,
            message: event.isFlapping == true ? "FLAPPING" : (event.eventType == "recovery" ? String(localized: "Wiederhergestellt") : String(localized: "Push-Benachrichtigung empfangen")),
            occurredAt: event.occurredAt,
            read: false,
            deliveryStatus: "unknown",
            monitoring: MobileNotificationBoardMonitoring(
                id: event.monitoringID,
                name: event.monitoringName,
                target: event.monitoringTarget
            ),
            cursor: "local-\(event.notificationID)"
        )
    }

    private func saveNotificationBoardCache() {
        cache.saveNotificationBoard(CachedNotificationBoard(
            entries: notificationBoard,
            meta: notificationBoardMeta,
            fetchedAt: notificationBoardFetchedAt ?? Date()
        ))
    }

    private func persist(_ next: StoredSession) {
        do {
            try keychain.saveSession(next)
            session = next
        } catch {
            show(error)
        }
    }

    private func updateLastAPICallAt() {
        guard var next = session else {
            return
        }

        next.lastAPICallAt = Date()
        persist(next)
    }

    private func saveWidgetSnapshot() {
        WidgetSnapshotStore.save(
            monitors: monitors.map { monitor in
                WidgetMonitorSnapshot(
                    id: monitor.id,
                    name: monitor.name,
                    target: monitor.target,
                    status: monitor.status ?? "",
                    isDown: monitor.tone == .down,
                    isMaintenance: monitor.tone == .maintenance
                )
            }
        )
    }

    private func show(_ error: Error) {
        alert = AppAlert(message: error.localizedDescription)
    }
}
