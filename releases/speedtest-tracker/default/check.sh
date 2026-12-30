#!/bin/sh
# A speed test the app runs with a token of the administrator, against the servers of Ookla, and its result.
# And the token of an InfluxDB server, which newer versions encrypt.
set -eu
url=$2
box=$3-speedtest-tracker-1
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "Accept: application/json" -H "Authorization: Bearer Kept-by-Deplo-2026" "$url/api/v1/$path" "$@"
}
console() {
  docker exec -w /app/www "$box" s6-setuidgid abc php -r 'require "vendor/autoload.php"; (require "bootstrap/app.php")->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap(); '"$1"
}
for _ in $(seq 60); do
  curl -fsS -m 10 -H "Host: app.example.com" "$url/api/healthcheck" -o /dev/null 2>/dev/null && break
  sleep 2
done
# The form of the administrator, as the page sends it.
ADMIN_EMAIL=$(docker exec "$box" printenv ADMIN_EMAIL) ADMIN_PASSWORD=$(docker exec "$box" printenv ADMIN_PASSWORD) python3 -c '
import html, json, os, re, sys, urllib.parse, urllib.request
base, jar = sys.argv[1], {}
def send(path, body=None):
    headers = {"Host": "app.example.com", "X-Forwarded-Proto": "https", "X-Livewire": "1", "Content-Type": "application/json", "Cookie": "; ".join(f"{k}={v}" for k, v in jar.items())}
    if not body: del headers["X-Livewire"]
    answer = urllib.request.urlopen(urllib.request.Request(base + path, body and json.dumps(body).encode(), headers), timeout=60)
    for cookie in answer.headers.get_all("Set-Cookie") or []: jar.update([cookie.split(";")[0].split("=", 1)])
    return answer.read().decode()
page = send("/admin/login")
snapshot = next(s for s in map(html.unescape, re.findall(r"wire:snapshot=\"([^\"]*)\"", page)) if "password" in s)
update = urllib.parse.urlparse(re.search(r"data-update-uri=\"([^\"]*)\"", page)[1]).path
token = re.search(r"data-csrf=\"([^\"]*)\"", page)[1]
answer = json.loads(send(update, {"_token": token, "components": [{"snapshot": snapshot,
    "updates": {"data.email": os.environ["ADMIN_EMAIL"], "data.password": os.environ["ADMIN_PASSWORD"]}, "calls": [{"path": "", "method": "authenticate", "params": [], "metadata": {}}]}]}))
if "redirect" not in answer["components"][0]["effects"]: sys.exit("the administrator cannot sign in")' "$url" || exit 1
case $1 in
seed)
  # A token is shown once, in a page only a browser can drive: the console of the app makes one with a known value.
  console 'App\Models\User::where("email", getenv("ADMIN_EMAIL"))->firstOrFail()->tokens()->create(["name" => "Kept token", "token" => hash("sha256", "Kept-by-Deplo-2026"), "abilities" => ["results:read", "speedtests:run"]]);
    $settings = app(App\Settings\DataIntegrationSettings::class); $settings->influxdb_v2_token = "kept-secret"; $settings->save();' >/dev/null
  for _ in 1 2; do
    id=$(api speedtests/run -X POST | jq -re .data.id)
    status=
    for _ in $(seq 40); do
      status=$(api "results/$id" | jq -r .data.status)
      case $status in completed) exit 0 ;; failed | skipped) break ;; esac
      sleep 3
    done
  done
  echo "the speed test does not complete: $(api "results/$id")" >&2
  exit 1
  ;;
verify)
  api results | jq -e '.data | any(.status == "completed" and .download > 0 and .upload > 0 and .ping > 0)' >/dev/null || { echo "the result of the speed test is gone" >&2; exit 1; }
  [ "$(console 'echo app(App\Settings\DataIntegrationSettings::class)->influxdb_v2_token;')" = kept-secret ] || { echo "the token of InfluxDB is gone" >&2; exit 1; }
  ;;
esac
