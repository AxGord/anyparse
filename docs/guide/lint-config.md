# Lint configuration: `apq.json`

An `apq.json` is discovered by walking up from each linted file (per-file, directory-memoized — a `test/apq.json` governs the files beside and below it, and unlike a nested `hxformat.json` it EXTENDS the documents above rather than replacing the nearest one; see below) and configures that file's checks: per
rule it can disable the rule (`"enabled": false`, dropped from the default set — an
explicit `--rule` still runs it), override its reported severity (`"severity":
"error|warning|info"`, applied before `--fail-on` and the report), or set a
rule-specific option (e.g. complexity's `"max"`, which takes precedence over a
`checkstyle.json` threshold). A missing file is a no-op; a malformed one (invalid
JSON, or a wrong-typed top-level key — the file is read through a declared typed
schema) is skipped with one stderr line naming it, and the documents ABOVE it
still apply. Wrong-typed values INSIDE a rule's own options stay per-field lenient.

**An option a rule does not read is said.** A key in a rule's entry that the rule does not accept (a typo such as `excludePath`, or a key borrowed from another rule) is ignored, but not silently: one stderr line per document names the rule, the key and the keys the rule accepts, nearest to the typo first, or `accepts: none` for a rule with no options. `enabled`, `severity`, `excludePaths` and `excludeTypes` are always accepted. The line is a note, not a finding: it never changes the exit code. Every rule that reads an option declares its keys and is checked; a key under a rule that reads none says `accepts: none`. A rule id the registry does not know (`rules "typo-rule"`) is said the same way, with the ids nearest it, and the entry is ignored.

**Scoping a rule out.** Two keys of any rule's entry take the rule away from a file or a type, whichever rule it is; the rule never reads them:

```json
{"rules": {"unused-public-member": {"excludePaths": ["src/res/Ids.hx", "gen/**"], "excludeTypes": ["res.Ids", "res.gen.*"]}}}
```

`excludePaths` are globs (`*` within a segment, `**` across segments, `?`, `[...]`) relative to the directory of the document that wrote them, so a nested document's entry means ITS directory; a pattern naming a directory covers every file below it. `excludeTypes` are dotted names (`*` / `**` globs allowed) matched against the top-level type a finding sits in: `pkg.Type`, or `pkg.Module.Type` for a secondary type of a module. Only the rule's FINDINGS are dropped, never what it reads: a reference from an excluded file still counts for a cross-file rule, and `--fix` never edits a finding that was dropped. `--list-rules` reports the rule off (`config-excluded`) for an excluded file. Like every array, the list of a nearer document replaces the one above it. `avoid-any` and `avoid-dynamic` read the same key: it was a substring of the path before, it is a glob now.

**The legacy name.** `apqlint.json` is still read, in the same format and the same chain, where a directory has no `apq.json`. A directory holding both is an error naming the directory, exit 1, with nothing left written (a creating op removes what it made) — so keep one; rename with `git mv apqlint.json apq.json`.

**A nested document EXTENDS the ones above it; it does not replace them.** The
whole chain from the linted file's directory to the filesystem root is folded,
nearest first, and a document overrides only the keys it names — per key at the
top level, per rule inside `rules`, and per key inside one rule entry, so
`{"oversized-type": {"maxMembers": 100}}` raises that threshold without
re-enabling a rule an ancestor disabled or dropping the options it set. ARRAYS
replace wholesale (there is no element-wise union, because a union has no way to
spell a removal), and every relative path — a `resolutionRoots` entry, the
`compilerOracle` hxml — resolves against the directory of the document that
DECLARED it, not the nested one. A document that wants to stand alone says
`"inherit": false`, which ends the chain at itself. The walk also STOPS at a project
root — the first ancestor directory holding a `.git` or a `haxelib.json`, that
directory's own document included. Without that bound any writable ancestor
(`/tmp`, `$HOME`) would join every project's config, and `compilerOracle` names an
hxml the oracle EXECUTES. A document that exists and cannot be READ is reported on
stderr rather than dropped, because the ancestor's answer would otherwise apply
silently to a question the project already answered. Discovery used to stop at the
first document and take it wholesale, which is silent in the worst way: a nested
file naming four relaxations inherited neither the resolution scope nor the
oracle nor the rules the root opted into, and a rule that is not in the set does
not fail — it finds nothing.

