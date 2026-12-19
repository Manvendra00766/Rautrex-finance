# Rautrex

Rautrex is an Android personal finance tracker that records UPI and card transactions automatically from payment-app notifications and bank SMS, with no manual entry. Everything is processed on-device. It includes a consent flow, a full "delete all my data" wipe, and gap detection for missed payments.

<img src="docs/screens/home.png" width="220"> <img src="docs/screens/transactions.png" width="220"> <img src="docs/screens/coverage.png" width="220"> <img src="docs/screens/privacy.png" width="220">

## Tech stack
Flutter/Dart, Kotlin (native SMS and notification capture), SQLite, Gradle.

## Quality
299 automated tests (Flutter unit and widget tests), `flutter analyze` clean.

## Download
Latest APK: see [Releases](../../releases).