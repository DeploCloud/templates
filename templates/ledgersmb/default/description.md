Deploys LedgerSMB, a double-entry accounting and ERP application, served by the official image's built-in Nginx and Starman, together with a PostgreSQL 17 database.
All accounting data, companies and users live in PostgreSQL, which persists on a named volume; the application container itself is stateless.
On first use, open /setup.pl, log in as the postgres user with the generated POSTGRES_PASSWORD, create a company database and its first administrator, then sign in at /login.pl.
