# PM-RAHAT Golden-Hour Matcher

An offline-first **Flutter (Android)**, **FastAPI (Vercel)**, and **PostgreSQL (Supabase)** prototype for emergency road-accident hospital routing, pre-arrival packet handshakes, cumulative ₹1.5L cashless wallet tracking, and eDAR/GRO accountability aligned with the PM-RAHAT workflow.

> **Demo & Statutory Notice:** All hospitals, coordinates (NH-16 Howrah corridor), HFR IDs, and `TMS2-DEMO` / `EDAR-DEMO` references in this repository are **simulated demo data**. Official PM-RAHAT Treatment IDs are generated only inside hospitals on NHA's TMS 2.0 portal, and reimbursement workflows depend on police eDAR verification. This project is a hackathon prototype and does **not** connect to live government APIs.

---

## 1. Theme and Problem

**Theme:** Emergency Care that Saves Crash Victims

Road-accident victims on highway and rural corridors often lose critical golden-hour minutes due to five practical bottlenecks before and during hospital admission:

* **Patchy mobile connectivity:** 4G/5G drop-offs along rural highway stretches break cloud-only hospital lookup apps right when a crash happens.
* **Wrong-facility routing & stale bed info:** Taking a critical trauma patient to a non-trauma PM-JAY clinic (e.g., dental/eye) or a hospital with stale, unverified bed availability triggers avoidable turn-aways and wasted transfers.
* **Manual desk friction at intake:** Re-entering crash coordinates, triage details, victim status, and police jurisdiction manually slows down emergency registration, especially for unconscious/no-ID victims.
* **Cross-hospital cashless balance tracking:** When a patient stabilizes at a smaller clinic and transfers to a higher trauma center, tracking the remaining balance under the cumulative **₹1,50,000 / 7-day** cap needs a shared ledger.
* **Verification delays & refusal accountability:** Reimbursement depends on timely police **eDAR** verification (24h non-life-threatening / 48h life-threatening window), and victims' families need a fast way to flag refusals or illegal advance-deposit demands to the District Grievance Redressal Officer (**GRO**).

---

## 2. Solution Overview

**PM-RAHAT Golden-Hour Matcher** turns an existing Android phone into an offline-capable dispatch, ER coordination, and oversight tool—with no extra hardware required and zero Supabase API keys shipped inside the APK.

### Who Uses It

| User Group | App Tab | What They Do |
| :--- | :--- | :--- |
| **Ambulance / First Responders / Good Samaritans** | `Field Match` | Capture crash GPS (or tap-to-pin map), triage severity, mechanism, unconscious/no-ID flag, and Rah-Veer helper status; get ranked trauma hospitals offline; generate QR pre-arrival packets + `< 160 char` SMS fallback payloads. |
| **Hospital ER & Admission Desks** | `ER Console` | Update live Trauma/ICU bed counts in one tap, trigger `Mark Full` rerouting, send verified readiness heartbeats, ingest pre-arrival packets (generating mock `TMS2-DEMO` / `EDAR-DEMO` IDs), and transfer patients while carrying forward the remaining ₹1.5L wallet. |
| **District Oversight / Police eDAR Desk / GRO** | `eDAR & GRO` | Monitor active cases, police-station mapping, and 24h/48h eDAR deadlines (`PENDING_POLICE`, `VERIFIED`, `TIMED_OUT`, `REJECTED`); log refusal/deposit-demand escalations with click-to-dial GRO numbers and automatic compliance-score penalties. |

### Key Features

* **Offline-First Golden-Hour Routing:** Bundles a seed hospital/police-station pack and caches the latest synced roster in `SharedPreferences`. Computes scores locally in Dart with zero mobile data using the exact same ranking formula as the backend.
* **Non-Trauma Filtering & 2-Stage Plans:** Automatically excludes `DENTAL_EYE` and `MATERNITY` facilities. For `LIFE_THREATENING` cases where every open full trauma center is more than 45 minutes away, switches from `DIRECT` to a **`TWO_STAGE` Stabilize & Refer Plan** (`PM_RAHAT_LITE` first, full trauma center pre-alerted as Leg 2).
* **Freshness-Decayed Bed Ranking:** Weights open bed counts by exponential decay so stale hospital feeds (`> 2h` old) lose priority against recently verified ER heartbeats.
* **QR Pre-Arrival Packet + 2G SMS Fallback:** Generates an offline JSON handshake token, displays a scannable QR code (`ErrorCorrectLevel.M`), builds a compact `< 160 char` `RAHAT1|...` SMS payload for zero-data corridors, and queues tokens offline for automatic upload once connectivity returns.
* **HTTPS-Only Transport:** Built with zero cleartext HTTP exceptions on Android (`usesCleartextTraffic` omitted), automatic `wss://` WebSocket upgrades, and a **5-second HTTP polling fallback** + resume refresh for reliability across serverless instances.

