package unit.check.haxe.expressions;

import anyparse.check.SourceEntry;
import anyparse.check.haxe.expressions.PreferStaticExtension;
import anyparse.query.CanonicalEdit;
import anyparse.query.StdResolver;

/**
 * The receivers `prefer-static-extension` types past a plain annotated path — an alias written once per `#if` branch, a
 * field an abstract's `@:op(a.b)` resolver answers, a field of a call's result, a ternary — and the parentheses a receiver
 * looser than a postfix `.` needs. The fixture is the shape of the std's `haxe.xml.Access`.
 */
class StaticExtensionReceiverTest extends Test {

	/**
	 * The utility: `deco` is declared by no other fixture type, `own` by `Widget` too; both take any receiver, `read` and
	 * `scan` a `Raw`, `mark` what a `Raw` casts to. Whether a receiver fits `many`, `meld` or `each` is not told: two are
	 * overloads, the third takes a structural type.
	 */
	private static final EXT: String = 'class Ext {\n\tpublic static function deco(w:Dynamic, n:Int):Widget return null;\n\n'
		+ '\tpublic static function own(w:Dynamic):Widget return null;\n\n\tpublic static function read(r:Raw):Raw return r;\n\n'
		+ '\tpublic static function scan(r:Raw):Raw return r;\n\n\tpublic static function mark(t:Tag):Tag return t;\n\n\textern public '
		+ 'static overload inline function many(r:Raw):Raw return r;\n\n\textern public static overload inline function many(b:Bool):Raw '
		+ 'return null;\n\n\textern public static overload inline function meld(m:Made):Raw return null;\n\n\textern public static '
		+ 'overload inline function meld(b:Bool):Raw return null;\n\n\tpublic static function each<T>(it:Iterable<T>):Int return 0;\n}\n';

	/** Reaches a `Raw` only by its cast, and declares `scan` itself. */
	private static final LABEL: String =
		'abstract Label(Int) {\n\t@:to public function toRaw():Raw return null;\n\n\tpublic function scan():Raw return null;\n}\n';

	/**
	 * An abstract with declared properties and resolvers behind module-private abstracts: `node` answers a node, `nodes` a list,
	 * `att` reads and writes.
	 */
	private static final NODE: String = 'abstract Node(Raw) {\n\tpublic var widget(get, never):Widget;\n\tpublic var raw(get, never):Raw;\n'
		+ '\tpublic var duo(get, never):Duo;\n\tpublic var packed(get, never):Pack<Widget>;\n\tpublic var label(get, never):Label;\n'
		+ '\tpublic var maybe(get, never):Null<Widget>;\n\n\tpublic function fetch():Null<Widget> return null;\n\n'
		+ '\tpublic var rawPacked(get, never):Pack<Raw>;\n\tpublic var leaf(get, never):Leaf;\n\tpublic var node(get, never):NodeAccess;\n'
		+ '\tpublic var nodes(get, never):NodeListAccess;\n\tpublic var att(get, never):AttAccess;\n\tpublic var refused(get, '
		+ 'never):Refused;\n}\n\nprivate abstract NodeAccess(Raw) {\n\t@:op(a.b) public function resolve(name:String):Node return null;\n'
		+ '}\n\nprivate abstract NodeListAccess(Raw) {\n\t@:op(a.b) public function resolve(name:String):Array<Node> return null;\n\n'
		+ '\tpublic var list(get, never):Array<Leaf>;\n}\n\nprivate abstract AttAccess(Raw) {\n'
		+ '\tpublic function has(name:String):Bool return true;\n\n\t@:op(a.b) public function resolve(name:String):Widget '
		+ 'return null;\n\n\t@:op(a.b) function set(name:String, value:Widget):Widget return value;\n}\n';

	/** A class of plain members, each a list a loop may walk: `split` is of one type per build, `bare` writes none. */
	private static final LEAF: String = 'class Leaf {\n\tpublic var tip:Widget;\n\tpublic var bare = [];\n'
		+ '\t#if raw\n\tpublic var split:Array<Leaf>;\n\t#else\n\tpublic var split:Array<Raw>;\n\t#end\n\n'
		+ '\tpublic function pick(name:String):Array<Leaf> return null;\n\n'
		+ '\t@:overload(function(at:Int):Array<Raw> {})\n\tpublic function choose(name:String):Array<Leaf> return null;\n}\n';

