# Getting started

Installing `apq` and a first query and rewrite. Every flag of a command: `apq <command> --help`.

## Install from npm

```sh
npm install -g anyparse-cli
apq --version
```

The package carries the built engine, so it needs Node.js 18 or later and nothing else: no Haxe, no
git, no shell — on Windows npm makes an `apq` command that `cmd.exe` runs as it stands. PowerShell picks
npm's `apq.ps1` script instead, and the default execution policy of a Windows client (`Restricted`)
refuses to load it. Either call `apq.cmd` there, or allow local scripts for your user with
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`; which one fits depends on the policy you keep.

The first call saves a compile cache for the later ones, in the install directory or, when that takes
no write, in your user cache directory. A command that asks the Haxe compiler or git (`lint` with a
`compilerOracle` configured, `changed`, `graph --diff`) still needs that program on your `PATH`.

## Install from haxelib

```sh
haxelib install anyparse
haxelib run anyparse install
```

The second command installs the prebuilt `apq` of the library's own version, `anyparse-cli@<version>` from npm, with
`npm install --global`. That needs only Node.js 18 or later, which brings npm; npm puts the `apq` command into its global
directory (`npm prefix --global`; on macOS and Linux, `bin` in it).

| call | where `apq` comes from |
|---|---|
| `install` | npm; the build from source when there is no npm, its registry does not answer, or that version is not published |
| `install --build` | the build from source; npm is not asked |
| `install --from <tgz>` | an npm package packed as that file, for a machine without a network; it never falls back to the build |

When the build takes the place of npm, a line of the output says why. When npm itself refuses (it may not write its global
directory, or an `apq` it did not install stands there), the install stops with npm's message.

The build from source needs [Haxe](https://haxe.org) 4.3.4 or later and Node.js 18 or later on your `PATH`; the `hxnodejs`
haxelib it needs is installed when it is missing. It installs for your user and does not overwrite an `apq` it did not put
there, such as the link of a source checkout below: it names the file and stops.

| system | the engine | the `apq` command |
|---|---|---|
| macOS, Linux | `~/.local/share/anyparse` (`$XDG_DATA_HOME/anyparse` when that is set) | `~/.local/bin/apq`, a link |
| Windows | `%LOCALAPPDATA%\anyparse` | `%LOCALAPPDATA%\anyparse\apq.cmd` |

Every install ends by running the new command, and fails when its version is not the library's. The command does not go
through haxelib and stays when the library is updated or removed; run `haxelib run anyparse install` again to bring it to a
new version. When the directory of the command is not on your `PATH`, or another `apq` comes first there, the installer says
so and what to do, and changes nothing itself.

In a checkout registered with `haxelib dev anyparse <dir>`, run `haxe run.hxml` there once before the first
`haxelib run`: the compiled run script comes with the package and is not in git.

## Build from source

Requires [Haxe](https://haxe.org) 4.3.4 or later, Node.js and the `hxnodejs` haxelib (for the JS-based CLI).

```sh
git clone https://github.com/AxGord/anyparse
cd anyparse
haxelib install hxnodejs
haxe bin/apq-js.hxml          # builds bin/apq.js — the query/refactor CLI
```

`bin/apq` is the launcher of the engine. Put it on your `PATH` for a global `apq`:

```sh
ln -s "$PWD/bin/apq" ~/.local/bin/apq
```

After that, `apq <cmd> …` runs `bin/apq.js`; a `.hx` argument picks the Haxe grammar, and
`--lang haxe` names it where no argument does. (`bin/hxq`, the old Haxe preset, is a
stub: it runs nothing and says `hxq was renamed to apq`.) The launcher
auto-rebuilds the shared `bin/apq.js` when `src/` changes, but only when run from inside this
repository's main tree; from any other directory a stale engine runs with a one-line warning
(rebuild with `haxe bin/apq-js.hxml` or pin `APQ_BIN`). `APQ_SHARED_REBUILD=0` disables the
shared rebuild everywhere.

## Quickstart

Given `Sample.hx`:

```haxe
class Sample {
	public function area(width:Int, height:Int):Int {
		final total = width * height;
		return total;
	}
}
```

**Find by structure, not regex.** Match every multiplication, every `return`, or a
declaration by name:

```sh
$ apq search '$a * $b' Sample.hx
Sample.hx:
  3:16: match (a=width, b=height)

$ apq ast Sample.hx --select 'FnMember:area'
(FnMember
  area
  (Required width)
  (Required height)
  (Named Int)
  (BlockBody
    (FinalStmt total (Mul (IdentExpr width) (IdentExpr height)))
    (ReturnStmt (IdentExpr total))))
```

**Resolve a symbol with scope awareness** — declarations, reads and writes, each
pointing back at its binding:

```sh
$ apq refs total Sample.hx
Sample.hx:
  3:2: [decl] total
  4:9: [read] total -> 3:2
```

**Refactor at the AST level.** Operations take a `<line>:<col>` cursor (the exact
coordinate `refs` prints), print the rewrite to stdout, and apply in place with
`--write`. Everything but the touched span stays byte-identical, and a result that does
not re-parse is rejected rather than written.

```sh
$ apq rename Sample.hx 3:8 prod          # rename the binding at the cursor + its uses
class Sample {
	public function area(width:Int, height:Int):Int {
		final prod = width * height;
		return prod;
	}
}

$ apq inline Sample.hx 3:8               # inline the local into its single use
class Sample {
	public function area(width:Int, height:Int):Int {
		return (width * height);
	}
}

$ apq change-sig Sample.hx 2:18 1,0      # reorder params (+ resolvable call sites)
class Sample {
	public function area(height:Int, width:Int):Int {
		final total = width * height;
		return total;
	}
}
```

Every query and most refactors accept `--json` for machine-readable output — the
combination of stable line:col coordinates, JSON, and re-parse validation is what makes
these operations safe to drive from scripts or coding agents.

For the full flag set on any command: `apq <cmd> --help`.
