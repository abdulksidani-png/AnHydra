#!/usr/bin/env bash
# Deploy AnHydra to Google Cloud Run (scoring API) and Firebase Hosting (the site).
# Run from the repo root in Google Cloud Shell, after fetch_from_vultr.sh has copied the files:
#   bash deploy/cloudrun/fetch_from_vultr.sh && bash deploy/cloudrun/deploy.sh
set -euo pipefail

REGION=us-east1
SERVICE=anhydra-api
PROJECT=$(gcloud config get-value project 2>/dev/null)
[ -n "$PROJECT" ] || { echo "Run: gcloud config set project YOUR_PROJECT_ID"; exit 1; }

for f in data/models.joblib server-freeze.txt server.env site/index.html; do
  [ -f "$f" ] || { echo "Missing $f. Run: bash deploy/cloudrun/fetch_from_vultr.sh"; exit 1; }
done
KEY=$(grep -E '^GEMINI_API_KEY=' server.env | head -1 | cut -d= -f2- | tr -d "\"' ")
[ -n "$KEY" ] || echo "Note: no GEMINI_API_KEY in server.env; scores will work, explanations will not."

echo "== Turning on the Google Cloud services (one time)"
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com firebasehosting.googleapis.com --project "$PROJECT"

echo "== Building and deploying the scoring API (about 10 minutes the first time)"
cp deploy/cloudrun/Dockerfile Dockerfile
cp deploy/cloudrun/gcloudignore .gcloudignore
gcloud run deploy "$SERVICE" --source . --project "$PROJECT" --region "$REGION" \
  --allow-unauthenticated --memory 2Gi --cpu 1 --min-instances 0 --max-instances 2 \
  --concurrency 4 --timeout 60 \
  --set-env-vars "PUBLIC_ACCESS=true,APP_ENV=production,GEMINI_API_KEY=${KEY}"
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
