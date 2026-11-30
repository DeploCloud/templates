Deploys Rackpad, a self-hosted inventory for racks, devices, ports, cables, IP addresses, VLANs and monitoring, as a single Node.js container backed by SQLite.
The database lives in a persistent volume mounted at /data, and a generated RACKPAD_SECRET_KEY encrypts stored SNMP and integration credentials, so keep it unchanged across upgrades.
On first visit, create the admin account and choose an empty setup or demo data.
Network discovery runs from inside the container network only, so scans of your LAN need the app deployed on a host that can reach it.
