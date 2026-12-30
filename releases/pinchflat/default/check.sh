#!/bin/sh
# A channel with a downloaded video, the profile it is downloaded with and a key in the settings, through the app's own pages.
# youtube.com refuses GitHub's servers: while it seeds, a stand-in for the program that asks it answers with a video of its own.
set -eu
url=$2
app=$3-pinchflat-1
password=$(docker exec "$app" printenv BASIC_AUTH_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" -b "$jar" -c "$jar" "$url/$path" "$@"
}
send() {
  path=$1
  shift
  token=$(web "$path" | grep -o '<input[^>]*name="_csrf_token"[^>]*>' | grep -o 'value="[^"]*"' | head -n 1 | cut -d '"' -f 2)
  web "${path%/new}" -o /dev/null -w '%{http_code}' --data-urlencode "_csrf_token=$token" "$@"
}
feed() {
  source=$(web sources/1 | grep -oE 'sources/[0-9a-f-]{36}' | head -n 1)
  [ -n "$source" ] && web "$source/feed"
}
video() { feed | grep -oE 'media/[0-9a-f-]{36}/stream' | head -n 1; }
case $1 in
seed)
  # At every start the app brings that program up to date first.
  for _ in $(seq 30); do
    ! docker exec "$app" grep -q "yt-dlp called with: --version" /config/logs/pinchflat.log || break
    sleep 2
  done
  docker exec "$app" mv /usr/local/bin/yt-dlp /usr/local/bin/yt-dlp.real
  docker exec -i "$app" sh -c 'cat >/usr/local/bin/yt-dlp && chmod 755 /usr/local/bin/yt-dlp' <<'PY'
#!/usr/bin/python3
import json, re, subprocess, sys
args = sys.argv[1:]
if "--print-to-file" not in args: sys.exit(print("2099.01.01"))
path = args[args.index("--print-to-file") + 2]
channel = "UCkeptkeptkeptkeptkeptke"
info = {"id": "KeptVideo01", "title": "Kept video", "description": "Kept text", "channel": "Kept channel", "channel_id": channel, "playlist_id": channel,
        "playlist_title": "Kept channel", "original_url": "https://www.youtube.com/watch?v=KeptVideo01", "live_status": "not_live", "aspect_ratio": 1.33,
        "duration": 600, "upload_date": "20260131", "timestamp": 1769860800, "playlist_index": 1, "filename": "/downloads/kept.mp4", "thumbnails": []}
if "--no-simulate" in args:
    kind = "jpg" if "--skip-download" in args else "mp4"
    file = args[args.index("--output") + 1]
    file = re.sub(r"%\(ext\)[sS]", kind, re.sub(r"%\(title\)[sS]", info["title"], file))
    if kind == "jpg" and not file.endswith(".jpg"): file += ".jpg"
    subprocess.run(["mkdir", "-p", file.rsplit("/", 1)[0]], check=True)
    size = ["-frames:v", "1"] if kind == "jpg" else ["-t", "2", "-pix_fmt", "yuv420p"]
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:rate=10", *size, file], check=True)
    info["filepath"] = info["filename"] = file
open(path, "w").write(json.dumps(info))
PY
  send media_profiles/new -d "media_profile[name]=Kept profile" --data-urlencode "media_profile[output_path_template]=/{{ source_custom_name }}/{{ title }}.{{ ext }}" >/dev/null
  send sources/new -d "source[custom_name]=Kept channel" -d "source[original_url]=https://www.youtube.com/channel/UCkeptkeptkeptkeptkeptke" -d "source[media_profile_id]=1" \
    -d "source[index_frequency_minutes]=1440" -d "source[fast_index]=false" -d "source[download_media]=true" >/dev/null
  send settings -d _method=put -d "setting[youtube_api_key]=kept-secret" >/dev/null
  for _ in $(seq 60); do
    [ -z "$(video 2>/dev/null)" ] || break
    sleep 2
  done
  [ -n "$(video)" ] || { echo "the video was not downloaded: $(docker exec "$app" tail -n 40 /config/logs/pinchflat.log)" >&2; exit 1; }
  docker exec "$app" mv /usr/local/bin/yt-dlp.real /usr/local/bin/yt-dlp
  ;;
verify)
  web media_profiles/1 | grep -q "Kept profile" || { echo "the profile is gone" >&2; exit 1; }
  web sources/1 | grep -q "Kept channel" || { echo "the channel is gone" >&2; exit 1; }
  feed | grep -q "Kept video" || { echo "the video is gone" >&2; exit 1; }
  # What an MP4 file starts with.
  web "$(video)" | head -c 12 | grep -aq ftyp || { echo "its file is gone" >&2; exit 1; }
  web settings | grep -q 'value="kept-secret"' || { echo "the key is gone" >&2; exit 1; }
  ;;
esac
