Lunalytics is a Node.js uptime monitoring tool with dashboards, status pages, incident management and notifications.
This template runs the official image with the SQLite database and configuration kept on a persistent volume under /app/data, and application logs on a second volume.
On first visit the setup wizard creates the owner account and writes the configuration; choose SQLite and enter the public HTTPS URL of the deployment.
Docker container monitoring is not available because the Docker socket is not mounted.
