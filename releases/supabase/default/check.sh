#!/bin/sh
# An account, a row and files only it can read, and a secret in the vault, through the app's own API.
set -eu
url=$2
service=$(docker exec "$3-studio-1" sh -c '. /keys/keys.env && echo "$SERVICE_ROLE_KEY"')
anon=$(docker exec "$3-studio-1" sh -c '. /keys/keys.env && echo "$ANON_KEY"')
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "apikey: ${key:-$anon}" -H "Authorization: Bearer ${token:-$anon}" -H "Content-Type: application/json" "$url/$path" "$@"
}
login() { token=$(api "auth/v1/token?grant_type=password" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }; }
sql() { jq -n --arg query "$1" '{$query}' | key=$service token=$service api pg/query --data @-; }
case $1 in
seed)
  api auth/v1/signup --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  sql "create table public.kept (id bigint generated always as identity primary key, owner uuid not null default auth.uid(), text text not null);
    alter table public.kept enable row level security;
    grant select, insert on public.kept to authenticated;
    create policy kept on public.kept for all to authenticated using (owner = auth.uid());
    create policy kept on storage.objects for all to authenticated using (bucket_id = 'kept' and owner = auth.uid());
    insert into storage.buckets (id, name) values ('kept', 'kept');
    select vault.create_secret('kept-secret', 'kept');
    notify pgrst, 'reload schema'" >/dev/null
  login
  # The API learns of the new table a moment later.
  for _ in $(seq 15); do
    api rest/v1/kept --data '{"text": "Kept text"}' 2>/dev/null && break
    sleep 1
  done
  curl -fsS -m 60 -o /dev/null -H "apikey: $anon" -H "Authorization: Bearer $token" -H "Content-Type: text/plain" "$url/storage/v1/object/kept/kept.txt" --data-binary "Kept file"
  echo "iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR42mM4YGBAEmIY1TCqYfhqAACs5yAQdN/vpQAAAABJRU5ErkJggg==" | base64 -d |
    curl -fsS -m 60 -o /dev/null -H "apikey: $anon" -H "Authorization: Bearer $token" -H "Content-Type: image/png" "$url/storage/v1/object/kept/kept.png" --data-binary @-
  ;;
verify)
  login
  api rest/v1/kept | jq -e 'length == 1 and .[0].text == "Kept text"' >/dev/null || { echo "the row is gone" >&2; exit 1; }
  [ "$(api storage/v1/object/authenticated/kept/kept.txt)" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  # Bytes 17 to 20 of a PNG are its width.
  [ "$(api "storage/v1/render/image/authenticated/kept/kept.png?width=8&height=8" -H "Accept: image/png" | od -An -tu1 -j16 -N4 | tr -d ' ')" = 0008 ] || { echo "the image is not resized" >&2; exit 1; }
  sql "select decrypted_secret from vault.decrypted_secrets where name = 'kept'" | jq -e '.[0].decrypted_secret == "kept-secret"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
