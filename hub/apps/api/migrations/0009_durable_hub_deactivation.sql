ALTER TABLE hub_receipts
  ADD COLUMN deactivation_confirmed_at timestamptz;

-- Older releases contacted Commercial before persisting deactivated_at, so
-- every pre-existing local deactivation was already confirmed centrally.
UPDATE hub_receipts
SET deactivation_confirmed_at = deactivated_at
WHERE deactivated_at IS NOT NULL;

ALTER TABLE hub_receipts
  ADD CONSTRAINT hub_receipts_deactivation_state_check CHECK (
    (deactivated_at IS NULL AND deactivation_confirmed_at IS NULL) OR
    (deactivated_at IS NOT NULL AND (
      deactivation_confirmed_at IS NULL OR
      deactivation_confirmed_at >= deactivated_at
    ))
  );
