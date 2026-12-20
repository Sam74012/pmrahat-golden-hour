# PM-RAHAT Golden-Hour Matcher

An offline-first **Flutter (Android)**, **FastAPI (Vercel)**, and **PostgreSQL (Supabase)** prototype for emergency road-accident hospital routing, pre-arrival packet handshakes, cumulative ₹1.5L cashless wallet tracking, and eDAR/GRO accountability aligned with the PM-RAHAT workflow.

> **Demo & Statutory Notice:** All hospitals, coordinates (NH-16 Howrah corridor), HFR IDs, and `TMS2-DEMO` / `EDAR-DEMO` references in this repository are **simulated demo data**. Official PM-RAHAT Treatment IDs are generated only inside hospitals on NHA's TMS 2.0 portal, and reimbursement workflows depend on police eDAR verification. This project is a hackathon prototype and does **not** connect to live government APIs.

---

## Features

* **Offline-First Golden-Hour Routing (`Field Match`):** Bundles a seed hospital/police-station pack and caches the latest synced roster in `SharedPreferences`. Computes scores locally in Dart with zero mobile data using the exact same ranking formula as the backend.
* **Non-Trauma Filtering & 2-Stage Plans:** Automatically excludes non-trauma clinics (`DENTAL_EYE`, `MATERNITY`). For `LIFE_THREATENING` cases where every open full trauma center is more than 45 minutes away, switches from `DIRECT` to a **`TWO_STAGE` Stabilize & Refer Plan** (`PM_RAHAT_LITE` first, full trauma center pre-alerted as Leg 2).
* **Freshness-Decayed Bed Ranking:** Weights open bed counts by an exponential freshness decay factor so stale hospital feeds (`> 2h` old) lose priority against recently verified ER heartbeats.
* **QR Pre-Arrival Packet + 2G SMS Fallback:** Generates an offline JSON handshake token, displays a scannable QR code (`ErrorCorrectLevel.M`), builds a compact `< 160 char` `RAHAT1|...` SMS payload for zero-data corridors, and queues tokens offline for automatic upload once connectivity returns.
* **Live ER Console (`ER Console`):** One-tap trauma/ICU bed counters, `Mark Full` reroute trigger, readiness heartbeat ping, mock TMS 2.0 + eDAR intake, and inter-hospital transfer ledger carrying the remaining **₹1,50,000 / 7-day** cumulative wallet balance.
* **Police eDAR Guard & District GRO Escalation (`eDAR & GRO`):** Tracks 24h (non-life-threatening) / 48h (life-threatening) stabilization windows and eDAR states (`PENDING_POLICE`, `VERIFIED`, `TIMED_OUT`, `REJECTED`). Refusal or deposit-demand escalations log to the District GRO, include click-to-dial, and automatically reduce the hospital's compliance score (floor `0.30`).
* **HTTPS-Only Production Transport:** Built with zero cleartext HTTP exceptions on Android (`usesCleartextTraffic` omitted), automatic `wss://` WebSocket upgrades, and a **5-second HTTP polling fallback** + resume refresh to stay resilient across serverless instances.

---

## Architecture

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

No Supabase API keys are embedded inside the Flutter APK. All database reads and writes run server-side through FastAPI over the privileged `postgres` role while Row Level Security (RLS) blocks direct anonymous PostgREST access.

---

## Tech Stack

| Layer | Technology | Role |
| :--- | :--- | :--- |
| **Mobile Frontend** | Flutter (Android), Dart | 3-tab responder, ER, and oversight app |
| **Offline & Maps** | `shared_preferences`, `flutter_map`, `latlong2`, `geolocator` | Local cache, offline queue, OpenStreetMap tap-to-pin, GPS |
| **Tokens & Sync** | `qr_flutter`, `url_launcher`, `http`, `web_socket_channel` | QR generation, SMS/Dial intents, REST + WebSocket sync |
| **Backend API** | FastAPI, Uvicorn (`[standard]`), Python 3.12 | Ranking engine, mock TMS 2.0/eDAR adapters, live snapshots |
| **Database** | Supabase (PostgreSQL) via `psycopg[binary]` v3 | Persistent state, advisory lock init, RLS-protected tables |
| **Hosting** | Vercel (native FastAPI detection) | Managed HTTPS/WSS serverless deployment |

