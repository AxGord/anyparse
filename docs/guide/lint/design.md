# `design` rules

Metrics, duplication, project contracts, concurrency. One section per rule, by id; each rule's language, default and fix marker are in the [rule index](../../lint-rules.md#design), and a suite test fails when a registered rule has no section here or a section names no rule of this category.

## `anon-type-dup`

An anonymous structure type written out at least `minOccurrences` times (default `3`) across the
lint run — a shape that has earned a name. `Info` and DEFAULT OFF. The typedef's name is a human's
choice, so the finding is report-only: its message names the command that extracts it,
`apq extract-typedef <file>:<line>:<col> <pkg.Name> --scope <dir>` (the place of its earliest occurrence, a
placeholder name, the directory holding every occurrence). One finding per shape, with the count and the
number of files.

Shapes are compared structurally: field order, separators and whitespace do not matter, an optional
field differs from a required one, and nested structures compare the same way. A structure with
fewer than `minFields` fields (default `2`), one with an extension (`> Base`) or a `#if`, and the body
of a `typedef` itself do not count. The groups are cross-file, so lint the whole project: one file
alone shows only its own repeats.

```haxe
function a():{ x:Int, y:Int } …
function b(p:{ y:Int, x:Int }) …
var c:Array<{ x:Int, y:Int }>;   // one finding: 3 occurrences of { x:Int, y:Int }
```

### Naming a structure: `apq extract-typedef`

`apq extract-typedef <file>:<line>[:<col>] <pkg.Name> [--scope <dir>] [--write] [--fix]` names the structure
written at the address. It creates `pkg/Name.hx` under the source root of the addressed file, holding
`typedef Name = <the structure as written>` and the imports its field types need, and rewrites every occurrence of
the same type in the scope to `Name`, adding the import each file needs. Without `--scope` only the addressed file
is searched. An occurrence is the same type when its fields are the same in any order, every type name in it denotes
the same declaration as in the addressed one, and no type parameter of the enclosing class or function is among them;
one that fails a part is left as written and listed. The files that change are written together or not at all, and
a type of that name, or a file already at the path, refuses the run.

### Naming a structure: `named` (deprecated)

`named` still works and every lint run that reads it says so: use the op above instead. `lint --fix` extracts a
structure only when the config names it. `named` maps the full path of the typedef
to create onto the structure's fields, each written as `name: Type` (a leading `?` marks an optional one):

```json
{ "rules": { "anon-type-dup": { "enabled": true, "named": {
  "pkg.Receivers": ["actions: Array<Array<Item>>", "manager: Array<Array<Item>>", "object: Item"]
} } } }
```

The fix creates `pkg/Receivers.hx` under the source root the occurrences' files sit in, with the imports
its fields need, and rewrites every matching occurrence to `Receivers`, adding the import each file needs.
An occurrence matches only when its fields equal the list exactly — same names, types, optionality and
written order, whitespace aside — so a structure differing in one optional field, or spelling the same
fields in another order, is left as it is. The files that change are written together or not at all. A
module already at that path is never overwritten: the finding stays a report.

## `callback-out-param`

A call to a function of the project where an argument, or a field of a structure argument, is a lambda whose whole body
stores its parameter into a local of the calling function that is read after the call: the function's results leave through
out-parameters instead of its return value. `Info`, DEFAULT OFF, a risky cross-file fix: with a `compilerOracle` the fold is
typechecked and reverted when the project does not build; with none the rule only reports.

```haxe
var total:Null<Int> = null;
final status:Int = Lib.run({id: 1, counted: sum -> total = sum});
trace(status, total);
// -> final r = Lib.run({id: 1});
//    final status:Int = r.result;
//    trace(status, r.counted);
```

A callback the function calls inside a loop or inside a nested function runs an unknown number of times — a stream, such as
a progress printer — and is never flagged. A callback the function stores into a field or collection or passes on to another
function may run after the call returns, so its result is not an out-parameter either, and the call is never flagged —
unless the function it is passed on to is itself one the rule folds (below).

The fix folds the function when every caller is known and agrees: the function is static or private, the project's call
graph (the one `apq callers` reads) resolves every call of its name to it and names it nowhere as a value, the whole
project is indexed (`resolutionRoots`) and every caller is in the lint run, every caller passes each callback as
such a setter or omits it, the setter's local is read only after the call and in the call's block, and the function calls
each callback at one site (bare or under an `if (cb != null)` guard), outside any loop, with one value. Under a guard the
value must be provably side-effect-free, since after the fold it is computed for a caller that omitted the callback too;
and the callers' local must start from a value that names nothing (a literal, `null`), since that value moves into the
function. The function then returns a typedef `<Name>Result` beside its type, holding `result` (what it returned before,
absent when it returned nothing) and one field per callback, typed as the callers' locals are; the callback leaves its
parameter list or its options typedef, and each call statement turns into `final r = f(…)` with every read of the local
becoming `r.<callback>`; a second such call in the same function gets `r1`, and so on. A caller that omits the callbacks
reads `f(…).result`.

A caller that only hands its own callback parameter on whole to the function, under the same name
(`static function relay(?counted:Int->Void):Int { return Lib.run({id: 3, counted: counted}); }`), is a forwarder and is folded
in the same fix: it loses the parameter and returns the function's `<Name>Result`, and its own callers are rewritten as the
function's are, by the same conditions — all known, each passing a setter, omitting the callback or forwarding it again, at
every level of the chain. A forwarder must have a block body with that call as its one `return`, declare the function's
return type, and sit in the module declaring the record. A callback the fold leaves alone — one the forwarder keeps for
itself, or one the function stores — stays a parameter, and a caller's setter for it stays at the call.

A caller may pass options another function builds: `Lib.run(make(3, n -> seen = n))`, where every return of `make` is a
structure value of the options type it declares and the field holds a parameter of `make`, written as a function of one
parameter and used for nothing else. The fold then takes the field out of each returned structure, the parameter out of
`make`, and its argument out of every call of `make`; the caller reads the record as any other. `make` must be static or
private with every caller known and in the lint run, and a call of it that builds options for anything else may hand it only
a lambda that does nothing (`_ -> {}`) or omit the callback. Which argument of a call fills the parameter must be known: a
call that may skip an optional parameter before it, a static extension's call, and one with a conditional region among its
arguments keep the function as written. A field `make` fills with a value of its own is a real sink. Options that are any
other value (a local, a parameter, a conditional) keep the function as written too, and the reason names the call and what
it passes.

A forwarder that does more with the call than return it, but returns a record of its own — a typedef of a structure type
declared in its module, returned at every exit as a structure value after the call, in the call's block — extends that
record instead: the callback it hands on becomes a field of the typedef (stated the way its fields are) and of every value
it returns, read off the function's record, which the call, stripped and hoisted into `final r = f(…)`, now gives. The
forwarder may store other callbacks of the same call as any caller does, and its call may be the whole body of a lambda
carried out through the call around it, as above. Its own callers read the new field off the value they already get:
`final r = relay(); final t:Tally = r;`, every read of their local becoming `r.<callback>`; one omitting the callback is
left as it was.

```haxe
typedef Tally = {var status:Int;}
static function tally(?counted:Int->Void):Tally {
	final status:Int = run({id: 3, counted: counted});
	return {status: status};
}
// -> typedef Tally = {var status:Int; var counted:Null<Int>;}
//    static function tally():Tally {
//        final r = run({id: 3});
//        final status:Int = r.result;
//        return {status: status, counted: r.counted};
//    }
```

Anything else is reported with the reason after `report-only:` — a forwarder that does more with the call than return it
and has no record of its own to extend, one whose record already holds the field or that returns it other than as a
structure value, a forwarder that sits in another module, an instance method anyone may call, a function handing the callback or its options on to a
function that does not call it, a function that may call the callback more than once in one run or calls it at two sites. Every other call of a folded
function names the one whose fix carries the fold (`folded by the fix at <file>:<line>`).

## `complexity`

a function whose cyclomatic complexity exceeds the threshold — the built-in default (20), or a `CyclomaticComplexity` max adapted from a project's `checkstyle.json` (decision points: `if`/`while`/`for`/`catch`/`&&`/`||`/`?:`/`??`, plus a `switch` counted ONCE — cognitive-complexity style, identified by `RefShape.switchKinds` — rather than once per `case`, so a flat dispatcher / arg-parser is not a false hotspot; branches nested inside case BODIES still count) — report-only

## `duplicate-code`

a run of three or more consecutive statements that appears, identical up to whitespace, in two or more places within the SAME file — a copy-paste clone the user's rule says to always extract ("duplication is a bug, not a design choice"); `Info`, REPORT-ONLY (extraction is a refactoring — `apq extract-method` — not a mechanical span edit). Purely structural (no type information). v1 scope, deliberate: IN-FILE only (cross-file clone detection is a future axis needing a project-wide index and noise control); WHITESPACE-ONLY normalization (statements compare by source text with every run of spaces / tabs / newlines collapsed to a single space and the ends trimmed — NO identifier / alpha-renaming normalization, so only exact-logic clones match and the check has zero false positives by construction; a comment inside a statement span makes it textually different — not a clone; a comment between statements is trivia and does not affect equality). A run is a maximal sequence of direct-child statements of a `ControlFlowSupport.blockKinds()` node (function body / nested block / block expression — the same seam `dead-code` uses); the two occurrences may sit in different blocks and different block kinds (a method body vs an `if` body). A five-statement clone is reported ONCE as its maximal run, not as three overlapping three-statement windows (span-containment drops the sub-windows). Occurrences of one clone family are NON-OVERLAPPING — the document-earliest is the original, each later non-overlapping occurrence is a finding, so three occurrences produce two findings and a self-repeat like `a; a; a; a` (whose only second window overlaps the first) yields none. Content gate: a run must total at least three statements AND at least 40 non-whitespace characters, so a triple of trivial one-liners (`i++; j++; k++;`) is not flagged. Runs entirely inside an `opaqueKinds` (macro reification) subtree are skipped. The finding is spanned from the first to the last statement of the duplicated run at the later occurrence, and the message points at the first occurrence's line. Grammar-agnostic: a grammar with no statement / block concept (a binary format) returns null from `controlFlowSupport` and the check is a no-op

## `duplicate-code-renamed`

The renamed reading of `duplicate-code`: runs of three or more statements that are the same
once every LOCAL name — parameters, locals, loop variables, `catch` binders, pattern captures — is
replaced by its position. Two copies that differ only in what their locals are called are one clone;
members, types, called names and literals must still match. `Info`, DEFAULT OFF and report-only:
renaming buys clones a reader may judge coincidental, and extraction is a design decision.

It is a separate rule id so its findings keep their own history and it can be switched off without
the exact reading. Everything else — block scope, layout-insensitive comparison, same-file and
cross-file passes, thresholds — is `duplicate-code`'s.

```haxe
for (item in items) { total += item.price; count++; seen.push(item); }
for (row in rows)   { total += row.price;  count++; seen.push(row); }   // one renamed clone
```

## `extract-repeated-expression`

