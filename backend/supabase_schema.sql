-- 1. Tables
CREATE TABLE IF NOT EXISTS public.police_stations (
    id              TEXT PRIMARY KEY,
    name            TEXT NOT NULL,
    district        TEXT NOT NULL,
    min_lat         DOUBLE PRECISION NOT NULL,
    max_lat         DOUBLE PRECISION NOT NULL,
    min_lng         DOUBLE PRECISION NOT NULL,
    max_lng         DOUBLE PRECISION NOT NULL,
    edar_desk_phone TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS public.hospitals (
    id                TEXT PRIMARY KEY,
    name              TEXT NOT NULL,
    tier              TEXT NOT NULL CHECK (tier IN ('DEEMED_PMJAY', 'PM_RAHAT_ONLY', 'PM_RAHAT_LITE')),
    specialty_class   TEXT NOT NULL CHECK (specialty_class IN ('TRAUMA', 'GENERAL_ACUTE', 'DENTAL_EYE', 'MATERNITY', 'STABILIZATION')),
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
);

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
);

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
);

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
);

-- 2. Lock down Supabase public PostgREST (anon/authenticated roles have zero policies).
-- FastAPI connects server-side with the privileged postgres role, which bypasses RLS.
ALTER TABLE public.police_stations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hospitals       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cases           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transfers       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.grievances      ENABLE ROW LEVEL SECURITY;

-- 3. Seed demo police stations & hospitals (idempotent)
INSERT INTO public.police_stations
    (id, name, district, min_lat, max_lat, min_lng, max_lng, edar_desk_phone)
VALUES
    ('PS_DEMO_NH16_WEST', '[DEMO] NH-16 West Highway PS', 'Howrah', 22.35, 22.55, 87.85, 88.10, '033-2661-0100'),
    ('PS_DEMO_NH16_EAST', '[DEMO] NH-16 East Corridor PS', 'Howrah', 22.50, 22.70, 88.10, 88.40, '033-2662-0100')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.hospitals (
    id, name, tier, specialty_class, lat, lng, phone, gro_phone,
    district, police_station_id, has_ct, has_ot, has_icu,
    has_ortho_neuro, has_blood_bank, trauma_beds_open, icu_beds_open,
    last_readiness_ts, compliance_score, is_demo_data
) VALUES
    ('HFR-DEMO-001', '[DEMO] VisionPlus Eye & Dental (PM-JAY)', 'DEEMED_PMJAY', 'DENTAL_EYE',
     22.490, 88.030, '033-2600-0001', '033-2661-9999', 'Howrah', 'PS_DEMO_NH16_WEST',
     FALSE, FALSE, FALSE, FALSE, FALSE, 0, 0, EXTRACT(EPOCH FROM NOW())::BIGINT - 300, 0.96, TRUE),
    ('HFR-DEMO-002', '[DEMO] HighwayCare First-Aid (PM-RAHAT Lite)', 'PM_RAHAT_LITE', 'STABILIZATION',
     22.460, 88.052, '033-2600-0002', '033-2661-9999', 'Howrah', 'PS_DEMO_NH16_WEST',
     FALSE, FALSE, FALSE, FALSE, FALSE, 3, 0, EXTRACT(EPOCH FROM NOW())::BIGINT - 240, 0.94, TRUE),
    ('HFR-DEMO-003', '[DEMO] Sub-Divisional Trauma Hospital (Deemed)', 'DEEMED_PMJAY', 'TRAUMA',
     22.535, 88.080, '033-2600-0003', '033-2661-9999', 'Howrah', 'PS_DEMO_NH16_WEST',
     TRUE, TRUE, TRUE, TRUE, TRUE, 2, 1, EXTRACT(EPOCH FROM NOW())::BIGINT - 360, 0.92, TRUE),
    ('HFR-DEMO-004', '[DEMO] GreenField Multi-Specialty (Stale Feed)', 'DEEMED_PMJAY', 'TRAUMA',
     22.405, 87.948, '033-2600-0004', '033-2661-9999', 'Howrah', 'PS_DEMO_NH16_WEST',
     TRUE, TRUE, TRUE, FALSE, TRUE, 3, 1, EXTRACT(EPOCH FROM NOW())::BIGINT - 18000, 0.72, TRUE),
    ('HFR-DEMO-005', '[DEMO] Apex Neuro-Trauma (PM-RAHAT Only)', 'PM_RAHAT_ONLY', 'TRAUMA',
     22.585, 88.235, '033-2600-0005', '033-2662-9999', 'Howrah', 'PS_DEMO_NH16_EAST',
     TRUE, TRUE, TRUE, TRUE, TRUE, 4, 2, EXTRACT(EPOCH FROM NOW())::BIGINT - 480, 0.95, TRUE),
    ('HFR-DEMO-006', '[DEMO] District Medical College TCF (Deemed)', 'DEEMED_PMJAY', 'TRAUMA',
     22.572, 88.295, '033-2600-0006', '033-2662-9999', 'Howrah', 'PS_DEMO_NH16_EAST',
     TRUE, TRUE, TRUE, TRUE, TRUE, 6, 3, EXTRACT(EPOCH FROM NOW())::BIGINT - 600, 0.97, TRUE)
ON CONFLICT (id) DO NOTHING;