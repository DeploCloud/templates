# Templates

Template definitions, metadata and assets for Deplo.

## What makes the catalog

A template is in the catalog only if it works with one click: deploy it, open the
address, and everything left to do happens in the app's own web UI (a sign-up page,
a setup wizard). It needs no terminal, no edited variables or files, no password read
from the environment, no host access and no special hardware, and it runs on a small
server. One template per app, one variant unless a second one is a genuinely
different product. If a template needs an alert to be usable, it is not ready.

The one thing a deploy may ask is a value only the user has, such as the API key
of an AI provider: declare it as an [input](#values-only-the-user-has) and the
panel asks for it before Deploy. A password the app needs at first sign-in is
generated in `template.toml` and read from the App's Variables.

## Adding a template

Each template owns only its name. Every deployable variant owns its metadata and assets:

```text
templates/<template>/
├── meta.json
├── logo.png                  # optional template logo/fallback
└── <variant>/
    ├── meta.json
    ├── description.md
    ├── description.<locale>.md   # one per translation: it, es, de, fr, pt-BR
    ├── logo.png              # optional
    ├── images/               # optional screenshots: 1.webp, 2.webp and on
    │   └── <locale>/         # the same screenshots translated, one folder per language
    ├── docker-compose.yml
    └── template.toml
```

Template and variant slugs are derived from their names and must be unique in
their respective scope. `category` must be one of the identifiers allowed by
`schemas/variant.schema.json`. Every template must include a variant
named `Default` (slug `default`), which is the store's canonical variant.
`links.docs` holds at most one HTTPS URL, and no link may repeat another.

### Metadata examples

`templates/actual-budget/meta.json`

```json
{
  "name": "Actual Budget"
}
```

`templates/actual-budget/default/meta.json`

```json
{
  "name": "Default",
  "shortDescription": "Plan your budget and track every expense in a private app of your own.",
  "category": "finance",
  "developedBy": {
    "label": "Actual Budget",
    "url": "https://actualbudget.org/"
  },
  "links": {
    "github": "https://github.com/actualbudget/actual",
    "website": "https://actualbudget.org/",
    "docs": ["https://actualbudget.org/docs/"]
  },
  "translations": {
    "it": { "shortDescription": "..." },
    "es": { "shortDescription": "..." },
    "de": { "shortDescription": "..." },
    "fr": { "shortDescription": "..." },
    "pt-BR": { "shortDescription": "..." }
  }
}
```

See the [family schema](schemas/template.schema.json) and
[variant schema](schemas/variant.schema.json) for the allowed fields.
Open a pull request with the template files and assets you changed.

### Descriptions and languages

The panel speaks English, Italian, Spanish, German, French and Brazilian
Portuguese, and every variant is written in all six. English goes in
`shortDescription` and `description.md`; each other language goes in
`translations.<locale>.shortDescription` and `description.<locale>.md`. When a
variant has `alerts`, every translation also lists their messages under
`alerts`, in the same order. Screenshots with text on them are translated too:
`images/<locale>/` holds as many as `images/`, in the same order, and a
language without that folder shows the English ones.

Write for the person deploying the app, not for an operator: what the app does,
what people use it for, and what happens on the first visit. Keep
`description.md` to a few sentences, with no titles, and leave out infrastructure
words (container, volume, port, environment variable).

### Values only the user has

An input is a value the panel asks for before Deploy and writes into the
variable `env`. Declare it in `meta.json`, translate its `label` and `help` under
`translations.<locale>.inputs.<env>`, and declare the variable empty in
`template.toml` (under `[config.env]` when the template has one, otherwise under
`[variables]`):

```json
"inputs": [
  {
    "env": "OPENAI_API_KEY",
    "label": "OpenAI API key",
    "help": "Create one at platform.openai.com, under API keys.",
    "secret": true
  }
]
```

```toml
[config.env]
OPENAI_API_KEY = ""
```

Panels released before inputs existed never list a variant that has them.

### Routed services

`template.toml` declares one `[[config.domains]]` per publicly routed service:

```toml
[[config.domains]]
serviceName = "client"
port = 3002
host = "${main_domain}"   # optional: one is generated when absent
primary = true            # optional: this entry takes the app's main domain

[[config.domains]]
serviceName = "backend"
port = 3001
host = "${main_domain}"
path = "/api"             # optional: same host, different path
```

`serviceName` and `port` are required; an entry missing either is ignored. A
`path` with no `host` of its own means the app's own address at that path -
which is how a stack that only takes one base URL routes its UI and its API.

## Validate templates locally

Run the bundled validator from the repository root:

```sh
./validate
```

On Windows, run:

```powershell
.\validate.cmd
```

The launcher selects the binary for your platform and checks the templates in
this checkout. macOS, Linux and Windows are supported on x64 and ARM64.
Pass a directory to validate a different set of templates. Use `--json` for
structured diagnostics. The bundled `templates/` directory is the default in
both modes.

```sh
./validate --json
./validate --json /path/to/templates
```

On Windows, use `.\validate.cmd --json` with the same optional directory
argument. JSON output is an array of issues with `path`, `field`, and
`message`. Exit codes are `0` for valid templates, `1` for validation errors,
and `2` if validation cannot complete.
The [third-party notices](bin/THIRD_PARTY_NOTICES.txt) are bundled with the executables.

## Managed apps

Deplo keeps some apps up to date by itself. Those are the variants with a
`releases/<template>/<variant>/plan.json`: each version of theirs is a numbered,
signed release in `releases/<template>/<variant>/<n>/`, which never changes once
published. A new variant is in the Store only once its first release is signed.

The few apps that cannot be managed are listed in `releases/unsigned.json`, as
`<template>/<variant>`: the Store shows them without a release. Publishing its first
release removes its line. `check` refuses a variant with neither a
`plan.json` nor a line, a line that is no longer needed, and a `name` in `meta.json` that
does not give the name of its folder, because the app's address in the Store comes from it.

To publish a new version of a managed app:

1. Read the upstream release notes of every version in between, then change
   `docker-compose.yml` and `template.toml` under `templates/` as usual. Pin each
   image by tag and digest.
2. Describe the update in `plan.json`: always the difference from the last
   published release, so clear the `steps` and `message` of the one before.

   | Field | Meaning |
   | --- | --- |
   | `version` | The app's version, as people know it. Never used twice. |
   | `minDeplo` | The oldest Deplo that can run this release. |
   | `auto` | `false` when the user has something to do or decide first. It is then never installed by itself. |
   | `security` | `true` to skip the three days an update normally waits. |
   | `message` | What the user has to know, in all six languages, or `null`. Required when `auto` is `false`. |
   | `steps` | Commands run in a service's container, `before` the old version stops and `after` the new one is healthy. |

3. Run `node tools/store-release/cli.mjs check`, then
   `node tools/store-release/cli.mjs upgrade-test` (Node 24 and Docker). The test
   installs the last release, fills it with data through `check.sh`, updates it and
   looks for the data again, then does the same with the copy taken before the update.
   It also installs the new version from nothing, as a new user does.
4. Push to `main`. The **Store release** workflow repeats the test and waits: a
   maintainer approves it, and the signed release is published. A push made while a
   run waits is built after that run ends. GitHub keeps only the newest run in the queue:
   it builds every app that is not published yet, so no app is skipped. A version you
   replace on `main` before it is published is: wait for it when the next one needs it.

To update many apps with a single signature, prepare the whole round before it reaches
`main`:

1. Commit every update locally: the template and its `plan.json`, one commit per app.
2. Try them all with `tools/store-release/try.sh <template>...`, six apps at most per call. It
   uses `main`'s tools, so push a change to the tools first. Leave out an app that fails:
   one red test blocks the signature of the whole round.
3. Push all the commits together. The one **Store release** run tests and signs every app that
   changed. Push nothing else under `templates/` or `releases/` until it is signed: that
   waits for a run, and a signature, of its own.
4. After the signature, check what is served: download the new releases from
   `https://templates.deplo.build/releases/<template>/<variant>/<n>/` and run
   `node tools/store-release/cli.mjs verify <dir>` on them.

To take a managed app out of the Store, delete `templates/<template>/`, its cover in
`storefront/` and its `plan.json` and `check.sh`, but keep the numbered releases: who
installed the app still needs them to go back. `check` keeps verifying them, and this
asks for no signature.

For a breaking version, let the steps do what they can. When a database cannot read
its old files, for example, mount the old volume next to a new one, dump the content
in `before` and load it in `after`:

```json
"steps": {
  "before": [{ "service": "db", "command": "pg_dump -U app -f /var/lib/postgresql/data/dump.sql app", "timeoutSeconds": 600 }],
  "after": [{ "service": "db", "command": "psql -U app -v ON_ERROR_STOP=1 -f /old/dump.sql app", "timeoutSeconds": 600 }]
}
```

When only the user can prepare the change, set `auto` to `false` and say what to do
in `message`.

`check` refuses what an installed app could not survive: an image without a digest, a
service or volume that disappears or changes name, another routed service, port or
path, and a change to a config file that holds a generated value. Of the server's own
paths a service may mount only the files of `[[config.mounts]]`. Deplo writes those again
at every deploy, so the test also refuses an app that keeps something of its own in them.

To make an app managed, add a `plan.json` that names the version on `main` today, and a
`check.sh` that takes `seed|verify <base-url> <compose-project>`. It writes data a
user would miss through the app's own API, and fails when that data is not there. For release 1
the test deploys the same files twice and looks for the data after the second. An app
without a single volume has nothing to lose: its `verify` proves that it works. When the
template has `inputs`, `check.sh inputs` prints a `KEY=value` for each. Publish that as
release 1 before you change the template, so that Deplo recognises the apps already
installed: `check` refuses a first release that differs from what `main` served before
the `plan.json`. `tools/store-release/try.sh <template>...` tests these files and the template on GitHub's
runners before they are on `main`, and publishes nothing. If release 1 was rejected, re-run that run's failed job to approve it.

## Storefront covers

`storefront/<template>.webp` is the 2400x1200 banner cover for the template's
story on the Templates page: a generated background with the app's real UI in a
browser window, and no text.

## License

**[MIT](LICENSE)** © 2026 DeploCloud.

Deliberately more permissive than [deplo itself](https://github.com/DeploCloud/deplo),
which is AGPL: these are recipes. Copy one, adapt it, ship it somewhere else, no strings.
Contributing a template back is welcome and never required.

Each template deploys **third-party software under its own license**. MIT covers the
catalog and the metadata around it, not what a template installs.
