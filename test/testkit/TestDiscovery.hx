package testkit;

import anyparse.query.ArmTypePath;
import anyparse.util.Compare;
import devkit.AutoKiller;
import devkit.NarrowBuild;
import haxe.Exception;
import haxe.io.Path;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.Type;
import sys.FileSystem;
import testkit.MutantRecords.AcceptedMutant;
import testkit.MutantRecords.MutantTable;
import testkit.MutationArms.ArmTable;
import testkit.MutationArms.MutationArm;

using StringTools;
using Lambda;

/**
 * What one discovery pass over the test tree found.
 *
 * `dead` and `bases` are not failures — they are the two ways a
 * test-shaped thing can exist without utest ever running it, and the suite
 * pins both so a new one has to be noticed.
 */
typedef TestCensus = {

	/** Classes that will be registered, sorted by fully-qualified name. */
	registered: Array<ClassType>,

	/** Fixture-named methods utest will never run, each with its reason. */
	dead: Array<String>,

	/** `utest.Test` subclasses carrying no fixture of their own or inherited. */
	bases: Array<String>,

	/** Every `@:pin`ned fixture, rendered for `TestRegistry.pins()`. */
	pins: Array<String>,

	/** Every distinct `@:killer` arm name the tree spells, for the registry cross-check. */
	killers: Array<String>,

	/** Arms whose type this build's typer cannot see, in registry order — deferred to the parser. */
	deferred: Array<String>,

	/** Every fixture whose doc-comment prose claims a role no annotation records. */
	claims: Array<String>

};

/**
 * Build macro behind `testkit.TestRegistry` — it DISCOVERS the suite's test classes instead of taking
 * a hand-written list, which is a registration nothing cross-checks (a class whose line was never
 * added ran nowhere and said nothing) and a file every worker touches.
 *
 * **The predicate is utest's own, deliberately.** `utest.utils.TestBuilder` turns a method into a
 * fixture when it is NOT static and its name starts with `test` or `spec`; `utest.Runner.addITest`
 * then runs a case only if it implements `utest.ITest`. This macro asks exactly those two questions,
 * so "discovered" and "run" cannot drift apart. An explicit marker (`@:testCase` on the class) was
 * rejected: a forgotten marker is as invisible as a forgotten `addCase`.
 *
 * **A class that cannot be registered is a build ERROR, never a skip.** Private, abstract, sub-module
 * or constructor-taking test classes each stop the build naming themselves and the fix. The one
 * deliberate SKIP is a `utest.Test` subclass with no fixture at all (a shared base class): utest
 * registers no fixtures for it either, and it is reported through `TestRegistry.baseClasses()` rather
 * than assumed.
 *
 * **A file named `*Test.hx` IS a registration, both ways** (`checkTestFiles`): the files on disk are the census, so no
 * hand-kept list mirrors the registry and a removed test shows in the diff of its own file.
 *
 * **Scope is a whitelist on both edges, not a skip.** The walk covers every package directory under
 * the test classpath root, minus the modules asking for which would be circular (`SELF_MODULES`).
 * Root-level modules are not walked either — typing `RunTests` from inside the macro that builds its
 * registry is the same circle — but a root-level module that is not a declared entry point STOPS THE
 * BUILD naming itself. A test class lives in a package.
 *
 * **The arm registry is checked BOTH ways at build time.** A `@:killer` naming no declared arm, a
 * declared arm nobody names, and an arm whose member has been renamed or moved out from under it each
 * stop the build before anyone runs a sweep (`dev mutation-arm <NAME>`).
 *
 * **What the typer cannot answer, the parser does.** A module whose every type sits behind `#if macro`
 * contributes NO type to this build; `moduleTypes` separates that answer from an absent module, and
 * such an arm is recorded in `TestRegistry.deferredArms()` and answered by
 * `unit.MutationArmAddressTest`, which parses the very file `dev mutation-arm` would patch.
 *
 * **No state.** Everything the macro emits is a fresh literal built per call, so the generated
 * registration holds no `static var` — invariant 1. **No `#if macro` guard, and that is enforced:**
 * this module is only ever typed in macro context, and `unit.DeadTestGuardTest` fails the suite on a
 * region this build cannot prove live.
 */
