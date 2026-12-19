# CLAUDE.md — SameDay (MDC driver runs)

Working title: **SameDay** — same-day service is what the shops promise, and the runs go out on the same day each week.

Driver run sheets for Master Dry Cleaners. A phone app where a driver opens their run
for the day and ticks stops off, and an admin site where the office maintains drivers,
customers, vans and the weekly pattern.

Owner: David Hudson. He is not a coder — explain outcomes and cost, not mechanics.
Australian spelling throughout. Full scope lives in the plan at
`C:\Users\David\.claude\plans\we-re-looking-to-create-async-summit.md`.

---

## Moved into the Hangr database (12 Dec 2026)

SameDay no longer has its own Supabase project. Its tables and functions live in the
**Hangr database** (project `hangr-ops`, `pswvmkrtnantiwjoexyq`) in their own schema,
**`sameday`**, exposed through the Data API. Every call sends `Accept-Profile` /
`Content-Profile: sameday` (`PROFILE` in `assets/config.js`). The old project
`gfvybedbfeguhizzgrow` was locked read-only at the switch and is kept, paused later, as a fallback.

- **Office logins are Hangr logins**: the same email, password and authenticator code as
  Hangr Ops. `is_admin`, `is_staff`, `can_count` and `my_access` require `app.mfa_ok()`
  (code within 7 days); `my_access` returns `mfa_needed` and `admin.js` shows the code or
  first-time QR set-up, then reloads. There is no sign-up any more (Hangr has sign-ups off):
  a new office person is invited in Hangr Ops, plus a `sameday.invites` row; the
  `sameday_grant_on_confirm` trigger on `auth.users` gives the access when they confirm.
- **Drivers and plant staff are unchanged**: name + PIN, same tables, same tokens (sessions
  were copied, so nobody had to sign in again).
- **factory@ is retired.** Plant staff open Counts from the checklist (`admin/counts.html?crew=1`)
  with their own PIN; `crew_counts_*` functions stamp each count with their name. Reopening a
  finished week is office only.
- **The evening report** calls `report_call(key, fn, args)` with the GitHub secret
  `SAMEDAY_REPORT_KEY` (the database keeps only its sha256 in `sameday.report_keys`), not a
  service key. `SUPABASE_SERVICE_KEY` is no longer used.
- **Migrations** for the sameday schema are in the hangr-ops repo (0077 onwards). The files
  0001-0025 here are the history of the old project.
- Read policies here still call `is_admin(business_id)` per row; fine at SameDay's size.

## Where it's up to

