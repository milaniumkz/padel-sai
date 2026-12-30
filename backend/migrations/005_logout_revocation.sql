-- Revocation-only proof is derived from an existing high-entropy session hash;
-- the stored verifier is not a bearer token and cannot authenticate API calls.
ALTER TABLE sessions ADD COLUMN IF NOT EXISTS revocation_hash char(64);
UPDATE sessions SET revocation_hash = encode(sha256(convert_to(
  encode(sha256(convert_to('padel-sai-logout-v1:' || trim(token_hash),'UTF8')),'hex'),'UTF8')),'hex')
WHERE client_id IS NOT NULL AND revocation_hash IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS session_revocation_hash_idx ON sessions(revocation_hash)
WHERE revocation_hash IS NOT NULL;
