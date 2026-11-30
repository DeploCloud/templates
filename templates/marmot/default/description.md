Deploys Marmot, an open source data catalog with lineage, glossary, governed SQL queries and an MCP server, together with a PostgreSQL database.
Catalog data, users and pipeline settings live in PostgreSQL, and downloaded plugins are cached in a persistent volume.
Stored source credentials are encrypted with a key generated at deployment; keep it, since losing it means re-entering every credential.
After deployment, sign in as admin with the password admin and choose a new password when prompted.
