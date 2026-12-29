#!/bin/sh
# A private post with a tag and an uploaded image, through the API its phone apps use.
set -eu
exec python3 - "$1" "$2" "$(docker exec "$3-typecho-1" printenv TYPECHO_USER_NAME)" "$(docker exec "$3-typecho-1" printenv TYPECHO_USER_PASSWORD)" <<'PY'
import base64, sys, urllib.request, xmlrpc.client
what, url, user, password = sys.argv[1:]
blog = xmlrpc.client.ServerProxy(f"{url}/index.php/action/xmlrpc").metaWeblog
image = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==")
if what == "seed":
    file = blog.newMediaObject(1, user, password, {"name": "kept.png", "type": "image/png", "bits": xmlrpc.client.Binary(image)})
    blog.newPost(1, user, password, {"title": "Kept post", "description": f"Kept text\n\n![kept]({file['url']})", "mt_keywords": "kept", "post_status": "private"}, True)
else:
    post = next((post for post in blog.getRecentPosts(1, user, password, 10) if post["title"] == "Kept post"), None)
    if not post or "Kept text" not in post["description"] or post["mt_keywords"] != "kept" or post["post_status"] != "private":
        sys.exit(f"the post is gone: {post}")
    path = post["description"].split("app.example.com")[1].split(")")[0]
    if urllib.request.urlopen(url + path).read() != image:
        sys.exit("its image is gone")
PY
