# Changelog

## 0.5.0 — follow-up dates and the Due focus filter (staged, not yet released)
- Optional `followup_at` (`YYYY-MM-DD`) on each record. Old records and data files work unchanged; there is no migration.
- New `followup` action in `save.php` (and a date field on the lead page). Strict validation with `DateTime::createFromFormat`: `2026-02-30` and other impossible dates get HTTP 400; `""` or `null` clears. Same CSRF check and demo-mode limits as every other save.
- Card badges: red **Overdue · Dec 9**, amber **Due today**, grey **Follow-up · Dec 14**, or a quiet **+ Follow-up** button. Tapping one opens a bottom sheet with **Tomorrow**, **+3 days**, **Next Mon**, **Clear** and a native date field. The badge and the Due count update without a reload.
- **Due** pill in the top bar (count, red glow while something is overdue, `aria-pressed`): shows only overdue and due-today cards in every column, with filtered column counts. Remembered per browser; works with the column pills and drag and drop.
- Dates use the server's `timezone`, sent to the page as `window.CRM_TODAY`.
- `tools/seed_demo.php` (and so the nightly `reset_demo.php`) dates the demo follow-ups from today: overdue (-2 and -1 days), due today, upcoming (+2 and +5 days).
- New files: `src/followup.php`, `public/assets/followup.js`, `tests/followup_unit_test.php`, `tests/followup_presets_test.js`. The smoke test now also covers the follow-up API, board markup and the demo.

## 0.4.0 — column toggles and drag and drop
- Top pill bar is back (stage name, colored dot, count, plus All). Each pill shows or hides its column; visible columns expand to fill the width; the choice is remembered per browser (localStorage); at least one column always stays.
- Drag and drop cards between columns with Pointer Events (mouse, pen, touch with a short press-and-hold). Drop target is highlighted. Same CSRF-protected stage change as the dropdown, which still works.

## 0.3.0 — colored columns
- The board is now always one colored column per stage (the tab view is gone). iPad landscape shows every column side by side with compact cards; iPhone scrolls sideways with snap and sticky colored headers. Header text color is chosen automatically for contrast. Per-stage colors in config; `layout` option removed. Board scroll position is kept after a change.

## 0.2.0 — public demo mode
- `demo_mode` (off by default): "Try the demo" sign-in without a password, a banner, and limits for demo visitors (record count, text length, rate limits). Admin login unchanged. Twilio is forced off.
- `tools/reset_demo.php` restores the seeded demo data (for a nightly cron); it refuses to run unless demo mode is on.
- Read-only admin Status page (`admin.php`) that demo visitors cannot open.
- Uploads are rejected. Smoke test no longer uses pipefail (it caused random failures) and now covers demo off and demo on, including escaping of hostile input.
- Scrub check allows the public demo host.

## 0.1.0 — first public version
- Board with config-driven stages: tabs layout (`care-placement`) or columns layout (`rainbow-sales`, with Won/Lost).
- Urgent flag, next-step note on each card, lead page with contacts and timeline.
- Inbox for texts and voicemails from unknown numbers (attach, or create a new record).
- Optional Twilio webhooks with signature checks.
- Login, CSRF tokens, data outside the web root.
- Tools: password hash, demo seed, backup with SHA-256, scrub check. End-to-end smoke test.