**Which languages the project holds.** `apq` called with no `--lang` takes the
grammar from the files it is given; for a directory it walks the files of every
registered grammar under it and runs once per grammar that has some. A top-level
`"languages"` (array of grammar names, e.g. `["haxe", "json"]`) narrows the
grammars such a walk takes, and `"lang"` (one name) is the grammar of a call no
file names — a document on stdin, a template. The nearest document declaring each
key wins; a name no grammar registers is a usage error naming the file. A
`--lang` or a `--lang-default` on the call comes before both.

A top-level `"resolutionRoots"` (array of directory paths, relative to the
config file resolved to absolute) declares a separate RESOLUTION scope: the
`.hx` under those roots join the cross-file `SymbolIndex` that the type /
inheritance checks (`redundant-this`, `prefer-index-access`, `map-keys-lookup`),
the field-access checks (`prefer-final-field`, `prefer-final-public-field`,
`prefer-read-only-field` — a subtype declared in a root that WRITES an inherited
field vetoes the rewrite, exactly as a report-scope one does) and the REFLECTION
gates (`inline-constant`, `static-constant`, `prefer-enum-abstract`,
`orphan-accessor`, `unused-public-member` — each refuses its rewrite when a
`Reflect` / `Type.resolveClass` string anywhere in scope spells the name it would
erase) resolve against — so a class `extends openfl.display.Sprite` is seen to
inherit `addChild` even though OpenFL is not being linted. The resolution scope is
never reported and never edited by `--fix`; only the files named on the command
line are. The roots are read lazily — a run whose checks demand no cross-file
resolution never touches them.

A fix that NARROWS what other code may do with a declaration (`inline`, `final`, `static`, a narrower access, a
removed accessor, a read-only type) is withheld when a source of the project that the run did not read spells the
declaration's name: that file may override, write or extend it, and no configured `compilerOracle` build has to
compile it, so the oracle could confirm the break. The project is the directory of the outermost `apq.json` declaring
`resolutionRoots` (or a `thread-safety` closed world) above a linted file; its sources are read by name only, on the
first such finding a `--fix` reaches, and hidden directories, `node_modules` and a nested repository are left out.
A project that declares only the closed world is covered while the standard library is in the resolution scope: with
`"resolutionStd": false` (or no standard library found) and no `resolutionRoots` or `resolutionLibs`, the run has no
resolution scope to hang the question on and the fix is applied, so declare `resolutionRoots` there.
The finding is still reported, and the decline names the file and the remedy (a run that wrote nothing prints its
declines under `--verbose`):

```text
the project file tools/Outer.hx names `cfg` and this run did not read it — add its folder to "resolutionRoots" in apq.json
```

The rules under this gate: `prefer-inline`, `prefer-final-field`, `prefer-final-public-field`,
`prefer-read-only-field`, `prefer-final-class` (closed world), `prefer-final-typedef-fields`,
`prefer-read-only-array`, `prefer-private-secondary-type`, `static-constant`, `trivial-getter`, `unstored-property`
and the arm of `naming` that makes a member private.

A project that publishes a library (its root, the nearest directory holding a `.git` or a `haxelib.json`, holds a
`haxelib.json`) has users no run can read, so a fix that narrows a PUBLIC declaration of it is withheld whatever the
sources say. The finding stays, and both the report and the `--fix` run say why:

```text
src/HttpServer.hx:38:9: [info] public field 'verbose' is never reassigned; use final (prefer-final-public-field) — not fixed: the project publishes a library, whose users may rely on this public declaration — if it has none outside the project, set "closedWorld": true for prefer-final-public-field in apq.json
```

The json report carries the reason as `withheld`. A project whose library has no user outside it says so per rule:

```json
{ "rules": { "prefer-final-public-field": { "closedWorld": true }, "prefer-read-only-field": { "closedWorld": true } } }
```

