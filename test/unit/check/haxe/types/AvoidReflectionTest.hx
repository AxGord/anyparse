package unit.check.haxe.types;

import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.NoAutofix;
import anyparse.check.LintConfig;
import anyparse.check.Severity;
import anyparse.check.haxe.HaxeMacroReach;
import anyparse.check.haxe.types.AvoidReflection;
import anyparse.check.scan.CalleeResolver;
import anyparse.check.scan.OperandBinder;
import anyparse.query.ArgumentSlots.ArgumentFit;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.GrammarPlugin;
import anyparse.query.ImportBindings;
import anyparse.query.QueryNode;
import anyparse.query.StdResolver;
import anyparse.query.StdTypes;
import anyparse.query.StructuralTypes;
import anyparse.query.SymbolIndex;
import anyparse.query.TypingService;
import anyparse.query.ValueDoors;
import anyparse.runtime.Span;
import anyparse.util.Compare;
import devkit.TempDir;
import haxe.Exception;
import sys.io.File;

/** Runtime reflection findings follow the callee binding and the scope where the call can execute. */
class AvoidReflectionTest extends Test {

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-API')
	public function testRuntimeCallsNameTheApiAndTypedAlternative(): Void {
		final src: String = 'import Type as RuntimeType; import Reflect as R; class C { function f(x: Dynamic): Void {'
			+ ' Reflect.field(x, "name"); R.setField(x, "name", 1); RuntimeType.enumParameters(x); Type.createInstance(x, []); '
			+ 'Type.getClass(x); var held = Reflect.field; } }';
		final found: Array<Violation> = CheckFixture.violations(new AvoidReflection(), src);
		Assert.same([
			'Reflect.field',
			'Reflect.setField',
			'Type.enumParameters',
			'Type.createInstance',
			'Type.getClass'
		], names(found));
		for (v in found) Assert.equals(Severity.Warning, v.severity);
		final first: Null<Span> = found[0].span;
		Assert.equals('Reflect.field(x, "name")', first == null ? null : src.substring(first.from, first.to));
		Assert.stringContains('typed switch', found[2].message);
		Assert.stringContains('typed factory', found[3].message);
		Assert.stringContains('typed interface', found[4].message);
		final other: String = 'class C { function f(x: Dynamic) {'
			+ ' Reflect.isEnumValue(x); Type.resolveClass("C"); Type.missing(x); (Reflect).field(x, "key"); (Type.enumIndex)(x); } }';
		final alternatives: Array<Violation> = CheckFixture.violations(new AvoidReflection(), other);
		Assert.same(['Reflect.isEnumValue', 'Type.resolveClass', 'Reflect.field', 'Type.enumIndex'], names(alternatives));
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final math: Array<String> = TypingService.standardModuleFunctions(plugin, 'Math');
		Assert.isTrue(math.contains('sin'));
		Assert.isFalse(math.contains('PI'));
		final string: Array<String> = TypingService.standardModuleFunctions(plugin, 'String');
		Assert.isTrue(string.contains('fromCharCode'));
		Assert.isFalse(string.contains('charAt'));
		Assert.equals(0, TypingService.standardModuleFunctions(plugin, 'haxe.rtti.CType').length);
		Assert.stringContains('typed switch', alternatives[0].message);
		Assert.stringContains('typed factory', alternatives[1].message);
		final mainAlias: String = 'import Reflect.Reflect as R; class Main { static function main() R.field({key: 1}, "key"); }';
		Assert.same(['Reflect.field'], names(CheckFixture.violations(new AvoidReflection(), mainAlias)));
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-STATIC')
	public function testStaticImportsReportTheirDeclaredNames(): Void {
		final src: String =
			'import Type.getClass as klass; import Reflect.field; class C { function f(v: Dynamic): Void { klass(v); field(v, "key"); } }';
		final std: String = StdResolver.stdDir() ?? '';
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: src }];
		for (module in ['Type', 'Reflect']) {
			final path: String = '$std/$module.hx';
			files.push({ file: path, source: File.getContent(path) });
		}
		Assert.same(['Type.getClass', 'Reflect.field'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
		files[0].source = 'import Type.getClass as klass; class C { function f(v: Dynamic) { klass(v); } }';
		Assert.same(['Type.getClass'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
		files[0].source = 'import Reflect.field; import Math.sin; class C { function f(v: Dynamic) { field(v, "key"); sin(0); } }';
		final math: String = '$std/Math.hx';
		files.push({ file: math, source: File.getContent(math) });
		Assert.same(['Reflect.field'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
		files[0].source = 'class C { function f(v: Dynamic) { Type.getClass(v); Reflect.field(v, "key"); } }';
		Assert.same(['Type.getClass', 'Reflect.field'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
		files[0].source = 'import Reflect.field; class C { function f(v: Dynamic) { var field = (x, y) -> null; field(v, "key"); } }';
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), files).length);
		final custom: Array<{ file: String, source: String }> = [
			{ file: 'C.hx', source: 'import Reflect.field; class C { function f() { field(1, 2); } }' },
			{ file: 'Reflect.hx', source: 'class Reflect { public static function field(a: Int, b: Int): Int return a; }' }
		];
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), custom).length);
		custom[0].source = 'import Reflect; class C { function f() { Reflect.field(1, 2); } }';
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), custom).length);
		files[0].source = 'import Reflect.field; using Reflect; class C { function f(x: Dynamic) { x.field("key"); field(x, "key"); } }';
		Assert.same(['Reflect.field'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-SHADOW')
	public function testShadowedReceiversAndMacroTypeAreOtherBindings(): Void {
		final local: String = 'class C { function f(Reflect: Dynamic): Void { Reflect.field(null, "x"); Type.getClass(null); } }';
		Assert.same(['Type.getClass'], names(CheckFixture.violations(new AvoidReflection(), local)));
		final macroType: String = 'import haxe.macro.Type; class C { function f() { Type.getClass(null); Reflect.isFunction(null); } }';
		Assert.same(['Reflect.isFunction'], names(CheckFixture.violations(new AvoidReflection(), macroType)));
		final customType: String = 'class Reflect { public static function field(a: Int, b: Int): Int return a; } '
			+ 'class C { function f() { Reflect.field(1, 2); } }';
		Assert.equals(0, CheckFixture.violations(new AvoidReflection(), customType).length);
		final field: String = 'class C { var Reflect: Dynamic; function f() { Reflect.field(null, "x"); Type.getClass(null); } }';
		Assert.same(['Type.getClass'], names(CheckFixture.violations(new AvoidReflection(), field)));
		final moduleField: String = 'var Reflect: Dynamic; class C { function f() { Reflect.field(null, "x"); Type.getClass(null); } }';
		Assert.same(['Type.getClass'], names(CheckFixture.violations(new AvoidReflection(), moduleField)));
		final receiver: String = 'class C { function f(v: Dynamic) { v.Reflect.field(v, "key"); Type.getClass(v); } }';
		Assert.same(['Type.getClass'], names(CheckFixture.violations(new AvoidReflection(), receiver)));
		final inherited: String = 'class Base { public var Reflect: Dynamic; }'
			+ ' class C extends Base { function f() { Reflect.field(null, "x"); Type.getClass(null); } }';
		Assert.same(['Type.getClass'], names(CheckFixture.violations(new AvoidReflection(), inherited)));
		final conditional: String = '#if custom\nvar Reflect: Dynamic;\nclass Custom { function f() Reflect.field(null, "x"); }\n'
			+ '#else\nclass C { function f() Reflect.field(null, "x"); }\n#end';
		final live: Array<Violation> = CheckFixture.violations(new AvoidReflection(), conditional);
		Assert.same(['Reflect.field'], names(live));
		Assert.equals(conditional.lastIndexOf('Reflect.field'), live[0].span?.from);
		final ambiguous: Array<{ file: String, source: String }> = [
			{
				file: 'C.hx',
				source: '#if custom\nimport other.Type;\n#end\nclass C { function f() { Type.getClass(null); Reflect.isFunction(null); } }'
			},
			{ file: 'other/Type.hx', source: 'package other; class Type { public static function getClass(x: Dynamic) return null; }' }
		];
		Assert.same(['Reflect.isFunction'], names(CheckFixture.violationsIn(new AvoidReflection(), ambiguous)));
		final stdType: String = '${StdResolver.stdDir() ?? ''}/Type.hx';
		ambiguous.push({ file: stdType, source: File.getContent(stdType) });
		Assert.same(['Reflect.isFunction'], names(CheckFixture.violationsIn(new AvoidReflection(), ambiguous)));

		final importedValue: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: 'import Holder.Reflect; class Main { static function main() Reflect.field("key"); }' },
			{ file: 'Holder.hx', source: 'class Holder { public static final Reflect = { field: (name: String) -> name }; }' }
		];
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), importedValue).length);
		TempDir.with(dir -> {
			File.saveContent(dir.file('Reflect.hx'), 'class Reflect { public static function field(a: Int, b: Int): Int return a; }');
			final source: String = 'import Reflect; class Main { static function main() Reflect.field(1, 2); }';
			Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), [{ file: dir.file('Main.hx'), source: source }]).length);
		});
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-GUARD')
	public function testMacroOnlyBranchesAndModulesAreSkipped(): Void {
		final src: String = '#if macro\nclass Helper { function f() return Type.getClass(null); }\n'
			+ '#else\nclass C { function f(): Void {\n#if (macro || debug)\nReflect.fields(null);\n'
			+ '#elseif (!macro && js)\nType.getClass(null);\n#else\nType.getEnum(null);\n#end\n} }\n#end';
		Assert.same(['Reflect.fields', 'Type.getClass', 'Type.getEnum'], names(CheckFixture.violations(new AvoidReflection(), src)));
		final module: String = '#if (debug && macro)\nclass C { function f() return Type.getClass(null); }\n#end';
		Assert.equals(0, CheckFixture.violations(new AvoidReflection(), module).length);
		final text: String = 'class C { function f() { var x = "\n#if macro\n"; Reflect.field(null, "x"); var y = "\n#end\n"; } }';
		Assert.same(['Reflect.field'], names(CheckFixture.violations(new AvoidReflection(), text)));
		final surrounded: String =
			'class C { function f() {\nType.getClass(null);\n#if macro\nReflect.field(null, "x");\n#end\nReflect.fields(null);\n} }';
		Assert.same(['Type.getClass', 'Reflect.fields'], names(CheckFixture.violations(new AvoidReflection(), surrounded)));
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-MACRO')
	public function testMacroFunctionsAreSkipped(): Void {
		final src: String = 'class C { static macro function build() { Type.getClass(null); return macro null; } '
			+ 'static function run() { return Reflect.isFunction(null); } }';
		Assert.same(['Reflect.isFunction'], names(CheckFixture.violations(new AvoidReflection(), src)));
		final quoted: String = 'class C { function f() { var e = macro Reflect.field(null, "x"); '
			+ 'var t = macro class Quote { function f() return Type.getClass(null); }; Reflect.isFunction(null); } }';
		final raw: Array<Violation> = new AvoidReflection().run([{ file: 'C.hx', source: quoted }], new HaxeQueryPlugin());
		Assert.same(['Reflect.isFunction'], names(raw));
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-ALLOW')
	public function testAllowEntriesCanNameAPathMemberOrBoth(): Void {
		final src: String = 'class C { function f() { Type.getClass(this); Reflect.fields(this); Type.getClassName(null); } }';
		final config: LintConfig = LintConfig.parse(
			'{"rules":{"avoid-reflection":{"allow":[{"path":"Boundary.hx","reason":"discovers test fixtures"},{"member":"Type.getClass",'
			+ '"reason":"bridges a host API"},{"path":"C.hx","member":"Reflect.fields","reason":"lists serialized fields"}]}}}'
		);
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Boundary.hx', source: src },
			{ file: 'C.hx', source: src },
			{ file: 'Other.hx', source: src }
		];
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), files, _ -> config);
		Assert.same(['Type.getClassName', 'Reflect.fields', 'Type.getClassName'], names(found));
		Assert.same(['C.hx', 'Other.hx', 'Other.hx'], found.map(v -> v.file));
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-REASON')
	public function testAllowEntriesRequireAReason(): Void {
		final config: LintConfig = LintConfig.parse(
			'{"rules":{"avoid-reflection":{"allow":[{"member":"Type.getClass"},{"path":"C.hx","reason":"  "},'
			+ '{"reason":"missing selector"},{"path":1,"member":"Type.getClass","reason":"invalid path"},"Type.getClass"]}}}'
		);
		final files: Array<{ file: String, source: String }> = [{
			file: 'C.hx',
			source: 'class C { function f() return Type.getClass(this); }'
		}];
		Assert.same(['Type.getClass'], names(CheckFixture.violationsIn(new AvoidReflection(), files, _ -> config)));
	}

	public function testRegisteredAsAnOptInReportOnlyRule(): Void {
		CheckFixture.assertRegistered('avoid-reflection');
		Assert.isTrue(Std.isOfType(new AvoidReflection(), DefaultOff));
		Assert.isTrue(Std.isOfType(new AvoidReflection(), NoAutofix));
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-EXTENSION')
	public function testUsingReflectRespectsReceiverMembers(): Void {
		final std: String = '${StdResolver.stdDir() ?? ''}/Reflect.hx';
		final source: String = 'using Reflect; class Main { static function main() {var obj = { key: 1 }; obj.field("key"); var own = {'
			+ ' field: (name: String) -> name }; own.field("key"); new Instance().field("key"); new Empty().field("key");'
			+ '} } class Instance { public function new() {} public function field(name: String): String return name; }'
			+ 'class Empty { public function new() {} }';
		final files: Array<{ file: String, source: String }> =
			[{ file: 'Main.hx', source: source }, { file: std, source: File.getContent(std) }];
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), files);
		Assert.same(['Reflect.field', 'Reflect.field'], names(found));
		Assert.equals(source.indexOf('obj.field'), found[0].span?.from);
		Assert.equals(source.indexOf('new Empty().field'), found[1].span?.from);
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-MACRO-IMPORT')
	public function testMacroImportCannotShadowRuntimeType(): Void {
		final std: String = '${StdResolver.stdDir() ?? ''}/Type.hx';
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Main.hx',
				source: '#if macro\nimport other.Type;\n#end\n'
					+ 'class Main { static function main() Type.getClass(new Main()); public function new() {} }'
			},
			{ file: 'other/Type.hx', source: 'package other; class Type { public static function getClass(v: Dynamic): Int return 0; }' },
			{ file: std, source: File.getContent(std) }
		];
		Assert.same(['Type.getClass'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
	}

	@:pin('control')
	@:killer('M-AVOID-REFLECTION-MACRO-REACH')
	public function testOnlyMacroReachSuppressesAnotherModule(): Void {
		final entry: String =
			'class MacroEntry { public static macro function check(): haxe.macro.Expr {CompileTimeHelper.check(); return macro true; } }';
		final helper: String = 'class CompileTimeHelper { public static function check(): Bool return Reflect.hasField({key: 1}, "key"); }';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: 'class Main { static function main() MacroEntry.check(); }' },
			{ file: 'MacroEntry.hx', source: entry },
			{ file: 'CompileTimeHelper.hx', source: helper }
		];
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), files).length);
		files[0].source = 'class Main { static function main() { MacroEntry.check(); CompileTimeHelper.check(); } }';
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), files);
		Assert.same(['Reflect.hasField'], names(found));
		Assert.equals('CompileTimeHelper.hx', found[0].file);
	}

	public function testMacroDependenciesRespectRuntimeRootsAndTypeReferences(): Void {
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Driver.hx',
				source: 'import helpers.Aliased as Alias; class Driver { static macro function generate(): haxe.macro.Expr { var a: Alias; '
					+ 'var b: helpers.Qualified; var c: LocalType; StaticHelper.touch(); Startup.touch(); return macro true; } }'
			},
			{ file: 'helpers/Aliased.hx', source: 'package helpers; class Aliased { static function f() Reflect.isFunction(null); }' },
			{ file: 'helpers/Qualified.hx', source: 'package helpers; class Qualified { static function f() Reflect.isFunction(null); }' },
			{ file: 'LocalType.hx', source: 'class LocalType { static function f() Reflect.isFunction(null); }' },
			{
				file: 'StaticHelper.hx',
				source: 'class StaticHelper { function main() Reflect.isFunction(null); public static function touch() {} }'
			},
			{
				file: 'Startup.hx',
				source: 'class Startup { static function main() Reflect.isFunction(null); public static function touch() {} }'
			}
		];
		Assert.same(['Startup.hx'], CheckFixture.violationsIn(new AvoidReflection(), files).map(v -> v.file));
		files[0].source += ' class Runtime { static function use(a: Alias, b: helpers.Qualified, c: LocalType) {} }';
		final reported: Array<String> = CheckFixture.violationsIn(new AvoidReflection(), files).map(v -> v.file);
		reported.sort(Compare.compareString);
		Assert.same(['LocalType.hx', 'Startup.hx', 'helpers/Aliased.hx', 'helpers/Qualified.hx'], reported);
	}

	public function testMacroDependencyWithTwoFilesAndOnlyOneRuntimePath(): Void {
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Driver.hx',
				source: 'class Driver { static macro function generate(): haxe.macro.Expr { Target.touch(); return macro true; } }'
			},
			{ file: 'Target.hx', source: 'class Target { public static function touch() {} static function f() Type.getClass(null); }' }
		];
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), files).length);
		files[0].source += ' class Runtime { static function run(Target: { function touch(): Void; }) Target.touch(); }';
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), files).length);
		files[0].source += ' class OtherRuntime { static function run() Target.touch(); }';
		Assert.same(['Type.getClass'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
	}

	public function testMacroImportsReachTheirActualModules(): Void {
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Driver.hx',
				source: 'import helpers.Direct.touch as touch; import helpers.Plain.ping;\n#if macro\n'
					+ 'using helpers.Extensions;\nimport helpers.Wild.*;\n#end\n'
					+ 'class Driver { static macro function generate(): haxe.macro.Expr { touch(); ping(); return macro true; } }'
			},
			{
				file: 'helpers/Direct.hx',
				source: 'package helpers; class Direct { public static function touch() {} static function f() Type.getClass(null); }'
			},
			{
				file: 'helpers/Plain.hx',
				source: 'package helpers; class Plain { public static function ping() {} static function f() Type.getClass(null); }'
			},
			{
				file: 'helpers/Extensions.hx',
				source: 'package helpers; class Extensions { public static function next(value: String) return value; '
					+ 'static function f() Type.getClass(null); }'
			},
			{
				file: 'helpers/Wild.hx',
				source: 'package helpers; class Wild { public static function wildOnly() {} static function f() Type.getClass(null); }'
			}
		];
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), files).length);
		files[0].source += ' class Runtime { static function run() { touch(); ping(); } }';
		final reported: Array<String> = CheckFixture.violationsIn(new AvoidReflection(), files).map(v -> v.file);
		reported.sort(Compare.compareString);
		Assert.same(['helpers/Direct.hx', 'helpers/Plain.hx'], reported);
	}

	public function testGuardedExtensionImportsAndReceiverShapes(): Void {
		final std: String = StdResolver.stdDir() ?? '';
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Main.hx',
				source: '#if macro\nusing Reflect;\n#end\nclass Main { static function f() { ({ key: 1 }).field("key"); } }'
			},
			{ file: '$std/Reflect.hx', source: File.getContent('$std/Reflect.hx') }
		];
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), files).length);
		files[0].source = 'using Reflect; class Main { static function f(value: Dynamic) { '
			+ '({ key: 1 }).field("key"); value.field("key"); ({ field: (name: String) -> name }).field("key"); } }';
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), files);
		Assert.same(['Reflect.field'], names(found));
		Assert.equals(files[0].source.indexOf('({ key: 1 })'), found[0].span?.from);
	}

	public function testSiblingBranchImportsCannotResolveCalls(): Void {
		final std: String = StdResolver.stdDir() ?? '';
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Main.hx',
				source: '#if feature\nimport Reflect as R;\n#else\nimport Other as R;\n#end\n'
					+ 'class Main { static function f() {\n#if feature\nR.field(null, "key");\n#else\nR.field(null, "key");\n#end\n} }'
			},
			{ file: 'Other.hx', source: 'class Other { public static function field(value: Dynamic, key: String) return value; }' },
			{ file: '$std/Reflect.hx', source: File.getContent('$std/Reflect.hx') }
		];
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), files);
		Assert.same(['Reflect.field'], names(found));
		Assert.equals(files[0].source.indexOf('R.field'), found[0].span?.from);
	}

	public function testMacroSelfCallsAndRuntimeQuotationsLeaveTheirOwnScopes(): Void {
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Driver.hx',
				source: 'class Driver { static macro function generate(): haxe.macro.Expr { Driver.helper(); Target.touch(); '
					+ 'return macro true; } static function helper() {} static function runtime() { '
					+ 'var expr = macro Target.touch(); Reflect.isFunction(expr); } }'
			},
			{ file: 'Target.hx', source: 'class Target { public static function touch() {} static function f() Type.getClass(null); }' }
		];
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), files);
		Assert.same(['Reflect.isFunction'], names(found));
		Assert.equals('Driver.hx', found[0].file);
	}

	public function testBuildMetadataAndOrdinaryMetadataReachDifferentModules(): Void {
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Driver.hx', source: '@:build(helpers.Generator.build()) @:fixture(helpers.Runtime.touch()) class Driver {}' },
			{
				file: 'helpers/Generator.hx',
				source: 'package helpers; class Generator { public static function build() { Reflect.fields(null); return null; } }'
			},
			{
				file: 'helpers/Runtime.hx',
				source: 'package helpers; class Runtime { public static function touch() Reflect.isFunction(null); }'
			}
		];
		Assert.same(['Reflect.isFunction'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
	}

	public function testOnlyMacroReportsOnlyFilesInTheScan(): Void {
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Driver.hx', source: '#if macro\nusing other.Extension;\n#end\nclass Driver {}' },
			{ file: 'other/Extension.hx', source: 'package other; class Extension {}' },
			{ file: 'Neighbor.hx', source: 'class Neighbor {}' }
		];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final index: SymbolIndex = CheckFixture.index(files, plugin);
		Assert.isTrue(HaxeMacroReach.onlyMacro(files, plugin, index).exists('other/Extension.hx'));
		Assert.isFalse(HaxeMacroReach.onlyMacro([files[0], files[2]], plugin, index).exists('other/Extension.hx'));
	}

	public function testStandardTypeResolutionUsesTheIndexedModuleAndResolutionScope(): Void {
		final source: String = 'import Type.ValueType as V; class Main {}';
		final files: Array<{ file: String, source: String }> = [{ file: 'Main.hx', source: source }];
		final bare: GrammarPlugin = new HaxeQueryPlugin();
		final index: SymbolIndex = SymbolIndex.build(files, bare);
		final fi: FileInfo = index.fileInfo('Main.hx') ?? throw 'missing Main.hx';
		Assert.equals('Reflect', TypingService.standardMainAt('Reflect', fi, source.length, index, bare, _ -> true));
		Assert.isNull(TypingService.standardMainAt('V', fi, source.length, index, bare, _ -> true));
		Assert.isNull(index.refs.names.importedTypes('haxe.ds.Option'));
		final subtype: Array<ResolvedType> = index.refs.names.importedTypes('Type.ValueType', fi) ?? [];
		Assert.same(['ValueType'], subtype.map(d -> d.type.name));

		final scoped: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		scoped.setResolutionScope({
			declared: true,
			sources: () -> {
				report: files,
				projectRoots: [],
				library: new LibrarySources([{ file: 'dependency/Type.hx', source: 'class Type {}' }])
			}
		});
		final scopedIndex: SymbolIndex = SymbolIndex.build(files, scoped);
		final scopedFile: FileInfo = scopedIndex.fileInfo('Main.hx');
		Assert.equals('Reflect', TypingService.standardMainAt('Reflect', scopedFile, source.length, scopedIndex, scoped, _ -> true));
		Assert.isNull(TypingService.standardMainAt('Type', scopedFile, source.length, scopedIndex, scoped, _ -> true));
		Assert.isNull(scopedIndex.refs.names.importedTypes('Type', scopedFile));
		final scopedReflect: Array<ResolvedType> = scopedIndex.refs.names.importedTypes('Reflect', scopedFile) ?? [];
		Assert.same(['Reflect'], scopedReflect.map(d -> d.type.name));

		final std: String = StdResolver.stdDir() ?? '';
		final indexedStd: Array<{ file: String, source: String }> = files.concat([{
			file: '$std/Type.hx',
			source: File.getContent('$std/Type.hx')
		}]);
		final stdIndex: SymbolIndex = SymbolIndex.build(indexedStd, bare);
		final stdFrom: FileInfo = stdIndex.fileInfo('Main.hx');
		Assert.equals('Type', TypingService.standardMainAt('Type', stdFrom, source.length, stdIndex, bare, _ -> true));
		Assert.isNull(TypingService.standardMainAt('V', stdFrom, source.length, stdIndex, bare, _ -> true));
		final stdFile: FileInfo = stdIndex.fileInfo('$std/Type.hx');
		Assert.equals('Reflect', TypingService.standardMainAt('Reflect', stdFile, 0, stdIndex, bare, _ -> true));
	}

	public function testLiteralReceiversRequireAnUnshadowedDynamicParameter(): Void {
		final source: String = 'class Extensions { public static function accepts(v: Dynamic) {} public static function constrained(v: '
			+ 'Dynamic<String>) {} public static function generic<Dynamic>(v: Dynamic) {} public static function '
			+ 'concrete(v: String) {} } class GenericHost<Dynamic> { public static function constrained(v: Dynamic) {} }';
		final index: SymbolIndex = CheckFixture.index([{ file: 'Extensions.hx', source: source }]);
		final host: ResolvedType = index.refs.findDeclaredType('Extensions.hx', 'Extensions') ?? throw 'missing Extensions';
		final genericHost: ResolvedType = index.refs.findDeclaredType('Extensions.hx', 'GenericHost') ?? throw 'missing GenericHost';
		final structural: StructuralTypes = index.typing.structural;
		final accepts: MemberInfo = host.type.members.filter(m -> m.name == 'accepts')[0] ?? throw 'missing accepts';
		Assert.equals(ArgumentFit.Fits, structural.literalReceiverFitsParameter(accepts, host));
		for (name in ['constrained', 'generic', 'concrete']) {
			final member: MemberInfo = host.type.members.filter(m -> m.name == name)[0] ?? throw 'missing extension';
			Assert.equals(ArgumentFit.MayFit, structural.literalReceiverFitsParameter(member, host), name);
		}
		Assert.equals(ArgumentFit.MayFit, structural.literalReceiverFitsParameter(genericHost.type.members[0], genericHost));
	}

	public function testBareLibraryCallsAndMembersFromDifferentApis(): Void {
		final std: String = StdResolver.stdDir() ?? '';
		final source: String = 'class Reflect { public static function field(v: Dynamic, f: String) return v; '
			+ 'static function run() { field(null, "x"); Reflect.field(null, "x"); Type.field(null, "x"); } }';
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), [{ file: '$std/Reflect.hx', source: source }]);
		Assert.same(['Reflect.field'], names(found));
		Assert.equals(source.indexOf('Reflect.field'), found[0].span?.from);
	}

	public function testSiteFilteredCalleesPreserveMembersAndTypedExtensionFallbacks(): Void {
		final std: String = StdResolver.stdDir() ?? '';
		final source: String = 'using Reflect; using Other; class Main { static function f() { '
			+ 'new Token().field("a"); new Own().field("b"); var record = ({ key: 1 }); record.field("c"); } } '
			+ 'class Token { public function new() {} } class Own { public function new() {} public function field(k: String) return k; }';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: source },
			{ file: 'Other.hx', source: 'class Other { public static function field(s: Main.Own, k: String) return k; }' },
			{ file: '$std/Reflect.hx', source: File.getContent('$std/Reflect.hx') }
		];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		final index: SymbolIndex = CheckFixture.index(files, plugin);
		final binder: OperandBinder = OperandBinder.forFile(plugin, 'Main.hx', source, tree, index) ?? throw 'missing operand binder';
		final resolver: CalleeResolver = binder.callees();
		final own: QueryNode = expressionAt(tree, 'FieldAccess', source.indexOf('new Own().field'));
		final typed: QueryNode = expressionAt(tree, 'FieldAccess', source.indexOf('new Token().field'));
		final literal: QueryNode = expressionAt(tree, 'FieldAccess', source.indexOf('record.field'));
		final ownCallee: ResolvedCallee = resolver.resolve(own, _ -> true) ?? throw 'missing instance method';
		Assert.equals('Own', ownCallee.host.type.name);
		Assert.isFalse(ownCallee.extension);
		final extension: ResolvedCallee = resolver.resolve(typed, _ -> true) ?? throw 'missing applicable extension';
		Assert.equals('Reflect', extension.host.type.name);
		Assert.isTrue(extension.extension);
		Assert.isNull(resolver.resolve(typed, _ -> false));
		final literalCallee: ResolvedCallee = resolver.resolve(literal, imp -> imp.raw == 'Reflect') ?? throw 'missing literal extension';
		Assert.equals('Reflect', literalCallee.host.type.name);
		Assert.isTrue(literalCallee.extension);
	}

	public function testImportLivenessUsesTheImportFromItsOwnFile(): Void {
		final source: String = 'import Reflect;\n#if one\nimport First;\n#else\nimport Second;\n#end\nclass Main {}';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: source },
			{ file: 'ambient/Env.hx', source: 'import Type; class Env {}' }
		];
		final index: SymbolIndex = CheckFixture.index(files);
		final fi: FileInfo = index.fileInfo('Main.hx') ?? throw 'missing Main.hx';
		final ambient: FileInfo = index.fileInfo('ambient/Env.hx') ?? throw 'missing Env.hx';
		fi.ambientImports = [{ file: ambient.file, imports: ambient.imports }];
		final first: Int = source.indexOf('import First;');
		final keep: ImportFilter = ImportBindings.liveAt(fi, index.refs.names, first, span -> span.from >= first);
		Assert.same(['First'], [ for (imp in fi.imports) if (keep(imp)) imp.raw ]);
		Assert.same(['Type'], [ for (imp in ambient.imports) if (keep(imp)) imp.raw ]);
	}

	public function testValueDoorsDistinguishLiveModuleValuesFromOutOfScopeConstructors(): Void {
		final source: String = '#if macro\nvar Reflect = null;\n#else\nclass Main { static function f() Reflect.field(null, "k"); }\n#end';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: source },
			{ file: 'Other.hx', source: 'enum Other { Reflect; }' }
		];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		final index: SymbolIndex = CheckFixture.index(files, plugin);
		final fi: FileInfo = index.fileInfo('Main.hx') ?? throw 'missing Main.hx';
		final at: Int = source.indexOf('Reflect.field');
		final ident: QueryNode = expressionAt(tree, 'IdentExpr', at);
		final span: Span = ident.span ?? throw 'missing receiver span';
		final local: SymbolIndex = CheckFixture.index(files.slice(0, 1), plugin);
		final localFile: FileInfo = local.fileInfo('Main.hx') ?? throw 'missing local Main.hx';
		Assert.isFalse(ValueDoors.bindsNoValue(ident, 'Reflect', span, localFile, tree, plugin.refShape(), localFile.file, local));
		Assert.isTrue(ValueDoors.bindsNoValue(
			ident, 'Reflect', span, fi, tree, plugin.refShape(), fi.file, index, 'Reflect', field -> field.from > at
		));
	}

	public function testUnindexedImportsAndSiblingFieldsKeepReflectionUnproven(): Void {
		final source: String =
			'import missing.UnknownType as Reflect; class Main { static function f() { Reflect.field(null, "k"); Type.getClass(null); } }';
		Assert.equals(0, CheckFixture.violations(new AvoidReflection(), source).length);
		final sibling: String = 'class Main { static function f() { Reflect.field(null, "k"); Type.getClass(null); } } '
			+ 'class Other { static var Reflect: Dynamic; }';
		Assert.same(['Type.getClass'], names(CheckFixture.violations(new AvoidReflection(), sibling)));
		final std: String = StdResolver.stdDir() ?? '';
		final withReflect: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: sibling },
			{ file: '$std/Reflect.hx', source: File.getContent('$std/Reflect.hx') }
		];
		Assert.same(['Type.getClass'], names(CheckFixture.violationsIn(new AvoidReflection(), withReflect)));
		final macroValue: String = 'class Main { static function f() Reflect.field(null, "k"); }\n#if macro\nvar Reflect: Dynamic;\n#end';
		Assert.same(['Reflect.field'], names(CheckFixture.violations(new AvoidReflection(), macroValue)));
	}

	public function testOnlyMacroFollowsGuardedAliasesAndTerminatesOnCycles(): Void {
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Driver.hx',
				source: '#if feature\nimport other.Helper as Guarded;\n#end\nimport other.AliasTarget as Named; class Driver {'
					+ ' static macro function f(): haxe.macro.Expr { var x: Guarded; Named.touch(); return macro true; } }'
			},
			{
				file: 'other/Helper.hx',
				source: 'package other; class Helper { public static function f() { other.Peer.touch(); return Type.getClass(null); } }'
			},
			{
				file: 'other/Peer.hx',
				source: 'package other; class Peer { public static function touch() { other.Helper.f(); Reflect.isFunction(null); } }'
			},
			{
				file: 'other/AliasTarget.hx',
				source: 'package other; class AliasTarget { public static function touch() Reflect.fields(null); }'
			}
		];
		Assert.equals(0, CheckFixture.violationsIn(new AvoidReflection(), files).length);
	}

	public function testIndexedStandardTypesCannotOverrideUnreadableOrLocalModules(): Void {
		final std: String = StdResolver.stdDir() ?? '';
		final source: String = 'import Reflect as R; class Main {}';
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final stdFile: String = '$std/Reflect.hx';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: source },
			{ file: 'failed/Reflect.hx', source: 'class {' },
			{ file: stdFile, source: File.getContent(stdFile) }
		];
		final skipped: SymbolIndex = SymbolIndex.build(files.slice(0, 2), plugin);
		final from: FileInfo = skipped.fileInfo('Main.hx') ?? throw 'missing Main.hx';
		Assert.isTrue(skipped.skippedFiles().contains('failed/Reflect.hx'));
		Assert.isNull(skipped.refs.names.importedTypes('Reflect', from));
		final indexed: SymbolIndex = SymbolIndex.build(files, plugin);
		final indexedFile: FileInfo = indexed.fileInfo('Main.hx') ?? throw 'missing Main.hx';
		Assert.isNull(TypingService.standardMainAt('R', indexedFile, source.length, indexed, plugin, _ -> true));

		TempDir.with(dir -> {
			File.saveContent(dir.file('Reflect.hx'), 'class Reflect {}');
			final localPath: String = dir.file('Main.hx');
			final local: SymbolIndex = SymbolIndex.build([{ file: localPath, source: source }, files[2]], plugin);
			final localFile: FileInfo = local.fileInfo(localPath) ?? throw 'missing local Main.hx';
			Assert.isNull(TypingService.standardMainAt('R', localFile, source.length, local, plugin, _ -> true));
			final outside: SymbolIndex = SymbolIndex.build([{ file: localPath, source: source }], plugin);
			final outsideFile: FileInfo = outside.fileInfo(localPath) ?? throw 'missing local fallback';
			Assert.isNull(outside.refs.names.importedTypes('Reflect', outsideFile));
		});
	}

	public function testUnknownPackagesDoNotLicenseStandardShortNames(): Void {
		final source: String = 'import unreadable.*; class Main { static function f() Reflect.field(null, "k"); }';
		Assert.equals(0, CheckFixture.violations(new AvoidReflection(), source).length);
		final guarded: String =
			'#if custom\nimport Reflect;\n#end\nimport unreadable.*; class Main { static function f() Reflect.field(null, "k"); }';
		Assert.equals(0, CheckFixture.violations(new AvoidReflection(), guarded).length);
	}

	public function testValueImportChecksUseTheSelectedHostAndFilter(): Void {
		final files: Array<{ file: String, source: String }> = [
			{ file: 'UseStatic.hx', source: 'import Holder.lookup; class UseStatic {}' },
			{ file: 'UseAlias.hx', source: 'import Holder.lookup as findIt; class UseAlias {}' },
			{ file: 'UseWild.hx', source: 'import Holder.*; class UseWild {}' },
			{ file: 'UseQualified.hx', source: 'import Holder.Holder.*; class UseQualified {}' },
			{ file: 'UseUnknown.hx', source: 'import Type.ValueType.*; class UseUnknown {}' },
			{ file: 'Holder.hx', source: 'class Holder { public static function lookup() return 1; } enum Other { Reflect; }' }
		];
		final index: SymbolIndex = CheckFixture.index(files);
		final usesStatic: FileInfo = index.fileInfo('UseStatic.hx') ?? throw 'missing static importer';
		final usesWild: FileInfo = index.fileInfo('UseWild.hx') ?? throw 'missing wildcard importer';
		final usesQualified: FileInfo = index.fileInfo('UseQualified.hx') ?? throw 'missing qualified importer';
		final usesUnknown: FileInfo = index.fileInfo('UseUnknown.hx') ?? throw 'missing unreadable importer';
		Assert.isTrue(index.values.mayImportValueBesideType(usesStatic, 'lookup', 0, 'Lookup'));
		Assert.isFalse(index.values.mayImportValueBesideType(usesStatic, 'lookup', 0, 'Lookup', _ -> false));
		Assert.isFalse(index.values.mayImportValueBesideType(usesWild, 'Reflect', 0, 'Reflect'));
		Assert.isFalse(index.values.mayImportValueBesideType(usesQualified, 'Reflect', 0, 'Reflect'));
		Assert.isTrue(index.values.mayImportValueBesideType(usesQualified, 'Reflect'));
		Assert.isTrue(index.values.mayImportValueBesideType(usesUnknown, 'Reflect', 0, 'Reflect'));
		final usesAlias: FileInfo = index.fileInfo('UseAlias.hx') ?? throw 'missing alias importer';
		final statement: ImportInfo = usesAlias.imports[0];
		usesAlias.imports[0] = {
			raw: statement.raw,
			kind: statement.kind,
			alias: statement.alias,
			aliasTarget: null,
			aliasKeyword: statement.aliasKeyword,
			span: statement.span,
			guarded: statement.guarded
		};
		Assert.isTrue(index.values.mayImportValueBesideType(usesAlias, 'findIt'));
	}

	public function testATypeNameIsNotAProvenInstanceForExtensionResolution(): Void {
		final std: String = StdResolver.stdDir() ?? '';
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Main.hx',
				source: 'using Reflect; class Main { static function f() { Token.field("k"); Type.getClass(null); } } class Token {}'
			},
			{ file: '$std/Reflect.hx', source: File.getContent('$std/Reflect.hx') }
		];
		Assert.same(['Type.getClass'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
	}

	public function testAmbientUsingIsOutsideTheImportingFilesMacroRegion(): Void {
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Driver.hx',
				source: '#if macro\nclass MacroBody { static function f() return "separate source offsets"; }\n#end\nclass Driver {}'
			},
			{ file: 'MacroRoot.hx', source: '#if macro\nusing other.Extension;\n#end\nclass MacroRoot {}' },
			{ file: 'other/Extension.hx', source: 'package other; class Extension {}' },
			{ file: 'setup/Env.hx', source: 'package setup; using other.Extension; class Env {}' }
		];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final index: SymbolIndex = CheckFixture.index(files, plugin);
		final report: Array<{ file: String, source: String }> = files.slice(0, 3);
		final driver: FileInfo = index.fileInfo('Driver.hx') ?? throw 'missing driver';
		final environment: FileInfo = index.fileInfo('setup/Env.hx') ?? throw 'missing environment';
		Assert.isTrue(HaxeMacroReach.onlyMacro(report, plugin, index).exists('other/Extension.hx'));
		driver.ambientImports = [{ file: environment.file, imports: environment.imports }];
		Assert.isFalse(HaxeMacroReach.onlyMacro(report, plugin, index).exists('other/Extension.hx'));
	}

	public function testOnlyFunctionDeclarationsTakeTheMacroModifier(): Void {
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Driver.hx', source: 'class Driver { macro var value = Helper.touch(); }' },
			{ file: 'Helper.hx', source: 'class Helper { public static function touch() return Type.getClass(null); }' }
		];
		Assert.same(['Type.getClass'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
	}

	public function testRuntimeTypeAliasDoesNotReadAMacroWildcardValue(): Void {
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Driver.hx',
				source: 'import helpers.AliasHost as Alias;\n#if macro\nimport helpers.Wild.*;\n#end\n'
					+ 'class Driver { static function f() Alias.touch(); }'
			},
			{
				file: 'helpers/AliasHost.hx',
				source: 'package helpers; class AliasHost { public static function touch() Reflect.isFunction(null); }'
			},
			{
				file: 'helpers/Wild.hx',
				source: 'package helpers; class Wild { public static var Alias: Dynamic; static function reflect() Type.getClass(null); }'
			}
		];
		final found: Array<Violation> = CheckFixture.violationsIn(new AvoidReflection(), files);
		Assert.same(['Reflect.isFunction'], names(found));
		Assert.equals('helpers/AliasHost.hx', found[0].file);
	}

	public function testFilteredCalleesReadGroupedModulesAndRejectAmbiguousReceivers(): Void {
		final source: String = 'import first.Choice; class Main { static function f() { (helpers.Owner).pick(); Choice.pick(); } }';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: source },
			{ file: 'helpers/Owner.hx', source: 'package helpers; class Owner { public static function pick() return 0; }' },
			{ file: 'first/Choice.hx', source: 'package first; class Choice { public static function pick() return 1; }' },
			{ file: 'alternate/first/Choice.hx', source: 'package first; class Choice { public static function pick() return 2; }' }
		];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		final index: SymbolIndex = CheckFixture.index(files, plugin);
		final binder: OperandBinder = OperandBinder.forFile(plugin, 'Main.hx', source, tree, index) ?? throw 'missing operand binder';
		final resolver: CalleeResolver = binder.callees();
		final grouped: QueryNode = expressionAt(tree, 'FieldAccess', source.indexOf('(helpers.Owner)'));
		final ambiguous: QueryNode = expressionAt(tree, 'FieldAccess', source.indexOf('Choice.pick'));
		final owner: ResolvedCallee = resolver.resolve(grouped, _ -> true) ?? throw 'missing grouped module member';
		Assert.equals('helpers.Owner', owner.host.file.module);
		Assert.isNull(resolver.resolve(grouped));
		Assert.equals(2, binder.receiverDecls(ambiguous.children[0])?.length);
		Assert.isNull(resolver.resolve(ambiguous, _ -> true));
	}

	public function testOutsideStandardMainRequiresAnExistingPublicDeclaration(): Void {
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final index: SymbolIndex = SymbolIndex.build([{ file: 'Consumer.hx', source: 'class Consumer {}' }], plugin);
		final file: FileInfo = index.fileInfo('Consumer.hx') ?? throw 'missing consumer';
		TempDir.with(dir -> {
			File.saveContent(dir.file('Std.hx'), 'extern class Std {}');
			File.saveContent(dir.file('FixtureVisible.hx'), 'class FixtureVisible {}');
			File.saveContent(dir.file('FixtureHidden.hx'), 'private class FixtureHidden {}');
			final previous: Null<String> = Sys.getEnv('HAXE_STD_PATH');
			useStandardRoot(dir.file('.'));
			final actual: Array<Null<String>> = try {
				[
					for (spelling in ['FixtureVisible', 'FixtureHidden', 'FixtureMissing'])
						TypingService.standardMainAt(spelling, file, 0, index, plugin, _ -> true)
				];
			} catch (exception: Exception) {
				useStandardRoot(previous);
				throw exception;
			};
			useStandardRoot(previous);
			Assert.same(['FixtureVisible', null, null], actual);
		});
	}

	public function testValueDoorsReadImportsAtTheFilteredUsePosition(): Void {
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final use: String = 'class Main { static function f() lookup.field("k"); }';
		for (guarded in [false, true]) {
			final source: String = 'import Missing.lookup; ' + (guarded ? '\n#if custom\nvar lookup: Dynamic;\n$use\n#end' : use);
			final index: SymbolIndex = CheckFixture.index([{ file: 'Main.hx', source: source }], plugin);
			final fi: FileInfo = index.fileInfo('Main.hx') ?? throw 'missing Main.hx';
			final tree: QueryNode = plugin.parseFile(source);
			final ident: QueryNode = expressionAt(tree, 'IdentExpr', source.indexOf('lookup.field'));
			final span: Span = ident.span ?? throw 'missing receiver span';
			Assert.equals(
				guarded,
				ValueDoors.bindsNoValue(
					ident, 'lookup', span, fi, tree, plugin.refShape(), fi.file, index, null, guarded ? _ -> false : null
				)
			);
		}
	}

	public function testOnlyStaticApiCallsAreReportedOnAStandardHost(): Void {
		final std: String = StdResolver.stdDir() ?? throw 'missing standard library';
		final source: String = 'class Main { static function run(value: Reflect) { value.field("x"); Reflect.fields(null); } }';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'Main.hx', source: source },
			{
				file: '$std/Reflect.hx',
				source: 'class Reflect { public function field(key: String) return key; public static function fields(value: Dynamic) '
					+ 'return []; }'
			}
		];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		final index: SymbolIndex = CheckFixture.index(files, plugin);
		final binder: OperandBinder = OperandBinder.forFile(plugin, 'Main.hx', source, tree, index) ?? throw 'missing operand binder';
		final instance: QueryNode = expressionAt(tree, 'FieldAccess', source.indexOf('value.field'));
		final target: ResolvedCallee = binder.callees().resolve(instance, _ -> true) ?? throw 'missing instance method';
		Assert.equals('Reflect', target.host.type.name);
		Assert.isFalse(target.extension);
		Assert.same(['Reflect.fields'], names(CheckFixture.violationsIn(new AvoidReflection(), files)));
	}

	private static function names(found: Array<Violation>): Array<String> {
		return found.map(v -> v.message.substring('Runtime reflection via '.length, v.message.indexOf('. ')));
	}

	private static function expressionAt(node: QueryNode, kind: String, at: Int): QueryNode {
		final pending: Array<QueryNode> = [node];
		while (pending.length > 0) {
			final next: QueryNode = pending.pop() ?? throw 'empty traversal';
			if (next.kind == kind && next.span?.from == at) return next;
			for (child in next.children) pending.push(child);
		}
		throw 'missing expression';
	}

	private static function useStandardRoot(root: Null<String>): Void {
		Sys.putEnv('HAXE_STD_PATH', root);
		StdResolver.resetCache();
		StdTypes.resetCache();
	}

}
