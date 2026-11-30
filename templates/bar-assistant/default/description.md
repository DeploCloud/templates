Deploys the Bar Assistant API, the Salt Rim web client, Meilisearch for recipe search and Redis for cache and sessions, all on one domain: the web client at the root, the API under /bar and search under /search.
The SQLite database, uploaded images and the starter recipe catalog persist in the bar-assistant-data volume, and the search index in its own volume.
The first start takes a minute or more while the API migrates the database and configures search.
Open the domain, register an account and create a bar to start; close registration afterwards with the ALLOW_REGISTRATION variable.
