Deploys Readflow, a read-it-later and news reading app, with a PostgreSQL database and a small nginx gateway that handles sign-in.
Articles, categories, webhooks and user settings persist in the PostgreSQL volume.
Sign in as admin with the generated password from the readflow.htpasswd file mount; each user listed there gets their own account on first sign-in.
Incoming webhooks on /articles stay reachable without that sign-in and use their own API tokens.
