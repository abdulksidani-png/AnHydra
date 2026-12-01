#!/usr/bin/env bash
# Deploy AnHydra to Google Cloud Run (scoring API) and Firebase Hosting (the site).
# Run from the repo root in Google Cloud Shell, after fetch_from_vultr.sh has copied the files:
#   bash deploy/cloudrun/fetch_from_vultr.sh
#   bash deploy/cloudrun/setup_database.sh
#   bash deploy/cloudrun/deploy.sh
set -euo pipefail

REGION=us-east1
SERVICE=anhydra-api
PROJECT=$(gcloud config get-value project 2>/dev/null)
[ -n "$PROJECT" ] || { echo "Run: gcloud config set project YOUR_PROJECT_ID"; exit 1; }

for f in data/models.joblib server-freeze.txt server.env site/index.html; do
  [ -f "$f" ] || { echo "Missing $f. Run: bash deploy/cloudrun/fetch_from_vultr.sh"; exit 1; }
done
[ -f neon.env ] || { echo "Missing neon.env. Run: bash deploy/cloudrun/setup_database.sh"; exit 1; }

# Runtime settings: Auth0 and Gemini values from the old server, the database from Neon.
ENVFILE=$(mktemp); chmod 600 "$ENVFILE"; trap 'rm -f "$ENVFILE"' EXIT
python3 - "$ENVFILE" <<'PY'
import json, sys
def read(path):
    out = {}
    for line in open(path):
        line = line.strip()
        if "=" in line and not line.startswith("#"):
            k, v = line.split("=", 1)
            out[k.strip()] = v.strip().strip("'\"")
    return out
old, neon = read("server.env"), read("neon.env")
env = {k: old[k] for k in ("GEMINI_API_KEY", "AUTH0_ISSUER", "AUTH0_AUDIENCE", "AUTH0_CLAIM_NAMESPACE") if old.get(k)}
env.update(DATABASE_URL=neon["DATABASE_URL"], APP_ENV="production", PUBLIC_ACCESS="false", AUTH_DEV_ANONYMOUS="false")
missing = [k for k in ("AUTH0_ISSUER", "AUTH0_AUDIENCE", "AUTH0_CLAIM_NAMESPACE") if k not in env]
if missing:
    raise SystemExit("server.env is missing " + ", ".join(missing))
with open(sys.argv[1], "w") as f:
    for k, v in env.items():
        f.write(f"{k}: {json.dumps(v)}\n")
PY

echo "== Turning on the Google Cloud services (one time)"
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com firebasehosting.googleapis.com --project "$PROJECT"

# New projects: the default compute service account builds the image and needs Cloud Run Builder.
PNUM=$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')
gcloud projects add-iam-policy-binding "$PROJECT" --condition=None --quiet \
  --member="serviceAccount:${PNUM}-compute@developer.gserviceaccount.com" \
  --role=roles/run.builder >/dev/null

echo "== Building and deploying the scoring API (about 10 minutes the first time)"
cp deploy/cloudrun/Dockerfile Dockerfile
cp deploy/cloudrun/gcloudignore .gcloudignore
gcloud run deploy "$SERVICE" --source . --quiet --project "$PROJECT" --region "$REGION" \
  --allow-unauthenticated --memory 2Gi --cpu 1 --min-instances 0 --max-instances 2 \
  --concurrency 4 --timeout 60 --env-vars-file "$ENVFILE"
rm -f Dockerfile .gcloudignore

URL=$(gcloud run services describe "$SERVICE" --region "$REGION" --project "$PROJECT" --format='value(status.url)')
echo "== API is at $URL; checking /health (the first call can take ~30 s)"
curl -fsS --max-time 90 "$URL/health" && echo

echo "== Publishing the site to Firebase Hosting"
command -v firebase >/dev/null || npm install -g firebase-tools >/dev/null
firebase projects:list >/dev/null 2>&1 || firebase login --no-localhost
firebase projects:addfirebase "$PROJECT" >/dev/null 2>&1 || true
cp deploy/cloudrun/firebase.json firebase.json
firebase deploy --only hosting --project "$PROJECT" --non-interactive
rm -f firebase.json

echo
echo "Done. Open https://$PROJECT.web.app, screen a sequence, then add anhydra.work"
echo "under Firebase console > Hosting > Add custom domain."