---

## 3. How It Works

### Approach & Architecture

```text
┌──────────────────────────────────────────────────────────┐
│                Flutter Android App (APK)                 │
│  Field Match (Map/QR/SMS) │ ER Console │ eDAR & GRO      │
│  OfflineStore (SharedPreferences) + Dart MatchingEngine  │
└───────────────────────────┬──────────────────────────────┘
                            │ HTTPS REST + WSS (+ 5s poll)
                            ▼
┌──────────────────────────────────────────────────────────┐
│              FastAPI Backend (Vercel Python)             │
│  Ranker • Readiness Heartbeat • Mock TMS/eDAR Adapters   │
│  Transaction-safe Init (pg_advisory_xact_lock)           │
└───────────────────────────┬──────────────────────────────┘
                            │ psycopg v3 (sslmode=require,
                            │ prepare_threshold=None)
                            ▼
┌──────────────────────────────────────────────────────────┐
│           Supabase PostgreSQL (Transaction Pooler)       │
│  Port 6543 • RLS Enabled (Zero Public Policies)          │
│  police_stations │ hospitals │ cases │ transfers         │
│  grievances                                              │
└──────────────────────────────────────────────────────────┘
```

All database reads and writes run server-side through FastAPI over the privileged `postgres` role while Row Level Security (RLS) blocks direct anonymous PostgREST access.

### Tech Stack

| Layer | Technology | Role |
| :--- | :--- | :--- |
| **Mobile Frontend** | Flutter (Android), Dart | 3-tab responder, ER, and oversight app |
| **Offline & Maps** | `shared_preferences`, `flutter_map`, `latlong2`, `geolocator` | Local cache, offline queue, OpenStreetMap tap-to-pin, GPS |
| **Tokens & Sync** | `qr_flutter`, `url_launcher`, `http`, `web_socket_channel` | QR generation, SMS/Dial intents, REST + WebSocket sync |
| **Backend API** | FastAPI, Uvicorn (`[standard]`), Python 3.12 | Deterministic rule-based ranker, mock TMS 2.0/eDAR adapters |
| **Database** | Supabase (PostgreSQL) via `psycopg[binary]` v3 | Persistent state, advisory lock init, RLS-protected tables |
| **Hosting** | Vercel (native FastAPI detection) | Managed HTTPS/WSS serverless deployment |

*(Note: This PoC uses a deterministic rule-based scoring formula—no trained ML models or model weights are required.)*

### Repository Structure

```text
pmrahat-golden-hour/
├── .gitignore                        # Python, Flutter, Android, Vercel, Supabase, secrets
├── README.md
├── backend/                          # Set as Vercel Root Directory
│   ├── .python-version               # Pins Python 3.12
│   ├── requirements.txt              # fastapi, uvicorn[standard], psycopg[binary]
│   ├── supabase_schema.sql           # Tables, RLS policies, and NH-16 demo seed data
│   └── main.py                       # FastAPI app, ranker, endpoints, WebSocket handler
└── pmrahat_app/                      # Flutter Android project
    ├── android/app/src/main/
    │   └── AndroidManifest.xml       # HTTPS-only, GPS permission, SMS/DIAL queries
    └── lib/
        ├── config.dart               # API_BASE dart-define + auto wss:// derivation
        ├── models.dart               # Typed models for API & offline cache
        ├── seed_data.dart            # Bundled NH-16 demo corridor fallback
        ├── matching_engine.dart      # Local scoring, 2-stage plan, QR & SMS builders
        ├── offline_store.dart        # SharedPreferences cache + pending intake queue
        ├── api_service.dart          # REST client with timeouts
        ├── screens/
        │   ├── field_screen.dart     # Tab 1: Offline match, map, QR & SMS modal
        │   ├── er_console_screen.dart# Tab 2: Readiness heartbeat, intake, ₹1.5L wallet
        │   └── oversight_screen.dart # Tab 3: eDAR guard, GRO escalation, transfer ledger
        └── main.dart                 # Shell, WS + 5s polling fallback, lifecycle refresh
```