A pure, non-trivial value expression that appears three or more times, identical up to whitespace,
within ONE function body — a candidate for `final x = <expr>;` so the value is computed once. `Info`,
report-only: whether the extraction reads better, and where the `final` goes, is the author's call.

A candidate is a field chain at least two hops deep, a call, or an index access; it must be pure (no
call that is not provably pure, no property getter). Repeats that sit in different branches of one
`if` / `switch` never run together and are not grouped; a method name in callee position and the
target of a write are not values; a shorter expression inside a longer repeated one is reported only
at the longer form. Occurrences must read one value: a write to any part of the expression between
two of them splits the group.

```haxe
w = layout.bounds.width * 2;
h = layout.bounds.width / ratio;
log(layout.bounds.width);   // reported: layout.bounds.width appears 3 times
```

## `fix-text-syntax`

The text of an EDIT that spells syntax of the grammar it edits: a fix that builds `return v;`, `final x = e;` or
`inline ` as a string instead of asking a grammar component to spell the construct. `Info`, DEFAULT OFF, report-only and
without an autofix (the replacement is a call into a component, not a text). Inert until the config names the `roots` it
reads.

An edit is an object literal setting both `spanField` and `textField` (default `span` and `text`). Its text spells syntax
when a literal part of it carries a token of the grammar's own vocabulary (`GrammarPlugin.tokenSpans`: a keyword, a
delimiter, an operator) — a string literal written there, joined by `+` or a ternary, or held by a local the text names.
A name, whitespace, a hole, a deletion and a copied source span spell none. No word list is kept: the grammar that parsed
the file says what its tokens are.

One hop through a helper: a function of the same file whose `return` holds such a literal is reported (at the function)
when its call is the text of an edit or an argument of a `sinks` call, directly or through a local holding the result.
`sinks` are dotted callee spellings. A builder spread over two calls, or a helper in another file, is not followed.
A helper is found only through a BARE-identifier call: `this.h()` and `T.h()` are silent, because a name before a dot
would need type resolution to say which `h` it reaches. A local's initializer is the FIRST declaration of that name in
the enclosing function, with no scope resolution, so a shadowed or later re-declared local can be misread.

```json
"fix-text-syntax": { "roots": ["src/anyparse/check", "src/anyparse/query"],
    "sinks": ["AddMember.memberEdit", "AddMember.addMember"], "baseline": "known-sites.json" }
```

A finding carries its identity as data (type and function, then the literal part or `helper -> sink`), so a snapshot
of `apq lint --format json` identifies a site however lines move. The `baseline` option names such a snapshot, resolved
beside each `apq.json` of the file's chain; the rule then reports only the sites it does not hold, so a project adopts
the rule with its standing sites recorded. This project commits the snapshot at `test/testkit/fix-text-syntax.baseline.json`;
`unit.check.common.design.FixTextSyntaxBaselineTest` runs the rule without the option and fails on a site the snapshot
lacks and on a recorded site that is gone, so the list only shrinks. A slice that migrates sites away records it again
(`APQ_FIX_TEXT_RECORD=1`, the command is in the test's class doc).

## `guard-pin-arm-reach`

A test pinned as a GUARD whose class names a mutation arm (a killer on a sibling test) that cuts a member this test
calls — the arm may kill the guard, which would make it a control. `Info`, DEFAULT OFF and report-only: inert until the
config names the pin spellings and the arm registry. The registry is a JSON document (or a directory of them) whose `arms` array holds
`{name, type, method}` records; a relative `armRegistry` is resolved beside each `apq.json` of the file's chain,
nearest first. A record with one of those fields no string, or a document that is no JSON or holds no `arms` array, is a
finding without a coordinate that names the document, the arm and the field, once per run on the first file whose config
names that registry; the rest of the registry still applies. A test reaches an arm when its body names both the arm's `method` and the last segment of its `type`; an
arm the guard names as its own killer is a declared kill and is left out. The match is by spelling, so a finding is a
question — answer it with a killer, a `control` pin, or a `noqa` beside the reason the arm leaves the test green.

```json
"guard-pin-arm-reach": { "pinMeta": "@:pin", "guardArgument": "guard", "killerMeta": "@:killer",
    "armRegistry": "testkit/arms" }
```

## `hand-source-scanner`

Source text of a language read by hand: a loop that reads the characters of a text and tracks its own lexical state (strings, escapes, comment openers, `#if` directives, bracket depth), or a search of source text for a piece of syntax (`source.indexOf('(')`). The construct is already known to an AST node that spans it or to a grammar declaration; a finding says to read that, or, when none does, to declare the construct in the grammar and generate the reader. A shared hand scanner is another hand-written answer, not that one. `Info`, DEFAULT OFF and report-only, enabled in this project's `apq.json`, where the lint gate refuses growth of its findings against the base. Haxe only.

A loop is reported when it reads characters (`fastCodeAt`, `charCodeAt`, `charAt`, or a `'x'.code`) and also: compares at least two of {a quote, a backslash, a comment opener, `#if`}; or compares a quote and assigns a flag or constant to a local declared outside the loop; or compares an open / close bracket pair (`()`, `{}`, `[]`) and steps an Int local both up and down by one. A character is named by a one-character string literal or its code that is an operand of an equality test or a case pattern (one only emitted or stored names nothing); a comment opener is a spelled `/*` or `//`, a `/` beside a `*`, or two compared `/`. The outermost loop of a nested scanner carries the finding, and its message names the enclosing function.

A call is reported when `indexOf` / `lastIndexOf` searches for a string literal that spells Haxe syntax (`(` `)` `{` `}` `[` `]` `;` `:` `=` `->` `=>` `/*` `*/` `//`) in a text that is a `source` / `src` name or a `substring` / `substr` window cut from a text. A search for a dot or a newline, and one over any other name, is not reported. A function is also reported when it searches a text with `indexOf` / `lastIndexOf` for a name held in a parameter or local, keeps the result in a local, and reads a character (`charCodeAt`, `fastCodeAt`, `charAt`) at an index that mentions that local or one derived from it (`at - 1`, `at + name.length`): a hand word-boundary test of the hit's neighbours. A bare occurrence test, a search for a constant, a search for one character and a search over a string literal are not reported. A test that locates an offset in its own fixture text is reported like any other: that is a hand search of a source, and the project decides per path with `allow`.

```haxe
while (i < s.length) {
    final c = s.fastCodeAt(i);
    if (c == 34) inString = !inString;   // reported: a quote beside a state variable
    i++;
}
final open = source.indexOf('(');        // reported: a search of source text for syntax
```

Option `allow`: an object of path fragments, each with the reason the file may read text by hand — code that scans another alphabet (a regex source, a command template, a generated lexer). A reason that names an owner of the same question is no reason.

Option `nameSearchAllow`: the same shape, read by the name-search report only. It lists the files whose hand word-boundary tests the project counts without yet replacing, so the gate refuses growth while the older shapes of those files stay reported; `allow` keeps its meaning of another alphabet.

Option `patternScope`: the same shape, path fragments of code that reads a tool's output, a command line or source text. In a file under one, every regex literal (`~/…/`) and regex construction (`new EReg(…)`) is reported, and so is a `startsWith` test for a literal holding a colon or a blank — the label of a line (`line.startsWith('resumed:')`); a path or flag prefix (`'src/'`, `'--'`) is not. The message spells the pattern (a construction's options too), and a regex or label inside a loop already reported is a finding of its own, so the lint gate refuses a new or changed regex or label and keeps an old one unchanged. This project scopes `tools/src/dev/` and `src/anyparse/query/cli/`, where review, not the gate, kept finding new regex readers.

```json
"hand-source-scanner": { "allow": { "tools/src/devkit/CmdTemplate.hx": "parses its own command-template mini-language, not a source text of a grammar" } }
```

## `helper-copy`

A function that repeats, up to the names of its parameters and locals, a function declared under a
configured home — the project's shared helpers. Its parameter list, return type and body are
compared; its own name, modifiers and doc are not, so a private copy under another name is found.
`Info`, DEFAULT OFF and report-only: whether a call can replace the copy is a design judgement.

A function whose comparison text holds fewer than 40 non-blank characters is not compared, and a
copy that spells a call differently (`s.fastCodeAt(i)` for `fastCodeAt(s, i)`) is a different
function — the rule never invents a match. A literal in a default value compares exactly. The
helpers are read from the project sources (`resolutionRoots` joined to the report), so a lint of one
file still finds the home it was not handed; a project that declares no roots answers from the
report scope alone. Its findings go through the usual lint gate, so a NEW copy in a touched file is
a movement against the base even when the home is untouched.

`homes` names the home as path fragments, each matched from a `/` boundary. Without it the rule does
nothing. Functions of a file under a home are the helpers and are never reported.

```json
"helper-copy": { "enabled": true, "homes": ["src/anyparse/util/"] }
```

## `listener-symmetry`

A listener method without its twin: a type declaring `add<Name>Listener` (or `…Listeners`) and no
`remove<Name>Listener`, or the reverse. Subscribing and unsubscribing belong together, and declared
side by side they keep each other in sync. `Info`, report-only. Three findings: the twin is missing;
the twin exists but only one of the pair is `static`; or the pair is valid but another member sits
between them.

The `<Name>` part is required — a bare `addListener` names no subscription — and interfaces are out
of scope, since they declare a contract rather than the helpers.

```haxe
class Button {
	public function addClickListener(f:Void->Void):Void { … }
	// reported: no removeClickListener
}
```

## `max-parameters`

A named function — a method, a constructor, a module-level or a local function — declaring more parameters than the
project allows. A long parameter list is a value nobody named: every caller repeats it in order, and two neighbours of
one type can be swapped unseen. A structure type carries the same values by name. `Info`, report-only, DEFAULT OFF.

```haxe
function draw(x:Int, y:Int, w:Int, h:Int, color:Int, alpha:Float, layer:Int, clip:Bool):Void { … }
// reported: 'draw' declares 8 parameters (max 7)
```

Every parameter counts, optional and rest ones too. Parameters under `#if` count as the widest single build takes them,
so `#else` never adds to `#if`. A lambda is not judged: the type it is assigned to fixes its arity.

A signature fixed elsewhere is not reported: an `override`, an `extern` function and every member of an extern type, and
a method an interface or an abstract class declares. The declaration that fixes it is reported itself. Supertypes are
read over the whole project; an interface outside it may declare any method, so in a type implementing one only the
constructor and the static functions are judged.

Types are asked by simple name: where two types share one, a method that a supertype of either declares is silent in
both. So are the instance methods of a type whose supertype is declared twice under one full path, as a module kept in
two source roots is: which copy is meant is not known. A local function inside an `extern inline` function is silent
with it. A method without `override` under a superclass outside the project is reported.

`"max-parameters": { "enabled": true, "max": 7 }` sets the most parameters a function may declare; 7 is the default, the
one of checkstyle's `ParameterNumber`.

## `node-kind-literal`

A node kind spelled as a string literal where code reads a node's `kind`. Four forms are flagged:

- an operand of `==` / `!=` whose other side reads a node's kind;
- a `case` pattern of a `switch` on a node's kind, and each alternative of an or-pattern;
- an array literal of kind names: two or more, or one when the array is the receiver of a call that
  passes a node's kind;