class TestDiscovery {

	/** Role metadata on a fixture, e.g. `@:pin('control')`. */
	private static inline final PIN_META: String = ':pin';

	/** Mutation arm that must break a pinned fixture, e.g. `@:killer('M5')`. */
	private static inline final KILLER_META: String = ':killer';

	/** The one `@:pin` role that requires at least one `@:killer`. */
	private static inline final CONTROL_ROLE: String = 'control';

	/** The arm registry's directory, beside this file — every `@:killer` name has to resolve into one of its documents. */
	private static inline final ARMS_DIR: String = 'arms';

	/** The registry as the build errors spell it. */
	private static inline final ARMS_LABEL: String = 'test/testkit/arms';

	/**
	 * A directory's AMBIENT IMPORT source. It declares no type, so it is neither a case nor an entry
	 * point, and its name is not even a legal module path — the walk skips it wherever it sits.
	 */
	private static inline final AMBIENT_IMPORT_FILE: String = 'import.hx';

	/**
	 * The module-name ending that marks a test file: every module so named registers exactly one test class, and every
	 * registered class is the main type of one, so the files on disk are the census of the suite.
	 */
	private static inline final TEST_MODULE_SUFFIX: String = 'Test';

	/** Method-name prefixes utest treats as fixtures — `TestBuilder.isTestName`. */
	private static final FIXTURE_PREFIXES: Array<String> = ['test', 'spec'];

	/**
	 * This macro's own module and the registry it builds. Asking the compiler
	 * for either from inside the build that produces the registry's fields is
	 * the one circular question here, so they are the only modules skipped.
	 */
	private static final SELF_MODULES: Array<String> = ['testkit.TestDiscovery', 'testkit.TestRegistry'];

	/**
	 * The `-main` modules that legitimately sit at the test ROOT, and the whole
	 * reason root-level modules are not walked: typing `RunTests` from inside
	 * the macro that builds its own registry is circular.
	 *
	 * It is a whitelist, not a skip: any OTHER root-level module stops the
	 * build naming itself. A negative rule ("skip the root") would make a test
	 * class dropped there invisible, which is the failure this layer exists to
	 * remove — moving it one directory down is the fix, and the error says so.
	 */
	private static final ENTRY_POINT_MODULES: Array<String> = ['RunTests', '_ReconSkipParse'];

	/** The mutant ledger as the build errors spell it. */
	private static final MUTANTS_LABEL: String = 'test/testkit/mutants';

	/**
	 * Generate the registry members onto the class this is built on:
	 * `addAll`, `classNames`, `deadTests`, `baseClasses` and `pins`.
	 */
	public static macro function build(): Array<Field> {
		final narrow: Null<String> = Context.definedValue(NarrowBuild.DEFINE);
		// a narrow build types the classes it lists and nothing else of the tree, so it checks nothing a full build checks
		if (narrow != null) {
			// a build names its own ledger directory only to put the ledger check under test: a narrow build otherwise checks nothing
			final planted: Null<String> = Context.definedValue(MutantRecords.DIRECTORY_DEFINE);
			if (planted != null) checkLedger(planted);
			return Context.getBuildFields().concat(generate(narrowCensus(NarrowBuild.classes(narrow)), []));
		}
		final self: ClassType = Context.getLocalClass().get();
		final here: String = Path.directory(Context.getPosInfos(self.pos).file);
		final root: String = Path.directory(here);
		final armsPath: String = Path.join([here, ARMS_DIR]);
		if (!FileSystem.exists(armsPath))
			Context.error(
				'$armsPath is missing, and every @$KILLER_META in the test tree resolves through it'
				+ ' — restore it, or drop the pins it answers for',
				Context.currentPos()
			);
		final table: ArmTable = MutationArms.parseDirectory(armsPath);
		for (error in table.errors) Context.error('$ARMS_LABEL/$error', Context.currentPos());
		final modules: Array<String> = [];
		final testFiles: Map<String, String> = [];
		collectModules(root, [], modules, testFiles);
		// Not `Compare.compareString`: a module that imports a synthesised type fails to load before the build that
		// defines it has run, so a walk ordered by the comparator an arm cuts would fail every such build.
		modules.sort(Reflect.compare); // noqa: prefer-compare-function
		final census: TestCensus = {
			registered: [],
			dead: [],
			bases: [],
			pins: [],
			killers: [],
			deferred: [],
			claims: []
		};
		for (module in modules) if (!SELF_MODULES.contains(module)) for (moduleType in Context.getModule(module)) switch moduleType {
			case TInst(ref, _):
				consider(ref.get(), census, table.arms);
			case _:
		}
		checkArms(table.arms, census.killers, census.deferred);
		checkLedger(Context.definedValue(MutantRecords.DIRECTORY_DEFINE) ?? Path.join([here, MutantRecords.DIRECTORY]));
		checkTestFiles(census.registered, testFiles);
		census.registered.sort((a, b) -> Compare.compareString(qualified(a), qualified(b)));
		census.dead.sort(Compare.compareString);
		census.bases.sort(Compare.compareString);
		census.pins.sort(Compare.compareString);
		census.claims.sort(Compare.compareString);
		return Context.getBuildFields().concat(generate(census, table.arms.map(MutationArms.render)));
	}

