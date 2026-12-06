# Image web aplikacije: stranica Banke Demo + chat API, pokrenuto gunicornom.
#
#   docker build -t bank-chatbot .
#   docker run -p 8000:8000 bank-chatbot          -> http://localhost:8000
#
# Uz Redis je lakše preko docker compose (vidi docker-compose.yml).

FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONIOENCODING=utf-8 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PORT=8000

WORKDIR /app

# Obični korisnik bez administratorskih prava; aplikacija ne radi kao root.
RUN useradd --create-home --uid 1000 app

# Prvo samo paketi: ovaj sloj se ponovno gradi tek kad se promijeni requirements.txt,
# a ne kod svake izmjene koda.
COPY requirements.txt .
RUN pip install -r requirements.txt

# Zatim kod. Pripada rootu, pa ga aplikacija može čitati, ali ne i mijenjati.
COPY . .

# Jedine mape u koje aplikacija piše: audit log, cache tečaja, CSV otplatnih planova.
RUN mkdir -p logs data/cache exports && chown -R app:app logs data/cache exports

USER app

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD ["python", "-c", "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:%s/api/health' % os.environ.get('PORT', '8000'), timeout=4)"]

CMD ["gunicorn", "web.app:app"]
