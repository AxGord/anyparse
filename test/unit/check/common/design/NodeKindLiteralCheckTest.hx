package unit.check.common.design;

import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.FixEdit;
import anyparse.check.LintConfig;
import anyparse.check.common.design.NodeKindLiteral;

/**
 * The `node-kind-literal` check: a string literal naming a kind the grammar projects, used against the kind of a node
 * typed as a configured node type — an equality operand, a `case` pattern of a switch on it, an array of kinds — or
 * against a reflective constructor name, is flagged; the fix references the one readable immutable owner constant, set or
 * predicate holding the kinds, with its import.
 */
@:nullSafety(Strict) final class NodeKindLiteralCheckTest extends Test {

	private static final OWNER_PATH: String = 'src/own/Kinds.hx';

	private static final PREDICATES: String = '\tpublic static final WRAPPED_SET:ReadOnlyArray<String> = ['
		+ '\'FieldAccess\', \'ParenExpr\'];\n\tpublic static final BOXED_SET:ReadOnlyArray<String> = '
		+ '[\'FieldAccess\', \'NewExpr\'];\n\tpublic static final GENERIC_SET:ReadOnlyArray<String> '
		+ '= [\'IdentExpr\', \'ParenExpr\'];\n\n\tpublic static function '
		+ 'isWrapped(kind:Wrapped):Bool\n\t\treturn WRAPPED_SET.contains(kind);\n\n'
		+ '\tpublic static function isBoxed(kind:String):Boxed\n\t\treturn BOXED_SET.contains(kind);\n\n'
		+ '\tpublic static function isGeneric<String:Wrapped>(kind:String):Bool\n\t\treturn GENERIC_SET.contains(kind);\n\n'
		+ '\tpublic static final INDEXED_SET:ReadOnlyArray<String> = [\'NewExpr\', \'ParenExpr\', \'IdentExpr\'];\n'
		+ '\tpublic static final VOID_SET:ReadOnlyArray<String> = [\'FieldAccess\', \'NewExpr\', \'ParenExpr\'];\n'
		+ '\tpublic static final DYNAMIC_SET:ReadOnlyArray<String> = [\'FieldAccess\', \'IdentExpr\', \'NewExpr\'];\n\n'
		+ '\tpublic static function indexed(kind:String)\n\t\treturn INDEXED_SET.indexOf(kind);\n\n'
		+ '\tpublic static function noted(kind:String) {\n\t\tVOID_SET.contains(kind);\n\t}\n\n'
		+ '\tpublic static function isDynamic(kind:String):Dynamic\n\t\treturn DYNAMIC_SET.contains(kind);\n\n'
		+ '\tpublic static final OTHER = {k: \'Call\'};\n'
		+ '\tpublic static final FIELD_SET:ReadOnlyArray<String> = [\'BlockBody\', \'Literal\'];\n\n'
		+ '\tpublic static function isField(k:String):Bool\n\t\treturn FIELD_SET.contains(OTHER.k);\n';

	private static final OWNER: String = 'package own;\n\nimport anyparse.query.QueryNode;\nimport haxe.ds.ReadOnlyArray;\n\n'
		+ 'using StringTools;\n\nclass Kinds {\n\tpublic static final IDENT:String = \'IdentExpr\';\n'
		+ '\tpublic static final INFERRED = \'Literal\';\n'
		+ '\tpublic static final QUALIFIED_SET:haxe.ds.ReadOnlyArray<String> = [\'ParenExpr\', \'Call\'];\n'
		+ '\tpublic static final LOOSE:ReadOnlyArray<Dynamic> = [\'Call\', \'VarMember\'];\n'
		+ '\tpublic static final ONE:ReadOnlyArray<String> = cast \'BlockBody\';\n\tpublic static final '
		+ 'CONVERTED:Kind = \'NewExpr\';\n\tprivate static final HIDDEN:String = \'FnMember\';\n\tpublic '
		+ 'final INSTANCE:String = \'Call\';\n\tstatic final UNMARKED:String = \'VarMember\';\n\tpublic '
		+ 'static var MUTABLE:String = \'Conditional\';\n\t#if never\n\tpublic static final GUARDED:String '
		+ '= \'FieldAccess\';\n\t#end\n\tpublic static final TWIN_A:String = \'ParenExpr\';\n\tpublic '
		+ 'static final TWIN_B:String = \'ParenExpr\';\n\tpublic static final PAIR:ReadOnlyArray<String> = ['
		+ '\'FnMember\', \'FinalModifiedMember\'];\n\tpublic static final SOLO:ReadOnlyArray<String> = ['
		+ '\'Call\', \'NewExpr\'];\n\tpublic static final IDS:ReadOnlyArray<String> = ['
		+ '\'IdentExpr\', \'Literal\'];\n\tpublic static final WRITTEN:Array<String> = ['
		+ '\'VarMember\', \'Conditional\'];\n\tpublic static final WRAPPED:String = (\'BlockBody\');\n\n'
		+ '\tpublic static inline function isPair(kind:String):Bool {\n\t\treturn PAIR.contains(kind);\n'
		+ '\t}\n\n\tpublic static function isSolo(kind:String):Bool\n\t\treturn SOLO.contains(kind);\n\n'
		+ '\tpublic static function isWritten(kind:String):Bool\n\t\treturn WRITTEN.contains(kind);\n\n'
		+ '\tpublic static function grow():Void {\n\t\tWRITTEN.push(\'Call\');\n\t}\n\n\tpublic static '
		+ 'function isShadowed(PAIR:String):Bool {\n\t\treturn PAIR.contains(PAIR);\n\t}\n\n\tpublic static '
		+ 'function bare(kind:String):Void\n\t\tSOLO.contains(kind);\n\n\tpublic static function '
		+ 'twoParams(kind:String, other:String):Bool {\n\t\treturn PAIR.contains(kind);\n\t}\n\n\tpublic '
		+ 'static function qualified(kind:String):Bool {\n\t\treturn Kinds.PAIR.contains(kind);\n\t}\n\n'
		+ '\tpublic static function viaField(kind:QueryNode):Bool {\n\t\treturn PAIR.contains(kind.kind);\n'
		+ '\t}\n\n\tpublic static function otherArg(kind:String):Bool {\n\t\treturn PAIR.contains(IDENT);\n'
		+ '\t}\n\n\tpublic static function indexed(kind:String):Int {\n\t\treturn PAIR.indexOf(kind);\n'
		+ '\t}\n\n\tpublic static function trailing(kind:String):Bool {\n\t\treturn PAIR.contains(kind);\n'
		+ '\t\ttrace(kind);\n\t}\n\n\tpublic static function evaluated(kind:String):Void {\n'
		+ '\t\tPAIR.contains(kind);\n\t}\n\n$PREDICATES}\n\nabstract Kind(Int) {\n'
		+ '\t@:from static function of(s:String):Kind {\n\t\treturn cast s.length;\n\t}\n}\n\nabstract '
		+ 'Wrapped(String) to String {\n\t@:from static function of(s:String):Wrapped {\n\t\treturn cast ('
		+ 's == \'FnMember\' ? \'Call\' : s);\n\t}\n}\n\nabstract Boxed(Bool) from Bool {}\n';

	private static final NODE_PATH: String = 'src/anyparse/query/QueryNode.hx';

	private static final NODE: String = 'package anyparse.query;\n\nclass QueryNode {\n\tpublic final kind:String;\n'
		+ '\tpublic final children:Array<QueryNode> = [];\n\n\tpublic function new(kind:String) {\n\t\tthis.kind = kind;\n\t}\n}\n';

	private static final USER_PATH: String = 'src/use/U.hx';

	private static final JSON: String =
		'{"rules":{"node-kind-literal":{"enabled":true,"owners":["own.Missing","own.Kinds"],"nodeTypes":["anyparse.query.QueryNode"]}}}';

	private static final ALIAS_JSON: String =
		'{"rules":{"node-kind-literal":{"enabled":true,"owners":["alias.Kinds"],"nodeTypes":["anyparse.query.QueryNode"]}}}';

	private static final TYPE_STUB: String = 'extern class Type {\n\tpublic static function enumConstructor(e:Dynamic):String;\n}\n';

	private static final ALIAS_USER: String = 'package use;\n\nimport anyparse.query.QueryNode;\n\nclass U {\n'
		+ '\tfunction f(n:QueryNode):Bool {\n\t\tfinal a = n.kind == \'FnMember\';\n\t\tfinal c = ['
		+ '\'FnMember\', \'FinalModifiedMember\'].contains(n.kind);\n\t\treturn a && c;\n\t}\n}\n';

	/**
	 * An equality operand on either side of a node's kind, parenthesised or not, of a local initialized from one, or of an
	 * element of a node's children the index types, is flagged; a non-kind text, a literal beside another field and a kind
	 * read beside a non-literal are not.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-COMPARE-BLIND')
	@:killer('M-NODE-KIND-LITERAL-BARE-KIND-BLIND')
	public function testAComparedKindIsFlagged(): Void {
		final found: Array<Violation> = flagged(
			'if (n.kind == \'IdentExpr\') {} if (\'FnMember\' != n.kind) {} if ((n.kind) == ("Call")) {} final k = n.kind;'
			+ ' if (k != \'VarMember\') {} if (n.kind == \'notAKind\') {} if (n.name == \'IdentExpr\') {}'
			+ ' if (\'IdentExpr\' == n.name) {} if (n.kind == other) {} for (c in n.children) if (c.kind == \'NewExpr\') {}'
		);
		Assert.same(['IdentExpr', 'FnMember', 'Call', 'VarMember', 'NewExpr'], found.map(v -> v.message.split('\'')[1]));
		Assert.equals('node-kind-literal', found[0].rule);
	}

	/**
	 * The field name is no evidence: the `kind` of a record of another type or of a receiver the typing service cannot type, a
	 * `kind` parameter, a local initialized from no node's kind (a parameter named `kind` included), a local initialized from
	 * one but assigned later, a switch on such a kind and the `kind` of a same-named node type of another package are not
	 * flagged, nor is anything when no node type is configured.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-PROVENANCE-BLIND')
	@:killer('M-NODE-KIND-LITERAL-REASSIGNED-LOCAL')
	@:killer('M-NODE-KIND-LITERAL-FOREIGN-NODE-TYPE')
	public function testAnUnrelatedKindIsNotFlagged(): Void {
		Assert.same(
			[],
			flagged(
				'if (r.kind == \'Call\') {} if (kind == \'Call\') {} final local = other; if (local == \'Call\') {} final copy = kind;'
				+ ' if (copy == \'Call\') {} switch (r.kind) { case \'Call\': case _: } final s = [\'Call\'].contains(r.kind);'
				+ ' if ((cast r).kind == \'Call\') {} var moved = n.kind; moved = other; if (moved == \'Call\') {}'
			)
		);
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(JSON);
		rule.setConfigResolver(_ -> config);
		final user: String = 'package use;\n\nimport anyparse.query.QueryNode;\n\nclass U {\n\tfunction f(n:QueryNode, '
			+ 'o:other.QueryNode):Void {\n\t\tif (o.kind == \'Call\') {}\n\t\tif (n.kind == \'Call\') {}\n\t}\n}\n';
		final foreign: Array<Violation> = CheckFixture.violationsIn(rule, [
			{ file: NODE_PATH, source: NODE },
			{ file: 'src/other/QueryNode.hx', source: 'package other;\n\nclass QueryNode {\n\tpublic final kind:String;\n}\n' },
			{ file: USER_PATH, source: user }
		]);
		Assert.same([user.indexOf('\'Call\') {}\n\t}')], foreign.map(v -> v.span?.from), 'only the configured node type counts');
		final bare: NodeKindLiteral = new NodeKindLiteral();
		final none: LintConfig = LintConfig.parse('{}');
		bare.setConfigResolver(_ -> none);
		Assert.same([], CheckFixture.violationsIn(bare, [
			{ file: NODE_PATH, source: NODE },
			{ file: USER_PATH, source: body('if (n.kind == \'Call\') {}') }
		]));
	}

	/** Each `case` literal of a switch on a node's kind is flagged, every alternative of an or-pattern too; another subject is not. */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-CASE-BLIND')
	@:killer('M-NODE-KIND-LITERAL-OR-PATTERN-BLIND')
	public function testACaseOnAKindIsFlagged(): Void {
		final found: Array<Violation> = flagged(
			'switch (n.kind) { case \'IdentExpr\' | \'Call\': return \'FnMember\'; case \'notAKind\': case _: } switch (n.name) {'
			+ ' case \'FnMember\': case _: }'
		);
		Assert.same(['IdentExpr', 'Call'], found.map(v -> v.message.split('\'')[1]));
		for (v in found) Assert.isTrue(v.message.indexOf('names a node kind in a switch') >= 0, v.message);
	}

	/**
	 * An array of two or more kinds is flagged once, wherever it is used, a receiver passed no kind included; one holding a
	 * non-kind is not; one kind alone, or none, only as the receiver of a call one of whose arguments is a node's kind — a
	 * parenthesised kind receiving a string method is no array at all.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-MIXED-ARRAY')
	@:killer('M-NODE-KIND-LITERAL-RECEIVER-BLIND')
	public function testAnArrayOfKindsIsFlagged(): Void {
		final found: Array<Violation> = flagged(
			'final a = [\'FnMember\', \'VarMember\']; final b = [\'FnMember\', \'notAKind\']; final c = [\'FnMember\'];'
			+ ' final d = [\'Call\'].contains(n.kind); final e = [].contains(n.kind); final f = [\'FnMember\'].contains(other); final g = ['
			+ '\'IdentExpr\', \'Call\'].contains(n.kind); final h = [\'Call\'].length + n.kind; final i = (\'Call\').startsWith(n.kind); '
			+ 'final j = [\'Call\'].indexOf(n.kind, 0); final k = [\'FnMember\', \'VarMember\'].contains(other);'
		);
		Assert.same(
			['FnMember, VarMember', 'Call', 'IdentExpr, Call', 'Call', 'FnMember, VarMember'],
			found.map(v -> v.message.split('(')[1].split(')')[0])
		);
	}

	/**
	 * A kind compared with the grammar's reflective constructor-name call, a `case` of a switch on one and a one-name array
	 * receiving one are flagged as constructor names; a non-name, another qualified call, a plain call, the function read
	 * without a call, the call on a value named like the library type, and the call where the name binds a project type —
	 * one of the caller's module or package, one imported under the name, or a project module of the library type's own
	 * path — and the call through a qualified owner are not; beside the standard library, a project type of the caller's
	 * package or of a package above it, read with no import and no value of the name, is no library call either.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-CONSTRUCTOR-BLIND')
	@:killer('M-NODE-KIND-LITERAL-VALUE-OWNER')
	@:killer('M-NODE-KIND-LITERAL-PROJECT-OWNER')
	@:killer('M-NODE-KIND-LITERAL-LIBRARY-TYPE')
	public function testAConstructorNameIsFlagged(): Void {
		final call: String = 'if (Type.enumConstructor(cast n) == \'BlockStmt\') {}';
		final found: Array<Violation> = flagged(
			'$call switch (Type.enumConstructor(cast n)) { case \'IfStmt\': case _: }'
			+ ' final s = [\'BlockStmt\'].contains(Type.enumConstructor(cast n)); if (Type.enumConstructor(cast n) == \'notAName\') {} if ('
			+ 'Std.string(n) == \'BlockStmt\') {} if (describe(n) == \'BlockStmt\') {} if (Type.enumConstructor[0] == \'BlockStmt\') {} {'
			+ ' final Type = r; if (Type.enumConstructor(n) == \'BlockStmt\') {} } if (mine.Type.enumConstructor(n) == \'BlockStmt\') {}'
		);
		Assert.equals(3, found.length);
		for (v in found) Assert.isTrue(v.message.indexOf('grammar constructor') >= 0, v.message);
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(JSON);
		rule.setConfigResolver(_ -> config);
		final members: String = ' {\n\tpublic static function enumConstructor(v:Dynamic):String {\n\t\treturn \'\';\n\t}\n}\n';
		Assert.same([], CheckFixture.violationsIn(rule, [
			{ file: 'src/use/Type.hx', source: 'package use;\n\nclass Type$members' },
			{ file: USER_PATH, source: body(call) }
		]), 'a type of the caller package');
		final aliased: String =
			'package use;\n\nimport mine.Reflector as Type;\n\nclass C {\n\tfunction f(n:Dynamic) {\n\t\t$call\n\t}\n}\n';
		Assert.same([], CheckFixture.violationsIn(rule, [
			{ file: 'src/mine/Reflector.hx', source: 'package mine;\n\nclass Reflector$members' },
			{ file: USER_PATH, source: aliased }
		]), 'a project type imported under the name');
		Assert.same(
			[], CheckFixture.violationsIn(rule, [{ file: USER_PATH, source: '${body(call)}\nclass Type$members' }]),
			'a type of the caller module'
		);
		Assert.same([], CheckFixture.violationsIn(rule, [
			{ file: 'src/Type.hx', source: 'class Type$members' },
			{ file: USER_PATH, source: body(call) }
		]), 'a project module replacing the library type');
		final scoped: (Array<{ file: String, source: String }>) -> Array<Violation> = given ->
			CheckFixture.violationsIn(
				rule, given, StdScope.plugin(given, [{ file: QueryTestHelpers.stdPath('Type.hx'), source: TYPE_STUB }])
			);
		final bare: String -> String = pack -> 'package $pack;\n\nclass C {\n\tfunction f(n:Dynamic) {\n\t\t$call\n\t}\n}\n';
		Assert.same(
			['BlockStmt'],
			scoped([{ file: USER_PATH, source: bare('use') }]).map(v -> v.message.split('\'')[1]),
			'the library type beside the standard library'
		);
		for (user in [
			{ file: USER_PATH, source: bare('use') },
			{ file: 'src/use/sub/C.hx', source: bare('use.sub') }
		])
			Assert.same(
				[], scoped([{ file: 'src/use/Type.hx', source: 'package use;\n\nclass Type$members' }, user]),
				'${user.file}: a project type the caller package sees, beside the standard library'
			);
	}

	/**
	 * An equality operand becomes the one readable immutable constant holding its kind, written with the literal's own type or
	 * none; a private, unmarked, instance, mutable, conditionally compiled, twin or converting constant is no candidate, and a
	 * case pattern is not rewritten.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-FIX-NOTHING')
	@:killer('M-NODE-KIND-LITERAL-PRIVATE-CONSTANT')
	@:killer('M-NODE-KIND-LITERAL-MUTABLE-CONSTANT')
	@:killer('M-NODE-KIND-LITERAL-GUARDED-CONSTANT')
	@:killer('M-NODE-KIND-LITERAL-AMBIGUOUS-CONSTANT')
	@:killer('M-NODE-KIND-LITERAL-CONVERTED-CONSTANT')
	public function testTheFixReferencesTheOwnerConstant(): Void {
		final fixed: LintFixRun = fixedUser(
			'\tfunction f(n:QueryNode):Bool {\n\t\tswitch (n.kind) {\n\t\t\tcase \'IdentExpr\': return true;\n\t\t\tcase _:\n\t\t}\n'
			+ '\t\treturn n.kind == \'IdentExpr\'\n\t\t\t|| n.kind == \'FnMember\'\n\t\t\t|| n.kind == \'Call\'\n'
			+ '\t\t\t|| n.kind == \'VarMember\'\n\t\t\t|| n.kind == \'Conditional\'\n\t\t\t|| n.kind == \'FieldAccess\'\n'
			+ '\t\t\t|| n.kind == \'ParenExpr\'\n\t\t\t|| n.kind == \'Literal\'\n\t\t\t|| n.kind == \'NewExpr\';\n\t}\n'
		);
		final text: String = fixed.files[USER_PATH] ?? '';
		Assert.isTrue(text.indexOf('n.kind == Kinds.IDENT') >= 0, text + fixed.stderr);
		Assert.isTrue(text.indexOf('n.kind == Kinds.INFERRED') >= 0, text);
		Assert.isTrue(text.indexOf('import own.Kinds;') >= 0, text);
		Assert.isTrue(text.indexOf('case \'IdentExpr\':') >= 0, 'a case pattern is not rewritten: $text');
		for (kept in [
			'FnMember',
			'Call',
			'VarMember',
			'Conditional',
			'FieldAccess',
			'ParenExpr',
			'NewExpr'
		]) Assert.isTrue(text.indexOf('n.kind == \'$kept\'') >= 0, '$kept: $text');
		Assert.isTrue(
			fixed.stderr.indexOf('no single readable immutable constant of the configured owners holds this kind') >= 0, fixed.stderr
		);
		Assert.isTrue(fixed.stderr.indexOf('no single set') < 0, 'a case pattern takes no set decline: ${fixed.stderr}');
	}

	/**
	 * A membership test of an array literal, in any order, and a disjunction of `==` of one plain operand, holding exactly one
	 * owner set's kinds, become the set's one predicate (a block or an expression body returning the set's membership of its
	 * one parameter, which no parameter shadows), else the set's membership call; another read-only method's receiver in the
	 * set's order becomes the set. A set counts only when written, plainly or qualified, as a read-only array of the literal
	 * type with an array literal: one any code may push to stays, its predicate too, as do one of another element type and one
	 * cast from a string. A different set, a longer chain, `!=`, two operands, another order, an operand that calls code, a
	 * parenthesised string constant, a value of its own and a mutating method's receiver stay, each with its decline; the
	 * literals of a rewritten chain take none.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-CHAIN-NOTHING')
	@:killer('M-NODE-KIND-LITERAL-SET-ORDER')
	@:killer('M-NODE-KIND-LITERAL-SHARED-ARRAY')
	@:killer('M-NODE-KIND-LITERAL-IMPURE-CHAIN')
	@:killer('M-NODE-KIND-LITERAL-NO-PREDICATE')
	@:killer('M-NODE-KIND-LITERAL-WRITABLE-SET')
	@:killer('M-NODE-KIND-LITERAL-SHADOWED-PREDICATE')
	public function testTheFixNamesTheOwnerSet(): Void {
		final fixed: LintFixRun = fixedUser(
			'\tfunction f(n:QueryNode, m:QueryNode):Bool {\n\t\tfinal c = [\'FnMember\', \'FinalModifiedMember\'].contains(n.kind);\n'
			+ '\t\tfinal o = [\'FinalModifiedMember\', \'FnMember\'].contains(n.kind);\n'
			+ '\t\tfinal d = n.kind == \'FnMember\' || n.kind == \'FinalModifiedMember\';\n'
			+ '\t\tfinal s = [\'Call\', \'NewExpr\'].contains(n.kind);\n\t\tfinal i = [\'Call\', \'NewExpr\'].indexOf(n.kind);\n'
			+ '\t\tfinal q = [\'IdentExpr\', \'Literal\'].contains(n.kind);\n\t\tfinal r = n.kind == \'IdentExpr\' || n.kind == '
			+ '\'Literal\';\n\t\tfinal w = [\'BlockBody\'].contains(n.kind);\n\t\tfinal e = n.kind == \'FnMember\' || n.kind == '
			+ '\'VarMember\';\n\t\tfinal g = n.kind == \'FnMember\' || m.kind == \'FinalModifiedMember\';\n\t\tfinal t = n.kind == '
			+ '\'FnMember\' || n.kind == \'FinalModifiedMember\' || n.kind == \'VarMember\';\n\t\tfinal ne = n.kind != \'FnMember\' || '
			+ 'n.kind != \'FinalModifiedMember\';\n\t\tfinal h = [\'FinalModifiedMember\', \'FnMember\'].indexOf(n.kind);\n'
			+ '\t\tfinal xs = [\'FnMember\', \'FinalModifiedMember\'];\n\t\tfinal ys = [\'FnMember\', \'VarMember\'];\n'
			+ '\t\tfinal z = [\'IdentExpr\', \'Literal\'].pop();\n\t\tfinal p = next().kind == \'FnMember\' || next().kind == '
			+ '\'FinalModifiedMember\';\n\t\tfinal wc = [\'VarMember\', \'Conditional\'].contains(n.kind);\n\t\tfinal wd = n.kind == '
			+ '\'VarMember\' || n.kind == \'Conditional\';\n\t\tfinal wi = [\'VarMember\', \'Conditional\'].iterator();\n\t\tfinal qs = ['
			+ '\'ParenExpr\', \'Call\'].indexOf(n.kind);\n\t\tfinal lc = [\'Call\', \'VarMember\'].contains(n.kind);\n\t\tfinal oi = '
			+ '[\'BlockBody\'].indexOf(n.kind);\n\t\treturn c && o;\n\t}\n\n\tfunction next():QueryNode {\n\t\treturn null;\n\t}\n'
		);
		final text: String = fixed.files[USER_PATH] ?? '';
		for (made in [
			'final c = Kinds.isPair(n.kind);',
			'final o = Kinds.isPair(n.kind);',
			'final d = Kinds.isPair(n.kind);',
			'final s = Kinds.isSolo(n.kind);',
			'final i = Kinds.SOLO.indexOf(n.kind);',
			'final q = Kinds.IDS.contains(n.kind);',
			'final r = Kinds.IDS.contains(n.kind);',
			'final qs = Kinds.QUALIFIED_SET.indexOf(n.kind);'
		]) Assert.isTrue(text.indexOf(made) >= 0, '$made: $text${fixed.stderr}');
		for (kept in [
			'final w = [\'BlockBody\'].contains(n.kind);',
			'final e = n.kind == \'FnMember\' || n.kind == \'VarMember\';',
			'final g = n.kind == \'FnMember\' || m.kind == \'FinalModifiedMember\';',
			'final t = n.kind == \'FnMember\' || n.kind == \'FinalModifiedMember\' || n.kind == \'VarMember\';',
			'final ne = n.kind != \'FnMember\' || n.kind != \'FinalModifiedMember\';',
			'final h = [\'FinalModifiedMember\', \'FnMember\'].indexOf(n.kind);',
			'final xs = [\'FnMember\', \'FinalModifiedMember\'];',
			'final ys = [\'FnMember\', \'VarMember\'];',
			'final z = [\'IdentExpr\', \'Literal\'].pop();',
			'final p = next().kind == \'FnMember\' || next().kind == \'FinalModifiedMember\';',
			'final wc = [\'VarMember\', \'Conditional\'].contains(n.kind);',
			'final wd = n.kind == \'VarMember\' || n.kind == \'Conditional\';',
			'final wi = [\'VarMember\', \'Conditional\'].iterator();',
			'final lc = [\'Call\', \'VarMember\'].contains(n.kind);',
			'final oi = [\'BlockBody\'].indexOf(n.kind);'
		]) Assert.isTrue(text.indexOf(kept) >= 0, '$kept: $text');
		Assert.isTrue(fixed.stderr.indexOf('7× no single set of the configured owners holds exactly these kinds') >= 0, fixed.stderr);
		Assert.isTrue(fixed.stderr.indexOf('2× an owner set holds these kinds, but this array is a value of its own') >= 0, fixed.stderr);
		Assert.isTrue(
			fixed.stderr.indexOf('13× no single readable immutable constant of the configured owners holds this kind') >= 0, fixed.stderr
		);
	}

	/** With no owners configured the rule reports, writes nothing and gives no decline: there is nothing to look a constant up in. */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-OWNERLESS-DECLINES')
	public function testWithoutOwnersNothingIsWritten(): Void {
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final typedOnly: LintConfig = LintConfig.parse('{"rules":{"node-kind-literal":{"nodeTypes":["anyparse.query.QueryNode"]}}}');
		rule.setConfigResolver(_ -> typedOnly);
		final run: FixRun = CheckFixture.fixRun(rule, [
			{ file: NODE_PATH, source: NODE },
			{ file: USER_PATH, source: body('return n.kind == \'IdentExpr\';') }
		], USER_PATH, null, _ -> typedOnly);
		Assert.equals(1, run.violations.length);
		Assert.equals(0, run.edits.length);
		Assert.isNull(run.violations[0].declineReason);
	}

	@:pin('guard')
	public function testRegisteredOffByDefault(): Void {
		CheckFixture.assertRegistered('node-kind-literal');
		Assert.isTrue(Std.isOfType(new NodeKindLiteral(), DefaultOff));
	}

	/**
	 * A chain is rewritten only when every one of its literals is among the findings the fix is handed: one a suppression or a
	 * range left out keeps the whole chain, while the same chain with both findings becomes the set's predicate.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-PARTIAL-FINDINGS')
	public function testAChainPartlyOutsideTheFindingsStays(): Void {
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(JSON);
		rule.setConfigResolver(_ -> config);
		final files: Array<{ file: String, source: String }> = [
			{ file: OWNER_PATH, source: OWNER },
			{ file: NODE_PATH, source: NODE },
			{ file: USER_PATH, source: body('return n.kind == \'FnMember\' || n.kind == \'FinalModifiedMember\';') }
		];
		final found: Array<Violation> = CheckFixture.violationsIn(rule, files).filter(v -> v.file == USER_PATH);
		final whole: Array<FixEdit> = CheckFixture.fixIn(rule, files, found, USER_PATH);
		Assert.isTrue(whole.filter(e -> e.text.indexOf('isPair') >= 0).length > 0, 'both findings: ${whole.map(e -> e.text)}');
		final partial: Array<Violation> = found.filter(v -> v.message.indexOf('FinalModifiedMember') < 0);
		Assert.equals(found.length - 1, partial.length);
		final kept: Array<FixEdit> = CheckFixture.fixIn(rule, files, partial, USER_PATH);
		Assert.same([], kept.filter(e -> e.text.indexOf('isPair') >= 0), 'one finding: ${kept.map(e -> e.text)}');
	}

	/**
	 * A constant or a set counts as its literal only where its written type binds the standard type where it is declared: an
	 * alias import of the literal type's name, guarded or not, and an import of a project type of that name decline both, a
	 * guarded import of another read-only array declines the set, while the plain owner offers both; beside the standard
	 * library, another of its types imported under the literal type's name declines both too.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-SHADOWED-LITERAL-TYPE')
	@:killer('M-NODE-KIND-LITERAL-SHADOWED-ELEMENT-TYPE')
	@:killer('M-NODE-KIND-LITERAL-WRITABLE-SET')
	@:killer('M-NODE-KIND-LITERAL-STD-ALIAS')
	public function testAnAliasedLiteralTypeOffersNothing(): Void {
		final constant: String = 'n.kind == Kinds.K';
		final set: String = 'Kinds.SET.contains(n.kind)';
		final plain: String = aliasedOwner('');
		Assert.isTrue(plain.indexOf(constant) >= 0 && plain.indexOf(set) >= 0, plain);
		for (header in [
			'import own.Converted as String;\n',
			'#if converted\nimport own.Converted as String;\n#end\n',
			'import haxe.io.Bytes as String;\n'
		]) {
			final aliased: String = aliasedOwner(header);
			Assert.isTrue(aliased.indexOf(constant) < 0 && aliased.indexOf(set) < 0, '$header: $aliased');
		}
		final imported: String = aliasedOwner(
			'import own.String;\n', [{ file: 'src/own/String.hx', source: 'package own;\n\nclass String {}\n' }]
		);
		Assert.isTrue(imported.indexOf(constant) < 0 && imported.indexOf(set) < 0, 'a project type of the name: $imported');
		final guardedSet: String = aliasedOwner('#if mine\nimport own.ReadOnlyArray;\n#end\n');
		Assert.isTrue(guardedSet.indexOf(constant) >= 0 && guardedSet.indexOf(set) < 0, guardedSet);
		final bytes: Array<{ file: String, source: String }> = [{
			file: QueryTestHelpers.stdPath('haxe/io/Bytes.hx'),
			source: 'package haxe.io;\n\nclass Bytes {}\n'
		}];
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(ALIAS_JSON);
		rule.setConfigResolver(_ -> config);
		final offered: (String) -> Array<String> = header -> {
			final files: Array<{ file: String, source: String }> = [
				{ file: USER_PATH, source: ALIAS_USER },
				{ file: 'src/alias/Kinds.hx', source: aliasedKinds(header) },
				{ file: NODE_PATH, source: NODE }
			];
			CheckFixture.fixRun(rule, files, USER_PATH, StdScope.plugin(files, bytes)).edits.map(e -> e.text);
		};
		Assert.isTrue(offered('').length > 0, 'the plain owner beside the standard library');
		Assert.same([], offered('import haxe.io.Bytes as String;\n'), 'a standard type indexed and imported as the literal type');
	}

	/**
	 * A predicate counts only where it passes the set's element and returns the membership result unconverted: one taking a
	 * converting abstract, one returning one or a dynamic value, one whose own type parameter renames the element type, one
	 * returning another method's result, one returning nothing and one asking the set about another value's field named like
	 * its parameter are no predicate, and the literal becomes the set's own membership call instead.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-CONVERTING-PARAM')
	@:killer('M-NODE-KIND-LITERAL-CONVERTING-RETURN')
	@:killer('M-NODE-KIND-LITERAL-GENERIC-PREDICATE')
	@:killer('M-NODE-KIND-LITERAL-FIELD-ARGUMENT')
	public function testAConvertingPredicateIsNoPredicate(): Void {
		final fixed: LintFixRun = fixedUser(
			'\tfunction f(n:QueryNode):Bool {\n\t\tfinal w = [\'FieldAccess\', \'ParenExpr\'].contains(n.kind);\n'
			+ '\t\tfinal b = [\'FieldAccess\', \'NewExpr\'].contains(n.kind);\n'
			+ '\t\tfinal g = [\'IdentExpr\', \'ParenExpr\'].contains(n.kind);\n\t\tfinal i = n.kind == \'NewExpr\' || n.kind == '
			+ '\'ParenExpr\' || n.kind == \'IdentExpr\';\n\t\tfinal v = n.kind == \'FieldAccess\' || n.kind == \'NewExpr\' || n.kind == '
			+ '\'ParenExpr\';\n\t\tfinal d = n.kind == \'FieldAccess\' || n.kind == \'IdentExpr\' || n.kind == \'NewExpr\';\n'
			+ '\t\tfinal o = [\'BlockBody\', \'Literal\'].contains(n.kind);\n\t\treturn w && b && g && i && v && d && o;\n\t}\n'
		);
		final text: String = fixed.files[USER_PATH] ?? '';
		for (made in [
			'final w = Kinds.WRAPPED_SET.contains(n.kind);',
			'final b = Kinds.BOXED_SET.contains(n.kind);',
			'final g = Kinds.GENERIC_SET.contains(n.kind);',
			'final i = Kinds.INDEXED_SET.contains(n.kind);',
			'final v = Kinds.VOID_SET.contains(n.kind);',
			'final d = Kinds.DYNAMIC_SET.contains(n.kind);',
			'final o = Kinds.FIELD_SET.contains(n.kind);'
		]) Assert.isTrue(text.indexOf(made) >= 0, '$made: $text${fixed.stderr}');
	}

	/**
	 * A node type typing reads in another file's scope counts only where its name means the configured declaration in every
	 * file that writes it: once a file of a package declaring a same-named node type writes the name in any declaration —
	 * field, return, parameter, alias or underlying type — neither a method returning the configured node nor a local whose
	 * type is only inferred is proven, though a receiver this file annotates still is; a file writing only a longer name,
	 * even one whose imports the index cannot read, changes nothing.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-FOREIGN-RETURN')
	@:killer('M-NODE-KIND-LITERAL-ANNOTATED-HERE')
	public function testAReturnTypedInAnotherScopeIsNoNode(): Void {
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(JSON);
		rule.setConfigResolver(_ -> config);
		final make: String = ' {\n\tpublic function new() {}\n\n\tpublic function make():QueryNode {\n\t\treturn null;\n\t}\n}\n';
		final user: String = 'package use;\n\nimport anyparse.query.QueryNode;\n\nclass U {\n'
			+ '\tfunction f(mk:real.Maker, n:QueryNode):Void {\n\t\tfinal copy = n;\n\t\tif (mk.make().kind == '
			+ '\'IdentExpr\') {}\n\t\tif (copy.kind == \'NewExpr\') {}\n\t\tif (n.kind == \'Literal\') {}\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [
			{ file: NODE_PATH, source: NODE },
			{ file: 'src/real/Maker.hx', source: 'package real;\n\nimport anyparse.query.QueryNode;\n\nclass Maker$make' },
			{ file: 'src/foreign/QueryNode.hx', source: 'package foreign;\n\nclass QueryNode {\n\tpublic final kind:String;\n}\n' },
			{
				file: 'src/other/Lists.hx',
				source: 'package other;\n\nimport own.Absent;\n\nclass Lists {\n\tpublic var all:Array<QueryNodeSet>;\n}\n'
			},
			{ file: USER_PATH, source: user }
		];
		final literals: (Array<{ file: String, source: String }>) -> Array<String> = given ->
			CheckFixture.violationsIn(rule, given).map(v -> v.message.split('\'')[1]);
		Assert.same(['IdentExpr', 'NewExpr', 'Literal'], literals(files), 'a rival declaration no indexed file writes');
		for (writer in [
			'class Holder {\n\tpublic var node:QueryNode;\n}\n',
			'class Factory {\n\tpublic function make():QueryNode {\n\t\treturn null;\n\t}\n}\n',
			'class Sink {\n\tpublic function take(node:QueryNode) {}\n}\n',
			'typedef Alias = QueryNode;\n',
			'abstract Boxed(QueryNode) {}\n'
		]) {
			final writes: Array<{ file: String, source: String }> = [{
				file: 'src/foreign/Writer.hx',
				source: 'package foreign;\n\n$writer'
			}];
			Assert.same(['Literal'], literals(files.concat(writes)), '$writer: only the receiver this file annotates');
		}
	}

	/**
	 * Where the run indexes the standard read-only array's own module, a set written with it is still a set: the name binds
	 * that one declaration, whose path is the grammar's read-only array type.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-INDEXED-READ-ONLY')
	public function testAnIndexedReadOnlyArrayStillMakesASet(): Void {
		final fixed: LintFixRun = fixedUser(
			'\tfunction f(n:QueryNode):Bool {\n\t\treturn [\'FnMember\', \'FinalModifiedMember\'].contains(n.kind);\n\t}\n',
			[{
				file: 'src/haxe/ds/ReadOnlyArray.hx',
				source: 'package haxe.ds;\n\nabstract ReadOnlyArray<T>(Array<T>) from Array<T> {}\n'
			}]
		);
		final text: String = fixed.files[USER_PATH] ?? '';
		Assert.isTrue(text.indexOf('return Kinds.isPair(n.kind);') >= 0, text + fixed.stderr);
	}

	/**
	 * A method return written through an alias import keeps the declaration its own file binds: a factory returning a foreign
	 * record as `N` is no node where the caller binds `N` to the configured node type, while a factory returning the node as
	 * `N` still is.
	 */
	@:pin('control')
	@:killer('M-NODE-KIND-LITERAL-FOREIGN-RETURN')
	@:killer('M-NODE-KIND-LITERAL-ALIAS-HEAD')
	public function testAnAliasReturnedFromAnotherScopeKeepsItsDeclaration(): Void {
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(JSON);
		rule.setConfigResolver(_ -> config);
		final maker: String -> String = target ->
			'package fac;\n\nimport $target as N;\n\nclass Maker {\n\tpublic function new() {}\n\n'
				+ '\tpublic function make():N {\n\t\treturn null;\n\t}\n}\n';
		final user: String = 'package use;\n\nimport anyparse.query.QueryNode as N;\n\nclass U {\n\tfunction f(mk:fac.Maker):Void {\n'
			+ '\t\tif (mk.make().kind == \'FnMember\') {}\n\t}\n}\n';
		final record: Array<{ file: String, source: String }> = [{
			file: 'src/foreign/Record.hx',
			source: 'package foreign;\n\nclass Record {\n\tpublic final kind:String;\n}\n'
		}];
		final foreign: Array<Violation> = CheckFixture.violationsIn(rule, record.concat([
			{ file: NODE_PATH, source: NODE },
			{ file: 'src/fac/Maker.hx', source: maker('foreign.Record') },
			{ file: USER_PATH, source: user }
		]));
		Assert.same([], foreign.map(v -> v.message), 'a foreign record returned as N');
		final genuine: Array<Violation> = CheckFixture.violationsIn(rule, record.concat([
			{ file: NODE_PATH, source: NODE },
			{ file: 'src/fac/Maker.hx', source: maker('anyparse.query.QueryNode') },
			{ file: USER_PATH, source: user }
		]));
		Assert.same(['FnMember'], genuine.map(v -> v.message.split('\'')[1]), 'the node returned as N');
	}

	/** The findings of the rule, configured with the owners and the node type, on `statements` beside the node type's file. */
	private static function flagged(statements: String): Array<Violation> {
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(JSON);
		rule.setConfigResolver(_ -> config);
		return CheckFixture.violationsIn(rule, [{ file: NODE_PATH, source: NODE }, { file: USER_PATH, source: body(statements) }]);
	}

	/** A file holding `statements` in a function over a node, a string, a record with a `kind` and a `kind` parameter. */
	private static function body(statements: String): String {
		return 'package use;\n\nimport anyparse.query.QueryNode;\n\nusing StringTools;\n\ntypedef Rec = { final kind: String; }\n\n'
			+ 'class C {\n\tfunction f(n: QueryNode, other: String, r: Rec, kind: String) {\n\t\t$statements\n\t}\n}\n';
	}

	/** `lintFixed` of a user file holding `members`, beside the owner, the node type and every file of `others`. */
	private static function fixedUser(members: String, ?others: Array<{ file: String, source: String }>): LintFixRun {
		final user: String = 'package use;\n\nimport anyparse.query.QueryNode;\n\nclass U {\n$members}\n';
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(JSON);
		rule.setConfigResolver(_ -> config);
		return CheckFixture.lintFixed(
			rule, [{ file: USER_PATH, source: user }],
			JSON, [{ file: OWNER_PATH, source: OWNER }, { file: NODE_PATH, source: NODE }].concat(others ?? [])
		);
	}

	/**
	 * The user file `lintFixed` beside an owner `alias.Kinds`, its import
	 * header extended by `header`, holding one constant and one set; `extra` adds indexed files.
	 */
	private static function aliasedOwner(header: String, ?extra: Array<{ file: String, source: String }>): String {
		final rule: NodeKindLiteral = new NodeKindLiteral();
		final config: LintConfig = LintConfig.parse(ALIAS_JSON);
		rule.setConfigResolver(_ -> config);
		final files: Array<{ file: String, source: String }> = [
			{ file: USER_PATH, source: ALIAS_USER },
			{ file: 'src/alias/Kinds.hx', source: aliasedKinds(header) },
			{ file: NODE_PATH, source: NODE }
		];
		final run: LintFixRun = CheckFixture.lintFixed(
			rule, [files[0]],
			ALIAS_JSON,
			files.slice(1)
				.concat([
					{ file: 'src/own/Converted.hx', source: 'package own;\n\nabstract Converted(Int) {}\n' },
					{ file: 'src/own/ReadOnlyArray.hx', source: 'package own;\n\ntypedef ReadOnlyArray<T> = Array<T>;\n' }
				])
				.concat(extra ?? [])
		);
		return run.files[USER_PATH] ?? '';
	}

	/** The owner `alias.Kinds` holding one constant and one set, with `header` added to its imports. */
	private static function aliasedKinds(header: String): String {
		return 'package alias;\n\nimport haxe.ds.ReadOnlyArray;\n$header\nclass Kinds {\n\tpublic static final K:String = '
			+ '\'FnMember\';\n\tpublic static final SET:ReadOnlyArray<String> = [\'FnMember\', \'FinalModifiedMember\'];\n}\n';
	}

}