	/** The registry's members over `census`, with `arms` the rendered mutation arms. */
	private static function generate(census: TestCensus, arms: Array<String>): Array<Field> {
		final adds: Array<Expr> = census.registered.map(newCase);
		final names: Array<String> = census.registered.map(qualified);
		final dead: Array<String> = census.dead;
		final bases: Array<String> = census.bases;
		final pins: Array<String> = census.pins;
		final claims: Array<String> = census.claims;
		final deferred: Array<String> = census.deferred;
		return (macro class Generated {
			/** Hand every discovered case to `add`, in generation order. */
			public static function addAll(add: (utest.Test) -> Void): Void $b{adds}

			/** Fully-qualified name of every registered case, one per registration. */
			public static function classNames(): Array<String> return $v{names};

			/** Fixture-named methods utest will never run, each with its reason. */
			public static function deadTests(): Array<String> return $v{dead};

			/** `utest.Test` subclasses that carry no fixture, so registering them would be a no-op. */
			public static function baseClasses(): Array<String> return $v{bases};

			/** Every `@:pin`ned fixture as `<class>#<method> :: <role> :: <killers>`. */
			public static function pins(): Array<String> return $v{pins};

			/** Every declared mutation arm as `<name> :: <type>#<method> :: <cut> :: <note>`. */
			public static function arms(): Array<String> return $v{arms};

			/** Every arm the typer could not answer for, as `<name> :: <type>#<method>`. */
			public static function deferredArms(): Array<String> return $v{deferred};

			/** Every fixture whose prose claims a role no annotation records, as `<class>#<method> :: <kinds>`. */
			public static function claims(): Array<String> return $v{claims};
		}).fields;
	}

	/**
	 * Every module under `dir` that lives in a package, as dotted paths, and in `testFiles` each one whose name ends in
	 * `TEST_MODULE_SUFFIX`, mapped to its file.
	 *
	 * Root-level modules (`pack` still empty) are entry points, not cases —
	 * see the class doc.
	 */
	private static function collectModules(dir: String, pack: Array<String>, out: Array<String>, testFiles: Map<String, String>): Void {
		for (entry in FileSystem.readDirectory(dir)) {
			final full: String = Path.join([dir, entry]);
			if (FileSystem.isDirectory(full)) {
				collectModules(full, pack.concat([entry]), out, testFiles);
			} else if (entry.endsWith('.hx') && entry != AMBIENT_IMPORT_FILE) {
				final name: String = entry.substr(0, entry.length - '.hx'.length);
				final module: String = pack.concat([name]).join('.');
				if (pack.length > 0) {
					out.push(module);
					if (name.endsWith(TEST_MODULE_SUFFIX)) testFiles[module] = full;
				} else if (!ENTRY_POINT_MODULES.contains(module)) {
					Context.error(
						'$full is a root-level module under the test root, where only the $ENTRY_POINT_MODULES entry points live'
						+ ' — a test class there is discovered by nobody; move it into a package (unit/), or name it an entry point',
						Context.currentPos()
					);
				}
			}
		}
	}

