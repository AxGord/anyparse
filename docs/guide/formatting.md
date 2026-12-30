# File creation and formatting

The create-side and whole-file counterparts of the insert ops — a new file gets the same
guarantees: it parses or is rejected, comes out byte-canonical, and is written atomically.

| Command | Operation |
|---|---|
| `new` | create a new module deterministically — `--kind class` (default; `--implements <iface>` stubs every method with its real sliced signature and carries the imports so it type-checks) / `interface` / `enum` / `typedef` / `abstract` (`--underlying <T>` [`--from`/`--to`]), plus `--extends <T>` (class superclass / interface super-interfaces / typedef `> Base` struct extension, qualified names imported), `--open` (non-final class), `--field` verbatim members, and `@@` stdin sections (`@@ <method>` bodies / `@@ members` free-form member block / `@@ imports` / `@@ doc`). `--raw -` instead takes the COMPLETE file from stdin — the validated atomic equivalent of a raw write, for shapes no spec covers |
| `fmt` | canonicalise files / dirs through the writer round-trip — gofmt-style `--write` (rewrite in place) / `--list` (report drift) |

Because raw text editing has no such guarantee, `new` is the way to create a file and
`fmt` the way to bring one back to canonical form.

**A line ending is never drift.** A file is compared and written in its own ending, so a canonical
file checked out with CRLF (`core.autocrlf=true`) is not listed, and `--write` keeps CRLF on every
line, those inside a comment or a multi-line string included. A file that mixes endings is written in
the one most of its lines use, LF on a tie. The write ops (`patch`, `add-member`, `move`, `lint --fix`, …)
end the text they splice in the way the file ends its lines. `lineEnds.lineEndCharacter` in
`hxformat.json` overrides this for Haxe: `"LF"`, `"CRLF"` or `"CR"` makes any other ending drift, and
`"auto"`, the default, keeps the file's own.

**The round trip is fail-closed on COMMENT LOSS — this governs every rewrite in the tool,
not just `fmt`.** The Trivia parser captures a comment only where a capture slot exists, so
an inline comment in a slot-less seam — `if (/* c */ x)`, `return /* r */ x;`, a type
annotation, a class header — never reaches the AST and would be deleted by the re-emission.
Rather than hand back those bytes, `writeRoundTrip` refuses, and each caller keeps the
original bytes:

