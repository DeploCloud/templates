Deploys the Flixor web app, a single container that serves the web frontend through nginx and runs the Node.js backend with FFmpeg for in-browser playback.
The SQLite database with users, sessions and settings persists in the config volume, and resized images persist in the cache volume.
After opening the site, sign in with your Plex account to browse and play the libraries of your Plex Media Server.
