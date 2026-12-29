#!/bin/sh
# An account made by the admin, with a stored PDF and a saved signature, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
login() {
  token=$(api auth/login -H "Content-Type: application/json" --data "{\"username\": \"$1\", \"password\": \"$2\"}" | jq -re .session.access_token) ||
    { echo "cannot log in as $1" >&2; exit 1; }
}
image='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg=='
case $1 in
seed)
  login admin "$(docker exec "$3-stirling-pdf-1" printenv SECURITY_INITIALLOGIN_PASSWORD)"
  api user/admin/saveUser -o /dev/null -d username=keeper -d password=Kept-by-Deplo-2026 -d role=ROLE_USER -d authType=WEB
  login keeper Kept-by-Deplo-2026
  printf '%%PDF-1.4\n%% Kept file\n%%%%EOF\n' | api storage/files -F "file=@-;type=application/pdf;filename=kept.pdf" >/dev/null
  api proprietary/signatures -H "Content-Type: application/json" --data "{
    \"id\": \"kept\", \"label\": \"Kept signature\", \"type\": \"image\", \"scope\": \"personal\", \"dataUrl\": \"$image\"
  }" >/dev/null
  ;;
verify)
  login keeper Kept-by-Deplo-2026
  id=$(api storage/files | jq -re '.[] | select(.fileName == "kept.pdf") | .id') || { echo "the file is gone from the list" >&2; exit 1; }
  api "storage/files/$id/download" | grep -q "Kept file" || { echo "the stored file is gone" >&2; exit 1; }
  api proprietary/signatures | jq -e '.[] | select(.label == "Kept signature")' >/dev/null || { echo "the saved signature is gone" >&2; exit 1; }
  ;;
esac
