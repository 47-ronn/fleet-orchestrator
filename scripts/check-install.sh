#!/usr/bin/env sh
# Wrapper: audit all AI harnesses (see setup-fleet.sh).
exec "$(dirname "$0")/setup-fleet.sh" "${1:-check}"
