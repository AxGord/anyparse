package unit.query;

import anyparse.query.FileIdentity;
import anyparse.query.ShownPath;

/** `ShownPath.of`: a file under the working directory is named from it however it is spelled, any other by its absolute path. */
final class ShownPathTest extends Test {

	@:pin('control')
	@:killer('M-SHOWN-PATH-ABSOLUTE')
	public function testTheNameDoesNotDependOnTheSpelling(): Void {
		#if (sys || nodejs)
		final cwd: String = FileIdentity.spelled(Sys.getCwd());
		Assert.equals('pkg/A.hx', ShownPath.of('pkg/A.hx'));
		Assert.equals('pkg/A.hx', ShownPath.of('$cwd/pkg/A.hx'));
		Assert.equals('$cwd-other/A.hx', ShownPath.of('$cwd-other/A.hx'), 'a sibling whose name opens alike is not under it');
		#else
		Assert.pass('non-sys target');
		#end
	}

}