**Live at https://sameday.hangr.au/** (drivers) and
**/admin/** (office).

**Driver side — built and tested end to end** against the live database: name
picker, four-digit PIN with lockout, the once-a-day van check (van, odometer,
checklist), and the run screen with Done / Issue / undo, an offline outbox and
finish-run.

**Admin side — five screens, query shapes validated, interactions untested.**
Today's board, Runs (create a run, Mon–Sat grid, drag customers between days),
Customers (search, edit, read-only "appears on"), Drivers (add, PIN set/reset,
lockout clear, sign out devices) and Vans (register plus "Who was driving?").

Every PostgREST query shape has been checked against the live API and every
table join resolves. What has **not** been exercised is the interaction layer —
drag-and-drop reordering, the add-stop modal, PIN setting — because they need a
signed-in session. Expect rough edges there first.

**Adding an office user:** access is by **invitation**, not by email domain
(migration 0012). The address goes on the `invites` list first, with the level
it gets; then they sign up at `/admin/` with that same address. The
`grant_admin_on_confirm` trigger reads the invite and grants the level, but
only once the address is CONFIRMED. Any address works — Jess is on a hotmail
one. Without an invite a signup gets an auth account and nothing else: no
`admins` row, and every RLS policy runs through `admins`, so no data at all.

The `@hudsongroup.com.au` rule survives in one place only: the very first
account ever created is let in as owner, so there is somebody who can write the
first invite. That has already happened, so it will never fire again.

```sql
insert into public.invites (business_id, email, role, full_name)
select id, 'them@example.com', 'admin', 'Their Name'
  from public.businesses where slug = 'mdc';
```
Roles are `owner`, `admin` and `staff`. If they signed up before you invited
them, run `select apply_invite('them@example.com');` afterwards to grant it.
There is no screen for any of this yet — it is SQL through the Supabase MCP.

> **Confirmation emails do not arrive.** No SMTP is configured, and Supabase's
> built-in mailer is rate-limited to a handful of messages and routinely drops
> them. Signup succeeds and then the person is stuck. Until SMTP is set up,
> confirm each new office user by hand:
> ```sql
> update auth.users set email_confirmed_at = now()
>  where email = 'them@example.com' and email_confirmed_at is null;
> ```
> The trigger fires on that update and grants admin. Fine for two or three
> people; configure SMTP before it is more.

**Drivers never use email or passwords.** Name plus a four-digit PIN, through
the driver RPCs. The invite list only ever affects office logins and cannot
lock a driver out.

**Migrations 0005 and 0006 were applied through the Supabase MCP.** The .sql
files record the schema changes, but several function bodies (driver_login,
driver_today, driver_mark_loaded, admin_create_driver, list_drivers_for_picker)
live only in the database and in git history. Before any fresh deploy, dump the
current function definitions rather than trusting the migration files alone.

**Still to build:** nothing from the original scope. Reports are done — the
Reports screen covers a date range (stop-level CSV export, completion by driver,
customers with repeated issues) and the Daily report covers one day and is
emailed out each evening.

The four drivers are **Kemu, Keith, Binod and Darren**, on the runs Van,
Werribee, Truck and Darren's Van. All four were issued real PINs on 11 Sep 2026
and the placeholders are gone.

**A PIN cannot be read back — only reset.** It is stored as a bcrypt hash, so
nobody, David included, can look up what a driver's PIN currently is. Reset it
from the Drivers page, or `admin_set_driver_pin(driver_id, '1234')`, which also
clears any lockout **and signs that driver's devices out** — a reset assumes a
lost phone, so a driver mid-run will be logged out and needs the new PIN before
their next one. Never write a live PIN into this repo; it is public.

No mobile numbers are on file for any driver, so the house convention (last four
digits of the mobile) cannot be applied until `drivers.phone` is populated.

## The real customer list is loaded

Migrations 0013–0015 load the November 2023 run sheets: **83 customers** and a
**Mon–Sat pattern of about 180 template stops** across the four runs. The two
source spreadsheets are in `data/`, and `data/build_nov23_import.py` is the
one-off desk tool that turned them into 0013 and 0014 — change the sheet or the
tool and regenerate; do not hand-edit those two files.

`customers.external_ref` is the join back to the sheet: `NOV23-nnn` is the line
number in `data/nov23-all-records.csv`, `C-nnn` came off Kemu's Thursday sheet,
`MDC-*` are the shops. Re-importing matches on that ref, so it updates rather
than duplicates.

**Two things the sheets never recorded, and which the office still has to fix:**

- **Which driver does which customer.** Split by suburb — the west on Kemu's
  van, the city and inner east and south on Darren's, Werribee and Wyndham on
  Keith's, Geelong on the truck. Geography only; the sheet says nothing about
  it. The Runs screen has no move-between-runs, so correcting one is a remove
  and an add.
- **The order of stops within a day.** Alphabetical, because the master sheet
  is. The exception is Kemu's Thursday, whose real running order came off his
  own sheet — that one is right, and 0015 restored it after the import
  flattened it.

Watch for `admin_remove_route_stop`: it retires a stop by setting
`active_to`, and Kemu's whole Thursday had been retired that way (every row
`active_to = active_from = 2026-08-24`) before the import ran. A run that looks
empty to `ensure_run_day()` may not be empty in the admin grid — check
`active_to is null` before concluding a day has no pattern.

## The odometer can be overridden

The pre-start check used to refuse any reading below the last one on file, or
more than 1500km above it, with no way past — which stranded a driver standing
at the van looking at the real number. It happens on a van swap, and after any
earlier reading that went in wrong, because every reading since then is "below
the last one".

It now asks instead of refusing. The phone shows what they typed next to what
is on file, and if they say the dash is right the reading is taken, the van's
odometer moves to it, and the log keeps both numbers
(`vehicle_logs.odometer_overridden` and `odometer_prev`, migration 0018). An
override is never silent — it appears on that evening's report under "needs
someone to do something", with both figures, and on the Vans page.

Underneath: an out-of-range reading comes back as **SQLSTATE P0002** rather
than P0001, which is how the app tells a question from a real error;
`p_override => true` on `driver_start_vehicle_log` takes it. The one thing
still refused outright is a reading outside 0 to 2,000,000 km, which is not a
van, it is a typo.

`run.html?date=YYYY-MM-DD` opens another day and skips the van gate. Used for a
late run finishing after midnight, and for checking a day from the office.

## The daily report

Every evening an email goes to whoever is on the `report_recipients` list —
David and Annalise to start with — saying how the day went: delivered, issues,
what nobody got to, every message the office sent and whether the driver opened
it, the van checks, and a short list of things somebody has to do something
about. The same report is on screen at **/admin/daily.html**, with a date picker
and a Copy-as-text button for pasting into WhatsApp.

