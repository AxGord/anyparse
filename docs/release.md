# Releasing anyparse

A release puts one version on two registries: `anyparse-cli` on [npm](https://www.npmjs.com/package/anyparse-cli), the built
`apq`, and `anyparse` on [haxelib](https://lib.haxe.org/p/anyparse/), the library and the installer of `apq`. It then makes the
GitHub release of the tag, with the version's section of [`CHANGELOG.md`](../CHANGELOG.md) as its text. Pushing the tag
`v<version>` does it all, through [`.github/workflows/release.yml`](../.github/workflows/release.yml).

The names differ because npm refuses to publish `anyparse`: it finds the name too similar to the package `argparse`. npm makes
that check only at a real publish of a new name. The npm name stands in `name` of `package.json`, in `NPM_PACKAGE` of
`tools/src/run/Run.hx`, which `haxelib run anyparse install` asks npm for, and in the `NPM_PACKAGE` of `release.yml` and `ci.yml`.

## With the workflow

The usual way is the project's task workflow [`release`](../.claude/workflows/release.yaml) of the workflow engine. It runs in
the main checkout and does the steps of the next section: scripts answer whatever a script can, one agent writes the changelog
text, and you answer once.

- Start it by hand with the version: `start({workflow: "release", context: {version: "1.2.3"}})`.
- Or put a line into the queue, `id: RELEASE-1-2-3` with `workflow: release` and `touches: [CHANGELOG.md]`. The id is the one
  place the line carries its version, and an id without one is refused. `after:` names the lines the release waits for.

It checks that the version is new on npm, haxelib and origin, that `main` is clean and is what origin has, and that CI is green
there. It lands the text, pushes `main` past the scrub guard and waits for CI again. That push takes `main` as it stands then,
with whatever landed since the first check, and the release is of that commit. Then it asks: it shows the commit and both texts,
lists what landed after the text was begun, and names the npm registration (step 4 of the first release) while npm has no
version the workflow published. The answer is `release`, `text` with what to change, or `stop`. Before `release` nothing is
tagged or published; after it the workflow pushes the tag, waits for the run, and checks npm, haxelib, the GitHub release and
the clean installs from outside.

A text written ahead goes into `.claude/backups/release-1.2.3.md`: its words are kept, what landed since is added, and the
date is set. A refusal says in a line what to do. `retry`, or a new start with the same version, goes on from what the world
shows and does nothing twice. A red run is answered with a row of [When a run fails](#when-a-run-fails).

Each step is a command as well, `node bin/dev.js release <step> 1.2.3`. `preflight`, `ready`, `watch` and `prove` only read, so
they serve a release by hand too. The push needs `ANYPARSE_SCRUB_LIST` in the environment of the engine's server.

## Cut a release by hand

For when the workflow cannot run.

1. Pick a version of the form `1.2.3` that npm never had, unpublished versions included. Prereleases are refused.
2. Write the version's section of [`CHANGELOG.md`](../CHANGELOG.md), above the older ones, and land it on `main`:
   `## <version> (<date>)`, the date being the day of the tag. Read the commits since the last tag (`git log v<last>..`) and
   write for a user of `apq` or the library: what is new, what changed for them, what broke. A heading inside a section is `###`
   or deeper, so a second-level heading is always a version. This is the only time the file changes: a slice never edits it,
   because every open line would then wait for the same file. The section is the text of the GitHub release, and its first
   paragraph with a link to that release is the note haxelib shows, as plain text: open it with a paragraph that says in a
   sentence or two what the release brings. Read both texts before the tag:

   ```sh
   haxe tools/dev.hxml
   node bin/dev.js release-notes 1.2.3
   node bin/dev.js release-notes 1.2.3 --note
   ```

   Leave `haxelib.json` and `package.json` alone: the workflow writes the tag's version into both manifests of its own copy,
   and the note into `releasenote`, and commits nothing back. The committed `releasenote` stays true for every version.
3. Tag the commit and push the tag:

   ```sh
   git tag v1.2.3
   git push origin v1.2.3
   ```

4. Watch the run (`gh run watch`). It is done when `github-release` and both routes of `clean-install` are green.

## The first release

npm accepts a publish from the workflow only for a package that already exists, so the first version is published by hand, from
the files the workflow built and tested:

1. Push the tag as above. The run tests and packs, then its `npm` job fails: npm does not know the workflow yet.
2. Publish the packed file of that run:

   ```sh
   gh run download <run-id> --name packages
   npm login
   npm publish ./anyparse-cli-1.2.3.tgz --access public
   ```

3. Release the same version to haxelib and GitHub, without npm:

   ```sh
   gh workflow run release.yml -f version=1.2.3 -f skip_npm=true
   ```

4. Register the workflow as the trusted publisher of the package, once: on npmjs.com, package `anyparse-cli` → Settings → Trusted
   Publisher → GitHub Actions, with user `AxGord`, repository `anyparse`, workflow `release.yml`, no environment, and
   `npm publish` allowed. The same from a terminal, with npm 11.15 or later:

   ```sh
   npm trust github anyparse-cli --file release.yml --repository AxGord/anyparse --allow-publish
   ```

   npm drops a new registration whose first publish does not follow within two days. Do this step just before the second
   release, not right after the first.

haxelib needs the password of the haxelib user `AxGord` in the repository secret `HAXELIB_PASSWORD`. npm needs no secret.

## What the run does

| job | what it does |
|---|---|
| `version` | takes the version from the tag; stops when npm already has it, or when `CHANGELOG.md` of the tag has no section for it or an empty one (one without a paragraph of text) |
| `test` | calls [`ci.yml`](../.github/workflows/ci.yml) on the tag: the tests, both packages under the release's version, the haxelib one with the release's note, and each package installed and run on Linux and Windows; the haxelib package also builds with Haxe 4.3.4, the minimum |
| `npm` | publishes the packed file `test` made, by OIDC |
| `haxelib` | waits until npm shows the version, then submits the packed file; a version haxelib already has is left as it is, its note too |
| `github-release` | creates the GitHub release of the tag, `anyparse <version>`, with the section of `CHANGELOG.md` as its text; a release that exists gets the text again, over any edit made on GitHub |
| `clean-install` | on Linux and Windows, installs from npm and, on another machine, from haxelib, and runs `apq --version` |

npm comes first because `haxelib run anyparse install` takes the prebuilt `apq` of its own version from npm. Each of these jobs
runs only in `AxGord/anyparse`, so a fork releases nothing.

`ci.yml` also runs on every push to `main` and every pull request.

On Linux the whole test suite runs, except what needs a checkout of the formatter's own corpus (`ANYPARSE_HXFORMAT_FORK`), dealt
over parallel jobs of one shard each; a job stops at its first failing test and stops the other shards. On
Windows it is the families named in `ci.yml`, the grammars, the writer and the runtime among them: the tests of the `apq`
commands, the queries and the lint rules do not all pass there yet. What Windows does prove of `apq` is that both packages
install, that the command answers its version from bash and from `cmd.exe`, and that it lints and formats a file.

## When a run fails

| what failed | what to do |
|---|---|
| anything before `npm` | nothing is published. Rerun the failed jobs, or fix it, move the tag and push it again |
| `npm`, and npm does not show the version | rerun the failed jobs |
| `npm`, but npm shows the version | run by hand with `skip_npm`, as in step 3 of the first release |
| `haxelib`, `github-release` or `clean-install` | rerun the failed jobs; a rerun does not publish to npm again. When the run is too old to rerun, run by hand with `skip_npm` |

A run by hand takes the code of the tag `v<version>`, whatever branch it is started from, and tests it again. The changelog is
the tag's too, so a tag older than `CHANGELOG.md` (v0.2.0) stops in `version`; its release exists already.
