# MenoMate Backend Truth — Gaps

Sources include `lib/services/api_service.dart`, `lib/models/*`, and Drift schema v8 in `lib/data/app_database.dart`.
Rule: UI → Riverpod → Repository → Drift/API. No invented fields.

## Supported today (real persistence)

- Profile: `name`, `usual_cycle_days` (20–45), `usual_period_days` (1–12),
  `theme`, `units`, `timezone` (IANA), `birth_year` + `birth_month` (pair).
  - `POST /api/v1/onboarding/complete`, `GET/PATCH /api/v1/profile`
- Cycles: `period_start`, `period_end?` (+ server ids, lengths, intervals).
  - `GET /api/v1/cycles`, `POST /api/v1/cycles`, `PATCH /api/v1/cycles/{id}`,
    `GET /api/v1/cycles/current`, `POST /api/v1/cycles/current/end`
- Daily logs: `pain?` (null=not provided, 0=no pain), `daily_impact?`, `mood[]`,
  `discharge?`, `flow?`, `symptoms[{symptom_type,severity}]`, `notes?`.
  - `GET /api/v1/logs`, `GET /api/v1/logs/{date}`, `POST /api/v1/logs`
- Predictions (server-only): `predicted_next_period`, `days_until`,
  `prediction_status`, `prediction_confidence`, `prediction_source`,
  `phase`, averages. Frontend displays verbatim; never computes.
- Health context (user-provided, verbatim):
  - Singleton: `contraception_method`, `contraception_note` (≤1000),
    `pregnancy_context`, `health_notes` (≤2000). `PUT` full-replacement.
  - Conditions: 12 curated codes + `other`+`custom_label`, `note?`, `is_active`.
  - Medications: free-text `name`, `note?`, `is_active`.
- Care: `POST /api/v1/care/interactions` (tiered, deterministic red-flag
  triage server-side; frontend never reasons medically), `GET /api/v1/care/insights`,
  consent (`GET/PUT /api/v1/care/consent`), and memories CRUD.
- Therapy sessions: `GET/POST /api/v1/therapy/sessions` (explicit user saves and history).
- Account data controls: `GET /api/v1/account/export`, `DELETE /api/v1/account`
  (requires backend `SUPABASE_SERVICE_ROLE_KEY`; returns `503` when unset).
- Devices: `GET/POST /api/v1/devices` (registration only).
- Reproductive modules (implemented in Core/mobile, outside active demo navigation):
  `/api/v1/reproductive/*` endpoints, Drift tables, and screens for fertility
  observations, pregnancy context, and reproductive-aging context.
- Local reminders: on-device scheduling via `NotificationService` and
  `/settings/notifications` (no backend reminder table or push service).

## NOT supported — do not fake

### FEATURE: Height
- CURRENT STATUS: Onboarding collects via picker; stored ONLY on-device
  (`menomate.onboarding_ctx.height_cm.<userId>`).
- BACKEND GAP: No column/endpoint/validation.
- REQUIRED DATA MODEL: `profiles.height_cm INT NULL` (or separate table).
- REQUIRED API: Accept/return `height_cm` in onboarding + profile PATCH/GET.
- SYNC IMPLICATION: Pending → PATCH once field exists; unit conversion
  stays display-only.
- FRONTEND WORK: Swap provider write for repository save; keep pickers.

### FEATURE: Weight
- CURRENT STATUS: Same as height (`weight_kg` local-only).
- BACKEND GAP: No column/endpoint.
- REQUIRED DATA MODEL: `profiles.weight_kg INT NULL`.
- REQUIRED API: Same as height.
- SYNC IMPLICATION: Same as height.
- FRONTEND WORK: Same as height.

### FEATURE: Goals (track/understand/conceive/pregnancy/perimenopause)
- CURRENT STATUS (Phase 1): replaced by multi-select interests
  (`menomate.personalization.*.<userId>`, local-only). The old single-select
  `onboarding_ctx.goal` is no longer written by onboarding (provider field
  retained for back-compat). Interests only decide which follow-up
  questions to ask; they change no backend payload, mode, or behavior.
- BACKEND GAP: No interests/preferences table/endpoint/mode.
- REQUIRED DATA MODEL: `user_interests {user_id, interest_key, created_at}`
  + `profiles.tracking_mode` (`cycle` | `pregnancy`, server-gated).
- REQUIRED API: `GET/PUT /api/v1/profile/preferences` (interests +
  symptom areas + fertility-sign prefs) and an explicit, server-validated
  pregnancy-mode transition (never inferred from interests).
- SYNC IMPLICATION: Local-first pending + server-authoritative mode.
- FRONTEND WORK: `personalizationProvider` (lib/providers/) is the single
  migration point — swap its writes for repository saves when the contract
  lands; keep `kUserInterests` ids stable as the wire vocabulary.

### FEATURE: Fertility / ovulation / fertile window
- CURRENT STATUS: Backend `/api/v1/reproductive/*` endpoints, mobile repository,
  and screens are implemented but kept outside active demo navigation.
- Note: Do not re-enable in active demo navigation without product review.

### FEATURE: Pregnancy mode / perimenopause mode
- CURRENT STATUS: Backend `/api/v1/reproductive/*` endpoints, mobile repository,
  and screens exist for pregnancy and reproductive-aging context, kept outside
  active demo navigation.

### FEATURE: Reminders / notifications
- CURRENT STATUS: Implemented locally on-device via `NotificationService` and
  `/settings/notifications`.
- BACKEND GAP: No backend reminder sync, push-token table, or remote scheduling API.

### FEATURE: Additional reproductive features
- Same rule: document contract first; never invent API fields,
  predictions, or persistence. The onboarding reproductive step only
  writes the two supported enums via the real health-context repo.