Three pieces, and only three:

- **`daily_report(slug, date)`** (migration 0016) does all of the work and
  returns one jsonb blob. The screen and the email both call it, so they cannot
  disagree. It is read-only — it decides nothing and writes nothing, which is
  what makes it safe to run unattended.
- **`scripts/daily-report.mjs`** turns that blob into an email and posts it to
  Resend. Plain Node, no packages, nothing to install. Change the wording of the
  email here.
- **`.github/workflows/daily-report.yml`** makes **six attempts** across the
  evening, Monday to Saturday, half an hour apart from 07:52 UTC to 10:22 UTC.
  Whichever one actually gets a runner sends the report; the rest find the day
  already done and stop.

**GitHub's scheduler is not punctual, and the report is built around that.**
The first scheduled report was due at 7pm Monday and fired at 1:38am Tuesday —
six and a half hours late — and reported an empty Tuesday, because it had asked
for "today" and today had ticked over. Delays like that cannot be prevented;
GitHub queues scheduled work and runs it when it has room. Two things fix the
consequences, and both live in the script:

- **Which day it covers.** `serviceDate()` works it out from the Melbourne
  clock, and a run before midday is treated as a late report for the day
  before. So a delayed report is still the right day's report.
- **Whether this attempt sends.** `tooEarly()` holds off any attempt that lands
  in the afternoon before 6:50pm Melbourne, so the early attempts only exist as
  cover for a delayed one. Nothing before midday is ever held off — late beats
  never. This is also why the clock change needs no attention: the script reads
  the local time itself.

Six attempts would mean six emails, so **the database hands the right to send
one day's report to exactly one of them** — `claim_report_send()` and
`mark_report_sent()`, migration 0019, backed by a `report_sends` row per day.
An attempt that claims the day and then dies goes stale after ten minutes and
the next one picks it up, so the failure mode is "try again", not "stay
silent". All six would have to be delayed together for the report to be late,
which turns a six-hour miss into a thirty-minute one.

An explicit date always wins over all of it — that is a person asking for that
day again, so it ignores both the clock and the once-a-day guard.

`node scripts/daily-report.test.mjs` checks both rules against twenty-two fire
times, the real 1:38am failure and the night the clocks change among them.
No packages, no runner — it is plain Node, like everything else here.

**This is the one scheduled job in the project.** Rule "no cron" was about run
generation — runs still build themselves the moment somebody opens the app, and
nothing about the report changes that. An email that arrives at a set time has
to be fired by something, and a GitHub Action is the cheapest thing that does
it: no Edge Function, no pg_cron, no extra hosting, no build step, and the run
history is visible in the repo's Actions tab.

**To send a day by hand** (or re-send one): Actions → Daily run report → Run
workflow, and put a date in. Leave it blank for today. Tick "dry run" to see
what it would say without sending it.

**Two repository secrets make it work**, under Settings → Secrets and variables
→ Actions. Neither is ever written into the repo, which is public:

| Secret | Where it comes from |
| --- | --- |
| `SAMEDAY_REPORT_KEY` | `.env` in the AIOS workspace; the database stores only its sha256 |
| `RESEND_API_KEY` | resend.com → API keys, sending permission only |

The from-address defaults to `noreply@hangr.au`. It started as `sameday@`, and
the first two reports were accepted by Microsoft and then vanished -- not the
inbox, not Junk, not any folder, and **not quarantine either**, which was
checked. Switching to `noreply@` fixed it immediately.

