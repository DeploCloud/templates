Deploys LibreNMS with its web UI, a dispatcher sidecar that runs polling and discovery, a MariaDB database and Redis for poller coordination and caching.
Configuration, RRD graph data, logs and plugins persist in a shared data volume, and the database persists in its own volume.
On first visit the web UI asks you to create the admin user; then add devices by hostname or IP with their SNMP credentials.
Syslog and SNMP trap receivers are not included, since they need raw UDP ports rather than HTTP.