- each of these forms against the grammar's reflective constructor-name call (Haxe
  `Type.enumConstructor(v) == 'BlockStmt'`), whose result is a grammar constructor name.

A literal counts only when its text is a kind the linted file's grammar projects
(`GrammarPlugin.projectedKinds()`), so the vocabulary comes from the grammar, not from a list in the
rule. "Reads a node's kind" is typed, not guessed from the field name. It means `<expr>.kind` where
the typing service gives `<expr>` a type that resolves, from the linted file, to the very declaration
a `nodeTypes` entry (a qualified path) names: a same-named type of another package does not count.
Typing may hand back a type written in another file's scope, such as a method's return type, and
that spelling may be an alias import there (`import foreign.Record as N; function make():N`), so the
type counts only when the linted file wrote it as the receiver's own annotation, or when its head, as
written, resolves to the same declaration in every indexed file whose declarations write its simple
name (a field, return, parameter, alias or underlying type) as it does in the linted file. A writer
where it names another declaration, or none, declines the read: `N` returned by a factory that binds
it to a foreign record is no node where the caller binds `N` to the node type. It also means a local initialized from such a read (`final k = n.kind;`) and assigned nowhere. A
record of another type with a `kind` string, an untyped receiver, a `kind` parameter and a local
assigned after its initializer are not flagged. With no `nodeTypes`, only arrays of two or more kinds
and the constructor-name forms are reported. The constructor-name call must be the library's: at the
call, under every import that may be live there, the owner name binds the standard type alone (no
type of the caller's package, no alias import, guarded or not) and no value it may mean first.
`Warning`, off by default.

The vocabulary owners are scoped out by configuration, `excludeTypes` for an owner type and
`excludePaths` for a grammar package. The `owners` option names the owner types (qualified paths)
whose members the fix may use. A member is eligible only when every build reads it as declared:
static, of non-default visibility, and not inside a `#if` region. A value must also be a `final`
field, never a `var`, which also leaves out every property. The fix covers three shapes:

- An equality operand becomes the one eligible constant holding the same string. The constant must
  be written with no type or with a type that binds, where the constant is declared, the literal's
  standard type (`String`): an alias import of the name, guarded or not, or a type converting the
  literal (an abstract with `@:from`) is no candidate. Two constants holding it is a decline.
- A disjunction `x.kind == 'A' || x.kind == 'B'` on one operand that runs no code, holding exactly
  the strings of one eligible set, becomes the set's predicate: `Owner.isAB(x.kind)`. A set is a
  field written as the grammar's read-only array (Haxe `haxe.ds.ReadOnlyArray<String>`, on every
  build) of a type binding the literal's standard type where it is declared, whose initializer is an
  array literal of strings: no code can change what it holds, so a reference answers as the literal
  did. An `Array<String>` field is no set, since any code may push to it. The predicate must be a
  one-parameter function whose body only returns `SET.contains(param)`, as a block or an expression
  body, with no parameter named like the set. It must also convert nothing: its parameter written
  with no type or the set's standard element type, its return with none or the standard `Bool`, and
  no type parameter of its own. If the set has no such predicate, it becomes
  `Owner.SET.contains(x.kind)`. A chain is
  rewritten only when each of its literals is a finding of the run: an inline suppression or a
  `--range` that leaves one out keeps the whole chain.
- An array literal receiving a read-only array method becomes `Owner.SET`. The method's order must
  match, except for `contains`. For `contains` the predicate call is used when the set has one.

An array used as a value of its own (a declaration, an argument, a mutating method's receiver) is
declined, because a reference would share the owner's array. A `!=` / `&&` chain, a `case` pattern
and every constructor-name form are report-only. The cure for a constructor name is a typed `switch`
on the constructor.

```json
"node-kind-literal": {
	"enabled": true,
	"owners": ["anyparse.query.MemberKinds"],
	"nodeTypes": ["anyparse.query.QueryNode"],
	"excludeTypes": ["anyparse.query.MemberKinds"],
	"excludePaths": ["src/anyparse/grammar/**"]
}
```

## `oversized-type`

a type declaration grown past a member-count or line-extent threshold — the first TYPE-level metric (the per-function checks cannot see a god-file): either limit trips ONE `Warning` on the type header naming every exceeded threshold — a decomposition candidate (see `apq clusters`). Covers the grammar's class-like bodies (`RefShape.visibilityContainerKinds` — Haxe: class / abstract class / abstract; an interface / enum / enum abstract / typedef is deliberately out of scope — a grammar-sized enum is a definition table, not a decomposition candidate). Members are the type body's `RefShape.memberDeclKinds` children, `#if`-guarded members counted too (`RefShape.conditionalMemberKind` recursion, an `#if` and its `#else` branches all counting); modifier siblings are not counted. Both measurements count BEHAVIOUR: a CONSTANT is neither a member nor lines of its type, so a table of constants is not reported and a type mixing both is measured by its behaviour alone. A constant is a `static` final field with no accessor clause whose initializer is `inline` (the compiler refuses `inline` on anything it cannot fold) or a constant expression (a scalar or plain string literal, an operator or parentheses over constants, a name of another constant of the same type), or a value of an `@:enum abstract`; a `static var`, a property, an instance field, a function and a `static final` built at run time count as before. Every line of a type belongs to the member it ends (its doc, annotations and the blank lines above it), and a constant's lines are not counted except a line a behaviour member also starts on. Defaults 50 members / 2000 lines; an `apq.json` configures `maxMembers` / `maxLines` per rule. A type the project measured and keeps whole is GRANTED with a ceiling, `"grants": ["Renderer <= 71 members / 4150 lines: <reason>"]` (either ceiling alone is accepted, members first when both are given): the ceiling replaces the threshold for that type and dimension, so it is silent within it and reported again, naming the grant (`… (max 71) — beyond its grant 'Renderer <= 71 members / 4150 lines'`), once it grows past it. An entry with no reason, no ceiling (the earlier `Name: reason` shape, which silenced a type at any size), a ceiling not above the threshold, any other head, or a second grant for the same type is REFUSED: it grants nothing and is reported once per run as a file-less `Warning` saying how to write it. The reported span is the type's HEADER LINE only, so suppressing takes a deliberate `// noqa: oversized-type` on that line — an unrelated bare `// noqa` deep inside the body cannot silently swallow the type-level finding (with a whole-body span it would, and the god-files this check targets are exactly the ones that accumulate those). Report-only — splitting a type is a design decision (`apq move-member` / `clusters` territory), not a mechanical autofix

## `owned-types`

a mention of a TYPE, or a read or call of a MEMBER, that the project's `ownedTypes` declaration gives to another layer, outside that layer's `owners` — `<path> belongs to <owners> — <why>`; `Warning`, report-only (`NoAutofix`), INERT until `apq.json` declares `ownedTypes`. A type is mentioned by an import / `using` (alias, field import and field wildcard included), by every type position `uses` sees (annotations, type arguments, heritage, `new T`, `cast(x, T)`, `x is T`) and by every expression naming it (`T.x`, a class value, a qualified `p.T`); a static member through its own type, an instance member through a receiver the shared typer types, a constructor through `new T`. What a name means is asked of `TypeNameBinding` / `TypeRefIndex` only: asked at the use site (a `#if`-guarded import decides a use in its own branch); bound elsewhere or bound by no tier is skipped, UNKNOWN is reported unless every candidate it may be is read and none is the owned type. Owners are qualified-name globs; the declaring module always owns its types (`docs/cli-query-tool.md` § "`owned-types`")

## `prefer-api-idiom`

adjacent writes of EVERY field a project-declared idiom names, on one receiver of EXACTLY the declared type, replaceable with the declared method — `p.x = a; p.y = b;` -> `p.setTo(a, b);`, `p.x = q.x; p.y = q.y;` -> `p.copyFrom(q);`; `Info`, `--fix` rewrites the window. INERT until `apq.json` declares the idioms, because the equivalence is the FRAMEWORK's and the project names it: `"prefer-api-idiom": {"idioms": [{"type": "openfl.geom.Point", "fields": ["x", "y"], "method": "setTo"}, {"type": "openfl.geom.Point", "fields": ["x", "y"], "copy": "copyFrom"}]}` (`method`: one argument per field, in the declared order; `copy`: one value of the type whose same-named fields are copied; `"subtypes": true` also accepts a subclass receiver, which a subclass's override of the method could otherwise falsify). Each idiom is checked against the resolution index first and dropped with one stderr line when it cannot be true: a type naming no single declaration, a field that is not a plain instance field (a property with an accessor, a static, a method), a method that is not an instance method of exactly that arity, a copy method that does not take the type; an entry the reader cannot parse is dropped the same way. The fix is safe BY DECLARATION (no `RiskyFix`); what the rule proves itself is the rest — the receiver's static type is the declared one (a local's or parameter's written annotation, or a field walked through the index; an unannotated local is refused), every receiver hop is a plain read (a getter would run a different number of times), every right-hand side is pure and none mentions a field written ABOVE it on ANY receiver (an alias reads the new value today and the old one in the call), no comment sits in the deleted bytes (a trailing comment on the last write included), and the window is not inside the declared type or a subtype (the method's own body would become a self-call). A partial write, an interrupted run or a compound `+=` is no finding; a longer run is matched window by window.

## `prefer-existing-typedef`

An anonymous structure type that exactly one project typedef already spells, written as that typedef's name.
`Info` and DEFAULT OFF; the typedef is the decision, so nothing names it in `apq.json`. The one key is
`acrossModules` (below). `lint --fix` rewrites the structure to the typedef's name and adds the import the file needs;
the files that change are written together or not at all.

```haxe
// pkg/Pair.hx   typedef Pair = { a:Int, b:String };
function f():{ b:String, a:Int } …   // -> function f():Pair   (+ import pkg.Pair;)
```

A structure equals a typedef when both have the same fields (name, optionality, written type), in any order, and every
type name they spell binds to the same declaration from each file — `{ a:Foo }` over two different `Foo` types is not
the same type. A nested structure written with its fields in another order is not matched. The body of a `typedef` is
never an occurrence.

The rewrite is offered only for a typedef the file already sees: the typedef's own package, an import of its module or
of the type, or a typedef that a supertype of the file's types spells in its own source, at any depth of the chain (the
interface a superclass implements, an interface an interface extends). A typedef of an
unrelated module that agrees on shape by chance stays a finding without a fix, saying `matches <path> by shape; name it
if it means the same thing` — naming it couples the two types, a decision for the author. `"acrossModules": true` (per
file; default `false`) restores the rewrite to any typedef of the project.

Only a typedef the file may name is a candidate: one `private` to another module makes no public twin ambiguous, and
the file's own typedef of the structure is the name over any twin declared elsewhere. Reported but not rewritten, the
message naming why: two or more nameable typedefs have the structure (ambiguous), the typedef carries metadata
(`@:structInit` included), is declared under `#if`, has type parameters, or is `private` to another module — also when
every typedef of the structure is, which the message reports as `private`, not ambiguous. The typedefs come from the project — the run's files and the declared `resolutionRoots` — so one file linted alone gets the whole lint's answer; without roots the rule sees only the typedefs among the files of the run. `anon-type-dup` counts the repeats of a structure no typedef names yet.