---

## Repository Structure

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

---

### Matching & Ranking Formula

Every facility outside the excluded classes (`DENTAL_EYE`, `MATERNITY`) is scored out of **100**:

$$
\text{Score} = 100 \times \left(0.40 \cdot S_{\text{eta}} + 0.30 \cdot S_{\text{cap}} + 0.20 \cdot S_{\text{bed}} + 0.10 \cdot S_{\text{trust}}\right)
$$

### ETA ($S_{\text{eta}}$, 40%)

Haversine distance scaled by `1.35×` road tortuosity at `42 km/h` average speed (minimum `2.0 min`). Decays linearly up to the 45-minute golden hour and exponentially beyond it:

$$
S_{\text{eta}} = \begin{cases} 1.0 - 0.55 \cdot \frac{\text{ETA}}{45}, & \text{ETA} \le 45 \\ \max\left(0,\; 0.45 \cdot e^{-(\text{ETA} - 45)/30}\right), & \text{ETA} > 45 \end{cases}
$$

### Trauma Capability ($S_{\text{cap}}$, 30%)

* **Life-threatening:** Full tier (`DEEMED_PMJAY` / `PM_RAHAT_ONLY`) = $0.40 + 0.15 \times (\text{CT} + \text{OT} + \text{ICU} + \text{Ortho/Neuro})$; `PM_RAHAT_LITE` = `0.35`.
* **Non-life-threatening:** Full tier = `1.00` with OT or Ortho/Neuro (`0.75` otherwise); `PM_RAHAT_LITE` = `0.55`.

### Freshness-Decayed Beds ($S_{\text{bed}}$, 20%)

Set to `0.0` when `trauma_beds_open <= 0`. Badges: **VERIFIED** ($\le 30\text{m}$), **AGING** ($\le 120\text{m}$), **STALE** ($> 120\text{m}$).

$$
\text{freshness} = e^{-0.015 \times \text{age}_{\text{min}}}
$$

$$
S_{\text{bed}} = \min\left(1.0,\; 0.55 + 0.15 \cdot \text{beds}_{\text{open}}\right) \times \text{freshness}
$$

### Compliance Trust ($S_{\text{trust}}$, 10%)

Clamped to `[0.0, 1.0]`. Every GRO escalation deducts `0.05` (floor `0.30`).

### Full-Capacity Penalty

If `trauma_beds_open == 0` on a `LIFE_THREATENING` case, the final score is multiplied by `0.60`.

### SMS Fallback Format (`< 160` chars)

```text
RAHAT1|ID:<short_code>|<lat>,<lng>|SEV:<CRIT|STAB>|MECH:<type>|UNK:<0|1>|H:<id>|TS:<epoch>|RV:<0|1>
```

---

## Setup & Deployment

### 1. Database Setup (Supabase PostgreSQL)

1. Create a Supabase project (select **Mumbai `ap-south-1`** for lowest latency in India) using an alphanumeric database password to avoid URI-encoding issues.
2. Open **SQL Editor → New query**, paste the contents of `backend/supabase_schema.sql`, and click **Run**.
3. Confirm in **Table Editor** that `public.hospitals` has **6 `[DEMO]` rows** and `public.police_stations` has **2 `[DEMO]` rows**, with RLS enabled on all 5 tables.
4. Click **Connect → Connection string → Transaction pooler** (port **`6543`**, IPv4-ready host `*.pooler.supabase.com`) and copy the URI:
   ```text
   postgresql://postgres.<project-ref>:<password>@[aws-0-ap-south-1.pooler.supabase.com:6543/postgres](https://aws-0-ap-south-1.pooler.supabase.com:6543/postgres)
   ```

> **Why port `6543`?** Direct connections (`5432`) default to IPv6, which can fail on serverless runtimes. `backend/main.py` sets `prepare_threshold=None` and `sslmode=require` so `psycopg` v3 runs safely through Supavisor transaction pooling.

### 2. Backend Deployment (Vercel)

