# `hxformat.json` — the values the Haxe writer accepts

The formatter reads the project's `hxformat.json` (discovered by walking up from each
file, `FormatConfigDiscovery`). The **keys** are the fork's; the **accepted values** are
not all of them, and some of the useful ones exist only here. This page is the value
reference: the schema is `HxFormatConfig.hx` and the `format/HxFormat*Section.hx` typedefs
beside it, the ingest is `HaxeFormatConfigLoader`, and a knob's SEMANTICS — what each value
does at its site — is the doc of the field that carries it (`HxModuleWriteOptions` /
`WriteOptions` for the knob, the grammar field carrying the matching `@:fmt(...)` for the
layout). Where a row below says "see its field doc", that doc is the contract and this row
is the index.

**A value the reader does not recognise leaves the option at its previous setting.** No
error, no warning. So the first debugging step for "the key does nothing" is to check the
spelling against the tables below, not to look for the missing feature.

## `wrapping.<class>` — a cascade per delimited-list class

```json
{
  "wrapping": {
    "objectLiteral": {
      "defaultWrap": "ignore",
      "rules": [
        { "conditions": [{ "cond": "itemCount >= n", "value": 3 }], "type": "onePerLine" }
      ]
    }
  }
}
```

The classes (`HxFormatWrappingSection`) — each takes the same rules object:

`arrayWrap`, `mapWrap`, `multiVar`, `casePattern`, `anonType`, `typedefBody`, `methodChain`,
`opBoolChain`, `opAddSubChain`, `opNullCoalChain`, `callParameter`, `objectLiteral`, `conditionWrapping`,
`ternaryExpression`, `functionSignature`, `anonFunctionSignature`,
`metadataCallParameter`, `typeParameter`, `expressionWrapping`, `implementsExtends`.

`opBoolChain` and `opAddSubChain` default to one cascade: a chain that fits stays on one line, and a chain that does
not puts every operator at the head of its own line. A chain inside a `conditionWrapping` paren that broke keeps its
own cascade; haxe-formatter instead repacks such a chain to the condition's fill mode, and hxq deliberately does not.

`opNullCoalChain` governs a `??` chain and is hxq's own key: haxe-formatter never breaks at `??`, so the default is
`noWrap` with no rules and an overflowing operand breaks inside its own brackets. Given the `opBoolChain` rules, an
over-long `return a ?? f(…)` keeps `a` on the `return` line and starts the next line with `?? f(…)`. A string
interpolation keeps the chain flat whatever the cascade says.

`opNullCoalChainMaxWeight` and `opNullCoalChainLightTailMaxWeight` (anyparse extensions, Int, `0` = off) act where that
cascade answers `fillSimpleRuns` (`SimpleRunsLayout`), on the operands' additive layout weights (`exprAdditiveWeight`): the
first caps the summed weight of the operands after the first one that share a continuation line, beside the runs of simple
operands; the second caps the weight of a last line that rides the closing line of the multi-line operand before it
(`}) ?? body`). They are read through the NullCoal ctor's `@:fmt(chainWeights)`, so `opBoolChain` has no such cap.

`casePattern` governs the whole label of a `case`: its `,` and its top-level `|` are gaps of one chain, so a fill packs
across both and the location places both (`defaultLocation: beforeLast` opens a line with `| b` or `, b`). The cascade
counts every operand. `|` inside delimiters (`Foo(a | b)`, `(a | b)`) belongs to that operand, and a guard wraps on its
own. Every operand continues the label, the first included, so an operand breaking inside itself sits one unit past
that continuation, the same on a `,` list and on a `|` label.

A block naming `defaultWrap` replaces the built-in rules, as `opBoolChain` does, except `keep` and `ignore`, which name
no layout here: the built-in rules stay beside them and `|` stays inside its element. The list layout also stands, `|`
inside its element and no location, when the cascade names an `additionalIndent` or `defaultAdditionalIndent`, when an
operand opens on its own line (`lineEnds.leftCurly: before` on an object pattern), and when a line comment ends an
operand.

`onePerLine` opens every label, a single-operand one included (`case`, then `_`, then `:`): the operands sit one unit in
and `:` stands alone at the `case` indent. `onePerLineAfterFirst` and the fill modes keep `:` on the last operand.

`mapWrap` governs a MAP literal — a bracket list whose FIRST element is a `=>` arrow
(`[k => v, …]`) — and `arrayWrap` governs an ordinary array literal, matching the fork's
split between `mapLiteralWrapping` and `arrayLiteralWrapping`. A COMPREHENSION
(`[for (x in xs) …]`) is NOT a map however it is spelled — upstream routes that bracket
kind to `arrayLiteralWrapping` alongside plain arrays, so `arrayWrap` governs it here too
(subject to `sameLine.comprehensionFor`, which can pre-empt the cascade).
hxq asks the same question its
`whitespace.bracketConfig` padding asks, so a list cannot be a map to one knob and an
array to the other. Both cascades default to the same rules, so a config that sets only
one of them is where the difference shows.

Alongside them, on `wrapping` itself: `maxLineLength` (Int), `arrayMatrixWrap` (String),
`trailingComma`, `comprehensionCuddledOpen` (Bool), `methodChainCuddledLinks` (Bool),
`soleItemCuddledBrackets` (Bool), `soleObjectCuddledBrackets` (Bool), `ternaryCuddledBraces` (Bool).

`arrayMatrixCollapse` (a rule set shaped like `arrayWrap`) decides a GRID array literal — rows of two or more
cells in the source, as `arrayMatrixWrap` aligns them. No other list reads its source line breaks; a grid keeps its
rows under every list policy unless this cascade answers `noWrap` and the one line fits. The default answers
`noWrap` for at most six cells of at most sixteen columns each, none broken over lines or holding a nested literal.

`trailingComma` is an anyparse extension with two values: `"remove"` (the default when the key is
absent) drops the trailing `,` of every array, object literal and argument list, flat or multiline, and
`"keep"` lets a source trailing `,` survive, and the `trailingCommas.*Default` keys add one, in a list broken over lines, one item per line or
packed to fill them (a list left on one line, or a sole argument sharing the open delimiter's line, drops a source `,` and gets none added, so a list one pass broke and the next glues writes the same; a function parameter list's trailing `,` is dropped under both values). A config that
sets `trailingCommas.arrayLiteralDefault`, `callArgumentDefault` or `objectLiteralDefault` to `"yes"` and says
nothing about `wrapping.trailingComma` loads as `"keep"`, so the comma it asks for is added; an explicit
`"remove"` outranks every add-knob.

All five cuddle keys are **anyparse extensions** — the fork has no such concept, so their
shapes were derived here, not copied — and each is documented on its `WriteOptions` field:
`ternaryCuddledBraces` (a broken ternary's `:` and the else branch's opening delimiter ride
the then branch's own closing line, `} : {`, only when the then branch has a closing line to
ride and the glue would not cost lines; the width guard reads the ternary's real trailing
width off the render stack through `Doc.IfArrowContinuationFitsWithRest`),
`comprehensionCuddledOpen` (a comprehension that is the sole item of its brackets keeps
`[ for (head)` on the open line whenever the head fits, with the body one level down and
the `]` on its own line), `methodChainCuddledLinks`, `soleItemCuddledBrackets` and `soleObjectCuddledBrackets`
(`HxFormatWrappingSection`'s doc says what each recognises). All default `false`.

`ternaryMultilineBranch` is the FORK's key (FX-1b), with its spellings: `"break"` puts a
ternary's `?` and `:` on lines of their own when a branch holds a multi-line block
(`cond ? macro {…} : …`, `cond ? run(function() {…}) : …`); `"inline"` keeps
`cond ? macro {` on the condition's line while that line fits and lets `ternaryExpression`
break it otherwise. A block is a statement block, a function body, a `switch` or `macro class`
body, anywhere in either branch; an object or array literal is not one (a block inside it is),
and the brace or bracket group a branch OPENS with is skipped (`cond ? a : {…}`). That set is
the fork's `hasMultilineBlockBranch`, so the two tools agree under either value. The defaults
differ by decision: hxq's is `break` (the layout it always wrote), the fork's `inline`. A
ternary whose only multi-line content is a literal is not acted on, and hxq still breaks one
whose then-branch is a call wrapping a multi-line literal (`cond ? f({…}) : x`), where the fork
keeps it glued under either value.

`ternarySimpleBranches` and `ternarySimpleHead` are **anyparse extensions**, `"break"` (the
default) or `"oneLine"`, read off the branch nodes by the generated layout weight (the grammar predicates `exprIsAtom`
/ `ternaryHeadIsPlain`): the first joins `? a : b` on one continuation line of a broken ternary whose
branches are plain operands; the second keeps a plain `cond ? a` on the line a multi-line else
call or `new` opens. `ternarySimpleBranchesMaxWeight` (an anyparse extension too, `0` by default)
replaces the first one's plain-operand test with a cap on the branches' summed additive layout weights
(`HxLayoutWeight`, `exprAdditiveWeight`: an operator, a literal and a non-plain index add up what they hold).
`ternaryLightThenMaxWeight` (an anyparse extension, `0` = off) also joins a then branch weighing no more than it with an else
branch of any weight that is not itself a ternary (`ternaryBranchIsNestedTernary`). `objectLiteralMaxWeight` (anyparse-only Int, `0` = off) puts the rule `totalItemWeight <= n` and
fits -> `noWrap` ahead of the object and array literal cascades. `docs/guide/formatting.md` gives the shapes.

A rules object holds `defaultWrap`, `defaultLocation`, `defaultAdditionalIndent` (Int),
`rules` (an array of `{type, location, conditions}`) and `itemsAfterCloseParenOnly` (Bool,
`methodChain` only — see its doc for why it is opt-in). **`defaultWrap` alone is a no-op**
unless the object also carries `"rules": []`: without it the built-in cascade's rules stay
in force and win over the default. That trap has its own memory entry and is the second
most common way a wrapping section reads as unwired.

### `defaultWrap` / `rules[].type`

| value | layout |
|---|---|
| `noWrap` | items stay on one line |
| `onePerLine` | every item on its own indented line, first included |
| `onePerLineAfterFirst` | first item inline with the open delimiter, the rest one per line |
| `fillLine` | greedy packing to the line budget, no leading break |
| `fillLineWithLeadingBreak` | the same with a break before the first item |
| `keep` | preserve the source's per-item newline pattern (the fork's `keep`) |
| `ignore` | **anyparse extension** — drop the source newlines and let width decide |
| `packedOrOnePerLine` | **anyparse extension** — leading break, then all items on one continuation line if they fit, else one each |
| `fillSimpleRuns` | **anyparse extension**, operator chains only — runs of simple operands fill their lines, any other operand takes its own |

