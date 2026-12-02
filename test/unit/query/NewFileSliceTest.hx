package unit.query;

#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end
import anyparse.query.Cli;
import anyparse.query.NewFile;
import haxe.ds.Either;
import unit.check.haxe.expressions.RefusingConstructsPlugin;
import unit.cli.CliFixture;

using StringTools;

/** A `NewFileSpec` as a test writes it: its fields as the texts a `--field` carries. */
typedef NewFileTexts = {

	final className: String;
	final pkg: String;
	final fields: Array<String>;

	@:optional
	final kind: String;

	@:optional
	final isFinal: Bool;

	@:optional
	final extendsList: Array<String>;

	@:optional
	final underlying: String;

	@:optional
	final fromList: Array<String>;

	@:optional
	final toList: Array<String>;

	@:optional
	final ifaceSimple: String;

	@:optional
	final ifaceModule: String;

	@:optional
	final ifaceSource: String;

	@:optional
	final bodiesRaw: String;

}

/**
 * Probe for `apq new` — deterministic file creation. The bulk drives
 * `NewFile.create` directly with in-memory interface sources (pure, no
 * filesystem, runs on every target): interface methods are stubbed with
 * their sliced signatures, `@@` bodies fill them, unfilled methods become
 * NotImplementedException stubs, the interface's imports + sibling sub-types
 * are carried so the result type-checks, and a `@@` section naming an unknown
 * method or an unparseable body is an `Err` with nothing produced. A handful
 * of `#if (sys || nodejs)` cases cover the CLI glue — interface resolution
 * from disk, the create-only refusal, and `--write`.
 *
 * Pure-path assertions match the writer's DEFAULT options (no hxformat.json
 * is discoverable for an in-memory source) — colons carry no surrounding
 * space (`x:T`), unlike the project style.
 */
class NewFileSliceTest extends Test {

	private static final IFACE: String = 'package p;\nimport a.B;\ntypedef T = { var v: Int; }\ninterface I {\n'
		+ '\tpublic function f(x: T): B;\n\tpublic function g(): Void;\n}\n';

	#if (sys || nodejs)
	private static var counter: Int = 0;
	#end