What it actually was: something files bulk-looking mail straight into Deleted
Items. On that day four promotional emails landed there, along with an older
`letters@hangr.au` test from August, while the inbox had nothing newer. David
runs Fyxer AI on Outlook, which sorts mail after delivery; a daily no-reply
HTML email is exactly the shape it treats as marketing. `noreply@` got through
because it had already delivered to that mailbox before.

**If a report goes missing, look in Deleted Items**, not Junk and not
quarantine. The durable fixes are `hangr.au` on the Outlook safe-senders list,
and eventually sending from a domain the office already trusts.

To send as Master Dry Cleaners, verify that domain in Resend and set a
repository **variable** (not a secret) called `REPORT_FROM`, e.g.
`SameDay <runs@masterdrycleaners.com.au>`. Mail from a domain the office already
recognises is the real fix; `hangr.au` is a stopgap.

**Adding or removing a recipient** is one line of SQL, the same as invites —
there is no screen for it:

```sql
insert into public.report_recipients (business_id, email, full_name)
select id, 'them@example.com', 'Their Name'
  from public.businesses where slug = 'mdc';

update public.report_recipients set is_active = false
 where lower(email) = 'them@example.com';
```

Set `is_active = false` rather than deleting, so it stays obvious later that
somebody used to be on the list.

## Counts (added 4 Nov 2026)

`/admin/counts.html`, open to staff as well as admins. A tally sheet for the
commercial customers billed by the piece (aprons, tablecloths, uniforms):
staff type each day's count per item, and from Friday press **Week finished**,
which locks the week. Pacific Meats is on the same sheet but billed monthly.
Migration 0020 has the tables (`count_accounts`, `count_items`,
`count_entries`, `count_weeks`) and the customer and item list.

The app holds **no prices and knows nothing about invoices**. Invoicing
happens outside this repo, which reads finished weeks through
`counts_export(key, from, to)` and stamps them with `counts_mark_collected`.
After that a week cannot be reopened here. The key is checked against
`count_export_keys`, which stores only `sha256(key)`; the plain key never
goes in this repo. Account and item `slug`s are what the outside reader
matches on, so never rename one: add a new item and set `is_active = false`
on the old. Adding a customer or item is an insert, no screen.

**Factory login (0021).** A fourth access level, `factory`, for the shared
plant tablet: it sees the Counts screen and nothing else. `is_staff()` now
means owner/admin/staff only, which is what shuts factory out of every other
table; the counts tables and functions use `can_count()` instead. The tablet
asks for a first name once and every count is stamped "Factory (Sam)". The
invite is `factory@hudsongroup.com.au`; that address receives nothing, it only
has to be typed at sign-up, then confirmed by hand like any other login.

## Cleaning and maintenance (added 4 Dec 2026)

Plant staff get a checklist of cleaning and maintenance jobs for the areas they
are rostered to, on **/clean.html** (phone or plant tablet). The office runs it
from **/admin/cleaning.html**: Today, Roster, Jobs and areas, Equipment and
maintenance, Staff and PINs. Migrations 0022 (schema and functions) and 0023
(the starting list: 11 areas, 10 pieces of equipment, 94 staff jobs, 13
service-provider jobs, all general duties to be narrowed down on screen).

- **Staff sign in like drivers but are not drivers.** Name plus four-digit PIN,
  separate `crew`, `crew_sessions`, `crew_login_attempts` tables and `crew_*`
  RPCs, so nothing here touches the run app. A driver who also cleans is added
  as crew too. Adding people and setting PINs is owner/admin only
  (`admin_create_crew`, `admin_set_crew_pin`, `admin_update_crew`). The staff
  page has a "Shared tablet" tick box that signs out after 5 quiet minutes.
- **Crew preloaded from Employment Hero (4 Dec 2026, migration 0024).** 30 plant
  staff (front desk, dispatch, dry cleaning, pressing, shirts, laundry, juniors,
  restoration, production manager) loaded with `eh_employee_id`, `team` and a
  random PIN each. The PIN list is NOT in this repo: it lives in the AIOS
  workspace at `outputs/mdc-runs-crew/plant-crew-pins.csv`. Never commit PINs.
- **Periods are calendar periods.** A job is done once per day / Mon-Sun week /
  calendar month / quarter / half-year (Jan-Jun, Jul-Dec) / year. One row in
  `clean_checks` per (task, period start), so "is it done" is one lookup.
  Daily jobs show on their `weekdays` (default Mon-Fri, front shop Mon-Sat);
  weekly from `due_weekday` to Sunday; monthly from `due_day`.