	/** Classify one class: register it, refuse it by name, or record why it is not a case. */
	private static function consider(c: ClassType, census: TestCensus, arms: Array<MutationArm>): Void {
		if (c.isExtern || c.isInterface) return;
		final fq: String = qualified(c);
		final statics: Array<String> = [ for (f in c.statics.get()) if (isFixtureMethod(f)) f.name ];
		if (!isUtestCase(c)) {
			for (f in c.fields.get()) if (isFixtureMethod(f)) census.dead.push('$fq#${f.name} :: the class does not implement utest.ITest');
			for (name in statics) census.dead.push('$fq#$name :: the class does not implement utest.ITest');
			return;
		}
		for (name in statics) census.dead.push('$fq#$name :: static, and utest discovers instance methods only');
		collectFixtureRecords(c, census, arms);
		if (fixtureNames(c).length == 0) {
			census.bases.push(fq);
			return;
		}
		if (c.isPrivate)
			Context.error(
				'$fq carries fixtures but is private, so no generated registration can name it'
				+ ' — make it public or move it to its own module',
				c.pos
			);
		if (c.isAbstract)
			Context.error(
				'$fq carries fixtures but is abstract, so utest cannot instantiate it — move the fixtures down to a concrete subclass',
				c.pos
			);
		if (moduleName(c) != c.name)
			Context.error(
				'$fq carries fixtures but is a sub-module type, and Type.getClassName does not spell it'
				+ ' the way an APQ_TEST filter does — move it to its own module',
				c.pos
			);
		if (!hasNullaryConstructor(c))
			Context.error(
				'$fq carries fixtures but has no argument-less constructor, so the generated registration cannot build it', c.pos
			);
		census.registered.push(c);
	}

	/** `add(new pack.Name())` for one discovered case. */
	private static function newCase(c: ClassType): Expr {
		final path: TypePath = { pack: c.pack, name: c.name };
		final construct: Expr = { expr: ENew(path, []), pos: c.pos };
		return macro add($construct);
	}

	/** Does `c` or any ancestor implement `utest.ITest` — the interface `Runner.addCase` dispatches on. */
	private static function isUtestCase(c: ClassType): Bool {
		var cursor: Null<ClassType> = c;
		while (cursor != null) {
			for (implemented in cursor.interfaces) {
				final iface: ClassType = implemented.t.get();
				if (iface.name == 'ITest' && iface.pack.length == 1 && iface.pack[0] == 'utest') return true;
			}
			cursor = superOf(cursor);
		}
		return false;
	}

	/** Fixture method names visible on `c`, own and inherited, deduplicated by override. */
	private static function fixtureNames(c: ClassType): Array<String> {
		final out: Array<String> = [];
		var cursor: Null<ClassType> = c;
		while (cursor != null) {
			for (f in cursor.fields.get()) if (isFixtureMethod(f) && !out.contains(f.name)) out.push(f.name);
			cursor = superOf(cursor);
		}
		return out;
	}

	/** `TestBuilder.isTestName` applied to a method field — a prefix test, not an exact one. */
	private static function isFixtureMethod(f: ClassField): Bool {
		return isMethod(f) && FIXTURE_PREFIXES.exists(prefix -> f.name.startsWith(prefix));
	}

	/** Can `new C()` be written — the nearest constructor in the chain takes no required argument. */
	private static function hasNullaryConstructor(c: ClassType): Bool {
		var cursor: Null<ClassType> = c;
		while (cursor != null) {
			final ctor: Null<Ref<ClassField>> = cursor.constructor;
			if (ctor != null) return switch Context.follow(ctor.get().type) {
				case TFun(args, _): args.foreach(a -> a.opt);
				case _: false;
			};
			cursor = superOf(cursor);
		}
		return false;
	}

