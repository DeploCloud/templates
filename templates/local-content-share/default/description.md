Deploys Local Content Share, a single Go server with a web UI for sharing text snippets, files and links between devices, plus a Markdown notepad.
Uploaded files, snippets, links, notes and expiration data persist on a volume mounted at /app/data.
There is no login, so add authentication in front of the app if the address is reachable by others.
Set DEFAULT_EXPIRY (for example 1d or 2w) to change the default expiration shown in the UI.
