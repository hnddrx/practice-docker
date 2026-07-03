# Odoo 18 Docker Dev Environment

Local dev stack for custom module work (b2b_daily_briefing, b2b_cbp_7501_audit_odoo,
b2b_optical_character_recognition, account_ocr_ap_automation, etc.).

## Structure

```
docker/odoo18/
├── docker-compose.yml
├── Dockerfile              # odoo:18.0 + tesseract/poppler + AI/OCR python deps + debugpy
├── entrypoint-dev.sh       # wraps Odoo with debugpy + --dev=all (auto-reload)
├── requirements.txt        # openai, anthropic, google-generativeai, pytesseract, msal, debugpy...
├── config/
│   └── odoo.conf
├── nginx/
│   ├── nginx.conf          # reverse proxy, websocket/longpolling, gzip, static caching
│   └── certs/              # drop TLS cert/key here if you enable the HTTPS block
├── .vscode/
│   └── launch.json         # VS Code "attach" debug config → localhost:5678
├── extra-addons/           # put your custom modules here (git-cloned repos)
├── addons/                 # optional secondary addons path (e.g. OCA modules)
├── .env.example            # copy to .env and fill in secrets
└── .gitignore
```

## Setup

1. Copy env template:
   ```bash
   cp .env.example .env
   ```
   Fill in DB creds, ports, and any AI provider keys your modules need.

2. Drop your custom modules into `extra-addons/`, e.g.:
   ```
   extra-addons/b2b_daily_briefing/
   extra-addons/b2b_cbp_7501_audit_odoo/
   extra-addons/b2b_optical_character_recognition/
   extra-addons/account_ocr_ap_automation/
   ```

3. Build and start:
   ```bash
   docker compose up -d --build
   ```

4. Odoo is available two ways:
   - Through nginx (recommended): `http://localhost` (port 80, or `NGINX_HTTP_PORT` in `.env`)
   - Direct, bypassing nginx: `http://localhost:8069`

   Master password (already randomized in `config/odoo.conf`, used for
   create/backup/restore/drop database operations): `VjMetHCUI7TrTv0LHxgVdNeEqUAXBKe4`
   — rotate it yourself if this file ever leaves your machine (git, shared drive, etc).

## Common commands

```bash
# Tail logs
docker compose logs -f odoo

# Manual restart (rarely needed — --dev=reload does this for you on .py saves)
docker compose restart odoo

# Update a specific module
docker compose exec odoo odoo -c /etc/odoo/odoo.conf -u b2b_daily_briefing -d <your_db> --stop-after-init

# Install a module
docker compose exec odoo odoo -c /etc/odoo/odoo.conf -i b2b_cbp_7501_audit_odoo -d <your_db> --stop-after-init

# Shell into the Odoo container
docker compose exec odoo bash

# Drop into psql
docker compose exec db psql -U odoo -d <your_db>

# Tear down (keep volumes/data)
docker compose down

# Tear down and wipe data
docker compose down -v

# Reload nginx after editing nginx.conf (no restart needed)
docker compose exec nginx nginx -s reload
```

## Notes

- `workers = 0` by default (single-process, required for `--dev=reload` and clean
  debugpy attach). Set `ODOO_WORKERS=N` in `.env` to run closer to a prod-like
  prefork setup — `entrypoint-dev.sh` auto-drops the `reload` dev flag when you do,
  since the two are incompatible.
- The `odoo` service has a Docker healthcheck (`GET /web/login`), and `nginx` waits
  for it (`condition: service_healthy`) before starting — no more cold-start 502s
  from nginx racing Odoo's boot.
- `addons_path` includes both `extra-addons` and `addons` — use `extra-addons` for
  your own modules, `addons` for third-party/OCA modules if you need them.
- The Dockerfile installs `tesseract-ocr`, `poppler-utils` (pytesseract/pdf2image
  fallback OCR) and `curl` (used by the healthcheck).
- Filestore and DB persist in named Docker volumes (`odoo18_web_data`, `odoo18_db_data`)
  across restarts. Use `docker compose down -v` to fully reset.
