#!/bin/sh
# A file and a script in the home folder, typed in the terminal of the page after its password.
set -eu
url=$2
password=$(docker exec "$3-wetty-ssh-1" printenv USER_PASSWORD)
# The page's own protocol: what the terminal shows comes as events, what the user types goes back in requests.
terminal() {
  node - "$url" "$password" "$1" <<'JS'
const [url, password, command] = process.argv.slice(2);
const headers = { Origin: "https://app.example.com" };
let screen = "", session, step = 0;
const fail = (why) => (console.error(`${why}: ${screen}`), process.exit(1));
setTimeout(() => fail("the terminal does not answer"), 45000);
const type = async (text) => {
  screen = "";
  const answer = await fetch(`${url}/input`, { method: "POST", headers: { ...headers, "X-WeTTY-Session": session }, body: `${text}\r` });
  if (!answer.ok) fail(`it does not take what is typed (${answer.status})`);
};
const answer = await fetch(`${url}/events`, { headers });
if (!answer.ok) fail(`no terminal (${answer.status})`);
let rest = "";
for await (const part of answer.body.pipeThrough(new TextDecoderStream())) {
  const events = (rest + part).split("\n\n");
  rest = events.pop();
  for (const event of events) {
    const name = event.match(/^event: ?(.*)$/m)?.[1];
    const data = event.match(/^data: ?(.*)$/m)?.[1];
    if (name === "session") session = data;
    if (name === "logout") fail("signed out");
    if (name === "data") screen += JSON.parse(data);
  }
  if (step === 0 && /password:/i.test(screen)) (step = 1), await type(password);
  else if (step === 1 && /denied|password:/i.test(screen)) fail("the password is refused");
  else if (step === 1 && /[$#] *(\x1b\[[0-9;?]*[a-z])*$/i.test(screen)) (step = 2), await type(`${command}; echo en""d`);
  else if (step === 2 && /^end\r?$/m.test(screen)) {
    console.log(screen);
    process.exit(0);
  }
}
fail("the terminal closed");
JS
}
case $1 in
seed)
  terminal "echo Kept text >~/kept.txt; mkdir -p ~/bin; printf '#!/bin/sh\ncat ~/kept.txt | tr a-z A-Z\n' >~/bin/kept; chmod +x ~/bin/kept" >/dev/null
  ;;
verify)
  screen=$(terminal "~/bin/kept")
  echo "$screen" | grep -q "KEPT TEXT" || { echo "the file or the script is gone: $screen" >&2; exit 1; }
  ;;
esac