	/** Types whose `@:op(a.b)` member answers no read for certain, one per reason. */
	private static final REFUSED: String = 'class Refused {\n\tpublic var twin:Twin;\n\tpublic var plain:Plain;\n\tpublic var built:Built;\n'
		+ '\tpublic var guarded:Guarded;\n\tpublic var extended:Extended;\n}\n\nabstract Twin(Raw) {\n'
		+ '\t@:op(a.b) public function first(name:String):Widget return null;\n\n'
		+ '\t@:op(a.b) public function second(name:String):Widget return null;\n}\n\nclass Plain {\n'
		+ '\t@:op(a.b) public function resolve(name:String):Widget return null;\n}\n\n@:build(Raw.build()) abstract Built(Raw) {\n'
		+ '\t@:op(a.b) public function resolve(name:String):Widget return null;\n}\n\n#if raw\nabstract Guarded(Raw) {\n'
		+ '\t@:op(a.b) public function resolve(name:String):Widget return null;\n}\n#end\n\n@:using(Pack) abstract Extended(Raw) {\n'
		+ '\t@:op(a.b) public function resolve(name:String):Widget return null;\n}\n';

	/** Aliases written once per build: `Fast` ends at `Node` in each, one through a second alias; the others do not. */
	private static final ALIASES: String = '#if (haxe_ver >= 4)\ntypedef Fast = Node;\n#else\ntypedef Fast = OldNode;\n#end\n\n'
		+ 'typedef OldNode = Node;\n\n#if raw\ntypedef Split = Raw;\n#else\ntypedef Split = Duo;\n#end\n\n#if raw\n'
		+ 'typedef Packed = Pack<Raw>;\n#else\ntypedef Packed = Pack<Widget>;\n#end\n\n#if raw\n'
		+ 'typedef Loop = Loop;\n#else\ntypedef Loop = Loop;\n#end\n\n#if raw\ntypedef Ping = Pong;\n#end\n\n'
		+ '#if raw\ntypedef Pong = Ping;\n#end\n\ntypedef Shape = {\n\tvar size:Int;\n}\n\n'
		+ 'typedef Anything = Dynamic;\n\ntypedef Maybe = Null<Widget>;\n';

	@:pin('control')
	@:killer('M-ALIAS-BRANCHES-OFF')
	public function testAliasWhoseBranchesMeetResolves(): Void {
		assertRewritten('f:Fast', 'Ext.deco(f, 1)', 'f.deco(1)');
		assertRewritten('f:Fast', 'Ext.deco(f.widget, 1)', 'f.widget.deco(1)');
	}

	/** The builds of such an alias name different types, or one generic type with arguments of their own, or no type at all. */
	@:pin('control')
	@:killer('M-ALIAS-BRANCHES-FIRST')
	@:killer('M-ALIAS-BRANCHES-GENERIC')
	@:killer('M-ALIAS-GUARDED-FOLLOWED')
	public function testAliasWhoseBranchesDoNotMeetIsReportedOnly(): Void {
		for (type in ['Split', 'Packed', 'Loop', 'Ping']) assertReportedOnly('f:$type', 'Ext.deco(f, 1)');
	}

	/** A structure is a type of its own fields, not an alias to follow. */
	public function testStructureReceiverResolves(): Void {
		assertRewritten('s:Shape', 'Ext.deco(s, 1)', 's.deco(1)');
	}

	/** Each `#if` branch imports a `Kit` of its own: the one of the branch the code sits in is meant, in a ternary too. */
	public function testReceiverOfATypeImportedUnderTheSameConditionResolves(): Void {
		for (receiver in ['k', '(b ? k : k)']) {
			final files: Array<SourceEntry> = filesOf('', '');
			files[0] = {
				file: 'C.hx',
				source: '#if raw\nimport other.Kit;\n#else\nimport alt.Kit;\n#end\n\nusing Ext;\n\nclass C {\n\t#if raw\n'
					+ '\tfunction g():Void {}\n\t#else\n\tfunction f(b:Bool, k:Kit):Void {\n\t\tExt.deco($receiver, 1);\n\t}\n\t#end\n}\n'
			};
			for (pack in ['alt', 'other']) files.push({ file: '$pack/Kit.hx', source: 'package $pack;\n\nclass Kit {}\n' });
			Assert.stringContains('\t\t$receiver.deco(1);\n', CanonicalEdit.applyEdits(files[0].source, runOver(files).edits));
		}
	}

