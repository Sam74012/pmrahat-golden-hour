import json
import math
import os
import secrets
import time
from contextlib import asynccontextmanager
from typing import Any, List, Literal, Optional
from urllib.parse import parse_qsl, urlencode, urlparse, urlunparse

import psycopg
from fastapi import FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from psycopg.rows import dict_row
from pydantic import BaseModel, Field

CUMULATIVE_CAP_INR = 150000
SEVEN_DAYS_SEC = 7 * 24 * 3600


def _normalize_db_url(raw_url: str) -> str:
    """Normalize postgres:// prefix and enforce sslmode=require for cloud hosts."""
    if not raw_url:
        raise RuntimeError("DATABASE_URL is not set. Add it in Vercel Env Vars or your shell.")
    url = raw_url.strip()
    if url.startswith("postgres://"):
        url = "postgresql://" + url[len("postgres://") :]

    parsed = urlparse(url)
    host = (parsed.hostname or "").lower()
    if host not in ("localhost", "127.0.0.1", "::1"):
        params = dict(parse_qsl(parsed.query, keep_blank_values=True))
        params.setdefault("sslmode", "require")
        url = urlunparse(parsed._replace(query=urlencode(params)))
    return url


DATABASE_URL = _normalize_db_url(os.getenv("DATABASE_URL", ""))

_raw_origins = os.getenv("ALLOWED_ORIGINS", "*").strip()
ALLOWED_ORIGINS = (
    ["*"]
    if _raw_origins == "*"
    else [o.strip() for o in _raw_origins.split(",") if o.strip()]
)


def get_conn() -> psycopg.Connection:
    # prepare_threshold=None disables prepared statements for Supavisor/PgBouncer transaction pooling (port 6543)
    return psycopg.connect(
        DATABASE_URL,
        row_factory=dict_row,
        prepare_threshold=None,
        connect_timeout=8,
    )


