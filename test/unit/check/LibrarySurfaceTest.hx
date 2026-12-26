package unit.check;

import anyparse.check.Check.OptionKeyed;
import anyparse.check.LibrarySurface;
import anyparse.check.common.design.PreferFinalTypedefFields;
import anyparse.check.common.design.PreferPrivateSecondaryType;
import anyparse.check.common.members.PreferFinalField;
import anyparse.check.common.members.PreferFinalPublicField;
import anyparse.check.common.members.PreferInline;
import anyparse.check.common.members.PreferReadOnlyField;
import anyparse.check.common.members.TrivialGetter;
import anyparse.check.common.members.UnstoredProperty;
import anyparse.check.common.naming.Naming;
import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import anyparse.grammar.json.JsonFormat;
import anyparse.query.Cli;
import anyparse.query.ConfigFinder;
import unit.cli.CliFixture;
#if (sys || nodejs)
import anyparse.check.haxe.oracle.CompilerOracle;
import sys.io.File;
#end

using StringTools;

/** One rule over one source: the public declaration as the source spells it, and as the rule's fix leaves it. */
private typedef LibraryCase = {

	final rule: String;
	final base: String;
	final kept: String;
	final narrowed: String;

	/** The rule's fix is applied only through the compiler oracle. */
	@:optional
	final verified: Bool;

}

/** The project a case runs in: whether it publishes a library, and whether the rule is told that library has no outside user. */
private typedef LibraryProject = { final published: Bool; final closedWorld: Bool; }

/** `src/Base.hx` after a run, and everything the run printed. */
private typedef LibraryResult = { final text: String; final said: String; }

/**
 * A project with a `haxelib.json` at its root is used by projects no run reads, so a fix that narrows a PUBLIC declaration of it
 * (`final`, `(default, null)`, `inline`, `private`) is withheld until the rule's option `closedWorld` says every user is in the
 * project. A private member, and a project that publishes nothing, keep their fix.
 */
class LibrarySurfaceTest extends Test {