### Matching & Ranking Formula

Every facility outside the excluded classes (`DENTAL_EYE`, `MATERNITY`) is scored out of **100**:

```text
Score = 100 × (0.40 × S_eta + 0.30 × S_cap + 0.20 × S_bed + 0.10 × S_trust)
```

#### ETA (S_eta, 40%)

Haversine distance scaled by `1.35×` road tortuosity at `42 km/h` average speed (minimum `2.0 min`). Decays linearly up to the 45-minute golden hour and exponentially beyond it:

```text
If ETA ≤ 45 min:  S_eta = 1.0 − 0.55 × (ETA / 45)
If ETA > 45 min:  S_eta = max(0, 0.45 × exp(−(ETA − 45) / 30))
```

#### Trauma Capability (S_cap, 30%)

* **Life-threatening:** Full tier (`DEEMED_PMJAY` / `PM_RAHAT_ONLY`) = `0.40 + 0.15 × (CT + OT + ICU + Ortho/Neuro)`; `PM_RAHAT_LITE` = `0.35`.
* **Non-life-threatening:** Full tier = `1.00` with OT or Ortho/Neuro (`0.75` otherwise); `PM_RAHAT_LITE` = `0.55`.

#### Freshness-Decayed Beds (S_bed, 20%)

Set to `0.0` when `trauma_beds_open <= 0`. Badges: **VERIFIED** (`≤ 30m`), **AGING** (`≤ 120m`), **STALE** (`> 120m`).

```text
freshness = exp(−0.015 × age_min)
S_bed     = min(1.0, 0.55 + 0.15 × beds_open) × freshness
```

#### Compliance Trust (S_trust, 10%)

Clamped to `[0.0, 1.0]`. Every GRO escalation deducts `0.05` (floor `0.30`).

#### Full-Capacity Penalty

If `trauma_beds_open == 0` on a `LIFE_THREATENING` case, the final score is multiplied by `0.60`.

### SMS Fallback Format (`< 160` chars)

```text
RAHAT1|ID:<short_code>|<lat>,<lng>|SEV:<CRIT|STAB>|MECH:<type>|UNK:<0|1>|H:<id>|TS:<epoch>|RV:<0|1>
```

### API Reference

| Method & Path | Description |
| :--- | :--- |
| `GET /` | Service banner and status |
| `GET /api/v1/health` | Verifies API and PostgreSQL connectivity (`SELECT 1`) |
| `GET /api/v1/bootstrap-pack` | Hospitals and police station bounding boxes for offline sync |
| `GET /api/v1/dashboard` | Full snapshot (`hospitals`, `police_stations`, latest 50 `cases`, `transfers`, `grievances`) |
| `POST /api/v1/match` | Server-side ranking and routing plan (`lat`, `lng`, `triage_level`) |
| `POST /api/v1/hospitals/{hospital_id}/readiness` | Updates open Trauma/ICU beds, capability flags, and heartbeat timestamp |
| `POST /api/v1/tokens/intake` | Idempotent pre-arrival intake; assigns mock `TMS2-DEMO-*` and `EDAR-DEMO-*` IDs |
| `POST /api/v1/cases/{token_code}/status` | Transitions status (`PRE_ARRIVAL`, `BAY_RESERVED`, `ADMITTED_STABILIZING`, `TRANSFERRED`, `DISCHARGED`) |
| `POST /api/v1/cases/{token_code}/edar` | Updates eDAR state (`PENDING_POLICE`, `VERIFIED`, `TIMED_OUT`, `REJECTED`) |
| `POST /api/v1/cases/{token_code}/transfer` | Transfers patient to another trauma center, deducting bill from the ₹1.5L cap and logging any overage |
| `POST /api/v1/grievances` | Logs District GRO refusal/deposit escalation and reduces hospital `compliance_score` by `0.05` (floor `0.30`) |
| `WS /ws/live` | Pushes dashboard snapshots on connect and mutations (paired with 5s HTTP polling on mobile) |

