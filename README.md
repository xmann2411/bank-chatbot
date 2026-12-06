# Banka Demo – banking chatbot

[![Tests](https://github.com/xmann2411/bank-chatbot/actions/workflows/tests.yml/badge.svg)](https://github.com/xmann2411/bank-chatbot/actions/workflows/tests.yml)

🇭🇷 [Hrvatska verzija](README.hr.md)

A chatbot for a fictional Croatian bank that answers questions from the bank's documents (PDF, Word and web pages), calculates monthly payments for cash and housing loans, and converts currencies using the Croatian National Bank (HNB) exchange-rate API. The language model only reads the customer's message: interest rates come from a rate table and every number is computed by deterministic code, so the bot cannot invent a rate or a payment. Every model step has a rule-based fallback, so the bot works fully without an API key and keeps answering when the model is unavailable.

<!-- GIF -->

## Architecture

Every message goes through the same steps in [`bankbot/agent.py`](bankbot/agent.py):

```mermaid
flowchart TD
    M([Customer message]) --> C{"Reply to a<br/>'Did you mean…?' question?"}
    C -- yes --> P["Use the chosen option<br/>as the message"]
    C -- no --> T["Fix typos<br/>spelling.py · rules mode only"]
    P --> T
    T --> O{"Short answer to the bot's<br/>open question?<br/>yes / no, amount after an FX rate"}
    O -- yes --> D
    O -- no --> I["Detect intent<br/>LLM, or rules in nlu.py"]
    I --> CL{Clear enough?}
    CL -- no --> Q["Ask 'Did you mean…?'<br/>options + buttons"]
    CL -- yes --> D{Dispatch}
    D --> CALC["Loan calculator<br/>calculator_agent.py"]
    D --> RAG["Bank Q&A<br/>info_agent.py"]
    D --> FX["Exchange rates<br/>fx_agent.py"]
    D --> FIX["Greeting / thanks<br/>fixed text"]
    CALC --> RATES[("rates.json<br/>+ annuity formula")]
    RAG --> IDX[("index.json · 83 chunks<br/>BM25 → top 3")]
    FX --> HNB[("api.hnb.hr")]
    CALC & RAG & FX & FIX --> OUT([Reply + quick-reply buttons])
    Q --> OUT
```

The bot asks a clarifying question when an uncertain typo fix would change the answer, when a message mentions a loan without saying whether the customer wants a calculation or information, or when document search finds only a partial match. The customer's choice comes back in through the first step. Conversation state (collected loan details, the last calculation, the bot's open question) lives in a `Conversation` object, stored in Redis for the web chat.

## Design decisions

**1. The LLM extracts parameters; the math is deterministic**
- *What:* the model only pulls the loan type, amount, term and citizenship out of the message. The interest rate is looked up in [`data/rates.json`](data/rates.json) and the payment comes from the annuity formula in [`calculator.py`](bankbot/calculator.py).
- *Why:* a bank cannot quote a rate or a payment that a model made up. Code also validates limits (amount, term, housing loans for citizens only) before anything is calculated.
- *Trade-off:* rates and rules are maintained by hand in a file, and the bot can only answer number questions its formulas cover.

**2. Every LLM step has a rule-based version**
- *What:* each model call goes through `llm.ask(task, …, simulate=…)` in [`llm.py`](bankbot/llm.py). Without an API key, or when the call fails or returns unusable output, the `simulate` function answers with rules instead.
- *Why:* the bot runs and can be tested without a key or network, CI never spends money, and a model outage degrades answers instead of breaking the chat.
- *Trade-off:* two code paths to maintain and test, and the rules understand paraphrases much worse than a model.

**3. BM25 instead of a vector database**
- *What:* documents are split into chunks by heading once, at ingest time. Questions are matched with BM25 keyword scoring in [`retrieval.py`](bankbot/retrieval.py), with Croatian suffix stripping and a coverage threshold for "I don't know".
- *Why:* the knowledge base is 83 chunks from 12 documents of banking terminology. At that size BM25 answers in milliseconds in-process, needs no embedding model or extra service, gives the same result every time, and shows why a chunk won.
- *Trade-off:* no semantic matching. Synonyms and an English-to-Croatian glossary are maintained by hand. With thousands of chunks or many paraphrased questions, a hybrid of BM25 and embeddings would be the next step.

**4. A Redis lock per conversation**
- *What:* the web server handles each message inside `store.lock(session_id)` in [`web/sessions.py`](web/sessions.py): load the state, reply, save the state.
- *Why:* two messages from the same conversation (a double click, two browser tabs) must not run at the same time and overwrite each other's state. A Redis lock works across processes and servers, and expires after 30 seconds if a worker crashes.
- *Trade-off:* a second message waits for the first, and Redis becomes another component to run. Without it the server falls back to in-memory sessions, which do not survive a restart.

## Features

- Answers about the bank from PDF, Word and web pages, with the source of each answer
- Loan calculator: asks for missing details, checks limits and citizenship rules, gives the monthly payment, and on request the total cost and a repayment schedule (also as CSV)
- HNB exchange rates and currency conversion; loans requested in a foreign currency are converted to EUR
- Croatian and English, typo correction and "Did you mean…?" questions with buttons
- Web chat embedded in a demo bank website: typing indicator, quick replies, mobile layout, conversations expire after 30 minutes of inactivity
- Conversations stored in Redis, every turn written to an audit log
- 67 unit tests and 75 scripted conversations, run in GitHub Actions on every push

## Quick start

Requires **Python 3.12+** and Git.

```bash
git clone https://github.com/xmann2411/bank-chatbot.git
cd bank-chatbot
python -m venv .venv
```

Activate the environment:

| Terminal | Command |
|---|---|
| Windows PowerShell | `.venv\Scripts\Activate.ps1` |
| Windows cmd | `.venv\Scripts\activate.bat` |
| macOS / Linux | `source .venv/bin/activate` |

Install and run:

```bash
pip install -r requirements.txt
python chat.py
```

Try `gotovinski kredit 10000 eur na 3 godine`, `koji je tečaj dolara` or `how can I block my card`. Type `izlaz` to quit. The knowledge base is already built, so nothing else needs preparing.

**Web chat:**

```bash
python -m web.app
```

Open http://localhost:5000/ for the demo bank website with the chat button in the corner, or `/asistent.html` for a full-page chat. If port 5000 is taken (macOS uses it for AirPlay), start with `PORT=5001`.

### Run with Docker

The whole app (gunicorn) and Redis in containers, no Python setup needed. Docker Desktop must be running.

```bash
docker compose up -d --build
```

Open http://localhost:8000/. http://localhost:8000/api/health returns `"sessions": "redis"`. Logs: `docker compose logs -f app`. Stop with `docker compose down`. The container runs in rules mode unless `ANTHROPIC_API_KEY` is set in `.env`.

For activation errors in PowerShell and other common problems, see [Česti problemi](README.hr.md#česti-problemi) in the Croatian README.

## Configuration

Everything is optional. Create `.env` from the template (`cp .env.example .env`, or `copy` on Windows):

| Variable | Purpose |
|---|---|
| `ANTHROPIC_API_KEY` | Claude API key. Without it the bot runs in rules mode. |
| `ANTHROPIC_MODEL` | Model to use (default `claude-opus-5-5`) |
| `REDIS_URL` | Where web chat conversations are stored, e.g. `redis://localhost:6379/0` |

`.env` is git-ignored. Restart the chat or server after changing it.

**Redis:** start only Redis with `docker compose up -d redis` (Docker Desktop must be running), set `REDIS_URL`, and start the server. It prints `Sesije: Redis (...)`, and http://localhost:5000/api/health returns `"sessions": "redis"`. Without Redis, conversations are kept in memory and lost on restart.

### Web API

| | |
|---|---|
| `POST /api/session` | new conversation → `{session_id, greeting, mode}` |
| `POST /api/chat` | `{session_id, message}` → `{reply, quick_replies}` |
| `GET /api/schedule/<session_id>.csv` | repayment schedule of the last calculation |
| `GET /api/health` | mode and where sessions are stored (`redis` / `memory`) |

## Tests

Tests and the knowledge-base scripts need the development packages (`requirements-dev.txt` includes `requirements.txt`; installation takes a few minutes):

```bash
pip install -r requirements-dev.txt
python -m unittest
```

Four tests run against a real Redis only when `REDIS_TEST_URL` is set (database 15 keeps them apart from real conversations):

```bash
REDIS_TEST_URL=redis://localhost:6379/15 python -m unittest
```

`scripts/run_scenarios.py` runs 75 scripted conversations (loans, currency conversion, exchange rates, bank questions, English, off-topic questions, typos, clarifications) and checks that each reply contains what it must, for example `292,02 EUR`:

```bash
python -m scripts.run_scenarios                   # all conversations
python -m scripts.run_scenarios --group kredit    # one group
python -m scripts.run_scenarios --only-failed     # failures only
python -m scripts.run_scenarios --out report.md   # write a report
```

The same conversations run inside `python -m unittest` with a fake exchange-rate list. [GitHub Actions](.github/workflows/tests.yml) runs everything on Ubuntu with Python 3.12 and 3.14 and a real Redis on every push and pull request.

## Project structure

```
chat.py                       terminal chat
web/app.py                    web server: demo bank website + chat API
web/sessions.py               conversation storage: Redis or memory
web/static/                   chat widget (JS, CSS)
bankbot/agent.py              message flow from the diagram above
bankbot/calculator_agent.py   loan calculator conversation
bankbot/calculator.py         rate lookup, annuity, repayment schedule
bankbot/info_agent.py         bank Q&A: search + answer
bankbot/retrieval.py          chunking and BM25 search
bankbot/fx_agent.py, fx.py    exchange rates, HNB API
bankbot/llm.py                model calls with rule-based fallback
bankbot/nlu.py                rules: intent, amounts, terms, language
bankbot/spelling.py           typo correction
bankbot/clarify.py            "Did you mean…?" questions
scripts/                      ingest, scrape, scripted conversations, demo data
data/rates.json               interest rates and loan limits
data/raw/                     source documents and the demo bank website
data/knowledge/, index.json   knowledge base (markdown and chunks)
tests/                        tests
Dockerfile, gunicorn.conf.py  app image and production server settings
docker-compose.yml            app + Redis
```

The knowledge base is rebuilt (after `pip install -r requirements-dev.txt`) with `python -m scripts.ingest` (PDF and Word) and `python -m scripts.scrape` (web pages). The Croatian README describes the pipeline, the calculator rules and the demo data in more detail.