	@:pin('control')
	@:killer('M-LIBRARY-FINAL-PUBLIC-UNMARKED')
	@:killer('M-LIBRARY-USERS-IGNORED')
	@:killer('M-LIBRARY-CLOSED-WORLD-IGNORED')
	@:killer('M-LIBRARY-GATE-DEAF')
	@:killer('M-LIBRARY-REPORT-SILENT')
	public function testAPublicFieldOfALibraryStaysWritable(): Void {
		check({
			rule: 'prefer-final-public-field',
			base: 'class Base {\n\n\tpublic var verbose:Bool = true;\n\n\tpublic function new() {}\n\n}\n',
			kept: 'public var verbose:Bool',
			narrowed: 'public final verbose:Bool'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-READ-ONLY-UNMARKED')
	public function testAPublicStaticOfALibraryStaysWritableFromOutside(): Void {
		check({
			rule: 'prefer-read-only-field',
			base: 'class Base {\n\n\tpublic static var current:Int = 0;\n\n\tpublic function new() {\n\t\tcurrent++;\n\t}\n\n}\n',
			kept: 'public static var current:Int',
			narrowed: 'public static var current(default, null):Int'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-INLINE-UNMARKED')
	public function testAPublicMethodOfALibraryStaysOverridable(): Void {
		check({
			rule: 'prefer-inline',
			base: 'class Base {\n\n\tpublic function new() {}\n\n\tpublic function ready():Void {}\n\n}\n',
			kept: 'public function ready',
			narrowed: 'public inline function ready'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-TYPEDEF-UNMARKED')
	public function testATypedefOfALibraryKeepsItsFieldsWritable(): Void {
		check({
			rule: 'prefer-final-typedef-fields',
			base: 'class Base {\n\n\tpublic function new(o:Opts) {\n\t\ttrace(o.depth);\n\t}\n\n}\n\ntypedef Opts = {var depth:Int;}\n',
			kept: '{var depth:Int;}',
			narrowed: '{final depth:Int;}',
			verified: true
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-SECONDARY-UNMARKED')
	public function testASecondaryTypeOfALibraryStaysPublic(): Void {
		check({
			rule: 'prefer-private-secondary-type',
			base: 'class Base {\n\n\tpublic function new(h:BaseShape) {\n\t\ttrace(h.depth);\n\t}\n\n}\n\n'
			+ 'typedef BaseShape = {final depth:Int;}\n',
			kept: '\ntypedef BaseShape',
			narrowed: 'private typedef BaseShape'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-PRIVATIZE-UNMARKED')
	public function testAnUnderscoredMemberOfALibraryStaysPublic(): Void {
		check({
			rule: 'naming',
			base: 'class Base {\n\n\tpublic var _count:Int = 0;\n\n\tpublic function new() {\n\t\t_count++;\n\t}\n\n}\n',
			kept: 'public var _count:Int',
			narrowed: 'private var _count:Int',
			verified: true
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-UNSTORED-UNMARKED')
	@:killer('M-DECLARED-PUBLIC-BLIND')
	public function testAPublicPropertyOfALibraryStaysReadable(): Void {
		check({
			rule: 'unstored-property',
			base: 'class Base {\n\n\tpublic var shownDepth(default, set):Int;\n\n\tpublic function new() {}\n\n'
			+ '\tprivate function set_shownDepth(v:Int):Int {\n\t\ttrace(v);\n\t\treturn v;\n\t}\n\n}\n',
			kept: 'shownDepth(default, set)',
			narrowed: 'shownDepth(never, set)',
			verified: true
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-GETTER-UNMARKED')
	@:killer('M-DECLARED-PUBLIC-BLIND')
	public function testAPublicAccessorOfALibraryIsKept(): Void {
		check({
			rule: 'trivial-getter',
			base: 'class Base {\n\n\tpublic var total(get, never):Int;\n\n\tprivate var _total:Int = 1;\n\n\tpublic function new() {}\n\n'
			+ '\tpublic function get_total():Int\n\t\treturn _total;\n\n}\n',
			kept: 'total(get, never)',
			narrowed: 'total(default, null)'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-FINAL-PRIVATE-MARKED')
	public function testAPrivateFieldOfALibraryIsStillFinal(): Void {
		stillNarrowed({
			rule: 'prefer-final-field',
			base: 'class Base {\n\n\tprivate var _seen:Int = 0;\n\n\tpublic function new() {\n\t\ttrace(_seen);\n\t}\n\n}\n',
			kept: 'private var _seen',
			narrowed: 'private final _seen'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-PRIVATE-WITHHELD')
	public function testAPrivateMethodOfALibraryIsStillInlined(): Void {
		stillNarrowed({
			rule: 'prefer-inline',
			base: 'class Base {\n\n\tpublic function new() {\n\t\tready();\n\t}\n\n\tprivate function ready():Void {}\n\n}\n',
			kept: 'private function ready',
			narrowed: 'private inline function ready'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-PRIVATE-WITHHELD')
	public function testAPrivateAccessorOfALibraryIsStillCollapsed(): Void {
		stillNarrowed({
			rule: 'trivial-getter',
			base: 'class Base {\n\n\tpublic var total(get, never):Int;\n\n\tprivate var _total:Int = 1;\n\n\tpublic function new() {}\n\n'
			+ '\tprivate function get_total():Int\n\t\treturn _total;\n\n}\n',
			kept: 'total(get, never)',
			narrowed: 'total(default, null)'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-INLINE-FINAL-CLASS')
	public function testAMethodNoUserCanOverrideIsStillInlined(): Void {
		stillNarrowed({
			rule: 'prefer-inline',
			base: 'final class Base {\n\n\tpublic function new() {}\n\n\tpublic function ready():Void {}\n\n}\n',
			kept: 'public function ready',
			narrowed: 'public inline function ready'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-PRIVATE-TYPEDEF')
	public function testAPrivateTypedefOfALibraryStillTakesFinalFields(): Void {
		stillNarrowed({
			rule: 'prefer-final-typedef-fields',
			base: 'class Base {\n\n\tpublic function new() {\n\t\tfinal o:Opts = {depth: 1};\n\t\ttrace(o.depth);\n\t}\n\n}\n\n'
			+ 'private typedef Opts = {var depth:Int;}\n',
			kept: '{var depth:Int;}',
			narrowed: '{final depth:Int;}',
			verified: true
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-INLINE-PRIVATE-CLASS')
	public function testAMethodOfAPrivateClassIsStillInlined(): Void {
		stillNarrowed({
			rule: 'prefer-inline',
			base: 'class Base {\n\n\tpublic function new() {\n\t\tnew Helper().ready();\n\t}\n\n}\n\nprivate class Helper {\n\n'
			+ '\tpublic function new() {}\n\n\tpublic function ready():Void {}\n\n}\n',
			kept: 'public function ready',
			narrowed: 'public inline function ready'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-INLINE-STATIC')
	public function testAPublicStaticMethodOfALibraryIsStillInlined(): Void {
		stillNarrowed({
			rule: 'prefer-inline',
			base: 'class Base {\n\n\tpublic function new() {}\n\n\tpublic static function ready():Void {}\n\n}\n',
			kept: 'public static function ready',
			narrowed: 'public static inline function ready'
		});
	}

	@:pin('control')
	@:killer('M-LIBRARY-JSON-SILENT')
	public function testTheJsonReportCarriesTheReason(): Void {
		#if (sys || nodejs)
		final report: LibraryResult = run({
			rule: 'prefer-inline',
			base: 'class Base {\n\n\tpublic function new() {}\n\n\tpublic function ready():Void {}\n\n}\n',
			kept: '',
			narrowed: ''
		}, { published: true, closedWorld: false }, ['--all', '--format', 'json']);
		Assert.isTrue(report.said.contains('"withheld": "the project publishes a library'), report.said);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `haxelib.json` above a project root says nothing of the project under that root. */
	@:pin('control')
	@:killer('M-LIBRARY-ROOT-PASSED')
	@:killer('M-LIBRARY-MANIFEST-UNREAD')
	public function testAManifestAboveTheProjectRootIsAnotherProjects(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('librarysurfaceroot', [
			{ name: 'haxelib.json', source: '{"name": "outer"}' },
			{ name: 'src/Base.hx', source: 'class Base {}\n' },
			{ name: 'app/.git/HEAD', source: 'ref: refs/heads/main\n' },
			{ name: 'app/src/Base.hx', source: 'class Base {}\n' }
		]);
		final outer: Bool = ConfigFinder.publishesLibrary('$dir/src');
		final inner: Bool = ConfigFinder.publishesLibrary('$dir/app/src');
		CliFixture.removeDir(dir);
		Assert.isTrue(outer, 'the library itself');
		Assert.isFalse(inner, 'the application inside its directory');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A key a rule does not declare is said as unknown, so each rule the gate reads `closedWorld` for declares it. */
	@:pin('control')
	@:killer('M-LIBRARY-GETTER-KEY-UNDECLARED')
	@:killer('M-LIBRARY-NAMING-KEY-UNDECLARED')
	public function testEveryRuleOfTheGateAcceptsTheClosedWorld(): Void {
		final rules: Array<OptionKeyed> = [
			new PreferFinalPublicField(),
			new PreferReadOnlyField(),
			new PreferInline(),
			new PreferFinalTypedefFields(),
			new PreferPrivateSecondaryType(),
			new TrivialGetter(),
			new UnstoredProperty(),
			new Naming()
		];
		for (i => rule in rules) Assert.isTrue(rule.acceptedOptions().contains(LibrarySurface.CLOSED_WORLD_KEY), 'rule $i');
	}

	@:pin('control')
	@:killer('M-EXPOSED-PUBLISHED-BLIND')
	@:killer('M-FIELD-WALK-TYPE-BLIND')
	public function testAnUnmarkedFieldOfAPublishingClassStaysWritable(): Void {
		check({
			rule: 'prefer-final-public-field',
			base: '@:publicFields\nclass Base {\n\n\tvar verbose:Bool = true;\n\n\tfunction new() {}\n\n}\n',
			kept: '\tvar verbose:Bool',
			narrowed: '\tfinal verbose:Bool'
		});
		check({
			rule: 'prefer-read-only-field',
			base: '@:publicFields\nclass Base {\n\n\tstatic var current:Int = 0;\n\n\tfunction new() {\n\t\tcurrent++;\n\t}\n\n}\n',
			kept: 'static var current:Int',
			narrowed: 'static var current(default, null):Int'
		});
	}

	/** The private-field rule proves writes inside one file, so a field its class publishes is never its finding. */
	@:pin('control')
	@:killer('M-FIELD-WALK-TYPE-BLIND')
	public function testAnUnmarkedFieldOfAPublishingClassIsNoPrivateField(): Void {
		final files: Array<{ file: String, source: String }> = [{
			file: 'Base.hx',
			source: '@:publicFields class Base { var verbose:Bool = true; private var _seen:Bool = true; }'
		}];
		final found: Array<Violation> = CheckFixture.violationsIn(new PreferFinalField(), files);
		Assert.same(['field \'_seen\' is assigned only at its declaration; use final'], found.map(v -> v.message));
	}

	@:pin('control')
	@:killer('M-EXPOSED-PUBLISHED-BLIND')
	@:killer('M-LIBRARY-GETTER-UNMARKED')
	public function testAnUnmarkedAccessorOfAPublishingClassIsKept(): Void {
		check({
			rule: 'trivial-getter',
			base: '@:publicFields\nclass Base {\n\n\tvar total(get, never):Int;\n\n\tprivate var _total:Int = 1;\n\n\tfunction new() {}\n\n'
			+ '\tfunction get_total():Int\n\t\treturn _total;\n\n}\n',
			kept: 'total(get, never)',
			narrowed: 'total(default, null)'
		});
	}

	@:pin('control')
	@:killer('M-EXPOSED-PUBLISHED-BLIND')
	@:killer('M-LIBRARY-UNSTORED-UNMARKED')
	public function testAnUnmarkedPropertyOfAPublishingClassStaysReadable(): Void {
		check({
			rule: 'unstored-property',
			base: '@:publicFields\nclass Base {\n\n\tvar shownDepth(default, set):Int;\n\n\tfunction new() {}\n\n'
			+ '\tprivate function set_shownDepth(v:Int):Int {\n\t\ttrace(v);\n\t\treturn v;\n\t}\n\n}\n',
			kept: 'shownDepth(default, set)',
			narrowed: 'shownDepth(never, set)',
			verified: true
		});
	}

	@:pin('control')
	@:killer('M-EXPOSED-PRIVATE-IGNORED')
	public function testAPrivateMemberOfAPublishingClassKeepsItsFix(): Void {
		stillNarrowed({
			rule: 'trivial-getter',
			base: '@:publicFields\nclass Base {\n\n\tvar total(get, never):Int;\n\n\tprivate var _total:Int = 1;\n\n\tfunction new() {}\n\n'
			+ '\tprivate function get_total():Int\n\t\treturn _total;\n\n}\n',
			kept: 'total(get, never)',
			narrowed: 'total(default, null)'
		});
		stillNarrowed({
			rule: 'unstored-property',
			base: '@:publicFields\nclass Base {\n\n\tprivate var shownDepth(default, set):Int;\n\n\tfunction new() {}\n\n'
			+ '\tprivate function set_shownDepth(v:Int):Int {\n\t\ttrace(v);\n\t\treturn v;\n\t}\n\n}\n',
			kept: 'shownDepth(default, set)',
			narrowed: 'shownDepth(never, set)',
			verified: true
		});
	}

	@:pin('control')
	@:killer('M-FIELD-WALK-PRIVATE-IGNORED')
	public function testAPrivateFieldOfAPublishingClassIsStillFinal(): Void {
		stillNarrowed({
			rule: 'prefer-final-field',
			base: '@:publicFields\nclass Base {\n\n\tprivate var _seen:Int = 0;\n\n\tfunction new() {\n\t\ttrace(_seen);\n\t}\n\n}\n',
			kept: 'private var _seen',
			narrowed: 'private final _seen'
		});
	}

	/** `prefer-inline` judges no class under an annotation it does not know as neutral, `@:publicFields` included. */
	@:pin('control')
	@:killer('M-INLINE-PUBLISHING-CLASS-JUDGED')
	public function testNoMethodOfAPublishingClassIsAnInlineCandidate(): Void {
		final files: Array<{ file: String, source: String }> = [{
			file: 'Base.hx',
			source: '@:publicFields\nclass Base {\n\tfunction new() {}\n\tfunction ready():Void {}\n}\n'
		}];
		Assert.same([], CheckFixture.violationsIn(new PreferInline(), files).map(v -> v.message));
	}

	/** Expect a library to keep `c`'s declaration with the reason said by the fix run and by the plain report alike. */
	private function check(c: LibraryCase): Void {
		#if (sys || nodejs)
		if (c.verified == true && !oracleWorks()) return;
		final open: LibraryResult = run(c, { published: true, closedWorld: false }, ['--fix', '--verbose']);
		Assert.isTrue(open.text.contains(c.kept), '${c.rule} narrowed what a user of the library may name:\n${open.text}');
		Assert.isTrue(open.said.contains('closedWorld'), 'the decline names the key:\n${open.said}');
		final report: LibraryResult = run(c, { published: true, closedWorld: false }, ['--all']);
		Assert.isTrue(report.said.contains('closedWorld'), 'the report says why no fix comes:\n${report.said}');
		final closed: LibraryResult = run(c, { published: true, closedWorld: true }, ['--fix']);
		Assert.isTrue(closed.text.contains(c.narrowed), 'a closed world keeps the fix:\n${closed.text}\n${closed.said}');
		final application: LibraryResult = run(c, { published: false, closedWorld: false }, ['--fix']);
		Assert.isTrue(application.text.contains(c.narrowed), 'no library, no user:\n${application.text}\n${application.said}');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Expect a library that closes no world to take `c`'s fix, and its report to say nothing of a closed world. */
	private function stillNarrowed(c: LibraryCase): Void {
		#if (sys || nodejs)
		if (c.verified == true && !oracleWorks()) return;
		final open: LibraryResult = run(c, { published: true, closedWorld: false }, ['--fix']);
		Assert.isTrue(open.text.contains(c.narrowed), '${c.rule} takes nothing from a user of the library:\n${open.text}\n${open.said}');
		Assert.isFalse(open.said.contains('closedWorld'), open.said);
		final report: LibraryResult = run(c, { published: true, closedWorld: false }, ['--all']);
		Assert.isTrue(report.said.contains('(${c.rule})'), 'the finding is reported:\n${report.said}');
		Assert.isFalse(report.said.contains('not fixed'), 'a finding whose fix comes gives no reason against it:\n${report.said}');
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/** What `lint src --rule <rule> <flags>` leaves in `src/Base.hx` of `project`, and what it said. */
	private function run(c: LibraryCase, project: LibraryProject, flags: Array<String>): LibraryResult {
		final options: Array<JEntry> = project.closedWorld ? [JValueTools.entry(LibrarySurface.CLOSED_WORLD_KEY, JBool(true))] : [];
		final oracle: Array<JEntry> = c.verified == true ? [
			JValueTools.entry('compilerOracle', JString('check.hxml')),
			JValueTools.entry('compilerOracleServer', JBool(false))
		] : [];
		final config: JValue = JObject(oracle.concat([
			JValueTools.entry('resolutionRoots', JArray([JString('src')])),
			JValueTools.entry('rules', JObject([JValueTools.entry(c.rule, JObject(options))]))
		]));
		final files: Array<{ name: String, source: String }> = [
			{ name: 'src/Base.hx', source: c.base },
			{ name: 'check.hxml', source: '-cp src\nBase\n' },
			{ name: 'apq.json', source: JValueWriter.write(config, JsonFormat.instance.compactWriteOptions) }
		];
		if (project.published) files.push({ name: 'haxelib.json', source: '{"name": "base", "classPath": "src"}' });
		final dir: String = CliFixture.writeTree('librarysurface', files);
		var said: String = '';
		final out: String = CliFixture.captureStdout(() -> {
			said = CliFixture.captureStderr(() -> Cli.run(['lint', '$dir/src', '--rule', c.rule].concat(flags)));
		});
		final text: String = File.getContent('$dir/src/Base.hx');
		CliFixture.removeDir(dir);
		return { text: text, said: out + said };
	}

	/** Whether the host runs a compiler; a case without one passes with a note. */
	private function oracleWorks(): Bool {
		final dir: String = CliFixture.writeTree('librarysurfaceoracle', [
			{ name: 'Base.hx', source: 'class Base {}\n' },
			{ name: 'check.hxml', source: '-cp .\nBase\n' }
		]);
		final works: Bool = CompilerOracle.typecheck('check.hxml', dir).match(Confirmed);
		CliFixture.removeDir(dir);
		if (!works) Assert.pass('haxe unavailable — skipped');
		return works;
	}
	#end

}