### Serverless WebSocket Note

Vercel supports FastAPI WebSockets natively, but each socket is pinned to one instance and closes at the function's `maxDuration` (300 seconds on Hobby). Because separate devices can land on different instances with separate in-memory connection lists, `HomeShell` pairs `wss://` auto-reconnect with a **5-second `GET /api/v1/dashboard` poll** and refreshes immediately on app resume.

---

## 4. Setup and Run

### 4.1 Database Setup (Supabase PostgreSQL)

1. Create a Supabase project (select **Mumbai `ap-south-1`** for lowest latency in India) using an alphanumeric database password to avoid URI-encoding issues.
2. Open **SQL Editor → New query**, paste the contents of `backend/supabase_schema.sql`, and click **Run**.
3. Confirm in **Table Editor** that `public.hospitals` has **6 `[DEMO]` rows** and `public.police_stations` has **2 `[DEMO]` rows**, with RLS enabled on all 5 tables.
4. Click **Connect → Connection string → Transaction pooler** (port **`6543`**, IPv4-ready host `*.pooler.supabase.com`) and copy the URI:
   ```text
   postgresql://postgres.<project-ref>:<password>@aws-0-ap-south-1.pooler.supabase.com:6543/postgres
   ```

> **Why port `6543`?** Direct connections (`5432`) default to IPv6, which can fail on serverless runtimes. `backend/main.py` sets `prepare_threshold=None` and `sslmode=require` so `psycopg` v3 runs safely through Supavisor transaction pooling.

### 4.2 Backend Deployment (Vercel)

1. Push this repository to GitHub (confirm `.env`, `.venv/`, and `build/` are ignored).
2. In Vercel, click **Add New → Project** and import your repository.
3. Set **Root Directory** to `backend`. Leave Build Command and Output Directory blank (Vercel natively detects `app = FastAPI()` in `main.py` and reads `.python-version`).
4. Add environment variables under **Settings → Environment Variables**:

| Variable | Required | Value |
| :--- | :---: | :--- |
| `DATABASE_URL` | Yes | Supabase Transaction Pooler URI (port `6543`) |
| `ALLOWED_ORIGINS` | No | `*` for Android-only demos, or comma-separated HTTPS origins (e.g., `https://app.example.com`) |

5. Deploy and verify:
   * `https://<your-project>.vercel.app/api/v1/health` → `{"status":"ok","db":"connected",...}`
   * `https://<your-project>.vercel.app/api/v1/dashboard` → returns the 6 hospitals and 2 police stations.

#### Running Backend Locally (Optional)

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:DATABASE_URL="postgresql://postgres.<project-ref>:<password>@aws-0-ap-south-1.pooler.supabase.com:6543/postgres"
uvicorn main:app --reload --port 8000
```

### 4.3 Flutter Android App Setup

1. Install packages inside `pmrahat_app/`:
   ```bash
   cd pmrahat_app
   flutter pub get
   ```
   *(If starting fresh from `flutter create`, run `flutter pub add http shared_preferences qr_flutter url_launcher geolocator web_socket_channel flutter_map latlong2`.)*
2. Set your default backend URL in `lib/config.dart` (or override with `--dart-define=API_BASE=...` at build time).
3. Run on a USB-connected Android device:
   ```bash
   flutter run --dart-define=API_BASE=https://<your-project>.vercel.app
   ```
4. Build a standalone release APK for two-phone testing (Field phone + ER Console phone):
   ```bash
   flutter build apk --release --dart-define=API_BASE=https://<your-project>.vercel.app
   ```
   Output APK: `pmrahat_app/build/app/outputs/flutter-apk/app-release.apk`

You can also change the backend URL at runtime from the app using the ethernet/settings icon in the top-right AppBar.

### 4.4 Resetting Demo Data & Troubleshooting

Run in Supabase **SQL Editor** before a live demo to wipe test cases:

```sql
TRUNCATE public.transfers, public.grievances, public.cases RESTART IDENTITY;
```

Then tap **Ping Now** (and restore beds) on the **ER Console** tab.

* **Database connection fails on Vercel:** Confirm `DATABASE_URL` uses **Transaction pooler (`6543`)**, not Direct (`5432`), and URL-encode special characters in the password.
* **UI shows `○ OFFLINE`:** Open `https://<your-project>.vercel.app/api/v1/health` in a browser to check backend/database status, and verify there is no trailing-slash typo in `lib/config.dart`.
* **Map tiles blank while offline:** OpenStreetMap tiles require internet; the dark backing canvas, route polylines, hospital pins, ranking engine, QR generation, and SMS fallback continue working offline.

