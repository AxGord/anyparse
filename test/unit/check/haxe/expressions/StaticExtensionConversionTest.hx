package unit.check.haxe.expressions;

import anyparse.check.SourceEntry;
import anyparse.check.haxe.expressions.PreferStaticExtension;
import anyparse.query.CanonicalEdit;

/**
 * The receivers a call of the utility may convert by an abstract's `@:to` or `@:from` member, which an extension access does
 * not do: `prefer-static-extension` reports such a site and rewrites none, whether or not the receiver fits the parameter.
 */
class StaticExtensionConversionTest extends Test {

	/** One utility per form of the first parameter, named for it. */
	private static final EXT: String = 'class Ext {\n\tpublic static function raw(v:Raw):Void {}\n\n'
		+ '\tpublic static function num(v:Num):Void {}\n\n\tpublic static function '
		+ 'nullable(v:Null<Num>):Void {}\n\n\tpublic static function alias(v:Alias):Void {}\n\n'
		+ '\tpublic static function conv(v:Conv):Void {}\n\n\tpublic static function via(v:Via):Void {}\n\n'
		+ '\tpublic static function box<T>(v:Box<T>):Void {}\n\n\tpublic static function '
		+ 'boxOfRaw(v:Box<Raw>):Void {}\n\n\tpublic static function nest<T>(v:Nest<T>):Void {}\n\n\tpublic '
		+ 'static function built(v:Built):Void {}\n\n\tpublic static function header(v:Header):Void {}\n\n'
		+ '\tpublic static function lost(v:Lost):Void {}\n\n\tpublic static function '
		+ 'missing(v:Missing):Void {}\n\n\tpublic static function split(v:Split):Void {}\n\n\tpublic static '
		+ 'function unwritten(v):Void {}\n\n\tpublic static function tag(v:Tag):Void {}\n\n\tpublic static '
		+ 'function nullableTag(v:Null<Tag>):Void {}\n\n\tpublic static function ring(v:Ring):Void {}\n\n'
		+ '\tpublic static function any(v:Dynamic):Void {}\n\n\tpublic static function param<T>(v:T):Void '
		+ '{}\n\n\tpublic static function structure(v:{size:Int}):Void {}\n\n\textern public static '
		+ 'overload inline function grown(v:Grown):Void {}\n\n\textern public static overload inline '
		+ 'function grown(v:Bool):Void {}\n\n\tpublic static function widget(v:Widget):Void {}\n}\n';

	/** `Num` and `Conv` convert by a member of their own and take or give a `Raw` plainly; `Via` and `Out` reach one by a clause. */
	private static final TYPES: String = 'class Raw {}\n\nclass Widget {}\n\n@:build(Raw.build()) class Grown {}\n\n'
		+ 'abstract Num(Raw) from Raw {\n\t@:from public static function ofWidget(w:Widget):Num return null;\n}\n\n'
		+ 'abstract Conv(Raw) to Raw {\n\t@:to public function toWidget():Widget return null;\n}\n\n'
		+ 'abstract Via(Raw) from Num from Raw {}\n\nabstract Out(Raw) to Conv to Raw {}\n\n'
		+ 'abstract Box<T>(Raw) from Raw {\n\t@:from public static function ofWidget<T>(w:Widget):Box<T> return null;\n}\n\n'
		+ 'typedef Alias = Num;\n\ntypedef Nest<T> = Box<Array<T>>;\n\n@:build(Raw.build()) abstract Built(Raw) from Raw {}\n\n'
		+ 'abstract Header(Raw) #if raw from Raw #end {}\n\nabstract Lost(Raw) from Raw from Missing {}\n\n'
		+ 'abstract Tag(Raw) from Raw {}\n\n'
		+ 'abstract Ring(Raw) from Rung from Raw {}\n\nabstract Rung(Raw) from Ring from Raw {}\n\n'
		+ '#if raw\ntypedef Split = Raw;\n#else\ntypedef Split = Widget;\n#end\n\nclass Held {\n\tpublic var raw:Raw;\n'
		+ '\tpublic var num:Num;\n'
		+ '\tpublic var conv:Conv;\n\tpublic var out:Out;\n\tpublic var box:Box<Widget>;\n\n\tpublic function self():Held return this;\n'
		+ '}\n';

	/** The member is tried before the plain fit, so a `Raw` that fits a `Num` may still be converted to one. */
	@:pin('control')
	@:killer('M-PARAMETER-CAST-UNKNOWN-FIT')
	public function testAParameterOfAConvertingTypeIsReportedOnly(): Void {
		for (method in ['num', 'nullable', 'box']) assertReportedOnly('raw', method);
	}

	@:pin('control')
	@:killer('M-RECEIVER-CAST-UNKNOWN-FIT')
	public function testAReceiverThatConvertsIsReportedOnly(): Void {
		for (method in ['raw', 'tag', 'any']) assertReportedOnly('conv', method);
	}

	/** What a type parameter or a structure takes is not declared, and the receiver may convert to it. */
	@:pin('control')
	@:killer('M-RECEIVER-CAST-UNDECLARED')
	public function testAConvertingReceiverOfAnUndeclaredParameterIsReportedOnly(): Void {
		for (method in ['param', 'structure']) assertReportedOnly('conv', method);
	}