	/**
	 * Validate the `@:pin` / `@:killer` pair on each fixture of `c`, and record what
	 * its doc comment claims WITHOUT one.
	 *
	 * A `@:pin('control')` with no `@:killer` is a build error: a control whose
	 * killing arm nobody names is a claim the reviewer has to take on trust, which
	 * is the state this metadata exists to end. A `@:killer` naming an arm
	 * `test/testkit/arms` does not declare is the same error one level down — the
	 * name was free text until the registry existed, so nothing said the arm could be
	 * found, let alone run.
	 *
	 * The census is the same question asked of the PROSE. `testkit.ProseClaims` reads
	 * a fixture's doc comment for the four conventions the metadata was meant to
	 * replace — an arm, a control, a base-redness, a vacuity audit — and every claim
	 * no annotation records lands in `TestRegistry.claims()`. Nothing is refused here:
	 * a build error would need a built binary to regenerate the list it complains
	 * about, so the ratchet is `unit.ProseClaimCensusTest` instead.
	 */
	private static function collectFixtureRecords(c: ClassType, census: TestCensus, arms: Array<MutationArm>): Void {
		final fq: String = qualified(c);
		for (f in c.fields.get()) if (isFixtureMethod(f)) {
			final roles: Array<MetadataEntry> = f.meta.extract(PIN_META);
			final killers: Array<String> = [ for (entry in f.meta.extract(KILLER_META)) for (arg in metaArgs(entry)) arg ];
			final roleNames: Array<String> = [ for (entry in roles) for (arg in metaArgs(entry)) arg ];
			final unrecorded: Array<String> = ProseClaims.unrecorded(f.doc, roleNames, killers);
			if (unrecorded.length > 0) census.claims.push(ProseClaims.render('$fq#${f.name}', unrecorded));
			if (roles.length == 0) {
				if (killers.length > 0)
					Context.error(
						'$fq#${f.name} carries @$KILLER_META without @$PIN_META — a killer names the arm that must break a PINNED fixture',
						f.pos
					);
				continue;
			}
			if (roles.length > 1) Context.error('$fq#${f.name} carries @$PIN_META more than once', f.pos);
			final args: Array<String> = metaArgs(roles[0]);
			if (args.length != 1)
				Context.error(
					'$fq#${f.name}: @$PIN_META expects exactly one role string, e.g. @$PIN_META(\'$CONTROL_ROLE\')', roles[0].pos
				);
			final role: String = args[0];
			if (role == CONTROL_ROLE && killers.length == 0)
				Context.error(
					'$fq#${f.name} is @$PIN_META(\'$CONTROL_ROLE\') with no @$KILLER_META'
					+ ' — a control no arm kills proves nothing; name the arm or drop the pin',
					f.pos
				);
			for (killer in killers) {
				if (AutoKillerReader.isAuto(killer)) {
					checkAutoKiller(killer, role, '$fq#${f.name}', f.pos);
					continue;
				}
				if (MutationArms.find(arms, killer) == null)
					Context.error(
						'$fq#${f.name} names @$KILLER_META(\'$killer\'), which $ARMS_LABEL declares no arm for'
						+ ' — declare the arm (layer, member, cut) or fix the name; an arm nobody can run is prose retyped as metadata',
						f.pos
					);
				if (!census.killers.contains(killer)) census.killers.push(killer);
			}
			census.pins.push('$fq#${f.name} :: $role :: ${killers.join(',')}');
		}
	}

