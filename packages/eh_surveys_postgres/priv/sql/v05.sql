CREATE TABLE @schema@.eh_surveys_submission_timestamps (
  submission_id text NOT NULL REFERENCES @schema@.eh_surveys_submissions(id),
  token_digest text NOT NULL CHECK (token_digest ~ '^[a-z0-9_]+:[0-9a-f]+$'),
  digest text NOT NULL CHECK (digest ~ '^[a-z0-9_]+:[0-9a-f]+$'),
  token bytea NOT NULL CHECK (octet_length(token) > 0),
  anchors bytea NOT NULL CHECK (octet_length(anchors) > 0),
  certificates bytea NOT NULL CHECK (octet_length(certificates) > 0),
  gen_time timestamptz(6) NOT NULL,
  stamped_at timestamptz(6) NOT NULL,
  PRIMARY KEY (submission_id, token_digest)
);
-- next
CREATE INDEX eh_surveys_submission_timestamps_gen_time
  ON @schema@.eh_surveys_submission_timestamps(gen_time);
-- next
CREATE FUNCTION @schema@.eh_surveys_protect_timestamp() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE parent record;
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT id, assurance, storage_state INTO parent FROM @schema@.eh_surveys_submissions
      WHERE id = NEW.submission_id FOR UPDATE;
    IF parent.id IS NULL THEN
      RAISE EXCEPTION 'timestamp parent is missing or not visible' USING ERRCODE = '23503';
    END IF;
    IF parent.assurance <> 'timestamped' THEN
      RAISE EXCEPTION 'timestamp requires a timestamped submission' USING ERRCODE = '23514';
    END IF;
    IF parent.storage_state <> 'finalized' THEN
      RAISE EXCEPTION 'timestamp requires a finalized submission' USING ERRCODE = '23514';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM @schema@.eh_surveys_submission_hashes
      WHERE submission_id = NEW.submission_id
        AND NEW.digest = algo || ':' || encode(digest, 'hex')) THEN
      RAISE EXCEPTION 'timestamp digest is not a digest of the submission it names' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'a stored timestamp is immutable' USING ERRCODE = '23514';
END $$;
-- next
CREATE TRIGGER eh_surveys_timestamp_append_only
  BEFORE INSERT OR UPDATE OR DELETE ON @schema@.eh_surveys_submission_timestamps
  FOR EACH ROW EXECUTE FUNCTION @schema@.eh_surveys_protect_timestamp();
-- next
CREATE TRIGGER eh_surveys_truncate_forbidden
  BEFORE TRUNCATE ON @schema@.eh_surveys_submission_timestamps
  FOR EACH STATEMENT EXECUTE FUNCTION @schema@.eh_surveys_no_truncate();
-- next
ALTER TABLE @schema@.eh_surveys_schema_version DROP CONSTRAINT eh_surveys_schema_version_supported;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version
  ADD CONSTRAINT eh_surveys_schema_version_supported CHECK (version IN (1, 2, 3, 4, 5));
-- next
UPDATE @schema@.eh_surveys_schema_version SET version = 5;