---

## 5. Data and Components

### Simulated NH-16 Corridor Dataset

Defined identically in `backend/supabase_schema.sql` (cloud seed) and `pmrahat_app/lib/seed_data.dart` (offline cold-boot fallback). All records are synthetic demo data.

#### Police Stations (Jurisdiction Bounding Boxes)

| ID | Name | District | Lat Bounds | Lng Bounds | eDAR Desk Phone |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `PS_DEMO_NH16_WEST` | `[DEMO] NH-16 West Highway PS` | Howrah | `22.35 – 22.55` | `87.85 – 88.10` | `033-2661-0100` |
| `PS_DEMO_NH16_EAST` | `[DEMO] NH-16 East Corridor PS` | Howrah | `22.50 – 22.70` | `88.10 – 88.40` | `033-2662-0100` |

#### Hospitals

| ID | Facility Name | Tier | Class | Coordinates | Trauma / ICU Beds | CT/OT/ICU/Ortho/Blood | Seed Heartbeat Age | Compliance |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `HFR-DEMO-001` | `[DEMO] VisionPlus Eye & Dental (PM-JAY)` | `DEEMED_PMJAY` | `DENTAL_EYE` | `22.490, 88.030` | `0 / 0` | None | `5m` (`VERIFIED`) | `0.96` |
| `HFR-DEMO-002` | `[DEMO] HighwayCare First-Aid (PM-RAHAT Lite)` | `PM_RAHAT_LITE` | `STABILIZATION` | `22.460, 88.052` | `3 / 0` | Stabilization only | `4m` (`VERIFIED`) | `0.94` |
| `HFR-DEMO-003` | `[DEMO] Sub-Divisional Trauma Hospital (Deemed)` | `DEEMED_PMJAY` | `TRAUMA` | `22.535, 88.080` | `2 / 1` | All 5 | `6m` (`VERIFIED`) | `0.92` |
| `HFR-DEMO-004` | `[DEMO] GreenField Multi-Specialty (Stale Feed)` | `DEEMED_PMJAY` | `TRAUMA` | `22.405, 87.948` | `3 / 1` | CT, OT, ICU, Blood | `5h` (`STALE`) | `0.72` |
| `HFR-DEMO-005` | `[DEMO] Apex Neuro-Trauma (PM-RAHAT Only)` | `PM_RAHAT_ONLY` | `TRAUMA` | `22.585, 88.235` | `4 / 2` | All 5 | `8m` (`VERIFIED`) | `0.95` |
| `HFR-DEMO-006` | `[DEMO] District Medical College TCF (Deemed)` | `DEEMED_PMJAY` | `TRAUMA` | `22.572, 88.295` | `6 / 3` | All 5 | `10m` (`VERIFIED`) | `0.97` |

### Software & Cloud Components (PoC Cost)

No custom hardware is required—the app runs on existing Android smartphones.

| Component | Plan / License | PoC Cost |
| :--- | :--- | :--- |
| Flutter / Dart + Open-Source Packages | Open Source (BSD/MIT/Apache) | ₹0 |
| FastAPI + Uvicorn + `psycopg` | Open Source | ₹0 |
| Vercel (Backend HTTPS/WSS Hosting) | Hobby (Free tier) | ₹0 |
| Supabase (PostgreSQL + RLS) | Free tier | ₹0 |
| OpenStreetMap Tiles (`flutter_map`) | Open Data (online map tiles only) | ₹0 |
| **Total Prototype Hosting Cost** | **Software-only PoC** | **₹0** |

*(Pilot rollout costs—estimated separately at ₹1.5–3L for a district corridor pilot—would cover field training, an automated SMS gateway, regional localization, and hospital onboarding rather than cloud compute for this demo.)*

---

## 6. Results

### Ranking Engine Test Trace (Default NH-16 Pin)

