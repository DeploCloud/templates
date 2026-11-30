Deploys ViniPlay, a web-based IPTV player that proxies and transcodes M3U streams with FFmpeg and shows an EPG TV guide.
Settings, sources, users and the SQLite database persist in the data volume, and DVR recordings persist in a separate volume.
On first visit you create the admin account, then add your M3U, EPG or XC sources under Settings.
Transcoding runs on the CPU in this template; GPU acceleration is not configured.
