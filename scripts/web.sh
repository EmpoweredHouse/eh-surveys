#!/usr/bin/env bash
# The optional HTTP package. No database and no server: the router is mounted
# in a test conn, and the suite runs against the core's in-memory store.
set -euo pipefail
cd "$(dirname "$0")/../packages/eh_surveys_web"
mix deps.get
MIX_ENV=test mix gates
