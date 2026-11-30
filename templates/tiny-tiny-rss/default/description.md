Deploys Tiny Tiny RSS as an nginx frontend, a PHP-FPM application container, a background feed updater and a PostgreSQL database.
The application files, cached feed data, local plugins and themes live in a shared named volume, and subscriptions, articles and users are stored in PostgreSQL.
Sign in as admin with the password stored in the ADMIN_USER_PASS environment variable; it is applied on every start.
