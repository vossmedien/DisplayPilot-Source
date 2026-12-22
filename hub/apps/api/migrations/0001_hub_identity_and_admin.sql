CREATE TABLE hub_identity (
  singleton_id smallint PRIMARY KEY DEFAULT 1 CHECK (singleton_id = 1),
  instance_id uuid NOT NULL UNIQUE,
  installed_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE admin_accounts (
  singleton_id smallint PRIMARY KEY DEFAULT 1 CHECK (singleton_id = 1),
  id uuid NOT NULL UNIQUE,
  email text NOT NULL,
  password_hash text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  password_changed_at timestamptz NOT NULL DEFAULT now(),
  CHECK (email = lower(email)),
  CHECK (length(password_hash) BETWEEN 32 AND 512)
);
