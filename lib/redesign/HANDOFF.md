# Oruv redesign: handoff notes

Last updated: 2026-12-16. Nothing here is committed yet.

## What this is
A Waterllama-style redesign of Oruv (an app **blocker**, not an activity logger), built as real Flutter
code in `lib/redesign/`, tested through a separate **web preview** with mock data. The existing app
screens and `lib/main.dart` are untouched.

## Run the preview
```bash
flutter build web -t lib/redesign/preview_main.dart -o /private/tmp/claude-501/s/382510283889/scratchpad/preview_web --release --no-tree-shake-icons --pwa-strategy=none
```
Served on http://localhost:8643 by the `oruv-redesign-preview` entry in `.claude/launch.json`
(python http.server). If the scratchpad folder is gone, build to any folder outside `Documents`
and point launch.json at it (macOS blocks running scripts from inside Documents).
The left panel has "Jump to" buttons for every screen and "Simulate" buttons (open a blocked app,
fast-forward 10 min).

## Files
- `theme.dart`: colors (`OC`), `oText()`, `fmtMin()`
- `mascot.dart`: Oru, drawn in code (poses, faces, liquid fill layers, `highlight` band)
- `state.dart`: `OruvState.i` singleton. Shields (unique colors from `shieldPalette`), sessions,
  block logs, urges per app, challenges, settings, sample data (`loadSample`, `loadActive`)
- `widgets.dart`: shared motion helpers (Pressable, Enter, Confetti, waveRoute, RollText, ...)
- `shield_widgets.dart`: home stage (orbiting apps, ring, tap-Oru bubble), HoldButton,
  start-shield sheet, Segments, OSwitch, blocked-app screen
- `app_picker.dart`: app picker sheet, AppStack
- `home.dart`: home page and celebration page
- `home_sections.dart`: stats cards, scheduled shield cards, create-shield sheet
- `challenges.dart`: 10-day challenge cards and detail page
- `settings.dart`: settings page
- `onboarding/intro_pages.dart`: splash, "Your first shield", Smart Shields + permission
- `onboarding/goal_pages.dart`: goal, feel your best, analyzing, save progress
- `preview_main.dart`: web preview shell

## Key decisions (from the user's feedback)
- Home is blocking-first. Each block of time belongs to a **shield**, and each shield has its own color
  on Oru. New shields can only pick unused colors. Tap Oru to see a band's shield and time.
- Coloring by app was dropped: overlapping blocked time, and iOS may not expose app identity.
- Removed by request: blocklist card on home, "Today's tips", text under the countdown,
  "Tap Oru…" hint, the old focus-time logging card.
- Strict mode: can add apps mid-shield, can't remove; no breaks; 3-second hold to end.
- Edit apps mid-shield: tap the green "Shield on" pill at the top of home.
- Settings: "Your shields" section removed. The user rejected a colorful version (gradient icon tiles,
  colored sections, emoji stat chips) as looking AI-generated and sloppy. Current style is deliberately
  quiet: white cards, plain outline icons in one neutral color, one blue accent, short subtitles,
  iOS-style "On/Off" status. Keep it restrained.

