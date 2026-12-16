# MenoMate software handoff

This handoff records the mobile and Core implementation through the December 2026 final-year demo. It follows the product from cycle tracking to Care and wearable session history. The companion [hardware handoff](https://github.com/MenoMate/Firmware/blob/main/docs/hardware-handoff.md) and [firmware handoff](https://github.com/MenoMate/Firmware/blob/main/docs/firmware-handoff.md) cover the physical prototype.

## Repositories and entry points

| Component | Implementation | Start here |
| --- | --- | --- |
| Android application | Flutter, Riverpod, Drift/SQLite, Dio, Supabase Auth | [Mobile README](../README.md), [application startup](../lib/main.dart) |
| Backend | FastAPI, async SQLAlchemy, Supabase PostgreSQL and Auth | [Core README](https://github.com/MenoMate/MenoMate_core/blob/new/README.md) |
| Wearable | ESP32-C3, Arduino-ESP32, DRV8833, local BLE | [Firmware README](https://github.com/MenoMate/Firmware) |
| Data and privacy | Local records and sync queues in Drift, user-scoped API records in PostgreSQL, separate Care consent | [Daily log repository](../lib/data/repositories/daily_log_repository.dart), [Care consent provider](../lib/providers/care_consent_provider.dart) |

The phone is the point of interaction. It retains tracking and local insights offline, sends the signed-in user's Supabase access token on API requests, and pairs directly with the wearable. Core owns cloud records, prediction calculations, pattern evidence, Care and account operations. The wearable owns output timing, temperature feedback and shutdown. Cloud availability does not govern an active BLE session.

## Tracking and insights

1. **Recorded periods came first.** The tracking model uses user-local calendar days for period starts, ends and logs. Core forecasts the next period using a recency-weighted moving average with median absolute deviation trimming over observed cycle intervals. A user-entered usual cycle can support a low-confidence fallback. Sparse history can yield no estimate. The prediction ledger compares eligible forecasts with later observed starts.
2. **Home separated display from prediction.** The marker sits inside its cycle-day segment. Reuse of a server phase depends on the cycle start and day to which it belongs, after a prior mismatch showed a stale phase in the center of an advancing ring. The estimate, confidence and last recorded period have separate labels. Observed cycle and period averages, the user-entered baseline and last-period duration sit under Cycle details. Calendar distinguishes logged and predicted periods and opens the relevant day or log editor.
3. **Daily Wellness stayed one record per date.** Wellbeing fields lead the form. Flow and discharge appear inline on recorded period days and are available under Cycle details elsewhere. Existing values are retained when the panel collapses. Pain is optional, with a meaningful difference between zero and unrated. Users can edit past dates, and local save and pending sync are reflected in the UI.
4. **Insights became less dense.** Home rotates 18 sourced Daily Insight tips across period comfort, cycle basics, premenstrual symptoms, nutrition and tracking. The Insights tab leads with a supported observation or tracking summary. Detailed charts, coverage, pain breakdown and symptom heatmap live under Charts & pattern details. Same-day pain comparisons align compatible day ranges in adjacent cycles. Synced findings use readable names and a compact evidence line. The information sheet exposes date range, confidence, coverage and assumptions.
5. **The report and heatmap needed a remote read path.** A demo account had server-side log evidence with an empty local log store. The new range fetch uses `GET /api/v1/logs` to populate Drift. Refresh preserves pending and conflicted local rows and can use cached data offline. The report pulls records for the selected inclusive date range before rendering, and preview and sharing use the same filtered content. Cycle-day labels now use mapped replacement after literal Dart regex backreferences surfaced as dollar signs in a fallback title.

## Care and wearable sessions

- **Care** uses authenticated conversation handling, intent and red-flag rules, scoped personal context, pattern evidence and curated guidance. An LLM API produces a response where configured, with deterministic fallback and structured actions. Urgent guidance stays visible through the active chat. Calendar, History and the period-start confirmation each have their own navigation path.
- **Privacy** separates active-chat processing from saved-record personalization. A user can share selected categories such as cycles, daily logs, preferences and device history. Empty selection and pending revocation cannot silently grant sharing. Preferences can shape summaries when eligible. Guest tracking, account adoption, export and deletion have their own paths. Account deletion requires correctly configured backend credentials and database cascades.
- **Device controls** discover and remember the wearable, start heat and vibration separately or together, and offer Stop heat, Stop vibration and Stop both with firmware v7. The Android foreground service maintains BLE renewals for an ongoing session and exposes Stop in the notification. A compatibility path gives older firmware a shared Stop where independent commands are unavailable. USB diagnostics and legacy bench controls are outside the demo UI.
- **Session tracking** starts from the first confirmed active BLE status. The elapsed display updates each second while visible and recomputes from the session start after navigation or wake. A vibration pattern pause and adding or stopping one output leave an overlapping session running. The last output ending finalizes the review. Confirmed settings accumulate within that session, and the newest review appears first.
- **Session persistence** uses one explicit Save session action. Helpful feedback and before/after pain scores are optional. Yes, No and no answer are distinct, as are zero and missing pain. The authenticated therapy endpoint persists the session. A successful request refreshes Therapy history, a failed request retains the review, and Discard sends no record. The API records observations of hardware that already ran. The recommendation service and Care do not directly operate BLE.
- **Care history deployment** at handoff is split. Core commit `ff176e7` allows consented read-only device-history evidence while hardware recommendations remain gated. That change was tested locally. The demo handoff reported it had yet to deploy to Render. The live device-topic validation message can therefore still appear. Keep the consent boundary and actuator gate when developing this feature.

## Verify and build for the demo

Use the focused Flutter coverage for timer and session tracking, session review, BLE controls, demo readiness, Insights, report and Device. The integrated handoff reported **35 focused Flutter tests passing** and static analysis with **zero errors and warnings**. An independent rerun passed the **8 tests** in wearable tracking and demo readiness. Hydrogen reported three live demo-account API saves for Yes, No and no feedback, each persisting once across fresh sign-in. The full physical BLE-to-review-to-save sequence still needs to be checked on the wearable.

Build an Android release with all three public runtime settings described in the [release instructions](../README.md#7-production-releases). A release built with only `API_BASE_URL` can compile and install but land on the missing-connection-settings screen. Verify the APK signature, release manifest and packaged configuration before installing. The corrected APK contained the demo settings and session UI, installed in place, and Android confirmed launch. The checkout signs demo releases with its local debug key. Production distribution needs its own signing setup.

Keep demo fixtures scoped to the existing synthetic account. Use normal sign-in and sync, confirm an in-range heatmap and report, then check Therapy history. The demo used short sessions with Low 36 °C, Mid 38 °C and High 41 °C targets. Public or production credentials, user records and the hardware PIN stay outside handoff files.

## Research record and next work

The paper evaluates three synthetic walk-forward cycle scenarios and a synthetic urgent-rule probe. It records preliminary off-body actuator observations separately. Synthetic forecast errors, Care test messages and seeded demo sessions are never substitutes for clinical, safety or human-subject outcomes.

- Add production-signed release automation that verifies runtime configuration before publishing.
- Verify full account sync and report export on a fresh install, and confirm session recording through physical BLE and the live API.
- Provide durable pending session reviews and retry-safe session writes if offline wearable history is expanded.
- Improve Care's evidence and triage coverage, deploy consent-aware history after review, and evaluate recommendations using appropriate consent and validation.
- Expand forecast evaluation with longitudinal evidence and compare against simple baselines, especially when cycle timing changes persistently.

### Repository milestones

The demo fixes are in mobile `8b08e40` and `ebafa0f`, Core `ff176e7`, and mobile `0184ec2` and `fcb5984` for day labels and session timing. The mobile layout revert `8dadd29` restored the approved per-section Stop controls after an older firmware installation explained the original missing buttons.
