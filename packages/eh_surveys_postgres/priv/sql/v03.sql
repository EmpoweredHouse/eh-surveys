CREATE TABLE @schema@.eh_surveys_tombstones (
  submission_id text PRIMARY KEY CHECK (submission_id <> ''),
  definition_slug text NOT NULL CHECK (definition_slug ~ '^[a-z][a-z0-9_]{0,63}$'),
  definition_version integer NOT NULL CHECK (definition_version > 0),
  assurance text NOT NULL CHECK (assurance IN ('plain','sealed','signed','timestamped','qualified')),
  digest text CHECK (digest ~ '^[a-z0-9_]+:[0-9a-f]+$'),
  submitted_at timestamptz(6) NOT NULL,
  received_at timestamptz(6),
  erased_at timestamptz(6) NOT NULL,
  ground text NOT NULL CHECK (ground <> '')
);
-- next
CREATE INDEX eh_surveys_tombstones_erased ON @schema@.eh_surveys_tombstones(erased_at);
-- next
CREATE INDEX eh_surveys_tombstones_definition
  ON @schema@.eh_surveys_tombstones(definition_slug, definition_version);
-- next
CREATE FUNCTION @schema@.eh_surveys_protect_tombstone() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  RAISE EXCEPTION 'tombstone is written once' USING ERRCODE = '23514';
END $$;
-- next
CREATE TRIGGER eh_surveys_tombstone_immutable BEFORE UPDATE OR DELETE ON @schema@.eh_surveys_tombstones
  FOR EACH ROW EXECUTE FUNCTION @schema@.eh_surveys_protect_tombstone();
-- next
CREATE TRIGGER eh_surveys_truncate_forbidden BEFORE TRUNCATE ON @schema@.eh_surveys_tombstones
  FOR EACH STATEMENT EXECUTE FUNCTION @schema@.eh_surveys_no_truncate();
-- next
ALTER TABLE @schema@.eh_surveys_schema_version DROP CONSTRAINT eh_surveys_schema_version_supported;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version
  ADD CONSTRAINT eh_surveys_schema_version_supported CHECK (version IN (1, 2, 3));
-- next
UPDATE @schema@.eh_surveys_schema_version SET version = 3;