## Live app (wired 2026-12-16)
`lib/main.dart` now opens the redesign (`app_root.dart`); the old screens in `lib/components` are
no longer used. Sign-in is required (user's choice): Apple, Google or email on "Save progress".
- Database: Supabase **oruv-uat**. `.env` == `.env.uat`; `.env.prod` is prod (`oruv`). Migrations in
  `supabase/migrations/` (base schema + `..._redesign_shields.sql`), applied to UAT with
  `supabase db query --linked -f <file>` (folder is linked to oruv-uat). Not applied to prod.
  Tables: shields, shield_sessions, urges, challenge_runs, challenge_days; profile has goal + settings.
- Native: `ios/Shared/OruvShieldCore.swift` (copy into targets with `ios/Shared/sync_core.sh`) holds
  the blocking rules; one FamilyActivitySelection + named ManagedSettingsStore per shield;
  `reconcile()` decides what's blocked. `Runner/OruvShieldEngine.swift` = `oruv/shields` channel,
  Apple picker sheet, `oruv/token_icon` view. Extensions rewritten on the same core. Legacy
  ScreenTimeManager is no longer started; first launch stops old monitors.
- Dart: `native/shield_engine.dart` (channel), `data/repo.dart` (Supabase), `state.dart`
  (`live` mode, `loadLive`, `_syncEvents` uploads urges + scheduled windows), `auth.dart`.
- Not built yet: notifications (before start / on end / daily summary), the screen-time card's real
  data, deleting shields from the UI, Google/Apple providers on the oruv-uat dashboard.

## Mocked in the web preview only
App tiles are stand-ins (the real app uses Apple's FamilyActivityPicker). The blocked screen
stands in for the iOS Shield extension. Sign-in, notifications and links are placeholders. Challenge
days complete through a "Preview: complete today" button.

## Not yet tested by hand
Hold-to-end and the break flow (they need a long press, which the browser tool can't do).

## Next
Waiting on the user's feedback on the latest round: first-shield onboarding, settings page,
the clearer Oru while a shield runs. Later: wire `lib/redesign` into the real app (`main.dart`),
replace mocks with Screen Time APIs.

## Round 2 fixes from phone testing (2026-12-16)
- Onboarding: Splash → NamePage (required) → PermissionsPage (Screen Time + notifications, `onboarding/setup_pages.dart`) → FirstFocus. FirstFocus shows real logos (SVG in `Apps`/`_Logos`) and "Choose your own apps" (picks into native selection `onboarding`, copied to the Quick shield after sign-up via `adoptOnboardingApps`).
- Home reflects running scheduled shields: `activeScheduled` / `guardShield` / `guardEnds` in state; pill, stage dome and main button use them. Home polls `checkWindows()` every 10s.
- Tapping a shield opens `showShieldEditor` (home_sections.dart): name, preset or custom start/end (Cupertino wheel), day toggles, apps (draft selection), strict, color, delete. Strict shields mid-window only allow adding apps.
- No colored glow on PillButton/cards; all-caps labels changed to sentence case.
- Native: `notifStatus` / `requestNotifs` on the `oruv/shields` channel. Notifications themselves are still not scheduled.

## Screen time page (2026-12-16)
Tapping home's Screen time card opens the Screen time page: Today (hourly) / This week (daily) switch,
total or daily average, chart, pickups / first pickup / notifications, Most used apps (time, bar, times
opened, "Show all"). "What stands out" and "By category" were removed at the user's request (may come back later).
On iPhone the page is fully native: `ShieldEngine.showScreenTime()` -> `showScreenTime` on the channel ->
`ScreenTimeScreen` (SwiftUI, full-screen) in `OruvShieldEngine.swift`, with the body drawn by the extension's
`OruvScreenTimeDetailReport.swift` (context `OruvScreenTimeDetail`). Both ranges load at open so the switch is instant.
It was a Flutter page with an embedded report at first, but scrolling was unreliable (Flutter has to pass each
touch to the platform view) and slow, so don't embed it again. `screen_time_page.dart` is now only the web
preview's stand-in (sample data) and the "allow Screen Time" note. App tokens can't leave the extension,
so "block this app" from this page isn't possible.

## Home performance with native views (2026-12-16)
Home lagged after the Screen time card got its native report. Rules now in place, keep them:
- Every UIHostingController used as a platform view sets `safeAreaRegions = []` (and the SwiftUI view
  `.ignoresSafeArea()`); otherwise scrolling past the notch / home bar re-lays it out every frame, and a
  report view then makes the extension redraw.
- No Flutter clip (ClipRRect, clipBehavior) around a native view: Flutter clips those with a mask redrawn
  every frame. Token icons are rounded natively (`radius` creation param); `_GradientCard` and `ShieldCard`
  clip only their background / mascot layer.
- Never paint Flutter content over a native view (each overlap is an extra layer every frame). App icon
  badges (lock, count) are drawn natively by `oruv/token_icon` (params `pad`, `size`, `locked`, `badge`);
  `AppStack` with real tokens is one `oruv/token_stack` view (icons, rings, "+N" chip).

## Colours (2026-12-16)
- `challengeColors` (orange, violet, green, indigo) belong to the 10-day challenges only. `shieldPalette`
  avoids them (blue, pink, sky, gold, rose, cyan, fuchsia, lime, brown, slate), and
  `clashesWithChallenges()` keeps generated colours clear too. `loadLive` recolours any saved shield that
  clashes and saves it.
- Screen time page uses home's card gradients: blue top card (total + chart, white bars), coral / amber /
  purple stat tiles, blue gradient bars. Keep the Swift report and the Flutter preview in step.

## Oru's fill (shares)
- `AppState.shares` / `fillShares()` decide each shield's slice of Oru's body, the Protected today bar and tap-to-identify. Past the goal, slices are split by time (they never push each other out), and any shield with time keeps at least 5%.
- In the filled silhouette Oru always shows both arms hanging (props sink into the fill and took an arm with them); held props only show in full colour.

## Gap fixes (2026-12-17)
After a competitor review (Opal, Brick; Waterllama for design):
- Onboarding's first shield is real: "Lock them" records `lockFirstShield(minutes)`; after sign-up
  `startPendingFirstShield()` (app_root `_enter`, preview `_previewGo`) starts the Quick shield, not strict,
  timed from the Lock tap. On the phone, Lock first requires the user's own picks ("Choose apps to lock").
  Apps aren't blocked between the Lock tap and sign-up.
- Shields with no apps can't be on: `activeScheduled` skips them, ShieldCard shows "Choose apps to turn it on",
  the switch opens the editor, the editor always requires apps, and starting a challenge asks for its shield's apps first.
- Settings: "Delete account" (`OruvAuth.deleteAccount` → `delete_user_account` RPC; redesign tables cascade).
  Footer says "Oruv" in the live app.
- Onboarding first shields (2026-12-17, replaced the short-lived "Your day" page): the question sheet is
  multi-select over `ShieldTemplate.all` (state.dart): Workday 9–5 Mon–Fri, Study time 8–10 PM Mon–Fri,
  Morning breather 7–9 AM daily, Wind down 10 PM–7 AM nightly, Family time 6–8 PM daily. None overlap.
  Each pick gets a setup step (start/end wheels, days, apps; on the phone apps must be picked, into native
  selection `onboarding_<key>`, and the next step reuses the previous picks). The "Try it now?" lock step was
  removed (2026-12-18); the Quick shield still gets the first shield's apps. Plans go to `starterPlans`; `createStarterShields()`
  makes them after sign-up (non-strict). Templates also back the preview's sample shields and the
  challenges' `shieldById` (Deep Work Builder now uses Workday).
- No overlapping schedules: `schedulesOverlap` / `weekSpans` / `OruvState.overlapping` (on or off shields
  both count; back-to-back is fine). Onboarding steps and the shield editor show a red note and refuse to
  save; a new shield in the editor starts in the first free preset.
- Still open from the review: daily
  time limits per app, Live Activity countdown, limited strict-mode exits (weekly pass), history view,
  shield notifications (before start / on end / daily summary).

## Challenge tracking (2026-12-18)
Challenges now keep score on their own (`challenge_tracking.dart`, tests in `test/challenge_tracking_test.dart`).
- Days are calendar days from `started_on` (day 1 = today unless today's stretch is already over).
  Each day is judged when its stretch ends; missed days stay in the 10 (grid shows "Missed").
- Rules: Mornings / Lights Out watch their shield's window. "Open for 1 minute" in it, or the shield off /
  without apps at any point, misses the day. Lights Out's window must cover 11 PM. Deep Work = 50 shielded
  minutes before noon (hand-started shields, or the Workday window while it stayed on). Detox = native
  DeviceActivity cap on the user's social apps (picked at start into selection `challenge_detox`):
  notification at 25 min, lock + `challenge_limit` event at 30, unlocks at midnight.
- `ChallengeMark`s (pass / on / off / focus / limit) are the record, kept in SharedPreferences per challenge.
  Results go to `challenge_days`.
- Native: `challenges.json` in the app group (`setChallenges`). ShieldAction posts a once-per-window nudge on
  "Open for 1 minute" and cancels that day's "day done" note; the shield screen adds "Day N of <challenge>."
  `setChallengeNotifs` replaces pending `oruv.ch.*` reminders (next 4 days); Dart reschedules on load/resume.
- Turning off a challenge's shield from home asks first. Settings has "Challenge reminders" (phone-only pref).
- iOS can't see general phone use, only the apps a shield or the detox covers.

## Native home on iPhone (2026-12-18)
Home lagged because of the native views embedded in the Flutter page (confirmed: a build with Flutter
placeholders instead scrolled smoothly). Home on the phone is now SwiftUI (`ios/Runner/OruvHome.swift`):
- `OruvRootViewController` is the window root: SwiftUI home at the bottom, the FlutterViewController on top
  with a transparent background. While home is the front route, Flutter's view ignores touches so they reach
  home; when a sheet or page opens, touches go back to Flutter and home's animations pause.
- Dart: `native/native_home.dart` sends a JSON snapshot over `oruv/home` (`update`, only when it changed),
  `front` (home route is current) and `hide`; native sends `action` with a name (`start`, `shieldToggle`, ...).
  `HomePage` keeps all the logic, sheets and toasts and renders a transparent Scaffold when `NativeHome.enabled`.
  The web preview still uses the Flutter home, so keep the two in step when changing home.
- Oru (`MascotPainter`), the dome, orbiting apps, cards and the hold button are ports of the Dart code.
  Native type is SF Rounded for now (Nunito isn't bundled in the app).
- To install on the phone, don't use `flutter install`: it uninstalls first and wipes the app's data.
