ALTER TABLE @schema@.eh_surveys_definitions DROP COLUMN subject_required;
-- next
UPDATE @schema@.eh_surveys_schema_version SET version = 5;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version DROP CONSTRAINT eh_surveys_schema_version_supported;
-- next
ALTER TABLE @schema@.eh_surveys_schema_version ADD CONSTRAINT eh_surveys_schema_version_supported
  CHECK (version IN (1, 2, 3, 4, 5));
