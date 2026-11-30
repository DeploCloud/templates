Deploys Talkyard, a community forum and discussion platform, as its upstream stack: the Nginx front end, the app server, PostgreSQL, Redis, Elasticsearch for search and an egress proxy for outgoing requests.
The database, uploaded files, Redis data and the search index persist in named volumes.
Set BECOME_OWNER_EMAIL_ADDRESS before you open the site, then sign up with that address to become the owner.
Add SMTP settings so the forum can send notification and password reset emails; the stack needs about 3 GB of RAM.