	/** The extension call on a `Dynamic` compiles and dispatches nothing, so an alias of it is no candidate. */
	@:pin('control')
	@:killer('M-RECEIVER-ALIAS-DYNAMIC')
	public function testAliasOfDynamicIsNotFlagged(): Void {
		if (StdResolver.stdDir() == null) {
			Assert.pass('no std discovered');
			return;
		}
		Assert.equals(0, runOf('d:Anything', 'Ext.deco(d, 1)').violations.length);
	}

	/** `Null<Widget>` hosts the members of `Widget`, which the wrapper's own declaration does not show. */
	@:pin('control')
	@:killer('M-RECEIVER-ALIAS-NULLABLE')
	public function testAliasOfANullableWrapperIsReportedOnly(): Void {
		assertReportedOnly('m:Maybe', 'Ext.deco(m, 1)');
	}

	/** A `Null<Widget>` parameter is the compiler facts' to prove, a pair around it or not. */
	public function testNullableParameterIsReportedOnly(): Void {
		for (receiver in ['m', '(m)']) assertReportedOnly('m:Null<Widget>', 'Ext.deco($receiver, 1)');
	}

	@:pin('control')
	@:killer('M-RECEIVER-DECLARATIONS-OFF')
	@:killer('M-FIELD-RESOLVER-COUNTS-SETTER')
	public function testResolverReadResolves(): Void {
		assertRewritten('n:Node', 'Ext.deco(n.node.help.widget, 1)', 'n.node.help.widget.deco(1)');
		assertRewritten('n:Node', 'Ext.deco(n.att.help, 1)', 'n.att.help.deco(1)');
	}

	/**
	 * Two resolvers of a read, one on a class, one on a type a build macro may add to, one only some builds declare, and one
	 * whose type brings extensions of its own.
	 */
	public function testReadThroughAnUncertainResolverIsReportedOnly(): Void {
		for (owner in ['twin', 'plain', 'built', 'guarded', 'extended']) assertReportedOnly('n:Node', 'Ext.deco(n.refused.$owner.help, 1)');
	}

	/** A declared member outranks the resolver beside it, and a method's result is what a loop over its call walks. */
	public function testLoopOverADeclaredMemberResolves(): Void {
		if (StdResolver.stdDir() == null) {
			Assert.pass('no std discovered');
			return;
		}
		for (iterable in [
			'n.nodes.list',
			"n.leaf.pick('a')",
			'n.node.help.nodes.list',
			"n.node.help.leaf.pick('a')"
		]) assertRewritten('n:Node', 'for (s in $iterable) Ext.deco(s.tip, 1)', 'for (s in $iterable) s.tip.deco(1)');
		assertRewritten('n:Node', 'final l = n.nodes.list;\n\t\tfor (s in l) Ext.deco(s.tip, 1)', 'for (s in l) s.tip.deco(1)');
	}

	/**
	 * A member of two types across the builds, of none written, or of an `@:overload` to select, an untyped value and a field
	 * of one.
	 */
	public function testLoopOverAnUnreadableMemberIsReportedOnly(): Void {
		for (iterable in ['n.leaf.split', 'n.leaf.bare', "n.leaf.choose('a')", 'a.list', 'a'])
			assertReportedOnly('n:Node, a', 'for (s in $iterable) Ext.deco(s.tip, 1)');
	}

	@:pin('control')
	@:killer('M-LOOP-MEMBER-ITERABLE-OFF')
	public function testLoopOverAResolverReadResolves(): Void {
		if (StdResolver.stdDir() == null) {
			Assert.pass('no std discovered');
			return;
		}
		assertRewritten('n:Fast', 'for (s in n.nodes.syn) Ext.deco(s.widget, 1)', 'for (s in n.nodes.syn) s.widget.deco(1)');
		assertRewritten('n:Node', "for (s in n.nodes.resolve('a')) Ext.deco(s.raw, 1)", "for (s in n.nodes.resolve('a')) s.raw.deco(1)");
	}

	@:pin('control')
	@:killer('M-RECEIVER-DECLARATIONS-OFF')
	public function testCallResultReadResolves(): Void {
		assertRewritten('n:Fast', "Ext.deco(n.node.resolve('a').widget, 1)", "n.node.resolve('a').widget.deco(1)");
	}

