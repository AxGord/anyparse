package unit.check.common.design;

import anyparse.check.Severity;
import anyparse.check.common.design.MaxParameters;

/**
 * The `max-parameters` check: a named function declaring more parameters than the project allows. The fixtures lower the
 * maximum to two, so each one shows only the shape it is about; what is reported is compared as the list of names.
 */
class MaxParametersCheckTest extends Test {

	private static final MAX_TWO: String = '{"rules": {"max-parameters": {"enabled": true, "max": 2}}}';
	private static final ENABLED: String = '{"rules": {"max-parameters": true}}';

	/** Three parameters: one past the lowered maximum. */
	private static final THREE: String = 'a: Int, b: Int, c: Int';

	private static final WIDE: String = 'interface Wide {\n\tfunction f($THREE): Void;\n}\n';

	@:pin('control')
	@:killer('M-MAX-PARAMS-BOUNDARY')
	public function testTheDefaultAllowsSeven(): Void {
		final seven: String = [ for (i in 0...7) 'p$i: Int' ].join(', ');
		final found: Array<Violation> = CheckFixture.fixRunUnder(
			new MaxParameters(), 'class C {\n\tfunction seven($seven) {}\n\tfunction eight($seven, last: Int) {}\n}\n', ENABLED
		)
			.violations;
		Assert.equals(1, found.length);
		Assert.equals('max-parameters', found[0].rule);
		Assert.equals(Severity.Info, found[0].severity);
		Assert.equals('function \'eight\' declares 8 parameters (max 7) — a structure type would carry them by name', found[0].message);
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-OPTION')
	public function testAProjectDeclaresItsMaximum(): Void {
		assertReported(['f'], 'class C {\n\tfunction f($THREE) {}\n\tfunction g(a: Int, b: Int) {}\n}\n');
	}

	/** Optional and rest parameters count, a constructor and a module-level function are functions. */
	@:pin('guard')
	public function testEveryParameterFormAndFunctionFormCounts(): Void {
		assertReported(
			['new', 'opt', 'rest', 'top'],
			'class C {\n\tfunction new($THREE) {}\n\tfunction opt(a: Int, ?b: Int, c: Int = 1) {}\n'
			+ '\tfunction rest(a: Int, b: Int, ...c: Int) {}\n}\nfunction top($THREE) {}\n'
		);
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-LOCALS')
	@:killer('M-MAX-PARAMS-LAMBDA')
	public function testANamedLocalFunctionIsJudgedAndALambdaIsNot(): Void {
		assertReported(
			['plain', 'inlined', 'named'],
			'class C {\n\tfunction f() {\n\t\tfunction plain($THREE) {}\n\t\tinline function inlined($THREE) {}\n'
			+ '\t\tfinal e = function named($THREE) {};\n\t\tfinal l = ($THREE) -> a;\n\t\tfinal u = function($THREE) {};\n\t}\n}\n'
		);
	}

	/** Two branches of one region are two builds: the widest one is the count. */
	@:pin('control')
	@:killer('M-MAX-PARAMS-BRANCHES-ADDED')
	public function testExclusiveBranchesAreNotAddedUp(): Void {
		assertReported(
			['wide', 'late'],
			'class C {\n\tfunction narrow(a: Int, #if js b: Int #else c: Int #end) {}\n\tfunction wide(a: Int, #if js b: Int, d: Int '
			+ '#else c: Int #end) {}\n\tfunction late(a: Int, #if js b: Int #else c: Int, d: Int #end) {}\n}\n'
		);
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-OVERRIDE')
	public function testAnOverrideIsSilent(): Void {
		assertReported(
			[], 'class C extends Gone {\n\toverride public function f($THREE) {}\n\t#if js override #end public function g($THREE) {}\n}\n'
		);
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-FINAL-HOLDS')
	public function testAnOverrideWrittenAfterFinalIsSilent(): Void {
		assertReported([], 'class C extends Gone {\n\tfinal override function f($THREE) {}\n}\n');
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-EXTERN-MEMBER')
	public function testAnExternMemberIsSilent(): Void {
		assertReported(['g'], 'class C {\n\textern public function f($THREE): Void;\n\tfunction g($THREE) {}\n}\n');
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-EXTERN-TYPE')
	public function testAMemberOfAnExternTypeIsSilent(): Void {
		assertReported(
			[],
			'extern class A {\n\tfunction f($THREE): Void;\n}\nextern final class B {\n\t#if js\n\tfunction f($THREE): Void;\n\t#end\n}\n'
		);
	}

	/** The interface's own declaration is the one to shorten, so it is the one reported. */
	@:pin('control')
	@:killer('M-MAX-PARAMS-SUPERTYPE')
	public function testAMethodAnInterfaceDeclaresIsReportedThereOnly(): Void {
		assertReported(['f', 'own'], '${WIDE}class C implements Wide {\n\tfunction f($THREE) {}\n\tfunction own($THREE) {}\n}\n');
	}

	/** Haxe lets an abstract method be implemented without the `override` keyword. */
	@:pin('control')
	@:killer('M-MAX-PARAMS-SUPERTYPE')
	public function testAnImplementedAbstractMethodIsReportedInTheBaseOnly(): Void {
		assertReported(
			['f'], 'abstract class Base {\n\tabstract function f($THREE): Void;\n}\nclass C extends Base {\n\tfunction f($THREE) {}\n}\n'
		);
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-REGION-HOST')
	public function testAnImplementationUnderAConditionIsSilent(): Void {
		assertReported(['f'], '${WIDE}class C implements Wide {\n\t#if js\n\tfunction f($THREE) {}\n\t#end\n}\n');
	}

	/** An interface nobody can read may declare any method, but no constructor and no static. */
	@:pin('control')
	@:killer('M-MAX-PARAMS-STATIC')
	public function testAnUnreadInterfaceSilencesOnlyWhatItCouldDeclare(): Void {
		assertReported(
			['new', 'shared'],
			'class C implements gone.Away {\n\tfunction new($THREE) {}\n\tfunction maybe($THREE) {}\n'
			+ '\tstatic function shared($THREE) {}\n}\n'
		);
	}

	@:pin('control')
	@:killer('M-MAX-PARAMS-CONSTRUCTOR')
	public function testAConstructorIsJudgedBesideItsSuperclass(): Void {
		assertReported(
			['new', 'new'],
			'class Base {\n\tfunction new($THREE) {}\n}\nclass C extends Base {\n\tfunction new($THREE) {\n\t\tsuper(a, b, c);\n\t}\n}\n'
		);
	}

	/** The count may move without the finding becoming another one; the maximum is part of what it says. */
	@:pin('control')
	@:killer('M-MAX-PARAMS-IDENTITY')
	public function testTheCountIsNotPartOfTheIdentity(): Void {
		final check: MaxParameters = new MaxParameters();
		final identity: String = check.messageIdentity('function \'f\' declares 8 parameters (max 7)');
		Assert.equals(identity, check.messageIdentity('function \'f\' declares 9 parameters (max 7)'));
		Assert.notEquals(identity, check.messageIdentity('function \'f\' declares 8 parameters (max 6)'));
	}

	/** `expected`: the names of the functions reported in `source` with a maximum of two, in source order. */
	private function assertReported(expected: Array<String>, source: String): Void {
		final found: Array<Violation> = CheckFixture.fixRunUnder(new MaxParameters(), source, MAX_TWO).violations;
		Assert.same(expected, found.map(v -> v.message.split('\'')[1]));
	}

}
