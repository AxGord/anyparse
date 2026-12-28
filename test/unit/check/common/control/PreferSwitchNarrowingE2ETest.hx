package unit.check.common.control;

import anyparse.check.Check;
import anyparse.check.common.control.PreferSwitch;
import anyparse.check.common.control.PreferSwitchExpression;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

/**
 * What `prefer-switch` and `prefer-switch-expression` do to a chain whose tests narrow a nullable value, judged by the
 * compiler: every fixture is a strict null-safe class that compiles as it is written and compiles after the fix, whether
 * the chain became a switch or was left alone. The language narrows a field inside and past an `if`, and not in or past a
 * `switch` over it; a local or a parameter it narrows in both.
 */
@:nullSafety(Strict) final class PreferSwitchNarrowingE2ETest extends Test {

	/** A branch reads the field its own test, or the null test ahead of it, narrowed. */
	@:pin('control')
	@:killer('M-GUARD-RUN-NARROWING-DROPPED')
	@:killer('M-GUARD-RUN-NARROWING-BODY-UNREAD')
	@:killer('M-SWITCH-NARROWING-ELSE-UNREAD')
	public function testABranchReadingTheNarrowedFieldKeepsTheChain(): Void {
		settle(false, new PreferSwitch(), [
			'if (f == \'x\') return f.length; else if (f == \'y\') return 2; return 0;',
			'if (f == \'y\') return 2; else if (\'x\' == f) trace(\'$${f.length}\'); return 0;',
			'if (o.f == \'x\') return o.f.length; else if (o.f == \'y\') return 2; return 0;',
			'if (f == \'x\' && y == 1) return f.length; else if (f == \'y\' && y == 2) return 2; return 0;',
			'if (f == null) n(); else if (f == \'x\') return 1; else return f.length; return 0;'
		]);
		settle(false, new PreferSwitchExpression(), [
			'final k:Int = f == \'x\' ? f.length : f == \'y\' ? 2 : 0; return k;',
			'final k:Int = f == null ? 0 : f == \'y\' ? 2 : f.length; return k;'
		]);
	}

	/** The branch a null takes leaves or fills the field, so the code past the chain reads it narrowed. */
	@:pin('control')
	@:killer('M-GUARD-RUN-NARROWING-NULL-UNREAD')
	@:killer('M-SWITCH-NARROWING-CLOSING-UNREAD')
	@:killer('M-SWITCH-NARROWING-FILL-UNREAD')
	@:killer('M-LEAVE-MAY-JUMP-UNREAD')
	@:killer('M-LEAVE-MAY-VALUE-EXIT-UNREAD')
	public function testCodePastTheChainReadingTheNarrowedFieldKeepsTheChain(): Void {
		settle(false, new PreferSwitch(), [
			'if (f == null) return 0; else if (f == \'x\') return 1; final k:Int = f.length; return k;',
			'if (f == null) return 0; else if (f == \'x\') n(); return f.length;',
			'if (f == \'x\') y = 1; else if (f == null) return 0; return f.length;',
			'if (f == \'x\') n(); else if (f == \'y\') return 1; else return 0; return f.length;',
			'if (f == \'x\' && y == 1) n(); else if (f == \'y\' && y == 2) return 2; else return 0; return f.length;',
			'if (v == null) v = \'d\'; else if (v == \'x\') y = 1; return v.length;',
			'if (f == null) { try { n(); return 0; } catch (e:String) { return 1; } } else if (f == \'x\') return 1; return f.length;',
			'for (i in 0...3) { if (f == null) continue; else if (f == \'x\') n(); y += f.length; } return y;',
			'if (f == null) return 0; if (f == \'x\') return 1; final k:Int = f.length; return k;'
		]);
		settle(false, new PreferSwitchExpression(), [
			'final k:Int = f == null ? throw \'e\' : f == \'y\' ? 2 : 3; return k + f.length;',
			'final k:Int = if (f == null) return 0 else if (f == \'y\') 2 else 3; return k + f.length;'
		]);
	}

	/** A local and a parameter are narrowed by a switch as by the chain. */
	@:pin('control')
	@:killer('M-SWITCH-NARROWING-LOCAL-REFUSED')
	public function testALocalKeepsItsNarrowingInTheSwitch(): Void {
		settle(true, new PreferSwitch(), [
			'if (s == \'x\') return s.length; else if (s == \'y\') return 2; return 0;',
			'if (s == null) return 0; else if (s == \'x\') return 1; return s.length;',
			'if (s == null) n(); else if (s == \'x\') return 1; else return s.length; return 0;',
			'final t:Null<String> = f; if (t == null) return 0; else if (t == \'x\') return t.length; return t.length;',
			'if (s == \'x\' && y == 1) return s.length; else if (s == \'y\' && y == 2) return 2; return 0;'
		]);
		settle(true, new PreferSwitchExpression(), [
			'final k:Int = s == null ? throw \'e\' : s == \'y\' ? s.length : 3; return k + s.length;'
		]);
	}

	/** A chain that narrows the field for no code reading it is rewritten as any other. */
	@:pin('control')
	@:killer('M-SWITCH-NARROWING-NULL-BRANCH-READ')
	@:killer('M-SWITCH-NARROWING-ELSE-ALWAYS')
	@:killer('M-SWITCH-NARROWING-TUPLE-NULL')
	@:killer('M-SWITCH-NARROWING-CLOSING-FALLS')
	@:killer('M-SWITCH-NARROWING-NULL-FALLS')
	@:killer('M-SWITCH-NARROWING-PAST-UNREAD')
	@:killer('M-SWITCH-NARROWING-PAST-FUNCTION')
	public function testAChainNarrowingNothingIsRewritten(): Void {
		settle(true, new PreferSwitch(), [
			'if (f == \'x\') return 1; else if (f == \'y\') return 2; return size(f);',
			'if (f == \'x\') return 1; else if (f == \'y\') return 2; else return size(f);',
			'if (f == null) n(); else if (f == \'x\') return 1; return size(f);',
			'if (f == null) return size(f); else if (f == \'x\') return 1; return 0;',
			'if (f == null) return 0; else if (f == \'x\') return 1; return 2;',
			'if (f == null) return 0; if (f == \'x\') return 1; n(); return 2;',
			'if (f == \'x\') n(); else if (f == \'y\') return 1; else y = 1; return size(f);',
			'if (f == null && y == 1) return 0; else if (f == \'x\' && y == 2) return 1; else return size(f);'
		]);
		settle(true, new PreferSwitchExpression(), ['final k:Int = f == null ? 0 : f == \'y\' ? 2 : 3; return k + size(f);']);
	}

	/** Run `check` with its fix over one class per body: each compiles before and after, and holds a switch after when `rewritten`. */
	private function settle(rewritten: Bool, check: Check, bodies: Array<String>): Void {
		#if (sys || nodejs)
		final sources: Array<String> = [ for (i => body in bodies) classOf('K$i', body) ];
		final before: OracleOutcome = compiled(sources);
		if (before.match(Unavailable(_))) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		Assert.same(Confirmed, before, 'as written');
		final after: Array<String> = sources.map(CheckFixture.fixedSource.bind(check, _));
		for (i => source in after) Assert.equals(rewritten, source.indexOf('switch') >= 0, bodies[i]);
		Assert.same(Confirmed, compiled(after), 'after the fix');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A strict null-safe class running `body` over a nullable field `f`, a variable `v`, a parameter `s` and a structure `o`, ahead
	 * of a method reading `f`.
	 */
	private static function classOf(name: String, body: String): String {
		return '@:nullSafety(Strict) class $name {\n\tfinal f:Null<String> = null;\n\tvar v:Null<String> = null;\n\n'
			+ '\tpublic function new() {}\n\n\tfunction n():Int {\n\t\treturn 0;\n\t}\n\n\tfunction size(t:Null<String>):Int {\n\t\treturn '
			+ 't == null ? 0 : t.length;\n\t}\n\n\tfunction g(s:Null<String>, y:Int, o:{f:Null<String>}):Int {\n\t\t$body\n\t}\n\n'
			+ '\tfunction later():Int {\n\t\treturn size(f);\n\t}\n}\n';
	}

	#if (sys || nodejs)
	/** The compiler's answer over `sources`, the modules `K0`, `K1` and on. */
	private static function compiled(sources: Array<String>): OracleOutcome {
		final files: Array<{ name: String, source: String }> = [ for (i => source in sources) { name: 'K$i.hx', source: source } ];
		final names: Array<String> = [ for (i in 0...sources.length) 'K$i' ];
		files.push({ name: 'check.hxml', source: '-cp .\n${names.join('\n')}\n' });
		final dir: String = CliFixture.writeDir('switchnarrow', files);
		final outcome: OracleOutcome = CompilerOracle.typecheck('check.hxml', dir);
		CliFixture.removeDir(dir);
		return outcome;
	}
	#end

}