Every value also accepts its capitalised spelling (`OnePerLine`, `FillLine`, …).

`ignore` is the one that answers "how do I get a canonical layout?": for an array or a map
literal it is the **only** mode that COLLAPSES a list the source broke — every other mode
either preserves the source form or only breaks a long one. An object literal and an
anonymous type read no source breaks under any mode, so `onePerLine` or `fillLine` collapses
a source-broken one the cascade leaves flat as well. With `objectLiteral` at `defaultWrap: "ignore"` plus an
`itemCount >= n` rule, a source-broken `{x: 1, y: 2}` collapses to one line, and a
source-flat three-item literal breaks one-per-line. It is the default of `objectLiteral`,
`arrayWrap`, `mapWrap` and `anonType`; the fork's `WrappingType` has no `ignore`, so a list a
fixture leaves at those defaults lays out by the rules, whatever its source breaks.

### `rules[].conditions[].cond`

The exact spellings. A condition whose name contains `n` reads `value` as that threshold;
the five that do not — `exceedsMaxLineLength`, `hasMultilineItems`, `equalItemLengths`,
`hasContainerItems`, `hasMultilineLambdaItems` —
read it as a POLARITY, `1` for "the signal holds" and `0` for "it does not". An omitted
`value` reads as `1`.

| `cond` | true when |
|---|---|
| `itemCount <= n` | the list has at most `n` items |
| `itemCount >= n` | at least `n` items |
| `anyItemLength >= n` | the WIDEST item renders at least `n` chars wide |
| `anyItemLength <= n` | the NARROWEST item is at most `n` chars |
| `allItemLengths <= n` | every item is at most `n` chars (the fork's spelling; `allItemLengths < n` is an older hxq alias for the same test) |
| `allItemLengths >= n` | every item is at least `n` chars |
| `equalItemLengths` | `value: 1` — every item measures the same; `value: 0` — some two differ |
| `totalItemLength >= n` | the items together are at least `n` chars |
| `totalItemLength <= n` | at most `n` chars |
| `exceedsMaxLineLength` | the flat form would pass `maxLineLength` |
| `lineLength >= n` | the line already reaches `n` chars at the open delimiter |
| `hasMultilineItems` | some item is itself multi-line |
| `complexItemCount >= n` | at least `n` items are "complex" — see below the table |
| `hasContainerItems` | some item is an object / array literal — see below the table |
| `hasMultilineLambdaItems` | some MULTI-LINE item is a function literal — see below the table |
| `typeParamItemCount >= n` | at least `n` items declare a type with type parameters — see below the table |
| `longFormItemCount >= n` | at least `n` fields of an anonymous type are declared with `var` / `final` — see below the table |
| `anyItemWeight >= n` / `anyItemWeight <= n` | some item has a layout weight of at least / at most `n` — see below the table |
| `totalItemWeight >= n` / `totalItemWeight <= n` | the items' layout weights sum to at least / at most `n` — see below the table |
| `moduleOnlyTypedefs` | `value: 1` — every top-level declaration of the module is a typedef; `value: 0` — some is not — see below the table |

Item width is per-construct. For a delimited list (`arrayWrap`, `mapWrap`, `objectLiteral`,
`callParameter`, `anonType`, …) it includes the separator and the space after it for every
item but the last, which is why `equalItemLengths` still holds for a list whose last item
is one separator shorter. The chain classes (`methodChain`, `opBoolChain`, `opAddSubChain`, `opNullCoalChain`)
measure differently and say so in `WrapItemMeasure`'s own doc — a method chain has no
separator at all, and a binary chain compares `equalItemLengths` on the bare operands.

**`complexItemCount >= n` counts SEMANTICALLY, and only in three classes.** An item is complex
when it is a call or a `new`, or an object / array literal carrying a call or `new` anywhere in
its subtree. Nothing else counts — a lambda does not, and neither does a container with no call
in it, so `[{x: 1}, {x: 2}]` counts zero. The classification is supplied by the grammar at three
sites only (array literal elements, call arguments, `new` arguments), so the condition can be
non-zero for `arrayWrap`, `mapWrap` and `callParameter` and is inert — always false — in every
other wrap class. It is deliberately not a width proxy: the same `arrayWrap` cascade also governs
array PATTERNS in `case` arms and switch-subject arrays, which an `anyItemLength >= n` rule would
mangle and this counter cannot reach.

**`hasContainerItems` reads the other half of the same classification.** It holds when at least
one item is an object or array literal, whether or not a call sits inside it — so it is true for
both `{x: 1, y: 2}` and `{x: f()}`, and false for a call, a lambda, an identifier or a literal.
The two conditions ask different questions: `complexItemCount` asks whether an item carries work,
this asks whether an item is a brace construct. It is supplied at the same three sites and is
inert everywhere else. Its motivating use is `callParameter`: an argument list that mixes a
container with a multi-line argument cannot start that argument on the call line and stay
readable, and a bare `{ UUID: uuid, DeviceTypeId: id }` — complex-count zero — is exactly the case
`complexItemCount >= 1` misses:

```json
"callParameter": { "defaultWrap": "fillLineWithLeadingBreak", "rules": [
  { "conditions": [ { "cond": "itemCount >= n", "value": 2 }, { "cond": "hasMultilineLambdaItems", "value": 1 },
                    { "cond": "complexItemCount >= n", "value": 1 } ], "type": "onePerLine" },
  { "conditions": [ { "cond": "itemCount >= n", "value": 2 }, { "cond": "hasMultilineLambdaItems", "value": 1 },
                    { "cond": "hasContainerItems", "value": 1 } ], "type": "onePerLine" }
] }
```

Two gates in that pair are not decoration. `itemCount >= 2` keeps a lone callback glued —
without it `api.load(profile -> { … })` puts its own single argument on a separate line one
indent deeper. And the multi-line half MUST be the lambda-specific condition: written as the
plain `hasMultilineItems` it also fires when the multi-line element is the COLLECTION, which
sends `new Row([` … `], w, h)` one-argument-per-line and takes the bracket off the head —
on a real tree that spelling touches several times as many files as the correct one.
There is no `containerItemCount >= n` — no cascade has needed to count them.

**`hasMultilineLambdaItems` crosses the kinds array with the rendered items.** It holds when at
least one element is a function literal — an arrow lambda in any spelling, or an anonymous
`function` — AND that element renders multi-line. Neither half answers alone: the kind alone
matches a one-line lambda, and `hasMultilineItems` alone cannot say WHICH element breaks, which
is the whole distinction above.

**`typeParamItemCount >= n` counts the items whose declared TYPE carries type parameters** — a
`<…>` argument list anywhere in it: `a:Array<Int>`, `b:Null<String>` (`Null` counts like any other),
`f:Int->Array<Int>`, `c:{ m:Map<K, V> }` through the nested anonymous type, `>Base<T>`. A function type
without one (`Int->Void`) counts zero, and so does a `#if` group of items; a default value or an
initializer is not a type and is never read. The count is supplied for the fields of an anonymous
type (`anonType`) and for function and enum-constructor parameters (`functionSignature`); everywhere
else it is zero, so the condition is inert. "Four fields fit on one line, three when one of them is
generic" for `typedef` bodies only is two rules of `typedefBody`, the cascade a typedef's own body
reads (inline anonymous types in parameters, fields and returns stay on `anonType`; without the key
`typedefBody` is a copy of `anonType`):

```json
"typedefBody": { "defaultWrap": "noWrap", "rules": [
  { "conditions": [ { "cond": "itemCount >= n", "value": 5 } ], "type": "onePerLine" },
  { "conditions": [ { "cond": "itemCount >= n", "value": 4 }, { "cond": "typeParamItemCount >= n", "value": 1 } ],
    "type": "onePerLine" }
] }
```

**`longFormItemCount >= n` counts the fields declared in the long form** — `var a:Int;` and `final a:Int;`, with or
without the `?` of an optional one and with or without field metadata. A short-form field (`a:Int`, `?a:Int`), a `function`
field, a `> Base` extension and a `#if` group count zero. The count is supplied for the fields of an anonymous type
(`anonType`, and `typedefBody` for a typedef's own body); everywhere else it is zero, so the condition is inert. "A
long-form record keeps at most three fields on one line" is one rule in both knobs, ahead of the fit rules:

```json
{ "conditions": [ { "cond": "itemCount >= n", "value": 4 }, { "cond": "longFormItemCount >= n", "value": 1 } ],
  "type": "onePerLine" }
```

**`anyItemWeight` and `totalItemWeight` read the layout weight of each item**, the grammar's own scale: `1` a name, a
literal or a field or index chain of them; `2` an expression over those with no call (`b + 1`); `3` a call or `new`
anywhere inside; `9` a part that never joins a line (a nested ternary, a non-empty block, a `#if` group of object fields).
An item weighs the heaviest of its parts, and an object literal's field weighs its value. `anyItemWeight` asks whether
SOME item is at least / at most `n`; `totalItemWeight` sums the items. The weights are supplied for call and `new`
arguments (`callParameter`), array literal elements (`arrayWrap`, `mapWrap`), object literal fields (`objectLiteral`)
and the fields of an anonymous type (`anonType`, `typedefBody`), never for a `case` pattern and never for the arguments of a call that is a segment of a method chain of two or more
calls (`obj.call(a, g(b)).next(c, d)`: the chain writes those, and like `complexItemCount` they get no item facts).
Everywhere else the list is not weighed, and there EVERY weight condition is false — `<=`
ones included, so an unweighed list never reads as weighing zero. "An object literal keeps its line only while its
values are light" is one rule over a `onePerLine` default:

```json
"objectLiteral": { "defaultWrap": "onePerLine", "rules": [
  { "conditions": [ { "cond": "totalItemWeight <= n", "value": 4 } ], "type": "noWrap" }
] }
```

A field of an anonymous type weighs its TYPE, on an additive scale: a named type `1` plus what each type parameter
weighs (`Int` 1, `Array<Int>` 2, `Array<Array<Int>>` and `Map<String, Int>` 3), a function type (`Int->Void`,
`(Int) -> Void`), an intersection and a nested anonymous type `1` plus each part or field, a `function` field `1` plus
its parameters and return type, a `> Base` extension `1` plus its parameters, and a `#if` group of fields `9`. A
field's metadata counts only when it outweighs the type, and no item weighs above `9`. "A typedef whose fields are
heavy takes one per line" is one rule ahead of the count rules; `6` splits `{ final actions:Array<Array<X>>; final
manager:ReadOnlyArray<Array<X>>; final object:X; }` (3 + 3 + 1) and keeps `{ final x:Int; final y:Int; final z:Int; }`
(1 + 1 + 1); plain fields sum to their count, so the count rules alone decide them:

```json
"typedefBody": { "defaultWrap": "noWrap", "rules": [
  { "conditions": [ { "cond": "totalItemWeight >= n", "value": 6 } ], "type": "onePerLine" },
  { "conditions": [ { "cond": "itemCount >= n", "value": 5 } ], "type": "onePerLine" }
] }
```

**`moduleOnlyTypedefs` is a fact about the module, not a measure of the list.** It holds when every top-level
declaration of the file is a `typedef`; `package`, `import`, `using` lines and comments do not count, and a `#if`
region counts by every one of its arms. A class, enum, abstract, interface, function or variable anywhere in the
module makes it fail. It is read for the fields of an anonymous type (`anonType`, `typedefBody`) and is `false`
for every other list, so the condition is inert there. A file that holds only typedefs can expand them whatever
their width, while a typedef in a module that also declares a class keeps the fit rules:

```json
"typedefBody": { "defaultWrap": "noWrap", "rules": [
  { "conditions": [ { "cond": "moduleOnlyTypedefs", "value": 1 }, { "cond": "itemCount >= n", "value": 2 } ],
    "type": "onePerLine" }
] }
```

A `> Base` extension counts as an item, so `{ > Base, x:Int }` expands and `{ x:Int }` stays on one line. Without
the rule nothing moves.

**`containerItemWrap` is a cascade nested in a list's own rules object.** It answers one question for
each element that is a call-bearing object / array literal (the `complexItemCount` half of the
classification), and only when a fill mode (`fillLine`, `fillLineWithLeadingBreak`) breaks the list:
does that element take a line of its own? `onePerLine` says yes, any other mode lets it fill with its
neighbours. Its conditions are measured over the LITERAL: `itemCount` and `complexItemCount` count its
own items, `hasContainerItems` asks whether one of them is itself a literal, and every width condition
(`totalItemLength`, `anyItemLength`, …) reads the literal's whole flat width — the list holds the
literal's rendered form, not its items'. `exceedsMaxLineLength` and `lineLength >= n` always read as not firing there. The
built-in `callParameter` carries one — `onePerLine`, unless the literal has at most three items, no
nested literal and is at most 60 characters wide:

```json
"callParameter": { "containerItemWrap": { "defaultWrap": "onePerLine", "rules": [
  { "conditions": [ { "cond": "itemCount <= n", "value": 3 }, { "cond": "hasContainerItems", "value": 0 },
                    { "cond": "totalItemLength <= n", "value": 60 } ], "type": "fillLine" }
] } }
```

A rules object that does not name the key keeps the built-in nested cascade; one that names it reads
over the built-in one like any section (`"rules": []` sends every such literal to its own line). A
list with no built-in nested cascade (`arrayWrap`, …) gives every such element its own line unless a
block names one.

Capitalised enum spellings (`ItemCountLargerThan`, `ExceedsMaxLineLength`, …) are accepted
too — including the fork's `HasMultiLineItems`, whose capital `L` differs from hxq's own
`HasMultilineItems`. All conditions of one rule must hold; the first matching rule wins,
else `defaultWrap`.

**`lineLength <= n` is the one fork-shipped condition spelling hxq does NOT implement** —
answering it needs the renderer's column probe inverted. A rule naming it is dropped whole.
The same is true of the wrap TYPE `equalNumber`, which upstream declares and then does
nothing with (its own `applyRule` arm is empty, so the rule matches and no wrapping is
applied); hxq drops the rule instead, which lets a LATER rule match — a divergence only a
config that names `equalNumber` can see.

Every drop is named on stderr when the config is read, so a condition or type hxq cannot
answer says so rather than quietly removing your rule.

### `rules[].location` / `defaultLocation`

`beforeLast` or `afterLast` — which side of the separator the break falls on.

## `sameLine.*` — the key list

`HxFormatSameLineSection` (`src/anyparse/grammar/haxe/format/HxFormatSameLineSection.hx`)
declares the keys, and every one of them is read unconditionally by
`HaxeFormatConfigLoader.applySameLine` / `applySameLineBodies` / `applyExpressionIfFanout`
(`if (section.<key> != null) opt.<key> = …`), so none is a dead field the loader silently
drops. The table gives each key's kind, compiled default and governed site; a key whose
row says "see its field doc" has its full contract on the `HxModuleWriteOptions` or
`HxFormatSameLineSection` field of that name.

**`Default` is the COMPILED baseline — `HaxeFormat.instance.defaultWriteOptions`,
what a bare file with no discoverable `hxformat.json` gets.** Six keys
(`ifBody`/`elseBody`/`forBody`/`whileBody`/`doWhileBody`/`caseBody`) are
RE-BASELINED to the fork's own declared default the moment ANY `hxformat.json`
is loaded — before individual JSON keys are applied — because anyparse's
compiled default for these six is `Keep` (a "no config at all" dogfood
preference) while upstream haxe-formatter's own schema declares `Next` for
all six (`HaxeFormatConfigLoader.loadHxFormatJson`, the `ω-D6`/`ω-D7`
re-baseline block, unconditional and outside the `cfg.sameLine != null`
guard). So `caseBody`'s row below is accurate on a scratch file with no
project config, and the do-while section further down (`whose default
`Next` already puts the body on its own line`) is accurate for the
overwhelmingly common case — a real project that HAS an `hxformat.json`,
even one that never mentions these six keys. The `Kind`/`Default` columns
give the compiled value; the `Governs` column notes the re-baseline where it
applies.

| Key | Kind | Default | Governs |
|---|---|---|---|
| `ifElse` | same/next/keep | `same` | `else` placement after a statement-`if`'s closing `}` |
| `tryCatch` | same/next/keep | `same` | `catch` placement after a `try` block's `}` |
| `doWhile` | same/next/keep | `same` | closing `while (…)` placement after a `do … while` body's `}` |
| `expressionTry` | same/next/keep | `same` | separator between an expression-position `try`'s body and each `catch` (`var x = try foo() catch (_:Any) null;`); independent of `tryCatch`, which is the statement form |
| `ifBody` | same/next/fitLine/keep | `keep` (bare) / `next` (any config loaded) | statement-`if` then-body placement (non-block bodies only); re-baselined, see the note above the table |
| `elseBody` | same/next/fitLine/keep | `keep` (bare) / `next` (any config loaded) | statement-`if` else-body placement (a non-`if` else; `elseIf` governs a nested `if`, `elseSwitch` a nested `switch`); re-baselined |
| `forBody` | same/next/fitLine/keep | `keep` (bare) / `next` (any config loaded) | statement-`for` body placement; re-baselined |
| `whileBody` | same/next/fitLine/keep | `keep` (bare) / `next` (any config loaded) | statement-`while` body placement; re-baselined |
| `doWhileBody` | same/next/fitLine/keep | `keep` (bare) / `next` (any config loaded) | `do <body> while (…);` body placement (maps to the runtime `doBody` field); re-baselined |
| `returnBody` | same/next/fitLine/keep | `fitLine` | separator between `return` and its value |
| `returnBodySingleLine` | same/next/fitLine/keep | `fitLine` | refines `returnBody` for return values that are NOT a control-flow/block construct (`if`/`for`/`while`/`switch`/`try`/`{…}` keep using `returnBody`) — wired via `@:fmt(bodyPolicySingleLine('returnBodySingleLine', …))` on `HxStatement.ReturnStmt` |
| `catchBody` | same/next/fitLine/keep | `next` | separator between a `catch (name:Type)` header's `)` and its body |
| `tryBody` | same/next/fitLine/keep | `next` | separator between `try` and its body (`HxTryCatchStmt.body`), orthogonal to `whitespace.tryPolicy` (the `try{` vs `try {` inline gap); NOT re-baselined (outside the `ω-D6`/`ω-D7` block), so `next` holds whether or not a config is loaded, unless a project's own `hxformat.json` sets `"tryBody": "same"` as an explicit override |
| `caseBody` | same/next/fitLine/keep | `keep` (bare) / `next` (any config loaded) | statement-switch single-stmt case-body placement (`HxCaseBranch.body` / `HxDefaultBranch.stmts`); `fitLine` measures the whole `case <patterns>: <body>` against `lineWidth`; re-baselined, see the note above the table |
| `expressionCase` | same/next/fitLine/keep | `keep` | same shape, selected instead of `caseBody` for an expression-position switch (`var x = switch … { case Y: 1; }`) — dispatch is on `opt._inExprPosition`, not an OR of the two keys (see the position trap below) |
| `caseSiblings` | off/anyBreak | `off` | do the `fitLine` case bodies of one switch share one decision: `anyBreak` moves every sibling below its label when any branch sits below its own, by width or by shape, except a branch held there by a comment, which does not lead even when it is also too wide; `off` decides each branch alone. Owner `anyparse.format.SiblingShare`; a hxq extension, not a haxe-formatter key |
| `conditionalSiblings` | off/anyBreak | `anyBreak` | do the branches of one `#if` region share one break decision: `anyBreak` puts every branch of a region on lines of its own when any branch breaks, by shape or by width; `off` lets each branch decide alone, so a one-element branch keeps its source line beside `#if`. Same values as `caseSiblings`; a hxq extension, not a haxe-formatter key |
| `functionBody` | same/next/fitLine/keep | `next` | separator between a function declaration's `()` and a single-expression body (`function f() trace("hi");`); `BlockBody` and the `;`-only `NoBody` are unaffected |
| `anonFunctionBody` | same/next/fitLine/keep | `same` | expression-position sibling of `functionBody`, for `HxFnExpr.body`'s `ExprBody` branch (e.g. `function() trace(i)`) |
| `untypedBody` | same/next/fitLine/keep | `same` | parent→`untyped` separator at `HxFnBody.UntypedBlockBody` (`function f():T untyped { … }`); the statement form `HxStatement.UntypedBlockStmt` (incl. `try untyped { … }`) deliberately does not read this knob — stacking it with parent body-policy / block-stmt separators would double a gap |
| `expressionIf` | same/next/fitLine/keep | n/a — no single default, see Governs | body placement for the expression-position counterparts of `if`/`for`/`while` (array comprehensions and any value-position `if`/`for`/`while`). One JSON key fans into three runtime knobs (`expressionIfBody` / `expressionElseBody` / `expressionForBody`); ABSENT, each of the three keeps its OWN compiled default — `same` / `same` / `keep`, not a uniform value (not re-baselined the way `ifBody`'s sextet is — `expressionIfBody`/`expressionElseBody`/`expressionForBody` are outside the `ω-D6`/`ω-D7` block). PRESENT, `keep`/`same` propagate to all three; `next`/`fitLine` propagate only to the if/else pair, never to `expressionForBody` (a `for` or `while` has no `else` sibling, so the arrow-body/comprehension-filter fallback that `next`/`fitLine` would otherwise break stays intact) — `comprehensionFor` is the way to set the `for`/`while` case specifically, and it is read AFTER this fanout so it always wins |
| `comprehensionFor` | same/next/fitLine/keep | absent → `keep` | the SPECIFIC override of `expressionForBody`, read after the `expressionIf` fanout — see its own section below |
| `elseIf` | same/next | `same` | keyword placement for a nested `if` inside an `else` (`else if (…)` inline vs. `else` alone then `if` one indent deeper); overrides `elseBody` for the `IfStmt` ctor |
| `elseSwitch` | same/next/keep | `keep` | keyword placement for a nested `switch` inside an `else`, the `elseIf` twin for the other keyword-headed branch — see "Three keys with a position trap" below and its field doc |
| `fitLineIfWithElse` | bool | `false` | a value-`if` (`expressionIf: fitLine`) with an `else`: `false` moves its then-branch off the head, `true` keeps `fitLine`. A statement `if` ignores it: an `if` with an `else` and a brace-less branch is always a ladder, each brace-less body on its own line |
| `fitLineBodyGlue` | bool | `false` | when a `fitLine` construct body (`if`/`for`/`while`) does not fit the header line AND the next line would not rescue it either (its flat width still exceeds the continuation indent), stay glued to the header and break inside the body instead of moving down a line and an indent step; also reaches an arrow-lambda body that is itself a parenthesised expression. Neither this knob nor `fitLine` itself decides whether a body parked inside a LAMBDA item is counted in the enclosing line's width — that is a separate mechanism, see "A `fitLine` body parked inside a lambda item" below |
| `loopBodyIfElseNext` | bool | `true` | see the dedicated section below and its field doc |
| `conditionalExprFit` | bool | `false` | break an expression-scope `#if … #end` region at its directive seams, the way an `if`/`else if`/`else` chain breaks, when the glued form does not fit the line; off (default) keeps the layout purely source-driven |
| `ifElseSemicolonNextLine` | bool | **`true`** | when the statement-`if` then-branch is a bare (non-block) statement ending in `;` and the branch carries an `else`, put that `else` on the next line instead of gluing it after the `;` (`if (c) foo();` / `else bar();` rather than `if (c) foo(); else bar();`). Consumed by `WriterFieldSepLowering` through the `@:fmt(semicolonNextLineElse)` flag on `HxIfStmt.elseBody`. Trivia-mode only: the plain (Fast) writer canonicalises `;` presence, so this knob is inert there and the flag-based separator is used instead; it also never fires in expression position (`opt._inExprPosition`), which is `sameLineExpressionElse`'s job. Note the default is `true`, unlike every other bare-Bool `sameLine` knob in this table, which default `false` |
| `expressionIfWithBlocks` | bool | `false` | collapses a `BlockExpr` branch body's CONTENTS onto one line regardless of width (`{ … }` survives, its interior flattens); glues nothing and never moves `else` — see the closing paragraph of the `expressionIfWithBrackets` section below for the distinction |
| `expressionIfWithBrackets` | bool | `false` | see the dedicated section below |
| `expressionIfArrowBodyReflow` | bool | `false` | when `true`, a value-`if`/`else` chain that is the direct body of an arrow lambda becomes one width-decided unit — flat when it fits, one branch per line (each value glued to its own condition) when it does not — instead of each branch following the `expressionIf` policy independently. Reach extends slightly beyond the immediate arrow body: a `cast(…, T)` operand, an `untyped`/`@:meta` prefix, and an enclosing value-`if`'s condition also re-flow. A comment anywhere on the chain's `else`-spine refuses the reflow whole |
| `expressionIfFit` | bool | `false` | the non-arrow sibling of `expressionIfArrowBodyReflow`: fit-decides EVERY value-`if`/`else if` chain (initializer, `return`, call argument, …), not only one in an arrow body — flat on one line when it fits, otherwise the exact `expressionIfBody`/`expressionElseBody` layout. An arrow body under both knobs keeps the arrow-specific shape (that gate is checked first) |
| `expressionIfFitMaxBranches` | int | `0` (no cap) | largest number of value branches an `expressionIfFit` chain may hold and still collapse onto one line (`if (c) a else b` is 2, `if (c) a else if (d) b else e` is 3); a chain over the cap keeps the exact policy layout. Inert while `expressionIfFit` is off |
| `expressionIfFitMaxValueWidth` | int | `0` (no cap) | widest a single value of an `expressionIfFit` chain may render on one line (each branch and the final `else`) and still let the chain collapse; one wider value, or a value that cannot render flat (a block), keeps the whole chain on the policy layout. The "simple chain" gate: literals, names, field paths and short calls are narrow, collections, lambdas and nested chains wide. Inert while `expressionIfFit` is off |
| `ternaryTailBlockMaxThenLength` | int | `0` (off) | widest then branch that lets a ternary keep `cond ? then : f(a -> {` on one line when its else branch ends in a non-empty block, object or array literal (a lambda body, the last argument of a call ending in one) with no block ahead of it: the block breaks, the ternary does not. The hug needs the head line to fit and end at the block's opener, and the else branch to close on a line led by the block's `}` or `]` at its own indent; the block must break on its own (a body, or a literal under a `onePerLine` / `itemCount` rule) — a bare else literal that breaks only by width hugs where it fits flat neither after the joined head nor on its own `: ` line, and keeps the ladder where it fits on that line; otherwise the `?` / `:` ladder stays. Only the else branch is asked. Read through the Ternary ctor's `@:fmt(tailBlockHug)` |
| `ternaryTailGlueMaxLength` | int | `0` (off) | widest `? a : b` that rides the closing line of a ternary condition breaking only inside the call, lambda or literal it ends in (`ok && xs.exists(x ->` … `) ? v : null`): each branch a literal, an identifier or a one-step field, the ternary not nested in another, the construct multi-line anyway (an `&&` / `\|\|` condition's last operand too wide for its own line), the head line fitting and ending at the opener, the closing line fitting. An `&&` / `\|\|` condition keeps its earlier operands flat on the head line. Otherwise the `?` / `:` ladder stays. Read through the Ternary ctor's `@:fmt(closerTailGlue)` |
| `ternaryBlockBranches` | `none` / `close` / `full` | `none` | how a ternary whose two branches are both multi-line blocks or object literals (non-empty, each broken on its own) joins them: `none` keeps `?` and `:` each on a line of its own; `close` writes the seam as `} : {` on the then branch's closing line, the `? {` line unchanged; `full` also keeps `cond ? {` on the condition's line while that line fits (a line ending at the limit fits), the bodies one level under the statement as an `if`/`else` writes them, and falls back to `close` when it does not or when the condition itself is multi-line. The seam needs `wrapping.ternaryExpression` at `beforeLast` (`?` / `:` leading their lines): under any other location `close` and `full`'s fallback keep that location's own shape (`cond ?` / `{` … `} :` / `{` for `afterLast`), `full`'s hug still applies. A value, call, array or nested-ternary branch keeps the ladder (the nested ternary joins its own block branches). Takes precedence over `wrapping.ternaryCuddledBraces` on these ternaries (`none` leaves the cuddle its own output); `wrapping.ternaryMultilineBranch` never acts on them (it skips the group a branch opens with) and `ternaryTailGlueMaxLength` / `ternaryTailBlockMaxThenLength` need a flat branch, so neither meets this key. Read through the Ternary ctor's `@:fmt(blockBranchGlue)` |
| `chainHeadLift` | bool | `false` (off) | an `&&` / `\|\|` / `??` chain whose last operand opens a call or lambda too wide for its own continuation line keeps its earlier operands on the head line (`k != null && xs.exists(x ->`), in any host: the head line fitting and ending at the opener, the closing line holding closers alone, the last operand not a bare paren, the chain not inside an explicit paren. Read through the And / Or / NullCoal ctors' `@:fmt(chainHeadLift)` |
| `elseIfCommentReflow` | bool | `false` | when `true`, an `else if` whose nested `if` carries exactly one interposed `//` line comment glues as usual (`} else if (b) {`) and re-emits that comment at the end of the nested `if`'s head line, instead of the three-line layout (`else` alone, the comment and the nested `if` one indent deeper). Refuses (layout unchanged) for a block comment, more than one comment, a comment cuddled to `else` itself, a nested `if` head that already carries its own trailing `//`, an empty then-body, or any body shape offering no provable head-line anchor. Statement position only (`HxIfStmt.elseBody`); `elseBody: "keep"` also disables it |

**Unlike the `wrapping.*` cascades, a `sameLine.*` value must be spelled in the exact
lowercase-camelCase the schema declares — `"Same"` / `"FitLine"` / `"Keep"` are each a
DIFFERENT string from `"same"` / `"fitLine"` / `"keep"` to Haxe's enum-abstract-from-string
equality, so a capitalised spelling here is not silently ignored, it is a hard parse
failure: `apq fmt` exits 1 with `invalid HxFormat<…>Policy value: "Same"` and leaves the
file unformatted** — every `sameLine.*` value type does this, since all three enum
abstracts behind it declare only the lowercase spellings. This is the opposite of the
`wrapping.*` cascades' `defaultWrap`/`rules[].type`, which DO also accept a capitalised
spelling (`OnePerLine`, `FillLine`, …) — a different vocabulary with its own reader.

A CORRECTLY-spelled `sameLine.*` value can still be silently DEGRADED at the runtime-mapping
step, which is a narrower and different failure mode than the capitalisation one above — it
parses, and only THEN loses information. The four `SameLinePolicy` keys (`ifElse`,
`tryCatch`, `doWhile`, `expressionTry`) parse all four lowercase `HxFormatSameLinePolicy`
strings, but their runtime type (`anyparse.format.SameLinePolicy`) has only three members —
`sameLineToRuntime` maps `next` → `Next`, `keep` → `Keep`, and BOTH `same` and `fitLine` →
`Same`, so `ifElse: "fitLine"` parses fine and silently becomes `same` (`HxFormatSameLinePolicy`'s
own doc-comment describes an older Bool-only runtime and is stale on this point — the
loader code, read above, is the current truth). `elseIf` and
`elseSwitch` share one JSON vocabulary, `HxFormatKeywordPlacement` — all four strings
(`same`/`next`/`keep`/`fitLine`) parse on EITHER key, but `elseIf` only has a two-value
`KeywordPlacement` to land in at runtime: `keywordPlacementToRuntime` degrades both
`keep` and `fitLine` to `Same` (no per-node source-shape tracking / no fit mode for a
lone keyword), while `elseSwitch` reads through `keywordPlacementKeepToRuntime`, which
keeps `keep` as real `Keep` and only degrades `fitLine`. So `elseIf: "keep"` is accepted
by the schema and silently becomes `same` — not a parse error, and not what the string
promises.

## A `fitLine` body parked inside a lambda item IS counted in the line width

A `fitLine` body is emitted behind a `BodyGroup`, and the static width measures
`DocMeasure.flatTokenWidth` and `Renderer.fitsFlat` both DEFER a nested `BodyGroup` to
width 0 (`Renderer.flatFirstLineStep` defers it too, but only in its `bgPrefix == false`
mode; with `bgPrefix` it charges the body's cuddled first-line prefix). That deferral is
deliberate and load-bearing: it is what lets chained `fitLine` constructs (`forBody:
fitLine` + `ifBody: fitLine`) keep the OUTER body on the header line while the inner one
breaks, and what lets a block body sit inside a call argument without forcing the call's
parens apart.

The premise it rests on is that the deferred body "decides its own layout when the renderer
reaches it". That premise fails for a body parked inside a LAMBDA, because the decisions
above such an item are width-only cascades — `callParameter`'s `exceedsMaxLineLength`,
`methodChain`'s `lineLength >= n`, and the enclosing statement's own `fitLine` fit — and
each of them reads a line short by the whole body. Worse, once the argument list answers
`noWrap` the call wraps its body in `Flatten`, and `Renderer.pushStructural` skips
`fitsFlat` under force-flat, so the render side cannot repair the overflow either. The
result is a FIXED POINT of any width: the writer re-emits an over-length line unchanged,
forever.

`WrapList.emit` closes this by re-tagging the item's hardline-free `BodyGroup`s as plain
`Group`s (`groupifyInlineBodies`) before the cascades measure. Nothing about the LAYOUT
changes — `pushStructural` and the natural-group resolver take the same decision for both
ctors — only the static width becomes visible. (`Group` and `BodyGroup` are not
interchangeable everywhere: `embeddedLineWidths` and the tail walkers still tell them
apart. The re-tag is safe because the item it is applied to has no forced break at all.)

Two gates open that re-tag, one per lambda spelling:

- `isArrowPlainIfBody` — an ARROW lambda (`r -> …`, `(r) -> …`) whose body is a plain `if`
  (no top-level `else`, not a `{}`-block).
- `isFunctionInlineBodyItem` — an item leading with the `function` keyword whose body
  carries NO forced break (`flatLength(item) >= 0`). It is the exact complement of
  `isFunctionBlockLambdaItem` on the same axis, so a BLOCK-bodied `function(){ … }` item is
  excluded by construction: a block owns its own layout and hugs the head line.

Neither gate is position-restricted — `emit` serves every wrap list, so an array element
leading with `function` is re-tagged just like a call argument, which is what makes the two
spellings agree there.

**The two gates coincide only for a plain `if` body.** The `function` gate accepts any
hardline-free body; `isArrowPlainIfBody` still demands `if` with no top-level `else`. So for
a `for` / `while` / `switch` / `if`-`else` body the `function` spelling measures and the
ARROW spelling does not. That residual is open; closing it means one spelling-agnostic "does
this item park a hardline-free `BodyGroup`?" predicate, which also has to be weighed against
the thin-arrow if-else path `isArrowPlainIfBody`'s `else` clause protects. The overflow the
gates close is unbounded, not a threshold effect (the columns are in
`docs/journal/haxe-format-config-log.md`); with the width visible a body breaks at every point
the construct owns — the statement body first (`ifBody: fitLine`), then `methodChain`, then
the call parens — and only an unbreakable string literal can still exceed the limit.

Body policies OTHER than `fitLine` are untouched by all of this: `next` puts the body on its
own line unconditionally, so there is nothing to hide, and a block body is excluded at the
gate.

## `sameLine.*` — one position trap worth repeating

`sameLine.caseBody` governs a `switch` in STATEMENT position; a `switch` used as a VALUE
(`return switch …`) is governed by `sameLine.expressionCase`. The two are a dispatch on
position (`opt._inExprPosition`), NOT an OR — setting only `caseBody` and testing on
`return switch` reads as "the key does nothing". `Same` / `FitLine` OVERRIDE a source
break; only `Keep` reads it. Full detail in `HxFormatSameLineSection`'s own doc.

## Three keys with a position trap: `elseSwitch`, `singleStatementBraces: symmetric`, `conditionalCompilationBinop`

**`sameLine.elseSwitch: "same" | "next" | "keep"`** — keyword placement for a `switch`
BRANCH of an `if`, the twin of `sameLine.elseIf` for the other keyword-headed statement a
branch idiomatically carries; the values, the `keep` default (deliberately unlike `elseIf`'s
`same`, so an existing config's bytes stay put) and the second seam a glued then-`switch`
owns are on `HxModuleWriteOptions.elseSwitch`. It reaches BOTH the statement `if` and the
value `if`, and BOTH branches of each — the rule is SYMMETRY. A comment written between
the keyword and the `switch`, on either branch, is carried by the glued layout: it stays after the keyword and pushes the `switch` onto its own line one indent
deeper, so the source layout is kept byte for byte.

**`whitespace.bracesConfig.singleStatementBraces: "symmetric"`** — the ADD direction of a
policy that until now only removed. An if/else (or try/catch group, or value-`if`) with
EXACTLY ONE braced branch gets the other braced; a bare branch with NO braced sibling is left
alone, so this is not "brace everything". `"remove"` arms both directions (the repair has been
part of it since it shipped), `"symmetric"` only the repair, `"keep"` neither. `else if` and
`else switch` are exempt in both directions — bracing them would rebuild the `else { if … }`
shape `collapsible-else-if` exists to remove. A then-position `if` or `switch` is not exempt:
it has no keyword to glue to, so it is braced like any other bare then-body. ⚠️ The statement path and the VALUE path keep
two separate skip lists (`SingleStmtBraces.SYMMETRY_WRAP_SKIP_CTORS` and the tail of
`@:fmt(valueBraceSymmetry(…))` in `HxIfExpr`); teaching one about a ctor does not teach the
other, which is how a value `switch` in else position was still being braced after the
statement one was exempt.

**`whitespace.bracesConfig.loopBeforeElseBraces: true`** — under `singleStatementBraces: "remove"`, a bare `for` / `while`
in then-position before an `else` keeps or gains braces only where its tail would capture that `else` on reparse (it
ends, through unbraced bodies, on an `if` with no `else` of its own). This key asks for the cautious form, every such
loop braced and its `else` with it. Default `false`; inert under `keep` and `symmetric`. Runtime:
`HxModuleWriteOptions.singleStmtLoopBeforeElseBraces`, read by `SingleStmtBraces.bracesRequiredInThen`.

**`whitespace.conditionalCompilationBinop: true`** — respace the `&&` / `||` inside a `#if` /
`#elseif` CONDITION, which the grammar carries as one verbatim text terminal rather than as an
expression tree, so `whitespace.binopPolicy` (which acts on operator NODES) has never reached
it. A BOOL, not a policy of its own: the direction is read from `binopPolicy` so the two
cannot drift. Default off. An operator inside a string literal, a unary `!`, and an operator
whose whitespace holds a newline are all left exactly as authored. ⚠️ The `#if` head and the
`#elseif` head reach the writer by DIFFERENT paths — the `#if` cond field carries
`@:fmt(sharpCondParensInside(…))`, whose handler emits the condition text itself — so a
normalisation wired only on the terminal reaches `#elseif` alone.

## `sameLine.comprehensionFor` — a body policy, plus one bracket side effect

**`sameLine.comprehensionFor: "same" | "next" | "fitLine" | "keep"`** places the BODY of an
expression-position `for` or `while` — the array-comprehension generators (`[for (x in xs) <body>]`,
`[while (cond) <body>]`) and any value-position loop. The contract is `HxFormatSameLineSection.comprehensionFor`'s field doc: it
reaches `HxForExpr.body` / `HxForReif.body` / `HxWhileExpr.body` through the same `expressionForBody` knob
`sameLine.expressionIf` fans out into and is read AFTER that fanout, so the specific key outranks
the general one; the four values are the engine's own `BodyPolicy`.

Traps:

1. **An absent key is `keep`, not the fork's `same`.** Every fork corpus fixture omits the key, and
   defaulting to `Same` would re-lay every comprehension body those fixtures wrote on their own
   line. So a config that says nothing keeps whatever the source wrote.
2. **`fitLine` also pads the comprehension brackets** (`[ for … ]`), overriding
   `whitespace.bracketConfig.comprehensionBrackets`. That is fork parity, not a shorthand:
   `MarkSameLine.markArrayComprehension`'s FitLine arm forces the same spacing whenever the bracket
   config has not already asked for it. If you want padding WITHOUT `fitLine`'s body policy, set
   `whitespace.bracketConfig.comprehensionBrackets` to `{"openingPolicy": "onlyAfter",
   "closingPolicy": "before"}` and pick the body policy you actually want — that is what this
   repository's own fixtures do.
3. **`fitLine` also reflows an object-literal body.** A literal body ignores its source lines: its
   `wrapping.objectLiteral` cascade alone decides them, so one that fits collapses
   (`[ for (i in xs) {a: i} ]`). A comment inside the literal still forces its lines, and a literal
   in parentheses keeps the lines the source gave it.
4. **`forBody: fitLine` reaches an object-literal comprehension body.** It stays glued (`for (…) {`)
   instead of taking the Allman placement, unless this key is an explicit `keep` or `next`, which
   place the body themselves. A comment between the head and the `{` still sends the literal to the
   next line. So here an absent key and an explicit `keep` differ. Other comprehension
   bodies never read `forBody`.

## `sameLine.loopBodyIfElseNext` — the one loop body whose `else` has nothing to pair with

**`sameLine.loopBodyIfElseNext: true | false`** (default `true`; `false` keeps the glue) breaks a `for` / `while` /
`do … while` header away from a body that is an `if` carrying an `else`, putting the whole
`if`/`else` on the next line one indent step in. A `Bool`, like its `sameLine` neighbours
(`fitLineIfWithElse`, `fitLineBodyGlue`, `expressionIfWithBlocks`, `expressionIfFit`,
`expressionIfWithBrackets`, `expressionIfArrowBodyReflow`, `ifElseSemicolonNextLine`,
`conditionalExprFit`, `elseIfCommentReflow`) — it does not pick a placement, it withdraws ONE shape
from the placement `forBody` / `whileBody` / `doWhileBody` already decided. The contract is
`HxModuleWriteOptions.loopBodyIfElseNext`'s field doc; this section is the config author's view.

It reaches EVERY placement, because it is a substitution on the placement VALUE rather than on one
layout: for this one body shape the writer reads `next` where the config said `fitLine`, `same` or
`keep`, before any layout is chosen. One variable at a time:

| `forBody` | knob off (`false`) | knob on (default, so also absent) |
|---|---|---|
| `fitLine` | glued | **broken out** |
| `same`    | glued | **broken out** |
| `keep`    | glued (a glued source is reproduced) | **broken out** |
| `next`    | broken out | broken out |

`whileBody` and `doWhileBody` answer the same table. All four ON cells emit the SAME bytes — the
ones `next` emits — and every OFF cell is byte-identical to what that placement produced before the
key existed. `next` already breaks every loop body, the guard idiom included, which is the cost this
key exists to avoid.

```jsonc
"sameLine": { "forBody": "fitLine", "whileBody": "fitLine", "loopBodyIfElseNext": false }
```

Off — the `}` and the `else` sit at the LOOP's indent, so the `else` reads as a branch of the `for`:

```haxe
		for (i in 0...a.Length) if (skip) {
			skip = false;
		} else {
```

and on:

```haxe
		for (i in 0...a.Length)
			if (skip) {
				skip = false;
			} else {
```

### The two forms are NOT both fixed points

With the key off and `forBody: fitLine`, writing the broken-out shape by hand does not survive one
`fmt` pass — the writer re-joins it onto the header, because that is what `fitLine` means. The key
is the only way to hold the shape. (`HxLoopBodyIfElseSliceTest.testKnobOffRejoinsAHandBrokenSite`
records this in both directions.)

### What counts as a "branching body", and what does not

The predicate is exactly `LoopBodyShape.isIfWithElse`: the body's ctor is `IfStmt` AND its
`elseBody` field is non-null. Nothing else. (`do … while` needs one unwrap first — its body is an
`HxDoWhileBody`, so the same `if` arrives as `ExprBody(IfExpr(…))` and the field is `elseBranch`.)
Two neighbouring shapes look like they belong and do not:

- **An `if` with NO `else`.** This is the deliberate `for (x in xs) if (c) …` guard idiom, and
  the whole reason the gate reads the body's shape instead of being a body policy:
  `forBody: "next"` moves the guard idiom under the header too. Nothing here is dangling — the
  header line's own `{`, or its single statement, is what the reader pairs with.
- **A `switch` body.** `for (e in data) switch e {` … `}` has no keyword outside the
  braces: the `}` at the loop's indent closes the `{` on the header line, which is the same visual
  contract the guard idiom has. The defect this key exists for is a SECOND keyword (`else`)
  appearing at the loop's indent with nothing on the header line to pair it with, and a `switch`
  body never produces one.

That asymmetry is why the key is named for its predicate rather than for the broader
"branching body": the wider name would promise coverage the predicate does not have, over sites
whose glued form the reporter's own layout rule endorses.

### `do … while`

`do <body> while (cond);` has a glued form of its own (`do if (c) { … } else { … } while (c);`)
under every `sameLine.doWhileBody` value but `next`, whose default `Next` already puts the body on
its own line. The key reaches it: on, the body moves one indent step under `do` and the trailing
`while (cond);` stays cuddled to the body's close, exactly as `doWhileBody: "next"` renders it.

Off:

```haxe
		do if (skip) {
			skip = false;
		} else {
			use(skip);
		} while (skip);
```

and on:

```haxe
		do
			if (skip) {
				skip = false;
			} else {
				use(skip);
			} while (skip);
```

## `sameLine.expressionIfWithBrackets` — one knob, three seams, and they have to agree

**`sameLine.expressionIfWithBrackets: true | false`** (default `false`; the fork has no such key,
so an absent one is fork parity) makes an opening `[` — an array literal AND an array
comprehension, which share one ctor — that is the value of an expression-`if` branch HUG the branch
head, and makes the matching `]` close against the `else`:

```haxe
return if (c) [
	oneLongElementName,
	anotherLongElementName
] else [];
```

It owns THREE seams, not one: the body placement (the `[` comes up to the head), the branch's
optional `;` (dropped before an `else`, because `];` cannot cuddle) and the pre-`else` gap (a plain
space, so the `else` reaches the `]`). All three read the flag ALONE, never the resolved layout, and
the substitution sits on the policy VALUE (the seam `loopBodyIfElseNext` uses), so `same` / `next` /
`keep` emit ONE byte-identical result under the knob while every knob-off cell keeps the bytes it
had — `keep` decides the LAYOUT POLICY, never whether an explicit knob applies (the vacuity guard is
`unit.grammar.haxe.HxValueIfBracketHugSliceTest`). The field doc on
`HxFormatSameLineSection.expressionIfWithBrackets` is the contract, including why the open seam
could not live inside the layout policy.

The hug is ONE verdict per value chain, taken from its head: every then-branch of the chain must be
a `[` (a metadata-wrapped `[` is not one), the final `else` value may be anything (`] else` then that
value on its own line). A chain that fails it hugs none of its `[` branches and keeps the plain
`next` ladder, so an `else if (c) [] else [v]` tail never stays on one line under a laddered head.
The head hands its verdict to each `else if` link through the write-time `_bracketChainRefused`, which
a then-branch write and a fresh expression frame (`_setExprPosition`: a call argument, the link's
condition) drop, so a value `if` nested anywhere in the chain is judged as its own chain;
`unit.grammar.haxe.HxValueIfBracketChainSliceTest` pins it.

The curly twin is a different question and needs no key. `sameLine.expressionIfWithBlocks` collapses
a block body's CONTENTS and glues nothing; the `} else {` shape comes from `sameLine.expressionIf`
itself, whose `next` resolves the pre-`else` gap to `SameOnBlock`. So a value-`if` with block
branches hugs its head and cuddles its `else` under `same` and `next` with or without
`expressionIfWithBlocks`.

WITHOUT the knob a bracket branch is an ordinary value: `next` puts it on its own line one indent
deeper, so its `]` is never in the `else`'s column, and `SameOnBlock` breaks before the `else` after
a `]` exactly as it does after any non-curly branch (`if (a)` / `[1]` / `else if (b)` / `[]` / `else`
/ `[2];`). It used to read the source's own break there instead, which glued `[1] else if (b)` /
`[] else` onto a flat source and kept the break of one typed broken. Under `expressionIfFit` a
bracket branch answers the fit question like any other value (only a CURLY previous branch refuses
the soft pre-`else` seam, for the `} else` glue it owns), so `if (a) [] else [2]` stays on one line
when it fits whichever way it was typed (`unit.grammar.haxe.HxValueIfBracketElseBreakSliceTest`).

## `lineEnds.leftCurlyBeforeHeadComment`

anyparse-only, a Bool, `false` by default. A line comment that closes a construct's head is written after the `{` that
opens the body instead of above it. The answer is taken from the body's finished Doc, so every brace policy and the
single-statement brace verdict have decided before it: `HeadCommentIntoBody` refuses a brace on its own line, a dropped
one and one with a comment behind it. Three seams feed it: `WriterBodyPolicyLowering.headGapCommentsWrap` (a head closed
by a paren), `bindHuggedKwComment` (`else`, `do`, `try`) and `WriterLoweringSupport.joinHeadComment` (a function
signature, a `switch`). User reference: [guide/formatting.md](guide/formatting.md).

```json
{"lineEnds": {"leftCurlyBeforeHeadComment": true}}
```

## `emptyLines.<kind>.beginTypeIfDocComments` / `endTypeIfDocComments`

In `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines` (the fork's branch
`fx/type-doc-emptylines` has the same keys). An Int: the blank lines after the body's `{`
(`begin…`) or before its `}` (`end…`) when the body holds a doc comment — a comment opening with
`/**` in front of one of its members or among the comments before `}`, not one inside a member or
a `#if` branch. The count replaces that kind's `beginType` / `endType` for such a body, `0`
included; a body without a doc comment, or a key left out, keeps `beginType` / `endType` and
today's output. A body holding comments alone counts as holding none. A class, interface or
abstract body has no such key.
Runtime: `MemberGap.docEdge`, read through the grammar's `@:fmt(beginEndTypeIfDoc(...))` (enum,
`enum abstract`) and `TriviaSepLowering.typedefEdgeExpr` (typedef).

```json
{"emptyLines": {"enumEmptyLines": {"beginTypeIfDocComments": 1, "endTypeIfDocComments": 1}}}
```

turns `enum F { A; /** doc */ B; }` into a body with one blank line after `{` and one before `}`,
and leaves a packed `enum E { A; B; }` packed.

## `emptyLines.<kind>.afterFieldsWithDocComments`

In `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines`, with the values of the
global `emptyLines.afterFieldsWithDocComments` (`ignore` / `none` / `one`): the blank line after a
doc-commented member of that kind's body. `none` drops the source blank there, `one` puts one in,
`ignore` keeps the source. The blank before a doc comment stays with `beforeDocCommentEmptyLines`,
so `none` gives "a blank line only before a member carrying a doc". Left out, each kind keeps
today's output: an enum or typedef body keeps the source blank, an `enum abstract` body follows the
global key. A class, interface or plain abstract body reads the global key only; an anon type
outside a typedef body is not a typedef body.
Runtime: `MemberGap.docStrips` / `docAdds`, read through the grammar's
`@:fmt(afterFieldsWithDocComments('<knob>'[, '<flag>', '<alt>']))` (enum, `enum abstract`, the
typedef anon type) — `WriterTriviaStarDispatch.afterDocPolicy`.

```json
{"emptyLines": {"enumEmptyLines": {"afterFieldsWithDocComments": "none"}}}
```

turns `enum E { A; /** doc */ B; <blank> C; }` into `A;`, a blank line, `/** doc */ B;` and `C;`
right under it.

## `emptyLines.enumAbstractEmptyLines.abstractRulesUnlessValueList`

anyparse-only, a Bool, `false` by default. Set, an `enum abstract` body that is more than a list
of values follows the plain abstract's rules — `abstractEmptyLines`' `beginType` / `endType`,
between-member counts and `existingBetweenFields` — instead of the `enumAbstractEmptyLines` ones.
More than values: a method, a property (a field with accessors), a `static` member, or a line
comment (`//`) in front of a member, the usual label of a group. A value is a non-static `var` /
`final` without accessors; a doc comment or a `#if` region does not count, and a body of plain
values keeps today's output whatever the key says.
Runtime: the generated predicate `abstractBodyBeyondValues` (`HxAstPredLowering`), read through
`HxDecl.EnumAbstractDecl`'s `@:fmt(propagateEnumAbstractContext('<knob>', '<predicate>'))`, which
then leaves `_inEnumAbstract` off.

```json
{"emptyLines": {"enumAbstractEmptyLines": {"existingBetweenFields": "remove", "abstractRulesUnlessValueList": true}}}
```

keeps the blank lines between `// arrows` and `// letters` groups of values and between the values
and a property below them, while a plain `enum abstract` value list still loses its blank lines.

## `emptyLines.metadataCountsAsDocComment` / `emptyLines.<kind>.metadataCountsAsDocComment`

anyparse-only, a Bool, `false` by default. At `emptyLines` level it covers class, interface and
plain `abstract` bodies; `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines` each
carry their own. Set, a member whose metadata (`@:meta`, `@:fmt(...)`) the output puts on a line
of its own above the declaration (one annotation on a line above it is enough) is laid out for
blank lines as a doc-commented member:
`beforeDocCommentEmptyLines`, `afterFieldsWithDocComments` and `beginTypeIfDocComments` /
`endTypeIfDocComments` fire on it. Metadata kept on the declaration's line leaves a plain member:
under `lineEnds.metadata*` `none` the source's breaks decide, under `fit` a lone simple annotation,
and a run whose every annotation is short, counts as joined (even where a long line breaks it at
render), while a long annotation of a run stands above; every other value breaks after the run. A
member with both a doc comment and metadata takes one blank line, not two; a `#if` member counts
only by its doc comment. The `member-order` check reads the same keys
(`MemberGapPolicy.forKind`) and the metadata's line as the source stands. Runtime:
`WriterTriviaStarDispatch.docLedReads`, the line-end verdict `WriterMetaLineEndLowering.ownLineExpr`.

```json
{"emptyLines": {"metadataCountsAsDocComment": true, "typedefEmptyLines": {"metadataCountsAsDocComment": true}}}
```

## `emptyLines.beforeCommentedFields` / `emptyLines.<kind>.beforeCommentedFields`

anyparse-only, an Int, `0` by default. At `emptyLines` level it covers class, interface and plain
`abstract` bodies; `enumEmptyLines`, `typedefEmptyLines` and `enumAbstractEmptyLines` each carry
their own. Above `0`, a member led by a run of line comments (`//`) and nothing else — a heading
over a group of members — takes one blank line in front of it, the first member of the body
aside (`beginType` owns that edge). A trailing comment of the previous member, a block comment
and a doc comment are not a heading; the doc-comment keys keep their members, and their veto
(`beforeDocCommentEmptyLines: none` on a member counted as documented) outranks the heading. An
`enum abstract` body handed to the abstract rules by `abstractRulesUnlessValueList` reads the
`emptyLines` level key. The `member-order` check reads the same keys (`MemberGapPolicy.forKind`).
Runtime: `MemberGap.headingAdds`, spliced by `WriterTriviaStarDispatch.headingAddsExpr` for a
body Star's `@:fmt(beforeCommentedFields('<knob>'[, '<flag>', '<alt>']))`.

```json
{"emptyLines": {"enumAbstractEmptyLines": {"existingBetweenFields": "remove", "beforeCommentedFields": 1}}}
```

## `emptyLines.<kind>.betweenSingleLineFunctions`

anyparse-only, an Int, unset by default, in `classEmptyLines`, `abstractEmptyLines`,
`interfaceEmptyLines`, `externClassEmptyLines`, `enumAbstractEmptyLines` and `macroClassEmptyLines`
(knobs `betweenSingleLineFunctions`, `abstract…`, `interface…`, `externClass…`, `enumAbstract…`,
`macroClass…`, each `Null<Int>`). Between two adjacent functions of one kind — both instance, or
both `static` — that each render on one line (`MemberGap.singleLine`: no forced break, flat width,
body included, plus one indent level inside the line, so a body `functionBody: fitLine` moves to its
own line makes the function a multi-line one), it takes the place of `betweenFunctions` /
`betweenStaticFunctions`. A static/instance pair keeps `betweenFunctions`, as a static/instance var
pair keeps `afterStaticVars` rather than `betweenVars`. The doc-comment keys still add their blank
line. Set, the count is authoritative between two such one-liners: a source blank there is replaced
by the count whatever `existingBetweenFields` says (a source blank before a doc comment follows the
doc-comment keys; one before a line comment leading the second one-liner is kept, following
`existingBetweenFields`). Unset, the pair takes the between-functions count, so output is unchanged.
A `#if` region body reads its holder's count through `RegionGaps.betweenSingleLineFunctions`
(a region subdivides no static kinds, so there a static and an instance one-liner are one run, as
they share `betweenFunctions` there). Runtime: the
`_slFnCount` compute `TriviaBlockLowering` splices for a body Star's
`@:fmt(betweenSingleLineFunctions('<knob>'[, '<flag>', '<alt>']))`, which writes the current member
early to measure it.

```json
{"emptyLines": {"classEmptyLines": {"betweenSingleLineFunctions": 0}}}
```

## `emptyLines.conditionalsEmptyLines`

The fork's `ConditionalEmptyLinesConfig`: Int counts, `0` by default, of the blank lines between a
`#if` region's markers and its branch bodies, for a region of class / abstract / interface members
and a region of statements. `afterIf` follows `#if <cond>` and `#elseif <cond>`, `beforeElse`
precedes `#elseif` and `#else`, `afterElse` follows `#else`, `beforeEnd` precedes `#end`. A count is
exact, as the fork's: `0` keeps the marker tight (a source blank there is dropped), `1` writes one
blank whatever the source had. An empty branch has one gap between its two markers and takes the
closing marker's count. A branch of comments alone takes its closing count after its last
comment but no opening one (a blank between a marker and such a branch's first comment does not
survive the re-parse today). A member branch ending in an own-line comment takes its closing count
after the comment; in a statement region that comment belongs to the next marker, so the blank
lands in front of the comment instead. A nested region spaces its own markers. The fork's `beforeError` /
`afterError` are not modelled; regions of imports, of module-level types and functions, of enum
constructors, of typedef fields and of whole switch cases are not reached yet: their markers stay tight.

`multilineOnly` (a Bool, `false`) is an anyparse extension: set, the counts apply only to a region
one of whose branches spans several lines in the output (several members or statements, or one
written over several lines, such as a method with a block body); a region whose branches are each
one line stays tight.

`membersOnly` (a Bool, `false`) is an anyparse extension too: set, the counts apply only to a region of
class / abstract / interface / enum abstract members. A region of statements (a function body, a `case`
body, a block) then keeps all its markers tight, and a blank the source had beside one is dropped, also
when the function itself stands in a member region that takes the counts. It combines with
`multilineOnly`.

Runtime: `anyparse.format.RegionMarkerGaps`, its slots put by a body Star's
`@:fmt(markerGapSlots('<knob>'[, 'else']))` and resolved by the region ctor's
`@:fmt(markerGaps('<knob>'))`. The grammar names the knob, so the two kinds of region read two records:
members `opt.conditionalMarkerGaps`, statements `opt.conditionalStatementMarkerGaps`.

```json
{"emptyLines": {"conditionalsEmptyLines": {"beforeElse": 1, "afterElse": 1, "multilineOnly": true}}}
```

## `emptyLines.glueCommentedGroups` / `emptyLines.<kind>.glueCommentedGroups`

anyparse-only, a Bool, `false` by default. At `emptyLines` level it covers class, interface and
plain `abstract` bodies; `enumEmptyLines` and `enumAbstractEmptyLines` each carry their own (a
typedef body has none). `true` makes a run of line comments (`//`) head a subgroup: a member that
follows the group's last member with no source blank between them, of the same kind, with no
leading comment of its own and not doc-led (own-line metadata counts under `metadataCountsAsDocComment`)
is glued into it and takes no `betweenVars` / `betweenFunctions` / enum `betweenFields` blank.
A source blank ends the group and stays. The doc-comment keys, `beforeCommentedFields` and
`aroundMultilineFields` are not held back. The `member-order` check reads none of these
between-members counts, so it needs no mirror. Runtime: `MemberGap.groupGlued` /
`MemberGap.groupOpenAfter`, spliced by `WriterTriviaStarDispatch.groupGlueExpr` for a body
Star's `@:fmt(glueCommentedGroups('<knob>'[, '<flag>', '<alt>']))`.

```json
{"emptyLines": {"beforeCommentedFields": 1, "glueCommentedGroups": true, "classEmptyLines": {"betweenVars": 1}}}
```

## `comments.*`

The fork has a `comments` section holding only `blockCommentBodyIndent`, which hxq accepts and does not read. `blockCommentStyle` and `trailingCommentOverflow` are anyparse-only and additive.

| key | type | default | effect |
|---|---|---|---|
| `blockCommentStyle` | `"verbatim"` / `"javadoc"` / `"javadocNoStars"` | `"verbatim"` | reshapes MULTI-LINE `/**` docs (`CommentStyle`); a doc with one content line collapses to `/** text */` when it fits |
| `trailingCommentOverflow` | `"keep"` / `"above"` | `"keep"` | `"above"` (FU12) moves a same-line `//` comment that ALONE carries its line past `wrapping.maxLineLength` onto its own line above the statement or member it trails, at that element's indent, and lays the code out as if the comment were not there. Only in a list that opts in (`@:fmt(relocateTrailingComments)`: a statement block, a type's member list, an object literal's fields, a call's or a `new`'s arguments once a comment has put them one per line, the operands of a `||` / `&&` / `+` / `-` / `??` chain), only for an element that starts its own line, only when the code alone renders as ONE line that fits, never for a directive (`noqa`, `CHECKSTYLE:`, `@formatter:`, `#region` — `CommentDirective`), a block comment, or an element that already has a leading comment. In a chain the comment after an operator (`b || // c`) moves above the operand it trails (`// c`, then `b ||`) when that operand opens its own line after an operator; never above the head operand, and at `beforeLast` not above the operand after one that moved (that gap then breaks before its operator). A comment in a case body, and a statement's trailing comment on the last line of a multi-line statement, stay. |
| `blockCommentBodyIndent` | `"reindent"` / `"verbatim"` | no effect | accepted so one `hxformat.json` serves hxq and the fork without an unknown-key report. The fork's `"reindent"` shifts the body of a non-star `/* */` comment by one indent; hxq always keeps the body, so `"verbatim"` is the value that gives both tools one output |

The fork's answer to an overflowing trailing comment is the other one: it counts the comment into the line
(`TokenList.calcLineLength`) and wraps the CODE to make room, so `x = f(a, b); // note` becomes a broken call
with the comment on its `)` line. `"above"` is deliberately not that: the code is what the reader reads, and a
comment's width should not decide its layout. The default `"keep"` keeps hxq where it was: the comment rides the element's measured body where
there is one (`foldTrailingIntoBodyGroup`), so some code wraps for it (a glued `if` body drops to its own line,
some calls break) and the rest stays on one over-width line.

## `whitespace.colonPolicy` — accepted, not read

The fork's `MarkWhitespace.markColon` uses `colonPolicy` as the fallback for every colon its token-tree classifier leaves unclassified (a `catch` parameter is the known case); hxq spaces every type-hint colon, that one included, by `typeHintColonPolicy` (default `none`). The key loads and changes nothing in hxq. `HaxeFormatConfigDiagnostics` reports a config whose `colonPolicy` differs from `typeHintColonPolicy` (`whitespace.colonPolicy "none" (hxq spaces it by typeHintColonPolicy "after")`); state both with one value to get one output from both tools.

## Where to look when a key still does nothing

1. Check the spelling here. An unknown value is silently ignored.
2. Check whether the section needs `"rules": []` to clear the built-in cascade.
3. Check the construct's POSITION (the `sameLine` trap above; expression vs statement).
4. Then, and only then, read the emit path: `HaxeFormatValues` maps config text to the
   `WriteOptions` field, `TriviaSepLowering.triviaSepStarExpr` is where a trivia-bearing
   list's mode is consumed, and `WrapList` is the cascade engine.
