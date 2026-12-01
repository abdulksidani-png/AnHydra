#!/usr/bin/env bash
# Copy the runtime files AnHydra needs off the old Vultr server into this repo checkout.
# Run from the repo root in Cloud Shell:  bash deploy/cloudrun/fetch_from_vultr.sh
# You will be asked for the server's root password (or SSH key passphrase) once.
set -euo pipefail

H="${1:-root@64.177.42.245}"
CTL="/tmp/anhydra-ssh-$$"

ssh -o StrictHostKeyChecking=accept-new -o ControlMaster=yes -o ControlPath="$CTL" -o ControlPersist=600 -fN "$H"
trap 'ssh -o ControlPath="$CTL" -O exit "$H" 2>/dev/null || true' EXIT
R() { ssh -o ControlPath="$CTL" "$H" "$@"; }
C() { scp -o ControlPath="$CTL" "$@"; }

D=$(R 'f=$(find / -path /proc -prune -o -name models.joblib -path "*data*" -print 2>/dev/null | head -1); dirname "$(dirname "$f")"')
[ -n "$D" ] && [ "$D" != "." ] || { echo "Could not find data/models.joblib on the server"; exit 1; }
echo "App directory on server: $D"

mkdir -p data site
C "$H:$D/data/models.joblib" data/
R "test -f $D/data/families.csv" && C "$H:$D/data/families.csv" data/ || echo "(no families.csv, skipping)"

SITE=/var/www/anhydra-site
R "test -f $SITE/index.html" || SITE=$(R "dirname \$(grep -rl --include=index.html -i anhydra /var/www 2>/dev/null | head -1)")
echo "Site directory on server: $SITE"
C -r "$H:$SITE/." site/

C "$H:$D/.env" server.env
R "cd $D && if [ -x .venv/bin/pip ]; then .venv/bin/pip freeze; elif [ -x venv/bin/pip ]; then venv/bin/pip freeze; else pip3 freeze; fi" > server-freeze.txt

echo
ls -lh data/models.joblib site/index.html server.env server-freeze.txt
echo "Got everything. Next: bash deploy/cloudrun/deploy.sh"
