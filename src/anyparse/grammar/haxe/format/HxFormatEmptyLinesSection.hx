package anyparse.grammar.haxe.format;

/**
 * `emptyLines` section of a haxe-formatter `hxformat.json` config. Only keys whose runtime knob exists on
 * `HxModuleWriteOptions` are modelled; the rest (`finalNewline`, `betweenTypes`, `lineCommentsBetweenTypes`,
 * `afterReturn`, `beforeBlocks`, …) are silently dropped by the ByName struct parser's
 * `UnknownPolicy.Skip` and land with their writer knob.
 * Each modelled key feeds the knob of the same name; every `Int` is an OVERRIDE of the source-captured count,
 * not a floor (`0` strips a blank the source had, `2` emits two the source lacked), except
 * `betweenSingleLineTypes`, which is insertion-only (`0` leaves the slot source-driven).
 *
 * `classEmptyLines`, `abstractEmptyLines` and `macroClassEmptyLines` share
 * `HxFormatClassEmptyLinesConfig`; `interfaceEmptyLines`, `externClassEmptyLines` and
 * `enumAbstractEmptyLines` share `HxFormatInterfaceEmptyLinesConfig`; each section feeds its OWN between-member knobs, so one
 * kind's config never moves another kind's body (`abstract*`, `interface*`, `externClass*`, `enumAbstract*`, `macroClass*`);
 * `enumEmptyLines.betweenFields` feeds the dedicated `betweenEnumCtors`; `typedefEmptyLines` feeds four
 * DEDICATED `typedef*` knobs, kept separate from the class scopes' shared ones because the typedef-RHS anon
 * renders through the `@:sep`-Star writer path, not the class-body Star path (the fork's distinct
 * `TypedefFieldsEmptyLinesConfig`), all defaulting to the no-blank baseline. Every type-kind section's `beginType` / `endType`
 * feeds that kind's OWN knob pair (`HaxeFormatConfigLoader.applyTypeBodyEdges`); unset, the source decides. `importAndUsing` feeds
 * `beforeUsing` / `betweenImports` / `betweenImportsLevel` / `beforeType`. `conditionalsEmptyLines` feeds
 * `conditionalMarkerGaps` and `conditionalStatementMarkerGaps` (`HxFormatConditionalsEmptyLinesConfig`).
 *
 * `maxAnywhereInFile` feeds the base `WriteOptions.maxConsecutiveBlanks`, the writer's final-pass cap on
 * consecutive blank lines; the loader never produces the runtime `-1` ("unbounded") sentinel, which is
 * reserved for non-Haxe grammars. `uniformStatementBlanks` is an anyparse extension with no fork counterpart,
 * so it defaults to `"keep"` (byte-inert) and never re-baselines at JSON-load entry; `"collapse"` applies the
 * "separators that separate everything separate nothing" rule inside a statement block AND an array literal
 * (object literals, anon types and argument lists stay out) — see `UniformStatementBlanksPolicy`.
 */
@:peg typedef HxFormatEmptyLinesSection = {

	@:optional
	var afterFieldsWithDocComments: HxFormatCommentEmptyLinesPolicy;

	@:optional
	var beforeDocCommentEmptyLines: HxFormatCommentEmptyLinesPolicy;

	@:optional
	var metadataCountsAsDocComment: Bool;

	@:optional
	var beforeCommentedFields: Int;

	@:optional
	var glueCommentedGroups: Bool;

	@:optional
	var classEmptyLines: HxFormatClassEmptyLinesConfig;

	@:optional
	var externClassEmptyLines: HxFormatInterfaceEmptyLinesConfig;

	@:optional
	var abstractEmptyLines: HxFormatClassEmptyLinesConfig;

	@:optional
	var interfaceEmptyLines: HxFormatInterfaceEmptyLinesConfig;

	@:optional
	var enumEmptyLines: HxFormatEnumEmptyLinesConfig;

	@:optional
	var enumAbstractEmptyLines: HxFormatEnumAbstractEmptyLinesConfig;

	@:optional
	var macroClassEmptyLines: HxFormatClassEmptyLinesConfig;

	@:optional
	var typedefEmptyLines: HxFormatTypedefEmptyLinesConfig;

	@:optional
	var conditionalsEmptyLines: HxFormatConditionalsEmptyLinesConfig;

	@:optional
	var afterPackage: Int;

	@:optional
	var beforePackage: Int;

	@:optional
	var afterLeftCurly: HxFormatKeepEmptyLinesPolicy;

	@:optional
	var beforeRightCurly: HxFormatKeepEmptyLinesPolicy;

	@:optional
	var importAndUsing: HxFormatImportAndUsingConfig;

	@:optional
	var afterFileHeaderComment: Int;

	@:optional
	var betweenMultilineComments: Int;

	@:optional
	var betweenSingleLineTypes: Int;

	@:optional
	var aroundMultilineFields: Int;

	@:optional
	var uniformStatementBlanks: HxFormatUniformStatementBlanksPolicy;

	@:optional
	var maxAnywhereInFile: Int;

};
