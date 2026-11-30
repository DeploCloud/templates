Deploys Open Analytics, a cookieless web analytics platform split into a dashboard, an API, an event collector, a realtime stream, a query gateway and a background worker, with PostgreSQL, ClickHouse and two Valkey instances behind them.
The dashboard is served on the main domain and the API, collector and realtime stream on the api., collector. and realtime. subdomains; the tracking script is served by the collector at /oa.js.
Signing keys, the credential keyring and a DB-IP City Lite geo database are generated or downloaded on the first deploy, and all databases, keys and the geo database persist in named volumes.
The first person to open the dashboard creates the first account, so sign up right after the deploy; mail delivery can be configured later from the dashboard.
