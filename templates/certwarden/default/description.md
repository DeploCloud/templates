Deploys Cert Warden, a centralized ACME client that orders and renews certificates and lets each server fetch its own key and certificate through an API key protected API.
The web UI is served under /certwarden/app and the API under /certwarden/api.
The data volume keeps the SQLite database, config.yaml, logs and automatic backups.
Log in with the default credentials admin / password and change the password in Settings right away.
The built-in http-01 challenge server is not reachable, so add a dns-01 challenge provider (for example Cloudflare, acme.sh or acme-dns) on the Challenges page before ordering certificates.