	/** The compiler casts on through a clause, to a type whose member converts. */
	@:pin('control')
	@:killer('M-CONVERSION-CLAUSES-OFF')
	public function testAConversionAClauseLeadsToIsReportedOnly(): Void {
		assertReportedOnly('raw', 'via');
		assertReportedOnly('out', 'raw');
	}

	/** No conversion takes part where the receiver is of the parameter's own type, however many members that declares. */
	@:pin('control')
	@:killer('M-CONVERSION-OWN-TYPE')
	public function testAReceiverOfTheParametersOwnTypeIsRewritten(): Void {
		for (own in ['num', 'conv', 'box']) assertRewritten(own, own);
		assertRewritten('num', 'alias');
	}

	/** One type applied to other arguments is taken by a member alone. */
	public function testAReceiverOfTheParametersTypeWithOtherArgumentsIsReportedOnly(): Void {
		for (method in ['boxOfRaw', 'nest']) assertReportedOnly('box', method);
	}

	/** What the index cannot read may convert: a type it does not hold, or an alias its builds end at different types. */
	@:pin('control')
	@:killer('M-PARAMETER-TYPE-UNRESOLVED')
	public function testAParameterOfAnUnknownTypeIsReportedOnly(): Void {
		for (method in ['missing', 'split']) assertReportedOnly('raw', method);
	}

	/** An unwritten parameter type, a clause to no known type, a header under `#if` and a build macro hide a conversion. */
	public function testAConversionTheIndexCannotRuleOutIsReportedOnly(): Void {
		for (method in ['unwritten', 'lost', 'header', 'built']) assertReportedOnly('raw', method);
	}

	/** A static a build macro adds, or one of a utility no file of the run declares, has a parameter of no known type. */
	public function testAStaticTheIndexDoesNotHoldIsReportedOnly(): Void {
		final held: Array<SourceEntry> = filesOf('raw', 'made').filter(f -> f.file != 'Ext.hx');
		final built: SourceEntry = { file: 'Ext.hx', source: 'import Types;\n\n@:build(Raw.build()) class Ext {}\n' };
		for (files in [held, held.concat([built])]) {
			final run: FixRun = runOver(files);
			Assert.equals(1, run.violations.length);
			Assert.equals(0, run.edits.length);
		}
	}

	/** Whatever cast lets the call take a `Raw` for a `Widget`, no static binds an extension access on one. */
	@:pin('control')
	@:killer('M-RECEIVER-CAST-ONLY')
	public function testAStaticExtensionsPassOverIsReportedOnly(): Void {
		assertReportedOnly('raw', 'widget');
	}

	/** Clauses without a member convert nothing, also two that lead to each other; a macro adds no conversion to a class. */
	public function testAReceiverNothingConvertsIsRewritten(): Void {
		for (method in ['raw', 'tag', 'nullableTag', 'ring', 'any', 'param', 'structure', 'grown']) assertRewritten('raw', method);
	}

	private function assertRewritten(field: String, method: String): Void {
		final files: Array<SourceEntry> = filesOf(field, method);
		Assert.stringContains(
			'\t\th.self().$field.$method();\n', CanonicalEdit.applyEdits(files[0].source, runOver(files).edits), '$field: $method'
		);
	}

	private function assertReportedOnly(field: String, method: String): Void {
		final run: FixRun = runOver(filesOf(field, method));
		Assert.equals(1, run.violations.length, '$field: $method');
		Assert.equals(0, run.edits.length, '$field: $method');
		for (violation in run.violations) Assert.stringContains('may be the extension call', violation.message);
	}

	/** One run of the rule over the whole project `files`, the first of them the file linted. */
	private function runOver(files: Array<SourceEntry>): FixRun {
		final config: LintConfig = LintConfig.parse('{"rules": {"prefer-static-extension": {"types": ["Ext"]}}}');
		return CheckFixture.fixRun(
			new PreferStaticExtension(), files, files[0].file, QueryTestHelpers.projectPlugin(files, null, true, false), _ -> config
		);
	}

	/** A call of `Ext.<method>` on the field `field` of a call's result, which its declaration types. */
	private function filesOf(field: String, method: String): Array<SourceEntry> {
		return [
			{
				file: 'C.hx',
				source: 'import Types;\n\nusing Ext;\n\nclass C {\n\tfunction f(h:Held):Void {\n\t\tExt.$method(h.self().$field);\n\t}\n}\n'
			},
			{ file: 'Ext.hx', source: 'import Types;\n\n$EXT' },
			{ file: 'Types.hx', source: TYPES },
			{ file: QueryTestHelpers.stdPath('Array.hx'), source: 'extern class Array<T> {}\n' },
			{
				file: QueryTestHelpers.stdPath('StdTypes.hx'),
				source: '@:coreType abstract Null<T> from T to T {}\n\n@:coreType abstract Dynamic<T> {}\n\n@:coreType abstract Bool {}\n'
			}
		];
	}

}
