package unit.check.common.control;

import anyparse.check.common.control.CollapseNestedSwitch;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.query.CompilerFacts;

/**
 * `collapse-nested-switch` over types no source declares, as a macro defines them: the run's compiler facts state the
 * enum's constructors and the typedef its slot holds, and the local a capture declares, so a switch on a binder of such a
 * slot, or on a field of it, folds as it does for a declared one.
 */
class CollapseNestedSwitchCompiledTypeTest extends Test {

	private static final FILE: String = 'app/C.hx';

	/** The types only the compiler declares: no file of the run states one of them. */
	private static final TYPES: String = '{"k":"type","id":"app.DeclT","f":"app/Gen.hx","p":[0,0],"kind":"enum","pack":"app","ctors":['
		+ '{"n":"TypedefDecl","t":"(app.AliasT,Bool)->app.DeclT"},{"n":"Kind","t":"(app.TypeT)->app.DeclT"},'
		+ '{"n":"Maybe","t":"(?app.AliasT)->app.DeclT"},{"n":"Loose","t":"(app.LooseT)->app.DeclT"},{"n":"Empty","t":"app.DeclT"}]}\n'
		+ '{"k":"type","id":"app.AliasT","f":"app/Gen.hx","p":[0,0],"kind":"typedef","pack":"app","target":"{name:String,'
		+ 'type:app.TypeT}"}\n{"k":"type","id":"app.LooseT","f":"app/Gen.hx","p":[0,0],"kind":"typedef","pack":"app",'
		+ '"target":"{?type:app.TypeT}"}\n{"k":"type","id":"app.TypeT","f":"app/Gen.hx","p":[0,0],"kind":"enum","pack":"app","ctors":['
		+ '{"n":"Anon","t":"(Array<Int>,Bool)->app.TypeT"},{"n":"Named","t":"(String)->app.TypeT"}]}\n';

	/** The module only the compiler declares, imported as the grammar's own code imports its macro-defined types. */
	private static final IMPORT: String = 'import app.Pairs.DeclT;\n\n';

	private static final ANON_OR_ANY: String = 'case Anon(m, _): 1;\n\t\t\t\t\tcase _: 0;';
	private static final MEMBERS_OR_ANY: String = 'case Anon(members, _): members.length;\n\t\t\t\t\tcase _: 0;';

	/** A switch on a field of a binder whose enum and slot typedef only the compiler declares folds into a structure pattern. */
	@:pin('control')
	@:killer('M-COMPILED-SUBJECT')
	@:killer('M-COMPILED-TYPE-OF')
	@:killer('M-COMPILED-UNDECLARED')
	@:killer('M-COMPILED-SLOT')
	@:killer('M-COMPILED-OF')
	@:killer('M-COMPILED-ENUM-OF')
	@:killer('M-COMPILED-STRUCTURE')
	@:killer('M-COMPILED-CAPTURE')
	@:killer('M-COMPILED-DECL-ENUM')
	@:killer('M-COMPILED-DECL-ALIAS')
	@:killer('M-COMPILED-ARGLESS')
	@:killer('M-COMPILED-RUN-FACTS')
	@:killer('M-COMPILED-FIX-FACTS')
	public function testFieldOfBinderOfCompiledTypeCollapses(): Void {
		final out: String = fixed(site('TypedefDecl(alias, _)', 'alias.type', MEMBERS_OR_ANY, IMPORT), ['alias' => 'app.AliasT']);
		Assert.stringContains('case TypedefDecl({type: Anon(members, _)}, _): members.length;', out);
		Assert.stringContains('case TypedefDecl(_, _): 0;', out);
	}

	/** In the types' own package no import may bring a constant, so the compiled typedef itself rules one out at the binder. */
	@:pin('control')
	@:killer('M-COMPILED-HOLDS')
	public function testCompiledTypedefRulesOutAConstantWithoutAnImport(): Void {
		final out: String = fixed(site('TypedefDecl(alias, _)', 'alias.type', MEMBERS_OR_ANY, ''), []);
		Assert.stringContains('case TypedefDecl({type: Anon(members, _)}, _): members.length;', out);
	}

	/** A switch on a binder of a compiled enum with an arm for every constructor the compiler declared folds without a catch-all. */
	@:pin('control')
	@:killer('M-COMPILED-CONSTRUCTORS')
	@:killer('M-COMPILED-COVER-LOCAL')
	public function testBinderOfCompiledEnumCollapsesWhenEveryConstructorIsMatched(): Void {
		final arms: String = 'case Anon(m, _): 1;\n\t\t\t\t\tcase Named(s): 2;';
		final out: String = fixed(site('Kind(k)', 'k', arms, IMPORT), ['k' => 'app.TypeT', 'm' => 'Array<Int>', 's' => 'String']);
		Assert.stringContains('case Kind(Anon(m, _)): 1;', out);
		Assert.stringContains('case Kind(Named(s)): 2;', out);
	}

