package unit.check.common.types;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

using StringTools;

/** What one fix run left: the text of `U.hx` and what the run said on stderr. */
private typedef FixRun = { final user: String; final said: String; }

/**
 * A type the compiler names for ONE build is not written when a member the declaration reaches is declared per `#if`
 * branch with another type: the whole `apq lint --fix` path with a real compiler over a project whose oracle builds one
 * of the branches.
 */
class ExplicitTypeIfBranchTest extends Test {

	/** `texture` returns another type per branch, `same` one type in both, `three` one type in two of its three branches. */
	private static final OWNER: String = 'class AM {
	#if pixijs
	public static function texture(a:String):Tex
		return new Tex();
	#else
	public static function texture(a:String):String
		return a;
	#end

	#if pixijs
	public static function same(a:String):String
		return a + a;
	#else
	public static function same(a:String):String
		return a;
	#end

	#if heaps
	public static function three(a:String):Tex
		return new Tex();
	#elseif pixijs
	public static function three(a:String):String
		return a + a;
	#else
	public static function three(a:String):String
		return a;
	#end

	public static function alias(a:String):Al
		return null;
}
';

	/** The types of the project, one of them an alias of another type per branch. */
	private static final TYPES: Array<{ name: String, source: String }> = [
		{ name: 'src/AM.hx', source: OWNER },
		{ name: 'src/Tex.hx', source: 'class Tex {\n\tpublic function new() {}\n}\n' },
		{ name: 'src/Al.hx', source: 'typedef Al = #if pixijs Tex #else String #end;\n' }
	];

	/** The build of the `#else` branches. */
	private static final PLAIN: String = '-cp src\n--no-output\n-neko o.n\nU\n';

	/** The build of the `#if pixijs` branches. */
	private static final PIXI: String = '-cp src\n--no-output\n-D pixijs\n-neko o.n\nU\n';

	/** The four shapes of an initializer reaching the member and a field are left, the decline naming the member. */
	@:pin('control')
	@:killer('M-BRANCH-GATE-OFF')
	public function testATypeOfOneBranchIsNotWritten(): Void {
		final run: Null<FixRun> = fixed('"plain.hxml"', 'class U {
	static final field = AM.texture(\'q\');

	static function main():Void {
		final xs:Array<String> = [\'a\'];
		final one = AM.texture(\'a\');
		final two = xs.map(e -> AM.texture(e));
		final three = [for (e in xs) AM.texture(e)];
		final four = xs.length > 1 ? [for (e in xs) AM.texture(e)] : [for (e in xs) AM.texture(e + e)];
		final five = AM.same(\'a\');
		final six = xs.map(e -> AM.same(e));
		final seven = AM.alias(\'a\');
		final eight = xs.map(e -> AM.alias(e));
		trace(field, one, two, three, four, five, six, seven, eight);
	}
}
');
		if (run == null) return;
		for (name in ['field', 'one', 'two', 'three', 'four'])
			Assert.isTrue(run.user.contains('final $name = '), '`$name` keeps no type: another branch returns another one');
		Assert.isTrue(run.said.contains('`AM.texture` is declared per `#if` branch'), 'the decline names the member: ${run.said}');
		for (typed in ['five:String', 'six:Array<String>', 'seven:Al', 'eight:Array<Al>'])
			Assert.isTrue(run.user.contains('final $typed = '), '`$typed` is the type in every build: ${run.user}');
	}

	/** Two builds naming one type cover two of the three branches; the region of `reg` admits only one branch of `texture`. */
	@:pin('control')
	@:killer('M-BRANCH-GATE-OFF')
	public function testBuildsThatAgreeAreNoLicence(): Void {
		final run: Null<FixRun> = fixed('[{"hxml":"plain.hxml"},{"hxml":"pixi.hxml"}]', 'class U {
	static function main():Void {
		final agreed = AM.three(\'a\');
		trace(agreed);
	}

	#if pixijs
	static function reg():Void {
		final admitted = AM.texture(\'a\');
		trace(admitted);
	}
	#end
}
');
		if (run == null) return;
		Assert.isTrue(run.user.contains('final agreed = '), 'the `heaps` branch no build compiles returns another type');
		Assert.isTrue(run.said.contains('`AM.three` is declared per `#if` branch'), 'the decline names the member: ${run.said}');
		Assert.isTrue(run.user.contains('final admitted:Tex = '), 'every build that compiles the local takes one branch: ${run.user}');
	}

	/** The verified phase rewrites the file first, so the index is built again before the branches are read. */
	@:pin('control')
	@:killer('M-RISKY-INDEX-STALE')
	public function testAFileTheVerifiedPhaseRewroteIsStillRead(): Void {
		final run: Null<FixRun> = fixed('"plain.hxml"', 'class U {
	private static var count:Int = 3;

	static function main():Void {
		final five = AM.same(\'a\');
		trace(five, count);
	}
}
', ['--rule', 'prefer-final-field']);
		if (run == null) return;
		Assert.isTrue(run.user.contains('static final count:Int'), 'the verified phase rewrote the file: ${run.user}');
		Assert.isTrue(run.user.contains('final five:String = '), 'the local is typed all the same: ${run.user}');
	}

	/** The parameter a supertype method declares per branch, copied with no compiler at all. */
	@:pin('control')
	@:killer('M-INHERITED-PARAM-FIRST-BRANCH')
	public function testAnInheritedParameterTakesNoBranchsType(): Void {
		#if (sys || nodejs)
		final sink: String = 'interface Sink {
	#if pixijs
	function put(a:Int):Void;
	#else
	function put(a:String):Void;
	#end
	#if pixijs
	function drop(a:Int):Void;
	#else
	function drop(a:Int):Void;
	#end
}
';
		final before: String = 'class U implements Sink {
	public function new() {}

	public function put(a):Void {}

	public function drop(a):Void {}
}
';
		final dir: String = CliFixture.writeTree('eltifbranch', [
			{ name: 'src/Sink.hx', source: sink },
			{ name: 'src/U.hx', source: before },
			{ name: 'hxformat.json', source: '{}' }
		]);
		final out: String = CliFixture.inDir(dir, ['lint', 'src', '--rule', 'explicit-type', '--fix']);
		final user: String = File.getContent('$dir/src/U.hx');
		CliFixture.removeDir(dir);
		Assert.isTrue(user.contains('put(a)'), 'another branch declares another parameter type: $user$out');
		Assert.isTrue(user.contains('drop(a:Int)'), 'every branch declares one parameter type: $user');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The fix run over the project of `TYPES` and `user` under `oracle`; null (the test passed as skipped) with no `haxe`. */
	private function fixed(oracle: String, user: String, ?rules: Array<String>): Null<FixRun> {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('eltifbranch', TYPES.concat([
			{ name: 'src/U.hx', source: user },
			{ name: 'plain.hxml', source: PLAIN },
			{ name: 'pixi.hxml', source: PIXI },
			{ name: 'hxformat.json', source: '{}' },
			{ name: 'apq.json', source: '{"compilerOracle":$oracle}' }
		]));
		final builds: Bool = CompilerOracle.typecheck('plain.hxml', dir).match(Confirmed);
		final args: Array<String> = [
			'lint',
			'src',
			'--rule',
			'explicit-local-type',
			'--rule',
			'explicit-type',
			'--fix'
		];
		var said: String = '';
		if (builds) said = CliFixture.captureStderr(() -> CliFixture.inDir(dir, args.concat(rules ?? [])));
		final written: String = File.getContent('$dir/src/U.hx');
		CliFixture.removeDir(dir);
		if (builds) return { user: written, said: said };
		Assert.pass('haxe unavailable — skipped');
		return null;
		#else
		Assert.pass('non-sys target');
		return null;
		#end
	}

}
