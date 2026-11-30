Deploys Openinary in full stack mode: the media API, the web dashboard and the bundled nginx proxy in a single container, with nginx routing the API under /api and the dashboard on port 3000.
Uploaded originals, the transformation cache and the SQLite auth database persist in named volumes.
After deployment, open the app and create the admin account on the setup page, then create an API key from your profile.
The upload size limit defaults to 50 MB and can be raised with MAX_FILE_SIZE_MB.