## `prefer-final-typedef-fields`

A typedef of an anonymous structure whose fields nothing writes, rewritten to the class notation with `final` fields.
`Info`, DEFAULT OFF, a risky fix: with a `compilerOracle` the edit is applied, the project typechecked and a file the
compiler rejects reverted (the finding stays report-only there); with none the rule only reports. Writes are read over the
declared `resolutionRoots` as well as the linted files, so linting one file reports of it what linting the project does.
With no roots declared, run the rule over the whole project: a write in a file that is not linted then reads as absent,
and only the oracle can catch it. Key `mode`:
`"wholeType"` (default) flags a typedef only when ALL its non-final fields can become final; `"perField"` finalizes the
ones that can and leaves the others writable in the class notation.

```haxe
typedef Pt = { x:Int, ?y:Int }          // -> typedef Pt = { final x:Int; final ?y:Int; }
typedef Q = { var a:Int; var b:Int; }   // -> typedef Q = { final a:Int; final b:Int; }
```

The short form cannot carry `final` and cannot be mixed with the class notation, so a short body is rewritten whole:
`final ` before each field (`var ` before one `perField` keeps writable), `,` between fields becomes `;`. The body is one
edit, kept or reverted whole, so one typedef the compiler rejects does not cost its neighbours theirs. The search for the
rejected edits has a probe budget, though: when several scattered typedefs of a file are rejected it can run out, and the
whole file then stays as written. A long-form field only swaps its `var` keyword. `anon-short-fields` keeps any body holding
a `final` field as written, so the two rules never undo each other. A final field does not unify with a writable one in
either direction, so a typedef compared with another structure of the same shape stays a `var` through the oracle's
rejection.

A field is not a candidate when any file of the run writes a field of its NAME: an assignment, a compound assignment, `++` /
`--`, `??=`, an index write with that string literal (`o["x"] = …`), or `Reflect.setField` / `setProperty` / `deleteField`
with that literal key. The name is the whole test: a same-named field of an unrelated class keeps the typedef as written,
except `this.<name> = …` inside a class, which writes the class's own field. Every branch of an `#if` is read, so a write in
a branch no oracle configuration compiles keeps the field a `var`. A typedef whose name or any field name occurs in such a
branch is refused whole, since a unification there (a value passed to a writable inline structure) is a build the oracle
never types; when the project declared no complete list of builds, every `#if` region counts as such a branch, and only
with `reachConfigurationsComplete` do the declared builds' defines decide which branches are taken. A use under a name that
spells neither the typedef nor a field (a value of the type handed on through a differently named variable) is not seen.
What no scan sees: a write with a computed key, a write in a file outside the run, and a macro-generated one. A
reflective write never breaks the rewrite: `final` on a structure field is compile-time only, so `Reflect.setField` still
writes at runtime and the compiler never rejects it; only typed writes and unifications matter, and the oracle sees those.

Never rewritten: a typedef carrying metadata (`@:structInit`, a schema or build annotation), declared under `#if`, extending a
structure (`> Base`), holding anything but fields, or mixing short and long fields; a long-form field with an accessor clause
or a comment between `var` and its name. Inline structure types in signatures are out of scope.

## `prefer-helper`

A run of statements — or, for a helper returning one value, an expression — that repeats the body of a helper the
project marks as a TEMPLATE, replaceable with a call of that helper — `final ys = m[k] ?? []; ys.push(v); m[k] = ys;`
-> `Groups.push(m, k, v);`. `Info`, `--fix` under a
compiler oracle only. One rule serves every helper: a new helper is found everywhere it applies once it carries the
marker, with no new rule.

```json
"prefer-helper": { "marker": "@:preferHelper" }
```

Without `marker` the rule does nothing. Every static function of the project sources (`resolutionRoots` joined to the
report) carrying that annotation is a template: its block body is a structural pattern (the `apq search` engine) whose
parameters are holes, and so are the locals it declares — a site may name them anything, and the local's written type
is not part of the pattern. A local below the top level and a loop binder are scoped to the copy. A marked function is
no template, and is named once on stderr, when its body breaks, continues or returns early (a site would leave its own
function), reads a name that is neither a parameter nor such a local (a site may bind it to something else), declares a
local over a hole, or never reads a parameter.

A body ENDING in a value return keeps its other value returns: the copy ends the site's function at each of them, so
the site runs through its closing return and the fix is that return around the call. A FUNCTION parameter is one the
body only calls, once, with locals of its own as the arguments; the call is the hole, and the site's expression in its
place becomes a lambda of the names the site binds those locals to:

```haxe
@:preferHelper
public static function findMap<T, R>(xs: Iterable<T>, f: T -> Null<R>): Null<R> {
	for (x in xs) {
		final y: Null<R> = f(x);
		if (y != null) return y;
	}
	return null;
}

for (c in node.children) {             // ->  return Arrays.findMap(node.children, c -> resolve(c.name));
	final found = resolve(c.name);
	if (found != null) return found;
}
return null;
```

A body that also reads its function parameter as a value, or holds a function of its own while it returns, is no
template.

A body that is ONE value return — an expression body `return <expr>;` or a block `{ return <expr>; }` — is an
EXPRESSION template: its value is the pattern, matched at any expression position, and the fix is the bare call:

```haxe
@:preferHelper
public static function isUpper(c: Int): Bool
	return c >= 'A'.code && c <= 'Z'.code;

if (c >= 'A'.code && c <= 'Z'.code && o) …     // ->  if (Chars.isUpper(c) && o) …
final k = c >= 'A'.code && c <= 'Z'.code ? 1 : 0;  // ->  final k = Chars.isUpper(c) ? 1 : 0;
```

The holes bind as in a statement template (a parameter read twice binds one expression, each must be pure). The match
is structural and nothing is normalised: commuted `&&` operands, a flipped comparison (`'Z'.code >= c`) and a copy that
TRAILS another `&&` operand (`o && c >= … && c <= …` nests as `(o && c >= …) && c <= …`) are other shapes, not sites. A
value that is one leaf or one parameter alone (`return c;`, `return 8080;`) would match every such expression of the
project, so such a helper is no template. An expression site is declined where no call can stand in for it: the target
of an assignment, a compound assignment or an increment (`xs[j + 1] = 5;` is no site of `at(a, i) return a[i + 1];`),
and inside a `case` pattern, where a call is an extractor, not the value the copy matched.

A site is the body's statements, adjacent and in order — a statement between them is no match. It is declined when the
code after it still reads one of its locals (the call no longer declares it) or an argument does, when a value hole binds
an impure value (the call evaluates each argument once and before the body: the copy at each read, after the body's own
effects), when a hole the body reads after an effect, or inside a loop repeating one, binds anything but a plain value
(`xs.push(a); xs.push(b)` with `b` = `xs.length`: the copy reads the length after the first push), when a hole the body
reads only where it may go unevaluated (a branch, the right of `&&` / `||` / `??`, a ternary arm, a lambda) binds
anything but a plain value (`nonEmpty(s, len) return s != null && len > 0;` at `name != null && name.length > 0`: the
call reads `name.length` even when `name` is null), when a comment sits in the replaced bytes or trails its last line (an
expression site: in its own bytes only), and inside the body of any template, its own or another's (a template's
body is its pattern: a call of another helper there would unmake it, `isLetter` spelling the ranges `isLower` and
`isUpper` match). A lambda's body runs where the copy's
expression ran, so it need not be pure; it may read no local of the copy but its own parameters. That covers effects,
not jumps: a site whose lambda body holds a `return` (the copy's leaves the site's function, the lambda's only the
lambda), or a `break` / `continue` whose loop is outside it, is declined — `return` compiles inside a lambda, so the
oracle would keep the changed behaviour.

The fix is `RiskyFix`: nothing proves the site's values have the helper's parameter types, a method the pattern matches
by name may belong to another type, and a lambda loses the null narrowing a guard gave its body in the copy, so `--fix`
applies it only under `compilerOracle` and reverts an edit whose build breaks; without an oracle the finding is
report-only. The helper's type is spelled as the file can see it, and the import it needs rides on the call; a site
inside the helper's own type calls it bare (`isLetter(c)`), with no import and no `using` of the type itself. An
expression site that is all a pair of parentheses holds replaces them too: `o || (c >= 'A'.code && c <= 'Z'.code)` ->
`o || c.isUpper()`, as a call needs no grouping. It does NOT drop a group that a token of the construct owning it
abuts, such as a keyword: `cast(c >= '0'.code && c <= '9'.code)` -> `cast(c.isDigit())`, since without the group the call
would weld onto the keyword.

A helper whose module `prefer-static-extension` lists in `types` is written as an extension call instead,
`Groups.pushUnique(configs, config)` -> `configs.pushUnique(config)`, and the `using` it needs rides on the call in place of an
import, so the two rules never ask for opposite spellings. The call stays qualified, and the finding says why, when the
receiver's own type declares a member of the name (an instance member wins over a static extension), the receiver's type is
unresolved or `Dynamic`, the helper cannot be called on its first argument (`@:noUsing`, or a first parameter that is a function),
another `using` of the file could supply the name, the file's only `using` of the module sits in a
`#if` region that leaves the call out, or `addUsing` is `false` and the file has none.

## `prefer-private-secondary-type`

A secondary type that nothing outside its module refers to, marked `private`. `Info` and DEFAULT OFF; one key, `closedWorld` (a published library, [configuration](../lint-config.md)). Run it
over the whole project: a reference in a file that is not linted reads as absent. `lint --fix` inserts `private` before
the declaration.

```haxe
// pkg/Panel.hx
typedef PanelOptions = { width:Int, ?title:String }   // -> private typedef PanelOptions
enum Mode { A; B; }                                    // -> private enum Mode
class Panel { public function new(o:PanelOptions, m:Mode) {} }   // main type: untouched
```

A type is reported when it is not the module's main type, is not private, is not declared under `#if`, and its name
occurs nowhere in the report and resolution scope outside its own file: no import, no qualified path, no `#if` branch, no
string or class value that may name it at run time, no enum constructor spelled bare, no `using` of its module, no
same-named type elsewhere. A private type in a public signature of the main type is accepted by Haxe, so a signature is
no reason to keep a type public.

Never reported: a type with `@:keep`, `@:rtti`, `@:build`, `@:expose`, `@:native` or any other metadata the grammar does not
list as name-inert, an `extern` type, a type whose hierarchy carries RTTI or an `@:autoBuild` ancestor, a type the build
names (`-main`, `--macro`, `include`).

A typedef, an abstract and an enum abstract have no run-time name: the fix inserts `private`. An enum, a class and an
interface take the run-time path `pkg._Module.Name` once private, which `Type.resolveEnum` / `resolveClass`,
`getEnumName` / `getClassName` and data saved by `haxe.Serializer` see. An enum is rewritten only while no identifier of
`resolveEnum`, `getEnumName`, `getEnum`, `Serializer` or `Unserializer` occurs in scope; otherwise it is reported with
that reason. A class or an interface is always reported and never rewritten.

