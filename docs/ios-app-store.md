# iOS App Store release

This guide covers the path from a local Xcode build to TestFlight and App Review.

Apple resources:

- [Apple Developer Program](https://developer.apple.com/programs/)
- [App Store Connect](https://appstoreconnect.apple.com/)
- [TestFlight](https://developer.apple.com/testflight/)
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)

## 1. Apple Developer setup

Requirements:

- Active Apple Developer Program membership
- Access to App Store Connect and Certificates, Identifiers & Profiles
- A real iPhone or iPad for APNs tests

Register the App ID `com.marcelbreuer.webguard`, enable Push Notifications for it, and register the app group `group.com.marcelbreuer.webguard`. The app and widget share this group.

Then create an APNs auth key and note these values:

```text
Key ID
Team ID
Auth key (.p8)
Bundle ID / topic: com.marcelbreuer.webguard
```

The `.p8` key belongs in the backend deployment. Never add it to the iOS app or the Git repository.

## 2. Backend deployment

The app needs a WebGuard Core deployment with these endpoints:

```text
POST   /api/mobile/login
GET    /api/mobile/me
POST   /api/mobile/logout
GET    /api/monitorings
GET    /api/monitorings/{id}/status
GET    /api/mobile/overview?service_page={page}
GET    /api/mobile/monitorings/{id}/notification-preferences
PATCH  /api/mobile/monitorings/{id}/notification-preferences
GET    /api/profile/notification-settings
PATCH  /api/profile/notification-settings
POST   /api/mobile/push-devices
PATCH  /api/mobile/push-devices/{id}
DELETE /api/mobile/push-devices/{id}
```

`PATCH /api/profile/notification-settings` replaces the complete settings object. The app therefore fetches the current settings before saving quiet hours and preserves all other known and unknown fields. Servers without quiet-hours support remain compatible.

Production APNs values in the backend:

```env
APNS_KEY_ID=
APNS_TEAM_ID=
APNS_BUNDLE_ID=com.marcelbreuer.webguard
APNS_PRIVATE_KEY=
APNS_PRIVATE_KEY_PATH=
APNS_ENVIRONMENT=production
```

For development builds installed from Xcode instead of TestFlight:

```env
APNS_ENVIRONMENT=development
```

## 3. Local Xcode setup

Project and configuration files:

```text
ios/WebGuard.xcodeproj
ios/WebGuard/Config/Debug.xcconfig
ios/WebGuard/Config/Release.xcconfig
```

Build values:

```xcconfig
APPLE_DEVELOPMENT_TEAM = <Apple-Team-ID>
DEVELOPMENT_TEAM = $(APPLE_DEVELOPMENT_TEAM)
PRODUCT_BUNDLE_IDENTIFIER = com.marcelbreuer.webguard
WEBGUARD_BASE_URL = https:/$()/app.webguard.dev
WEBGUARD_REGISTRATION_URL = https:/$()/app.webguard.dev/register
```

`APPLE_DEVELOPMENT_TEAM` is the ten-character Team ID shown in the Apple Developer account. Provide it as an Xcode build setting or protected CI variable when creating a signed archive; the checked-in xcconfig forwards it to Xcode without storing account-specific data.

`WEBGUARD_BASE_URL` and `WEBGUARD_REGISTRATION_URL` must be valid HTTPS URLs. The app does not show the server URL on the login screen. Users sign in with their email address and password only.

The release identity is checked before CI tests run:

```sh
./scripts/validate-release-identity.sh
```

The app is universal (`TARGETED_DEVICE_FAMILY = 1,2`). It supports portrait on iPhone, and portrait and landscape on iPad.

## 4. Device test

APNs delivery cannot be tested in the simulator.

1. Connect an iPhone or iPad by USB or over the network.
2. Select the device as the run destination in Xcode.
3. Run the `WebGuard` scheme.
4. Sign in with a test account.
5. Check that the monitorings are visible.
6. Enable push notifications.
7. Accept the iOS permission dialog.
8. In the backend, check that a `mobile_push_devices` record with `push_provider = apns` was created.

## 5. App Store Connect app

1. Open `My Apps` and create a new app.
2. Platform: iOS.
3. Name: `WebGuard`.
4. Primary language: German or English.
5. Bundle ID: `com.marcelbreuer.webguard`.
6. SKU: for example `webguard-ios`.
7. Set the appropriate user access.

## 6. App metadata

```text
Name: WebGuard
Subtitle: Monitoring alerts for iPhone and iPad
Category: Utilities
Content rights: no third-party content
Age rating: 4+
Keywords: monitoring, uptime, alerts, status, incident, push, website, server, webguard
```

Description:

```text
WebGuard for iOS connects to your WebGuard account and shows your monitorings on iPhone and iPad.

Enable push notifications to receive critical incidents and recoveries directly on your device. The app is designed for quick assessment: monitoring list, status, recent push events, and device settings stay organized in one place.

Highlights:
- Sign in with your WebGuard account
- Monitoring list with status overview
- Push alerts for incidents and recoveries
- Recent notifications available locally
- Device-specific push settings
- Native iPhone and iPad app

WebGuard for iOS is the mobile companion for existing WebGuard accounts.
```

## 7. Screenshots

Prepare screenshots for iPhone and iPad:

- Login screen with WebGuard branding
- Monitoring list with an active monitoring
- Notifications screen
- Settings with the push toggle
- Monitoring overview on iPad in landscape

Show the real product interface. Do not include credentials, private targets, or tokens.

## 8. App privacy in App Store Connect

The app uses no tracking and no advertising. Prepare these disclosures:

- Email address: account login
- User ID: account mapping
- Device ID / push token: push delivery
- Product interaction: monitoring and alert data within the account

Do not declare data the app does not use, such as location, contacts, payment data, or tracking across other companies' apps and websites.

The privacy manifest is part of the project:

```text
ios/WebGuard/PrivacyInfo.xcprivacy
```

## 9. Archive

1. Select the `WebGuard` scheme in Xcode.
2. Select `Any iOS Device` or a connected device as the run destination.
3. Choose `Product > Archive`.
4. Open the Organizer and validate the archive.
5. Choose `Distribute App > App Store Connect` and complete the upload.

## 10. TestFlight

1. Wait until the build appears in App Store Connect.
2. Answer the export compliance questions.
3. Create an internal TestFlight group.
4. Release the build to internal testers.
5. Install it on iPhone and iPad.

Test plan:

- Login works.
- The monitoring list loads.
- Pull to refresh updates the monitorings.
- The push permission dialog appears.
- The device is registered in the backend as an APNs device.
- The push toggle disables and enables the device.
- Logout revokes the device and session.
- iPad works in portrait and landscape.

## 11. App Review

Before submitting:

- Enter the support URL and privacy policy URL.
- Provide a test account for App Review.
- Write short review notes that explain the need for a WebGuard account and the purpose of push notifications.

Example review notes:

```text
WebGuard requires a WebGuard account. Please use the provided demo account to log in. The app shows monitorings for the account and can register this device for APNs alerts when notification permission is granted.
```

Do not use production administrator credentials in the review notes. Create a separate test account with minimal permissions.

## 12. Release

1. Start with internal TestFlight.
2. Continue with a small external TestFlight group.
3. Submit the app for App Review.
4. Release it manually after approval.

After the release:

- Watch the crash reports.
- Log APNs delivery in the backend.
- Check login errors, 401 (session expired), and 403 (action not allowed) separately.
- Follow App Store ratings and review feedback.
