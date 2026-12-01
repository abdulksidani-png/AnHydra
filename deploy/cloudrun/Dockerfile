# AnHydra scoring API for Google Cloud Run (public mode: no sign-in, no database).
# Built by deploy/cloudrun/deploy.sh from the repo root, after the model bundle has been
# copied into data/ and the server's package list into server-freeze.txt.
FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 HF_HOME=/opt/hf
WORKDIR /srv/app

COPY server-freeze.txt /tmp/server-freeze.txt

# CPU-only PyTorch keeps the image small; Cloud Run has no GPU on the free tier.
# Same torch version as the server when that wheel exists, so embeddings match.
RUN TV=$(grep -iE '^torch==' /tmp/server-freeze.txt | cut -d= -f3 | cut -d+ -f1); \
    pip install --index-url https://download.pytorch.org/whl/cpu "torch==${TV}" \
    || pip install --index-url https://download.pytorch.org/whl/cpu torch

# Same package versions as the Vultr server, so the saved scikit-learn models load cleanly.
# GPU-only packages, torch itself and the editable install line are skipped.
RUN grep -viE '^(torch|torchvision|torchaudio|triton|nvidia-|-e |tardiscreen)' /tmp/server-freeze.txt \
        | grep -v ' @ ' > /tmp/reqs.txt \
    && pip install -r /tmp/reqs.txt

COPY pyproject.toml README.md ./
COPY src ./src
COPY app ./app
RUN pip install --no-deps -e .

COPY data ./data

# Bake the protein language model into the image so a cold start never downloads it.
RUN python -c "import joblib; from transformers import AutoTokenizer, AutoModel; \
n = joblib.load('data/models.joblib')['model_name']; \
AutoTokenizer.from_pretrained(n); AutoModel.from_pretrained(n); print('cached', n)"

ENV HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 PUBLIC_ACCESS=true APP_ENV=production
CMD exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8080}
