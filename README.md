# MenoMate Mobile

The official mobile client for **MenoMate** — an intelligent, privacy-first companion app for menstrual cycle tracking, daily wellness logging, optional online Care, and prototype wearable discovery. Built with **Flutter**, **Riverpod**, and **Drift (SQLite)**.

---

## 1. Overview

MenoMate Mobile is designed with an **offline-first** architecture. Users can log symptoms, review local history and insights, and scan for wearable prototypes without an internet connection. Signed-in users sync supported records through authenticated requests to the MenoMate Core backend. Supabase handles sign-in. [MenoMate Core](https://github.com/MenoMate/MenoMate_core)

### Key Capabilities
- **Server-Authoritative Cycle Tracking**: Clean visual cycle ring, phase status, and predictive intervals calculated by the backend and cached locally.
- **Offline-First Daily Logging**: Fast, local tracking for flow intensity, pain levels, mood indicators, and comprehensive symptom categories.
- **Deterministic Daily Insight**: Evidence-based daily insights and actionable suggestions powered by an internal, fully offline deterministic library.
- **MenoMate Care** — Online wellness chat with red-flag handling and optional saved-record personalization.
- **Health Context & Treatment Tracking**: Dedicated profile management for medical background, chronic conditions, and active medications.
- **Prototype Wearable (BLE)** — Discovery, connection status, short vibration tests, and USB-armed off-body heater tests on compatible DRV8833 firmware.
- **Local Reminders** — Daily check-ins and upcoming-period reminders use Android notification permissions and scheduling settings.
- **Visual Themes** — Sakura (light) and Starry Night (dark).

---

## 2. Architecture & Data Flow

```text
               User Interface (Screens & Widgets)
                               │
                               ▼
               State Layer (Riverpod Providers)
                               │
                               ▼
                      Repository Layer
                               │
               ┌───────────────┴───────────────┐
               ▼                               ▼
       Local SQLite (Drift)        FastAPI API (Dio + Bearer JWT)
       Local reads and writes      Signed-in refresh and sync

       Device screen → BLE service → ESP32 prototype
```

### Responsibility Boundaries
1. **Predictions and observations** — Core computes cycle forecasts. Mobile caches those forecasts and calculates observed summaries from local records.
2. **Care and wearable controls** — Care provides wellness guidance. Bench testing is available from the Device screen on compatible firmware. Care cannot start a bench test.
3. **BLE Protocol Isolation**: All Bluetooth UUIDs, packet structures, and characteristic operations reside strictly within the device service layer — UI screens never manipulate raw BLE bytes directly.

---

## 3. Core Feature Specifications

### A. Cycle Ring & Predictive Display
- Displays cycle status, menstrual day, cycle phase, and predicted next period.
- Supports retrospective period closure with device-local date selection.
- Ovulation and next-period dates are estimates. Home distinguishes available estimates from recorded averages and indicates when history is insufficient.

### B. Daily Wellness Logger
- **Flow and discharge** — Separate optional fields. Both are inline on recorded period days and available under **Cycle details** on other dates.
- **Pain scoring** — Optional rating from 0 to 10. An unset rating stays unlogged.
- **Mood Indicators**: Multi-select emotional wellness tokens.
- **Symptom Taxonomy**: Comprehensive symptom categorization kept in exact synchronization with the backend catalog.

### C. Daily Insights and Patterns
- The Daily Insight library runs offline (`lib/content/insight_library.dart`).
- Maps the user's current cycle context (phase and day) to an evidence-backed insight paired with a practical action item.
- The Insights tab shows local patterns and tracking summaries, with charts under expandable details. Signed-in users can also see available synced findings.

### D. Offline-First Synchronization
- **Transport States (`DataState`)**:
  - `Fresh`: Verified by a successful server round-trip.
  - `Cached`: Displaying local database state while remote is unreachable.
  - `PendingSync`: Changes saved locally, queued for upstream synchronization.
  - `Unavailable`: No local data exists and the server is unreachable.
  - `ConflictState`: Server flagged an entry requiring user review.
- **No-Account Offline Mode & Data Adoption**: Users can start tracking immediately without an account (`offline-local`); when they later sign in or create an account, an optional adoption flow moves local records into their cloud account safely.
- Writes are saved to SQLite first. The signed-in app retries queued changes on reconnect.

### E. Wearable & BLE Integration
- The Device screen connects directly to the ESP32 prototype over BLE for discovery, pairing, and connection status.
- Legacy firmware remains status-only. The DRV8833 motor bench firmware reports its capability separately.
- For an off-body motor test, send `l` from the wearable's USB Serial Monitor, then scan and connect in the Device screen within 60 seconds. Select a pattern and intensity, then run a five-second vibration session. Test Stop and disconnect before repeating. Sending `l` again is required to reopen discovery after disconnect.
- For an off-body heater check, use a verified physical cutoff and a contact thermometer. Send `q` over USB, reconnect from **Device**, and start the **37 °C comparison**. Keep the Device screen open during heating. On the current firmware, the **35, 38 and 42 °C** presets and **35–42 °C** slider unlock after the firmware's NTC calibration is verified. Custom targets take effect when you start a new test.
- The firmware stops heat on disconnect or loss of app keepalive, in addition to its local shutdown checks. This is a USB-armed bench interface. Care and production actuation stay gated.

### F. Care Privacy
- Online Care may send the current message and earlier messages you wrote in the active chat to the external AI provider.
- Saved-record personalization is a separate opt-in. Choose and save categories in Care privacy or **Privacy & Data**. Sharing stays paused while a privacy change is pending.

---

## 4. Project Layout

```text
lib/
├── main.dart                  # App initialization, Supabase startup, Drift DB open
├── core/
│   ├── api_client.dart        # Dio HTTP client + Supabase JWT AuthInterceptor
│   ├── device_timezone.dart   # Native platform channel for IANA timezone discovery
│   ├── env.dart               # Environment configuration & release URL resolution
│   ├── router.dart            # GoRouter navigation configuration & auth redirects
│   └── theme.dart             # MenoMateTheme: Sakura & Starry Night semantic palettes
├── content/
│   └── insight_library.dart   # Deterministic local Daily Insight engine
├── data/
│   ├── app_database.dart      # Drift SQLite database schema (v7) & local migrations
│   ├── sync_policy.dart       # DataState definitions & typed ApiError mappings
│   └── repositories/          # Repositories: Cycle, DailyLog, Profile, HealthContext
├── models/                    # Typed data transfer objects & domain models
├── providers/                 # Riverpod state notifiers & async data providers
├── screens/                   # Application views (Auth, Onboarding, Logger, Home)
│   └── tabs/                  # Tabs: Home, Calendar, Insights, Care, More
├── services/                  # ApiService (REST) & BleService (Wearable Bluetooth)
└── widgets/                   # Reusable UI components, cycle ring, cards, dialogs
```

---

## 5. Local Development Setup

### Prerequisites
- **Flutter SDK** with Dart `^3.13.2`, as declared in `pubspec.yaml`
- **Android SDK & Build Tools** (for Android emulation or physical deployment)
- **Xcode** (optional, for macOS/iOS development)
- A running instance of [MenoMate Core Backend](https://github.com/MenoMate/MenoMate_core) or a reachable deployment

### Getting Started

```bash
# 1. Clone the repository
git clone https://github.com/MenoMate/menomate-mobile.git
cd menomate-mobile

# 2. Install dependencies
flutter pub get

# 3. Generate Drift database code (if modifying schema)
dart run build_runner build --delete-conflicting-outputs
```

### Running the App

#### Against Local Backend:
If running against a local backend on your computer via USB debugging:
```bash
# Forward backend port to connected Android device
adb reverse tcp:8000 tcp:8000

# Launch debug build
flutter run --dart-define=API_BASE_URL="http://127.0.0.1:8000" \
            --dart-define=SUPABASE_URL="https://your-project.supabase.co" \
            --dart-define=SUPABASE_ANON_KEY="your-anon-key"
```

#### Against Production Backend:
```bash
flutter run --dart-define=API_BASE_URL="https://menomate-core.onrender.com" \
            --dart-define=SUPABASE_URL="https://your-project.supabase.co" \
            --dart-define=SUPABASE_ANON_KEY="your-anon-key"
```

*(Pre-configured debug targets are also available in `.vscode/launch.json` for one-click debugging).*

---

## 6. Testing & Code Quality

MenoMate Mobile includes an extensive suite of automated tests covering unit logic, Riverpod providers, database queries, and widget rendering.

```bash
# Run static code analysis
dart analyze .

# Run the full test suite
flutter test
```

---

## 7. Production Releases

The Android distribution target is a release-signed APK attached to a GitHub Release. The current Gradle configuration signs release builds with the debug key. Configure release signing before distributing an APK.

### Building the Android Release APK

```powershell
flutter build apk --release `
  --dart-define=API_BASE_URL="https://menomate-core.onrender.com" `
  --dart-define=SUPABASE_URL="https://your-project.supabase.co" `
  --dart-define=SUPABASE_ANON_KEY="your-anon-key"
```

*(Optional: Add `--split-per-abi` to compile optimized, smaller APKs per device architecture).*

The completed installer will be output to:
```
build/app/outputs/flutter-apk/app-release.apk
```

> **Platform Support**: MenoMate Mobile targets **Android** and **iOS** (local persistence uses native SQLite FFI via `drift/native.dart`). Web builds are not currently supported.

---

## 8. Runtime Configuration Reference

Values passed with `--dart-define` can be read from the app binary. Use the public Supabase anon key here. Keep service-role keys, JWT signing secrets, provider keys, and database credentials on the backend.

| Define Name | Mandatory in Release | Purpose | Default / Fallback |
| :--- | :---: | :--- | :--- |
| `API_BASE_URL` | No | Base URL of MenoMate Core API | `https://menomate-core.onrender.com` (Release) / `http://127.0.0.1:8000` (Debug) |
| `SUPABASE_URL` | **Yes** | Supabase project endpoint for client authentication | Must be passed at build time |
| `SUPABASE_ANON_KEY` | **Yes** | Public client anonymous API key | Must be passed at build time |

> **Safety Guard**: If an APK is launched without the required Supabase configuration, the app displays a graceful connection setup screen rather than crashing before the first frame.

---

## 9. License

This repository is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for full details.
