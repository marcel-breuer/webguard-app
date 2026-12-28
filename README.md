# WebGuard for iOS

[![Release](https://img.shields.io/github/v/release/marcel-breuer/webguard-app)](https://github.com/marcel-breuer/webguard-app/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

The native iPhone and iPad app for [WebGuard](https://github.com/marcel-breuer/webguard). It shows your monitorings and sends a push notification when a service fails or recovers.

The app is written in SwiftUI. It uses the Apple Push Notification service (APNs) directly, without Firebase or paid third-party SDKs.

| Overview | Monitorings | Notifications |
| --- | --- | --- |
| <img src="docs/images/overview.webp" width="260" alt="Overview with a 100% health ring and counts of services that are up, down, unknown, in maintenance, or paused"> | <img src="docs/images/monitorings.webp" width="260" alt="Monitoring list with search, tags, and an up status for each service"> | <img src="docs/images/notifications.webp" width="260" alt="Notification center with recovery, incident, and unstable events"> |

Details of the iPhone app with sample data.

## Features

- Monitoring list with status, search, tag filters, and an operations overview
- Push notifications for incidents and recoveries, configurable per device
- Notification preferences and quiet hours
- Recent events stored on the device
- Home Screen widget
- Layouts for iPhone and iPad
- German, English, French, Spanish, Italian, and Brazilian Portuguese, following the device language

The app requires an account on a WebGuard server.

## Getting started

You need a Mac with Xcode and a device or simulator with iOS 17 or later.

```sh
git clone https://github.com/marcel-breuer/webguard-app.git
open webguard-app/ios/WebGuard.xcodeproj
```

Select the `WebGuard` scheme and run it. To install the app on a device, set your Apple Developer Team ID as the `APPLE_DEVELOPMENT_TEAM` build setting. Push notifications require a real device.

### Use your own server

Server URLs are build settings in [`ios/WebGuard/Config`](ios/WebGuard/Config), not options in the app:

| Setting | Description |
| --- | --- |
| `WEBGUARD_BASE_URL` | HTTPS URL of your WebGuard server |
| `WEBGUARD_REGISTRATION_URL` | HTTPS URL of the registration page |

A build with your own bundle ID also needs its own APNs key. Configure it in WebGuard Core with the `APNS_*` variables described in the [release guide](docs/ios-app-store.md#2-backend-deployment). Use `APNS_ENVIRONMENT=development` for builds installed from Xcode and `production` for TestFlight and the App Store.

Never commit passwords, APNs private keys, or test accounts.

## Privacy

The app contains no advertising or tracking. The session is stored in the iOS Keychain. Cached data is kept separately for each account and removed on sign-out. See the [privacy manifest](ios/WebGuard/PrivacyInfo.xcprivacy).

## Development

Build without code signing:

```sh
xcodebuild -project ios/WebGuard.xcodeproj -scheme WebGuard -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

Run the unit tests on an available simulator. They use local fixtures and need no account:

```sh
SIMULATOR_ID="$(xcrun simctl list devices available iOS | awk -F '[()]' '/iPhone/ { print $2; exit }')"
xcodebuild -project ios/WebGuard.xcodeproj -scheme WebGuard -destination "id=$SIMULATOR_ID" CODE_SIGNING_ALLOWED=NO test
```

## Documentation

- [Architecture and reliability](docs/ios-architecture.md): API contract, caching, and refresh budgets
- [Validation](ios/VALIDATION.md): test suite and manual checks
- [TestFlight and App Store release](docs/ios-app-store.md)

## Contributing

Contributions are welcome. Fork the repository, create a branch, and open a focused pull request against `main`. Add tests for changed behavior and use [Conventional Commits](https://www.conventionalcommits.org/).

## License

[MIT](LICENSE)
