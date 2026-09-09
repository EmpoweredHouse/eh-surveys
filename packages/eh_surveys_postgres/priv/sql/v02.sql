ALTER TABLE @schema@.eh_surveys_submissions ADD COLUMN dedup_key text CHECK (dedup_key <> '');
-- next
CREATE UNIQUE INDEX eh_surveys_submissions_one_per
  ON @schema@.eh_surveys_submissions(definition_slug, dedup_key) WHERE dedup_key IS NOT NULL;
-- next
CREATE TABLE @schema@.eh_surveys_invitations (
  id text PRIMARY KEY CHECK (id <> ''),
  definition_slug text NOT NULL CHECK (definition_slug ~ '^[a-z][a-z0-9_]{0,63}$'),
  definition_version integer CHECK (definition_version > 0),
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[a-z0-9_]+:[0-9a-f]+$'),
  subject_ref text, operator_ref text,
  identity_method text NOT NULL CHECK (identity_method <> ''),
  scope bytea,
  one_per text NOT NULL CHECK (one_per IN ('none','subject','key')),
  one_per_key text CHECK (one_per_key <> ''),
  max_uses integer NOT NULL CHECK (max_uses > 0),
  uses_remaining integer NOT NULL CHECK (uses_remaining >= 0),
  created_at timestamptz(6) NOT NULL,
  expires_at timestamptz(6) NOT NULL,
  revoked_at timestamptz(6),
  CHECK (uses_remaining <= max_uses),
  CHECK (expires_at > created_at),
  CHECK ((one_per = 'key') = (one_per_key IS NOT NULL)),
  CHECK (one_per <> 'subject' OR subject_ref IS NOT NULL)
);
-- next
CREATE INDEX eh_surveys_invitations_expiry ON @schema@.eh_surveys_invitations(expires_at);
-- next
CREATE INDEX eh_surveys_invitations_definition ON @schema@.eh_surveys_invitations(definition_slug);
-- next
CREATE TRIGGER eh_surveys_truncate_forbidden BEFORE TRUNCATE ON @schema@.eh_surveys_invitations
  FOR EACH STATEMENT EXECUTE FUNCTION @schema@.eh_surveys_no_truncate();
-- next
DO $marker$
DECLARE existing text;
BEGIN
  SELECT conname INTO existing FROM pg_constraint
    WHERE conrelid = '@schema@.eh_surveys_schema_version'::regclass AND contype = 'c'
      AND pg_get_constraintdef(oid) = 'CHECK ((version = 1))';
  IF existing IS NOT NULL THEN
    EXECUTE format('ALTER TABLE @schema@.eh_surveys_schema_version DROP CONSTRAINT %I', existing);
  END IF;
END $marker$;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version
  ADD CONSTRAINT eh_surveys_schema_version_supported CHECK (version IN (1, 2));
-- next
UPDATE @schema@.eh_surveys_schema_version SET version = 2;
