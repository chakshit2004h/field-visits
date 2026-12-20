# Field Visits

Field Visits is a small Android app for logging shop visits when coverage is unreliable. Each visit is stored on the phone and appears in the day’s list with its sync status.

## Run the app

Install Flutter 3.50.1 or newer and set up Android development tools with SDK 36. Start one Android emulator or connect one Android phone with USB debugging enabled. Run this from the repository root.

```sh
flutter run
```

The app uses an in-process sync stub and needs no account, API key, or backend.

## Try the offline flow

1. Turn on airplane mode and make sure Wi-Fi is off.
2. Open **Log visit**, enter a shop name and outcome, add a note, and tap **Save visit**. The list shows **Pending sync**.
3. Force-stop the app in Android’s app settings, then relaunch it from the launcher. Confirm the same visit and note are still visible.
4. Restore Wi-Fi or mobile data with the app open. The visit should change to **Synced** by itself. **Retry now** also triggers an immediate attempt while a visit is pending.

## How it works

SQLite stores each visit before the form reports success. The list filters by the phone’s local day and shows the latest visit first. The sync worker reads all queued visits, including those from previous days.

The local stub checks Android’s reported connectivity and stores an acknowledgment keyed by the visit ID. The worker marks the visit synced only after that acknowledgment. If the app is interrupted between those writes, the same ID can be submitted again without creating another receipt. The worker retries on launch, when the app returns to the foreground, when connectivity returns, and after increasing delays up to 30 seconds while the app is open.

## Checks

```sh
flutter analyze
flutter test
```

The tests use a temporary SQLite database. They cover persistence across reopening and automatic retry after failure, with the status remaining pending until acknowledgment. The airplane-mode walkthrough was verified on an Android 36 emulator.

## What I’d change next

Move queue processing into Android WorkManager with a network constraint so visits can upload when coverage returns while the app is in the background. When replacing the stub with a real endpoint, carry the existing visit ID through as the server’s idempotency key.
