PREFER-ARRAY-CONTAINS-RECEIVER-FORMS, review fix round 1: branch tip 260588310acfecf9f753b0990a1686d4844ff47c on base ac223b9f6, porcelain clean.
Gate: slice-gate PASS in 5720s, first try of this round; no --allow, no hand-accepted mutant.

Fix list:
1. Done. HaxeRefShape.OPTIONAL_FIELD_META is the one constant; shape(), HxTypeSyntax.field and HaxeDeclarationNodes.asDeclaration read it, both private copies are gone. M-TYPE-SYNTAX-OPTIONAL-META is aimed at the new text and killed.
2. Done. testAFieldAWrittenStructureInheritsIsSilent pins `extended.b` of `extended: { > Base, acc: Array<Int> }` as silent (M-PAC-ANY-RECEIVER, killed); `extended.acc` is a positive receiver of testAStructureFieldIsOfItsWrittenType.
3. Done. The guide says `a field that an anonymous structure itself writes` and lists the field taken from `> Base` as silent.
4. Done in this report. The round 1 reuse line called HxTypeSyntax.OPTIONAL_META new; that was wrong: RefShape.optionalFieldMetaName and HaxeDeclarationNodes.OPTIONAL_META already stated the name.
Beside the list: the safe autofix dropped `inline` from HaxeRefShape.NO_USING_META (inline-constant), as the file is now touched.

Forms of the line: ?wrap: Array<Int>, final nowUsed = [], f.access of haxe.macro.Expr.Field, [null, 'vs', 'vs-dark'] and o: { acc: Array<Int> } are fixed; haxe.ds.List is a right silence, pinned.

The rule does report indexOf membership on an Array, a Null<Array>, any array literal or comprehension, and a field that an anonymous structure itself writes. It does NOT report: a haxe.ds.List, a map literal or map comprehension (indexOf there comes from using Lambda), a chain through ?. (limit), and a field that a structure written in place takes from `> Base` (limit). Each is pinned and named in the guide.

Mechanism: three causes (receiver asked as a value, literal without a nominal, walk stopping at a structure); 5 tests red on the base, green now.
Shared typing changed, so other rules see more: 57 findings added and 10 removed in untouched files (round 1 measure), not fixed here and not all judged.

mutation-auto: 65 survivors, all in three dev.* members the slice does not touch. One mutant, the deletion of `table.optionalFieldMetaName = ...` in HaxeRefShape.shape, counts as a kill by hanging before its first test (the parallel process driver failed), so no test was seen failing on it.
Suite: 27240 tests, 0F/0E; 46 tooling classes are left to post-land.
Skipped here: infra4, scrub, frozen, workflows, decisions; the sibling library half of fmt; the jvm round trip and lint.

Files outside the line's touches: src/anyparse/query/{NominalTypes,MemberPathWalk,ComposedValues,SymbolIndex}.hx, src/anyparse/grammar/haxe/HxTypeSyntax.hx, src/anyparse/grammar/haxe/query/{HaxeRefShape,HaxeDeclarationNodes}.hx, test/unit/query/{NominalTypesTest,TypeSyntaxTest}.hx, test/testkit/arms/anyparse.{check.haxe.expressions,grammar.haxe,query}.json, docs/guide/lint/expressions.md, test/probes/lint-fix/kit.json.

reuse: HaxeRefShape.OPTIONAL_FIELD_META: what annotation makes a structure field optional? -> the grammar stated it three times: RefShape.optionalFieldMetaName (a literal in HaxeRefShape.shape), the private HaxeDeclarationNodes.OPTIONAL_META and this slice's own HxTypeSyntax.OPTIONAL_META -> now one constant, called by all three; both private copies are gone
ComposedValues.arrayLiteralNominal: the nominal of an array literal whose elements give no element type? -> owner hits ElementFit, Arrays, IndexWriteLiteral -> new: they judge an element against an expected type or edit a literal, none types a receiver; placed in ComposedValues, which already types composed literals
ComposedValues.buildsMap: does this literal build a map? -> ElementFit, TokenSpans, MutationSchemaBuild -> new: none tells a map literal or a map comprehension from an array
MemberPathWalk.PathHolder (Declared, Written): what does a hop of a member path read its member on? -> WriteSites, MemberPathWalk, ReceiverShadow -> new, private in the owner MemberPathWalk, which knew declared types only
MemberPathWalk.startHolder, nextHolder, memberSource: the walk's old body split over PathHolder -> new: private steps of the same owner
MemberPathWalk.writtenHolder, writtenFieldSource: the type of a field of an anonymous structure written in place? -> WrittenTypeIdentity, PreferExistingTypedef, ExtractTypedef -> new: they compare or name structures, none reads a field's type; built on TypeSyntaxReader, NominalTypes.answerableType and NominalTypes.optionalValueType
