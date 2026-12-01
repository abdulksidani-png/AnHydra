#!/usr/bin/env bash
# Point AnHydra's account database at a free Neon Postgres and create its tables.
# Run from the repo root in Cloud Shell:  bash deploy/cloudrun/setup_database.sh
# Paste the Neon connection string when asked (it is not shown on screen or saved to history).
set -euo pipefail

read -rsp "Paste the Neon connection string, then press Enter: " RAW; echo
[ -n "$RAW" ] || { echo "Nothing pasted."; exit 1; }

URL=$(RAW="$RAW" python3 - <<'PY'
import os, re
from urllib.parse import urlsplit, urlunsplit, parse_qsl, urlencode
raw = os.environ["RAW"].strip().strip("'\"")
raw = re.sub(r"^psql\s+", "", raw).strip("'\"")
p = urlsplit(raw)
if p.scheme not in ("postgres", "postgresql", "postgresql+psycopg") or not p.hostname:
    raise SystemExit("That does not look like a postgresql:// connection string.")
q = dict(parse_qsl(p.query))
q.pop("channel_binding", None)
q["sslmode"] = "verify-full"
q["sslrootcert"] = "system"
print(urlunsplit(("postgresql+psycopg", p.netloc, p.path, urlencode(q), "")))
PY
)

echo "== Installing the migration tools"
python3 -m venv /tmp/anhydra-mig >/dev/null
/tmp/anhydra-mig/bin/pip install -q alembic "psycopg[binary]>=3.2" sqlalchemy fastapi

echo "== Creating the tables"
DATABASE_URL="$URL" PYTHONPATH=. /tmp/anhydra-mig/bin/alembic upgrade head

umask 077
printf 'DATABASE_URL=%s\n' "$URL" > neon.env
echo "Database ready. Saved the setting to neon.env (private, not uploaded to GitHub)."
echo "Next: bash deploy/cloudrun/deploy.sh"
