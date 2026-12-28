import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    private var pushEnabled: Bool {
        appState.session?.pushNotificationsEnabled ?? false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("ACCOUNT CONSOLE")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(1.3)
                        .foregroundStyle(Brand.mutedText)
                    Text("Einstellungen")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundStyle(Brand.text)
                    Text("Statusänderungen auf diesem Gerät empfangen")
                        .font(.system(size: 17, design: .rounded))
                        .foregroundStyle(Brand.mutedText)

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Push-Benachrichtigungen")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(Brand.text)
                            .padding(.bottom, 18)

                        HStack(spacing: 14) {
                            SettingsIcon(systemName: "bell", color: Brand.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Push aktiv")
                                    .font(.system(size: 17, weight: .black, design: .rounded))
                                Text(pushEnabled ? String(localized: "Dieses Gerät ist verbunden") : String(localized: "Push-Berechtigung nicht aktiv"))
                                    .font(.system(size: 15, design: .rounded))
                                    .foregroundStyle(Brand.mutedText)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { pushEnabled },
                                set: { enabled in
                                    Task {
                                        await appState.setPushNotificationsEnabled(enabled)
                                    }
                                }
                            ))
                            .labelsHidden()
                            .tint(Brand.accent)
                            .accessibilityIdentifier(WebGuardAccessibilityID.pushToggle)
                        }
                        .padding(.bottom, 16)

                    }
                    .webGuardCard()

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Gerätestatus")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(Brand.text)
                            .padding(.bottom, 18)
                        DetailField(label: String(localized: "Push-Gerät"), value: appState.session?.deviceID == nil ? String(localized: "Nicht registriert") : String(localized: "Registriert"))
                        Divider().background(Brand.border)
                        DetailField(label: String(localized: "Zustellung"), value: pushEnabled ? String(localized: "Für dieses Gerät aktiviert") : String(localized: "Für dieses Gerät deaktiviert"))
                    }
                    .webGuardCard()

                    QuietHoursSettingsCard()

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Monitoring-Benachrichtigungen")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(Brand.text)
                            .padding(.bottom, 8)

                        Text("Wirksame Einstellungen kommen vom Server. Team-Einstellungen können sichtbar, aber nicht bearbeitbar sein.")
                            .font(.system(size: 15, design: .rounded))
                            .foregroundStyle(Brand.mutedText)
                            .padding(.bottom, 12)

                        if appState.monitors.isEmpty {
                            Text("Keine Monitorings geladen.")
                                .font(.system(size: 15, design: .rounded))
                                .foregroundStyle(Brand.mutedText)
                                .padding(.vertical, 10)
                        } else {
                            ForEach(appState.monitors) { monitor in
                                MonitoringNotificationPreferenceRow(monitor: monitor)
                                if monitor.id != appState.monitors.last?.id {
                                    Divider().background(Brand.border)
                                }
                            }
                        }
                    }
                    .webGuardCard()

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Geräteregistrierung")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(Brand.text)
                            .padding(.bottom, 18)
                        DetailField(label: String(localized: "Device ID"), value: appState.session?.deviceID ?? "-")
                    }
                    .webGuardCard()

                    Button(role: .destructive) {
                        Task {
                            await appState.signOut()
                        }
                    } label: {
                        Label("Account trennen", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier(WebGuardAccessibilityID.signOut)
                    .padding(.vertical, 12)
                }
                .padding(20)
                .webGuardContentWidth(860)
            }
            .accessibilityIdentifier(WebGuardAccessibilityID.settings)
            .webGuardScreen()
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await appState.loadNotificationPreferences()
            }
            .task {
                await appState.loadQuietHours()
            }
        }
    }
}

private struct QuietHoursSettingsCard: View {
    @EnvironmentObject private var appState: AppState
    @State private var draft: QuietHours?
    private let channelNames = [
        ("mobile_push", String(localized: "App-Push")), ("email", String(localized: "E-Mail")), ("slack", "Slack"), ("telegram", "Telegram"),
        ("discord", "Discord"), ("teams", "Microsoft Teams"), ("webhook", "Webhook")
    ]