- **Roster** (`clean_roster`): a person per area per week or per month. A week
  entry beats a month entry, and a single-job entry (task_id set, e.g. bins on
  a rotation) beats the area entry. Written only through `clean_roster_set`.
- **Staff jobs vs provider jobs** (`clean_tasks.done_by`). Provider jobs never
  appear on a staff checklist; the office records each visit on the Equipment
  tab (`clean_office_check`, with the date the provider came). Equipment tab
  prints a schedule per service provider (browser print to PDF) and exports CSV.
- **Problems** a staff member reports stay on the office Today tab until
  someone presses Sorted (`clean_resolve`).
- Jobs, areas and equipment are never deleted, only `is_active = false`, so
  history stays. The factory login cannot see any of it (`is_staff()`).
- Staff link: https://sameday.hangr.au/clean.html (also linked
  at the foot of the driver sign-in page).

## Scope — this project only

This repo is standalone. It has nothing to do with DrapesQuotePro, Fergus,
Xero, Employment Hero, Deputy, or the wider Hudson Group AIOS workspace, and it
must not grow dependencies on any of them. If a session starts pulling in
portfolio context, it is running from the wrong folder — the working directory
should be this repo, not `Desktop\AIOS`.

## Stack

Static HTML/CSS/vanilla JS on GitHub Pages, Supabase behind it. **No npm, no framework,
no build step, no bundler, no Edge Functions, no cron.** `supabase-js` loads as an ES
module from the jsDelivr CDN. Every part added is a part David has to describe accurately
to Claude in eight months when something breaks.

- Supabase: the Hangr database `pswvmkrtnantiwjoexyq` (`hangr-ops`), schema `sameday`, since 12 Dec 2026.
  Before that its own project `gfvybedbfeguhizzgrow` (`mdc-runs`), now the locked fallback.
- Organisation: `hudson-budget` (Pro). ~$10/month for this project's compute.
- **Do not reuse the DrapesQuotePro project** (`kspezkqanaqrhbirqmlc`). Separate blast
  radius, separate anon key, and MDC is under contract to sell — this data may need to
  transfer or be severed independently around November 2026.

---

## The five hard rules

**1. Never hard-delete a template-sourced `run_stop`.**
Removal is `status = 'skipped'` with a reason. A delete lets the next `ensure_run_day()`
resurrect the row and send a driver to a cancelled stop. Enforced by the
`run_stops_no_hard_delete` trigger, not just convention. The escape hatch for genuine
cascades is `set_config('app.allow_run_stop_delete','on',true)` inside the transaction.

**2. `run_stops` reads live while pending, freezes on completion.**
A pending stop renders from the `customers` row joined live, so an edit made at 9am
reaches the driver at 10am. The snapshot columns (`customer_name`, `address_line`,
`suburb`, `phone`, `contact_name`, `standing_order`, `access_notes`) are written **at the
moment the stop is marked done or issue** — never at generation. Completed stops then
render from the frozen copy and never change again.

**3. `service_role` never leaves the machine.**
It must never appear in `assets/config.js`, any committed file, or any client code.
The repo is public. Grep for `service_role` before every deploy. The anon key is public
by design and that is fine — RLS and function grants are the security boundary.

**4. "Today" always comes from the business timezone.**
`(now() at time zone b.timezone)::date`. Never `current_date`, never the browser's UTC
date. A UTC-derived date is wrong in Melbourne from 10am to midnight during daylight
saving.

**5. Doubling up is a per-stop field update.**
`run_stops.assigned_driver_id` is nullable and falls back to `run_days.driver_id`. Never
re-parent rows between run days to reassign work.

---

## Architecture

Two layers, hard separated.

**Template** — `routes`, `route_stops`. The weekly pattern. Editing it changes future
runs and nothing already generated.

**Instance** — `run_days`, `run_stops`, `stop_events`. One materialised row per stop per
actual date. This is what drivers tick. Once generated it is independent of the template.

`ensure_run_day(route_id, service_date)` copies template → instance. It is `SECURITY
DEFINER`, idempotent, **additive only**, takes `pg_advisory_xact_lock` on route+date, and
is called on demand by `driver_today()` and the admin day view. No cron, no nightly job.