	/**
	 * Cross-check the registry against the tree in the direction `collectPins`
	 * cannot: every declared arm must still be NAMED by a `@:killer`, and must
	 * still ADDRESS a member that exists.
	 *
	 * The second half is what makes the registry more than a name list. An arm is
	 * a recipe against one member; a slice that renames or moves that member
	 * leaves the recipe pointing at nothing, and until somebody RUNS the arm
	 * nothing says so — lines an arm depended on have been moved into another file
	 * before the pin naming that arm was ever read back. Asking the compiler costs
	 * nothing here: every module an
	 * arm names is in the test build already — but it can only be asked about a
	 * module this build TYPES. A module whose types are all behind `#if macro`
	 * contributes none, and that is a third answer, not a failure: the arm goes
	 * on `deferred`, and `unit.MutationArmAddressTest` asks the parser the same
	 * question of the file the runner patches.
	 */
	private static function checkArms(arms: Array<MutationArm>, killers: Array<String>, deferred: Array<String>): Void {
		for (arm in arms) {
			if (!killers.contains(arm.name))
				Context.error(
					'$ARMS_LABEL declares "${arm.name}", which no @$KILLER_META in the test tree names'
					+ ' — an arm exists to kill a pin, so give it one or drop it',
					Context.currentPos()
				);
			final types: Null<Array<Type>> = moduleTypes(ArmTypePath.moduleOf(arm.type));
			if (types == null) {
				Context.error(
					'$ARMS_LABEL: "${arm.name}" names the type ${arm.type}, and no module of that path is on the classpath'
					+ ' — check the spelling, or the root the module lives under',
					Context.currentPos()
				);
			}
			// A non-default kind addresses something the TYPER has no question for — a grammar
			// declaration's `@:re` terminal is a module-level `MetaCall`, and an abstract is not a
			// `ClassType` to ask for a method at all. Same third answer as a `#if macro` module:
			// deferred to the parser, which reads the file the runner patches.
			else if (types.length == 0 || arm.kind != MutationArms.DEFAULT_KIND) {
				deferred.push('${arm.name} :: ${MutationArms.address(arm)}');
			} else {
				final owner: Null<ClassType> = classIn(types, arm.type, arm.method);
				if (owner == null)
					Context.error(
						'$ARMS_LABEL: "${arm.name}" names the type ${arm.type}, which resolves to no class', Context.currentPos()
					);
				else if (!declaresMethod(owner, arm.method))
					Context.error(
						'$ARMS_LABEL: "${arm.name}" cuts ${arm.type}#${arm.method}, and ${arm.type} declares no such method'
						+ ' — a rename or a move left the arm behind; re-point it at the member the cut belongs to now',
						Context.currentPos()
					);
			}
		}
	}

	/**
	 * Hold the files on disk and the registration to one count: every `*Test` module registers exactly one class, and every
	 * registered class is the main type of a `*Test` module.
	 *
	 * Either half failing is a test nobody runs or a runner nobody named — and with both halves enforced, the files ARE the
	 * census, so no hand-kept list of the registered names has to mirror them and be merged by every slice. Exactly one
	 * holds by construction: a registered class is its module's main type, and a module has one.
	 */
	private static function checkTestFiles(registered: Array<ClassType>, testFiles: Map<String, String>): Void {
		final registeredModules: Array<String> = [];
		for (c in registered) {
			if (!testFiles.exists(c.module))
				Context.error(
					'${qualified(c)} is a registered test class in a module not named *$TEST_MODULE_SUFFIX'
					+ ' — rename the class and its file to end in $TEST_MODULE_SUFFIX, so the files on disk count the suite',
					c.pos
				);
			registeredModules.push(c.module);
		}
		for (module => file in testFiles) if (!registeredModules.contains(module))
			Context.error(
				'$file is named *$TEST_MODULE_SUFFIX.hx and registers no test class — its main type must implement utest.ITest'
				+ ' and carry a test*/spec* method; a helper or a shared base takes a name that does not end in $TEST_MODULE_SUFFIX',
				Context.makePosition({ file: file, min: 0, max: 0 })
			);
	}

