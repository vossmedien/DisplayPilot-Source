ALTER TABLE hub_receipts
  ADD COLUMN receipt_type text NOT NULL DEFAULT 'perpetual'
    CHECK (receipt_type IN ('perpetual', 'trial')),
  ADD COLUMN trial_id_hash char(64),
  ADD COLUMN trial_started_at timestamptz,
  ADD COLUMN trial_ends_at timestamptz,
  ADD COLUMN deny_reason text,
  ADD COLUMN last_trusted_at timestamptz;

UPDATE hub_receipts
SET last_trusted_at = GREATEST(imported_at, issued_at)
WHERE last_trusted_at IS NULL;

ALTER TABLE hub_receipts
  ALTER COLUMN last_trusted_at SET NOT NULL,
  ALTER COLUMN last_trusted_at SET DEFAULT now(),
  ALTER COLUMN license_id_hash DROP NOT NULL,
  ALTER COLUMN purchased_at DROP NOT NULL,
  ALTER COLUMN update_eligible_until DROP NOT NULL;

ALTER TABLE hub_receipts
  ADD CONSTRAINT hub_receipts_entitlement_shape_check CHECK (
    (
      receipt_type = 'perpetual'
      AND license_id_hash IS NOT NULL
      AND purchased_at IS NOT NULL
      AND update_eligible_until IS NOT NULL
      AND trial_id_hash IS NULL
      AND trial_started_at IS NULL
      AND trial_ends_at IS NULL
      AND deny_reason IS NULL
    ) OR (
      receipt_type = 'trial'
      AND license_id_hash IS NULL
      AND purchased_at IS NULL
      AND update_eligible_until IS NULL
      AND trial_id_hash ~ '^[a-f0-9]{64}$'
      AND trial_started_at IS NOT NULL
      AND trial_ends_at > trial_started_at
      AND ((status = 'active' AND deny_reason IS NULL)
        OR (status = 'denied' AND deny_reason = 'trial_moved'))
    )
  );