## `prefer-read-only-array`

A declaration of type `Array<T>` that nothing mutates through, retyped `haxe.ds.ReadOnlyArray<T>`: a class field (instance or
static), a typedef field, a function parameter, a return type (of a function handing out storage something keeps, below) or an annotated local. `Info`, DEFAULT OFF, a risky fix: with
a `compilerOracle` each edit is typechecked and one the compiler rejects (a mutation the scan missed, a pass into an
`Array<T>` parameter, a unification with an `Array<T>` declaration) is reverted while the file's others stay; with none the
rule only reports. `ReadOnlyArray` is a VIEW, not a copy: whoever holds the array as `Array<T>` may still change it, it is no
snapshot between threads, and its elements stay mutable. `final` stops a reassignment (`prefer-final-field`,
`prefer-final-typedef-fields`); this rule stops an in-place change.

```haxe
final class Panel {
	final items:Array<Item> = [];                     // -> final items:haxe.ds.ReadOnlyArray<Item> = [];
	function draw(list:Array<Item>):Void {            // -> list:haxe.ds.ReadOnlyArray<Item>
		for (i in list) paint(i);
	}
	public function all():Array<Item> return items;   // -> all():haxe.ds.ReadOnlyArray<Item> (with closedWorld)
}
```

The fix writes the short name `ReadOnlyArray<T>` and adds `import haxe.ds.ReadOnlyArray;` in import-order position (a file
that already imports it adds nothing); only a module whose short name is already bound to something else keeps the full path
`haxe.ds.ReadOnlyArray<T>`. The import and the edits that need it are one atomic group for the oracle's bisect: a rejected edit reverts the whole group, so a file never keeps an unused import (the price: one rejected edit takes the file's other new-import edits with it, as for every fix that adds an import). A file where no edit applies gets none.