	/**
	 * The types module `path` contributes to THIS build, or null when no module of
	 * that path is on the classpath at all.
	 *
	 * The two answers `Context.getModule` gives for a module it produces no class from
	 * are NOT the same fact, and the whole macro-time half of the engine sits on the
	 * difference. A probe compiled against `src` shows it:
	 * `anyparse.macro.NoSuchModuleAtAll` THROWS `Type not found`, while
	 * `anyparse.macro.WriterLowering` and `anyparse.macro.Lowering` each answer `ok, 0
	 * type(s)` — the file is on the classpath and every type in it is behind
	 * `#if macro`, which a non-macro build excludes. Collapsing the two, as this
	 * function's predecessor did, made every macro-time member unaddressable by an arm
	 * and made a typo indistinguishable from one.
	 *
	 * There is no build-macro route around that, and both dodges were tried rather
	 * than argued. `Context.getModule` types into the context being COMPILED, not the
	 * one the macro runs in — `Context.defined('macro')` reads false inside a macro
	 * function during a js build, and `Type.resolveClass` at macro runtime answers null
	 * for macro-side and runtime-side classes alike. The other dodge, a `@:build` on a
	 * type declared inside `#if macro`, is a compiler refusal in as many words:
	 * `You cannot use @:build inside a macro`.
	 */
	private static function moduleTypes(path: String): Null<Array<Type>> {
		return try Context.getModule(path) catch (exception: Exception) null;
	}

	/**
	 * The class of `types` that owns `method`: the one the dotted path NAMES if it declares the
	 * method, else any class of the same MODULE that does — or null when nothing there declares it.
	 *
	 * `type` is a MODULE path everywhere else in this machinery: `MutationArms.candidateFiles` maps
	 * it straight to a file and `dev mutation-arm` resolves it the same way by hand, and the
	 * cut the runner applies is a file-scoped `<kind>:<member>` selector that never asks which class
	 * of the file declares the member. Only this check read it as a CLASS, and the disagreement cost
	 * a whole shape of arm: a member of a SUB-MODULE type (`AddressIndex` in `Address.hx`,
	 * `TreeAddresser` beside it — this repo is full of them) could be cut by the runner and by the
	 * parser-side address test, and was rejected here as "declares no such method".
	 *
	 * Falling back does weaken the typo guard by exactly the module's own type list: a path naming a
	 * class that is gone still resolves while a sibling in the file declares the member. What it
	 * cannot do is let a MISSING member through, which is the regression the check exists to catch.
	 */
	private static function classIn(types: Array<Type>, path: String, method: String): Null<ClassType> {
		final sub: Null<String> = ArmTypePath.subTypeOf(path);
		final parts: Array<String> = path.split('.');
		final named: Array<ClassType> = [];
		final owning: Array<ClassType> = [];
		for (moduleType in types) switch moduleType {
			case TInst(ref, _):
				final c: ClassType = ref.get();
				if (c.name == parts[parts.length - 1]) named.push(c);
				if (sub == null && declaresMethod(c, method)) owning.push(c);
			case _:
		}
		return if (named.length > 0 && declaresMethod(named[0], method))
			named[0]
		else if (owning.length > 0)
			owning[0]
		else if (named.length > 0)
			named[0]
		else
			null;
	}

	/** Does `c` declare a method called `name` — static or instance, private or public. */
	private static function declaresMethod(c: ClassType, name: String): Bool {
		// the constructor is no field: the typer keeps it apart, and an arm cuts it as `FnMember:new` like any method
		return c.fields.get().exists(f -> f.name == name && isMethod(f))
			|| c.statics.get().exists(f -> f.name == name && isMethod(f))
			|| (name == 'new' && c.constructor != null);
	}

	/** Is this field a method rather than a variable or a property. */
	private static function isMethod(f: ClassField): Bool {
		return switch f.kind {
			case FMethod(_): true;
			case _: false;
		};
	}

	/** The string arguments of one metadata entry; anything else is a build error. */
	private static function metaArgs(entry: MetadataEntry): Array<String> {
		final params: Null<Array<Expr>> = entry.params;
		return params == null ? [] : params.map(param -> switch param.expr {
			case EConst(CString(s, _)): s;
			case _: Context.error('@${entry.name} expects string arguments', param.pos);
		});
	}

	/** The superclass of `c`, or `null` at the top of the chain. */
	private static function superOf(c: ClassType): Null<ClassType> {
		final parent: Null<{ t: Ref<ClassType>, params: Array<Type> }> = c.superClass;
		return parent?.t.get();
	}

