#!/bin/sh
# A file it was sent, a command installed for the user and a repository with its history, through the app's own API.
set -eu
url=$2
key=$(docker exec "$3-open-terminal-1" printenv OPEN_TERMINAL_API_KEY)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $key" "$url/$path" "$@"
}
execute() {
  answer=$(jq -n --arg command "$1" '{command: $command}' | api execute -H "Content-Type: application/json" --data @-)
  printf %s "$answer" | jq -e '.status == "done" and .exit_code == 0' >/dev/null || { echo "\"$1\" failed: $answer" >&2; exit 1; }
  printf %s "$answer" | jq -r '[.output[].data] | join("")' | tr -d '\r'
}
file=$(mktemp)
trap 'rm -f "$file"' EXIT
seq 20000 >"$file"
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/files/list")" = 401 ] || { echo "it lets in who has no key" >&2; exit 1; }
case $1 in
seed)
  api "files/upload?directory=/home/user/kept" -F "file=@$file;filename=kept.csv" >/dev/null
  execute "printf '#!/bin/sh\necho Kept command\n' >~/.local/bin/kept && chmod +x ~/.local/bin/kept" >/dev/null
  execute "git config --global user.name Keeper && git config --global user.email keeper@example.com && git init -q ~/kept-repo && cd ~/kept-repo && echo 'Kept text' >kept.txt && git add . && git commit -qm 'Kept change'" >/dev/null
  ;;
verify)
  api "files/view?path=/home/user/kept/kept.csv" | cmp -s - "$file" || { echo "the file is gone" >&2; exit 1; }
  [ "$(execute kept)" = "Kept command" ] || { echo "the command is gone" >&2; exit 1; }
  api "git/log?root=/home/user/kept-repo" | grep -q "Kept change" || { echo "the repository is gone" >&2; exit 1; }
  ;;
esac
