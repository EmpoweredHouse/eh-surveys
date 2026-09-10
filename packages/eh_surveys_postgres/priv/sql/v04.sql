CREATE INDEX eh_surveys_submissions_results
  ON @schema@.eh_surveys_submissions(definition_slug, submitted_at, id);
-- next
ALTER TABLE @schema@.eh_surveys_schema_version DROP CONSTRAINT eh_surveys_schema_version_supported;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version
  ADD CONSTRAINT eh_surveys_schema_version_supported CHECK (version IN (1, 2, 3, 4));
-- next
UPDATE @schema@.eh_surveys_schema_version SET version = 4;