def init_db() -> None:
    """Idempotent schema + seed safety net (safe even if supabase_schema.sql was already executed)."""
    now = int(time.time())
    with get_conn() as conn:
        # Transaction-scoped lock works safely on Supavisor transaction pooler mode (port 6543)
        conn.execute("SELECT pg_advisory_xact_lock(734219)")

        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS public.police_stations (
                id              TEXT PRIMARY KEY,
                name            TEXT NOT NULL,
                district        TEXT NOT NULL,
                min_lat         DOUBLE PRECISION NOT NULL,
                max_lat         DOUBLE PRECISION NOT NULL,
                min_lng         DOUBLE PRECISION NOT NULL,
                max_lng         DOUBLE PRECISION NOT NULL,
                edar_desk_phone TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS public.hospitals (
                id                TEXT PRIMARY KEY,
                name              TEXT NOT NULL,
                tier              TEXT NOT NULL,
                specialty_class   TEXT NOT NULL,
                lat               DOUBLE PRECISION NOT NULL,
                lng               DOUBLE PRECISION NOT NULL,
                phone             TEXT NOT NULL,
                gro_phone         TEXT NOT NULL,
                district          TEXT NOT NULL,
                police_station_id TEXT NOT NULL,
                has_ct            BOOLEAN NOT NULL DEFAULT FALSE,
                has_ot            BOOLEAN NOT NULL DEFAULT FALSE,
                has_icu           BOOLEAN NOT NULL DEFAULT FALSE,
                has_ortho_neuro   BOOLEAN NOT NULL DEFAULT FALSE,
                has_blood_bank    BOOLEAN NOT NULL DEFAULT FALSE,
                trauma_beds_open  INTEGER NOT NULL DEFAULT 0,
                icu_beds_open     INTEGER NOT NULL DEFAULT 0,
                last_readiness_ts BIGINT NOT NULL,
                compliance_score  DOUBLE PRECISION NOT NULL DEFAULT 0.90,
                is_demo_data      BOOLEAN NOT NULL DEFAULT TRUE
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS public.cases (
                token_code               TEXT PRIMARY KEY,
                tms_treatment_id         TEXT UNIQUE,
                edar_ref_id              TEXT,
                created_at               BIGINT NOT NULL,
                accident_ts              BIGINT NOT NULL,
                lat                      DOUBLE PRECISION NOT NULL,
                lng                      DOUBLE PRECISION NOT NULL,
                mechanism                TEXT NOT NULL,
                identity_status          TEXT NOT NULL,
                triage_level             TEXT NOT NULL,
                stabilization_window_hrs INTEGER NOT NULL,
                edar_deadline_ts         BIGINT NOT NULL,
                edar_status              TEXT NOT NULL DEFAULT 'PENDING_POLICE',
                plan_type                TEXT NOT NULL,
                primary_hospital_id      TEXT NOT NULL REFERENCES public.hospitals(id),
                current_hospital_id      TEXT NOT NULL REFERENCES public.hospitals(id),
                secondary_hospital_id    TEXT,
                mapped_police_station    TEXT NOT NULL,
                rah_veer_present         BOOLEAN NOT NULL DEFAULT FALSE,
                rah_veer_consent         BOOLEAN NOT NULL DEFAULT FALSE,
                cumulative_cap_inr       INTEGER NOT NULL DEFAULT 150000,
                spent_inr                INTEGER NOT NULL DEFAULT 0,
                remaining_inr            INTEGER NOT NULL DEFAULT 150000,
                expires_at               BIGINT NOT NULL,
                status                   TEXT NOT NULL DEFAULT 'PRE_ARRIVAL',
                packet_json              TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS public.transfers (
                id                  SERIAL PRIMARY KEY,
                token_code          TEXT NOT NULL REFERENCES public.cases(token_code) ON DELETE CASCADE,
                from_hospital_id    TEXT NOT NULL,
                to_hospital_id      TEXT NOT NULL,
                amount_billed_inr   INTEGER NOT NULL,
                remaining_after_inr INTEGER NOT NULL,
                overage_inr         INTEGER NOT NULL DEFAULT 0,
                transferred_at      BIGINT NOT NULL,
                note                TEXT DEFAULT ''
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS public.grievances (
                id            SERIAL PRIMARY KEY,
                token_code    TEXT,
                hospital_id   TEXT NOT NULL REFERENCES public.hospitals(id),
                issue_type    TEXT NOT NULL,
                details       TEXT NOT NULL,
                created_at    BIGINT NOT NULL,
                escalated_to  TEXT NOT NULL,
                gro_phone     TEXT NOT NULL,
                status        TEXT NOT NULL DEFAULT 'OPEN_ESCALATED'
            )
            """
        )

        if conn.execute("SELECT COUNT(*) AS cnt FROM public.police_stations").fetchone()["cnt"] == 0:
            with conn.cursor() as cur:
                cur.executemany(
                    """
                    INSERT INTO public.police_stations
                    (id, name, district, min_lat, max_lat, min_lng, max_lng, edar_desk_phone)
                    VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                    ON CONFLICT (id) DO NOTHING
                    """,
                    [
                        ("PS_DEMO_NH16_WEST", "[DEMO] NH-16 West Highway PS", "Howrah", 22.35, 22.55, 87.85, 88.10, "033-2661-0100"),
                        ("PS_DEMO_NH16_EAST", "[DEMO] NH-16 East Corridor PS", "Howrah", 22.50, 22.70, 88.10, 88.40, "033-2662-0100"),
                    ],
                )

        if conn.execute("SELECT COUNT(*) AS cnt FROM public.hospitals").fetchone()["cnt"] == 0:
            hospitals = [
                ("HFR-DEMO-001", "[DEMO] VisionPlus Eye & Dental (PM-JAY)", "DEEMED_PMJAY", "DENTAL_EYE",
                 22.490, 88.030, "033-2600-0001", "033-2661-9999", "Howrah", "PS_DEMO_NH16_WEST",
                 False, False, False, False, False, 0, 0, now - 300, 0.96, True),
                ("HFR-DEMO-002", "[DEMO] HighwayCare First-Aid (PM-RAHAT Lite)", "PM_RAHAT_LITE", "STABILIZATION",
                 22.460, 88.052, "033-2600-0002", "033-2661-9999", "Howrah", "PS_DEMO_NH16_WEST",
                 False, False, False, False, False, 3, 0, now - 240, 0.94, True),
                ("HFR-DEMO-003", "[DEMO] Sub-Divisional Trauma Hospital (Deemed)", "DEEMED_PMJAY", "TRAUMA",
                 22.535, 88.080, "033-2600-0003", "033-2661-9999", "Howrah", "PS_DEMO_NH16_WEST",
                 True, True, True, True, True, 2, 1, now - 360, 0.92, True),
                ("HFR-DEMO-004", "[DEMO] GreenField Multi-Specialty (Stale Feed)", "DEEMED_PMJAY", "TRAUMA",
                 22.405, 87.948, "033-2600-0004", "033-2661-9999", "Howrah", "PS_DEMO_NH16_WEST",
                 True, True, True, False, True, 3, 1, now - 18000, 0.72, True),
                ("HFR-DEMO-005", "[DEMO] Apex Neuro-Trauma (PM-RAHAT Only)", "PM_RAHAT_ONLY", "TRAUMA",
                 22.585, 88.235, "033-2600-0005", "033-2662-9999", "Howrah", "PS_DEMO_NH16_EAST",
                 True, True, True, True, True, 4, 2, now - 480, 0.95, True),
                ("HFR-DEMO-006", "[DEMO] District Medical College TCF (Deemed)", "DEEMED_PMJAY", "TRAUMA",
                 22.572, 88.295, "033-2600-0006", "033-2662-9999", "Howrah", "PS_DEMO_NH16_EAST",
                 True, True, True, True, True, 6, 3, now - 600, 0.97, True),
            ]
            with conn.cursor() as cur:
                cur.executemany(
                    """
                    INSERT INTO public.hospitals (
                        id, name, tier, specialty_class, lat, lng, phone, gro_phone,
                        district, police_station_id, has_ct, has_ot, has_icu,
                        has_ortho_neuro, has_blood_bank, trauma_beds_open, icu_beds_open,
                        last_readiness_ts, compliance_score, is_demo_data
                    ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                    ON CONFLICT (id) DO NOTHING
                    """,
                    hospitals,
                )


def format_case(r: dict[str, Any]) -> dict[str, Any]:
    d = dict(r)
    d["packet_json"] = json.loads(d["packet_json"]) if isinstance(d["packet_json"], str) else d["packet_json"]
    return d


def fetch_snapshot() -> dict[str, Any]:
    with get_conn() as conn:
        hospitals = conn.execute("SELECT * FROM public.hospitals ORDER BY id").fetchall()
        police = conn.execute("SELECT * FROM public.police_stations ORDER BY id").fetchall()
        cases = [
            format_case(r)
            for r in conn.execute("SELECT * FROM public.cases ORDER BY created_at DESC LIMIT 50").fetchall()
        ]
        transfers = conn.execute("SELECT * FROM public.transfers ORDER BY transferred_at DESC LIMIT 50").fetchall()
        grievances = conn.execute("SELECT * FROM public.grievances ORDER BY created_at DESC LIMIT 50").fetchall()
    return {
        "type": "snapshot",
        "server_ts": int(time.time()),
        "hospitals": hospitals,
        "police_stations": police,
        "cases": cases,
        "transfers": transfers,
        "grievances": grievances,
    }


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6371.0
    dlat = math.radians(lat2 - lat1)
    dlng = math.radians(lng2 - lng1)
    a = (
        math.sin(dlat / 2) ** 2
        + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(dlng / 2) ** 2
    )
    return 2 * r * math.asin(math.sqrt(a))


def eta_minutes(dist_km: float, tortuosity: float = 1.35, avg_speed_kmh: float = 42.0) -> float:
    return max(2.0, (dist_km * tortuosity / avg_speed_kmh) * 60.0)


def map_police_station(lat: float, lng: float, stations: list[dict[str, Any]]) -> str:
    for s in stations:
        if s["min_lat"] <= lat <= s["max_lat"] and s["min_lng"] <= lng <= s["max_lng"]:
            return s["id"]
    if not stations:
        return "PS_UNKNOWN"
    best = min(
        stations,
        key=lambda s: haversine_km(
            lat, lng, (s["min_lat"] + s["max_lat"]) / 2, (s["min_lng"] + s["max_lng"]) / 2
        ),
    )
    return best["id"]


def rank_hospitals(
    lat: float,
    lng: float,
    triage_level: str,
    hospitals: list[dict[str, Any]],
    stations: list[dict[str, Any]],
    now: int,
) -> dict[str, Any]:
    ranked = []
    excluded = []

    for h in hospitals:
        dist_km = round(haversine_km(lat, lng, h["lat"], h["lng"]), 2)
        eta = round(eta_minutes(dist_km), 1)

        if h["specialty_class"] in ("DENTAL_EYE", "MATERNITY"):
            excluded.append(
                {
                    "hospital": h,
                    "distance_km": dist_km,
                    "eta_min": eta,
                    "reason": f"Excluded: {h['specialty_class']} facility (no poly-trauma ER)",
                }
            )
            continue

        age_min = max(0.0, (now - h["last_readiness_ts"]) / 60.0)
        freshness = math.exp(-0.015 * age_min)
        freshness_label = "VERIFIED" if age_min <= 30 else ("AGING" if age_min <= 120 else "STALE")

        if eta <= 45.0:
            s_eta = 1.0 - 0.55 * (eta / 45.0)
        else:
            s_eta = max(0.0, 0.45 * math.exp(-(eta - 45.0) / 30.0))

        is_full_tier = h["tier"] in ("DEEMED_PMJAY", "PM_RAHAT_ONLY")
        if triage_level == "LIFE_THREATENING":
            if is_full_tier:
                s_cap = 0.40 + 0.15 * sum([h["has_ct"], h["has_ot"], h["has_icu"], h["has_ortho_neuro"]])
            else:
                s_cap = 0.35
        else:
            if is_full_tier:
                s_cap = 0.75 + (0.25 if (h["has_ot"] or h["has_ortho_neuro"]) else 0.0)
            else:
                s_cap = 0.55

        if h["trauma_beds_open"] > 0:
            s_bed = min(1.0, 0.55 + 0.15 * h["trauma_beds_open"]) * freshness
        else:
            s_bed = 0.0

        s_trust = max(0.0, min(1.0, h["compliance_score"]))
        score = 100.0 * (0.40 * s_eta + 0.30 * s_cap + 0.20 * s_bed + 0.10 * s_trust)

        is_full_beds = h["trauma_beds_open"] <= 0
        if is_full_beds and triage_level == "LIFE_THREATENING":
            score *= 0.60

        ranked.append(
            {
                "hospital": h,
                "distance_km": dist_km,
                "eta_min": eta,
                "score": round(score, 1),
                "s_eta": round(s_eta, 2),
                "s_cap": round(s_cap, 2),
                "s_bed": round(s_bed, 2),
                "s_trust": round(s_trust, 2),
                "freshness": round(freshness, 2),
                "freshness_label": freshness_label,
                "is_full": is_full_beds,
            }
        )

    ranked.sort(key=lambda x: x["score"], reverse=True)

    open_full = [
        r for r in ranked if r["hospital"]["tier"] in ("DEEMED_PMJAY", "PM_RAHAT_ONLY") and not r["is_full"]
    ]
    open_lite = [r for r in ranked if r["hospital"]["tier"] == "PM_RAHAT_LITE" and not r["is_full"]]

    best_full = (
        open_full[0]
        if open_full
        else next((r for r in ranked if r["hospital"]["tier"] in ("DEEMED_PMJAY", "PM_RAHAT_ONLY")), None)
    )
    best_lite = min(open_lite, key=lambda x: x["eta_min"]) if open_lite else None

    plan_type = "DIRECT"
    leg1 = best_full or (ranked[0] if ranked else None)
    leg2 = None
    reason = "Direct routing to nearest available full trauma center within Golden Hour."

    if (
        triage_level == "LIFE_THREATENING"
        and best_lite is not None
        and best_full is not None
        and best_full["eta_min"] > 45.0
        and best_lite["eta_min"] < best_full["eta_min"]
    ):
        plan_type = "TWO_STAGE"
        leg1 = best_lite
        leg2 = best_full
        reason = (
            f"Nearest open full trauma center is {best_full['eta_min']} min away (>45m). "
            f"Stabilize first at PM-RAHAT Lite ({best_lite['eta_min']} min), then transfer with remaining Rs 1.5L balance."
        )
    elif best_full and best_full["is_full"]:
        reason = "Warning: All full trauma centers report 0 open beds — call ahead while en route."

    return {
        "plan_type": plan_type,
        "reason": reason,
        "leg1": leg1,
        "leg2": leg2,
        "ranked": ranked,
        "excluded_non_trauma": excluded,
        "mapped_police_station": map_police_station(lat, lng, stations),
        "eta_source": "HAVERSINE_TORTUOSITY_1.35X",
    }


class ConnectionManager:
    def __init__(self) -> None:
        self.clients: List[WebSocket] = []

    async def connect(self, ws: WebSocket) -> None:
        await ws.accept()
        self.clients.append(ws)

    def disconnect(self, ws: WebSocket) -> None:
        if ws in self.clients:
            self.clients.remove(ws)

    async def broadcast_snapshot(self) -> None:
        if not self.clients:
            return
        snap = fetch_snapshot()
        dead = []
        for ws in list(self.clients):
            try:
                await ws.send_json(snap)
            except Exception:
                dead.append(ws)
        for ws in dead:
            self.disconnect(ws)


manager = ConnectionManager()


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    yield


app = FastAPI(title="PM-RAHAT Golden-Hour Orchestrator (Demo)", lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=ALLOWED_ORIGINS,
    allow_credentials=False,  # Token-free public demo API; no cookies
    allow_methods=["*"],
    allow_headers=["*"],
)


class MatchRequest(BaseModel):
    lat: float
    lng: float
    triage_level: Literal["LIFE_THREATENING", "NON_LIFE_THREATENING"] = "LIFE_THREATENING"


class ReadinessUpdate(BaseModel):
    trauma_beds_open: int = Field(ge=0, le=200)
    icu_beds_open: int = Field(ge=0, le=100)
    has_ct: Optional[bool] = None
    has_ot: Optional[bool] = None
    has_blood_bank: Optional[bool] = None


class TokenIntakeRequest(BaseModel):
    packet: dict[str, Any]


class CaseStatusUpdate(BaseModel):
    status: Literal[
        "PRE_ARRIVAL", "BAY_RESERVED", "ADMITTED_STABILIZING", "TRANSFERRED", "DISCHARGED"
    ]


class EdarUpdate(BaseModel):
    edar_status: Literal["PENDING_POLICE", "VERIFIED", "TIMED_OUT", "REJECTED"]


class TransferRequest(BaseModel):
    to_hospital_id: str
    amount_billed_inr: int = Field(ge=0, le=500000)
    note: str = "Post-stabilization trauma referral"


class GrievanceRequest(BaseModel):
    token_code: Optional[str] = None
    hospital_id: str
    issue_type: Literal[
        "REFUSED_ADMISSION", "DEPOSIT_DEMANDED", "NO_BED_EXCUSE", "BLOCKED_DISCHARGE"
    ]
    details: str


@app.get("/")
def root():
    return {"service": "pmrahat-golden-hour-api", "status": "ok"}


@app.get("/api/v1/health")
def health():
    with get_conn() as conn:
        conn.execute("SELECT 1")
    return {"status": "ok", "db": "connected", "ts": int(time.time())}


@app.get("/api/v1/bootstrap-pack")
def bootstrap_pack():
    snap = fetch_snapshot()
    return {
        "schema_version": 1,
        "synced_at": snap["server_ts"],
        "hospitals": snap["hospitals"],
        "police_stations": snap["police_stations"],
    }


@app.get("/api/v1/dashboard")
def get_dashboard():
    return fetch_snapshot()


@app.post("/api/v1/match")
def match_hospitals(req: MatchRequest):
    snap = fetch_snapshot()
    return rank_hospitals(
        req.lat, req.lng, req.triage_level, snap["hospitals"], snap["police_stations"], snap["server_ts"]
    )


@app.post("/api/v1/hospitals/{hospital_id}/readiness")
async def update_readiness(hospital_id: str, req: ReadinessUpdate):
    now = int(time.time())
    with get_conn() as conn:
        row = conn.execute("SELECT * FROM public.hospitals WHERE id = %s", (hospital_id,)).fetchone()
        if not row:
            raise HTTPException(404, "Hospital not found")
        has_ct = row["has_ct"] if req.has_ct is None else req.has_ct
        has_ot = row["has_ot"] if req.has_ot is None else req.has_ot
        has_bb = row["has_blood_bank"] if req.has_blood_bank is None else req.has_blood_bank
        conn.execute(
            """
            UPDATE public.hospitals
            SET trauma_beds_open = %s, icu_beds_open = %s, has_ct = %s, has_ot = %s,
                has_blood_bank = %s, last_readiness_ts = %s
            WHERE id = %s
            """,
            (req.trauma_beds_open, req.icu_beds_open, has_ct, has_ot, has_bb, now, hospital_id),
        )
    await manager.broadcast_snapshot()
    return {"ok": True, "hospital_id": hospital_id, "updated_at": now}


@app.post("/api/v1/tokens/intake")
async def intake_token(req: TokenIntakeRequest):
    pkt = req.packet
    token_code = pkt.get("token_code")
    if not token_code or not isinstance(token_code, str):
        raise HTTPException(400, "Missing token_code in packet")

    now = int(time.time())
    accident = pkt.get("accident", {})
    victim = pkt.get("victim", {})
    helper = pkt.get("rah_veer_helper", {})
    routing = pkt.get("routing", {})

    triage = victim.get("triage_level", "LIFE_THREATENING")
    stab_hrs = 48 if triage == "LIFE_THREATENING" else 24
    tms_id = f"TMS2-DEMO-{secrets.token_hex(3).upper()}"
    edar_id = f"EDAR-DEMO-{secrets.token_hex(3).upper()}"
    primary_id = routing.get("primary_hospital_id") or "HFR-DEMO-003"
    secondary_id = routing.get("secondary_hospital_id")

    with get_conn() as conn:
        if not conn.execute("SELECT 1 FROM public.hospitals WHERE id = %s", (primary_id,)).fetchone():
            raise HTTPException(400, f"Unknown primary_hospital_id: {primary_id}")

        cur = conn.execute(
            """
            INSERT INTO public.cases (
                token_code, tms_treatment_id, edar_ref_id, created_at, accident_ts,
                lat, lng, mechanism, identity_status, triage_level,
                stabilization_window_hrs, edar_deadline_ts, edar_status,
                plan_type, primary_hospital_id, current_hospital_id, secondary_hospital_id,
                mapped_police_station, rah_veer_present, rah_veer_consent,
                cumulative_cap_inr, spent_inr, remaining_inr, expires_at, status, packet_json
            ) VALUES (
                %s, %s, %s, %s, %s,
                %s, %s, %s, %s, %s,
                %s, %s, 'PENDING_POLICE',
                %s, %s, %s, %s,
                %s, %s, %s,
                %s, 0, %s, %s, 'BAY_RESERVED', %s
            )
            ON CONFLICT (token_code) DO NOTHING
            """,
            (
                token_code,
                tms_id,
                edar_id,
                now,
                now,
                float(accident.get("lat", 22.4732)),
                float(accident.get("lng", 88.0121)),
                accident.get("mechanism", "TWO_WHEELER_COLLISION"),
                victim.get("identity_status", "UNCONSCIOUS_UNKNOWN"),
                triage,
                stab_hrs,
                now + stab_hrs * 3600,
                routing.get("plan_type", "DIRECT"),
                primary_id,
                primary_id,
                secondary_id,
                accident.get("mapped_police_station", "PS_DEMO_NH16_WEST"),
                bool(helper.get("present", False)),
                bool(helper.get("consent_to_record_reward", False)),
                CUMULATIVE_CAP_INR,
                CUMULATIVE_CAP_INR,
                now + SEVEN_DAYS_SEC,
                json.dumps(pkt),
            ),
        )
        is_duplicate = cur.rowcount == 0
        row = conn.execute("SELECT * FROM public.cases WHERE token_code = %s", (token_code,)).fetchone()

    if not is_duplicate:
        await manager.broadcast_snapshot()
    return {"duplicate": is_duplicate, "case": format_case(row)}


@app.post("/api/v1/cases/{token_code}/status")
async def update_case_status(token_code: str, req: CaseStatusUpdate):
    with get_conn() as conn:
        cur = conn.execute("UPDATE public.cases SET status = %s WHERE token_code = %s", (req.status, token_code))
        if cur.rowcount == 0:
            raise HTTPException(404, "Case not found")
    await manager.broadcast_snapshot()
    return {"ok": True}


@app.post("/api/v1/cases/{token_code}/edar")
async def update_edar(token_code: str, req: EdarUpdate):
    with get_conn() as conn:
        cur = conn.execute(
            "UPDATE public.cases SET edar_status = %s WHERE token_code = %s", (req.edar_status, token_code)
        )
        if cur.rowcount == 0:
            raise HTTPException(404, "Case not found")
    await manager.broadcast_snapshot()
    return {"ok": True}


@app.post("/api/v1/cases/{token_code}/transfer")
async def transfer_case(token_code: str, req: TransferRequest):
    now = int(time.time())
    with get_conn() as conn:
        case = conn.execute("SELECT * FROM public.cases WHERE token_code = %s", (token_code,)).fetchone()
        if not case:
            raise HTTPException(404, "Case not found")
        if case["current_hospital_id"] == req.to_hospital_id:
            raise HTTPException(400, "Destination hospital must differ from current hospital")
        if not conn.execute("SELECT 1 FROM public.hospitals WHERE id = %s", (req.to_hospital_id,)).fetchone():
            raise HTTPException(404, "Destination hospital not found")

        deductible = min(case["remaining_inr"], req.amount_billed_inr)
        overage = max(0, req.amount_billed_inr - case["remaining_inr"])
        new_spent = case["spent_inr"] + deductible
        new_rem = max(0, case["cumulative_cap_inr"] - new_spent)

        conn.execute(
            """
            INSERT INTO public.transfers (
                token_code, from_hospital_id, to_hospital_id,
                amount_billed_inr, remaining_after_inr, overage_inr, transferred_at, note
            ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
            """,
            (
                token_code,
                case["current_hospital_id"],
                req.to_hospital_id,
                req.amount_billed_inr,
                new_rem,
                overage,
                now,
                req.note,
            ),
        )
        conn.execute(
            """
            UPDATE public.cases
            SET current_hospital_id = %s, spent_inr = %s, remaining_inr = %s, status = 'TRANSFERRED'
            WHERE token_code = %s
            """,
            (req.to_hospital_id, new_spent, new_rem, token_code),
        )
    await manager.broadcast_snapshot()
    return {"ok": True, "remaining_inr": new_rem, "overage_inr": overage}


@app.post("/api/v1/grievances")
async def create_grievance(req: GrievanceRequest):
    now = int(time.time())
    with get_conn() as conn:
        hosp = conn.execute("SELECT * FROM public.hospitals WHERE id = %s", (req.hospital_id,)).fetchone()
        if not hosp:
            raise HTTPException(404, "Hospital not found")
        escalated_to = f"District GRO ({hosp['district']}) / District Collector (mParivahan PM-RAHAT)"
        row = conn.execute(
            """
            INSERT INTO public.grievances (token_code, hospital_id, issue_type, details, created_at, escalated_to, gro_phone)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            RETURNING id
            """,
            (req.token_code, req.hospital_id, req.issue_type, req.details, now, escalated_to, hosp["gro_phone"]),
        ).fetchone()
        new_score = max(0.30, round(hosp["compliance_score"] - 0.05, 2))
        conn.execute("UPDATE public.hospitals SET compliance_score = %s WHERE id = %s", (new_score, req.hospital_id))
    await manager.broadcast_snapshot()
    return {"ok": True, "grievance_id": row["id"], "escalated_to": escalated_to, "gro_phone": hosp["gro_phone"]}


@app.websocket("/ws/live")
async def ws_live(ws: WebSocket):
    await manager.connect(ws)
    try:
        await ws.send_json(fetch_snapshot())
        while True:
            await ws.receive_text()
    except (WebSocketDisconnect, Exception):
        manager.disconnect(ws)