The key is read by `prefer-final-public-field`, `prefer-read-only-field`, `prefer-inline` (a public instance method of a
class that is neither `final` nor private), `prefer-final-typedef-fields` (a typedef that is not `private`),
`prefer-private-secondary-type`, `trivial-getter` (a public accessor), `unstored-property` (a public property) and the arm
of `naming` that makes a member private. The `closedWorld` of another rule, `thread-safety` included, does not count. A
member without a modifier is public when its own type is `extern` or carries `@:publicFields` (a `@:publicFields` on a
superclass is not read). A private member keeps its fix, and so does every project without a `haxelib.json`. `prefer-final-class` and
`prefer-read-only-array` do not report such a declaration at all until their own `closedWorld` is set.

A top-level `"resolutionLibs"` (array of haxelib NAMES) is the preferred form
for a library that is installed through haxelib: each name is resolved to that
library's actual source directory via `haxelib libpath <name>` (honouring a
`haxelib dev` link and the currently-selected version) and its `haxelib.json`
`classPath`, so the config stays correct on every machine regardless of whether
the library is a released version, a git install, or a dev link — no brittle
machine-specific path. Resolution is LAZY and happens inside the same
resolution-scope thunk: the `haxelib` lookup runs only when a check actually
demands the cross-file index (a `--rule prefer-single-quotes` run never spawns
`haxelib`), and a name that does not resolve (a typo / uninstalled lib) is
skipped with a stderr note while the lint proceeds. `resolutionLibs` and
`resolutionRoots` coexist and union into the same scope — reach for
`resolutionRoots` when the sources are a sibling checkout not registered with
haxelib OR the project's own tree, and `resolutionLibs` otherwise.

**A project's own sources are a legitimate root, and usually the important one.**
Nothing about the key says "library": it declares the RESOLUTION scope, while the
files named on the command line are the REPORT scope. Declare `["src", "test"]`
and a one-file `apq lint src/pkg/A.hx` still resolves over the whole project.
That matters most to the reflection gates listed above, because their answer is
UNSAFE in one direction: with no roots there is no scope over the project's own
files, so the call answers "nothing in this project reflects that name" from the
one file it was handed, and `--fix` acts on it — erasing a name a sibling file
spells to `Reflect`, with the build still green. Declare the same paths the
project's own gate lints — a narrower root leaves the hole one directory smaller
— and declare them ONCE, in the outermost `apq.json`: a nested document
inherits the key, so a `test/apq.json` that says nothing about roots resolves
over the same project scope, with the paths still read relative to the ROOT
document's own directory. (Before the chain existed, discovery stopped at the
first document and took it wholesale, and a nested config without the key left
every file below it with no project scope at all.) The cost is one read+parse of the declared
tree per lint process, paid only when a check actually demands the index (a
`--rule prefer-single-quotes` run never touches it) and skipped for a report
scope that already contains the roots, since library entries dedupe against the
report paths before their sources are read. anyparse's own numbers, dated and
with the discriminating probe, are in its `docs/testing.md` § "The project
declares its own sources as `resolutionRoots`".

The installed Haxe **std** joins that same scope IMPLICITLY, with no key at all
— discovered through `HAXE_STD_PATH`, then `<HAXEPATH>/std` (the variable the
official Windows installer sets), then the std beside the first `haxe` on `PATH`
that has one, then a known install prefix, and contributed as its
target-agnostic core (toplevel `*.hx` plus `haxe/` and `sys/`). When none of
them holds a std, the run says so once on stderr (`no Haxe std found`): checks
that resolve std types then report less, or at a lower severity. Whether
`haxe.io.Bytes` resolves must not depend on the project happening to declare an
unrelated library, so a project with NEITHER resolution key still gets it. That
makes the resolution scope no longer opt-in: a config-less run is inert only in
the sense that it spawns nothing, `haxelib` included, and looks the std up at
most once per process.

Decline the std with a top-level `"resolutionStd": false` (per project) or the
`APQ_NO_STD` environment variable, any value but empty or `0` (per process, and
it also cuts the std-derived inference tables). Reach for one of them when the
sources target a different Haxe version than the machine's — otherwise there is
no way to refuse, since discovery falls through to the known install prefixes
however `HAXE_STD_PATH` and `PATH` are set.