	/** The wrapped type is what a nullable field or call result is read as. */
	public function testNullableReadAndCallResultResolve(): Void {
		for (receiver in ['n.maybe', 'n.node.help.maybe', 'n.fetch()', 'n.node.help.fetch()']) {
			assertRewritten('n:Node', 'Ext.deco($receiver, 1)', '$receiver.deco(1)');
			Assert.equals(0, runOf('n:Node', 'Ext.own($receiver)').violations.length, receiver);
		}
	}

	public function testConstructedReceiverResolves(): Void {
		assertRewritten('', 'Ext.deco(new Widget(), 1)', 'new Widget().deco(1)');
		Assert.equals(0, runOf('', 'Ext.own(new Widget())').violations.length);
	}

	/** A call casts its argument by an abstract's `@:to`, an extension access does not: the rewrite would not compile. */
	@:pin('control')
	@:killer('M-RECEIVER-CAST-UNKNOWN-FIT')
	public function testReceiverOnlyACastFitsIsReportedOnly(): Void {
		for (receiver in ['n.node.help.label', "n.node.resolve('a').label", 'b ? n.label : n.label'])
			for (method in ['read', 'many', 'each']) assertReportedOnly('b:Bool, n:Node', 'Ext.$method($receiver)');
		Assert.equals(0, runOf('n:Node', 'Ext.scan(n.node.help.label)').violations.length);
	}

	/** The `@:from` member of the parameter's type is applied to an argument alone, as the receiver's `@:to` is. */
	@:pin('control')
	@:killer('M-PARAMETER-CAST-UNKNOWN-FIT')
	public function testReceiverTheParameterTypeConvertsIsReportedOnly(): Void {
		for (receiver in ['n.node.help.raw', 'b ? n.raw : n.raw']) assertReportedOnly('b:Bool, n:Node', 'Ext.meld($receiver)');
	}

	/** A fit nothing tells is no doubt where neither type has a conversion member. */
	public function testReceiverOfAnUnknownFitWithNoCastResolves(): Void {
		for (method in ['many', 'each']) {
			assertRewritten('n:Node', 'Ext.$method(n.node.help.raw)', 'n.node.help.raw.$method()');
			assertRewritten('b:Bool, n:Node', 'Ext.$method(b ? n.raw : n.raw)', '(b ? n.raw : n.raw).$method()');
		}
	}

	/** A parameter whose type is cast `from` the receiver's takes the receiver of an extension call too. */
	public function testReceiverTheParameterTypeIsCastFromResolves(): Void {
		assertRewritten('n:Node', 'Ext.mark(n.node.help.raw)', 'n.node.help.raw.mark()');
		assertRewritten('b:Bool, n:Node', 'Ext.mark(b ? n.raw : n.raw)', '(b ? n.raw : n.raw).mark()');
	}

	/** `part` is a `Widget`, which declares `own`, in one build and a `Raw`, which does not, in the other. */
	@:pin('control')
	@:killer('M-RECEIVER-DECLS-FIRST')
	public function testDeclarationsOfTwoVerdictsAreReportedOnly(): Void {
		assertReportedOnly('n:Node', 'Ext.own(n.node.help.duo.part)');
	}

	/** The type of a resolved read declares the method, so a rewritten call would run the member instead. */
	public function testReadOfATypeDeclaringTheMethodIsNotFlagged(): Void {
		Assert.equals(0, runOf('n:Node', 'Ext.own(n.node.help.widget)').violations.length);
		Assert.equals(0, runOf('n:Node', 'Ext.own(n.att.help)').violations.length);
	}

	@:pin('control')
	@:killer('M-POSTFIX-RECEIVER-NO-PAIR')
	public function testTernaryReceiverIsParenthesised(): Void {
		for (receiver in ['b ? n.node.help.widget : n.widget', 'b ? (n.node.help.widget) : (n.widget)'])
			assertRewritten('b:Bool, n:Fast', 'Ext.deco($receiver, 1)', '($receiver).deco(1)');
	}

	/** One type for both branches is what the receiver's type is; a generic one's arguments may differ. */
	@:pin('control')
	@:killer('M-RECEIVER-TERNARY-FIRST-BRANCH')
	@:killer('M-RECEIVER-TERNARY-GENERIC')
	public function testTernaryOfTwoTypesIsReportedOnly(): Void {
		for (branches in ['n.raw : n.duo', 'n.packed : n.rawPacked', 'a : n.widget']) for (receiver in ['b ? $branches', '(b ? $branches)'])
			assertReportedOnly('b:Bool, n:Node, a', 'Ext.deco($receiver, 1)');
	}

