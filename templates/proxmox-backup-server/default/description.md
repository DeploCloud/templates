Deploys an unofficial container build of Proxmox Backup Server behind a small nginx proxy, since PBS itself only serves HTTPS with a self-signed certificate.
Configuration, logs, job state and backup data persist in named volumes; create your datastore under /backups (for example /backups/main) from the web UI.
Sign in as admin@pbs with the default password pbspbs and change it right away.
In Proxmox VE, add the storage with this domain and port 443; the public certificate is trusted, so no fingerprint is needed.
