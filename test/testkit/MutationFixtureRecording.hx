package testkit;

import dev.MutationFixtureFailure;
import dev.MutationFixtureFile;
import dev.MutationFixtureReport;
import haxe.CallStack;
import utest.Assertation;
import utest.Runner;
import utest.ui.common.ClassResult;
import utest.ui.common.FixtureResult;
import utest.ui.common.PackageResult;
import utest.ui.common.ResultAggregator;
import utest.ui.common.ResultStats;

/** Records mutation evidence from the same utest fixture model as the plain-text reporter. */
@:nullSafety(Strict) final class MutationFixtureRecording {

	public static function follow(runner: Runner, path: Null<String>, executed: () -> Int): Void {
		if (path == null || path == '') return;
		final destination: String = path;
		final aggregate: ResultAggregator = new ResultAggregator(runner, true);
		aggregate.onComplete.add(result -> MutationFixtureFile.save(destination, report(result, executed())));
	}

	/** Consume the destination before any child suite can inherit it. */
	public static function takePath(): Null<String> {
		final path: Null<String> = Sys.getEnv(MutationFixtureFile.ENV);
		if (path != null) Sys.putEnv(MutationFixtureFile.ENV, null);
		return path;
	}

	public static function report(result: PackageResult, executed: Int): MutationFixtureReport {
		final stats: ResultStats = result.stats;
		final fixtures: Array<MutationFixtureFailure> = [];
		var noTests: Bool = false;
		for (packageName in result.packageNames()) {
			final pack: PackageResult = result.getPackage(packageName);
			for (className in pack.classNames()) {
				final cls: Null<ClassResult> = pack.getClass(className);
				if (cls == null) continue;
				final qualified: String = packageName == '' ? className : '$packageName.$className';
				for (method in cls.methodNames()) {
					final fixture: Null<FixtureResult> = cls.get(method);
					if (fixture == null) continue;
					if (qualified == '' && method == '') {
						noTests = true;
					} else if (!fixture.stats.isOk) {
						final diagnostics: Array<String> = [];
						for (assertion in fixture) {
							final detail: Null<String> = describe(assertion);
							if (detail != null) diagnostics.push(detail);
						}
						fixtures.push({ name: '$qualified.$method', diagnostics: diagnostics });
					}
				}
			}
		}
		return {
			runs: [{
				executed: executed,
				assertions: stats.assertations,
				successes: stats.successes,
				failures: stats.failures,
				errors: stats.errors,
				warnings: stats.warnings,
				ok: stats.isOk,
				noTests: noTests,
				fixtures: fixtures
			}]
		};
	}

	private static function describe(assertion: Assertation): Null<String> {
		return switch assertion {
			case Failure(message, pos): '    line: ${pos.lineNumber}, $message';
			case Warning(message): '    $message';
			case Error(error, stack), SetupError(error, stack), TeardownError(error, stack), AsyncError(error, stack):
				'    ${Std.string(error)}${CallStack.toString(stack)}';
			case TimeoutError(missed, stack): '    missed async calls: $missed${CallStack.toString(stack)}';
			case Ignore(reason) if (reason != null && reason != ''): '    With reason: $reason';
			case Success(_), Ignore(_): null;
		};
	}

}