- `proxy_mode = True` is set in `odoo.conf` so Odoo trusts `X-Forwarded-*` headers from
  nginx (correct client IPs, proper `https` detection if you enable TLS).
- nginx handles `/websocket` separately, proxying to Odoo's longpolling port (8072) with
  the `Upgrade`/`Connection` headers needed for the live chat/notification bus.
- `/web/static/` responses go through a real nginx proxy cache zone (`odoo_static`,
  backed by the `nginx_cache` volume, 1GB max, 7-day inactive expiry) — check the
  `X-Cache-Status` response header (`HIT`/`MISS`/`BYPASS`) to confirm it's working.
- HTTPS is scaffolded but commented out in `nginx/nginx.conf` — drop a cert/key into
  `nginx/certs/` (e.g. self-signed via `openssl req -x509 -nodes -newkey rsa:2048
  -keyout nginx/certs/privkey.pem -out nginx/certs/fullchain.pem -days 365`) and
  uncomment the `server { listen 443 ssl; ... }` block to enable it.
- `admin_passwd` in `config/odoo.conf` is pre-set to a random 32-char value (not the
  Odoo default `admin`) — it's only used for database create/backup/restore/drop, not
  for logging into Odoo itself.

## Debugger (VS Code)

1. Make sure `DEBUGPY_ENABLE=true` in `.env` (default).
2. Start the stack: `docker compose up -d --build`. debugpy listens on
   `localhost:5678` (change via `DEBUGPY_PORT`).
3. In VS Code, install the **Python Debugger** extension, open this folder as your
   workspace root, then Run and Debug → **"Odoo 18 (docker attach)"**
   (already defined in `.vscode/launch.json`).
4. Set breakpoints inside `extra-addons/` or `addons/` — they'll hit on the next
   request. `justMyCode: false` is set so you can also step into Odoo core if needed.

Path mapping assumes your modules live under `extra-addons/` and `addons/` at the repo
root — matches the volumes already defined in `docker-compose.yml`.

## Live-reload (no more manual `-u` / restart)

`entrypoint-dev.sh` runs Odoo with `--dev=all`, which gives you:

- **`reload`** — Odoo watches your `.py` files and auto-restarts itself the moment
  you save. No more `docker compose restart odoo`.
- **`xml` / `qweb`** — view and QWeb template XML is re-read straight from disk on
  every request. No more `-u <module>` just to see a view/template tweak.
- **`werkzeug`** — full interactive tracebacks in the browser on unhandled errors.

So in day-to-day dev: edit a `.py` file → save → Odoo restarts itself in the
background (few seconds); edit a view/QWeb XML file → save → refresh the browser,
no restart at all.

**Trade-off to know:** the `reload` flag restarts the whole Odoo process on every
Python save, which also kills your attached debugpy session — VS Code will show
"disconnected" and you'll need to hit Attach again. If that gets annoying while
you're actively stepping through code, you have two options:

- Set `ODOO_DEV_FLAGS=xml,qweb` in `.env` (drops `reload`, keeps live view/template
  reload) and manually `docker compose restart odoo` only when you change Python —
  your debugger session survives everything else.
- Or just re-attach (F5) after each auto-restart — it's fast, just an extra click.

New/renamed model fields, security (`ir.model.access.csv`), and data files still need
a real `-u <module>` — that part of Odoo hasn't changed, `--dev` only skips it for
views/qweb/python.

## Workers

`ODOO_WORKERS` in `.env` (default `0`) is passed straight through to Odoo's
`--workers` flag by `entrypoint-dev.sh`, overriding `workers = 0` in `odoo.conf`
without you having to edit that file:

- **`0` (default)** — single-process. Required for `--dev=reload` and for a clean
  1:1 debugpy attach. Use this for normal day-to-day development.
- **`2+`** — prefork/multi-process, closer to how Odoo actually runs in production.
  Useful if you're chasing a concurrency bug or want to sanity-check performance.
  `entrypoint-dev.sh` automatically strips `reload` from your dev flags in this mode
  (kept: `xml`, `qweb`, `werkzeug`) since file-watch auto-restart isn't safe across
  multiple worker processes — you'll see this logged on startup.
