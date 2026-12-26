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

## Implemented but outside active demo navigation

### FEATURE: Fertility / ovulation / fertile window
- Backend `/api/v1/reproductive/*` endpoints, mobile repository, Drift tables,
  and screens are implemented, kept outside active demo navigation.
- Do not re-enable in active demo navigation without product review.

### FEATURE: Pregnancy mode / perimenopause mode
- Backend `/api/v1/reproductive/*` endpoints, mobile repository, Drift tables,
  and screens exist for pregnancy and reproductive-aging context, kept outside
  active demo navigation.

## Local-only data with no backend persistence

### FEATURE: Height
- Onboarding collects via picker; stored ONLY on-device
  (`menomate.onboarding_ctx.height_cm.<userId>`).
- No backend column, endpoint, or sync.

### FEATURE: Weight
- Same as height (`weight_kg`, local-only).

### FEATURE: Goals (track/understand/conceive/pregnancy/perimenopause)
- Replaced by multi-select interests (`menomate.personalization.*.<userId>`,
  local-only). They only decide which onboarding follow-up questions to ask
  and do not change backend payloads, modes, or predictions.

## Local reminders with no backend sync

### FEATURE: Reminders / notifications
- Implemented locally on-device via `NotificationService` and
  `/settings/notifications`.
- No backend reminder sync, push-token table, or remote scheduling API.

## Not supported — do not fake

- Do not invent API fields, server-computed predictions, or remote persistence
  for local-only fields or unimplemented features.
