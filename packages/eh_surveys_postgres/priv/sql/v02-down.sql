DROP TABLE @schema@.eh_surveys_invitations;
-- next
DROP INDEX @schema@.eh_surveys_submissions_one_per;
-- next
ALTER TABLE @schema@.eh_surveys_submissions DROP COLUMN dedup_key;
-- next
UPDATE @schema@.eh_surveys_schema_version SET version = 1;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version DROP CONSTRAINT eh_surveys_schema_version_supported;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version ADD CONSTRAINT eh_surveys_schema_version_supported
  CHECK (version = 1);