Not a candidate (the syntactic pre-filter): a declaration whose name has a mutating array method read off it (`push`, `pop`,
`shift`, `unshift`, `splice`, `insert`, `remove`, `sort`, `reverse`, `resize`), is the target of an index or field write
(`xs[i] = v`, `xs[i]++`, `xs.length = 0`), is cast (`cast xs`, `cast(xs, T)`), or is named by a literal key of a reflective
call (`Reflect.setField(o, "xs", v)`); a return type when the same is done to a call of its function (`all().push(x)`).
Fields and return types are judged against every file of the project (the run's and the declared `resolutionRoots`), by name; a declaration whose array goes on into one in a file the run does not cover is reported and not fixed; parameters and locals against the member function
holding them.

A RETURN type follows ownership, not only its callers. `ReadOnlyArray` there means "this storage is somebody else's", so a
function whose EVERY `return` hands over an array nothing else holds keeps `Array<T>`, and one already typed `ReadOnlyArray<T>`
is a finding whose fix goes back to `Array<T>`, together with a returned local typed as the view (one atomic group; the
`ReadOnlyArray` import, when nothing uses it any more, is `unused-import`'s). No option turns this off. Fresh: an array literal
or comprehension, `new Array()`, `copy` / `concat` / `map` / `filter` / `slice` of an array or of a `ReadOnlyArray`,
`String.split`, `haxe.Json.parse`, and a local initialised with one of those that is not stored, passed on or captured by a
closure before it is returned; either operand of `??` and either branch of a ternary must be fresh. Everything else is storage
something may keep and is judged by its callers as before: a field, a parameter, an element (`byId[id] ?? []`), a `switch` or
`if` expression, a `cast`. A call of a project function is followed only when `resolutionRoots` cover the project and the
configured builds are declared complete (`reachConfigurationsComplete`); a function returning such a call goes back to `Array<T>`
in the run after the one that took the called function back.

```haxe
public function pair(a:String, b:String):ReadOnlyArray<String> return [a, b];   // -> Array<String>: the caller owns it
public function itemsOf(id:Int):ReadOnlyArray<String> return byId[id] ?? [];    // stays: the map keeps the array
```

Refused: an `extern` type or member; one carrying `@:keep` or `@:rtti`; a declaration under `#if`, and a name occurring in
conditional code no declared build compiles (as for `prefer-final-typedef-fields`); every member of an interface, and the
signature of a method that overrides, is overridden or shares its name with an interface member of the run (its siblings would
have to change with it; the locals of such a method are still judged). A PUBLIC position — a public member of a type that is
not `private`, ANY member of a class that is neither `private` nor `final` (Haxe `private` is visible to subclasses, and a
subclass outside the run may push onto the inherited field or override the method with an `Array<T>` parameter), a field of
a typedef that is not `private` — has users the oracle sees only when a configured build compiles them all, so it is refused unless the rule's own key `closedWorld` is `true` (`"prefer-read-only-array": {"closedWorld":
true}`: every caller of a public member is compiled by a `compilerOracle` build; it is not the `thread-safety` key of the same
name).

A value that flows into a declared `Array<T>` slot the rule does not also retype is not flagged, since the edit would hand
a view to an `Array<T>`: a local, parameter or field passed as an argument (`Holder.fill(a)`, `new Box(b)`) or assigned to a
field (`h.items = c`) is kept when the callee's parameter of that position, or a field of that name, is declared `Array<T>`
somewhere in the run and stays so (it is mutated, kept, extern, an interface member, ...). A slot that is itself flagged
converts in the same edit set, so `size(b)` with a read-only `size(a)` flags both; the check repeats until no finding loses
its slot. Slots are matched by callee name and argument position, the run's own declarations only: a library's `Array<T>`
parameter is left to the oracle, and so is a value returned or stored in a local. Under `closedWorld` the return type of a
function no call of the run names is not flagged either: nothing proves the unseen consumer (a reflective or macro-built
runner) accepts a view.

A field handed to a parameter compiles read-only only once the parameter is, and the oracle judges a file's edits in one round,
bisecting the rejected ones: the parameters and return types are listed first, and a declaration the round leaves as written
is taken by the next `lint --fix`, once what receives it is read-only (the run's `oracle round(s)` count is on its summary
line). Out of scope: `Null<Array<T>>`, a short typedef field whose element type is itself generic or a function type, `Map`, and the
encapsulating shape of a public field mutated only inside its class (`private final _items:Array<T>` behind
`public var items(get, never):ReadOnlyArray<T>`).

## `refusal-assert-ignores-message`

A `case` arm over a refusal constructor that passes without reading what the refusal carries — an assertion any
refusal satisfies, so a call refused for ANOTHER reason stays green. `Info`, DEFAULT OFF and report-only: inert until
the config names `refusalConstructors` (matched on the constructor's last segment) and `passCalls` (dotted callee
spellings). An arm is reported when every pattern of its run is such a constructor, it has no guard, none of its
binders is read again inside it, and its body calls a pass call.

```haxe
switch result {
    case Ok(_): Assert.fail('expected a refusal');
    case Err(_): Assert.pass();   // reported: name the reason, e.g. check the message contains it
}
```

## `repeated-cast`

One value cast to the same type two or more times in one function body — `cast(o, Bubble)` written for
each use. `Info`, with a fix: one typed `final` local takes the cast and the repeats read it. Checked casts
(`cast(x, T)`, each a runtime check) report from 2 repeats (`minChecked`); unchecked ones (`(cast x : T)`,
`(x : T)`) from 3 (`minUnchecked`), and the two families are never merged. A repeat counts when one run of
the function evaluates it: of the branches of one `if`, `switch` or ternary only the one holding the most
casts counts, so `if (k) cast(o, B).a(); else cast(o, B).b();` is one evaluation and no finding.

The operand is a local or parameter no function literal writes, or a `final` field with no getter
(`item`, `this.item`), followed by `final` fields only (`model.view`, `p.view`), resolved across files. A
`var` field, a property with a getter, or a `final` field of an interface or a structure (a property may
implement it) is no operand. It must read the same storage in every cast with no write to it between the
first and the last; writing a member of it (`o.color = c`) is no write of the operand. A write takes effect
where it ends, so `o = cast(o, B).next; cast(o, B).a();` is two values, and a write a loop carries round to
an earlier cast drops the run unless the local would go inside that loop. A cast in a function literal
joins the run of the function holding it, after a cast of that function's own, when nothing in the
function writes the operand: the literal then captures the local.

The local goes before the statement holding the first cast, in the innermost block or case arm holding
them all, and only when that cast runs first and always in the statement: through an expression, a
declaration, a `return`, an operator that evaluates every operand, the left side of `&&`, `||` or `??`, or
the condition of an `if`, `switch` or ternary, with only pure code ahead of it. It is never lifted above a
guard (`if (o is Bubble) …`, braced or not, or a case guard), out of an `else`, a loop or a `try`, past a
short-circuit, into a function literal, or across a call or write ahead of it; such a finding stays
report-only, as does one whose type suggests no
value name (`Void -> Void`, `Null<T>`, `Array<T>`, `Int`). The name is the lower-camel type name
(`XMLNode` gives `xmlNode`), suffixed when the file already uses it.

```haxe
if (o is Bubble) {
	final bubble: Bubble = cast(o, Bubble);
	bubble.color = c;   // was cast(o, Bubble).color = c
	bubble.redraw();    // was cast(o, Bubble).redraw()
}
```

## `thread-safety`

config-driven thread-context analysis over the `CallGraph` — the two classic main-thread stall shapes: **(a)** a MAIN-context function directly calling a blocking `sink` — or handing one as a value to a call that runs it (`Lambda.iter(paths, File.getContent)`) — (chain evidence in the message), **(b)** a lock held across a call that transitively reaches a sink (`lockPairs: ["Type.lock/unlock"]`) — a function value handed on under the hold, there or deeper down, counts as run there when the call it is handed to runs it (`Lambda.iter(paths, load)`, a lambda, an unresolved call; not one a `spawns` / `marshals` call runs on another thread or a `registers` call keeps, nor one a project constructor only stores into a private `final` field — that value runs where the field is called; a public field, which std code may read as a structure's, or one the language calls by name — `iterator`, `keyValueIterator`, `toString`, `hxSerialize`… — keeps the value running where it is handed), as often as that call repeats it, reported when the main thread takes that lock somewhere and something can be waiting for the hold: a hold of a named lock that only the main thread runs (no background context, and a holder the walk reached rather than assumed) is no wait of the main thread's — it stays only when the main thread itself works long under the lock (a long sink or a repeating short call; a take of another lock is a wait, never own work), with that said in the message. **Outer-lock dominance**: lock M is dominated by lock L when every long hold of M holds L on the same object at each call that makes it long (a must-held lockset: own takes on every path to the call — through statement sequences and `if`s a parameter valuation decides — and the locks every caller holds on the way in, carried onto the callee's `this` only through `this`, a bare `final` field or `this.f`; killed by a give on the way that does not return first, a call into a function giving L back without taking it, or an unresolved call when code one may run can); a take of M while L is must-held on M's object, or inside a hold of L itself, is then brief. A hold that may outlive its function, cannot be traced, releases a hold begun elsewhere or works an object no `final` member names breaks it; an unresolved call is a long point unless a bare `shortSinks` name (`"trace"`) names it and no loop under the hold repeats it. `--explain-long` lists each dominated lock (`dominated`). A hold is judged ACROSS its callees: its lock, on the object it is held on, is carried into every call made on that object — a stable field of the running object or a stable field of one (`fileSystem.remoteDb`; stable = `final`, or an instance `var` read with no getter whose every write sits in its type's constructor body itself on the running object — a write in a lambda or a local function the constructor makes, another object's write, or any write of a `static var` makes it unstable — judged only when the run sees every write of the project, `closedWorld` covering it (below); a REFLECTIVE write (`Reflect.setField` / `setProperty` / `deleteField` off `Reflect`, as a `using` extension or handed on as a function value — `final set = Reflect.setField`; `DynamicAccess.set` / `remove`; `o[key] = v` into any value not declared an array, a map, a vector or a buffer — `untyped`, a cast to `Dynamic`, an unknown container) unsettles a `final` too — a literal name the field so named, a computed name every field — of every class of its target's class family (the class, its subclasses, the types on their chains), or of every class when the target's type places it on none (`Dynamic`, `Any`, a type parameter, a structure, an abstract, a library or unknown type); one index of the run's writes answers it, `FieldWrites`) — so a take there of a lock it dominates, or a re-take of a `reentrantLocks` lock, waits for no long hold; a callee that may give the lock back (or run unknown code that can) carries nothing. **Repetition has an owner**: a main-thread call of a short sink that is long only because a caller up the main thread's way repeats it is reported at `info` ("long only as repeated by X"), and the warning goes to EACH nearest repeating call — the ones at the least distance up its ways, a farther one counted in the note — its loop, recursion or a call handed a value it may repeat, keyed by that call's member and a NAME (one warning per call site, never one per loop above it); a call its own member repeats keeps its warning. Owners of one distance are ordered a way through calls alone first (one through a value handed on after), then by file, offset as a NUMBER, and target. Holds (b) are not moved: a hold spanning a repeated call is long whoever owns the loop. Repetition up the main thread's way is read over its STATES (a function under the values its callers hand its tracked parameters): a call a condition rules out under a caller's constant carries no repetition from that caller, and the owner is found only on ways that run the call. A hold only the main thread runs whose every long call finding (a) already warns of (the sink's own call, or the repeating call owning it — the holder's own included, such as a loop moving items one call at a time) is `info` — the main thread's own work is (a)'s. A hold taken inside a hold of the same lock every caller keeps (must-held at its take, over every state of its function) is `info` too: the enclosing hold's window spans the call into it. **Folding** (one warning per root cause, the rest kept at `info` naming it): a call a sink's own body makes — or a function only sink bodies call — is that sink's machinery (`GateLock.lock`'s `Lock.wait`); every main-thread take of one named lock waits for the same holders, so one warns — the take inside a lock wrapper of it when there is one, else the first by member, file and offset — carrying what repeats each of the others; a hold taken inside another warned hold of the same function whose long calls that window spans too is the outer hold's finding — and so is the later of two holds one call of a multi-lock helper opens (a helper that takes a batch lock and then a mutation lock: the mutation lock after the batch lock), when its long calls are the window's too: the lock the helper takes first keeps the warning. A sink reached through a shared callee is already one finding, at its call inside that callee. **Locks long on their own**, judged by cost: an unresolved call under a hold makes its lock long only when no bare `shortSinks` name makes it brief once under the hold (`trace`) and, over the normal paths, a `catch` does not run it; a hold its function never gives back — no give of the lock there, no call of a function releasing it without taking it, and a window spanning some call (a function that only takes the lock hands it to its caller) — hands the lock off past the function's end and warns whatever its window spans. **Compiler facts** (opt-in, `"compilerFacts": true`; one graph serves the whole run, so one chain asking builds it with the facts for every file, and chains of one run that disagree are said): the graph is read through the run's oracle facts when it has them, a value the facts record as made where the syntax hands it to a call taking no thread of its own from the maker; off by default because a call the facts describe carries no receiver field, so the locks its takes work go unnamed (always long). **Receiver flow from `new`**: on a hold's walk, a dispatched call runs only the overrides the classes of its receiver resolve to, where the code says them — the class a `new` names, the running object's handed down a call on it, or a field every value of which is a `new` the project writes (declared value included; through `?:` and conditional compilation); a library class never runs a project override — a class the run declares nowhere counts as one only when the run covers a closed project and the file names it by a path or a plain import (an import alias, a type parameter: unknown); a field's set is sealed only when the run sees every write of the project. Any other receiver is unknown and runs every override. The main thread's witness chains (finding (a)) are not path-filtered. **Rethrow**: a `catch` that throws its own variable again (`catch (e) { m.release(); throw e; }`) lets what its `try` raised go on, so the function raises for its callers (finding (c)); any other `catch` keeps the exception, and a project function whose throw is data-dependent can be named in `throwers` like a primitive. **Multi-lock helpers** (a function taking two or more locks for its caller, such as `lockBoth`): each call of one opens a hold of every lock it takes, judged in the caller exactly as a single-lock wrapper's take is — its own takes, and the gives of its releasing twin, are its callers' (no B at the helper, no crossing release by the twin), and the hold carries every lock that call took. A lock no sealed member names is told apart by its pair's take member: a hold of one is reported only when the main thread takes that pair somewhere. **Takes that never wait**: a lock only ever taken through a `sharedLocks` member (`"sharedLocks": ["utils.RwLockSync.lockShared"]`) — every take of it, wrappers and helpers included — waits for no one and stalls no one (no finding at its takes, no hold of it reported); a take of an instance's own lock in its constructor before the object escapes (`uncontended`) never waits either. **One warning per repeating site**: the loop, recursion or `iterates` call that repeats short sinks owns ONE finding (a), keyed by a name, never a position: the header of the loop that repeats it (`for (s in sessions)`, whitespace collapsed, `#2` for a second loop of one header in one function), else the call a value is handed to (`Node.forEachChild`), else the target of the recursion — never a lambda's `#n` its file numbers; its message names every short sink below it, and the calls ONE loop repeats share one. The sink calls one main-thread way into one function runs (same function, same main path; lock takes aside) make one warning too, at the first by offset of the calls the function makes itself — a sink it only hands on as a value, which may be stored rather than run, comes after them — the others `info` naming it. **One warning per root cause across holds**: a hold warning whose every long call over the normal paths (a call only a `catch` runs is no reason it warns) is long only through what another warned hold reports is `info`, naming them — a wait for a lock every hold making that lock long (over the normal paths) has its long work reported (its own warning, kept or folded, or the warning its `info` names), or a sink call another warned hold is long by too and NAMES (the first way of each of its calls: its warning shows no other) and makes its own work — a hold around it in its function, or one on its way to the call; a hold of the same lock in another function across its own call to that sink is a stall of its own — a call counts as covered only when EVERY blocking call it reaches on any way does, and a hold on the way covers it only when every way passes that hold's function — the ways of all the hold's calls together, so one call through that hold covers no other call reaching the same sink outside it; a lock long by a hand-off, an unresolved call, a release in another function (a multi-lock helper twin's give excepted: it is its caller's release, as for the long-lock solve), a hold with no finding or a re-take of the holder's own lock is not covered. A hold waiting for a lock some hold makes long with no finding reporting its work can never fold, and stays from the start, so the holds waiting for its own lock fold onto it rather than a cycle keeping one of them (a multi-lock helper waiting for its second lock, whose holders wait for a lock a directory listing holds). Holds covering each other round a cycle keep the one nearest its work (fewest calls), then the first by member, file and offset. A finding an inline directive silences (`noqa`, `CHECKSTYLE:OFF`) reports nothing: no finding folds onto it — a hold, a hold inside or enclosed by it, a way's or a lock's main-thread calls — and the work a main-only hold spans stays the hold's. A hold turned `info` onto a finding that ended `info` itself says so. **Bounded repetition** (`"repeatBudgetMs": 50, "boundedRepeats": [{"site": "store.Catalog.listChildren", "loop": "for (child in children)", "max": 500, "costMs": 0.1, "evidence": "…"}]`, positive): an entry names ONE member (`site`, no pattern) and binds ONE repetition of its code — the member's and the functions it defines: the only one there, the loop whose header `"loop"` spells, or the one around the call `"call"` names (the call handed a value it may repeat, else the innermost loop around it) — which runs as ONCE when `max × costMs` stays under `repeatBudgetMs`; a call several bound repetitions enclose in one function runs the PRODUCT of their bounds against the budget once, while repetitions in different functions on one way are judged apart. A nested, sibling or lambda loop the entry does not bind keeps repeating; an entry binding none or several, or malformed (a field of the wrong type, `max` or `costMs` not positive, a `site` naming no member or several, a `call` naming nothing, an unknown key), is dropped whole, never widened, with a config-level `info` naming why (the file-less channel a malformed `lockPairs` entry uses); an unlisted repetition or a rule with no budget keeps repeating (the evidence belongs beside each entry, as `evidence`, never in code). **Fixed flags**: a parameter that decides two or more `if`s and that nothing in the function writes is fixed for the run, so a hold's window is traced once per value of each (at most three): `if (flush) lock(); … if (flush) unlock();` no longer leaves a path that takes without giving back. A `throw` inside the body of a `try` with a `catch` goes to that catch, not out of the function. **Windows walk in place**: a local declaration's initializer and an array literal's elements are walked as the code runs them, and a `break` / `continue` is a jump inside its loop, never a path out of the function (a `final x = try … catch` that releases before it rethrows, a comprehension with a `continue`, no longer leave the lock held). **Exhaustive switches**: the catch-all (`case _`, `default`) of a `switch` over a CLOSED `enum abstract` whose every value an earlier case names is no path — the subject a member read bare or off `this`, declared as the abstract itself (not `Null<…>`); closed = no `from` clause, and every function of it that hands back the abstract (`@:from` ones included) hands back only its values. A `cast` into the abstract elsewhere is the one hole, taken as absent. **Catches no exception reaches**: a `catch` whose `try` runs only calls a `nonThrowing` entry names (plus literals, comparisons, reads of a name and a field read off such a call's value) is no path — its calls run nowhere (`"nonThrowing": ["FileSystem.stat"]`: hxcpp builds a zeroed record for a missing path). **Error paths**: a finding long only through a call inside a `catch` body — the hold's long calls, a main-thread take's lock, or the main-thread sink call itself — is `info`, naming the catch (`only on an error path (catch at file:line)`): the same costs solved over the normal paths, where a call a `catch` runs leads nowhere, find nothing long; a long reason outside every catch keeps the warning, and `--explain-long` marks such a reason with `errorPath`. Locks are told apart by OBJECT — the sealed member holding one (every value from a `new`, every read a method-call receiver, and no reflective write that may store a value in it: one naming it by a literal, or a computed name on a value of a class whose chain declares it); anything else is an unknown lock. A computed reflective write on a value the run places on no class (`Dynamic`, `Any`, an unbounded type parameter, a value the declarations do not type — a library container's element, an un-annotated local of a library call) may store any lock in any lock member, so it unseals every one — the sound default, said in one `info` naming the functions making them. What keeps such a value placed is a POSITIVE exclusion, named with its reason in a second `info`: a `final` local bound to a structure literal (no class's) or to `new C(…)` (`C`'s chain); a `case` capture, typed by the parameter of its enum constructor only when the switch subject is declared of that enum (read through the file's imports and typedef aliases, one type on every build) and the pattern is a top-level one of its arm — a constructor matched by name alone may be another enum's (a library `Option`'s `Some` beside a project `Some`), and a parameter of the enum's own type parameter types nothing (a `Map` capture's index write is then an element write, no reflective one); a type parameter bounded by its constraint, or — a class's own, under `closedWorld` — by every instantiation of the class: each subtype's binding through its `extends` chain (a written type, `Void` for none, a parameter of its own by its constraint; a class extending a typedef alias counts), and the class itself or a subtype leaving the parameter free only when never made: no `new` of it and its name read as no value under any name a file means it by (an import alias, a typedef alias, a guarded import, a wildcard), no literal naming it handed to `Type.resolveClass`, no `new` of a name that resolves to no type (a type parameter, a typedef of a name declared nowhere — it may be an alias of any), and the top-level `reflectiveClasses` declared alike by every file of the run without naming it. An unplaced write still costs only the lock members what it STORES may be a lock of: nothing for a delete or `null`, a literal's type, an enum (asked of its declaration's kind: a typedef of a structure holds any object with its fields, an abstract what it wraps), or a class or interface sharing no subtype with the member's declared type (a library one such as `Mutex` only through a project subtype, unless the value's own chain leaves the run; a declared type only under a covered `closedWorld`, never one whose outer name is a type parameter in scope at the value, and never that of a local, a parameter or a field — by name — some initializer or write hands an unchecked `cast`, an `untyped` or a `Dynamic`/`Any` value: such a type is a claim the compiler never checked); a parameter, `Dynamic` or `Any` included, by what every call of its function hands it, the argument at its index (any up to it after an optional parameter, a skipped one moving the rest along) and by what its function itself writes to it, closures included (an `=` or `??=` its right side, a compound assignment or an increment a value of its own type — a number for a `Dynamic` one; a write of any other shape makes it any lock), when every invocation is a call the graph holds — closed from outside, no value of it handed on, the top-level `reflectiveMethodHolders` declared alike by every file without naming its class or a subtype, and no string literal of the run spelling its name. Anything else (`Dynamic`, `Any`, a type parameter, a structure, an abstract, a cast, a reflective read) may be any lock. An `info` names the writes so kept off every lock member with what they store, another those storing a lock of some member's type. Each finding of a hold or take whose lock lost its member name to a reflective write says so after its message, naming the member and the writers; an `info` counts those holds and, beside an unplaced write, names the precondition of the instantiation bound the run fails (`no closedWorld over the whole project`, `no reflectiveClasses`). A sink that takes a `lockPairs` lock is a stall only when the lock is LONG: held, on some path of one body, across a blocking call (path-aware: a release on an early-return path closes the window on that path only), left held on a path out of the function, or released by a function that never took it; an unknown lock is always long, and a hold in the owner's own constructor on an instance lock blocks no one. Context propagation: graph roots start MAIN; a callback passed to a `spawns` target goes BG, to a `marshals` target comes back MAIN, any other callback inherits the registrar's context; a `spawns` item may be an object naming the argument positions (from 0, a receiver not counted) whose value the call runs on the main thread later instead — `{"call": "pkg.FileIO.readAndProcess", "main": [2], "evidence": "…"}` (`process` on the worker, `onDone` back on main) — such a value runs as a `marshals` call's does (MAIN, once per post), but only where the call is proven to bind that parameter: its declarations in the run read their parameters alike (no `@:overload`), no optional parameter the language may skip shifts the argument, and the position is before any rest parameter; any other argument of the call, and a value whose position the graph did not record (an edge the compiler facts add, a stored value's derived call), runs BG as a plain entry says, and an object the read cannot keep whole is said and kept as a plain entry when it names its `call`; a node with no resolved callers is ASSUMED main (finder-grade over-approximation); a `macro` function is compile-time code and stays out of the graph; a ternary callback argument (`spawn(cond ? f : g)`) refs BOTH branches; sinks inside a `marshals` function's own body are not reported (the marshal IS the thread boundary). **(c)** a lock left held by an exception: on some path of one body, with the lock possibly held and no `catch` of the body around it, a `throw`, or a call reaching a `throwers` entry (`"throwers": ["FileSystem.createDirectory", …]`: a primitive that raises on a real runtime condition; a `throw` inside a callee is not followed, since most are invariant guards) — one finding per hold, at its first escape. **(d)** a lock-order inversion: some function holds lock A and takes B (directly or through calls — a value handed to a call that runs it there, `Lambda.iter(xs, x -> b.acquire())`, among them; never a callback a `spawns` / `marshals` call runs elsewhere or a `registers` call keeps) while another holds B and takes A, one on the main thread and the other on a background one — one finding per lock pair, at the main-thread hold's call, both chains named — a chain through calls alone before one through a value handed on. The order is walked per (function, context, held locks) state, so a re-take of a held lock orders nothing; a helper whose whole lock traffic is takes (or gives) of several locks on every path holds (or gives back) all of them in its caller. Unknown locks, constructor holds, two instances of one lock member, one-thread and background-only pairs are not reported. **Path conditions** (contexts, lock order and the lock-held taint alike are walked over (function, parameter valuation, thread) states): a call runs only where the code around it lets it — inside the `then`/`else` of an `if` or ternary, the right operand of `&&`/`||`, or after an `if (c) return;` — when the condition is a `mainThreadChecks` call or read (`"mainThreadChecks": ["app.Worker.isMainThread"]`; a property is read through its getter; `final done = check ? null : new Lock()` then `done != null` counts as the check), or a parameter tested bare, against `null` or by a string affix guard (`p.endsWith('.svg')`, the std `StringTools` one the file's `using`s provably bind) that the call or construction (a field initializer's included) hands a `Bool` literal, `null`, a `new` value, a string literal (only where such a guard tests it), its default (a `?p` left out is `null`; a `null` handed to a parameter with a default holds the default) or a parameter of its own caller; arguments bind the way Haxe binds them (`ArgumentSlots`: greedy, an optional parameter an argument misfits skipped), every way the call may bind followed where the argument's type is undecided — a core type (`Bool`, `String`, `Int`, `Float`, arithmetic over them, a literal, an annotation, a static constant) misfits another, anything else may fit — and a branch is cut only when no value any of those ways hands passes its guard. A value assigned to a `dynamic` member runs where the member runs, and the assignment runs nothing while no unresolved call or access may name the member; a call a `neverInvokes` entry names (`"neverInvokes": ["removeEventListener"]`, a bare name matching the call as written) runs nothing it is handed. `"closedWorld": true` declares every caller of the code to be in the run: a member nothing outside it can invoke (no `override`, no metadata, no constructor or `main`, no unresolved call of its name, no supertype that may declare it) and nothing in it reaches runs on no thread, and holds nothing. It holds only for a run over the WHOLE project it closes (`ProjectCoverage`): the `.hx` files under the declaring `apq.json`'s `resolutionRoots`, or under its directory when it declares none, `exclude`d paths aside; a run over part of it (`apq lint src/core`) reads the chain as open — no unseen caller, no unseen write is ruled out — and says so in an `info` finding. **Cost** (`"shortSinks": ["FileSystem.stat", …]`, a positive list: a sink not on it stays long, a `lockPairs` take is judged by its lock): a lock is long only when a hold spans a call that blocks LONG — a sink `shortSinks` leaves out, a take of a long or unknown lock, or a short one that repeats under the hold: in a loop around the call and not around the take (a `for`'s iterable runs once; a function or lambda starts the count afresh), on a path through a loop or a recursion (runs only — a registration is none), or in a value handed to a call that may run it more than once — POSITIVE: any call but one `runsOnce` lists (`"runsOnce": ["BusyView.load", "Timer.delay"]`, a bare name matching the call as written: it runs a value it is handed at most once per call, now or later), or a `registers`, `spawns`, `marshals` or `neverInvokes` one; a value stored, or handed to a call the graph cannot resolve, repeats, and `iterates` (`"iterates": ["Lambda.*", "forEachChild"]`) names a call that repeats whatever else lists it. A callback handed to a `registers` call (`"registers": ["addEventListener"]`) the runtime keeps — or to the project member a `Type.member` entry names (`"api.HttpCall.success"`): the project's word on that member, as for `runsOnce`; a bare name speaks for the runtime's calls only — runs later as a run of its own, once per event however often it was registered: neither a loop around the registration nor anything up the way to it repeats it, and its `info` says once per event rather than once per run; a registration into a function with a body in the run is kept by project code, which runs it from a call the graph cannot follow, and repeats. A finding whose blocking calls are all short and run once — (a) a short sink, or a take of a lock held only across short calls, that no main-thread path repeats (a loop anywhere up ANY main-thread way to it repeats it; every way must end at the entry point, a static initializer or a runtime registration — a function no resolved call runs repeats as often as nothing says, so it WARNS, `repetition unknown`, and a value marshalled onto the main thread repeats as often as a background loop posts it); (b) a hold spanning only such calls, each once per hold — is reported at `info` with the reason in the message, never dropped; a warning names only the calls that block long. **Options are checked** (`ThreadSafetyOptions`, one reader for every key): an unknown key (naming the nearest known one), a value of the wrong shape, a list item that is not a string, a malformed `lockPairs` or `boundedRepeats` entry (its unread `evidence` string aside), an entry whose `site` or `call` matches no function — each is an `info` finding naming no file, printed last (`(no file)` in text, `"file": ""` in json), never a silent drop; `runsOnce` is read as a list. **Positive sinks**: the sinks need no list. The grammar's blocking runtime calls (`ExecutionShape.blockingLibraryCalls`, and `blockingLibraryTypes` for a type every member of which blocks; Haxe: `sys.io.File` reads, writes, copy and open, every `FileInput` / `FileOutput` / `haxe.io.Input` / `haxe.io.Output` member, `sys.FileSystem` `exists` `stat` `isDirectory` `readDirectory` `createDirectory` `deleteFile` `deleteDirectory` `rename` `fullPath` (not `absolutePath`: its cpp body is `Sys.getCwd` and a join), `Sys.sleep` `command` `getChar`, `sys.io.Process` construction, `exitCode`, `close`, `sys.net.Socket` / `sys.ssl.Socket` `connect` `accept` `read` `write` `waitForRead` `select` `handshake`, `sys.net.Host` construction and `reverse`, `sys.db` `Sqlite.open`, `Mysql.connect`, `Connection.request` / `startTransaction` / `commit` / `rollback` / `close`, `ResultSet.hasNext` / `next` / `results`, `sys.Http` `request` `customRequest` `requestUrl`, and the `sys.thread` waits `Lock.wait`, `Mutex.acquire`, `Deque.pop`, `Condition.wait`, `Semaphore.acquire` / `tryAcquire`, `Thread.readMessage`, the event loop's `EventLoop.loop` / `wait` and `Thread.runWithEventLoop`; `sys.net.UdpSocket` `readFrom` / `sendTo`; a result set's `length`, whose getter steps every row on cpp) block wherever the rule runs, matched by the last two dot-segments on a target the run holds NO body for — a project function of the same name is read through its body. A library type the code names with its package or through an import, an alias or a wildcard import of a std package (`l:sys.thread.Lock`, `import sys.thread.Lock`, `new sys.thread.Lock()`, `import sys.thread.*` — searched, as the language does, after the file's own module and its explicit imports and before its package, last wildcard first) beside a PROJECT type of its simple name is keyed by its path (`sys.thread.Lock.wait`), never merged into the project's. A name an `#if`-guarded import or wildcard binds, or that a wildcard of a package neither the project nor the std core holds may supply, may be either type: a call or a `new` on it runs both (a value of that type the file did not write takes both too). A type a declaration writes — a field's, a return, a parameter, a supertype's type argument, a bound, an abstract's underlying type — is read through the imports of the file that WROTE it, wherever the value is read: `A.lock.wait()` in a file importing nothing still waits on `sys.thread.Lock` when `A.hx` imports it, and a name guarded there may be either type at the call too; two declarations of one type whose files bind a member's type name apart (one per build) dispatch a call on it to both types, as an alternate type is, where a reader needing ONE type has none; a type parameter of the declaring type or function shadows every import there and is substituted by the type argument written where the value is read, keyed in that file. The same reading reaches a static an import binds by its own name (`import A.*;` / `import A.lock;`, then a bare `lock.wait()` or `make().wait()`: typed where `A` declares it, unless the reading type's chain declares the name or is not fully indexed, or the imports bind it more than once), a typedef alias (keyed through the imports of the file declaring the alias, wherever it is used), a name no import binds in a file of a package the std core holds (`package sys.thread; … var lock:Lock` means the std `Lock`: the file's package and each one enclosing it are searched after its imports and wildcards, the first module the project or the std core declares there; a package neither holds answers nothing), a type parameter a function declares itself (bound by the declared types of the arguments passed to parameters written as that bare parameter, when they agree — never the import its name shadows; unknown otherwise), and declarations that WRITE a member or return type differently (one per `#if` branch: each keyed where written and dispatched on, unknown when one writes none or the types do not line up). Types flow through what holds them too: a call a `@:forward` abstract does not declare runs on the underlying type its own file names (seen through an alias; none for a type parameter of the abstract); a loop binds the element of a standard container (`Array`, `Vector`, `List`, `Iterable`, `Iterator`, a `Map`'s values — a key-value loop's value binder only from those, its key binder never; only where the name provably means the std type: a project or library type of that simple name, imported or the module's own, yields what its own members say) or what the `next()` of its `iterator()`, or its own `next()`, returns (nothing when both are declared and disagree); a call of a function-typed field, parameter or call result returns its function type's result; a lambda parameter written without a type takes the function type the lambda is expected to be — a call's parameter as the callee's own file writes it (through the receiver's type arguments, never a type parameter of the callee; none when a skippable parameter — `?p`, `p = v` — sits at or before it and the call passes fewer arguments than declared), a declaration's or an assignment's type — when its arity matches; and a value a `new` makes is of the type it names (type arguments it does not spell are unknown). A function offering other signatures (`@:overload`) types neither its return nor its parameters where they differ from its own. A bare name is a member of the reading type's chain first, then a module-level value of the reading module before any static an import brings in, and a supertype's static never (the language puts none in unqualified scope). A module-level value is typed by its annotation, and only in the builds that compile its `#if` branch (`ValueNameBinding.moduleValuesAt`): a call on one only some builds declare dispatches on each build's type — the imported static's in the builds declaring none — and one untyped build, or imports that may bind more than one static, leave the receiver unresolved. A module-level function the module declares in several `#if` branches is a node per body (`Mod.f`, `Mod.f@2`, …): a bare call or read binds the bodies the builds compiling it run — before an imported static, after a member of the enclosing chain — and anything else naming the function (an import, a query, a `spawns` pattern) reaches every body. Types are still keyed by SIMPLE name where no path tells them apart: two project types of one simple name dispatch on the union of their members (a module-local `Maker` beside an imported `pkg.Maker` makes both `make`s reachable) until the graph keys nodes by qualified id. Each type a receiver may be resolves the call on its own, so the std method runs even where the project namesake declares no such member, or declares it as a field. A pattern finds such a type by its path or by its simple name; a pattern written with a package (`sys.thread.Lock.*`, `pkg.T.m`) names the type declared at that path alone, never a project type of the simple name declared elsewhere — so a `sinks` entry written with a wrong package adds no sink, and the run says so for each such entry (`option "sinks" entry "…" names no call of the run`). **Receivers through the std**: what a std function returns, a std field holds and whether a std property runs a getter are read off the std core sources (`StdTypes`: the toplevel, `haxe/` and `sys/`, one module at a time; an answer only where every std type of that name says the same), so `Sys.stdin().readLine()`, `socket.input.readLine()`, `Thread.current().events.loop()` and `rows.length` reach their sinks; an import alias is the type it names, an unannotated local a `new T(…)` initialises holds a T and one a call initialises holds what the call returns (`final i = Sys.stdin(); i.readLine()`) — the call graph's own resolution, so every rule reading it sees the same. The waits are in the set because a take blocks only as a sink (`lockPairs` then grades it by its holds; without a pair it blocks every time). The project's own NATIVES block too (`ProjectNatives`, a positive whitelist: an unknown native blocks): a body-less member of an `extern` type the run declares (its constructor included), a member under `@:native`, `@:hlNative` or `@:functionCode` whatever its body, a member whose initializer makes a `cpp.Lib.load` / `Lib.loadLazy` / `cpp.Prime.load` / `lime.system.CFFI.load` call (called, or its `.call(…)`), `untyped __cpp__(…)` (node `untyped.__cpp__`), `untyped __global__.f(…)` (node `__global__.f`) and `cpp.Syntax.code`. A LIBRARY's externs and natives are not sinks: a call into library code stays a call of it. **Library bodies** (opt-in, `"libraryBodies": ["<hxml of one compilerOracle entry>"]`): the libraries of that ONE shipped build are walked as a graph of their own — every `-cp` of its hxml holding no file of the run and every `-lib`, read under the build's defines (the hxml's `-D`s, a dash read as the underscore a condition spells; the entry's `defines`; the target's own, `cpp`/`sys`/`target.*`; `haxe`/`haxe_ver` from `haxe -version`), a branch the build does not compile blanked out (closed world: a flag none of those sets is unset), a file of another target's package or suffix (`php/…`, `X.php.hx`) or one its target's copy stands in for (`X.hx` beside `X.cpp.hx`) left out. A library function blocks when it reaches, through calls, overrides and values handed to a call that runs them there (not a `spawns`, `marshals`, `registers` or `neverInvokes` one), a sink of the libraries: a native they declare (read as the project's are, so an unknown one blocks), a blocking runtime call, a `sinks` entry — `nonBlocking` waives a library native by its pattern (`NativeCFFI.lime_gl_clear …`). Each call of the run into such a function becomes a sink of the chains writing the option, so a finding stays keyed at the PROJECT call site (`A|<function>|<library call>`) and its chain, with the message, goes on into the library to the sink; a call on a project type runs its nearest library superclass's member and no library override. The library graph resolves as the project's does — DECLARED types, import aliases, `new T()` locals, std results — which other un-annotated library code (`var x = f()`) leaves unresolved: an experiment recorded in `docs/decisions.md`. A `-lib` haxelib cannot resolve and a `-cp` that does not exist are said by name. `sinks` ADDS to the set; `nonBlocking` (`["<pattern> <evidence>"]`, the evidence read by people) WAIVES a builtin sink or a native — an entry with no evidence is dropped and said, one waiving nothing of the run is said, a call `sinks` lists stays a sink, and a project native whose id is a blocking library call's name (`utils.Lock.wait` beside `sys.thread.Lock.wait`) is kept and said: a library call the graph cannot tell apart from it may resolve there. Every reporting run says once, as an `info` naming no file, how many blocking calls the set holds, how many of them it calls, how many natives it found and how many sinks the `nonBlocking` entries removed, by how many entries. `Warning`, report-only, INERT without a `thread-safety` config in `apq.json` (any option makes a chain report; patterns match by last two dot-segments — one written with a package only the type declared at that path — `Type.*` covers a whole type; `exclude` drops files whose path contains an entry as a '/'-bounded segment run)

## `typed-event-constant`

a `static` FINAL `String` constant (`static final` / `static inline final`, string-literal initializer) of a class extending the project's declared event base, USED as an event type — the first argument of a declared listener method or of a `new` — that the project's typed event-type abstract can type: `CLOSE:String` on `class ModalEvent extends Event` -> `CLOSE:openfl.events.EventType<ModalEvent>`; `Info`, a `RiskyFix` (report-only without a `compilerOracle`). INERT until `apq.json` declares `"typed-event-constant": {"eventBase": "openfl.events.Event", "typeAbstract": "openfl.events.EventType", "listenerMethods": ["addEventListener", "removeEventListener", "hasEventListener"]}`; the abstract is checked against the index first (a plain abstract of ONE type parameter over `String`, converting `from String` and `to String` — what keeps every comparison, `String` argument and `case` pattern compiling) and the rule is inert with one stderr line otherwise. A use the retype would reject is the finding worth having: a listener PROVABLY typed for another event class (a lambda's written parameter, a method of the enclosing type, a local or parameter of a written function type — a SUPERTYPE parameter is fine, function parameters are contravariant) or an event dispatched as a class that does not extend the constant's (`new Event(ModalEvent.CLOSE)`) is a `Warning` at the use naming both types, and that constant is never retyped. What it cannot type, the compiler decides: each constant is its own edit, spelled with the abstract's qualified path unless the file already resolves its simple name (`shorten-type-ref` adds the import), so the verifier's bisect reverts exactly the constant a listener rejects and the rest stay applied.

## `zero-count-unparsed-fixture`

A zero-count assertion (`Assert.equals(0, violations(src).length)`) whose fixture the file's own grammar does not parse:
a lint run skips a file it cannot parse, so the zero says only that and the assertion passes whatever the rule does.
`Info`, DEFAULT OFF and report-only: inert until the config names `zeroAsserts` (dotted callee spellings whose first
argument is the literal `0`), `countFields` (the field the second argument reads) and `sourceFields` (the object field
a fixture lands in). A fixture is a plain string literal of the second argument — written there or held by a local it
names — that reaches a `sourceFields` field unchanged, directly or through at most three helpers of the same file; a
value concatenated or interpolated on the way is wrapped and not judged. The optional `skipParseTests` names the
functions whose unparseable fixture is the point (a test that a skipped file yields nothing).

```json
"zero-count-unparsed-fixture": { "zeroAsserts": ["Assert.equals"], "countFields": ["length"],
    "sourceFields": ["source"], "skipParseTests": ["testSkipParseNoCrash"] }
```
