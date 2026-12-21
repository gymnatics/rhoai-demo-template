# rhoai-demo-template

Template for a self-contained Red Hat OpenShift AI demo repository. It follows the demo repo
contract used by the RHOAI toolkit and is checked in CI by
[rhoai-demo-kit](https://github.com/gymnatics/rhoai-demo-kit) (pinned to v0.3.0).

## Use the template

```bash
gh repo create <name> --public --template gymnatics/rhoai-demo-template --clone
cd <name>
npm install            # only needed for rdk, tsc and Playwright, never for deploy.sh
```

1. Fill in `demo.yaml` (`name`, `version`, `description`, `rhoai`, `namespaces`, `entrypoints`).
   `name` must match the toolkit registry name. The tag `vX.Y.Z` must equal `version`.
2. Replace the placeholder manifests under `manifests/` and the steps in `deploy.sh`.
3. Write `PRD.md` and `Decisions.md` locally. Both are gitignored. Keep the canonical copies in
   `~/.claude/plans/demos/<name>/` and symlink them into the repo.
4. Fill in `Architecture.md` (list every imperative step) and `COMPATIBILITY.md`.
5. Edit `recording/storyboard.yaml` and `recording/acts/*.spec.ts` (see Recording).
6. Register the demo in the toolkit `lib/external-demos.conf` with its tag and commit SHA.

## Contract

```bash
./deploy.sh deploy   [-n NS] [--dry-run] [--only STEP]
./deploy.sh verify   [-n NS]       # TSV rows: area<TAB>id<TAB>STATUS<TAB>msg<TAB>hint, rc 1 on FAIL
./deploy.sh cleanup  [-n NS]       # idempotent
./deploy.sh status   [-n NS]
./deploy.sh render                 # kustomize build of the overlay (what Argo CD would apply)
./deploy.sh --list-steps           # deploy steps, one per line, no cluster access
```

- `deploy` runs the steps listed by `--list-steps` in order (`STEPS` in `deploy.sh`). `--only STEP` runs
  one step; an unknown step name is rejected before anything runs. Every step is idempotent (the header
  of `deploy.sh` states the contract per step).
- `--dry-run` makes no cluster change and ends by printing the rendered manifests.
- Everything the demo creates carries `app.kubernetes.io/part-of: <demo name>`: the overlay labels the
  manifests and `secret_apply` labels Secrets.
- `tests/live/leftovers.txt` lists what cleanup must remove but the label cannot find (cluster-scoped or
  cross-namespace objects), as `KIND[/NAME] NAMESPACE|-` rows.
- No state in the checkout: local state goes under `~/.local/state/<demo name>/` (`DEMO_STATE`), and it
  never holds secrets. Secrets travel through env and stdin only, never argv.

Environment: `DEMO_NAMESPACE`, `DEMO_DRY_RUN`, `DEMO_OFFLINE`, `DEMO_APPS_DOMAIN`, `DEMO_OVERLAY`,
`DEMO_STATE`, `TOOLKIT_OPS_RESULTS`. The script needs only bash 3.2+, `oc` and `kustomize` (`jq` and
`yq` for the optional modules).

## Optional modules

`deploy.sh` sources `lib/optional/*.sh` when present. They are tested in `tests/offline/run.sh`
and are not wired into a step: call their functions from your steps.

| Module | What it does |
|---|---|
| `images.sh` | `rhoai_related_image <name-regex>` and `rhoai_related_digest`: the image the installed RHOAI operator ships (CSV `relatedImages`); empty offline, so a static digest applies |
| `maas.sh` + `manifests/optional/maas/` | `maas_ensure_subscription` / `maas_delete_subscription`: a demo-owned `MaaSSubscription` with the model and token limit set in a staged copy |
| `relogin.sh` | `relogin_run NAME CMD...`: re-runs a login when it is older than `RELOGIN_MAX_AGE` (240 s), for short-lived tokens without refresh |
| `image-build.sh` | `image_build`, `image_ref`: binary BuildConfig build skipped when the source hash on the ImageStream matches (no `--build-arg`) |

`/demo-builder`'s `new-demo.sh --with <list>` keeps the chosen modules (and their tests and manifests)
and deletes the rest.

## Recording

Needs kit v0.3.0, `ffmpeg`, `ttyd` (terminal acts) and Playwright chromium.

1. Run `npx rdk snap <url...>` first and take selectors from the saved `*.aria.yml`, not from memory.
2. Browser acts use the kit `test` fixture with `softHighlight`. Terminal acts use `openTerminal`
   (`recording/term.rc` is your presenter shell; the kit adds its own prompt stamp and keeps terminal
   text out of the caption strip). Specs skip unless `isRecording()`, so CI can still list them.
3. Wrap long waits in `term.fastForward(8)` / `term.normalSpeed()`; render speeds them up and shows a badge.
4. Anything a viewer could misread (a `File not found`, a retry, a slow wait) gets a `kind: explain`
   caption in `recording/storyboard.yaml`, written to be true for every take. `proof_point`, `expect` and
   `fallback` fill the run sheet (`npm run runsheet`).
5. Captions are drawn by render in a bottom strip, not while recording. `npm run record`
   (`rdk record`; add `--env-script scripts/recording-env.sh --reset scripts/reset-demo.sh --reset-each`)
   logs in, records each act, renders and redacts.
6. Review the contact sheet (`<demo>-<version>-sheet.png` in `recording/out/`) for unexplained errors
   before publishing. `playwright.config.ts` keeps `outputDir` at `recording/out/pw-results`: the kit
   throws if it overlaps `recording/out/raw`.

## Checks

```bash
npm ci
npx rdk validate
npx rdk redact --tracked
bash tests/offline/run.sh
npx tsc --noEmit
npx playwright test --list
kustomize build manifests/overlays/default
```

Recordings and planning docs are never committed (see `.gitignore`).

## License

Apache-2.0. See `LICENSE` and `NOTICE`.
