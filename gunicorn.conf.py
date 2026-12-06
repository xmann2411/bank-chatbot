"""Postavke gunicorna, produkcijskog servera za web/app.py (koristi se u Dockeru).

Gunicorn ovu datoteku sam učita kad se pokrene iz korijena projekta:

    gunicorn web.app:app

Na Windowsima gunicorn ne radi; lokalno se server pokreće s python -m web.app.
"""

import os

bind = f"0.0.0.0:{os.getenv('PORT', '8000')}"

# Workeri su zasebni procesi i ne dijele memoriju. Bez Redisa bi poruke istog
# razgovora mogle završiti u različitim procesima i bot bi "zaboravio" razgovor,
# pa tada radi samo jedan worker.
workers = int(os.getenv("WEB_WORKERS") or (2 if os.getenv("REDIS_URL") else 1))

# Dretve unutar workera: dok jedna poruka čeka model ili HNB, druga se obrađuje.
worker_class = "gthread"
threads = int(os.getenv("WEB_THREADS", "4"))

# Poziv modela zna potrajati; nakon ovoliko sekundi gunicorn restarta zaglavljeni worker.
timeout = 120

# Logovi na standardni izlaz, da ih vidi `docker compose logs`.
accesslog = "-"
errorlog = "-"
