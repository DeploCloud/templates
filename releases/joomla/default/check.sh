#!/bin/sh
# An article and an uploaded picture, through the app's own API, with the key the administrator makes in the back office.
set -eu
url=$2
password=$(docker exec "$3-joomla-1" printenv JOOMLA_ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -L -m 60 -b "$jar" -c "$jar" "$url/administrator/$path" "$@"
}
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Joomla-Token: $key" -H "Accept: application/vnd.api+json" -H "Content-Type: application/json" "$url/api/index.php/v1/$path" "$@"
}
token() { grep -oE '<input[^>]*name="[0-9a-f]{32}"' | head -n 1 | cut -d '"' -f 4; }
form() { web "index.php?option=com_users&task=user.edit&id=$id"; }
key() { form | tr '\n' ' ' | grep -o '<input[^>]*id="jform_joomlatoken_token"[^>]*>' | grep -o ' value="[^"]*"' | cut -d '"' -f 2; }
web index.php -o /dev/null -d username=admin --data-urlencode "passwd=$password" -d option=com_login -d task=login -d "$(web index.php | token)=1"
id=$(web index.php | grep -oE 'task=(profile|user)\.edit&(amp;)?id=[0-9]+' | head -n 1 | grep -o '[0-9]*$') || { echo "cannot log in" >&2; exit 1; }
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
case $1 in
seed)
  web "index.php?option=com_users&layout=edit&id=$id" -o /dev/null -d "$(form | token)=1" -d task=user.apply -d "jform[id]=$id" -d "jform[name]=Keeper" -d "jform[username]=admin" \
    -d "jform[email]=keeper@example.com" -d "jform[groups][]=8" -d "jform[block]=0" -d "jform[joomlatoken][enabled]=1"
  key=$(key)
  api content/articles --data '{"title": "Kept article", "alias": "kept", "catid": 2, "articletext": "Kept text", "language": "*", "state": 1}' >/dev/null
  api media/files --data "{\"path\": \"local-images:/kept.png\", \"content\": \"$picture\"}" >/dev/null
  ;;
verify)
  key=$(key)
  [ -n "$key" ] || { echo "the key is gone" >&2; exit 1; }
  api content/articles | jq -e 'any(.data[].attributes; .title == "Kept article" and (.text | contains("Kept text")))' >/dev/null || { echo "the article is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/images/kept.png" | base64 -w 0)" = "$picture" ] || { echo "the picture is gone" >&2; exit 1; }
  ;;
esac
