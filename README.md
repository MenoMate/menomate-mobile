# MenoMate Mobile

MenoMate Mobile is a Flutter app for menstrual cycle tracking, daily wellness logging, optional online Care, and BLE control of the MenoMate heat and vibration wearable. It uses **Riverpod** and **Drift (SQLite)**.

---

## 1. Overview

MenoMate Mobile is **offline-first**. Users can log symptoms, review local insights and connect to the wearable without an internet connection. Signed-in users sync supported records through authenticated requests to Core. Supabase handles sign-in. [MenoMate Core](https://github.com/MenoMate/MenoMate_core)

### Key Capabilities
- **Server-Authoritative Cycle Tracking**: Clean visual cycle ring, phase status, and predictive intervals calculated by the backend and cached locally.
- **Offline-First Daily Logging**: Fast, local tracking for flow intensity, pain levels, mood indicators, and comprehensive symptom categories.
- **Deterministic Daily Insight**: Evidence-based daily insights and actionable suggestions powered by an internal, fully offline deterministic library.
- **MenoMate Care** — Online wellness chat with red-flag handling and optional saved-record personalization.
- **Health Context & Treatment Tracking**: Dedicated profile management for medical background, chronic conditions, and active medications.
- **Wearable (BLE)** — Pair and reconnect, control heat and vibration independently or together, then review and optionally save completed sessions.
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

       Device screen → BLE service → ESP32-C3 wearable
```

### Responsibility Boundaries
1. **Predictions and observations** — Core computes cycle forecasts. Mobile caches those forecasts and calculates observed summaries from local records.
2. **Care and wearable controls** — Care provides wellness guidance. The user controls the wearable from the app through its local BLE connection. Firmware enforces device limits and shutdowns.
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
- The Insights tab shows local patterns and tracking summaries, with charts, coverage and heatmap under expandable details. Signed-in users can also see synced findings. The editable cycle-health report uses the selected date range for recorded data and separates the current prediction from observations.

### D. Offline-First Synchronization
- **Transport States (`DataState`)**:
  - `NoData`: No local entry exists yet (and remote has not contradicted that).
  - `Fresh`: Verified by a successful server round-trip.
  - `Cached`: Displaying local database state while remote is unreachable.
  - `PendingSync`: Changes saved locally, queued for upstream synchronization.
  - `Unavailable`: No local data exists and the server is unreachable.
  - `ConflictState`: Server flagged an entry requiring user review.
- **No-Account Offline Mode & Data Adoption**: Users can start tracking immediately without an account (`offline-local`); when they later sign in or create an account, an optional adoption flow moves local records into their cloud account safely.
- Writes are saved to SQLite first. The signed-in app retries queued changes on reconnect.

### E. Wearable & BLE Integration
- Power on the wearable, open **Wearable**, and pair using the device passkey. The app remembers the device for reconnect and supports Forget followed by pairing again. The current firmware advertises on power-up and needs no USB or BOOT interaction for normal use.
- **Low 36 °C**, **Mid 38 °C**, **High 41 °C** and whole-degree **Custom 35–42 °C** are thermistor targets. Vibration supports **Steady**, **Wave**, **Pulse** and **Grain**, with three intensity levels. Firmware v7 supports **Stop Heat**, **Stop Vibration** and **Stop Both**.
- Android uses a foreground service and ongoing notification for the session heartbeat and Stop action. Firmware independently handles heartbeat expiry, BLE disconnect, sensor faults, temperature trips and session limits.
- The elapsed timer starts from confirmed wearable activity and spans overlapping outputs. A finished run can be saved once with optional relief and pain feedback, or discarded. [Wearable firmware](https://github.com/MenoMate/Firmware)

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
│   ├── app_database.dart      # Drift SQLite database schema (v8) & local migrations
│   ├── sync_policy.dart       # DataState definitions & typed ApiError mappings
│   └── repositories/          # Cycle, DailyLog, Profile, HealthContext, Reproductive
├── models/                    # Typed data transfer objects & domain models
├── providers/                 # Riverpod state notifiers & async data providers
├── screens/                   # Application views (Auth, Onboarding, Logger, Home)
│   └── tabs/                  # Tabs: Home, Calendar, Insights, Care, More
├── services/                  # ApiService, BleService, NotificationService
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
flutter run --dart-define=API_BASE_URL="https://your-backend.example.com" \
            --dart-define=SUPABASE_URL="https://your-project.supabase.co" \
            --dart-define=SUPABASE_ANON_KEY="your-anon-key"
```

*(Pre-configured debug targets are also available in `.vscode/launch.json`. The Web/Chrome/Edge/Windows targets included in that file are unsupported for BLE and native SQLite builds.)*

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

The Android distribution target is a release-signed APK attached to a GitHub Release. The current Gradle configuration signs release builds with the debug key. Configure release signing before distributing broadly.

Build the APK locally with all three public runtime defines from §8, then upload `build/app/outputs/flutter-apk/app-release.apk` manually to the GitHub Release (optional `--split-per-abi` creates smaller per-ABI APKs). A manual-only placeholder workflow also lives in `.github/workflows/release.yml` (`workflow_dispatch`, requiring `SUPABASE_URL` and `SUPABASE_ANON_KEY` in GitHub Actions secrets).

> **Platform Support**: The current build supports **Android** (local persistence uses native SQLite FFI via `drift/native.dart`, and `ios/Runner/Info.plist` does not yet include iOS Bluetooth usage descriptions). Web and desktop builds are not currently supported.

## Documentation

Code and tests are authoritative over archived or Phase 0 design documents.

| Document | Purpose |
| :--- | :--- |
| [Backend gaps](docs/backend_gaps.md) | What is persisted, parked, local-only, or unsupported |
| [Launcher icon](docs/launcher_icon.md) | Native icon configuration and asset source |

Historical Phase 0 / Phase 6A design specifications live in [`docs/archive/`](docs/archive/).

---

## 8. Runtime Configuration Reference

Values passed with `--dart-define` can be read from the app binary. Use the public Supabase anon key here. Keep service-role keys, JWT signing secrets, provider keys, and database credentials on the backend.

| Define Name | Mandatory in Release | Purpose | Default / Fallback |
| :--- | :---: | :--- | :--- |
| `API_BASE_URL` | **Yes** (in release) | Base URL of your deployed MenoMate Core API | `https://your-backend.example.com` placeholder (Release) / `http://127.0.0.1:8000` (Debug) |
| `SUPABASE_URL` | **Yes** | Supabase project endpoint for client authentication | Must be passed at build time |
| `SUPABASE_ANON_KEY` | **Yes** | Public client anonymous API key | Must be passed at build time |

> **Safety Guard**: If an APK is launched without the required Supabase configuration, the app displays a graceful connection setup screen rather than crashing before the first frame.

---

## 9. License

No `LICENSE` file is currently included in this repository. Add one before public distribution under a chosen license.