	/** Every interface method is stubbed with its exact signature when no body is given. */
	public function testStubsAllMethods(): Void {
		final res: NewFileResult = create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			ifaceSimple: 'I',
			ifaceModule: 'p.I',
			ifaceSource: IFACE
		});
		final text: String = okText(res);
		Assert.isTrue(text.contains('final class Impl implements I'));
		Assert.isTrue(text.contains('public function f(x:T):B'));
		Assert.isTrue(text.contains('public function g():Void'));
		Assert.isTrue(text.contains('NotImplementedException'));
		Assert.equals(2, res.stubbed.length);
	}

	/** A `@@ <method>` section fills that body; the others stay stubbed and are reported. */
	public function testBodiesFillMethods(): Void {
		final res: NewFileResult = create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			ifaceSimple: 'I',
			ifaceModule: 'p.I',
			ifaceSource: IFACE,
			bodiesRaw: '@@ g\ntrace("hi");'
		});
		final text: String = okText(res);
		Assert.isTrue(text.contains('trace("hi")'));
		Assert.equals(1, res.stubbed.length);
		Assert.equals('f', res.stubbed[0]);
	}

	/** The interface file's imports AND its sibling sub-types are carried; same-package interface is not imported. */
	public function testCarriesImportsAndSubTypes(): Void {
		final text: String = okText(create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			ifaceSimple: 'I',
			ifaceModule: 'p.I',
			ifaceSource: IFACE
		}));
		Assert.isTrue(text.contains('import a.B;'));
		Assert.isTrue(text.contains('import p.I.T;'));
		Assert.isFalse(text.contains('import p.I;'));
	}

	/** An interface in another package IS imported by the new file. */
	public function testCrossPackageImportsInterface(): Void {
		final text: String = okText(create({
			className: 'Impl',
			pkg: 'x',
			fields: [],
			ifaceSimple: 'I',
			ifaceModule: 'p.I',
			ifaceSource: IFACE
		}));
		Assert.isTrue(text.contains('import p.I;'));
	}

	/** A `@@` section naming no interface method is an error. */
	public function testUnknownSectionIsError(): Void {
		final res: NewFileResult = create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			ifaceSimple: 'I',
			ifaceModule: 'p.I',
			ifaceSource: IFACE,
			bodiesRaw: '@@ nope\nreturn null;'
		});
		Assert.isTrue(isErr(res));
	}

	/** An unparseable body fails the whole creation (writer round-trip rejects it). */
	public function testBadBodyIsError(): Void {
		final res: NewFileResult = create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			ifaceSimple: 'I',
			ifaceModule: 'p.I',
			ifaceSource: IFACE,
			bodiesRaw: '@@ g\nreturn (((;'
		});
		Assert.isTrue(isErr(res));
	}

	/** `--class` (no interface) emits a bare class carrying the verbatim fields. */
	public function testClassWithFields(): Void {
		final text: String = okText(create({ className: 'Box', pkg: 'p', fields: ['public final x: Int = 0;', 'public var y: String;'] }));
		Assert.isTrue(text.contains('final class Box {'));
		Assert.isFalse(text.contains('implements'));
		Assert.isTrue(text.contains('final x:Int = 0;'));
		Assert.isTrue(text.contains('var y:String;'));
	}

	/** A package-less target emits no `package` declaration. */
	public function testRootPackageHasNoPackageLine(): Void {
		final text: String = okText(create({ className: 'Root', pkg: '', fields: ['public final n: Int = 1;'] }));
		Assert.isFalse(text.contains('package'));
	}

	/** A created class is instantiable — a no-arg constructor is auto-emitted. */
	public function testEmitsConstructor(): Void {
		final text: String = okText(create({ className: 'Box', pkg: 'p', fields: [] }));
		Assert.isTrue(text.contains('public function new() {}'));
	}

	/** A `@@ doc` section becomes the class doc-comment. */
	public function testDocSection(): Void {
		final text: String = okText(create({
			className: 'Box',
			pkg: 'p',
			fields: [],
			bodiesRaw: '@@ doc\nA documented box.'
		}));
		Assert.isTrue(text.contains('/**'));
		Assert.isTrue(text.contains('A documented box.'));
	}

	/** A user-supplied constructor is not shadowed by the auto-emitted one. */
	public function testUserConstructorNotDuplicated(): Void {
		final text: String = okText(create({ className: 'Box', pkg: 'p', fields: ['public function new() { trace(1); }'] }));
		Assert.isTrue(text.contains('trace(1)'));
		Assert.isFalse(text.contains('new() {}'));
	}

	/** `--kind interface` emits an interface with super-interfaces, no constructor, no `final`. */
	public function testInterfaceKind(): Void {
		final text: String = okText(create({
			className: 'I',
			pkg: 'p',
			kind: 'interface',
			extendsList: ['Base'],
			fields: ['public function f(): Void;']
		}));
		Assert.isTrue(text.contains('interface I extends Base'));
		Assert.isTrue(text.contains('function f'));
		Assert.isFalse(text.contains('function new'));
		Assert.isFalse(text.contains('final class'));
		final several: String = okText(create({
			className: 'J',
			pkg: 'p',
			kind: 'interface',
			extendsList: ['Base', 'q.Other'],
			fields: ['public function f(): Void;', 'public function g(): Int;']
		}));
		Assert.isTrue(several.contains('import q.Other;'), several);
		Assert.isTrue(
			several.contains('interface J extends Base extends Other {\n\tpublic function f():Void;\n\tpublic function g():Int;\n}'),
			several
		);
	}

	/** `--kind enum` emits an enum carrying the given constructors. */
	public function testEnumKind(): Void {
		final text: String = okText(create({
			className: 'Color',
			pkg: 'p',
			kind: 'enum',
			fields: ['Red;', 'Rgb(r: Int, g: Int, b: Int);']
		}));
		Assert.isTrue(text.contains('enum Color {'));
		Assert.isTrue(text.contains('Red;'));
		Assert.isTrue(text.contains('Rgb('));
		Assert.isFalse(text.contains('function new'));
	}

	/** `--kind typedef` emits an anon-struct typedef from the fields, one field per line. */
	@:pin('control')
	@:killer('M-ALIAS-BODY-UNSPACED')
	public function testTypedefKind(): Void {
		final text: String = okText(create({
			className: 'Point',
			pkg: 'p',
			kind: 'typedef',
			fields: ['var x: Int;', 'var y: Int;']
		}));
		Assert.isTrue(text.contains('typedef Point = {'));
		Assert.isTrue(text.contains('var x:Int;\n\tvar y:Int;\n}'));
	}

	/** Bare fields (a trailing `,` taken as their separator, optional `?` kept) join with commas, so the struct is valid Haxe. */
	@:pin('control')
	@:killer('M-NEWFILE-STRUCT-FIELDS-UNSEPARATED')
	public function testTypedefFieldsCommaSeparated(): Void {
		final text: String = okText(create({
			className: 'P',
			pkg: 'p',
			kind: 'typedef',
			fields: ['a: Int', 'b: String', '?c: Int,']
		}));
		Assert.isTrue(text.contains('a:Int,\n\tb:String,\n\t?c:Int\n}'));
	}

	/** A member with no anon-struct spelling is refused, never emitted as source the compiler rejects; a bare field takes `,`, not `;`. */
	public function testTypedefRefusesNonFields(): Void {
		for (bad in [
			'function f(): Void',
			'public var x: Int',
			'a: Int; b: Int',
			'',
			'@:optional x: Int',
			'x: Int // c',
			'final x: Int = 3',
			'x: Int = 3',
			'a: Int;'
		]) Assert.isTrue(
			isErr(create({
				className: 'P',
				pkg: 'p',
				kind: 'typedef',
				fields: [bad]
			})),
			bad
		);
		Assert.isTrue(isErr(create({
			className: 'P',
			pkg: 'p',
			kind: 'typedef',
			fields: [],
			bodiesRaw: '@@ members\nvar x: Int;'
		})));
	}

	/** The keyword form keeps its meta, `final` and own `;`, and a set mixing both forms is converted to it (a struct cannot mix them). */
	public function testTypedefKeywordAndMixedForms(): Void {
		final keyword: String = okText(create({
			className: 'K',
			pkg: 'p',
			kind: 'typedef',
			fields: ['@:optional var x: Int;', 'final y: Int;']
		}));
		Assert.isTrue(keyword.contains('@:optional\n\tvar x:Int;\n\tfinal y:Int;\n}'));
		final mixed: String = okText(create({
			className: 'M',
			pkg: 'p',
			kind: 'typedef',
			fields: ['a: Int', '?b: Int', 'final c: Int;']
		}));
		Assert.isTrue(mixed.contains('var a:Int;\n\t@:optional\n\tvar b:Int;\n\tfinal c:Int;\n}'));
		final docAlone: String = okText(create({
			className: 'D',
			pkg: 'p',
			kind: 'typedef',
			fields: ['/** d */ final x: Int']
		}));
		Assert.isTrue(docAlone.contains('/** d */ final x:Int;\n}'));
		final docBeside: String = okText(create({
			className: 'D2',
			pkg: 'p',
			kind: 'typedef',
			fields: ['/** d */ @:optional var x: Int', 'b: Int']
		}));
		Assert.isTrue(docBeside.contains('/** d */ @:optional\n\tvar x:Int;\n\tvar b:Int;\n}'));
		final docBare: String = okText(create({
			className: 'D3',
			pkg: 'p',
			kind: 'typedef',
			fields: ['/** d */ b: Int', '/** e */ ?c: Int', 'final x: Int']
		}));
		Assert.isTrue(docBare.contains('/** d */ var b:Int;'));
		Assert.isTrue(docBare.contains('/** e */ @:optional\n\tvar c:Int;'));
	}

	/** A comma inside a field type is not a field separator: function, nested-struct and generic types stay whole. */
	public function testTypedefCompoundTypesStayWhole(): Void {
		final text: String = okText(create({
			className: 'C',
			pkg: 'p',
			kind: 'typedef',
			fields: [
				'f: Int->Void',
				'g: (a:Int, b:String)->Void',
				'n: {a: {b: Int}, c: String}',
				'm: Map<String, Int>'
			]
		}));
		Assert.isTrue(text.contains('f:Int->Void,'));
		Assert.isTrue(text.contains('Map<String, Int>\n}'));
		Assert.isFalse(text.contains('var '));
	}

	/** A class with `--extends` inherits its super's constructor (no auto `new()`), and a qualified base is imported. */
	public function testClassExtendsNoAutoConstructor(): Void {
		final text: String = okText(create({
			className: 'T',
			pkg: 'p',
			kind: 'class',
			extendsList: ['a.b.Base'],
			fields: []
		}));
		Assert.isTrue(text.contains('class T extends Base'));
		Assert.isTrue(text.contains('import a.b.Base;'));
		Assert.isFalse(text.contains('function new'));
	}

	/** `--open` (isFinal false) emits a non-final class. */
	public function testOpenClass(): Void {
		final text: String = okText(create({
			className: 'Box',
			pkg: 'p',
			isFinal: false,
			fields: ['public final n: Int = 0;']
		}));
		Assert.isTrue(text.contains('class Box {'));
		Assert.isFalse(text.contains('final class'));
	}

	/** `--implements` on a non-class kind is rejected. */
	public function testImplementsRequiresClass(): Void {
		final res: NewFileResult = create({
			className: 'I',
			pkg: 'p',
			kind: 'interface',
			fields: [],
			ifaceSimple: 'X',
			ifaceModule: 'p.X',
			ifaceSource: 'package p;\ninterface X {}'
		});
		Assert.isTrue(isErr(res));
	}

	/** `--kind typedef --extends` emits a struct typedef extension (`{ > Base, … }`), one `>` per base. */
	public function testTypedefExtends(): Void {
		final text: String = okText(create({
			className: 'E',
			pkg: 'p',
			kind: 'typedef',
			extendsList: ['Base', 'Other'],
			fields: ['var x: Int;']
		}));
		Assert.isTrue(text.contains('typedef E = {'));
		Assert.isTrue(text.contains('> Base,'));
		Assert.isTrue(text.contains('> Other,'));
		Assert.isTrue(text.contains('x:Int'));
	}

	/** `--kind abstract` emits `abstract N(U) from .. to ..` with members and no auto-constructor. */
	public function testAbstractKind(): Void {
		final text: String = okText(create({
			className: 'Money',
			pkg: 'p',
			kind: 'abstract',
			underlying: 'Int',
			fromList: ['Int'],
			toList: ['Int'],
			fields: ['public function double(): Int return 0;']
		}));
		Assert.isTrue(text.contains('abstract Money(Int) from Int to Int'));
		Assert.isTrue(text.contains('function double'));
		Assert.isFalse(text.contains('function new'));
	}

	/** `--kind abstract` without `--underlying` is an error. */
	public function testAbstractRequiresUnderlying(): Void {
		final res: NewFileResult = create({
			className: 'X',
			pkg: 'p',
			kind: 'abstract',
			fields: []
		});
		Assert.isTrue(isErr(res));
	}

	/** A qualified abstract underlying is imported. */
	public function testAbstractQualifiedUnderlyingImports(): Void {
		final text: String = okText(create({
			className: 'W',
			pkg: 'p',
			kind: 'abstract',
			underlying: 'a.b.U',
			fields: []
		}));
		Assert.isTrue(text.contains('abstract W(U)'));
		Assert.isTrue(text.contains('import a.b.U;'));
	}

	/** `@@ members` appends a free-form member block to any kind. */
	public function testFreeFormMembers(): Void {
		final text: String = okText(create({
			className: 'C',
			pkg: 'p',
			kind: 'class',
			fields: [],
			bodiesRaw: '@@ members\npublic function helper(): Int return 1;'
		}));
		Assert.isTrue(text.contains('function helper'));
	}

	/** `@@ members` adds helpers ALONGSIDE --implements stubs (no "names no method" error). */
	public function testMembersAlongsideImplements(): Void {
		final text: String = okText(create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			ifaceSimple: 'I',
			ifaceModule: 'p.I',
			ifaceSource: IFACE,
			bodiesRaw: '@@ members\nfunction helper(): Int return 0;'
		}));
		Assert.isTrue(text.contains('function helper'));
		Assert.isTrue(text.contains('function f'));
	}

	/** `createRaw` canonicalises an arbitrary parseable whole file. */
	public function testCreateRawOk(): Void {
		switch NewFile.createRaw('package p;\nenum E { A; B; }\nclass C { public function new() {} }', new HaxeQueryPlugin()) {
			case Ok(text):
				Assert.isTrue(text.contains('enum E'));
				Assert.isTrue(text.contains('class C'));
			case Err(message):
				Assert.fail('expected Ok, got: $message');
		}
	}

	/**
	 * ω-canonical-fixed-point: `createRaw` writes the writer's FIXED POINT.
	 *
	 * A created file is measured by the SAME one-pass gate every writer-emit op
	 * puts on its input (`writeRoundTrip(s) == s`), and the writer does not always
	 * land there in one pass — a wrap decision that reads the source line layout it
	 * then rewrote needs two, which is why `apq fmt` loops and warns: piping
	 * Pony's `tools/src/module/Unpack.hx` through `apq new --raw -` wrote a
	 * file its own `fmt --list` immediately called drifted, after which the next
	 * `add-member` on it refused with `file is not in canonical form`.
	 *
	 * The shape below is that file's, reduced, under a switch whose branches share one
	 * placement (`caseSiblings: anyBreak`), which `unit.format.WrapFlatSourceFixedPointTest`
	 * still pins as divergent; that class pins the writer divergence itself.
	 */
	public function testCreateRawLandsOnTheFixedPoint(): Void {
		final config: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140, "objectLiteral": {'
			+ '"defaultWrap": "onePerLine", "rules": [{"conditions": [{"cond": "totalItemLength <= n", "value": 140}], "'
			+ 'type": "noWrap"}]}, "arrayWrap": {"defaultWrap": "fillLine", "rules": [{"conditions": ['
			+ '{"cond": "itemCount <= n", "value": 0}], "type": "noWrap"}]}}}';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final src: String = 'class A {\n\tpublic static function createElectron(output: String): Void {\n'
			+ '\t\tfinal data = { version: \'0.2.0\', configurations: [\n\t\t\t({ type: \'node\', request: \'launch\', name: '
			+ 'mainConfName, protocol: \'inspector\', runtimeExecutable: electronExecutable, runtimeArgs: ['
			+ 'output, \'--remote-debugging-port\'], windows: { runtimeExecutable: electronExecutable\n'
			+ '\t\t\t\t+ \'.cmd\' }, preLaunchTask: PRELAUNCH_TASK, internalConsoleOptions: \'neverOpen\' }: Dynamic),\n\t\t'
			+ '\t({ name: renderConfName, type: \'chrome\', request: \'attach\', port: port, webRoot: resultDir, timeout: 20000, '
			+ 'internalConsoleOptions: \'openOnSessionStart\' }: Dynamic)\n\t\t], compounds: [{ name: \'AllConfigurations\', '
			+ 'configurations: [mainConfName, renderConfName] }] };\n\t\tUtils.saveJson(\'.vscode/launch.json\', data);\n\t}\n}';
		// No known source needs a second writer rewrite any more, so this pins only that the created file is the fixed point.
		switch NewFile.createRaw(src, plugin, config) {
			case Ok(text):
				Assert.equals(
					text, plugin.writeRoundTrip(text, config),
					'a created file must pass the next op\'s one-pass canonical gate, got:\n<$text>'
				);
			case Err(message):
				Assert.fail('expected Ok, got: $message');
		}
	}

	/** `createRaw` rejects an unparseable whole file. */
	public function testCreateRawUnparseable(): Void {
		switch NewFile.createRaw('package p;\nclass C {', new HaxeQueryPlugin()) {
			case Ok(_):
				Assert.fail('expected Err');
			case Err(message):
				Assert.isTrue(message.indexOf('does not parse') >= 0, message);
		}
	}

	/**
	 * `@@ imports` takes a whole `import x.Y;` line, the spelling every caller reaches
	 * for because it is what the file will contain.
	 *
	 * RED at base: the section wrapped every line unconditionally, producing
	 * `import import haxe.io.Bytes;;`, and the failure surfaced two layers later as
	 * `assembled source does not parse: error at 2:15: unexpected input (expected //)` —
	 * a column inside a source the caller never wrote. Killed by arm `M-NEWFILE-IMPORT-DOUBLED`.
	 */
	@:pin('control')
	@:killer('M-NEWFILE-IMPORT-DOUBLED')
	public function testImportsSectionTakesStatements(): Void {
		final text: String = okText(create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			bodiesRaw: '@@ imports\nimport haxe.io.Bytes;\nusing StringTools;\nimport haxe.Exception'
		}));
		Assert.isTrue(text.contains('import haxe.io.Bytes;'), 'a full import line');
		Assert.isTrue(text.contains('using StringTools;'), 'a using line, unreachable from apq new before');
		Assert.isTrue(text.contains('import haxe.Exception;'), 'a missing terminator is supplied');
		Assert.isFalse(text.contains('import import'), 'the keyword is not doubled');
	}

	/**
	 * A keyword with no path is refused rather than wrapped: matching only `'import '`
	 * let a bare `import` reach the bare-path branch and become `import import;`, which
	 * parses and means nothing. Killed by arm `M-NEWFILE-BARE-KEYWORD-WRAPPED`.
	 */
	@:pin('control')
	@:killer('M-NEWFILE-BARE-KEYWORD-WRAPPED')
	public function testImportsSectionRefusesABareKeyword(): Void {
		final res: NewFileResult = create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			bodiesRaw: '@@ imports\nimport'
		});
		switch res.result {
			case Ok(text):
				Assert.fail('expected Err (refusal), got Ok:\n$text');
			case Err(message):
				Assert.stringContains('neither a module path nor an import / using statement', message);
		}
	}

	/** The BARE-PATH spelling the section has always taken still works — both are accepted, neither replaced. */
	public function testImportsSectionStillTakesBarePaths(): Void {
		final text: String = okText(create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			bodiesRaw: '@@ imports\nhaxe.io.Bytes\nhaxe.ds.Option'
		}));
		Assert.isTrue(text.contains('import haxe.io.Bytes;'), 'a bare path is still wrapped');
		Assert.isTrue(text.contains('import haxe.ds.Option;'), 'and so is the second');
	}

	/**
	 * A line that is neither spelling is refused BY NAME, before assembly — the whole
	 * point of the change is that the diagnostic stops being a column in generated text.
	 * Killed by arm `M-NEWFILE-IMPORT-ANY-LINE`.
	 */
	@:pin('control')
	@:killer('M-NEWFILE-IMPORT-ANY-LINE')
	public function testImportsSectionRefusesAnUnusableLine(): Void {
		// BOTH fixtures, because the first cut refused only a line carrying a `;` — one
		// leak of the class, not the class. Without the second, `this is not a path`
		// still reached assembly and died with the generated-source column this section
		// exists to stop emitting, while the test stayed green.
		for (line in ['this is not; a path', 'this is not a path']) switch create({
			className: 'Impl',
			pkg: 'p',
			fields: [],
			bodiesRaw: '@@ imports\n$line'
		}).result {
			case Ok(text):
				Assert.fail('expected Err (refusal) for "$line", got Ok:\n$text');
			case Err(message):
				Assert.stringContains('neither a module path nor an import / using statement', message);
		}
	}

	/**
	 * A grammar that builds no constructs, or refuses a part of the module,
	 * makes `create` answer an `Err` naming the part, never a crash.
	 */
	@:pin('control')
	@:killer('M-NEWFILE-CONSTRUCTOR-REFUSAL')
	public function testARefusingGrammarIsAnError(): Void {
		final box: NewFileSpec = { className: 'Box', pkg: 'p', fields: [] };
		for (refusal in [
			{ plugin: new RefusingConstructsPlugin(_ -> null), says: 'builds no constructs' },
			{
				plugin: new RefusingConstructsPlugin(c -> new RefusingConstructs(c, [], [], false, false, false, true)),
				says: 'builds no header'
			},
			{ plugin: new RefusingConstructsPlugin(c -> new RefusingConstructs(c, [], [], false, true)), says: 'builds no constructor' }
		]) switch NewFile.create(box, refusal.plugin).result {
			case Ok(text):
				Assert.fail('expected a refusal naming "${refusal.says}", got Ok:\n$text');
			case Err(message):
				Assert.stringContains(refusal.says, message);
		}
	}

	/**
	 * An enum case keeps the comments that open or close it, and one --field may hold several cases,
	 * as a class's may hold several members.
	 */
	@:pin('control')
	@:killer('M-PARSEBACK-CASE-OPENING-COMMENT-REFUSED')
	@:killer('M-PARSEBACK-CASE-COMMENT-REFUSED')
	public function testEnumCasesKeepTheirComments(): Void {
		final text: String = okText(create({
			className: 'E',
			pkg: 'p',
			kind: 'enum',
			fields: ['A;', '/** d */\nC;', '// c\nD;', 'F; // t', 'G; H;']
		}));
		for (part in ['A;', '/** d */', 'C;', '// c', 'D;', 'F; // t', 'G;', 'H;']) Assert.stringContains(part, text);
	}

	/** An enum's `@@ members` block is a run of cases with the comments among them, copied whole beside its --field cases. */
	@:pin('control')
	@:killer('M-NEWFILE-ENUM-CASE-ONLY')
	@:killer('M-CONSTRUCTS-ENUM-TAKES-NO-RUN')
	@:killer('M-PARSEBACK-CASES-ONE-ONLY')
	public function testEnumMembersBlockIsARunOfCases(): Void {
		final text: String = okText(create({
			className: 'E',
			pkg: 'p',
			kind: 'enum',
			fields: ['A;'],
			bodiesRaw: '@@ members\nB;\n\n/** d */\nC(x:Int);\n'
		}));
		for (part in ['A;', 'B;', '/** d */', 'C(x:Int);']) Assert.stringContains(part, text);
	}

	/** An empty --field names nothing and is refused for every kind; an empty `@@ members` block adds nothing. */
	@:pin('control')
	@:killer('M-NEWFILE-EMPTY-FIELD-NAMED')
	@:killer('M-NEWFILE-EMPTY-BLOCK-DROPPED')
	public function testAnEmptyFieldIsRefusedAndAnEmptyBlockAddsNothing(): Void {
		for (kind in ['class', 'enum', 'typedef']) switch create({
			className: 'K',
			pkg: 'p',
			kind: kind,
			fields: ['']
		}).result {
			case Ok(text):
				Assert.fail('expected an empty --field of a $kind refused, got Ok:\n$text');
			case Err(message):
				Assert.stringContains('an empty --field names no $kind member', message);
		}
		for (kind in ['class', 'enum']) Assert.isFalse(
			isErr(create({
				className: 'K',
				pkg: 'p',
				kind: kind,
				fields: [],
				bodiesRaw: '@@ members\n\n'
			})),
			kind
		);
	}

	/** A refused typedef field says that one --field holds one field, so two fields in one are given one --field each. */
	@:pin('control')
	@:killer('M-NEWFILE-FIELD-PER-FIELD-HINT')
	public function testARefusedTypedefFieldSaysOneFieldPerField(): Void {
		switch create({
			className: 'P',
			pkg: 'p',
			kind: 'typedef',
			fields: ['a:Int, b:Int']
		}).result {
			case Ok(text):
				Assert.fail('expected two fields in one --field refused, got Ok:\n$text');
			case Err(message):
				Assert.stringContains('pass one --field per field', message);
		}
	}

	/**
	 * A created module goes through the writer, so a part copied with its own spacing comes out in the writer's form and
	 * the formatter leaves it as it stands.
	 */
	@:pin('control')
	@:killer('M-NEWFILE-SETTLE-UNFORMATTED')
	public function testACreatedModuleIsAFormatterFixedPoint(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final specs: Array<NewFileTexts> = [
			{ className: 'C', pkg: 'p', fields: ['public var a :Int;', 'public function f( ):Void {}'] },
			{
				className: 'E',
				pkg: 'p',
				kind: 'enum',
				fields: ['A;', 'Rgb(r :Int,g :Int);']
			},
			{
				className: 'I',
				pkg: 'p',
				kind: 'interface',
				fields: ['public function f( ):Void;', 'public function g(x :Int):Int;']
			},
			{
				className: 'M',
				pkg: 'p',
				kind: 'abstract',
				underlying: 'Int',
				fields: ['public function double( ):Int return this*2;']
			}
		];
		for (spec in specs) {
			final text: String = okText(create(spec));
			Assert.equals(text, plugin.writeRoundTrip(text), spec.className);
		}
	}

	/**
	 * A created type is laid as the grammar's constructs lay one, as extract-superclass and extract-interface write it: a
	 * class's members stand apart by a blank line, opening and closing ones included, an interface's one per line.
	 */
	@:pin('control')
	@:killer('M-CONSTRUCTS-TYPEDECL-CLASS-LAYOUT')
	@:killer('M-CONSTRUCTS-INTERFACE-MEMBERS-SPACED')
	public function testACreatedTypeIsLaidAsTheConstructsLayOne(): Void {
		Assert.stringContains(
			'final class C {\n\n\tpublic function new() {}\n\n\tpublic var a:Int;\n\n\tpublic var b:Int;\n\n}',
			okText(create({ className: 'C', pkg: 'p', fields: ['public var a:Int;', 'public var b:Int;'] }))
		);
		Assert.stringContains(
			'interface I {\n\tpublic function f():Void;\n\tpublic function g():Int;\n}',
			okText(create({
				className: 'I',
				pkg: 'p',
				kind: 'interface',
				fields: ['public function f():Void;', 'public function g():Int;']
			}))
		);
	}

	/**
	 * Whether the fields declare a constructor is read off the built declaration, not off their text: a field that only
	 * spells `function new(` inside a string still gets the constructor, a constructor under `#if` gets no second one.
	 */
	@:pin('control')
	@:killer('M-NEWFILE-CONSTRUCTOR-BY-TEXT')
	public function testTheConstructorIsReadOffTheDeclaration(): Void {
		final spelled: String = okText(
			create({ className: 'Box', pkg: 'p', fields: ["public static final SIG: String = 'function new(';"] })
		);
		Assert.isTrue(spelled.contains('public function new() {}'), spelled);
		final guarded: String = okText(
			create({ className: 'Box', pkg: 'p', fields: ['#if js\npublic function new() { trace(1); }\n#end'] })
		);
		Assert.isTrue(guarded.contains('trace(1)'), guarded);
		Assert.isFalse(guarded.contains('new() {}'), guarded);
	}

	/** Creates the module `texts` describe, its field texts built by `NewFile.fieldsOf` as the CLI builds them. */
	private function create(texts: NewFileTexts): NewFileResult {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		return switch NewFile.fieldsOf(texts.fields, texts.kind, plugin) {
			case Left(message): { result: Err(message), stubbed: [] };
			case Right(fields): NewFile.create({
				className: texts.className,
				pkg: texts.pkg,
				fields: fields,
				kind: texts.kind,
				isFinal: texts.isFinal,
				extendsList: texts.extendsList,
				underlying: texts.underlying,
				fromList: texts.fromList,
				toList: texts.toList,
				ifaceSimple: texts.ifaceSimple,
				ifaceModule: texts.ifaceModule,
				ifaceSource: texts.ifaceSource,
				bodiesRaw: texts.bodiesRaw
			}, plugin);
		};
	}

	private function okText(res: NewFileResult): String {
		return switch res.result {
			case Ok(text): text;
			case Err(message):
				Assert.fail('expected Ok, got Err: $message');
				'';
		};
	}

	private function isErr(res: NewFileResult): Bool {
		return switch res.result {
			case Ok(_): false;
			case Err(_): true;
		};
	}

	#if (sys || nodejs)
	/** Create-only: an existing path is refused (`EXIT_RUNTIME`) and left untouched. */
	public function testCreateOnlyRefusesExisting(): Void {
		final dir: String = tmpDir();
		final p: String = '$dir/Existing.hx';
		File.saveContent(p, 'package;\nclass Existing {}\n');
		Assert.equals(1, Cli.run(['new', p, '--class']));
		Assert.equals('package;\nclass Existing {}\n', File.getContent(p));
		CliFixture.removeDir(dir);
	}

	/** `--write` with a disk-resolved sibling interface produces the file. */
	public function testWriteResolvesSiblingInterface(): Void {
		final dir: String = tmpDir();
		File.saveContent('$dir/Iface.hx', 'package;\ninterface Iface {\n\tpublic function go(): Int;\n}\n');
		final p: String = '$dir/Impl.hx';
		Assert.equals(0, Cli.run(['new', p, '--implements', 'Iface', '--bodies', '@@ go\nreturn 1;', '--write']));
		Assert.isTrue(FileSystem.exists(p));
		final text: String = File.getContent(p);
		Assert.isTrue(text.contains('implements Iface'));
		Assert.isTrue(text.contains('public function go():Int'));
		Assert.isTrue(text.contains('return 1;'));
		CliFixture.removeDir(dir);
	}

	/** An interface that cannot be located on disk is an error. */
	public function testMissingInterfaceIsError(): Void {
		final dir: String = tmpDir();
		final p: String = '$dir/Impl.hx';
		Assert.equals(1, Cli.run(['new', p, '--implements', 'Nope']));
		Assert.isFalse(FileSystem.exists(p));
		CliFixture.removeDir(dir);
	}

	/**
	 * `--kind class` with no other shape flag creates an empty class
	 * (regression: it was rejected as "no intent" — only `--class` worked).
	 */
	public function testCliKindClassEmpty(): Void {
		final dir: String = tmpDir();
		final p: String = '$dir/Empty.hx';
		Assert.equals(0, Cli.run(['new', p, '--kind', 'class', '--write']));
		Assert.isTrue(FileSystem.exists(p));
		Assert.isTrue(File.getContent(p).contains('class Empty'));
		CliFixture.removeDir(dir);
	}

	private static function tmpDir(): String {
		counter++;
		final env: Null<String> = Sys.getEnv('TMPDIR');
		final base: String = if (env == null || env.length <= 0)
			'/tmp'
		else if (env.endsWith('/'))
			env.substr(0, env.length - 1)
		else
			env;
		final dir: String = '$base/tmp_apq_new_${Sys.time()}_$counter';
		FileSystem.createDirectory(dir);
		return dir;
	}
	#end

}