    private var timeZoneOptions: [String] {
        var values: [String] = []
        for value in [appState.quietHours?.timezone, TimeZone.current.identifier, "UTC"].compactMap({ $0 }) where !values.contains(value) {
            values.append(value)
        }
        return values
    }

    var body: some View {
        Group {
            switch appState.quietHoursLoadState {
            case .loading:
                VStack(alignment: .leading, spacing: 12) {
                    title
                    ProgressView("Ruhezeiten werden geladen")
                }
                .webGuardCard()
            case .unsupported:
                EmptyView()
            case .failed:
                VStack(alignment: .leading, spacing: 12) {
                    title
                    Text("Ruhezeiten konnten nicht geladen werden.")
                        .font(.system(size: 15, design: .rounded)).foregroundStyle(Brand.mutedText)
                    Button("Erneut versuchen") { Task { await appState.loadQuietHours() } }
                        .buttonStyle(.bordered).tint(Brand.accent)
                }
                .webGuardCard()
            case .loaded:
                if let draft {
                    editor(draft)
                }
            }
        }
        .onChange(of: appState.quietHours, initial: true) { old, value in
            // Keep unsaved edits, but follow the server when there are none.
            if draft == nil || draft == old || value == nil { draft = value }
        }
    }

    private var title: some View {
        HStack(spacing: 12) {
            SettingsIcon(systemName: "moon.zzz", color: Brand.accent)
            Text("Ruhezeiten").font(.system(size: 20, weight: .black, design: .rounded)).foregroundStyle(Brand.text)
        }
    }

    private func editor(_ value: QuietHours) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            title
            Toggle("Ruhezeiten aktivieren", isOn: binding(value, \.enabled))
                .tint(Brand.accent).accessibilityIdentifier(WebGuardAccessibilityID.quietHoursEnabled)

            DatePicker("Beginn", selection: timeBinding(value, \.startsAt), displayedComponents: .hourAndMinute)
                .environment(\.calendar, QuietHoursTime.pickerCalendar)
                .environment(\.timeZone, TimeZone(secondsFromGMT: 0) ?? TimeZone.current)
                .accessibilityIdentifier(WebGuardAccessibilityID.quietHoursStart)
            DatePicker("Ende", selection: timeBinding(value, \.endsAt), displayedComponents: .hourAndMinute)
                .environment(\.calendar, QuietHoursTime.pickerCalendar)
                .environment(\.timeZone, TimeZone(secondsFromGMT: 0) ?? TimeZone.current)
                .accessibilityIdentifier(WebGuardAccessibilityID.quietHoursEnd)
            if value.startsAt == value.endsAt {
                Text("Bei gleicher Start- und Endzeit gelten Ruhezeiten den ganzen Tag.")
                    .font(.system(size: 14, design: .rounded)).foregroundStyle(Brand.mutedText)
            }