Every variation the office needs is an edit to the instance layer alone: public holiday
(`calendar_exceptions`), driver away (`run_days.driver_id`), stops split across two
drivers (`run_stops.assigned_driver_id`), extra stop today (`origin = 'adhoc'`).

### Things the real data forced

- **`route_stops.visit_no`** is in the unique key. Albert Park store is visited twice on
  one Thursday — early, and again at 4.30. Real second visits exist.
- **`frequency`** is not just weekly. `fortnightly` (anchored), `monthly_nth`, and
  `on_call`. On-call stops **never generate**; they are inserted from the day editor with
  `origin = 'adhoc'`.
- **Markers** are a `kind` column, not a table: `customer`, `depot`, `target`, `break`,
  `note`. Non-customer kinds carry `label` and no `customer_id`. Markers with
  `tickable = false` are excluded from the pending count so they can never block
  `driver_finish_run`.

---

## Security model

The repo is public and the anon key is published. RLS plus function grants are the
entire boundary.

- RLS on every table. Admin-only policies via `is_admin(business_id)`.
- `REVOKE ALL ... FROM anon` on all tables and sequences, plus
  `ALTER DEFAULT PRIVILEGES ... REVOKE`, so RLS is the second line and not the first.
- `drivers.pin_hash` and `driver_sessions` are additionally revoked from `authenticated`.
  The admin UI reads drivers through a view that excludes the hash.
- Drivers reach data **only** through `SECURITY DEFINER` RPCs, each with
  `SET search_path = public, pg_temp`, each granted to `anon` explicitly after
  `REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM anon, public`.
- PINs: bcrypt cost 10 via `crypt()`. Five failures in 15 minutes sets `locked_until`.
- Sessions: 32 random bytes, base64url, returned once. The database stores only
  `sha256(token)`. Tokens travel in POST bodies, never query strings.

Run Supabase's security advisor after every DDL change and clear findings before moving on.

---

## Conventions

- Migrations are numbered and live in `supabase/migrations/`. Never edit an applied one —
  add a new file.
- All timestamps `timestamptz`. All ids `uuid` / `gen_random_uuid()`.
- `business_id` on every table and in every unique index. The schema is multi-business
  from day one so Dr Drapes and Wheelie can be added without a rebuild.
- `seq` spaced by 10 on insert.
- Bump `BUILD` in `assets/config.js` on every deploy — the service worker caches by it,
  and a stale cached version is the classic failure of this hosting setup.
- `marked_at` comes from the device, `recorded_at` from the server, clamped server-side
  to `[now() - 36h, now() + 5m]`.

## Deploy

Commit and push to `main`. GitHub Pages serves from the repo root. Never hand files back
for someone to upload manually.

## Chemical register and the Hangr SDS library (18 Dec 2026)
Owners and admins see a tick box on the register: "Email owners and admins on the 2nd of each month when Hangr has updated a sheet" (`sameday.sds_email_set`, off by default; 19 Dec 2026). Plant > Stock and orders > Items flags chemicals not on the register and adds one from the library (`stock_item_add_to_register`).
`admin/chemicals.html` loads from `v_chemicals`. Rows linked to the Hangr SDS library (`product_id`) show "Hangr library"; their hazards, PPE, first aid, DG details and sheet are read-only (a database trigger keeps them equal to Hangr's approved sheet), with "Not right? Tell Hangr" (`sds_tell_hangr`) and "Stop following the library" (`chemical_unlink`, reason required). **Add from library** searches `sds_library` and adds ticked products (`chemical_add_from_library`). An **Updated safety data sheets** banner lists `chemical_notices`; **Staff told** calls `chemicals_mark_seen`. A sheet uploaded on a row not in the library is kept on that row and, unless unticked, also sent to Hangr to check (Edge Function `sds-library` action `submit`, private bucket). SDS to chase lists only rows we look after ourselves, plus "Hangr is getting these" from `sds_status`. Detail in the hangr-ops CLAUDE.md, SDS library section.

Training guide: "The chemical register and the Hangr SDS library" (draft, in Ops Training and TrainingDay), source and screenshot script in the AIOS workspace `outputs/hangr-guides/sameday-chemicals/`. Update it when the register, the stock item dialog or TrainingDay's chemicals card changes.
