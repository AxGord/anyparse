package unit.check.common.design;

import anyparse.check.common.design.CallbackOutParam;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.GrammarPlugin;

/**
 * The `callback-out-param` check stays silent for a callback the callee stores or hands on: the call is not an out-parameter,
 * the result does not exist when the call returns.
 */
@:nullSafety(Strict)
final class CallbackOutParamEscapeTest extends Test {

	private static final USER_VOID: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
		+ '\t\tvar answer:Null<Bool> = null;\n\t\tfinal w:Waiter = new Waiter();\n'
		+ '\t\tw.whenDone(v -> answer = v);\n\t\ttrace(answer);\n\t}\n}\n';

	@:pin('control')
	@:killer('M-COP-ESCAPE-FLAGGED')
	public function testAStoredCallbackIsNotFlagged(): Void {
		final lib: String = 'package pkg;\n\nclass Waiter {\n\tvar done:Bool = false;\n\tfinal waits:Array<Bool->Void> = [];\n\n'
			+ '\tpublic function new() {}\n\n\tpublic function whenDone(callback:Bool->Void):Void {\n\t\tif (done) callback(true) else '
			+ 'waits.push(callback);\n\t}\n\n\tpublic function finish():Void {\n\t\tdone = true;\n\t\tfor (w in waits) w(true);\n\t}\n}\n';
		Assert.equals(
			0,
			findings([
				{ file: 'pkg/Waiter.hx', source: lib },
				{ file: 'pkg/User.hx', source: USER_VOID }
			]).length
		);
	}

	@:pin('control')
	@:killer('M-COP-ESCAPE-FLAGGED')
	public function testAFluentBuilderStoringItsHandlerIsNotFlagged(): Void {
		final lib: String = 'package pkg;\n\nclass Request<T> {\n\tvar ready:Bool = false;\n\tvar result:Null<T> = null;\n\tfinal '
			+ 'handlers:Array<T->Void> = [];\n\n\tpublic function new() {}\n\n\tpublic function success(handler:T->Void):Request<T> {\n'
			+ '\t\tif (ready) handler(result);\n\t\telse if (!handlers.contains(handler)) handlers.push(handler);\n\t\treturn this;\n'
			+ '\t}\n\n\tpublic function run():Void {\n\t\tfor (h in handlers) h(result);\n\t}\n}\n';
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():String {\n\t\tvar content:Null<String> = '
			+ 'null;\n\t\tnew Request<String>().success(r -> content = r).run();\n\t\treturn content;\n\t}\n}\n';
		Assert.equals(0, findings([{ file: 'pkg/Request.hx', source: lib }, { file: 'pkg/User.hx', source: user }]).length);
	}

	@:pin('control')
	@:killer('M-COP-ESCAPE-FORWARDED')
	public function testACallbackPassedOnToAnotherFunctionIsNotFlagged(): Void {
		final lib: String = 'package pkg;\n\nclass Waiter {\n\tpublic function new() {}\n\n'
			+ '\tpublic function whenDone(callback:Bool->Void):Void {\n\t\tSched.later(callback);\n\t}\n}\n\n'
			+ 'class Sched {\n\tpublic static function later(f:Bool->Void):Void {}\n}\n';
		Assert.equals(
			0,
			findings([
				{ file: 'pkg/Waiter.hx', source: lib },
				{ file: 'pkg/User.hx', source: USER_VOID }
			]).length
		);
	}

	private function findings(files: Array<{ file: String, source: String }>): Array<Violation> {
		return CheckFixture.violationsIn(new CallbackOutParam(), files, scoped(files));
	}

	private static function scoped(files: Array<{ file: String, source: String }>): GrammarPlugin {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: files,
				projectRoots: files,
				library: new LibrarySources(files),
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		return plugin;
	}

}
