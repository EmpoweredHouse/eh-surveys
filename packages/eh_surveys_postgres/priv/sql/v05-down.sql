DROP TABLE @schema@.eh_surveys_submission_timestamps;
-- next
DROP FUNCTION @schema@.eh_surveys_protect_timestamp();
-- next
UPDATE @schema@.eh_surveys_schema_version SET version = 4;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version DROP CONSTRAINT eh_surveys_schema_version_supported;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version ADD CONSTRAINT eh_surveys_schema_version_supported
  CHECK (version IN (1, 2, 3, 4));
