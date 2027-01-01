session 22598b79

VERDICT: FIXES (1 item, a missing test; no defect found in the source)

1. test/unit/query/IntroduceParameterObjectSliceTest.hx (new test method beside `FnMember:testOptionalParamBecomesAnOptionalField`): add a test for "a call in the file that leaves an optional argument out refuses the whole fold". Fixture: `f(a:Int, ?b:String)` with two calls, `f(1, "x")` and `f(1)`; fold `a,b` and assert through `assertErr` the reason `omitted optional arguments`. Why: the slice now states this behaviour in docs/guide/refactoring.md and the commit message, and the refusal of defaults rests on it, but no test, arm or kit row of this op holds it (`apq lit 'cannot fold calls' test` and `'has 1 args'`: 0 hits; the two siblings have the pin, RemoveParamSliceTest.testRefuseArityMismatchCall and ChangeSigSliceTest line 112). Pin it with `@:pin('control')` and a `@:killer` arm in test/testkit/arms/anyparse.query.json on IntroduceParameterObject `callSiteEdits` that cuts the `args.length != prep.params.length` check, or as a `guard` pin. The source needs no change.

Axes
1. Correctness: holds. The mechanism the line named is right. 16 parameter shapes probed, base against tip: optional parameters typed anonymous, `Int->Int`, `(v:Int)->Int`, `(Int)`, generic, dotted path, all-optional, with comments and in a run too wide for one line all give `?name:Type`; required-only folds are identical to base, the broken-over-lines layout included; defaults on a named, an anonymous-structure and a function type are refused with the default quoted (`3`, `null`, `"x, y = z"`). This closes two of the handoff's three least-sure points (the wide layout, an anonymous type plus a default). Compiled with `haxe --interp`: a second file calling `Main.f({a: 1})` and `Main.f({a: 1, b: {x: 2}})` runs on the tip's output and fails on the base's with `Object requires fields: cb, b`. In-file omitted argument: refused with the same message on base and tip, as reported.
2. Reuse: holds. The default is read by CtorFieldFold.declInitializer, which 17 other places already call; the field is stated by HaxeDeclarationNodes.aliasDecl / structureMember, which structureField uses; the removed HaxeNodes.structureTypedef has no mention left; structureOf keeps its caller (anonymousStructure). SymbolIndexMembers.paramFormOf answers a near question but is private, over MemberSeams, and does not tell `?p = v` from `?p`, so it is no owner for this.
3. Tests: both new tests red on the base (repro-verdict.txt); M-INTROPARAM-OPTIONAL-FIELD-REQUIRED, M-INTROPARAM-DEFAULT-FOLDED and M-CONSTRUCTS-STRUCTTYPE-OPTIONAL KILLED in arms.log; 0 generated survivors in calleeEdits, structureType, resolvePrep, resolveFields. One documented property has no test: item 1.
4. Waivers: no `allowed:` row; infra4, scrub, workflows, decisions and frozen skipped with their reasons.
5. Prose: comments carry no measurement; no decisions line; the guide row matches the behaviour probed.
6. Design: judged whole: IntroduceParameterObject.resolveFields, resolvePrep, structureOf, typedefs Field and DeclaredField, HaxeConstructs.structureType, CallbackFold.calleeEdits, RefusingConstructsPlugin.structureType, the three tests. Nothing to fix. structureType's copy into Parameter for typedFields is plain and small. The `plugin is TypeInfoProvider ? cast plugin : null` in resolveFields is a guarded capability test the type system cannot state, and it predates the slice: a follow-up, below.
7. Report: accurate; its `Does NOT do` part covers the exclusions.

Readings
- parity: `parity: 0 of 146 invocations differ`
- kit cli: `probe: 0 of 532 invocations deviate, 0 known-defect row(s) moved`
- kit lint-fix: `probe: 0 of 168 invocations deviate, 0 known-defect row(s) moved`
- gate (the worker's, not re-run): `slice-gate: PASS in 7567s (waited 5447s)`

pre-existing: PARAM-METADATA-UNPARSED (the worker's lesson) confirmed: haxe prints 1, base and tip both refuse the file with `unexpected input`.
follow-up: TYPEINFO-PROVIDER-CAST-COPIES: RunScan.typeInfoOf answers "the plugin as a TypeInfoProvider, or null" but sits in anyparse.check, so the query package spells the cast again in about fifteen places.

Not done: the skill `preferences-haxe` does not exist on this machine (`Unknown skill`), so axis 6 was judged by `preferences`, `architecture`, `lang-haxe` and the principles.

<!-- verdict FIXES -->
<!-- reviewed-tip f8d5ebd34e60c927ce51bc12d922d1e3b50963fa -->
