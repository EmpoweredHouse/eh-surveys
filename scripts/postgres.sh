#!/usr/bin/env bash
set -euo pipefail
: "${EH_SURVEYS_DATABASE_URL:?Set EH_SURVEYS_DATABASE_URL to a disposable PostgreSQL test database}"
cd "$(dirname "$0")/../packages/eh_surveys_postgres"
mix deps.get
MIX_ENV=test mix gates
