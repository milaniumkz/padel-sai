ALTER TABLE club_settings ADD COLUMN IF NOT EXISTS bonus_rounding text NOT NULL DEFAULT 'floor' CHECK(bonus_rounding IN ('floor','nearest','ceil'));
ALTER TABLE club_settings ADD COLUMN IF NOT EXISTS cancel_bonus_policy text NOT NULL DEFAULT 'restore_unexpired' CHECK(cancel_bonus_policy IN ('restore_unexpired','keep'));
ALTER TABLE club_settings ADD COLUMN IF NOT EXISTS no_show_bonus_policy text NOT NULL DEFAULT 'keep' CHECK(no_show_bonus_policy IN ('restore_unexpired','keep'));
ALTER TABLE club_settings ADD COLUMN IF NOT EXISTS refund_bonus_policy text NOT NULL DEFAULT 'restore_unexpired' CHECK(refund_bonus_policy IN ('restore_unexpired','keep'));
ALTER TABLE appointments ADD COLUMN IF NOT EXISTS refunded_at timestamptz;
ALTER TABLE appointments ADD COLUMN IF NOT EXISTS refunded_by uuid REFERENCES staff(id);
ALTER TABLE appointments ADD COLUMN IF NOT EXISTS refund_reason varchar(160);