A top-level `"compilerOracle"` (a path to an `.hxml`, relative to the config
file resolved to absolute) opts the run into treating the Haxe compiler as
ground truth: `apq` runs `haxe <hxml> --no-output` and folds the verdict back
in — report mode prints a `compiler-confirmed` note on a clean build and FAILS
the run with the compiler's errors on a broken one, while `--fix` uses it to
verify each risky autofix and revert the ones that stop the project
typechecking. Every revert is NAMED — one `risky-fix REVERTED <file> (<rule>)`
line per rolled-back edit set, beside the summary's count — because a count
alone leaves a reader with a search: attributing three reverts over an 809-file
application once took an md5 snapshot of every file before and after a sweep
plus one run per candidate rule, and still missed two, since both came from
`OracleRelaxable` rules whose widened candidate set exists ONLY inside `--fix`
and which therefore report nothing at all in any report run. A fix the compiler
rejected is remembered across runs: while the compile input has not moved (the
hxml chain, the defines, the compiler and library versions), the file and
the rewrite are the same bytes and every other file the compiler's errors named
holds the bytes it held then, a later `--fix` skips that exact edit as
`REVERTED (recorded verdict)` without compiling it, and sets it aside before it
bisects; a bisect that kept nothing is recorded whole, so not even the probes
of it that compiled are compiled again. A loop of `lint --fix` runs stops
re-proving the same rejections, and an edit rejected because of a caller
elsewhere is asked again once that caller changes. The record lives in the
project of the build, in `.apq/oracle-rejects.json` (the directory ignores
itself), so it outlives a reboot, another spelling of the scope and any
`apq oracle` run; `apq oracle --forget-rejects <scope>` drops every recorded
rejection of the projects its builds belong to, for a cause repaired in a file
the errors never named.
One rule's edits in two files that build only together (a return type and the
local receiving it) are judged together again: a file rejected alone whose
errors name another file of the run, one kept after it or one rejected as well,
is written with the rejected files it names and typechecked as one set, kept
whole when it builds. Without the key the compiler is never spawned. The compile
directory is PROBED, because `haxe <path>` resolves an hxml's relative `-cp`
entries against the process cwd and real projects write them against two
different conventions: the hxml's relative classpaths are checked for existence
under the hxml's own directory and under the config's, and the candidate
resolving strictly more of them wins (a tie keeps the hxml's own directory). So
a config in a subdirectory naming a parent build file (`"../build.hxml"`, whose
`-cp src` lives next to the hxml) and a root config naming a lime-generated
`dist/<target>/haxe/debug.hxml` (whose `-cp src` is relative to the project
root the build is invoked from) both compile with the classpaths their authors
meant.

The key is also a LIST of configurations, because one hxml answers for one set of
defines and a `#if` has two or more arms: `[{"hxml": …, "defines": [ … ], "dir": …}]`
(`defines` and `dir` optional; the plain string is the one-element list). Each
risky edit is typechecked by EVERY configuration that compiles it and is kept only
when all of them confirm; an edit no configuration compiles is declined, not
guessed at. A configuration whose own build is red before any edit, or whose
compiled set cannot be probed, is EXCLUDED and named once per run, and the others
still judge what they cover. One rule's edit sets in every file are judged
TOGETHER: written at once and typechecked by every configuration any of them
needs, so a rule whose edits all build costs one round, not one per file; a
rejected set is put back and the files the compiler's errors name are judged alone
while the rest are typechecked as one batch of their own (errors that name no
candidate judge the set as its two halves, a half with no failing file kept in
one round, down to single files judged alone); a set the oracle cannot run on at
all is judged file by file. Judged together, edits in
two files that typecheck only together now both land where a file-by-file pass
reverted each — the tree that results is still confirmed by every configuration
judging it. The summary names the oracle rounds the run
spent, how many candidate files each judged and why each was spent
(`N oracle round(s) (candidate files per round: …; by source: …)`): `safe-pass`
(the safe pass's net and its narrowing and isolation probes), `batch` (a risky
check's whole set), `cleared` (the files a rejected set's errors did not blame),
`halving`, `coupled` (rejected files that name each other), `alone`,
`writer-narrowed`, `bisect` (a probe of one file's edits), `complement` (the
confirm of what a bisect kept) and `assisted`; the counts add up to `N`. Under
`APQ_TIMINGS` each source is also its own `oracle round <source>` row. `defines` go ahead of `--each`, so every `--next` arm
of the hxml sees them. Full contract: `docs/testing.md` § "The oracle answers for
what it COMPILED, not for what you linted".

**Generating the hxml: `generate` and `generateInputs`.** An entry whose hxml a
build tool writes (lime's `update`) names how to write it, and `apq` runs that
before the configuration is used whenever the hxml is missing or one of
`generateInputs` changed. `generate` is either a command line, run through the
platform shell (`/bin/sh` off Windows, `cmd.exe` on it — so `rm -rf`, `mkdir -p`,
`find` and `printf` work on Mac and Linux only), or an object of steps `apq`
performs itself, which starts no shell and reads the same on every host:

- `run` (required) — the program and its arguments, started directly;
- `clean` — directories removed and made again empty before `run` (`rm -rf d && mkdir -p d`);
- `keep` — directory names: after `run`, every file inside a `clean` directory
  that lies under no directory of those names is deleted (`find d -type f ! -path '*/haxe/*' -delete`
  is `"keep": ["haxe"]`);
- `write` — `{"path", "lines"}` files written after `run`, one line per entry (`printf '%s\n' … > f`);
- `hosts` — `mac`, `linux`, `windows`, `bsd`: the systems whose generation produces the
  declared target. Elsewhere the configuration is skipped with one line,
  `compilerOracle skipped: <hxml> needs a mac host` — lime asked for a mac build on Windows
  silently writes a neko one instead;
- `needs` — prerequisites `{"what", "run"}`: a program whose exit status 0 means the
  machine has `what`, checked on every run — also when the generation is current, since a
  setup can go away while no input changes. A failing one skips the configuration with
  `compilerOracle skipped: <hxml> needs <what> — `<check>` exited <n>`.

`clean` and `write` paths are relative to the config and stay inside its directory;
one that leads through a symbolic link when the steps run refuses the generation,
and so does a declared hxml reached through one: any component below the config
directory, however the path spells that directory (another letter case on a volume
that folds case included), or the hxml itself when it lies outside. An object of steps is
also refused, before any `needs` check runs and without touching a recorded generation,
when its config directory is named by a path that reaches two different directories:
one as the filesystem follows it, another once each `..` is resolved in the text. A `..`
after a symbolic link that leads elsewhere does that; one after a link whose target lies
in the same directory still reaches that directory both ways and is not refused. A
directory at a declared hxml is never taken for it.
Every hxml the entry declares is deleted before `run`, so a tool that writes another
target's hxml instead leaves the configuration unavailable rather than typechecking a
stale one. A skipped or unavailable configuration is named on stderr and judges
nothing; the others still do. Full contract: `docs/cli-query-tool.md` § `lint`.

**What the member-reach analysis assumes.** With `reachConfigurationsComplete`
the member-reach analysis behind the loop rewrites reads the compilers' facts as
the truth, and it states two assumptions about the code no fact describes, one for
the project and the libraries alike. Target-language code — `__cpp__` / `__js__`,
`*.Syntax.code`, the code `@:functionCode` / `@:cppFileCode` / `@:headerClassCode` /
… paste, a native identifier — reaches only the values handed to it: its arguments
(`{0}` placeholders) and what its text names — a local or parameter by its name,
the object its method runs on by a spelling of `this` or the name of one of its
members (hxcpp reaches one unqualified), a static variable by its name beside its
class's or alone in its own class's code — and it makes an instance of a program
class only through the reflective producers its callers name. And it reaches a
member by a computed name, or runs a function with a receiver it is handed, only
inside the reflection whose call sites the facts record. The same assumption
decides what target code met on the way may do to the member a rewrite asks about:
its arguments include those of a call through a chain of names untyped code leaves
to the target (`untyped __global__.String(p, n)`), whose names count as its text,
and a value of a type the compiler represents itself and never null (`Int`,
`cpp.Char`) is no object. A site whose text names the member, or that reaches an
object carrying it — any object, once an object of that type may have left the type
system — answers nothing; any other site runs only the function values it is handed
and the members of the objects it is handed by their names. Target code whose text is
computed rather than a string literal leaves the analysis without an answer, and
so does a class value made from a name computed at run time (`Type.resolveClass(name)`)
— unless the project declares which classes such a name may make.

**`reflectiveClasses`** is that declaration, and like `reachConfigurationsComplete`
it is the project's responsibility: a list of globs over qualified type names
(`pack.sub.Name`; `*` within one dotted segment, `**` across segments, `?` and
`[…]` as in path globs). It names every class a class value may be of when the
facts cannot read the name it was made from: a name computed at run time and
handed to `Type.resolveClass`, a producer read as a value (`var f = Type.resolveClass`)
and a class declaring one read as a value — the project's code and the libraries'
alike, in every build it ships. A glob matches the class actually made, by its own
name: declaring `domain.Node` declares none of its subtypes. A literal handed to a
producer directly still names its one class whatever the list says, and a
producer's body the compiler splices in (`Type.resolveClass` on js by default)
lost its name — which may have been such a literal — so it still leaves the
analysis without an answer. The reach analysis reads it only under `reachConfigurationsComplete`; without
the key such a name may name any class. A glob matching no class the builds typed
is reported once per run (`reflectiveClasses "<glob>" matches no class the builds
typed`): a misspelling, a class gone, or one no build compiles — which
`Type.resolveClass` cannot find there either. `thread-safety` reads the same list
under its own `closedWorld` instead (a run over the whole closed project): it bounds a
class type parameter by its instantiations only when no object of a class leaving it
free can be made from a computed name. A run whose linted paths declare
different lists, or some none, takes such a name to name any class.

```json
{ "reachConfigurationsComplete": true,
  "reflectiveClasses": ["domain.nodes.*", "swf.exporters.animate.AnimateLibrary", "__ASSET__fonts_*"] }
```

**`reflectiveMethodHolders`** is the same kind of declaration for the other half of
reflection by a computed name: which classes' METHODS such a name may name — read
as function values, or written over. A method read by a name computed at run time (`Reflect.field(o, name)`,
`Reflect.getProperty`, any `Reflect`/`Type` member that may read a member's value)
is a value of no type, so a call of a value of any function type may run it; without
the key it may be any method of any object the read may be handed. With it, such a
read — and a reflective member or `Reflect`/`Type` itself read as a value, which
whatever calls it later hands a computed name — obtains a method only off an object
of a class one of the globs matches (or off such a class as a value, for a static).
Globs as in `reflectiveClasses`, matched against the class of the object read by its
own qualified name: declaring a class declares neither its subclasses nor its
superclass (where the facts cannot tell the two apart — an escaped instance of a
subclass counts as one of each class it extends — the answer stays the conservative
one). The same bound holds for what such an access RUNS: a method other than an
accessor runs off an object only when its class is declared (it runs that class's
methods and those it inherits), while `Reflect.getProperty`/`setProperty` still run the
getter or setter of an object of any class. The same bound holds for a WRITE by a
computed name (`Reflect.setField`/`setProperty` handed a name computed at run time, or
`Reflect` read as a value): it may replace a `dynamic` method only of an object of a
declared class, so a call of a `dynamic` method of any other class runs its declared
bodies and the values the facts see stored into it, by a typed write, by a write naming
it, or through its constructor's parameter (without the key, such a write may store
anything into any of them). It bounds methods only: a variable is read
whatever the list says, and a name a literal spells still names its one member. The project's responsibility, read only
under `reachConfigurationsComplete`, for the project's code and the libraries' alike;
list the classes whose methods code obtains — or whose `dynamic` methods it replaces —
by a name it computes: a callback dispatcher calling the handler objects it was handed
(lime's `JNI.onCallback`), a copy over `Type.getInstanceFields`, a decoder setting the
fields a payload names on an object of a class with a `dynamic` method — and no others: a read of parsed data, a structure or
a JSON value obtains no method, and neither does one over the names `Reflect.fields`
lists where that lists an instance's variables only (hxcpp, js). A glob
matching no class the builds typed is reported once per run, and a run whose linted
paths declare different lists, or some none, takes such a read to obtain any method. `thread-safety` reads the same list under its own `closedWorld`: it follows a parameter of a function into its calls (what a reflective write stores) only when no class the list names may lend that function. So an incomplete list now costs `thread-safety` RECALL as well: a class left out whose method a computed read does obtain is followed as if its every call were seen, and a lock handed to it that way is missed.

```json
{ "reflectiveMethodHolders": ["lime._internal.backend.native._NativeApplication.OrientationChangeListener",
    "ext.filedlg._FileSave.AndroidHandler", "openfl.filesystem.File"] }
```

**`ownedTypes`** declares which layer of the project OWNS a type or a member, for the
`owned-types` rule (inert without the key). Each entry names `types` (qualified type
paths, `pkg.Module.Sub` for a sub-type; a path with a wildcard is a glob in the syntax of `owners`
that owns every non-private type it matches, `pkg.**` a whole package) and/or `members` (`pkg.Module.build`,
`pkg.Module.new` for construction), the `owners` that may reach them (globs over
qualified names as in `reflectiveClasses`, matched against the module a mention is
written in and the type declaration enclosing it; the declaring module always owns its
types), and `why` — quoted in every finding. An entry naming no owner, nothing owned
or no reason is dropped with a stderr line. Like every array of the chain, a nearer
`apq.json`'s list replaces an ancestor's. Semantics and limits:
`docs/cli-query-tool.md` § "`owned-types`".

```json
{ "ownedTypes": [
    { "types": ["anyparse.query.SymbolIndex.ImportInfo"],
      "owners": ["anyparse.query.TypeNameBinding", "anyparse.query.ImportBindings"],
      "why": "imports are read through the name-resolution layer" },
    { "members": ["anyparse.query.SymbolIndex.build"], "owners": ["anyparse.query.RefactorSupport"],
      "why": "the index host builds and memoises the index" } ] }
```

A top-level `"compilerOracleServer"` (boolean, default `false`) moves the
REPORT-mode oracle onto a WARM Haxe compilation server shared by every `apq`
process on the machine, instead of a fresh compile per run. The first lint
spawns a detached `haxe --wait <port>`, drives its initial compile, and records
the port and pid under the OS temp dir (`apq-oracle-<digest>.json`, keyed by the
hxml and its compile directory); every later lint typechecks through
`--connect`. The warm typecheck costs a small fraction of a cold compile, so the
oracle stops dominating a narrow lint; the very first call, which spawns the server
and drives its full compile, costs one run's worth of the cold path it then
replaces. It is opt-in because the server DELIBERATELY outlives the run
that started it — `APQ_NO_ORACLE_SERVER` (any value but empty or `0`) declines
it per process, and the recorded pid is how a daemon you no longer want gets
stopped. Every condition the warm path cannot decide under (nothing recorded, a
dead pid, no free port, or a port that answers as something other than a
compilation server) falls back to the cold compile, so the key changes what a
verdict COSTS, never what it is.

Two exclusions are deliberate. The `--fix` verification never uses that shared
server: a compilation server compares modification times at one-second
granularity, so a file written in the same second as the compile that read it
stays frozen at its previous content — exactly the question a post-write
verification asks. For the same reason every linted file modified since the last
compile is `server/invalidate`d before the typecheck, which leaves as a residual
only a file OUTSIDE the linted set written within that same second.

Every `--fix` run starts servers of its OWN instead, `--rule` or `--category`
subsets included — one `haxe --wait` per configuration, once the
compiler-facts compiles are in (at the start for a run that starts no facts
compiles early, such as a `--rule` subset), each
warming with a first compile in the background, all ended with the run (they
are jobs of the run's process driver, so they also die with a killed `apq`,
and each is TETHERED to that driver, so a SIGKILL of the process group `apq`
and the driver share takes them too; `OracleServerPool`, `SpawnJob.tethered`).
The `explicit-local-type` / `explicit-type` display server is such a job as well. Its plain typechecks — the risky fix's covering compile
and bisect probes, the oracle-assisted batch — go through them, and every path
the run may write whose TEXT moved since a server's last compile is
`server/invalidate`d first, so the one-second granularity cannot freeze a file.
Only a warm ACCEPTANCE is believed: a configuration a server rejects is
compiled again cold, its first one beside the warm compiles, because a server
can re-emit a stale null-safety diagnostic. A server of these typechecks
that leaves a request unanswered (a minute for a short one, ten for a compile)
is ended, and its configuration is compiled cold from then on; the display
server has no such bound. The `-v` compiles (baselines,
coverage) stay cold; the risky phase of a full `--fix` run is what they shorten. `APQ_NO_ORACLE_SERVER`
declines these too, as does a machine whose compile budget cannot hold one
server per configuration.

```json
{ "resolutionLibs": ["openfl"] }
```

```json
{ "compilerOracle": "../build.hxml" }
```

```json
{ "compilerOracle": "build.hxml", "compilerOracleServer": true }
```

```json
{ "compilerOracle": [
	{ "hxml": "build.hxml" },
	{ "hxml": "build.hxml", "defines": ["android"] }
] }
```

```json
{ "compilerOracle": [
	{ "hxml": "dist/oracle/win/windows/haxe/release.hxml", "dir": ".",
	  "generate": { "clean": ["dist/oracle/win"], "keep": ["haxe"],
	                "run": ["haxelib", "run", "lime", "update", "windows", "-cpp", "--app-path=dist/oracle/win"] },
	  "generateInputs": ["project.xml"] },
	{ "hxml": "dist/oracle/mac/macos/haxe/release.hxml", "dir": ".",
	  "generate": { "hosts": ["mac"], "clean": ["dist/oracle/mac"], "keep": ["haxe"],
	                "run": ["haxelib", "run", "lime", "update", "mac", "--app-path=dist/oracle/mac"] },
	  "generateInputs": ["project.xml"] },
	{ "hxml": "dist/oracle/android/android/haxe/release.hxml", "dir": ".", "defines": ["android"],
	  "generate": { "needs": [{ "what": "lime setup android", "run": ["haxelib", "run", "lime", "config", "ANDROID_SETUP"] }],
	                "clean": ["dist/oracle/android"], "keep": ["haxe"],
	                "run": ["haxelib", "run", "lime", "update", "android", "--app-path=dist/oracle/android"] },
	  "generateInputs": ["project.xml"] }
] }
```

```json
{ "resolutionStd": false }
```

```json
{ "resolutionRoots": ["../lib/openfl/src"],
  "rules": {
    "naming":                        { "severity": "error" },
    "complexity":                    { "max": 15 },
    "fold-adjacent-string-literals": { "enabled": false }
  } }
```

## Keys at a glance

Every top-level key the typed `apq.json` schema declares, all optional (an empty `{}` is a valid config); `languages` and
`lang` are read apart from it and described above. The table is generated by `node bin/dev.js docs-gen`.

<!-- docs-gen:begin config-keys -->
| key | type |
|---|---|
| `categories` | `Map<String, JValue>` |
| `compilerOracle` | `JValue` |
| `compilerOracleServer` | `Bool` |
| `frameworks` | `Array<JValue>` |
| `inherit` | `Bool` |
| `languageVersion` | `String` |
| `ownedTypes` | `Array<JValue>` |
| `reachConfigurationsComplete` | `Bool` |
| `reflectiveClasses` | `Array<String>` |
| `reflectiveMethodHolders` | `Array<String>` |
| `reportSummaryThreshold` | `Int` |
| `resolutionLibs` | `Array<String>` |
| `resolutionRoots` | `Array<String>` |
| `resolutionStd` | `Bool` |
| `rules` | `Map<String, JValue>` |
<!-- docs-gen:end config-keys -->