	@:pin('control')
	@:killer('M-POSTFIX-RECEIVER-NO-PAIR')
	public function testMessageParenthesisesAReceiverNoPostfixBindsTo(): Void {
		for (receiver in ['a ?? b', '-a', '@await a.b()']) assertMessageSpells(receiver, '($receiver)');
	}

	/** A type ascription and a checked cast bring the pair the `.` binds to. */
	@:pin('control')
	@:killer('M-POSTFIX-RECEIVER-CAST-WRAPPED')
	public function testMessageLeavesAReceiverWithItsOwnPairBare(): Void {
		for (receiver in ['(a : Raw)', 'cast(a, Raw)']) assertMessageSpells(receiver, receiver);
	}

	private function assertRewritten(params: String, statement: String, expected: String): Void {
		final files: Array<SourceEntry> = filesOf(params, statement);
		final run: FixRun = runOf(params, statement);
		Assert.stringContains('\t\t$expected;\n', CanonicalEdit.applyEdits(files[0].source, run.edits));
	}

	private function assertReportedOnly(params: String, statement: String): Void {
		final run: FixRun = runOf(params, statement);
		Assert.equals(1, run.violations.length, '$params: $statement');
		Assert.equals(0, run.edits.length, '$params: $statement');
		for (violation in run.violations) Assert.stringContains('may be the extension call', violation.message);
	}

	/** `Ext.deco` over `receiver`, which no rule types, is reported as a call on the receiver spelled `spelled`. */
	private function assertMessageSpells(receiver: String, spelled: String): Void {
		final found: Array<Violation> = runOf('a, b', 'Ext.deco($receiver, 1)').violations;
		Assert.equals(1, found.length, receiver);
		for (violation in found) Assert.stringContains('extension call $spelled.deco(1)', violation.message);
	}

	/**
	 * One run of the rule over the whole project of `filesOf`, no build of which is known, so every `#if` branch is live.
	 */
	private function runOf(params: String, statement: String): FixRun {
		return runOver(filesOf(params, statement));
	}

	/** `runOf` over `files`, the first of them the file linted. */
	private function runOver(files: Array<SourceEntry>): FixRun {
		final config: LintConfig = LintConfig.parse('{"rules": {"prefer-static-extension": {"types": ["Ext"]}}}');
		return CheckFixture.fixRun(
			new PreferStaticExtension(), files, files[0].file, QueryTestHelpers.projectPlugin(files, null, true, false), _ -> config
		);
	}

	private function filesOf(params: String, statement: String): Array<SourceEntry> {
		return [
			{ file: 'C.hx', source: 'import Aliases;\n\nusing Ext;\n\nclass C {\n\tfunction f($params):Void {\n\t\t$statement;\n\t}\n}\n' },
			{ file: 'Ext.hx', source: EXT },
			{ file: 'Label.hx', source: LABEL },
			{ file: 'Tag.hx', source: 'abstract Tag(Raw) from Raw {}\n' },
			{ file: 'Made.hx', source: 'abstract Made(Raw) {\n\t@:from public static function of(r:Raw):Made return null;\n}\n' },
			{ file: 'Widget.hx', source: 'class Widget {\n\tpublic function own():Widget return this;\n}\n' },
			{ file: 'Raw.hx', source: 'class Raw {}\n' },
			{ file: 'Pack.hx', source: 'class Pack<T> {}\n' },
			{ file: 'Duo.hx', source: 'class Duo {\n\t#if raw\n\tpublic var part:Raw;\n\t#else\n\tpublic var part:Widget;\n\t#end\n}\n' },
			{ file: 'Node.hx', source: NODE },
			{ file: 'Leaf.hx', source: LEAF },
			{ file: 'Refused.hx', source: REFUSED },
			{ file: 'Aliases.hx', source: ALIASES },
			{ file: QueryTestHelpers.stdPath('Array.hx'), source: 'extern class Array<T> {}\n' },
			{
				file: QueryTestHelpers.stdPath('StdTypes.hx'),
				source: '@:coreType abstract Null<T> from T to T {}\n\n@:coreType abstract Dynamic<T> {}\n\n'
					+ 'typedef Iterable<T> = {\n\tfunction iterator():Dynamic;\n}\n'
			}
		];
	}

}
