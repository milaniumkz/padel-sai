CREATE TABLE IF NOT EXISTS push_devices(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_id uuid NOT NULL REFERENCES clients(id),
 session_hash char(64) NOT NULL REFERENCES sessions(token_hash),
 token text UNIQUE NOT NULL, platform text NOT NULL CHECK(platform IN ('android','ios')),
 active boolean NOT NULL DEFAULT true, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS push_delivery(
 notification_id uuid NOT NULL REFERENCES notifications(id), device_id uuid NOT NULL REFERENCES push_devices(id),
 attempts int NOT NULL DEFAULT 0, sent_at timestamptz, failed_at timestamptz, next_attempt_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(notification_id,device_id)
);