- `fmt` names the file and the comment on stderr, leaves the file byte-identical and exits
  non-zero (`--write` / `--list` also count it in their `N failed` tally; note a refused
  file never appears on `--list`'s stdout, so check the exit code, not just the list);
- every op that canonicalises through `RefactorSupport` — `add-member`, `rename`,
  `set-doc`, … and `lint --fix` — refuses its edit rather than writing the file without the
  comment. One slot-less comment therefore makes a whole file un-editable by the ops until
  the comment moves; that is the trade, and the message names the comment. `lint --fix`
  narrows the refusal when the comment is lost by an EDIT rather than by the file itself:
  the refused edit set is re-asked one rule at a time and then one FINDING at a time, so
  every other rule's fixes and the same rule's other findings still land, and the stderr
  line names the refused finding (`modifier-order at 5:2: …`). A finding's own edits stay
  atomic (a signature with its call sites is one finding). The two oracle phases narrow it
  too: the oracle-assisted pass takes the same rule-then-finding salvage and names each
  refused file on its own line (`oracle-assisted REFUSED <file>: …`, counted on the summary
  line and in the ledger's gate-refusal block), and a risky rule's edit set the writer refuses
  is split by writer round trips alone before its writable units are typechecked — the
  compile count is what those units would have cost on their own. A source the writer cannot
  round-trip at all is still skipped whole — no subset of edits changes that answer;
- `new` / `new --raw` reject the content instead of creating a file that lost part of it.

Freezing a file's formatting is recoverable; deleting an author's comment is not. Set
`APQ_ALLOW_COMMENT_LOSS=1` to decline the guard while developing the writer itself — it is
process-wide and re-arms the deletion on the write paths too, so `fmt` and `lint --fix`
print a warning when they run under it.

**A rewrite may not strand an `else` — the output must be at least as valid as the input.**
The grammar accepts an `else` with no `if` in front of it (`OrphanElseStmt`) on purpose:
conditional compilation cuts if-chains in half (`if (a) f(); #if x else g(); #end`, or
parallel `if` heads in `#if a if (x) #else if (y) #end`), and such files must parse. So
"it re-parses" does not mean "it compiles": a `patch` that duplicated an `} else if (c)`
header without its `{` wrote `if (c) else if (c) { … }` and reported success. Every op that
canonicalises through `CanonicalEdit` (the addressed ops, `lint --fix`, `FixVerifier`) and
`fmt` therefore count the orphan `else`s that NO `#if` seam explains — one that does not
open a branch of a `#if` region and does not follow a statement ending in one — and refuse a
result holding more of them than the input did, naming the line. The input's own count is
the floor, not zero: a file that already carries such an `else` still formats (as it stands)
and still takes edits that leave it alone. Whether a seam-adjacent `else` compiles depends
on the defines (`#if a if (c) f(); #end else g();` compiles only with `-D a`), which no
whole-file parse knows, so a seam makes an `else` acceptable, never proven valid.

## The colon of a function-type parameter and of a type-parameter constraint: `whitespace.arrowParamColonPolicy`, `whitespace.typeParamConstraintColonPolicy`

Two keys of their own, not part of haxe-formatter's schema. `arrowParamColonPolicy` spaces the `:` of a named function-type parameter (`(call:QueryNode) -> Bool`); `typeParamConstraintColonPolicy` spaces the `:` of a type-parameter constraint (`<T:Dynamic>`, in a class, typedef or function header). Each takes the usual policy values (`none`, `before`, `after`, `around`) and is set on its own. Left out, the colon follows `typeHintColonPolicy`, the policy of the annotation colons (`var x: Int`, `f(a: Int)`): under `after` it is `(call: Int)`, `<T: Foo>`; with neither key set it is tight (`(call:Int)`, `<T:Foo>`). A key that is set wins over `typeHintColonPolicy`.

```haxe
// "arrowParamColonPolicy": "after", "typeParamConstraintColonPolicy": "around"
typedef Check = (call: QueryNode) -> Bool;
function first<T : Dynamic>(items:Array<T>):T {}
```

## The `;` after a typedef: `whitespace.typedefSemicolon`

A key of its own, not part of haxe-formatter's schema: `preserve` (the default) writes the `;` where the source has it, `always` writes it after every typedef, `never` drops it where Haxe does not need it. It shares its values with `whitespace.optionalSemicolon` but never its setting, so `optionalSemicolon: always` for statements composes with `typedefSemicolon: never`.

`never` drops the `;` only when the right-hand side as written ends with `}`: an anonymous structure (one line or several), the last `& {…}` clause of an intersection, a function type returning a structure. Any other body keeps it. The test reads the typedef the formatter writes, not the source, so a structure that `prefer-intersection-type` rewrote into `A & B` keeps its `;`. A blank line or a comment after the dropped `;` stays where it was.

```haxe
// "typedefSemicolon": "never"
typedef Named = {> Base, name:String}
typedef Both = Base & Other;
typedef Tail = Base & {x:Int}
typedef Callback = (a:Int) -> Void;
```

## The `;` after a brace-ended `return`: `whitespace.returnSemicolon`

A key of its own, not part of haxe-formatter's schema, with the three values of `whitespace.optionalSemicolon`: `preserve` writes the `;` where the source has it, `always` writes it, `never` drops it. It governs `return {…}` and `return switch … {…}` (a `return` inside a lambda or function literal included); a value that does not end with `}` keeps its `;` under every setting.

Stated, the key alone decides the `return` slot, so `optionalSemicolon: always` for the other statements composes with `returnSemicolon: preserve`. Absent, the slot follows `optionalSemicolon`, so a config written before the key keeps its output. Trivia-mode writer only.

```haxe
// "returnSemicolon": "never"
return {a: 1}
return switch (v) {
	case _: 1;
}
return 42;
```

## Braces that `remove` keeps: `whitespace.bracesConfig.singleStatementBraces`

`remove` drops the braces around a single-statement body, but never where the bare form reads as a dangling-else puzzle: a bare `if` in the then-position of an `if` gains braces, and the `else` gains its own so the pair stays symmetric. A bare `for` / `while` in the then-position before an `else` keeps or gains braces only where the bare text would really rebind that `else` on reparse: its tail, followed through unbraced bodies, ends on an `if` with no `else` of its own. `if (a) while (b) add(); else rm();` stays bare, because the `;` closes the loop before the `else`.

`whitespace.bracesConfig.loopBeforeElseBraces: true` asks for the cautious form instead: every such loop gets braces, and its `else` with it. It defaults to `false` and does nothing without `"remove"`. `symmetric` only repairs a pair with one braced branch, so it leaves two bare branches alone, and `keep` changes nothing.

```haxe
// "singleStatementBraces": "remove", "loopBeforeElseBraces": true
if (a) {
	for (x in xs)
		g(x);
} else {
	h();
}
```

## Padding inside square brackets: `whitespace.bracketConfig`

Four kinds of bracket, each its own `openingPolicy` / `closingPolicy` pair (`none`, `before`, `after`, `onlyBefore`, `onlyAfter`, `around`): `accessBrackets` (index access, `a[i]`), `arrayLiteralBrackets` (`[1, 2]`), `mapLiteralBrackets` (`[k => v]`) and `comprehensionBrackets` (`[for (x in xs) x]`). Every kind is tight by default, and a kind left out stays tight.

```json
"whitespace": { "bracketConfig": { "comprehensionBrackets": { "openingPolicy": "onlyAfter", "closingPolicy": "onlyBefore" } } }
```

```haxe
// comprehensionBrackets padded, the other kinds tight
final ids = [ for (x in xs) x.id ];
final a = [1, 2];
final m = [1 => 2];
final v = xs[0];
```

With `wrapping.comprehensionFit` absent, padded comprehension brackets also change the layout (below); set it to `false` to keep the padding whitespace-only.

## A comprehension's layout apart from its padding: `wrapping.comprehensionFit`

`true` lays a comprehension out by width: it stays on one line while the line fits `maxLineLength` (a source that wrapped it reflows), and a construct after it on that line that can break breaks first. A sole block body hugs the brackets (`[ for (x in xs) {` … `} ]`) only while every generator head, its iterable laid flat, fits the bracket line up to the body's `{`; past it `[`, the heads and `]` each take their own line. Beside another literal argument a comprehension is one unit with it: a run wider than a line puts each literal on its own line. A sole call argument that fits on its own line takes that line whole (`f(` / `[ for … ]` / `)`), and the brackets hug the parentheses only when it does not. A ternary breaks at `?` / `:` for a comprehension branch only when that lets the branch fit its own line; otherwise it stays glued (`c ? [] : [`) and the comprehension breaks. `false` leaves it on the generic array rules, so a multi-line comprehension keeps `[`, `for` and `]` on their own lines. Absent, it follows the comprehension padding: padded brackets (`comprehensionBrackets.openingPolicy: after` / `onlyAfter`, or `sameLine.comprehensionFor: fitLine`) mean `true`, tight brackets mean `false`. `comprehensionFor: fitLine` sets it to `true` when the key is absent. This repository pads its comprehensions with the key at `true`.

```json
"wrapping": { "comprehensionFit": false },
"whitespace": { "bracketConfig": { "comprehensionBrackets": { "openingPolicy": "onlyAfter", "closingPolicy": "onlyBefore" } } }
```

```haxe
// comprehensionFit: false — padded, the brackets keep their lines
final a = [
	for (x in xs) {
		final y = x + 1;
		y * 2;
	}
];
final c = [ for (x in xs) x ];
```

## A sole object element hugs its brackets: `wrapping.soleObjectCuddledBrackets`

`true` keeps an array literal whose only element is an object literal that breaks hugged to it: `[{` on the opening line, the fields one indent deeper than the array's line, `}]` together on the closing line. It holds in every position: a call argument (the arguments after it ride the `}]` line), a variable initializer, a return value. A list that fits stays on one line (`[{a: 1}]`). A line comment before or after the element, a second element, or an element that is not an object literal (a block expression, a nested array, a call) keeps the exploded layout. `false`, the default, puts `[` and `]` on lines of their own around the object. The wider `wrapping.soleItemCuddledBrackets` cuddles any sole element that ends in a closing delimiter, calls included; either key on cuddles an object element. This repository sets the key to `true`.

```json
"wrapping": { "soleObjectCuddledBrackets": true }
```

```haxe
// soleObjectCuddledBrackets: true
return follow(LAYOUT, json, [{
	path: "p.C",
	name: "q.D"
}], plugin);

// false
return follow(LAYOUT, json, [
	{
		path: "p.C",
		name: "q.D"
	}
], plugin);
```

## A value `try` that does not fit: `sameLine.expressionTryOverflow`

A brace-less value `try` (`final x = try f() catch (e: E) g()`) that fits the line stays on it. One that does not fit breaks at its seams, never inside the first call or the tail, with `sameLine.expressionTry` left at `same`. `next` (the default) puts each body on its own indented line with `catch` at the statement's indent, the shape a value `if` takes under `sameLine.expressionIf: next`:

```haxe
final carried: CarriedDocuments = try
	PackageDocumentCarry.carry(documents, members[0].keys)
catch (exception: Exception)
	return Left(reasons);
```

`same` keeps the body on the `try` line and breaks before `catch` only, each `catch` one indent in:

```haxe
final carried: CarriedDocuments = try PackageDocumentCarry.carry(documents, members[0].keys)
	catch (exception: Exception) return Left(reasons);
```

An array that does not fit on one line, or one written across several lines, counts as not fitting: the seams break and the array wraps in its body position. A `[]` body is an ordinary body with its own line; a curly block, an object literal and a function body keep the head's line.

`sameLine.expressionTry: next` keeps breaking every body unconditionally, and a statement `try` follows `sameLine.tryBody` and `sameLine.catchBody` as before.

## A case label that wrapped: `sameLine.caseBody`, `sameLine.expressionCase`

`fitLine` means the whole branch fits on one line, and a label that took more than one no longer does: its body goes below
it at the case indent plus one, however short the label's last row, under either `caseSiblings` mode. That holds for any way
a label comes to take a second line: a pattern list that wraps, an object or call pattern that breaks inside, a wrap rule,
a line break in a token.

## Case branches of one switch: `sameLine.caseSiblings`

`off` by default, each `fitLine` branch deciding alone. Under `anyBreak` the branches of one switch share the decision:
one branch below its label, because it is too wide or because of its shape (two statements, an outermost `&&`), moves
all of them, `#if` regions and a switch opened inside `#if` included. A branch that glues its opening `{` to the label
stays there unless another branch leads. A comment alone does not lead: a branch held below its label by a leading comment or one riding the label stays a
follower when its statement would have fit beside the label, and leads when it would not (that comment weighs nothing
in the measure). A trailing comment counts as width where the branch stands on its label, so a line that does not fit
with its comment leads. A two-statement or outermost-`&&` branch leads whether or not a comment holds it. Applies where `caseBody`
or `expressionCase` is `fitLine`; under `same`, `next` and `keep` the key moves nothing. A label too wide for one row leads, since
its flat width does not fit; a label wrapped by a rule with a flat width that fits does not lead, and only its own body moves.

## Branches of one `#if` region: `sameLine.conditionalSiblings`

`anyBreak` by default, the values of `caseSiblings`. The branches of one `#if` / `#elseif` / `#else` region share the break
decision: when any branch breaks, by its shape (two statements, two members) or because it does not fit the line, every
branch opens and closes on lines of its own. `off` lets each branch decide alone: a one-element branch stays beside its
`#if` even when it is too wide for the line, wrapping inside its member, while a longer one breaks.

```json
{ "sameLine": { "conditionalSiblings": "off" } }
```

## Blank lines beside `#if` markers: `emptyLines.conditionalsEmptyLines`

`afterIf`, `beforeElse`, `afterElse`, `beforeEnd`: exact blank-line counts after `#if` / `#elseif`, before `#elseif` /
`#else`, after `#else` and before `#end`, in a region of members or statements. All `0` by default, so markers stay
tight to the code beside them. `multilineOnly: true` (an apq extension) applies them only to a region with a branch
that spans several lines (several members, or a method with a block body); a region of one-line branches stays tight.
`membersOnly: true` (an apq extension) applies them only to a region of members; between statements inside a function
the markers stay tight, and a blank line the source had beside one is dropped.

```json
{ "emptyLines": { "conditionalsEmptyLines": { "beforeElse": 1, "afterElse": 1, "multilineOnly": true, "membersOnly": true } } }
```

## Blank lines at the edges of a documented type: `emptyLines.<kind>.beginTypeIfDocComments`

`beginTypeIfDocComments` / `endTypeIfDocComments` in `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines`:
the blank lines after `{` and before `}` of a body that holds a doc comment (`/**`) in front of a member or before its
`}`. They replace that kind's `beginType` / `endType` for such a body only, so a packed enum without docs stays packed
while a documented one opens with a blank line. Left out, `beginType` / `endType` apply as before. Values and edge cases:
`docs/haxe-format-config.md`.

## The blank line after a doc-commented member: `emptyLines.<kind>.afterFieldsWithDocComments`

`afterFieldsWithDocComments` in `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines`: `ignore`, `none`
or `one`, like the global key, for the blank line after a member that carries a doc comment in that kind's body. With
`none` a documented member keeps its blank line above (`beforeDocCommentEmptyLines`) and the next member follows it
directly. Left out, an enum or typedef keeps the source blank and an `enum abstract` follows the global key. Details:
`docs/haxe-format-config.md`.

## Metadata counts as a doc comment: `emptyLines.<kind>.metadataCountsAsDocComment`

`metadataCountsAsDocComment` (`true` / `false`) in `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines`,
and at `emptyLines` level for class, interface and plain `abstract` bodies: a member whose metadata (`@:meta`,
`@:fmt(...)`) stands on a line of its own above the declaration, as a doc comment would (one annotation on a line above
it is enough: `@:keep` over `@:native("e") var e`), is laid out for blank lines as a
doc-commented member is, so `beforeDocCommentEmptyLines`, `afterFieldsWithDocComments` and `beginTypeIfDocComments` /
`endTypeIfDocComments` fire on it too. Metadata the output keeps on the declaration's line leaves a plain member, so a run
of `@:auto public var a:Signal;` lines stays tight: that is `lineEnds.metadataVar` (and its siblings) at `none` with the
source glued, or `fit` joining a lone simple annotation (counted as joined even when a long line later breaks it). A
member with both a doc comment and metadata still takes one blank line, not two. The metadata is read from the member's AST, so a
`#if` member counts only by its doc comment. Off by default (haxe-formatter has no such key):

```json
{ "emptyLines": { "typedefEmptyLines": { "metadataCountsAsDocComment": true } } }
```

## A blank line before a commented group: `emptyLines.<kind>.beforeCommentedFields`

`beforeCommentedFields` (`0` or `1`) in `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines`, and at
`emptyLines` level for class, interface and plain `abstract` bodies. With `1`, a member that whole-line `//` comments sit
directly above takes one blank line in front of it, so a heading comment opens its group instead of sticking to the
previous one:

```haxe
enum abstract Align(String) {
	// align each item
	final NONE = 'none';

	// use item size
	final HORIZONTAL = 'horizontal';
	final VERTICAL = 'vertical';
}
```

The first member of the body is left to `beginType`. The comment stays on its member, and the other members of the
group follow by the kind's own keys. Only a run of `//` comments counts: a trailing comment on the previous member's
line, a `/* */` comment and a doc comment do not (a doc comment has `beforeDocCommentEmptyLines` and
`afterFieldsWithDocComments`), and `beforeDocCommentEmptyLines: none` on a member that counts as documented still
wins. `0` by default, which writes what the other keys say (haxe-formatter has no such key):

```json
{ "emptyLines": { "enumAbstractEmptyLines": { "existingBetweenFields": "remove", "beforeCommentedFields": 1 } } }
```

An `enum abstract` body that `abstractRulesUnlessValueList` hands to the abstract rules reads the `emptyLines` level
key, as it reads every other abstract key.

## A commented group stays glued: `emptyLines.<kind>.glueCommentedGroups`

`glueCommentedGroups` (`true` or `false`) in `enumEmptyLines` and `enumAbstractEmptyLines`, and at `emptyLines` level
for class, interface and plain `abstract` bodies. With `true`, a run of `//` comments heads a subgroup, not one member:
the members after the headed one that sit directly under it in the source keep no blank line between them, even where
`betweenVars`, `betweenFunctions` or an enum's `betweenFields` would put one. With
`beforeCommentedFields: 1` and `classEmptyLines.betweenVars: 1`:

```haxe
class Palette {
	var name:String;

	// colours
	var red:Int;
	var green:Int;
	var blue:Int;

	var alpha:Int;
}
```

The group ends at the first member that:

- has a blank line in front of it in the source — the blank stays, and that member and the ones after it follow the
  kind's own keys (`alpha` above takes `betweenVars`);
- is of another kind, such as a function after the group's vars;
- carries a comment of its own: a block comment, a doc comment or the next `//` heading;
- counts as documented — a doc comment, or metadata on its own line under `metadataCountsAsDocComment`.

The key only holds blank lines back: a blank line the author wrote is never removed, the doc-comment keys
(`beforeDocCommentEmptyLines`, `afterFieldsWithDocComments`) and `beforeCommentedFields` keep their blank lines, and
`aroundMultilineFields` still separates a member that renders over several lines. `false` by default, which writes what
the other keys say (haxe-formatter has no such key):

```json
{ "emptyLines": { "beforeCommentedFields": 1, "glueCommentedGroups": true, "classEmptyLines": { "betweenVars": 1 } } }
```

An `enum abstract` body that `abstractRulesUnlessValueList` hands to the abstract rules reads the `emptyLines` level
key. Typedef bodies have no such key.

## One-line functions stay together: `emptyLines.<kind>.betweenSingleLineFunctions`

`betweenSingleLineFunctions` (an Int) in `classEmptyLines`, `abstractEmptyLines`, `interfaceEmptyLines`,
`externClassEmptyLines`, `enumAbstractEmptyLines` and `macroClassEmptyLines`. Two functions next to each other that
each come out on ONE line take this count in place of `betweenFunctions` (two `static` ones: in place of
`betweenStaticFunctions`); as with `betweenFunctions`, 0 writes no blank line and any positive count writes one.
With `sameLine.functionBody: fitLine` and `classEmptyLines.betweenSingleLineFunctions: 0`:

```haxe
class Mouse {
	static function leftDown(x:Float, y:Float):Void down.dispatch(x, y, LEFT);
	static function rightDown(x:Float, y:Float):Void down.dispatch(x, y, RIGHT);

	function reset():Void {
		x = 0;
		y = 0;
	}
}
```

Every other gap keeps its own key:

- a one-line function next to one that spans several lines takes `betweenFunctions` (`reset` above), and a function with a one-expression
  body counts as spanning several when `functionBody: fitLine` puts that body on a line of its own;
- a `static` and an instance function take `betweenFunctions` even when both are one line, as a static and an instance
  var take `afterStaticVars`, not `betweenVars`;
- a doc comment, or metadata on its own line under `metadataCountsAsDocComment`, keeps the blank line
  `beforeDocCommentEmptyLines` and `afterFieldsWithDocComments` ask for.

Set, the key is authoritative between two one-line functions of one kind: a blank line the source has there is replaced by
the count whatever `existingBetweenFields` says, so `0` makes them tight even under `keep`. A blank line before a comment leading the second function is not between the
two one-liners alone: it stays under `keep` and goes under `remove`. Not set (the default), it takes the `betweenFunctions` / `betweenStaticFunctions` count, so nothing changes
(haxe-formatter has no such key). The members of a `#if` region inside the body follow the body's key;
there a `static` and an instance function count as one kind, as they do for `betweenFunctions`.

```json
{ "emptyLines": { "classEmptyLines": { "betweenSingleLineFunctions": 0 } } }
```

## A member of several lines is set off: `emptyLines.aroundMultilineFields`

`aroundMultilineFields` (an Int, `0` by default) is the number of blank lines written before and after a type member
that comes out on more than one line; one-line members next to each other stay tight. It is what separates a one-line
constant from a map literal of several lines. `emptyLines.maxAnywhereInFile`, `1` by default, caps every run of blank
lines in the file, so a count above 1 takes effect only when that key is at least as large. With
`"aroundMultilineFields": 1`:

```haxe
class TextTools {
	private static final MAX_NAMED:Int = 2;

	private static final ENTITIES:Map<String, String> = [
		// the names XML itself defines
		'&lt;' => '<',
		'&gt;' => '>'
	];

	private static final SPACE:String = ' ';
	private static final DASH:String = '-';
}
```

It governs the bodies of classes, interfaces, abstracts and `enum abstract`s; enums and typedefs do not read it. "Several
lines" is what the writer produces, not what the source had, and metadata on its own line or a `#if` region counts too.
The count fills only a gap that has no blank line yet: a gap that another key gives one, such as the gap between two
functions, keeps that key's count, and a gap that has one in the source stays as written, even when the count is larger.
`0` removes nothing: such gaps are left to the other keys (haxe-formatter has no such key).

```json
{ "emptyLines": { "aroundMultilineFields": 1 } }
```

## Symmetric blank lines in a body: `emptyLines.uniformStatementBlanks`

`"keep"` (the default) leaves the blank lines between the statements of a block as written. `"collapse"` removes them
when they are symmetric blank lines, one in every gap of the block: blanks that separate everything separate nothing.
With `"collapse"` this body

```haxe
function next():Void {
	month++;

	refresh();

	notify();
}
```

becomes

```haxe
function next():Void {
	month++;
	refresh();
	notify();
}
```

A selective mix marks groups, so it stays as written:

```haxe
function previous():Void {
	month--;

	refresh();
	notify();
}
```

A comment between two statements also keeps every blank line of its block; a comment above the first statement does not.
Each block is judged on its own, so a nested block may keep its groups while the outer one collapses. The key governs
array literals the same way, by the gaps between their elements. It does not reach the body of a `case`, the statements
inside a `#if` region, the fields of an object literal or the members of a type (haxe-formatter has no such key).

```json
{ "emptyLines": { "uniformStatementBlanks": "collapse" } }
```

## An `enum abstract` with more than values: `emptyLines.enumAbstractEmptyLines.abstractRulesUnlessValueList`

`false` by default. Set, an `enum abstract` body holding a method, a property, a `static` member or a `//` comment in
front of a member follows `abstractEmptyLines` — blank lines at `{` and `}`, between members, `existingBetweenFields` —
instead of `enumAbstractEmptyLines`, so groups labelled by line comments and values above a property keep their blank
lines. A body of plain values, doc comments and `#if` regions included, keeps the `enumAbstractEmptyLines` rules.
Details: `docs/haxe-format-config.md`.

## The trailing comma: `wrapping.trailingComma`

`remove` by default: an array, map or object literal and a `new` or call argument list never end with a `,`, flat
(`[1, 2,]` → `[1, 2]`) or broken over lines, whatever the source had and whatever a `trailingCommas.*Default: "yes"`
asks for; a line comment that followed the dropped `,` stays beside the last element (`b, // c` → `b // c`). `keep`
lets a source trailing `,` survive in a list broken over lines, one item per line or packed to fill them, a call inside
a method chain included, and lets those keys add one there; a list that stays on one line, a call glued around a block
or collection argument, or a sole argument sharing the open delimiter's line drops a source `,` and gets none added, so
a list one pass broke and the next glues writes the same. A config that
sets `arrayLiteralDefault`, `callArgumentDefault` or `objectLiteralDefault` to `"yes"` and says nothing about
`wrapping.trailingComma` loads as `keep`, so the comma it asks for is added. A function parameter list's trailing `,`
is always dropped and a mandatory comma (`{> Base,}`) always written, whatever the key says. Details: `docs/haxe-format-config.md`.

## Lists break by the wrapping rules

An object, array or map literal and an anonymous type lay out by `wrapping.objectLiteral` / `arrayWrap` / `mapWrap` /
`anonType` alone (item count, item length, line width): a break the source put between items, grid rows included, does
not keep a list open, and the built-in fallback of those four is `ignore`. A `"defaultWrap": "noWrap"` block on one of
them lays that list out by its rules and otherwise flat, without reading source breaks, except that a grid-shaped array and, under `"rules": []`, a comprehension still follow the source. Under the other non-`ignore`
values (`onePerLine`, `fillLine`, …) an object literal and an anonymous type also lay out by the cascade alone, so a
source-broken short `{x: 1, y: 2, z: 3}` or `{x:Int, y:Int, z:Int}` glues onto one line; only an array or a map literal
still keeps a break the source put between its items. A typedef's body keeps its source lines until its own decision.
With no `wrapping.objectLiteral` key, an object literal of at most four fields, none longer than 30 characters and 60 in
all, that overflows only by what stands around it (the text before it, its siblings and closers after it) breaks at its
braces and keeps its fields on one line inside them; so does such a literal a source trailing `,` keeps open under
`trailingCommas.objectLiteralDefault`. When that line does not fit, or the literal is longer, it goes one field per line.

A `fillLine` / `fillLineWithLeadingBreak` list and a filled operator chain keep an item on its row while the row, its
`,` or closing delimiters included, is at most `maxLineLength` wide: a row of exactly the limit fits, one column more
breaks (haxe-formatter breaks one column earlier). A call that ends such a row exactly at the limit keeps its arguments flat.

## Simple operands share a line: `"type": "fillSimpleRuns"`

A `wrapping.opBoolChain` rule of type `fillSimpleRuns` breaks an overflowing `&&` / `||` chain so that each run
of consecutive simple operands fills its lines, while every other operand starts a line and ends it. Simple is a null
check or comparison of names, field reads and literals, or a plain or negated name; a call, a parenthesised
expression, an index, a collection literal, a lambda, a comment or a nested chain is not. The first operand stays on
the chain's own line, and in a chain that mixes `&&` with `||` every `||` starts a line. This repository's
`hxformat.json` takes it for `opBoolChain`; the built-in cascade keeps `onePerLineAfterFirst`.

## Breaking at `??`: `wrapping.opNullCoalChain`

A `??` chain reads its own cascade, `wrapping.opNullCoalChain`. The built-in one never breaks at the operator, the
haxe-formatter layout: an overflowing operand breaks inside its own brackets instead. This repository's
`hxformat.json` gives it the `opBoolChain` rules, so an over-long `return a ?? f(…)` keeps `a` on the `return` line
and continues with `?? f(…)` on the next one.

Two integer keys refine a `??` chain that a `fillSimpleRuns` rule of that cascade breaks. Both read the layout weights of
the operands (a name or a literal weighs 1, a call more), and both are `0`, off, by default. This repository sets them to
`5` and `1`.

`"opNullCoalChainMaxWeight"` lets the operands after the first share a continuation line while their summed weight is no
more than the key and the line fits. The head line takes no operand by weight, and an operand that breaks, by its content
or by its width, ends its line:

```haxe
final resolved = IndexScope.resolutionIndexOf(plugin)
	?? index ?? IndexScope.over([{ file: file, source: source }], plugin);
```

`"opNullCoalChainLightTailMaxWeight"` lets the chain's last line ride the closing line of the operand before it when that
operand is multi-line and ends in closers, the last line weighs no more than the key and the closing line fits:

```haxe
return decisionMapped(body, brk -> {
	trace(brk);
	return rebuild(brk);
}) ?? body;
```

An operand that fits its line, one that closes deeper than it starts (a method chain broken at its links), one whose closing
line goes on after the call (`}).field`, `cast(…, T)`), a heavier last line (`?? other(b)`) and a chain with a comment keep
the break before `??`. `&&` / `||` chains read neither key.

## A literal argument: `callParameter.containerItemWrap`

When a call's argument list breaks, an array or object literal argument that carries a call takes a line of its own,
unless it is simple: at most three items, none of them a nested literal, the whole literal at most 60 characters wide.
A simple one fills the argument line with its neighbours. The test is the nested cascade `containerItemWrap` inside
`wrapping.callParameter`, measured over the literal's own items; `onePerLine` gives the literal its own line, any other
mode lets it fill. A `callParameter` block that does not name the key keeps the built-in one. Details:
`docs/haxe-format-config.md`.

## Items with type parameters: `typeParamItemCount >= n`

A wrapping rule of `anonType` or `functionSignature` may count the items whose declared type carries type parameters:
`a:Array<Int>`, `b:Null<String>`, a nested `{c:Map<K, V>}`. A function type without them (`Int->Void`) counts zero, and
a default value is not a type. A typedef body lays out by `anonType`, so "four fields on one line, three when one is
generic" is an `itemCount >= n` 5 rule beside an `itemCount >= n` 4 + `typeParamItemCount >= n` 1 rule, both
`onePerLine`. Details: `docs/haxe-format-config.md`.

## Long-form fields: `longFormItemCount >= n`

A wrapping rule of `anonType` or `typedefBody` may count the fields declared in the long form, `var a:Int;` or `final a:Int;`
(a `?` optional one included, field metadata changing nothing). The short form (`a:Int`, `?a:Int`), a `function` field and a
`> Base` extension count zero. `{ "cond": "itemCount >= n", "value": 4 }` beside `{ "cond": "longFormItemCount >= n", "value": 1 }`
in one rule puts four or more fields, one of them long-form, one per line, while three long-form fields and four short-form
ones keep their line. Without the key nothing moves. Details: `docs/haxe-format-config.md`.

## Item weights: `anyItemWeight` and `totalItemWeight`

A wrapping rule of `callParameter`, `arrayWrap`, `mapWrap` or `objectLiteral` may weigh the items: a name or a literal
weighs 1, an expression over them 2 (`b + 1`), a call or `new` 3, and an object field weighs its value.
`anyItemWeight >= n` / `<= n` asks whether some item weighs at least / at most `n`, `totalItemWeight >= n` / `<= n` sums
them. `{ "cond": "anyItemWeight >= n", "value": 3 }` breaks `foo(a, g(b))` and keeps `foo(a, b + 1)`;
`{ "cond": "totalItemWeight <= n", "value": 3 }` keeps `{a: 1, b: x + 1}` on its line and not `{a: f(), b: 1}`. A list
that is not weighed (an anonymous type, a parameter list, a `case` pattern, the arguments of a call inside a method
chain such as `obj.call(a, g(b)).next(c, d)`) never matches a weight condition. Without
the keys nothing moves. Details: `docs/haxe-format-config.md`.

## Files that hold only typedefs: `moduleOnlyTypedefs`

A wrapping rule of `typedefBody` (or `anonType`) may ask whether the module declares nothing but typedefs: `package`,
`import`, `using` lines and comments do not count, a `#if` region counts by all of its arms, and any class, enum,
abstract, interface or function makes the answer no. `{ "cond": "moduleOnlyTypedefs", "value": 1 }` beside
`{ "cond": "itemCount >= n", "value": 2 }` puts every body of two or more items, a `> Base` extension counting as one,
one item per line in such a file, while a one-field body stays on its line and a typedef next to a class keeps the fit
rules. Without the rule nothing moves. Details: `docs/haxe-format-config.md`.

## A simple value `if` on one line: `sameLine.expressionIfFit` and its caps

Under `sameLine.expressionIf: next` every value `if` breaks, each value on its own line. `sameLine.expressionIfFit: true` keeps a chain on one line when it fits, and two caps narrow that to a simple chain; a chain either cap refuses keeps the `next` layout whole, never half-joined:

- `expressionIfFitMaxBranches` — the most values a chain may hold (`if (c) a else b` is 2, `if (c) a else if (d) b else e` is 3);
- `expressionIfFitMaxValueWidth` — the widest one value may render (each branch and the final `else`); a value that cannot render flat, such as a block, refuses too.

`0` is no cap. With `"expressionIfFit": true, "expressionIfFitMaxValueWidth": 8`:

```haxe
return if (a < b) -1 else if (a > b) 1 else 0;
final a = if (c)
	1
else
	make(x, y);
```

`sameLine.expressionIfWithBrackets: true` hugs a `[` value to its `if` or `else` under the same rule: only while every
then-value of the chain is a `[` (the final `else` value may be anything). One other value, a call, a parenthesised or
metadata-wrapped value, keeps the whole chain on the `next` ladder, its `[` values included:

```haxe
final c = if (h) [q] else if (v == null) [] else [v];
final d = if (h)
	g(v)
else if (v == null)
	[]
else
	[v];
```

## A ternary that ends in a block: `sameLine.ternaryTailBlockMaxThenLength`

A ternary whose else branch ends in a multi-line block breaks at `?` and `:` by default. With
`"ternaryTailBlockMaxThenLength": 20` a then branch of at most 20 columns keeps the head on one line and the block
breaks instead:

```haxe
callback(ready ? [] : updates.map(u -> {
	id: u.id,
	name: u.name
}));
```

The block is a lambda body, an object or array literal, or the last argument of a call ending in one, and it must be
multi-line on its own: a function or statement body, or a literal a wrap rule lays out one item per line
(`onePerLine`, an `itemCount` rule). A literal that breaks only because it is too wide for the line (an
`exceedsMaxLineLength` rule) hugs where it fits flat neither after the joined head nor on its own `: ` line, and keeps
the ladder where it fits flat on that line:

```haxe
return p == null ? null : {
	fileName: p.fileName,
	customParams: p.customParams,
	methodName: p.methodName,
	className: p.className,
	lineNumber: p.lineNumber
};
```

The ladder also stays when the then branch is wider, when the head line does not fit, when the else branch breaks
before its block (call arguments laid one per line), when an argument before the block holds a block, and when the
block is in the then branch (`c ? {…} : x` would hide `: x`). `0` (the default) is off.

## A ternary tail on the closing line: `sameLine.ternaryTailGlueMaxLength`

A ternary whose condition breaks inside the construct it ends in keeps `?` and `:` on lines of their own by default.
With `"ternaryTailGlueMaxLength": 20` a `? a : b` of at most 20 columns rides the construct's closing line, and an
`&&` / `||` condition keeps its earlier operands on the head line with the construct that breaks (here at
`"maxLineLength": 80`):

```haxe
return k != null && xs.exists(x ->
	x > 0
		&& k.length > x
		&& k.charCodeAt(x) == 32
		&& k.charCodeAt(x) == 33
) ? k : null;
```

Every branch must be a literal, an identifier or a one-step field (`a.b`, `this.c`); the condition must end in the
`)`, `}` or `]` of a call, lambda or literal that is multi-line anyway, the head line must fit and end at its opener,
and the closing line must fit with what follows it. The ladder stays for a wider tail, a call or longer field branch,
a ternary nested in another one, a condition ending past its closer (`xs.filter(…).length > 0`), a last operand that
fits its own line, and an `if` condition, which is not a ternary. `0` (the default) is off.

## Two block branches of a ternary: `sameLine.ternaryBlockBranches`

A ternary whose two branches are both multi-line blocks or object literals breaks at `?` and `:` by default
(`none`). `"ternaryBlockBranches": "close"` puts the `:` and the else branch's opener on the then branch's closing
line, and `"full"` also keeps `cond ? {` on the condition's line, as `if (c) { … } else { … }` is written:

```haxe
final label = verbose ? {
	trace('verbose');
	describe(node);
} : {
	node.name;
};
```

Under `full`, a condition too wide for `cond ? {` on its line, or one that is multi-line itself, takes the `close`
shape (`cond` / `? {` / `} : {`). Both branches must be non-empty blocks or object literals that break on their own;
a value, a call, an array or a nested ternary branch keeps the ladder.

The `} : {` seam belongs to a ternary that breaks with `?` and `:` leading their lines (`wrapping.ternaryExpression`
at `beforeLast`, the default). Under any other location, `close` and `full`'s fallback keep that location's own
shape (`cond ?` / `{` … `} :` / `{` for `afterLast`); `full`'s `cond ? {` on the condition's line still applies. On
these ternaries the key decides before `wrapping.ternaryCuddledBraces`; `none` leaves that knob its own output.

## Plain ternary branches on one line: `wrapping.ternarySimpleBranches`

A ternary too wide for its line breaks with `?` and `:` each leading a line by default (`"break"`). With
`"ternarySimpleBranches": "oneLine"` a ternary whose two branches are plain operands keeps `? a : b` on one
continuation line when that line fits, its `;` included:

```haxe
final value: Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) && lone.children.length == 1
	? lone.children[0] : null;
```

A plain operand is a name, a literal (an empty `[]` or `{}` included, a string whose `${…}` hold plain operands), a
field or index chain of them (`a.b[0]`), or a negated or parenthesised one (`!flag`, `-s.x`). A branch with a call
(inside an interpolation too), a lambda, a nested ternary or a non-empty block or literal keeps the ladder, and so
does a `? a : b` too wide for its line.

`"ternarySimpleBranchesMaxWeight"` (an integer, `0` by default) widens that test under `"oneLine"`: above zero, the two
branches join when their layout weights sum to no more than it. A name, a literal, a field chain or an index chain
with plain indices (`a.b[i]`) weighs 1; a call or `new` weighs 3, or its heaviest argument; a binary operator weighs 1
plus its operands (`keys - 1` and an assignment `a = b` weigh 3, `a - b - c` 5, and a lambda `x -> x + 1` or a map
entry `k => v` is one too, so `items.map(x -> x + 1)` weighs 5); a non-empty array or object literal
weighs 1 plus its values (`{x: a, y: f()}` 5, `[]` and `{}` 1); an index that is not plain adds its weight to the
access (`a[i - 1]` 4, `a[i - 1].b[j - 1]` 7); a macro reification (`$i{x}`, `${x}`, `$name`) weighs what its inner
expression weighs, so `? $i{f.name} = v : $i{f.name}` sums to 4; a nested ternary or a non-empty block, in parens or
not, weighs 9, too heavy for any useful value. At `5` a plain branch over a call joins, two calls do not, and nor do
two operator chains or two non-empty literals:

```haxe
final stored = node == null || prefixes.length != ACCESSORS.length || somethingElseLonger.isNotThere
	? null : HaxeNodes.asProperty(node, prefixes, x);
```

`"ternaryLightThenMaxWeight"` (an integer, `0` by default, which is off) adds a step beside that sum under `"oneLine"`:
when the then branch weighs no more than it, the else branch may weigh anything, since there is only one branch to think
about. At `1` a name, a literal, a field chain or an empty `[]` / `{}` frees the else branch; two calls still go to the sum:

```haxe
final comments = taken == null || taken.span == null || !taken.span.contains(position)
	? [] : comments.filter(tok -> tok.from >= taken.span.from && tok.to <= taken.span.to);
```

Only the then branch frees the other: `? heavy(x -> a && b) : null` is still judged by the sum. An else branch that is
itself a ternary, in parens or not, keeps the ladder; a ternary deeper in it, inside an argument or a field, does not count.

A branch that renders on several lines (a lambda with a block body, say) never joins. When the else branch is a call
that breaks on its own and `ternarySimpleHead` is `"oneLine"`, the head layout below takes over. A
`ternarySimpleBranchesMaxWeight` of `0` keeps the plain-operand test above.

## A plain head beside a multi-line else call: `wrapping.ternarySimpleHead`

A ternary whose else branch is a call or a `new` that is multi-line on its own (one ending in a lambda block, say)
breaks at `?` and `:` by default (`"break"`). With `"ternarySimpleHead": "oneLine"`, when the condition is one flag,
`!flag` or one comparison of plain operands (parens allowed) and the then branch is a plain operand, the head stays on
the line the else branch opens, and the else branch breaks inside its own brackets:

```haxe
return build == null ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {
	final matches: Array<Match> = [];
	return collect(tree, seams, matches);
});
```

When that line does not fit, `cond ? a` keeps the head line and `: else` opens the continuation
(`final edits = build == null ? []` / `: RunScan.editsWith(…`). A condition with `&&` / `||` or a call, a then
branch that is not plain, an else branch that is no call or `new` (a nested ternary, a `switch`, a parenthesised
expression), an else call that breaks only because it is too wide, or a head too wide for even `cond ? a` keeps the
ladder. Under a `return` whose
`sameLine.returnBody` moves a value down when that makes its first line fit, the value may move below `return` first.

## Light object and array literals: `wrapping.objectLiteralMaxWeight`

`"objectLiteralMaxWeight"` (an integer, anyparse-only, `0` by default) keeps a literal on one line by what it holds
rather than by its text length. Above zero, an object or array literal whose items' layout weights sum to no more than
it goes on one line when it fits, ahead of the built-in cascade and ahead of a cascade configured under
`objectLiteral` or `arrayWrap`. A name or a literal weighs 1, an expression over them 2, a call 3, an object field what
its value weighs, a `#if` group 9. At `5`:

```haxe
final a = {a: 1, b: 2, c: 3, d: 4, e: 5};
final b = {
	a: 1,
	b: 2,
	c: 3,
	d: 4,
	e: x + 1
};
```

The rule asks that the literal fit its line, so a light one too wide for it keeps the cascade. It is in front of the
rest: a source-multiline literal that is light enough collapses; a line comment between the items still keeps the
breaks. A config rule can read the same
weights without the key: `totalItemWeight <= n` and `anyItemWeight <= n`. `0` puts nothing in front of the cascades.

## A chain's head on its first line: `sameLine.chainHeadLift`

An `&&` / `||` / `??` chain whose last operand opens a call or lambda too wide for its own continuation line breaks at
its operator by default (`return k != null` / `&& xs.exists(x ->` / … / `);`). With `"chainHeadLift": true` its earlier
operands stay on the head line with the construct that breaks, in a `return`, an initializer, an assignment and a
condition alike (here at `"maxLineLength": 80`):

```haxe
return k != null && xs.exists(x ->
	x > 0
		&& k.length > x
		&& k.charCodeAt(x) == 32
		&& k.charCodeAt(x) == 33
);
```

The head line must fit and end at the construct's opener, and the chain's closing line must hold closers alone. The
break stays for a last operand that fits its own line, a chain ending past its closer (`xs.filter(…).length == n`), a
last operand that is a parenthesised expression, a block operand whose head does not reach the block flat, and a
chain inside an explicit paren. A condition whose paren opens on its own line (`conditionWrapping`) keeps that paren;
the lift applies inside it. `false` (the default) is off.

## The brace before a head's closing comment: `lineEnds.leftCurlyBeforeHeadComment`

`true` / `false` (the default), not part of haxe-formatter's schema. A line comment between a construct's head and its
`{` pushes the brace onto the next line, whatever `leftCurly` says. With `true` the brace goes back to the head's line
and the comment follows it:

```json
{ "lineEnds": { "leftCurlyBeforeHeadComment": true } }
```

```haxe
if (hasName(source)) // Dynamic TextField
{
	convert(source);
	register(source);
}
```

becomes

```haxe
if (hasName(source)) { // Dynamic TextField
	convert(source);
	register(source);
}
```

It covers `if`, `else`, `for`, `while`, `do`, `try`, `catch` (as statements and as values), `switch (…)` and the
signature of a named function or constructor. An empty body opens onto two lines, the comment on the first. The layout
stays as it is without the key when

- the brace is on a line of its own by config (`leftCurly: both`), or the body loses its braces (`singleStatementBraces`);
- the brace already has a comment behind it;
- the comment is a block comment, or one of several between the head and the brace;
- a value `if` / `else` under `sameLine.expressionIfWithBlocks: true` (`final v = if (a) // c`, `return if (a) // c`, a
  call argument).

An anonymous function, an arrow function and a `switch` without parens are not covered.

## Metadata placed by width: `lineEnds.metadata*: fit`

`fit` is a value of `lineEnds.metadataType`, `metadataFunction`, `metadataVar` and `metadataOther`, not part of
haxe-formatter's schema. It is decided by width and never reads the source layout:

- one simple metadata stays on the declaration's line when the declaration's head fits `wrapping.maxLineLength`, else takes a
  line of its own — and, when `lineEnds.metadataInlineMaxLength` is set, also when the metadata itself is wider than that
  (below). The head ends where the body or the initializer may break: at a var's `=`, before a body
  `sameLine.functionBody: fitLine` may move. A body or initializer that does not fit breaks first, and the metadata stays;
- in a run of several, a long metadata stands on a line of its own and the short ones share a line with their short
  neighbours (above the last long one only while `lineEnds.metadataRunMaxWeight` is unset, below); the last one, when
  short, stays on the declaration's line as one simple metadata does. Each row of short neighbours, a run of short
  metadata only or the ones beside a long metadata, goes one per line when it does not fit; its last stays on the
  declaration's line all the same;
- otherwise — a lone complex metadata, a comment between metadata or after the last one (on its own line or on the
  metadata's, `@:pin('g') // c` included), a `#if` in the run — one per line, as `after`, the comment where the source
  has it.

A conditional modifier region after one simple metadata shares the metadata's line, the declaration staying on the next,
when the region is simple and the joined line fits: a condition of one test (a flag, `!flag`, one comparison, with or without
parentheses), no `#elseif`, one modifier in the `#if` branch, at most one modifier or simple metadata in `#else`, no comment.
Any other region (`#if (sys && !js)`, an `#elseif`, `#if sys extern inline`) puts the metadata on a line of its own and the
region on the next. After several metadata sharing a line the region always takes its own line; a short metadata
alone on its line after a long one is read as one simple metadata. `none` keeps the source's break.

```haxe
@:op(A && B) #if (haxe_ver >= 4.2) extern #else @:extern #end
public inline function and(s:Event):Event {}

@:a
#if (sys && !js) extern #end
function f():Void {}
```

Simple is no argument, or exactly one that weighs no more than a call (the layout weight) and does not span lines: a
literal, a name, a dotted path, a one-line string (interpolated or not), an operator, a parenthesized, cast or postfix
form, or a call of any callee, over such operands (`@:nullSafety(Strict)`, `@:access(pkg.Type)`, `@:xml('action')`,
`@:op(A + B)`, `@:op(-A)`, `@:op((A))`, `@:op(a())`, `@:op(a().b())`, `@:a(f().x + 1)`, `@:describe('$x text')`). Several
arguments are complex, and so is an argument that spans lines whatever it weighs: an object, array or function literal, a
non-empty block (`{…}`, `switch`, `macro {…}`), an `if`, a multi-line string, or an operator, ternary, cast or call
holding one of them. Short is simple weighing no more than an expression, so with no call, and no wider than
`lineEnds.metadataInlineMaxLength` when that is set: a metadata whose argument holds a call (`@:build(m.B.build())`,
`@:op(a())`) is never short, so it never shares a line with another metadata, though alone before its declaration it
rides the declaration's line. With `fit` on all four keys and `metadataInlineMaxLength: 20`:

```haxe
@:build(m.B.build())
@:nullSafety(Strict) abstract class C {
	@:from public static inline function f(v:Int):C {}

	@:nullSafety(Off) @:bindable public var x:Int;

	@SuppressWarnings('checkstyle:InnerAssignment')
	@:op(A -= B) public function sub(b:C):C {}

	@:build(a().b())
	@:a var t:Int;
}
```

Without `metadataInlineMaxLength` every simple metadata without a call is short, whatever its width. A local `var` or
`final` keeps the earlier rule: `@:a @:b var x = 1;` puts `@:a @:b` on a line of its own above the `var`.

### A width limit for metadata on the declaration's line: `lineEnds.metadataInlineMaxLength`

An integer, not part of haxe-formatter's schema. Under `fit` — on all four `metadata*` keys and on a local `var` —
the one simple metadata stays on its declaration's line only when its own written text, the `@` included, is at
most this many characters; a wider one takes a line of its own above the declaration. Each metadata of a run of
several is measured the same way: one within the limit is short, a wider one long. Unset or `0` is no limit; a
local var's row is not measured, and nothing changes for a key that is not `fit`.

```json
{ "lineEnds": { "metadataFunction": "fit", "metadataInlineMaxLength": 20 } }
```

```haxe
@:nullSafety(Strict) function f() {}

@:describe('a sentence in plain words')
function g() {}
```

### A weight limit for the lines `fit` joins: `lineEnds.metadataInlineMaxWeight`

An integer, not part of haxe-formatter's schema. Under `fit` on the four `metadata*` keys, each line a run would join
is weighed: a metadata with no argument, or a literal, a name or a dotted path, weighs 1; one whose argument is an
expression (`keys - 1`) 2; one whose argument holds a call (`a()`) 3; a function whose body is one expression after
its signature, a class member or a module-level one, adds 2 to the line it is on. The layout is computed from the
weights, never read from the source, so a joined and a broken source format alike: a row of short metadata that weighs
more than the limit breaks one metadata per line, and the declaration stays on the line of a lone metadata, or of the
last row, only while the two together weigh no more than the limit. A metadata whose argument holds a call still never
shares a row with another metadata. Unset or `0` is no limit; a local `var` is not weighed, and nothing changes for a
key that is not `fit`.

```json
{ "lineEnds": { "metadataFunction": "fit", "metadataInlineMaxWeight": 5 } }
```

```haxe
@:op(a()) public inline function dispatch():Void dispatchWithFlag(false); // 3 + 2: joined

@:listen(keys - 1) @:listen(keys - 2) // 2 + 2: one row
private function key():Void log.push('key'); // 2 + 2 + 2 over 5: its own line
```

### A weight limit for what the run joins: `lineEnds.metadataRunMaxWeight`

An integer, not part of haxe-formatter's schema. Under `fit` on the four `metadata*` keys, the metadata a run joins to
its declaration's line are weighed as `metadataInlineMaxWeight` weighs them, and only they: what the declaration
carries on its line is not counted. What a run joins is a lone metadata, or the tail of a run after the last metadata
that takes a line of its own (wider than `metadataInlineMaxLength`, complex, or inside a `#if` region); with every
metadata short that is the whole run. A run whose joining part weighs more than the limit goes one metadata per line,
and a lone metadata that does takes a line of its own, whatever the declaration is. The metadata above that tail are
not weighed: they join nothing, so with this key set they go one per line whatever they weigh, short neighbours
included. A run within the limit is placed as `fit` and `metadataInlineMaxWeight` place it, so the two keys combine:
this one caps what joins the declaration, that one each line the run joins. A run holding a comment is not `fit`, so
it is not weighed either. Unset or `0` is no limit; a local `var` is not weighed, and nothing changes for a key that is
not `fit`.

```json
{ "lineEnds": { "metadataType": "fit", "metadataFunction": "fit", "metadataInlineMaxLength": 32, "metadataInlineMaxWeight": 5, "metadataRunMaxWeight": 2 } }
```

```haxe
@:from public static inline function fromInt(v:Int):T return '$v'; // lone 1, line 1 + 2: joined

@:forward(dispose) @:nullSafety abstract A(B) { // tail 2: joined

@:structAccess // tail 3 over 2: one per line
@:include('x')
@:native('ns::x')
extern class X {

@:keep // above the long one: joins nothing, one per line
@:pure
@:access(openfl.events.UncaughtErrorEvents) // wider than 32: its own line
@:nullSafety final class A { // tail 1: joined

#if windows
@:cppFileCode('...') // inside #if: not in the tail
#end
@:nullSafety(Strict) final class X { // tail 1: joined
```

## Metadata as written: `lineEnds.metadata*: none`

`none` adds no break after a metadata, on all four `metadata*` keys and on a local `var`. Metadata written on one line
stays on it; a break the source has between two metadata stays, as one line break (a blank line between them goes);
the line of the declaration follows the source: the last metadata stays glued to it when written so. Metadata inside
a declaration (`var @:a @:b x`, `<@:a T>`) is always joined with a space. With `{ "lineEnds": { "metadataType": "none" } }`
this run is left as it is:

```haxe
@SuppressWarnings("x")
@:forward(a, b)
@:nullSafety(Strict) abstract X(Int) {}
```
