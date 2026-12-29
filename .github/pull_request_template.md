## Summary

<!-- Name the template and variants affected. Explain what they deploy or what changed. -->

## Validation

- [ ] The bundled validator passed (`./validate` on macOS and Linux, or `.\validate.cmd` on Windows).
- [ ] It works with one click: nothing to set up outside the app except a declared input, no alert needed (see [What makes the catalog](../README.md#what-makes-the-catalog)).
- [ ] Every variant is written in all six languages.
- [ ] For a [managed app](../README.md#managed-apps): `plan.json` describes this version, and `node tools/store-release/cli.mjs upgrade-test` passed.

## Deployment verification

<!-- List the variants you deployed on Deplo and what you verified, including persistence across redeploys when relevant. If you did not deploy them, say so. -->
