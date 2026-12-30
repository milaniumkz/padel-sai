CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE TABLE IF NOT EXISTS clients (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), phone varchar(16) UNIQUE NOT NULL CHECK(phone ~ '^\+[1-9][0-9]{7,14}$'),
 name varchar(100), language varchar(2) NOT NULL DEFAULT 'ru' CHECK(language IN ('ru','kk')),
 consents_at timestamptz, deleted_at timestamptz, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS staff (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), username varchar(80) UNIQUE NOT NULL, password_hash text NOT NULL,
 role text NOT NULL CHECK(role IN ('admin','reception')), active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS sessions (
 token_hash char(64) PRIMARY KEY, client_id uuid REFERENCES clients(id), staff_id uuid REFERENCES staff(id),
 expires_at timestamptz NOT NULL, revoked_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 CHECK ((client_id IS NULL) <> (staff_id IS NULL))
);
CREATE TABLE IF NOT EXISTS otp_challenges (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), phone varchar(16) NOT NULL, digest char(64) NOT NULL,
 expires_at timestamptz NOT NULL, attempts integer NOT NULL DEFAULT 0, consumed_at timestamptz,
 delivery_confirmed boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS otp_phone_idx ON otp_challenges(phone,created_at DESC);
CREATE TABLE IF NOT EXISTS throttle (
 bucket text NOT NULL, window_start timestamptz NOT NULL, hits integer NOT NULL DEFAULT 1, PRIMARY KEY(bucket,window_start)
);
CREATE TABLE IF NOT EXISTS club_settings (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton), cancellation_minutes integer NOT NULL DEFAULT 120 CHECK(cancellation_minutes >= 0),
 checkin_early_minutes integer NOT NULL DEFAULT 30 CHECK(checkin_early_minutes BETWEEN 0 AND 240),
 membership_cooldown_minutes integer NOT NULL DEFAULT 60 CHECK(membership_cooldown_minutes BETWEEN 1 AND 1440),
 bonus_rate_bps integer NOT NULL DEFAULT 0 CHECK(bonus_rate_bps BETWEEN 0 AND 10000),
 bonus_redeem_max_bps integer NOT NULL DEFAULT 0 CHECK(bonus_redeem_max_bps BETWEEN 0 AND 10000),
 bonus_validity_days integer NOT NULL DEFAULT 365 CHECK(bonus_validity_days BETWEEN 1 AND 3650),
 address text NOT NULL DEFAULT '', contact text NOT NULL DEFAULT '', configured boolean NOT NULL DEFAULT false
);
INSERT INTO club_settings(singleton) VALUES(true) ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS courts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name varchar(100) UNIQUE NOT NULL,
 type varchar(50) NOT NULL, active boolean NOT NULL DEFAULT true, price_kzt integer NOT NULL CHECK(price_kzt>=0),
 slot_minutes integer NOT NULL CHECK(slot_minutes BETWEEN 15 AND 240), open_minute integer NOT NULL CHECK(open_minute BETWEEN 0 AND 1439),
 close_minute integer NOT NULL CHECK(close_minute BETWEEN 1 AND 1440), CHECK(close_minute>open_minute)
);
CREATE TABLE IF NOT EXISTS appointments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), court_id uuid NOT NULL REFERENCES courts(id),
 client_id uuid REFERENCES clients(id), kind text NOT NULL CHECK(kind IN ('booking','block')),
 starts_at timestamptz NOT NULL, ends_at timestamptz NOT NULL,
 status text NOT NULL CHECK(status IN ('confirmed','visited','cancelled','no_show','blocked')),
 price_kzt integer NOT NULL DEFAULT 0 CHECK(price_kzt>=0), paid_at timestamptz,
 request_key varchar(100), created_at timestamptz NOT NULL DEFAULT now(), CHECK(ends_at>starts_at),
 CHECK((kind='booking' AND client_id IS NOT NULL AND status<>'blocked') OR (kind='block' AND client_id IS NULL AND status IN ('blocked','cancelled'))),
 EXCLUDE USING gist(court_id WITH =, tstzrange(starts_at,ends_at,'[)') WITH &&)
 WHERE (status IN ('confirmed','visited','blocked','no_show'))
);
CREATE UNIQUE INDEX IF NOT EXISTS booking_request_unique ON appointments(client_id,request_key) WHERE request_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS booking_client_idx ON appointments(client_id,starts_at DESC);
CREATE TABLE IF NOT EXISTS plans (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name varchar(100) UNIQUE NOT NULL,
 days integer NOT NULL CHECK(days BETWEEN 1 AND 3650),
 limit_type text NOT NULL CHECK(limit_type IN ('visits','minutes','unlimited')),
 allowance integer CHECK(allowance>0), active boolean NOT NULL DEFAULT true,
 CHECK((limit_type='unlimited')=(allowance IS NULL))
);
CREATE TABLE IF NOT EXISTS memberships (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_id uuid NOT NULL REFERENCES clients(id),
 plan_id uuid NOT NULL REFERENCES plans(id), plan_name varchar(100) NOT NULL,
 valid_from timestamptz NOT NULL, valid_until timestamptz NOT NULL, limit_type text NOT NULL CHECK(limit_type IN ('visits','minutes','unlimited')),
 allowance integer CHECK(allowance>0), remaining integer CHECK(remaining>=0), revoked_at timestamptz,
 CHECK(valid_until>valid_from), CHECK((limit_type='unlimited')=(allowance IS NULL AND remaining IS NULL)),
 CHECK(remaining<=allowance)
);
CREATE TABLE IF NOT EXISTS access_tokens (
 nonce_hash char(64) PRIMARY KEY, client_id uuid NOT NULL REFERENCES clients(id),
 expires_at timestamptz NOT NULL, used_at timestamptz, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS visits (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_id uuid NOT NULL REFERENCES clients(id),
 appointment_id uuid UNIQUE REFERENCES appointments(id), membership_id uuid REFERENCES memberships(id),
 staff_id uuid NOT NULL REFERENCES staff(id), consumed_units integer NOT NULL DEFAULT 0 CHECK(consumed_units>=0),
 source text NOT NULL CHECK(source IN ('qr','manual')), occurred_at timestamptz NOT NULL DEFAULT now(),
 CHECK(appointment_id IS NOT NULL OR membership_id IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS visits_client_idx ON visits(client_id,occurred_at DESC);
CREATE TABLE IF NOT EXISTS bonus_ledger (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_id uuid NOT NULL REFERENCES clients(id),
 staff_id uuid REFERENCES staff(id), appointment_id uuid REFERENCES appointments(id), delta integer NOT NULL CHECK(delta<>0),
 operation text NOT NULL CHECK(operation IN ('earn','redeem','adjust','expiry','reverse')),
 reason varchar(160) NOT NULL, request_key varchar(100) NOT NULL,
 expires_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(client_id,request_key)
);
CREATE UNIQUE INDEX IF NOT EXISTS bonus_earn_once ON bonus_ledger(appointment_id) WHERE operation='earn';
CREATE TABLE IF NOT EXISTS bonus_lots (
 ledger_id uuid PRIMARY KEY REFERENCES bonus_ledger(id), client_id uuid NOT NULL REFERENCES clients(id),
 remaining integer NOT NULL CHECK(remaining>=0), expires_at timestamptz NOT NULL
);
CREATE TABLE IF NOT EXISTS notifications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_id uuid NOT NULL REFERENCES clients(id),
 kind varchar(50) NOT NULL, body jsonb NOT NULL DEFAULT '{}', read_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 unique_key varchar(160) NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS audit (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, staff_id uuid REFERENCES staff(id),
 action varchar(80) NOT NULL, entity_type varchar(50) NOT NULL, entity_id uuid,
 detail jsonb NOT NULL DEFAULT '{}', created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS account_deletion_requests (
 client_id uuid PRIMARY KEY REFERENCES clients(id), requested_at timestamptz NOT NULL DEFAULT now(), processed_at timestamptz
);
CREATE TABLE IF NOT EXISTS whatsapp_session (
 session_name text PRIMARY KEY, ciphertext bytea NOT NULL, iv bytea NOT NULL, tag bytea NOT NULL,
 updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS bonus_allocations (
 debit_ledger_id uuid NOT NULL REFERENCES bonus_ledger(id), lot_id uuid NOT NULL REFERENCES bonus_lots(ledger_id),
 units integer NOT NULL CHECK(units>0), restored_at timestamptz,
 PRIMARY KEY(debit_ledger_id,lot_id)
);