**Conditions:** Crash pin `22.4732, 88.0121` (`PS_DEMO_NH16_WEST`), triage = `LIFE_THREATENING` (48h window), seed heartbeat ages above. Values below are rounded estimates derived from the exact `rank_hospitals` / `MatchingEngine.rank` formula:

| Facility | Dist / ETA | Freshness | S_eta | S_cap | S_bed | S_trust | Score | Outcome |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `HFR-DEMO-001` | `~2.6 km / ~5.1 min` | `VERIFIED` | — | — | — | — | — | **Excluded** (`DENTAL_EYE`) |
| `HFR-DEMO-003` | `~9.8 km / ~18.9 min` | `VERIFIED` (`6m`) | `0.77` | `1.00` | `0.78` | `0.92` | **`~85.5`** | **Rank #1 (`DIRECT` route)** |
| `HFR-DEMO-002` | `~4.4 km / ~8.4 min` | `VERIFIED` (`4m`) | `0.90` | `0.35` | `0.94` | `0.94` | `~74.6` | Stabilization backup (Leg 1 in 2-Stage) |
| `HFR-DEMO-005` | `~26.1 km / ~50.2 min` | `VERIFIED` (`8m`) | `0.38` | `1.00` | `0.89` | `0.95` | `~72.3` | Beats stale hospital despite `> 45m` ETA |
| `HFR-DEMO-006` | `~31.1 km / ~59.9 min` | `VERIFIED` (`10m`) | `0.27` | `1.00` | `0.86` | `0.97` | `~67.9` | Full trauma center fallback |
| `HFR-DEMO-004` | `~10.1 km / ~19.4 min` | `STALE` (`5h`) | `0.76` | `0.85` | `0.01` | `0.72` | `~63.4` | Dropped ~22 pts due to 5h-old feed |

**Key state-transition tests:**

* **Stale-bed protection:** `HFR-DEMO-004` sits nearly the same distance away as `HFR-DEMO-003` and reports 1 extra bed (`3` vs `2`), yet drops from competitive contention because its `5h` stale feed drives `freshness` down to `~0.011`.
* **Live `Mark Full` → 2-Stage trigger:** Setting `HFR-DEMO-003` to `0` beds applies `S_bed = 0` and the `0.60×` full-capacity penalty (score drops to `~42.0`). The nearest open full trauma center becomes `HFR-DEMO-005` (`~50.2 min > 45 min`), flipping the plan automatically from `DIRECT` to **`TWO_STAGE`** (`Leg 1: HFR-DEMO-002` at `~8.4 min` → `Leg 2: HFR-DEMO-005` pre-alerted).
* **Wallet transfer deduction:** Transferring a case after billing `₹18,000` at Leg 1 deducts cleanly from `₹1,50,000`, carrying `₹1,32,000` forward and recording `overage_inr = 0` (any excess above remaining cap is logged separately).
* **GRO penalty:** Filing 1 grievance against a hospital reduces its `compliance_score` by `0.05` (floored at `0.30`).

### Functional Verification Checklist

* **Live Android → Vercel → Supabase sync:** Verified (`● LIVE` status badge connected over HTTPS/WSS with zero cleartext HTTP exceptions).
* **ER Console layout on mobile:** Verified fix for the Material 3 `Trauma Beds` counter tile overflow (`RIGHT OVERFLOWED BY 13 PIXELS` resolved by moving the label above compact `− / count / +` buttons).
* **Offline routing + queue:** Works via bundled seed pack + `SharedPreferences` cache; tokens created offline remain queued until connectivity resumes.
* **SMS fallback formatting:** Compact single-segment `RAHAT1|...` payload stays under 160 characters and uses `%20` URI encoding for Android SMS compatibility.

### Where It Fails & Known Limitations