	/** A constructor the compiler declared but no arm matches leaves the binder's switch nested. */
	@:pin('control')
	@:killer('M-COLLAPSE-TYPED-ALL-CTORS')
	public function testCompiledConstructorLeftOutRefused(): Void {
		Assert.equals(0, found(site('Kind(k)', 'k', 'case Anon(m, _): 1;', IMPORT), ['k' => 'app.TypeT', 'm' => 'Array<Int>']).length);
	}

	/** A compiled structure field that may be absent is read as null by the nested form, which a structure pattern skips. */
	@:pin('control')
	@:killer('M-COMPILED-FIELD-OPTIONAL')
	public function testOptionalFieldOfCompiledStructureRefused(): Void {
		Assert.equals(0, found(site('Loose(l)', 'l.type', ANON_OR_ANY, IMPORT), ['l' => 'app.LooseT']).length);
	}

	/** An optional parameter of a compiled constructor holds null, which the nested form's field read throws on. */
	@:pin('control')
	@:killer('M-COMPILED-SLOT-OPTIONAL')
	public function testOptionalCompiledSlotRefused(): Void {
		Assert.equals(0, found(site('Maybe(alias)', 'alias.type', ANON_OR_ANY, IMPORT), ['alias' => 'app.AliasT']).length);
	}

	/** A local the compiler declared of another type than the slot holds proves no capture there. */
	@:pin('control')
	@:killer('M-COMPILED-LOCAL-TYPE')
	public function testCompiledLocalOfAnotherTypeProvesNoCapture(): Void {
		Assert.equals(0, found(site('TypedefDecl(alias, _)', 'alias.type', ANON_OR_ANY, IMPORT), ['alias' => 'app.LooseT']).length);
	}

	/** A run without compiler facts has no declaration of the types, so no proof. */
	@:pin('guard')
	public function testWithoutFactsNothingIsFound(): Void {
		Assert.equals(0, found(site('TypedefDecl(alias, _)', 'alias.type', ANON_OR_ANY, IMPORT), null).length);
	}

	/** One file: `f` switches on `d`, of a type only the compiler declares, and in the arm `outer` on `inner` over `arms`. */
	private static function site(outer: String, inner: String, arms: String, imports: String): String {
		return 'package app;\n\n${imports}class C {\n\tfunction f(d: DeclT): Int {\n\t\treturn switch d {\n'
			+ '\t\t\tcase $outer:\n\t\t\t\tswitch $inner {\n\t\t\t\t\t$arms\n\t\t\t\t}\n\t\t\tcase _: -1;\n\t\t};\n\t}\n}\n';
	}

	/** The findings in `src`, the compiler declaring each of `locals`, name to type, at its capture; no facts when it is null. */
	private static function found(src: String, locals: Null<Map<String, String>>): Array<Violation> {
		return CheckFixture.violationsIn(new CollapseNestedSwitch(), [{ file: FILE, source: src }], hosted(src, locals))
			.filter(v -> v.file == FILE);
	}

	private static function fixed(src: String, locals: Map<String, String>): String {
		final run: FixRun = CheckFixture.fixRun(new CollapseNestedSwitch(), [{ file: FILE, source: src }], FILE, hosted(src, locals));
		Assert.equals(1, run.violations.length, 'the compiled types prove the collapse');
		return switch CanonicalEdit.canonicalize(src, run.edits, true, new HaxeQueryPlugin()) {
			case Ok(text): text;
			case Err(message): throw message;
		};
	}

	/** The compiler's facts of `src`: its class, `f` reading `d` as the switch subject and declaring `locals`, and `TYPES`. */
	private static function dump(src: String, locals: Map<String, String>): String {
		final fnFrom: Int = src.indexOf('(d: DeclT)');
		final fnTo: Int = src.lastIndexOf('\t}\n}') + 2;
		final read: Int = src.indexOf('switch d') + 'switch '.length;
		final vars: Array<String> = [ for (name => type in locals) {
			final at: Int = src.indexOf('($name') + 1;
			'{"n":"$name","t":"$type","p":[$at,${at + name.length}]}';
		} ];
		return '{"k":"facts","v":1,"inline":true}\n{"k":"type","id":"app.C","f":"$FILE","p":[0,${src.length}],"kind":"class","pack":"app",'
			+ '"params":[],"fields":[]}\n{"k":"node","id":"app.C.f","f":"$FILE","p":[$fnFrom,$fnTo],"kind":"method","owner":"app.C",'
			+ '"t":"(app.DeclT)->Int","params":[{"n":"d","t":"app.DeclT"}],"reads":[[$read,${read + 1},"app.DeclT","d"]],"vars":['
			+ '${vars.join(',')}]}\n$TYPES{"k":"end","nodes":1,"types":5}\n';
	}

	private static function hosted(src: String, locals: Null<Map<String, String>>): CachingGrammarPlugin {
		final facts: Null<CompilerFacts> = locals == null
			? null
			: CompilerFacts.build(
				[{ name: 'one', text: dump(src, locals), file: path -> path }], file -> file == FILE ? src : null, file -> file
			);
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: [{ file: FILE, source: src }],
				projectRoots: [],
				library: new LibrarySources([]),
				rootsMatched: true,
				rootsAllMatched: true
			},
			facts: () -> facts
		});
		return plugin;
	}

}