	/** `pack.Name`, the spelling `Type.getClassName` produces at runtime. */
	private static function qualified(c: ClassType): String return c.pack.length == 0 ? c.name : '${c.pack.join('.')}.${c.name}';

	/** Last segment of the module `c` was declared in. */
	private static function moduleName(c: ClassType): String {
		final parts: Array<String> = c.module.split('.');
		return parts[parts.length - 1];
	}

	/** A census registering exactly `classes`, each a `utest.Test` class of the test tree, and holding nothing else. */
	private static function narrowCensus(classes: Array<String>): TestCensus {
		final registered: Array<ClassType> = [];
		for (name in classes) switch Context.getType(name) {
			case TInst(ref, _) if (isUtestCase(ref.get())):
				registered.push(ref.get());
			case _:
				Context.error('${NarrowBuild.DEFINE} names $name, which is not a test class', Context.currentPos());
		}
		return {
			registered: registered,
			dead: [],
			bases: [],
			pins: [],
			killers: [],
			deferred: [],
			claims: []
		};
	}

	/**
	 * Cross-check the mutant ledger against the tree in the direction the build can ask: every accepted survivor must still
	 * ADDRESS a member that exists. Whether its site still hashes as recorded needs the parser, which a macro cannot run: the
	 * suite asks it (`unit.dev.MutantLedgerTest`). A module this build does not type (all behind `#if macro`) is left to that test.
	 */
	private static function checkMutants(records: Array<AcceptedMutant>): Void {
		for (record in records) {
			final types: Null<Array<Type>> = moduleTypes(ArmTypePath.moduleOf(record.type));
			final dropped: String =
				'drop it with `dev mutant-accept --drop ${record.type}#${record.member}@${record.site} --operator ${record.mutator}`';
			if (types == null) {
				Context.reportError(
					'$MUTANTS_LABEL accepts a survivor of ${record.type}#${record.member}, and no module of that path is on the classpath'
					+ ' — $dropped, then accept the survivor again where the type lives now',
					Context.currentPos()
				);
			} else if (types.length > 0) {
				final owner: Null<ClassType> = classIn(types, record.type, record.member);
				if (owner == null || !declaresMethod(owner, record.member))
					Context.reportError(
						'$MUTANTS_LABEL accepts a survivor of ${record.type}#${record.member}, and ${record.type} declares no such method'
						+ ' — a rename or a move left the record behind; $dropped'
						+ ', then accept the survivor again at the member it belongs to now',
						Context.currentPos()
					);
			}
		}
	}

	/** Reads the ledger in `directory` and reports what is wrong with it and with each record it holds. */
	private static function checkLedger(directory: String): Void {
		final ledger: MutantTable = MutantRecords.parseDirectory(directory);
		for (error in ledger.errors) Context.reportError('$MUTANTS_LABEL/$error', Context.currentPos());
		checkMutants(ledger.records);
	}

	private static function checkAutoKiller(killer: String, role: String, fixture: String, pos: Position): Void {
		if (role != CONTROL_ROLE) Context.error('$fixture: @$KILLER_META(\'$killer\') requires a control pin', pos);
		final target: Null<AutoKiller> = try AutoKillerReader.parse(killer) catch (exception: Exception) null;
		if (target == null) Context.error('$fixture: malformed automatic killer "$killer", expected auto:<Type>.<member>', pos);
		final type: String = target.type;
		final method: String = target.member;
		final module: String = ArmTypePath.moduleOf(type);
		final types: Array<Type> = moduleTypes(module) ?? [];
		for (entry in types) switch entry {
			case TInst(ref, _):
				final owner: ClassType = ref.get();
				final main: Bool = qualified(owner) == module;
				if ((main ? module : '$module.${owner.name}') == type && declaresMethod(owner, method)) return;
			case _:
		}
		Context.error('$fixture: automatic killer "$killer" must name a method declared by a class available to the test build', pos);
	}

}
