Deploys Automad, a flat-file CMS that stores pages, assets and settings as plain files instead of a database, in a single Nginx and PHP container.
On first start the container downloads the Automad release into the persistent /app volume, which then holds the application, content, uploads and configuration.
A dashboard user is created automatically during that first start; read its username and password from the container logs and sign in at /dashboard.