* **No live road routing:** Haversine distance × `1.35` ignores live traffic congestion, river crossings, roadblocks, and highway U-turns—ETA accuracy can drift sharply on congested or bridge-dependent routes (planned upgrade: OSRM road-network ETA).
* **Blank map tiles offline:** OpenStreetMap tiles need internet; the dark canvas, route polylines, hospital pins, ranking engine, QR code, and SMS fallback still work offline.
* **No automated SMS gateway yet:** The app opens Android's SMS composer (`sms:` intent) pre-filled with the `RAHAT1|...` text rather than automatically sending to and parsing at a server-side SMS gateway.
* **No camera QR scanner yet:** `ER Console` currently accepts JSON paste or `Load Last Token`; camera scanning (`mobile_scanner`) is not wired in yet.
* **No authentication / RBAC:** Demo endpoints are open with no login roles—anyone holding the deployed URL can update bed counts or trigger `Mark Full`.
* **Serverless WebSocket limits & cold starts:** On Vercel Hobby, WebSockets are instance-isolated and close at `300 s`, so cross-device updates rely on the 5-second HTTP polling fallback (up to ~5s sync lag). Free-tier cold starts on Vercel and inactivity pauses on Supabase can delay the first request after idle periods.
* **Coarse police-station mapping:** Rectangular lat/lng bounding boxes can misassign crashes near curved borders or bridges (needs PostGIS polygons).
* **Simulated data & compliance status:** No live NHA TMS 2.0, MoRTH eDAR, or private hospital EHR feeds are integrated. `has_blood_bank` is displayed and editable as a status flag but is not currently weighted inside `S_cap`.
* **Unmeasured field KPIs:** Real-world crash-to-bed time reduction and check-in time savings are pilot targets and have not yet been benchmarked in a live hospital trial.

---

## 7. Demo and Pitch Links

| Resource | Link |
| :--- | :--- |
| **Idea Concept Note** | [View Document](https://drive.google.com/file/d/1RuoZOJ9TFUcQMWWpNH9AGGsCgb_BwD9s/view?usp=sharing) |
| **Pitch Deck (PDF / Slides)** | [View Pitch Deck](https://drive.google.com/file/d/1zO2JdXYaiIyrWx0S9loUoIjlJACvDpsD/view?usp=sharing) |
| **Release Android APK** | [Download APK](https://drive.google.com/file/d/11qeL5hebcrFNZRWR5Vc-E6cmwFqB7Tdu/view?usp=sharing) |
| **Live Backend Health Check** | [Check API Health](https://pmrahat-golden-hour.vercel.app/api/v1/health) |
| **GitHub Repository** | [Open Repository](https://github.com/Sam74012/pmrahat-golden-hour) |

### 90-Second Demo Walkthrough

1. **Verify Connectivity:** Confirm the top-right chip displays `● LIVE` over mobile data or Wi-Fi.
2. **Non-Trauma Filter & Freshness Decay (`Field Match`):** Tap **NH-16** with **Life-Threatening (48h)** selected. Expand *Filtered Out 1 Non-Trauma PM-JAY Clinic(s)* to show `HFR-DEMO-001` blocked, and note `HFR-DEMO-003` (`VERIFIED`) outranking `HFR-DEMO-004` (`STALE`).
3. **2-Stage Trigger (`ER Console` → `Field Match`):** On Phone 2, select `[DEMO] Sub-Divisional Trauma Hospital (Deemed)` and tap **Mark Full**. Within seconds, Phone 1 flips to **`2-STAGE STABILIZE & REFER PLAN`** (`Leg 1: PM-RAHAT Lite` → `Leg 2: Apex Neuro-Trauma`).
4. **Offline Mode + QR + SMS (`Field Match`):** Turn on Airplane Mode (or toggle **OFFLINE DEMO ON**), generate a **Pre-Arrival Token**, inspect the QR code and SMS fallback text, and observe the pending-upload counter in the AppBar. Reconnect to auto-flush to Supabase.
5. **TMS Intake, Wallet Transfer & GRO (`ER Console` & `eDAR & GRO`):** Tap **Load Last Token → Reserve Bay**, then **Transfer (Carry ₹ Wallet)** billing `₹18,000` at Leg 1 (wallet drops to `₹1,32,000`). In **eDAR & GRO**, trigger **Simulate Timeout** or **Escalate Now to District GRO** and watch the hospital's compliance score drop.

---

## 8. Team

| Member | Role | Contributions |
| :--- | :--- | :--- |
| **`Sampriti Das`** | Engineering & Cloud Architecture | Offline-first Flutter Android app, 4-signal matching engine, FastAPI + Supabase PostgreSQL backend, QR/SMS sync, and Vercel HTTPS/WSS deployment. |
| **`Soumalya Ghosh`** | Product, Research & Pitch | PM-RAHAT scheme research, hospital and eDAR/GRO workflow mapping, feasibility analysis, pilot roadmap, and pitch deck. |