            LabeledContent("Zeitzone") {
                Picker("Zeitzone", selection: binding(value, \.timezone)) {
                    ForEach(timeZoneOptions, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .tint(Brand.accent)
            }
            .accessibilityIdentifier(WebGuardAccessibilityID.quietHoursTimezone)

            Text("Kanäle (ohne Auswahl gelten alle)")
                .font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Brand.text)
            ForEach(channelNames, id: \.0) { channel, name in
                Toggle(name, isOn: channelBinding(channel))
                    .tint(Brand.accent)
                    .accessibilityIdentifier(WebGuardAccessibilityID.quietHoursChannel(channel))
            }

            Text("Kritische Vorfälle und Eskalationen kommen trotzdem sofort an. Zurückgestellte Meldungen folgen nach Ende der Ruhezeit.")
                .font(.system(size: 14, design: .rounded)).foregroundStyle(Brand.mutedText)

            Button {
                Task {
                    if await appState.saveQuietHours(value) { draft = appState.quietHours }
                }
            } label: {
                Text(appState.isSavingQuietHours ? String(localized: "Wird gespeichert") : String(localized: "Speichern"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(value == appState.quietHours)
            .accessibilityIdentifier(WebGuardAccessibilityID.quietHoursSave)
        }
        .disabled(appState.isSavingQuietHours)
        .webGuardCard()
    }

    private func binding<Value>(_ value: QuietHours, _ keyPath: WritableKeyPath<QuietHours, Value>) -> Binding<Value> {
        Binding(get: { (draft ?? value)[keyPath: keyPath] }, set: { draft?[keyPath: keyPath] = $0 })
    }

    private func timeBinding(_ value: QuietHours, _ keyPath: WritableKeyPath<QuietHours, String>) -> Binding<Date> {
        Binding(
            get: { QuietHoursTime.date(from: (draft ?? value)[keyPath: keyPath]) },
            set: { draft?[keyPath: keyPath] = QuietHoursTime.string(from: $0) }
        )
    }

    private func channelBinding(_ channel: String) -> Binding<Bool> {
        Binding(
            get: { draft?.channels.contains(channel) == true },
            set: { enabled in
                guard var current = draft else { return }
                if enabled { current.channels.append(channel) }
                else { current.channels.removeAll { $0 == channel } }
                // Same order as the server value, so switching a channel off and on again is no change.
                let original = appState.quietHours?.channels ?? []
                current.channels = original.filter(current.channels.contains)
                    + current.channels.filter { !original.contains($0) }
                draft = current
            }
        )
    }
}

struct MonitoringNotificationPreferenceRow: View {
    @EnvironmentObject private var appState: AppState
    let monitor: KnownMonitor

    private var preference: MonitoringNotificationPreference? {
        appState.notificationPreferences[monitor.id]
    }

    var body: some View {
        HStack(spacing: 14) {
            SettingsIcon(systemName: "bell", color: monitor.tone.backgroundColor, foregroundColor: monitor.tone.textColor)

            VStack(alignment: .leading, spacing: 4) {
                Text(monitor.name)
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundStyle(Brand.text)
                    .lineLimit(1)
                Text(preferenceDescription)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
            }

            Spacer()

            if preference == nil {
                ProgressView()
            } else {
                Toggle("", isOn: Binding(
                    get: { preference?.notificationOnFailure ?? false },
                    set: { enabled in
                        Task {
                            await appState.setMonitoringNotificationEnabled(enabled, monitoringID: monitor.id)
                        }
                    }
                ))
                .labelsHidden()
                .tint(Brand.accent)
                .disabled(appState.isBusy || !(preference?.canUpdate ?? false))
                .accessibilityIdentifier(WebGuardAccessibilityID.notificationPreference(monitor.id))
            }
        }
        .padding(.vertical, 12)
    }

    private var preferenceDescription: String {
        guard let preference else { return String(localized: "Wird geladen") }
        let state = preference.notificationOnFailure ? String(localized: "Vorfälle aktiviert") : String(localized: "Vorfälle stummgeschaltet")
        let source = preference.source == "team_member" ? String(localized: "Team-Vorgabe") : String(localized: "Eigene Vorgabe")
        let channels = preference.notificationChannels.isEmpty ? String(localized: "keine Kanäle") : preference.notificationChannels.joined(separator: ", ")
        return String(localized: "\(state) · \(source) · \(channels) · SSL ab \(preference.sslExpiryWarningDays) Tagen")
    }
}

struct StaticSettingsRow: View {
    var systemName: String
    var title: String
    var meta: String
    var color: Color = Brand.accent

    var body: some View {
        HStack(spacing: 14) {
            SettingsIcon(systemName: systemName, color: color)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundStyle(Brand.text)
                Text(meta)
                    .font(.system(size: 15, design: .rounded))
                    .foregroundStyle(Brand.mutedText)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Brand.mutedText)
        }
        .padding(.vertical, 16)
    }
}

struct SettingsIcon: View {
    var systemName: String
    var color: Color
    var foregroundColor: Color = .white

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(foregroundColor)
            .frame(width: 48, height: 48)
            .background(color)
            .clipShape(Circle())
    }
}

struct DetailField: View {
    var label: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Brand.mutedText)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Brand.text)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}