1. Push this repository to GitHub (confirm `.env`, `.venv/`, and `build/` are ignored).
2. In Vercel, click **Add New → Project** and import your repository.
3. Set **Root Directory** to `backend`. Leave Build Command and Output Directory blank (Vercel natively detects `app = FastAPI()` in `main.py` and reads `.python-version`).
4. Add the following environment variables under **Settings → Environment Variables**:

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
$env:DATABASE_URL="postgresql://postgres.<project-ref>:<password>@[aws-0-ap-south-1.pooler.supabase.com:6543/postgres](https://aws-0-ap-south-1.pooler.supabase.com:6543/postgres)"
uvicorn main:app --reload --port 8000
```

### 3. Flutter Android App Setup

1. Install packages inside `pmrahat_app/`:
   ```bash
   cd pmrahat_app
   flutter pub add http shared_preferences qr_flutter url_launcher geolocator web_socket_channel flutter_map latlong2
   ```
   *(If `pubspec.yaml` and `pubspec.lock` are already present, run `flutter pub get` instead.)*
2. Set your default backend URL in `lib/config.dart` (or pass `--dart-define=API_BASE=...` at build time).
3. Run on a USB-connected Android device:
   ```bash
   flutter run --dart-define=API_BASE=https://<your-project>.vercel.app
   ```
4. Build a standalone release APK for testing across two phones (Field phone + ER Console phone):
   ```bash
   flutter build apk --release --dart-define=API_BASE=https://<your-project>.vercel.app
   ```
   Output APK: `pmrahat_app/build/app/outputs/flutter-apk/app-release.apk`

You can also override the server URL at runtime from the app using the ethernet/settings icon in the top-right AppBar.

---

## API Reference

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

## Demo Walkthrough (90 Seconds)

1. **Verify Connectivity:** Confirm the top-right chip displays `● LIVE` over mobile data or Wi-Fi.
2. **Non-Trauma Filter & Freshness Decay (`Field Match`):** Tap **NH-16** with **Life-Threatening (48h)** selected. Expand *Filtered Out 1 Non-Trauma PM-JAY Clinic(s)* to show the closer Eye/Dental clinic blocked, and note `HFR-DEMO-003` (`VERIFIED`) outranking `HFR-DEMO-004` (`STALE`).
3. **2-Stage Trigger (`ER Console` → `Field Match`):** On Phone 2, select `[DEMO] Sub-Divisional Trauma Hospital (Deemed)` and tap **Mark Full**. Within seconds, Phone 1 flips to **`2-STAGE STABILIZE & REFER PLAN`** (`Leg 1: PM-RAHAT Lite` → `Leg 2: Apex Neuro-Trauma`).
4. **Offline Mode + QR + SMS (`Field Match`):** Turn on Airplane Mode (or toggle **OFFLINE DEMO ON**), generate a **Pre-Arrival Token**, inspect the QR code and SMS fallback text, and observe the pending-upload counter in the AppBar. Reconnect to auto-flush to Supabase.
5. **TMS Intake, Wallet Transfer & GRO (`ER Console` & `eDAR & GRO`):** Tap **Load Last Token → Reserve Bay**, then **Transfer (Carry ₹ Wallet)** billing `₹18,000` at Leg 1 (wallet drops to `₹1,32,000`). In **eDAR & GRO**, trigger **Simulate Timeout** or **Escalate Now to District GRO** and watch the hospital's compliance score drop.

### Resetting Demo Data Before Judging

Run in Supabase **SQL Editor**:

```sql
TRUNCATE public.transfers, public.grievances, public.cases RESTART IDENTITY;
```

Then tap **Ping Verified Now** (and restore beds) on the ER Console tab.

---

## Troubleshooting

* **Database connection fails on Vercel:** Confirm `DATABASE_URL` uses the **Transaction pooler (`6543`)**, not Direct (`5432`), and URL-encode any special characters in the password.
* **UI shows `○ OFFLINE`:** Open `https://<your-project>.vercel.app/api/v1/health` in a browser to check if Vercel or Supabase returned an error, and confirm there is no trailing slash typo in `lib/config.dart`.
* **Map tiles blank while offline:** OpenStreetMap tiles require internet; the dark backing canvas, route polylines, hospital pins, ranking engine, QR generation, and SMS fallback all continue working normally without tiles.
* **Production Roadmap:** Replace simulated tables with authenticated hospital/police roles, PostGIS jurisdiction polygons, encrypted SMS gateway ingestion, and official NHA TMS 2.0 / MoRTH eDAR sandbox APIs once approved.
