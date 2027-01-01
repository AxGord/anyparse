package unit.grammar.haxe.query;

import anyparse.check.Check.FixEdit;
import anyparse.grammar.json.JsonQueryPlugin;
import anyparse.grammar.mermaid.MermaidQueryPlugin;
import anyparse.query.Constructs;
import anyparse.query.ElementSpan;
import anyparse.query.QueryNode;
import unit.check.haxe.expressions.RefusingConstructsPlugin.RefusingConstructs;

using anyparse.util.Arrays;

/**
 * `HaxeConstructs`: each construct comes back as the Haxe text of exactly what was asked for, and a result that does not
 * parse back to that construct is refused rather than handed to an edit.
 */
@:nullSafety(Strict) class HaxeConstructsTest extends Test {

	/** A member built from parts reads as the declaration a hand would write, modifiers in the order given. */
	@:pin('control')
	@:killer('M-NODES-MODIFIER-PUBLIC')
	public function testMembersAreSpelledFromTheirParts(): Void {
		final build: Constructs = constructs();
		final item: Built = sure(build.typeRef('Item'));
		final int: Built = sure(build.typeRef('Int'));
		final key: Built = sure(build.lambda(['a'], copied(build, 'a.x')));
		final value: Built = sure(build.call(sure(build.qualified(sure(build.typeRef('Cmp')), 'asc')), [key]));
		final comparator: Built = sure(build.functionType([item, item], int));
		Assert.equals(
			'private static final byX:(Item, Item) -> Int = Cmp.asc(a -> a.x);',
			build.member([Private, Static], Constant, 'byX', comparator, value)?.text
		);
		final body: Built = sure(build.returning(copied(build, 'a.x - b.x')));
		Assert.equals(
			'public static function byX(a:Item, b:Item):Int\n\treturn a.x - b.x;',
			build.member([Public, Static], Method([{ name: 'a', type: item }, { name: 'b', type: item }]), 'byX', int, body)?.text
		);
		Assert.equals('var count;', build.member([], Variable, 'count', null, null)?.text);
		Assert.equals(Member, build.member([], Variable, 'count', null, null)?.kind);
		final call: String = 'Cmp.ints(a.k, b.k)';
		Assert.equals(
			'Order.ints(a.k, b.k)',
			build.substituted(call, new Span(0, call.length), new Span(0, 3), sure(build.typeRef('Order')), Expression)?.text,
			'a receiver respelled inside a copied call'
		);
	}

	/** Imports, modifier sets and statements are constructs of their own kinds. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-WORD-PUBLIC')
	public function testDeclarationsOfEachKind(): Void {
		final build: Constructs = constructs();
		Assert.equals('import a.b.C;', build.importOf('a.b.C')?.text);
		Assert.equals('using a.b.D;', build.usingOf('a.b.D')?.text);
		Assert.equals(Import, build.usingOf('a.b.D')?.kind);
		Assert.equals('override public inline', build.modifiers([Override, Public, Inline])?.text);
		Assert.equals(Statement, build.returning(copied(build, 'x'))?.kind);
	}

	/** A callee that would otherwise regroup the call around its own last part is parenthesized, so the call stays a call. */
	@:pin('guard')
	public function testACalleeIsParenthesizedOnlyWhenItWouldRegroup(): Void {
		final build: Constructs = constructs();
		final arg: Built = copied(build, 'a');
		Assert.equals('(x -> x)(a)', build.call(sure(build.lambda(['x'], copied(build, 'x'))), [arg])?.text);
		Assert.equals('f.g(a)', build.call(copied(build, 'f.g'), [arg])?.text);
		Assert.equals('(a + b).length', build.qualified(copied(build, 'a + b'), 'length')?.text);
	}

	/** Whatever does not parse back to exactly the construct asked for is refused. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-UNCHECKED')
	@:killer('M-CONSTRUCTS-MEMBER-COUNT')
	public function testWhatDoesNotParseToTheAskedKindIsRefused(): Void {
		final build: Constructs = constructs();
		final source: String = 'a; b';
		Assert.isNull(build.copied(source, new Span(0, source.length), Expression), 'two statements are no expression');
		Assert.isNull(build.typeRef('Array<Int'), 'an unclosed type');
		Assert.isNull(build.importOf('a.b; class X {}'), 'an import followed by a type');
		Assert.isNull(build.member([], Variable, 'x = 1; var y', null, null), 'a name that smuggles a second member');
		Assert.isNull(build.qualified(sure(build.typeRef('Array<Int>')), 'x'), 'a type with parameters reached as a value');
		Assert.isNull(build.call(sure(build.returning(copied(build, 'x'))), []), 'a statement called');
		Assert.isNull(build.modifiers([]), 'an empty modifier set');
	}

	/** A grammar with no construct builder answers null. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-JSON')
	public function testGrammarsWithoutConstructsAnswerNull(): Void {
		Assert.isNull(new JsonQueryPlugin().constructs());
		Assert.isNull(new MermaidQueryPlugin().constructs());
	}

	/** A wildcard and an aliased path, in either alias keyword, are the import declarations they spell. */
	public function testWildcardAndAliasedImportsAreBuilt(): Void {
		final build: Constructs = constructs();
		Assert.equals('import a.b.*;', build.importOf('a.b.*')?.text);
		Assert.equals('import a.b.C as D;', build.importOf('a.b.C as D')?.text);
		Assert.equals('import a.b.C in D;', build.importOf('a.b.C in D')?.text);
		Assert.isNull(build.importOf('a.b.C as'), 'an alias with no name');
	}

	/** A modifier lands in the grammar's canonical order among the ones the declaration carries, whatever order they stand in. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-MODIFIER-ORDER')
	public function testAModifierIsPlacedInCanonicalOrder(): Void {
		Assert.equals(
			'class A { private static inline final X = 1; }', withModifier('class A { private static final X = 1; }', 'final', Inline)
		);
		Assert.equals('class A { public static function f() {} }', withModifier('class A { static function f() {} }', 'function', Public));
		Assert.equals(
			'class A { override public function f() {} }', withModifier('class A { override function f() {} }', 'function', Public)
		);
		Assert.equals('class A { static function f() {} }', withModifier('class A { function f() {} }', 'function', Static));
		Assert.equals('class A { @:keep public function f() {} }', withModifier('class A { @:keep function f() {} }', 'function', Public));
	}

	/** A visibility the declaration already carries is replaced, never doubled, and a modifier it already carries adds nothing. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-MODIFIER-VISIBILITY')
	public function testAVisibilityIsReplacedAndACarriedModifierAddsNothing(): Void {
		Assert.equals('class A { public function f() {} }', withModifier('class A { private function f() {} }', 'function', Public));
		Assert.equals('class A { private function f() {} }', withModifier('class A { public function f() {} }', 'function', Private));
		Assert.equals('class A { public function f() {} }', withModifier('class A { public function f() {} }', 'function', Public));
	}

	/** A variable declaration's keyword becomes the constant one, and only where a variable declaration starts. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-CONSTANT-KEYWORD')
	public function testAVariableDeclarationBecomesAConstantOne(): Void {
		final source: String = 'class A { var x = 1; }';
		final edit: Null<FixEdit> = constructs().asConstant(source, source.indexOf('var'));
		Assert.equals('class A { final x = 1; }', edit == null ? null : apply(source, edit));
		Assert.isNull(constructs().asConstant(source, source.indexOf('x')), 'not at a keyword');
		Assert.isNull(constructs().asConstant('class A { final x = 1; }', 10), 'a constant is not a variable');
	}

	/** A guard leaves by the statement it is given and refuses one that does not leave; a conditional runs any statement. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-GUARD-ANY-EXIT')
	public function testAGuardLeavesAndAConditionalRuns(): Void {
		final build: Constructs = constructs();
		final failed: Built = copied(build, '!ok');
		Assert.equals('return;', build.returningNothing()?.text);
		Assert.equals('continue;', build.continuing()?.text);
		Assert.equals('if (!ok) return;', build.guard(failed, sure(build.returningNothing()))?.text);
		Assert.equals('if (!ok) continue;', build.guard(failed, sure(build.continuing()))?.text);
		Assert.equals('if (!ok) throw e;', build.guard(failed, statement(build, 'throw e;'))?.text);
		Assert.equals(
			'if (!(p /* keep */ && q)) return;', build.guard(copied(build, '!(p /* keep */ && q)'), sure(build.returningNothing()))?.text,
			'a comment in the condition rides along'
		);
		Assert.isNull(build.guard(failed, statement(build, 'f();')), 'a statement that does not leave is no guard');
		Assert.equals('if (c) f();', build.conditional(copied(build, 'c'), statement(build, 'f();'))?.text);
		Assert.equals(Statement, build.conditional(copied(build, 'c'), statement(build, 'f();'))?.kind);
	}

	/** An assignment, a compound one and a local declaration are built of their parts, each a statement of its own. */
	@:pin('control')
	@:killer('M-NODES-REMAINDER-AS-ADD')
	public function testAssignmentsAndLocalsAreBuiltOfTheirParts(): Void {
		final build: Constructs = constructs();
		final x: Built = copied(build, 'x');
		final n: Built = copied(build, 'n');
		Assert.equals('x = find(a);', build.assignment(x, copied(build, 'find(a)'))?.text);
		Assert.equals('x %= n;', build.compoundAssignment(x, Remainder, n)?.text);
		Assert.equals('x += n;', build.compoundAssignment(x, Add, n)?.text);
		Assert.equals('x -= n;', build.compoundAssignment(x, Subtract, n)?.text);
		Assert.equals('x *= n;', build.compoundAssignment(x, Multiply, n)?.text);
		Assert.equals('x /= n;', build.compoundAssignment(x, Divide, n)?.text);
		Assert.equals('final h = core;', build.local(Constant, 'h', null, copied(build, 'core'))?.text);
		Assert.equals('var x:Int = 1;', build.local(Variable, 'x', build.typeRef('Int'), copied(build, '1'))?.text);
		Assert.equals('var x;', build.local(Variable, 'x', null, null)?.text);
		Assert.isNull(build.local(Method([]), 'x', null, null), 'a local method is no local value');
		Assert.isNull(build.local(Variable, 'x = 1; var y', null, null), 'a name that smuggles a second declaration');
	}

	/** A loop binds the names it is given and nothing else, over a range or any iterable, by element or by key and value. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-BINDER-UNCHECKED')
	public function testLoopsBindTheirNames(): Void {
		final build: Constructs = constructs();
		final body: Built = sure(build.block([statement(build, 'f(i);')]));
		Assert.equals(
			'for (i in 0...n) {\n\tf(i);\n}', build.forEach('i', sure(build.range(copied(build, '0'), copied(build, 'n'))), body)?.text
		);
		Assert.equals('for (x in xs) f(x);', build.forEach('x', copied(build, 'xs'), statement(build, 'f(x);'))?.text);
		Assert.equals('for (k => v in m) f(k, v);', build.forEachPair('k', 'v', copied(build, 'm'), statement(build, 'f(k, v);'))?.text);
		Assert.isNull(build.forEach('x in a) if (b', copied(build, 'xs'), body), 'a binder carrying code of its own');
		Assert.isNull(build.forEachPair('k', 'v in a) if (b', copied(build, 'm'), body), 'a value binder carrying code of its own');
	}

	/**
	 * A block holds the statements of its parts and a run joins them a line each, keeping the comments of a copied run, and
	 * neither takes a join that regroups its parts or a comment closing a run that something follows.
	 */
	@:pin('control')
	@:killer('M-PARSER-ENTRY-INTERIOR-GLUED')
	@:killer('M-CONSTRUCTS-SEQUENCE-UNCOUNTED')
	@:killer('M-CONSTRUCTS-SEQUENCE-OWN-LAYOUT-SPLIT')
	@:killer('M-PARSEBACK-RUN-LAYOUT-TRIMMED')
	public function testBlocksAndRunsKeepTheirStatementsApart(): Void {
		final build: Constructs = constructs();
		final explained: Built = run(build, '\n\t\t// explain\n\t\tlog(a);\n\t\treturn true;\n\t');
		Assert.equals('\n\t\t// explain\n\t\tlog(a);\n\t\treturn true;', explained.text, 'a copied run keeps the layout opening it');
		Assert.equals('{}', build.block([])?.text);
		Assert.equals('{\n\t// explain\n\tlog(a);\n\treturn true;\n}', build.block([explained])?.text);
		Assert.equals('{\n\tlog(a);\n\t// end\n}', build.block([run(build, 'log(a);\n// end')])?.text);
		Assert.isNull(build.block([run(build, 'log(a);\n// end'), statement(build, 'f();')]), 'a comment closing a run before another');
		final guard: Built = sure(build.guard(copied(build, '!ok'), sure(build.returningNothing())));
		final joined: Null<Built> = build.sequence([guard, explained]);
		Assert.equals('if (!ok) return;\n\t\t// explain\n\t\tlog(a);\n\t\treturn true;', joined?.text);
		Assert.equals(Statements, joined?.kind);
		final opened: Built = run(build, ' // why\n\tf();');
		Assert.equals('if (!ok) return; // why\n\tf();', build.sequence([guard, opened])?.text, 'the comment of the line it opened on');
		Assert.equals('{\n\t// why\n\tf();\n}', build.block([opened])?.text);
		Assert.equals('if (!ok) return;\n\n\tf();', build.sequence([guard, run(build, '\n\n\tf();')])?.text, 'a blank line opening it');
		Assert.equals('if (!ok) return;\nf();', build.sequence([guard, statement(build, 'f();')])?.text);
		Assert.equals('// only', build.copied('// only', new Span(0, 7), Statements)?.text, 'a run of comments alone');
		Assert.isNull(build.sequence([run(build, 'x = 1'), statement(build, '-y;')]), 'a join that regroups two statements into one');
		Assert.isNull(build.copied(' \n ', new Span(0, 3), Statements), 'an empty run');
		Assert.isNull(build.copied('f(', new Span(0, 2), Statements), 'a run that does not parse');
		Assert.isNull(build.sequence([]), 'a run of nothing');
	}

	/** A range, an array and a boolean are expressions; a range operand that would regroup it is parenthesized. */
	@:pin('control')
	@:killer('M-NODES-BOOLEAN-NEGATED')
	public function testLiteralsAreExpressions(): Void {
		final build: Constructs = constructs();
		Assert.equals('0...n + 1', build.range(copied(build, '0'), copied(build, 'n + 1'))?.text);
		Assert.equals('(a ? b : c)...n', build.range(copied(build, 'a ? b : c'), copied(build, 'n'))?.text);
		Assert.equals('[a, b]', build.arrayOf([copied(build, 'a'), copied(build, 'b')])?.text);
		Assert.equals('[]', build.arrayOf([])?.text);
		Assert.equals('true', build.boolean(true)?.text);
		Assert.equals('false', build.boolean(false)?.text);
		Assert.equals(Expression, build.boolean(true)?.kind);
	}

	/** A part of the wrong kind is refused by every statement and literal construct. */
	@:pin('guard')
	public function testAPartOfTheWrongKindIsRefused(): Void {
		final build: Constructs = constructs();
		final stmt: Built = statement(build, 'f();');
		final expr: Built = copied(build, 'c');
		Assert.isNull(build.guard(stmt, sure(build.returningNothing())), 'a statement as a condition');
		Assert.isNull(build.conditional(expr, expr), 'an expression as a body');
		Assert.isNull(build.assignment(stmt, expr), 'a statement as a target');
		Assert.isNull(build.compoundAssignment(expr, Add, stmt), 'a statement as a value');
		Assert.isNull(build.local(Variable, 'x', expr, null), 'an expression as a type');
		Assert.isNull(build.forEach('x', stmt, stmt), 'a statement as an iterable');
		Assert.isNull(build.block([expr]), 'an expression in a block');
		Assert.isNull(build.sequence([expr]), 'an expression in a run');
		Assert.isNull(build.range(stmt, expr), 'a statement as a bound');
		Assert.isNull(build.arrayOf([stmt]), 'a statement as an item');
	}

	/** Calls, lambdas and function types take the shape the grammar gives their parts, and a lone typed parameter keeps its parentheses. */
	@:pin('guard')
	public function testCallsLambdasAndFunctionTypesAreSpelledFromTheirParts(): Void {
		final build: Constructs = constructs();
		final a: Built = copied(build, 'a');
		final b: Built = copied(build, 'b');
		Assert.equals('f(a, b)', build.call(copied(build, 'f'), [a, b])?.text);
		Assert.equals('f()', build.call(copied(build, 'f'), [])?.text);
		Assert.equals('() -> a', build.lambda([], a)?.text);
		Assert.equals('(x, y) -> a', build.lambda(['x', 'y'], a)?.text);
		Assert.equals('(x: Int) -> a', build.lambda(['x: Int'], a)?.text);
		Assert.isNull(build.lambda(['x y'], a), 'a parameter that is two names');
		Assert.equals('() -> Int', build.functionType([], sure(build.typeRef('Int')))?.text);
		Assert.equals('Cmp.asc', build.qualified(sure(build.typeRef('Cmp')), 'asc')?.text);
		Assert.equals('pkg.Cmp.asc', build.qualified(sure(build.typeRef('pkg.Cmp')), 'asc')?.text);
		Assert.isNull(build.functionType([a], sure(build.typeRef('Int'))), 'an expression as a parameter type');
		Assert.isNull(build.call(a, [sure(build.returningNothing())]), 'a statement as an argument');
		Assert.isNull(build.usingOf('a.b.*'), 'a wildcard is no plain using');
	}

	/** An array is laid as a given one is, and only an expression among array elements, in a node that is an array, is taken. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-ARRAYLIKE-KIND')
	@:killer('M-CONSTRUCTS-ARRAYLIKE-ITEM-KIND')
	public function testAnArrayIsLaidAsAGivenOneIs(): Void {
		final build: Constructs = constructs();
		final source: String = "class A {\n\tstatic final X = [\n\t\t'a',\n\t\t'b'\n\t];\n}\n";
		final items: Array<Built> = [copied(build, "'x'"), copied(build, "'y'"), copied(build, "'z'")];
		Assert.equals("[\n\t\t'x',\n\t\t'y',\n\t\t'z'\n\t]", build.arrayLike(source, nodeOf(source, 'ArrayExpr'), items)?.text);
		Assert.isNull(build.arrayLike(source, nodeOf(source, 'ArrayExpr'), [sure(build.typeRef('Int'))]));
	}

	/** A header clause relates the type it names as asked, and what is no type reference is refused. */
	@:pin('control')
	@:killer('M-NODES-HERITAGE-EXTENDS')
	@:killer('M-CONSTRUCTS-HERITAGE-PART-KIND')
	public function testAHeaderClauseRelatesATypeAsAsked(): Void {
		final build: Constructs = constructs();
		Assert.equals('extends Base', build.heritage(Extends, sure(build.typeRef('Base')))?.text);
		Assert.equals('implements pkg.IThing<Int>', build.heritage(Implements, sure(build.typeRef('pkg.IThing<Int>')))?.text);
		Assert.equals(HeritageClause, build.heritage(Extends, sure(build.typeRef('Base')))?.kind);
		Assert.isNull(build.heritage(Extends, copied(build, 'Base')), 'an expression is no type reference');
	}

	/** A method's signature is the method without its body, whatever body it had, and what is no method is refused. */
	@:pin('control')
	@:killer('M-NODES-BODILESS-KEEPS-BODY')
	@:killer('M-CONSTRUCTS-SIGNATURE-PART-KIND')
	public function testASignatureIsTheMethodWithoutItsBody(): Void {
		final build: Constructs = constructs();
		Assert.equals('function f(a:Int /* n */):Int;', build.signatureOf(member(build, 'function f(a:Int /* n */):Int return a;'))?.text);
		Assert.equals('function g():Void;', build.signatureOf(member(build, 'function g():Void untyped {\n\ttrace(1);\n}'))?.text);
		Assert.equals(Member, build.signatureOf(member(build, 'function g():Void {}'))?.kind);
		Assert.isNull(build.signatureOf(member(build, 'var x:Int;')), 'a variable has no signature');
		Assert.isNull(build.signatureOf(statement(build, 'function h() {}')), 'a statement is no member');
	}

	/** A type holds its members as their sources wrote them, a class's set apart by a blank line, and what is no member is refused. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-TYPEDECL-CLASS-LAYOUT')
	@:killer('M-CONSTRUCTS-TYPEDECL-PART-KIND')
	@:killer('M-PARSEBACK-MEMBERS-FILL')
	public function testATypeHoldsItsMembersAsWritten(): Void {
		final build: Constructs = constructs();
		final field: Built = members(build, '\tpublic var id:Int = 0;');
		final documented: Built = members(build, '\t/** The count. */\n\t@:keep public var count:Int = 0;');
		Assert.equals(
			'class Base {\n\t\n\tpublic var id:Int = 0;\n\n\t/** The count. */\n\t@:keep public var count:Int = 0;\n\n}',
			build.typeDeclaration(ClassType, 'Base', [field, documented])?.text
		);
		final signature: Built = sure(build.signatureOf(member(build, 'function a():Void {}')));
		Assert.equals(
			'interface IBase {\n\tfunction a():Void;\nfunction a():Void;\n}',
			build.typeDeclaration(InterfaceType, 'IBase', [signature, signature])?.text
		);
		Assert.equals(TypeDeclaration, build.typeDeclaration(ClassType, 'Base', [field])?.kind);
		Assert.isNull(build.typeDeclaration(ClassType, 'Base', []), 'a type of no members');
		Assert.isNull(build.typeDeclaration(ClassType, 'Base', [statement(build, 'var x;')]), 'a statement is no member');
		final closing: String = '\tvar a;\n}\nclass X {\n\tvar b;';
		Assert.isNull(build.copied(closing, new Span(0, closing.length), Members), 'a run that closes its type');
		Assert.isNull(build.copied('', new Span(0, 0), Members), 'an empty run');
	}

	/** A parameter is its name with its type as a parameter list states it, and a type that is no type reference is refused. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-PARAMETER-TYPE-KIND')
	public function testAParameterIsANameWithItsType(): Void {
		final build: Constructs = constructs();
		Assert.equals('point:Point', build.parameter('point', sure(build.typeRef('Point')))?.text);
		Assert.equals('xs:Array<Int>', build.parameter('xs', sure(build.typeRef('Array<Int>')))?.text);
		Assert.equals(ParameterDeclaration, build.parameter('point', sure(build.typeRef('Point')))?.kind);
		Assert.isNull(build.parameter('point', copied(build, 'Point')), 'an expression is no type reference');
		Assert.isNull(build.parameter('a, b', sure(build.typeRef('Point'))), 'a name that is no identifier');
	}

	/** A structure type is a typedef of its fields in order; a part that is no type reference or a name that is no identifier fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-STRUCTTYPE-PART-KIND')
	@:killer('M-CONSTRUCTS-STRUCTTYPE-FIELD-NAME')
	@:killer('M-CONSTRUCTS-STRUCTTYPE-NAME')
	public function testAStructureTypeHoldsItsFieldsInOrder(): Void {
		final build: Constructs = constructs();
		final int: Built = sure(build.typeRef('Int'));
		final list: Built = sure(build.typeRef('Array<String>'));
		Assert.equals(
			'typedef Point = {x:Int, tags:Array<String>}',
			build.structureType('Point', [{ name: 'x', type: int }, { name: 'tags', type: list }])?.text
		);
		Assert.equals(TypeDeclaration, build.structureType('Point', [{ name: 'x', type: int }])?.kind);
		Assert.isNull(build.structureType('Point', [{ name: 'x', type: copied(build, 'Int') }]), 'an expression is no type reference');
		Assert.isNull(build.structureType('Point', [{ name: 'x:Int, y', type: int }]), 'a field name that is no identifier');
		Assert.isNull(build.structureType('Point<T>', [{ name: 'x', type: int }]), 'a type name that is no identifier');
	}

	/** A structure type with no name of its own is a type reference holding its fields in order. */
	public function testAnAnonymousStructureHoldsItsFieldsInOrder(): Void {
		final build: Constructs = constructs();
		final int: Built = sure(build.typeRef('Int'));
		final built: Null<Built> = build.anonymousStructure([
			{ name: 'x', type: int },
			{ name: 'tags', type: sure(build.typeRef('Array<String>')) }
		]);
		Assert.equals('{x:Int, tags:Array<String>}', built?.text);
		Assert.equals(TypeExpr, built?.kind);
		Assert.isNull(build.anonymousStructure([{ name: 'x', type: copied(build, 'Int') }]), 'an expression is no type reference');
		Assert.isNull(build.anonymousStructure([{ name: 'x:Int, y', type: int }]), 'a field name that is no identifier');
	}

	/** A structure literal holds its fields in order, and a part that is no expression or a name that is no identifier is refused. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-STRUCTLIT-VALUE-KIND')
	@:killer('M-CONSTRUCTS-STRUCTLIT-FIELD-NAME')
	public function testAStructureLiteralHoldsItsFieldsInOrder(): Void {
		final build: Constructs = constructs();
		Assert.equals('{x: 1, y: a + b}', build.structureLiteral([
			{ name: 'x', value: copied(build, '1') },
			{ name: 'y', value: copied(build, 'a + b') }
		])?.text);
		Assert.equals(Expression, build.structureLiteral([{ name: 'x', value: copied(build, '1') }])?.kind);
		Assert.isNull(build.structureLiteral([{ name: 'x', value: sure(build.typeRef('Int')) }]), 'a type reference is no expression');
		Assert.isNull(build.structureLiteral([{ name: 'x: 1, y', value: copied(build, '1') }]), 'a field name that is no identifier');
	}

	/**
	 * A variable becomes a property keeping its own storage, followed by the accessors that read and write it; one that is
	 * no typed variable, or already states its accessors, is refused.
	 */
	@:pin('control')
	@:killer('M-CONSTRUCTS-PROPERTY-SETTER-VALUE')
	@:killer('M-NODES-PROPERTY-ACCESSED')
	public function testAPropertyKeepsItsStorageBehindItsAccessors(): Void {
		final build: Constructs = constructs();
		Assert.equals(
			'@:isVar\npublic var count(get, set):Int = 0;\n\nfunction get_count():Int {\n\treturn count;\n}\n\n'
			+ 'function set_count(value:Int):Int {\n\treturn count = value;\n}',
			build.property(members(build, 'public var count:Int = 0;'))?.text
		);
		Assert.equals(Members, build.property(members(build, 'var count:Int;'))?.kind);
		Assert.equals(
			'@:isVar\nvar value(get, set):Int;\n\nfunction get_value():Int {\n\treturn value;\n}\n\n'
			+ 'function set_value(newValue:Int):Int {\n\treturn value = newValue;\n}',
			build.property(members(build, 'var value:Int;'))?.text, 'the new value is not named as the property it would shadow'
		);
		Assert.isNull(build.property(members(build, 'var x(default, null):Int;')), 'a property already states its accessors');
		Assert.isNull(build.property(members(build, 'var x = 0;')), 'an untyped variable');
		Assert.isNull(build.property(members(build, 'final x:Int = 0;')), 'a constant');
		Assert.isNull(build.property(copied(build, 'x')), 'an expression is no member');
	}

	/** An instance is made of a named type and its arguments in order; a part of the wrong kind is refused. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-INSTANTIATION-TYPE-KIND')
	public function testAnInstanceIsMadeOfItsTypeAndArguments(): Void {
		final build: Constructs = constructs();
		Assert.equals(
			'new Point(1, a + b)', build.instantiation(sure(build.typeRef('Point')), [copied(build, '1'), copied(build, 'a + b')])?.text
		);
		Assert.equals('new pkg.Point()', build.instantiation(sure(build.typeRef('pkg.Point')), [])?.text);
		Assert.equals(Expression, build.instantiation(sure(build.typeRef('Point')), [])?.kind);
		Assert.isNull(build.instantiation(copied(build, 'Point'), []), 'an expression is no type reference');
		Assert.isNull(build.instantiation(sure(build.typeRef('Int -> Void')), []), 'a function type makes no instance');
		Assert.isNull(build.instantiation(sure(build.typeRef('Point')), [sure(build.typeRef('Int'))]), 'a type reference is no argument');
	}

	/** A null fallback groups an operand only where it would regroup bare, and a part that is no expression is refused. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-COALESCE-VALUE-KIND')
	public function testANullFallbackGroupsAnOperandOnlyWhereItWouldRegroup(): Void {
		final build: Constructs = constructs();
		Assert.equals('p ?? d', build.coalesced(copied(build, 'p'), copied(build, 'd'))?.text);
		Assert.equals('p ?? a | b', build.coalesced(copied(build, 'p'), copied(build, 'a | b'))?.text);
		Assert.equals('p ?? (a ? b : c)', build.coalesced(copied(build, 'p'), copied(build, 'a ? b : c'))?.text);
		Assert.equals('a + b ?? (x ? y : z)', build.coalesced(copied(build, 'a + b'), copied(build, 'x ? y : z'))?.text);
		Assert.equals('(a || b) ?? d', build.coalesced(copied(build, 'a || b'), copied(build, 'd'))?.text);
		Assert.equals(Expression, build.coalesced(copied(build, 'p'), copied(build, 'd'))?.kind);
		Assert.isNull(build.coalesced(sure(build.typeRef('Int')), copied(build, 'd')), 'a type reference is no expression');
	}

	/** A qualifier goes ahead of a bare reference as an insertion; an owner that is no value or type, or a name that is none, fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-QUALIFYING-PREFIX')
	public function testAQualifierIsPutAheadOfABareReference(): Void {
		final build: Constructs = constructs();
		final self: Null<FixEdit> = build.qualifying(copied(build, 'g'), 'label', 5);
		Assert.equals('g.', self?.text);
		Assert.equals(5, self?.span.from);
		Assert.equals(5, self?.span.to);
		Assert.equals('a.Src.', build.qualifying(sure(build.typeRef('a.Src')), 'helperOf', 0)?.text);
		Assert.isNull(build.qualifying(sure(build.typeRef('Map<String, Int>')), 'x', 0), 'a generic type owns no static');
		Assert.isNull(build.qualifying(copied(build, 'g'), 'a b', 0), 'a name that is no identifier');
	}

	/** A value spliced into a string stays bare where it is a name and is held whole otherwise; a part that is no expression fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-SPLICE-HELD')
	@:killer('M-CONSTRUCTS-SPLICE-BARE')
	public function testAValueIsSplicedIntoAStringBareOrWhole(): Void {
		final build: Constructs = constructs();
		Assert.equals('$$g', build.interpolated(copied(build, 'g'))?.text);
		Assert.equals('$${g.label}', build.interpolated(copied(build, 'g.label'))?.text);
		Assert.equals('$${a + b}', build.interpolated(copied(build, 'a + b'))?.text);
		Assert.equals(Interpolation, build.interpolated(copied(build, 'g'))?.kind);
		Assert.isNull(build.interpolated(sure(build.typeRef('Int'))), 'a type reference is no expression');
	}

	/** A grant of private access names its type; a part that is no type reference, or no path, fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-ACCESS-TYPE-KIND')
	public function testAPrivateAccessGrantNamesItsType(): Void {
		final build: Constructs = constructs();
		Assert.equals('@:access(a.Src)', build.privateAccess(sure(build.typeRef('a.Src')))?.text);
		Assert.equals('@:access(Src)', build.privateAccess(sure(build.typeRef('Src')))?.text);
		Assert.equals(Annotation, build.privateAccess(sure(build.typeRef('Src')))?.kind);
		Assert.isNull(build.privateAccess(copied(build, 'a.Src')), 'an expression is no type reference');
		Assert.isNull(build.privateAccess(sure(build.typeRef('Map<String, Int>'))), 'a generic type is no path');
	}

	/** A first parameter goes ahead of the old first with the separator, or alone into an empty list; a part of the wrong kind fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-PARAMETER-AHEAD-SEPARATOR')
	public function testAFirstParameterGoesAheadOfTheOthersOrAlone(): Void {
		final build: Constructs = constructs();
		final ahead: Null<FixEdit> = build.withParameter(3, -1, 'g', sure(build.typeRef('Src')));
		Assert.equals('g: Src, ', ahead?.text);
		Assert.equals(3, ahead?.span.from);
		Assert.equals(3, ahead?.span.to);
		final alone: Null<FixEdit> = build.withParameter(null, 7, 'g', sure(build.typeRef('Src')));
		Assert.equals('g: Src', alone?.text);
		Assert.equals(7, alone?.span.from);
		Assert.isNull(build.withParameter(null, -1, 'g', sure(build.typeRef('Src'))), 'no list to put it in');
		Assert.isNull(build.withParameter(3, -1, 'g', copied(build, 'Src')), 'an expression is no type reference');
		Assert.isNull(build.withParameter(3, -1, 'a, b', sure(build.typeRef('Src'))), 'a name that is no identifier');
	}

	/** A conditional's opening stands ahead of a body left in place, statement or expression; a condition that is no expression fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-CONDITIONAL-OPENING-CUT')
	public function testAConditionalOpensUpToItsBody(): Void {
		final build: Constructs = constructs();
		Assert.equals('if (c) ', build.conditionalOpening(copied(build, 'c')));
		Assert.equals('if (a || b.c != null) ', build.conditionalOpening(copied(build, 'a || b.c != null')));
		Assert.isNull(build.conditionalOpening(sure(build.typeRef('Map<String, Int>'))), 'a type reference is no condition');
	}

	/** A call frame opens on its callee and separates two arguments; a callee that is no expression fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-CALL-FRAME-SEPARATOR')
	public function testACallFrameOpensOnItsCalleeAndSeparatesItsArguments(): Void {
		final build: Constructs = constructs();
		final helper: Null<CallFrame> = build.callFrame(copied(build, 'H.m'));
		Assert.equals('H.m(', helper?.opening);
		Assert.equals(', ', helper?.separator);
		Assert.equals('m(', build.callFrame(copied(build, 'm'))?.opening);
		Assert.equals('(a + b)(', build.callFrame(copied(build, 'a + b'))?.opening);
		Assert.isNull(build.callFrame(sure(build.typeRef('Int'))), 'a type reference is no callee');
	}

	/** A null test, a short-circuit join and a choice group an operand only where it would regroup bare. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-LOGICAL-JUNCTION')
	public function testANullTestAJoinAndAChoiceGroupAnOperandOnlyWhereItWouldRegroup(): Void {
		final build: Constructs = constructs();
		Assert.equals('a != null', build.nullTest(copied(build, 'a'), false)?.text);
		Assert.equals('a.b == null', build.nullTest(copied(build, 'a.b'), true)?.text);
		Assert.equals('(a || b) == null', build.nullTest(copied(build, 'a || b'), true)?.text);
		Assert.equals('p && q', build.logical(Conjunction, copied(build, 'p'), copied(build, 'q'))?.text);
		Assert.equals('p || q', build.logical(Disjunction, copied(build, 'p'), copied(build, 'q'))?.text);
		Assert.equals('(p || q) && r', build.logical(Conjunction, copied(build, 'p || q'), copied(build, 'r'))?.text);
		Assert.equals('p || q && r', build.logical(Disjunction, copied(build, 'p'), copied(build, 'q && r'))?.text);
		Assert.equals('c ? a : b', build.choice(copied(build, 'c'), copied(build, 'a'), copied(build, 'b'))?.text);
		Assert.equals('(c ? d : e) ? a : b', build.choice(copied(build, 'c ? d : e'), copied(build, 'a'), copied(build, 'b'))?.text);
		Assert.isNull(build.logical(Conjunction, sure(build.typeRef('Int')), copied(build, 'q')), 'a type reference is no expression');
	}

	/** An equality test is built of its operands, either sign, and groups an operand only where it would regroup bare. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-EQUALITY-SIGN')
	public function testAnEqualityTestIsBuiltOfItsOperands(): Void {
		final build: Constructs = constructs();
		Assert.equals('v == 0', build.equality(copied(build, 'v'), sure(build.integer(0)), true)?.text);
		Assert.equals('v != 0', build.equality(copied(build, 'v'), sure(build.integer(0)), false)?.text);
		Assert.equals('(a || b) == c', build.equality(copied(build, 'a || b'), copied(build, 'c'), true)?.text);
		Assert.isNull(build.equality(sure(build.typeRef('Int')), copied(build, 'c'), true), 'a type reference is no expression');
	}

	/** An if with an else takes a second branch, an else-if chain when that is an if, and refuses a body an else would not follow. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-ALTERNATIVE-DANGLING')
	public function testAnAlternativeHoldsBothBranches(): Void {
		final build: Constructs = constructs();
		final c: Built = copied(build, 'c');
		final first: Built = statement(build, 'f();');
		final second: Built = statement(build, 'g();');
		final chained: Null<Built> = build.conditional(copied(build, 'd'), second);
		Assert.equals('if (c) f(); else g();', spaced(build.alternative(c, first, second)?.text));
		Assert.equals('if (c) f(); else if (d) g();', spaced(build.alternative(c, first, sure(chained))?.text));
		Assert.isNull(build.alternative(c, sure(chained), first), 'an else after an if with none would bind to it');
		Assert.isNull(
			build.alternative(c, statement(build, 'while (d) if (x) y();'), first),
			'an else after a loop ending in such an if would bind to it'
		);
		Assert.isNull(build.alternative(c, statement(build, 'for (i in 0...n) if (x) y();'), first), 'a for loop ends in one too');
		final closed: Built = statement(build, 'if (x) y(); else z();');
		Assert.equals('if (c) if (x) y(); else z(); else f();', spaced(build.alternative(c, closed, first)?.text));
	}

	/** A capture binds the name to what its pattern matches; a name that is no binder is refused. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-CAPTURE-ASSIGN')
	public function testACaptureBindsANameToItsPattern(): Void {
		final build: Constructs = constructs();
		Assert.equals('type = Kind.Purchases', build.capture('type', copied(build, 'Kind.Purchases'))?.text);
		Assert.equals('s = \'x\'', build.capture('s', copied(build, '\'x\''))?.text);
		Assert.isNull(build.capture('a.b', copied(build, '1')), 'a dotted path binds nothing');
		Assert.isNull(build.capture('t', sure(build.typeRef('Int'))), 'a type reference is no pattern');
	}

	/** An integer literal, a negative one the negation of its magnitude. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-INTEGER-SIGN')
	public function testAnIntegerLiteralIsBuiltSigned(): Void {
		final build: Constructs = constructs();
		Assert.equals('0', build.integer(0)?.text);
		Assert.equals('42', build.integer(42)?.text);
		Assert.equals('-3', build.integer(-3)?.text);
		Assert.equals(Expression, build.integer(7)?.kind);
	}

	/** The token a list separates its items with is the grammar's own, read back from a list it builds. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-LIST-SEPARATOR')
	public function testAListSeparatesItsItemsWithTheGrammarsOwnToken(): Void {
		Assert.equals(',', constructs().listSeparator());
	}

	/** An annotation is its name with its arguments in order, or its name alone; a grammar refusing declarations builds none. */
	@:pin('control')
	@:killer('M-NODES-ANNOTATION-BARE')
	public function testAnAnnotationIsItsNameWithItsArguments(): Void {
		final build: Constructs = constructs();
		final strict: Built = sure(build.reference('Strict'));
		Assert.equals('@:nullSafety(Strict)', build.annotation('@:nullSafety', [strict])?.text);
		Assert.equals('@:keep', build.annotation('@:keep', [])?.text);
		Assert.equals(Annotation, build.annotation('@:keep', [])?.kind);
		Assert.isNull(build.annotation('@:nullSafety', [sure(build.typeRef('Strict'))]), 'a type reference is no argument');
		Assert.isNull(build.annotation('@:a @:b', []), 'a name that spells two annotations');
		Assert.isNull(refusing().annotation('@:keep', []), 'a grammar refusing declarations');
	}

	/** A structure field is a name with its type, marked when a value may lack it; copied text with its annotations is one. */
	@:pin('control')
	@:killer('M-DECLNODES-FIELD-OPTIONAL')
	public function testAStructureFieldIsANameWithItsType(): Void {
		final build: Constructs = constructs();
		final int: Built = sure(build.typeRef('Int'));
		Assert.equals('x:Int', build.structureField('x', int, false)?.text);
		Assert.equals('?x:Int', build.structureField('x', int, true)?.text);
		Assert.equals(StructureField, build.structureField('x', int, false)?.kind);
		final annotated: String = '@:optional var x:Int;';
		Assert.equals(StructureField, build.copied(annotated, new Span(0, annotated.length), StructureField)?.kind);
		final two: String = 'x:Int, y:Int';
		Assert.isNull(build.copied(two, new Span(0, two.length), StructureField), 'two fields');
		Assert.isNull(build.structureField('x', copied(build, 'Int'), false), 'an expression is no type reference');
		Assert.isNull(build.structureField('x:Int, y', int, false), 'a name that spells two fields');
		Assert.isNull(refusing().structureField('x', int, false), 'a grammar refusing declarations');
	}

	/** A declared type carries its annotations, its seal and its heritage ahead of the members of its kind. */
	@:pin('control')
	@:killer('M-DECLNODES-SEALED-AS-CLASS')
	@:killer('M-CONSTRUCTS-DECLTYPE-ANNOTATION-KIND')
	@:killer('M-DECLNODES-WRAPPER-TO-AS-FROM')
	public function testADeclaredTypeCarriesItsHeader(): Void {
		final build: Constructs = constructs();
		final strict: Built = sure(build.annotation('@:nullSafety', [sure(build.reference('Strict'))]));
		final base: Built = sure(build.typeRef('Base'));
		final contract: Built = sure(build.typeRef('IContract'));
		final field: Built = members(build, '\tpublic var id:Int = 0;');
		Assert.equals(
			'@:nullSafety(Strict)\nfinal class A extends Base implements IContract {\n\t\n\tpublic var id:Int = 0;\n\n}',
			build.declaredType({
				kind: ClassType,
				name: 'A',
				annotations: [strict],
				sealed: true,
				heritage: [{ relation: Extends, type: base }, { relation: Implements, type: contract }]
			}, [field])?.text
		);
		final int: Built = sure(build.typeRef('Int'));
		final text: Built = sure(build.typeRef('String'));
		Assert.equals(
			'abstract Id(Int) from Int to String {\n\t\n\tpublic var id:Int = 0;\n\n}',
			build.declaredType({
				kind: WrapperType(int, [int], [text]),
				name: 'Id',
				annotations: [],
				sealed: false,
				heritage: []
			}, [field])?.text
		);
		final cases: Array<Built> = ['A;', 'B(x:Int);'].map(source -> sure(build.copied(source, new Span(0, source.length), Case)));
		Assert.equals(
			'enum E {\n\t\nA;\n\nB(x:Int);\n\n}',
			build.declaredType({
				kind: EnumType,
				name: 'E',
				annotations: [],
				sealed: false,
				heritage: []
			}, cases)?.text
		);
		Assert.equals(
			'interface I {\n\t\n}',
			build.declaredType({
				kind: InterfaceType,
				name: 'I',
				annotations: [],
				sealed: false,
				heritage: []
			}, [])?.text
		);
		final keep: String = '@:keep';
		final modifiers: Built = sure(build.copied(keep, new Span(0, keep.length), ModifierSet));
		Assert.isNull(
			build.declaredType({
				kind: ClassType,
				name: 'A',
				annotations: [modifiers],
				sealed: false,
				heritage: []
			}, [field]),
			'a modifier set is no annotation'
		);
		Assert.isNull(
			build.declaredType({
				kind: EnumType,
				name: 'E',
				annotations: [],
				sealed: true,
				heritage: []
			}, cases),
			'a sealed enumeration'
		);
		Assert.isNull(
			build.declaredType({
				kind: EnumType,
				name: 'E',
				annotations: [],
				sealed: false,
				heritage: []
			}, [field]),
			'a member is no case'
		);
		Assert.isNull(
			build.declaredType({
				kind: EnumType,
				name: 'E',
				annotations: [],
				sealed: false,
				heritage: [{ relation: Extends, type: base }]
			}, cases),
			'an enumeration with heritage'
		);
		Assert.isNull(
			build.declaredType({
				kind: InterfaceType,
				name: 'I',
				annotations: [],
				sealed: true,
				heritage: []
			}, []),
			'a sealed interface'
		);
		Assert.isNull(
			build.declaredType({
				kind: WrapperType(int, [], []),
				name: 'Id',
				annotations: [],
				sealed: false,
				heritage: [{ relation: Extends, type: base }]
			}, [field]),
			'a wrapper with heritage'
		);
		Assert.isNull(
			build.declaredType({
				kind: WrapperType(int, [], []),
				name: 'Id',
				annotations: [],
				sealed: true,
				heritage: []
			}, [field]),
			'a sealed wrapper'
		);
		Assert.isNull(
			build.declaredType({
				kind: ClassType,
				name: 'A<T>',
				annotations: [],
				sealed: false,
				heritage: []
			}, [field]),
			'a name that is no identifier'
		);
		Assert.isNull(
			refusing().declaredType({
				kind: ClassType,
				name: 'A',
				annotations: [],
				sealed: false,
				heritage: []
			}, [field]),
			'a grammar refusing declarations'
		);
	}

	/** An alias extends its structures ahead of its fields, and states every field as a declaration once one is. */
	@:pin('control')
	@:killer('M-DECLNODES-ALIAS-EXTENSION-DROPPED')
	@:killer('M-DECLNODES-ALIAS-SHORT-KEPT')
	@:killer('M-CONSTRUCTS-ALIAS-SEAL-IGNORED')
	public function testAnAliasExtendsItsStructuresAheadOfItsFields(): Void {
		final build: Constructs = constructs();
		final int: Built = sure(build.typeRef('Int'));
		final short: Built = sure(build.structureField('a', int, false));
		final optional: Built = sure(build.structureField('b', int, true));
		final declared: String = 'var c:Int;';
		final variable: Built = sure(build.copied(declared, new Span(0, declared.length), StructureField));
		final extension: Array<Inherited> = [{ relation: Extends, type: sure(build.typeRef('Base')) }];
		Assert.equals(
			'typedef T = {\n\n\t> Base,\n\ta:Int,\n\t?b:Int\n}',
			build.declaredType({
				kind: AliasType,
				name: 'T',
				annotations: [],
				sealed: false,
				heritage: extension
			}, [short, optional])?.text
		);
		Assert.equals(
			'typedef T = {\n\n\t@:optional\n\tvar b:Int;\n\tvar c:Int;\n}',
			build.declaredType({
				kind: AliasType,
				name: 'T',
				annotations: [],
				sealed: false,
				heritage: []
			}, [optional, variable])?.text
		);
		final annotatedSource: String = '@:native("y") var a:Int;';
		final annotated: Built = sure(build.copied(annotatedSource, new Span(0, annotatedSource.length), StructureField));
		Assert.equals(
			'typedef T = {\n\n\t@:native("y")\n\tvar a:Int;\n\tvar c:Int;\n}',
			build.declaredType({
				kind: AliasType,
				name: 'T',
				annotations: [],
				sealed: false,
				heritage: []
			}, [annotated, variable])?.text
		);
		Assert.isNull(
			build.declaredType({
				kind: AliasType,
				name: 'T',
				annotations: [],
				sealed: false,
				heritage: [{ relation: Implements, type: int }]
			}, [short]),
			'an alias implementing a contract'
		);
		Assert.isNull(
			build.declaredType({
				kind: AliasType,
				name: 'T',
				annotations: [],
				sealed: true,
				heritage: []
			}, [optional]),
			'a sealed alias'
		);
		Assert.isNull(
			build.declaredType({
				kind: AliasType,
				name: 'T',
				annotations: [],
				sealed: false,
				heritage: []
			}, [members(build, 'var c:Int;')]),
			'a member is no structure field'
		);
	}

	/** A module states its package, its imports and its documented declarations apart, and a doc may not close itself. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-MODULE-PARTS-UNCOUNTED')
	public function testAModuleHoldsItsPackageImportsAndDeclarations(): Void {
		final build: Constructs = constructs();
		final field: Built = members(build, '\tpublic var id:Int = 0;');
		final type: Built = sure(build.typeDeclaration(ClassType, 'A', [field]));
		final imports: Array<Built> = [sure(build.importOf('a.B')), sure(build.importOf('a.C'))];
		final written: String = 'class A {\n\t\n\tpublic var id:Int = 0;\n\n}';
		Assert.equals(
			'package p.q;\n\nimport a.B;\nimport a.C;\n\n/**\n * The type.\n */\n$written\n',
			build.module('p.q', imports, 'The type.', [type])?.text
		);
		Assert.equals('$written\n\n$written\n', build.module('', [], null, [type, type])?.text);
		Assert.equals(Module, build.module('', [], null, [type])?.kind);
		Assert.isNull(build.module('p', [], 'a */ class B {} /*', [type]), 'a doc that closes itself');
		Assert.isNull(build.module('p', [], null, []), 'a module declaring no type');
		Assert.isNull(build.module('p', [field], null, [type]), 'a member is no import');
		Assert.isNull(build.module('p q', [], null, [type]), 'a package that is no dotted name');
		Assert.isNull(refusing().module('p', [], null, [type]), 'a grammar refusing declarations');
	}

	@:pin('control')
	@:killer('M-DECLNODES-FIELD-LEADING-COMMENT-REFUSED')
	@:killer('M-DECLNODES-FIELD-SEPARATOR-REFUSED')
	@:killer('M-DECLNODES-FIELD-TRAILING-COMMENT-KEPT')
	@:killer('M-DECLNODES-FIELD-EDGE-LAYOUT-KEPT')
	public function testACopiedStructureFieldTakesItsOpeningCommentsAndOneSeparator(): Void {
		final build: Constructs = constructs();
		for (source in [
			'/** d */ final x: Int',
			'/** d */ @:optional var x: Int',
			'/** e */ ?c: Int',
			'// d\nx: Int',
			'?c: Int,',
			'/** d */ var x: Int;',
			'/** d */ ?c: Int,'
		]) {
			Assert.equals(StructureField, build.copied(source, new Span(0, source.length), StructureField)?.kind, source);
			Assert.equals(source, build.copied(source, new Span(0, source.length), StructureField)?.text, source);
		}
		for (source in [
			'x: Int // c',
			'x: Int, // c',
			' x: Int',
			'x: Int ',
			'a: Int; b: Int',
			'a: Int, b: Int',
			'',
			'/** d */',
			'function f(): Void',
			'x: Int,,'
		]) Assert.isNull(build.copied(source, new Span(0, source.length), StructureField), source);
	}

	@:pin('control')
	@:killer('M-DECLNODES-FIELD-ANNOTATED-SHORT-KEPT')
	@:killer('M-DECLNODES-FIELD-INITIALIZED-KEPT')
	@:killer('M-DECLNODES-FIELD-MODIFIED-KEPT')
	public function testAStructureRefusesAFieldTheCompilerRefusesInIt(): Void {
		final build: Constructs = constructs();
		for (source in [
			'final x: Int = 3',
			'var x: Int = 3',
			'@:optional x: Int',
			'@:native("y") ?x: Int',
			'public var x: Int',
			'x: Int = 3'
		]) Assert.isNull(build.copied(source, new Span(0, source.length), StructureField), source);
		for (source in [
			'var x: Int',
			'@:optional var x: Int',
			'@:native("y") var x: Int;',
			'final x: Int'
		]) Assert.equals(StructureField, build.copied(source, new Span(0, source.length), StructureField)?.kind, source);
	}

	@:pin('control')
	@:killer('M-DECLNODES-ALIAS-FIELD-COMMENTS-DROPPED')
	public function testAnAliasKeepsTheCommentsThatOpenACopiedField(): Void {
		final build: Constructs = constructs();
		final declared: Built = sure(build.copied('var c:Int;', new Span(0, 10), StructureField));
		final restated: String = '/** d */ b: Int';
		final optional: String = '/** e */ ?b: Int';
		final constant: String = '/** d */ final x: Int';
		Assert.equals('typedef T = {\n\n\t/** d */ var b:Int;\n\tvar c:Int;\n}', alias(build, [
			sure(build.copied(restated, new Span(0, restated.length), StructureField)),
			declared
		])?.text);
		Assert.equals('typedef T = {\n\n\t/** e */ @:optional\n\tvar b:Int;\n\tvar c:Int;\n}', alias(build, [
			sure(build.copied(optional, new Span(0, optional.length), StructureField)),
			declared
		])?.text);
		Assert.equals(
			'typedef T = {\n\n\t/** d */ final x:Int;\n}',
			alias(build, [sure(build.copied(constant, new Span(0, constant.length), StructureField))])?.text
		);
	}

	@:pin('control')
	@:killer('M-PARSEBACK-ROOTS-ANNOTATED')
	public function testACopiedCaseKeepsItsAnnotation(): Void {
		final source: String = '@:native("y") A;';
		Assert.equals(Case, constructs().copied(source, new Span(0, source.length), Case)?.kind);
	}

	/**
	 * A list match binds each element of an exact-length list to its name; a
	 * binder that is no fresh name, or a part that is no expression, fails.
	 */
	@:pin('control')
	@:killer('M-CONSTRUCTS-LIST-MATCH-WILDCARD-BINDER')
	public function testAListMatchBindsEachElementOfAnExactLength(): Void {
		final build: Constructs = constructs();
		final no: Built = sure(build.boolean(false));
		Assert.equals(
			'switch a.b {\n\tcase [only]:\n\t\tonly.x && only.y;\n\tcase _: false;\n}',
			build.listMatch(copied(build, 'a.b'), ['only'], copied(build, 'only.x && only.y'), no)?.text
		);
		Assert.equals(
			'switch a {\n\tcase [first, second]: first < second;\n\tcase _: false;\n}',
			build.listMatch(copied(build, 'a'), ['first', 'second'], copied(build, 'first < second'), no)?.text
		);
		Assert.equals(Expression, build.listMatch(copied(build, 'a'), ['only'], copied(build, 'only'), no)?.kind);
		Assert.isNull(build.listMatch(copied(build, 'a'), ['_'], copied(build, 'p'), no), 'the wildcard binds nothing');
		Assert.isNull(build.listMatch(copied(build, 'a'), ['x', 'x'], copied(build, 'x'), no), 'one name binds one element');
		Assert.isNull(build.listMatch(copied(build, 'a'), [], copied(build, 'p'), no), 'an empty list has no element to bind');
		Assert.isNull(build.listMatch(copied(build, 'a'), ['a b'], copied(build, 'p'), no), 'a binder is a name');
		Assert.isNull(
			build.listMatch(sure(build.typeRef('Int')), ['only'], copied(build, 'only'), no), 'a type reference is no expression'
		);
	}

	/**
	 * A copied case keeps the comments that open or close it, and a run of cases holds several with the comments and
	 * annotations among them; a case is one case, and a run ends on a case.
	 */
	@:pin('control')
	@:killer('M-PARSEBACK-CASE-OPENING-COMMENT-REFUSED')
	@:killer('M-PARSEBACK-CASE-COMMENT-REFUSED')
	@:killer('M-PARSEBACK-CASES-ONE-ONLY')
	public function testACopiedCaseKeepsItsCommentsAndARunHoldsSeveral(): Void {
		final build: Constructs = constructs();
		for (source in ['/** d */\nC;', '// c\nC;', 'A; // t', '@:m /* c */ B(x:Int);']) {
			Assert.equals(Case, build.copied(source, new Span(0, source.length), Case)?.kind, source);
			Assert.equals(Cases, build.copied(source, new Span(0, source.length), Cases)?.kind, source);
		}
		for (source in ['A; B;', 'B;\n\n/** d */\nC(x:Int);', '@:m A;\n// c\nB; // t']) {
			Assert.isNull(build.copied(source, new Span(0, source.length), Case), source);
			Assert.equals(source, build.copied(source, new Span(0, source.length), Cases)?.text, source);
		}
		for (source in ['', '/** d */', 'A; @:m', 'A', 'A; }\nclass X {', 'var x: Int;']) {
			Assert.isNull(build.copied(source, new Span(0, source.length), Case), source);
			Assert.isNull(build.copied(source, new Span(0, source.length), Cases), source);
		}
	}

	/** A fragment is held in the grammar's parentheses exactly as written; what is no expression, or is refused, gets none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-PARENTHESIZED-VERBATIM')
	public function testAFragmentIsHeldInParenthesesAsWritten(): Void {
		final build: Constructs = constructs();
		Assert.equals('(a  +b)', build.parenthesized(copied(build, 'a  +b'))?.text);
		Assert.equals('(f(x) & 3)', build.parenthesized(copied(build, 'f(x) & 3'))?.text);
		Assert.equals(Expression, build.parenthesized(copied(build, 'a'))?.kind);
		Assert.isNull(build.parenthesized(sure(build.typeRef('Int'))), 'a type reference is no expression');
		Assert.isNull(refusingFragments().parenthesized(copied(build, 'a')), 'a grammar that holds no fragment');
	}

	/** A null-safe access loses only its guard: the operator becomes the plain one, the receiver and the member stay as written. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-PLAIN-ACCESS-KIND')
	public function testANullSafeAccessBecomesAPlainOne(): Void {
		final build: Constructs = constructs();
		final source: String = 'class C { function f() { g( a )?.b; } }';
		final edit: Null<FixEdit> = build.plainAccess(nodeOf(source, 'SafeFieldAccess'));
		Assert.equals('class C { function f() { g( a ).b; } }', edit == null ? null : apply(source, edit));
		Assert.isNull(build.plainAccess(nodeOf('class C { function f() { a.b; } }', 'FieldAccess')), 'an access that is plain already');
		Assert.isNull(refusingFragments().plainAccess(nodeOf(source, 'SafeFieldAccess')), 'a grammar that writes no plain access');
	}

	/** A variable is declared of a type as the type was written; a part that is no type, or is refused, gets no declaration. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-VARIABLE-TYPE-HEAD')
	public function testAVariableIsDeclaredOfATypeAsWritten(): Void {
		final build: Constructs = constructs();
		final source: String = 'var m = new Map();';
		final edit: Null<FixEdit> = build.withVariableType(5, sure(build.typeRef('Map<String,Int>')));
		Assert.equals('var m:Map<String,Int> = new Map();', edit == null ? null : apply(source, edit));
		Assert.equals(5, edit?.span.to);
		Assert.equals(':Int -> Void', build.withVariableType(0, sure(build.typeRef('Int -> Void')))?.text);
		Assert.isNull(build.withVariableType(5, copied(build, 'a')), 'an expression is no type');
		Assert.isNull(refusingFragments().withVariableType(5, sure(build.typeRef('Int'))), 'a grammar that declares no type');
	}

	/** A type argument goes ahead of the ones already written, as written; a part that is no type, or is refused, gets none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-TYPE-ARGUMENT-SEPARATOR')
	public function testATypeArgumentGoesFirstInItsList(): Void {
		final build: Constructs = constructs();
		final source: String = 'IntMap<Array<Int>>';
		final edit: Null<FixEdit> = build.withTypeArgument(6, sure(build.typeRef('Map<String,Int>')));
		Assert.equals('IntMap<Map<String,Int>, Array<Int>>', edit == null ? null : apply(source, edit));
		Assert.equals(7, edit?.span.to);
		Assert.isNull(build.withTypeArgument(6, copied(build, 'a')), 'an expression is no type');
		Assert.isNull(refusingFragments().withTypeArgument(6, sure(build.typeRef('Int'))), 'a grammar that writes no argument');
	}

	@:pin('control')
	@:killer('M-CONSTRUCTS-PARAMETER-TYPE-SLOT')
	public function testAParameterIsDeclaredOfATypeAsWritten(): Void {
		final build: Constructs = constructs();
		final source: String = 'function f(a, b) {}';
		final edit: Null<FixEdit> = build.withParameterType(12, sure(build.typeRef('Map<String,Int>')));
		Assert.equals('function f(a:Map<String,Int>, b) {}', edit == null ? null : apply(source, edit));
		Assert.equals(12, edit?.span.to);
		Assert.equals(':Int -> Void', build.withParameterType(0, sure(build.typeRef('Int -> Void')))?.text);
		Assert.isNull(build.withParameterType(12, copied(build, 'a')), 'an expression is no type');
		Assert.isNull(refusingFragments().withParameterType(12, sure(build.typeRef('Int'))), 'a grammar that declares no type');
	}

	@:pin('control')
	@:killer('M-CONSTRUCTS-RETURN-TYPE-SLOT')
	public function testAFunctionIsDeclaredToReturnATypeAsWritten(): Void {
		final build: Constructs = constructs();
		final source: String = 'function f(a) {}';
		final edit: Null<FixEdit> = build.withReturnType(13, sure(build.typeRef('Void')));
		Assert.equals('function f(a):Void {}', edit == null ? null : apply(source, edit));
		Assert.equals(13, edit?.span.to);
		Assert.equals(':Map<String,Int>', build.withReturnType(0, sure(build.typeRef('Map<String,Int>')))?.text);
		Assert.isNull(build.withReturnType(13, copied(build, 'a')), 'an expression is no type');
		Assert.isNull(refusingFragments().withReturnType(13, sure(build.typeRef('Void'))), 'a grammar that declares no result');
	}

	/** An instance of a generic type comes with the type arguments its type is written with, never without them. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-INSTANTIATION-TYPE-ARGUMENTS')
	public function testAGenericInstanceKeepsItsTypeArguments(): Void {
		final build: Constructs = constructs();
		Assert.equals('new Map<String, Int>()', build.instantiation(sure(build.typeRef('Map<String, Int>')), [])?.text);
		final set: Built = sure(build.appliedType(sure(build.typeRef('pkg.Set')), [sure(build.typeRef('String'))]));
		Assert.equals('new pkg.Set<String>(a)', build.instantiation(set, [copied(build, 'a')])?.text);
	}

	/** A type applied to its arguments is the type written with them in order, a type reference itself. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-APPLIED-TYPE-ARGUMENTS')
	public function testATypeIsAppliedToItsArguments(): Void {
		final build: Constructs = constructs();
		final string: Built = sure(build.typeRef('String'));
		final applied: Null<Built> = build.appliedType(sure(build.typeRef('ev.EventType')), [sure(build.typeRef('ModalEvent'))]);
		Assert.equals('ev.EventType<ModalEvent>', applied?.text);
		Assert.equals(TypeExpr, applied?.kind);
		Assert.equals('Map<String, Int>', build.appliedType(sure(build.typeRef('Map')), [string, sure(build.typeRef('Int'))])?.text);
		Assert.isNull(build.appliedType(sure(build.typeRef('Map<String, Int>')), [string]), 'a type already applied');
		Assert.isNull(build.appliedType(copied(build, 'Set'), [string]), 'an expression is no type');
		Assert.isNull(build.appliedType(sure(build.typeRef('Set')), [copied(build, 'a')]), 'an expression is no type argument');
		Assert.isNull(refusingFragments().appliedType(sure(build.typeRef('Set')), [string]), 'a grammar that applies no type');
	}

	/** A type applied to no argument is no applied type: the bare type is already its own reference. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-APPLIED-TYPE-EMPTY')
	public function testATypeIsAppliedToAtLeastOneArgument(): Void {
		final build: Constructs = constructs();
		Assert.isNull(build.appliedType(sure(build.typeRef('Set')), []));
	}

	/** An operand is cast without a check exactly as written; what is no expression, or is refused, gets none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-UNCHECKED-CAST-VERBATIM')
	public function testAnOperandIsCastAsWritten(): Void {
		final build: Constructs = constructs();
		Assert.equals('cast a  +b', build.uncheckedCast(copied(build, 'a  +b'))?.text);
		Assert.equals('cast f(x)', build.uncheckedCast(copied(build, 'f(x)'))?.text);
		Assert.equals(Expression, build.uncheckedCast(copied(build, 'a'))?.kind);
		Assert.isNull(build.uncheckedCast(sure(build.typeRef('Int'))), 'a type reference is no expression');
		Assert.isNull(refusingFragments().uncheckedCast(copied(build, 'a')), 'a grammar that casts nothing');
	}

	/** A catch head binds a name to the type it catches, as the clause states it; a part that is no type or a name that is none fails. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-CATCH-HEAD-TYPE-KIND')
	public function testACatchHeadBindsANameToItsType(): Void {
		final build: Constructs = constructs();
		Assert.equals('(e:Exception)', build.catchHead('e', sure(build.typeRef('Exception')))?.text);
		Assert.equals('(exception:haxe.Exception)', build.catchHead('exception', sure(build.typeRef('haxe.Exception')))?.text);
		Assert.equals(CatchHead, build.catchHead('e', sure(build.typeRef('Exception')))?.kind);
		Assert.isNull(build.catchHead('e', copied(build, 'Exception')), 'an expression is no type reference');
		Assert.isNull(build.catchHead('a, b', sure(build.typeRef('Exception'))), 'a name that is no identifier');
		Assert.isNull(refusingFragments().catchHead('e', sure(build.typeRef('Exception'))), 'a grammar that states no catch head');
	}

	/** A variable gets an initial value as written, led in with the gap the grammar leaves; a type, or a refusing grammar, gets none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-INITIAL-VALUE-GAP')
	public function testAVariableIsGivenAnInitialValueAsWritten(): Void {
		final build: Constructs = constructs();
		final source: String = 'var a:Int;';
		final edit: Null<FixEdit> = build.withInitialValue(9, copied(build, 'f( x )'));
		Assert.equals('var a:Int = f( x );', edit == null ? null : apply(source, edit));
		Assert.equals(9, edit?.span.to);
		Assert.isNull(build.withInitialValue(9, sure(build.typeRef('Int'))), 'a type is no value');
		Assert.isNull(refusingFragments().withInitialValue(9, copied(build, '1')), 'a grammar that gives no initial value');
	}

	/** A parameter gets a default value as written, after its type; a type, or a refusing grammar, gets none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-DEFAULT-VALUE-PARAMETER')
	public function testAParameterIsGivenADefaultValueAsWritten(): Void {
		final build: Constructs = constructs();
		final source: String = 'function f(a:Int, b) {}';
		final edit: Null<FixEdit> = build.withDefaultValue(16, copied(build, "'x'"));
		Assert.equals("function f(a:Int = 'x', b) {}", edit == null ? null : apply(source, edit));
		Assert.equals(16, edit?.span.to);
		Assert.isNull(build.withDefaultValue(16, sure(build.typeRef('Int'))), 'a type is no value');
		Assert.isNull(refusingFragments().withDefaultValue(16, copied(build, '1')), 'a grammar that gives no default value');
	}

	/** An assignment is marked to write past the set-accessor, the mark and its gap ahead of it; a refusing grammar marks none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-BYPASS-ACCESSOR-GAP')
	public function testAnAssignmentIsMarkedToBypassTheAccessor(): Void {
		final build: Constructs = constructs();
		final source: String = 'x = 1;';
		final edit: Null<FixEdit> = build.bypassingAccessor(0);
		Assert.equals('@:bypassAccessor x = 1;', edit == null ? null : apply(source, edit));
		Assert.equals(0, edit?.span.to);
		Assert.isNull(refusingFragments().bypassingAccessor(0), 'a grammar that marks no such write');
	}

	/** A declaration head becomes what assigns its value to the target, the value kept; a type, or a refusing grammar, gets none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-ASSIGNMENT-HEAD-VALUE')
	public function testADeclarationHeadBecomesAnAssignment(): Void {
		final build: Constructs = constructs();
		final source: String = 'var i:Int = n + 1;';
		final head: Span = new Span(0, 12);
		final edit: Null<FixEdit> = build.assigningTo(copied(build, 'i'), head);
		Assert.equals('i = n + 1;', edit == null ? null : apply(source, edit));
		Assert.equals('this.i = ', build.assigningTo(copied(build, 'this.i'), head)?.text);
		Assert.isNull(build.assigningTo(sure(build.typeRef('Int')), head), 'a type is no target');
		Assert.isNull(refusingFragments().assigningTo(copied(build, 'i'), head), 'a grammar that assigns nothing');
	}

	/** A member of the running instance is reached through the grammar's reference to it; a refusing grammar reaches none. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-SELF-MEMBER-NAME')
	public function testAMemberIsReachedThroughTheInstance(): Void {
		final build: Constructs = constructs();
		Assert.equals('this.width', build.selfMember('width')?.text);
		Assert.equals(Expression, build.selfMember('width')?.kind);
		Assert.isNull(new RefusingConstructs(build, [], ['width']).selfMember('width'), 'a grammar that reaches no such member');
	}

	/**
	 * A field goes last in a structure type, stated the way its fields are, and in a structure value, each laid and separated
	 * as the fields already there; what is no such structure, or no type, gets none.
	 */
	@:pin('control')
	@:killer('M-CONSTRUCTS-STRUCTURE-FIELDS-STYLE', 'M-LISTLAYOUT-APPENDED-SEPARATOR', 'M-CONSTRUCTS-FIELD-VALUES-COUNT')
	public function testAFieldGoesLastInAStructureAsItsFieldsAre(): Void {
		final build: Constructs = constructs();
		final int: Built = sure(build.typeRef('Int'));
		final declared: String = 'typedef R = { var a: Int; var b: String; }\n';
		final added: Null<FixEdit> = build.withStructureFields(declared, nodeOf(declared, 'Anon'), [{ name: 'c', type: int }]);
		Assert.equals('typedef R = { var a: Int; var b: String; var c:Int; }\n', added == null ? null : apply(declared, added));
		final short: String = 'typedef S = {\n\ta:Int,\n\tb:Int\n}\n';
		final two: Null<FixEdit> = build.withStructureFields(
			short, nodeOf(short, 'Anon'), [{ name: 'c', type: int }, { name: 'd', type: int }]
		);
		Assert.equals('typedef S = {\n\ta:Int,\n\tb:Int,\n\tc:Int,\n\td:Int\n}\n', two == null ? null : apply(short, two));
		final literal: String = 'class A {\n\tstatic function f() {\n\t\treturn {a: 1, b: 2};\n\t}\n}\n';
		final valued: Null<FixEdit> = build.withFieldValues(
			literal, nodeOf(literal, 'ObjectLit'),
			[{ name: 'c', value: copied(build, 'x.c') }]
		);
		Assert.equals(
			'class A {\n\tstatic function f() {\n\t\treturn {a: 1, b: 2, c: x.c};\n\t}\n}\n', valued == null ? null : apply(literal, valued)
		);
		Assert.isNull(build.withFieldValues(literal, nodeOf(literal, 'ReturnStmt'), [{ name: 'c', value: copied(build, '3') }]));
		Assert.isNull(build.withStructureFields(declared, nodeOf(declared, 'Anon'), [{ name: 'c', type: copied(build, 'a') }]));
		Assert.isNull(refusing().withStructureFields(declared, nodeOf(declared, 'Anon'), [{ name: 'c', type: int }]));
	}

	/**
	 * A field added to a structure laid one field to a line, whose last field carries its metadata on a line of its own, goes on
	 * a line of its own after that field: the metadata's own line is no narrower a separator than a field's.
	 */
	@:pin('control')
	@:killer('M-LISTLAYOUT-APPENDED-SEPARATOR')
	public function testAFieldGoesOnItsOwnLineAfterAFieldWithMetadataOnItsOwnLine(): Void {
		final build: Constructs = constructs();
		final declared: String = 'typedef T = {\n\tvar status:Int;\n\t@:optional\n\tvar name:String;\n}\n';
		final added: Null<FixEdit> = build.withStructureFields(
			declared, nodeOf(declared, 'Anon'),
			[{ name: 'counted', type: sure(build.typeRef('Int')) }]
		);
		Assert.equals(
			'typedef T = {\n\tvar status:Int;\n\t@:optional\n\tvar name:String;\n\tvar counted:Int;\n}\n',
			added == null ? null : apply(declared, added)
		);
	}

	/**
	 * The fields of a short structure are restated as declarations by one edit, each ending past its whole type on its own
	 * terminator, the comments among them kept and no separator left; a structure that states a field otherwise is refused.
	 */
	@:pin('control')
	@:killer('M-CONSTRUCTS-DECLARED-FIELD-END')
	@:killer('M-CONSTRUCTS-DECLARED-CONSTANTS', 'M-CONSTRUCTS-DECLARED-SEPARATORS', 'M-CONSTRUCTS-DECLARED-UNPARSED')
	public function testTheFieldsOfAShortStructureAreRestatedAsDeclarations(): Void {
		final build: Constructs = constructs();
		function declared(source: String, constants: Array<String>): Null<String> {
			final edit: Null<FixEdit> = build.withDeclaredFields(source, nodeOf(source, 'Anon'), constants);
			return edit == null ? null : apply(source, edit);
		}
		Assert.equals(
			'typedef A = { final probe: Null<S<R>>; final ?facts: () -> Void; };\n',
			declared('typedef A = { probe: Null<S<R>>, ?facts: () -> Void };\n', ['probe', 'facts'])
		);
		Assert.equals(
			'typedef B = { final f: Int -> (Void); var n: (Int); }\n', declared('typedef B = { f: Int -> (Void), n: (Int) }\n', ['f'])
		);
		Assert.equals(
			'typedef C = {\n\t/** One. */\n\tfinal a: Int; // first\n\tfinal b: { x: Int }; /* why */\n\tfinal c: Int; // last\n}\n',
			declared('typedef C = {\n\t/** One. */\n\ta: Int, // first\n\tb: { x: Int } /* why */,\n\tc: Int // last\n}\n', ['a', 'b', 'c'])
		);
		Assert.equals('typedef P = {final a:Int;final b:Int;}\n', declared('typedef P = {a:Int,b:Int,}\n', ['a', 'b']));
		Assert.isNull(declared('typedef D = { var a: Int; }\n', ['a']), 'a field stated as a declaration already');
		Assert.isNull(declared('typedef M = {\n\ta: Int,\n\tvar b: Int;\n}\n', ['a']), 'a short field beside a declaration');
		Assert.isNull(declared('typedef X = { > Base, a: Int }\n', ['a']), 'a structure extending another');
		final short: String = 'typedef E = { a: Int }\n';
		Assert.isNull(refusing().withDeclaredFields(short, nodeOf(short, 'Anon'), ['a']), 'a grammar that declares no field');
	}

	/**
	 * A switch runs the body of the first arm one of whose patterns matches: a lone subject stands in parentheses and a tuple
	 * bare, and with nothing left to run the wildcard is empty.
	 */
	@:pin('control')
	@:killer('M-CONSTRUCTS-MATCHING-TUPLE-PARENS')
	@:killer('M-CONSTRUCTS-MATCHING-PATTERNLESS-ARM')
	public function testASwitchRunsTheBodyOfTheFirstMatchingArm(): Void {
		final build: Constructs = constructs();
		final x: Built = copied(build, 'x');
		final f: Built = statement(build, 'f();');
		final one: MatchArm = { patterns: [copied(build, '1')], body: f };
		Assert.equals(
			'switch (x) {\n\tcase 1: f();\n\tcase _: g();\n}', build.matching(x, [one], statement(build, 'g();'))?.text, 'one subject'
		);
		Assert.equals('switch (x) {\n\tcase 1: f();\n\tcase _:\n}', build.matching(x, [one], null)?.text, 'an empty wildcard');
		Assert.equals(Statement, build.matching(x, [one], null)?.kind);
		Assert.equals(
			'switch (x) {\n\tcase 1, 2: f();\n\tcase _:\n}',
			build.matching(x, [{ patterns: [copied(build, '1'), copied(build, '2')], body: f }], null)?.text, 'two patterns of one arm'
		);
		final tuple: Built = sure(build.arrayOf([x, copied(build, 'y')]));
		final pair: Built = sure(build.arrayOf([copied(build, '1'), copied(build, '2')]));
		Assert.equals(
			'switch [x, y] {\n\tcase [1, 2]: f();\n\tcase _:\n}', build.matching(tuple, [{ patterns: [pair], body: f }], null)?.text,
			'a tuple'
		);
		Assert.equals(
			'switch (x) { case 1: { f(); g(); } case _: }', spaced(matchingOne(build, statement(build, '{ f(); g(); }'))?.text), 'a block'
		);
		Assert.equals('switch (x) { case 1: f(); g(); case _: }', spaced(matchingOne(build, run(build, 'f(); g();'))?.text), 'a run');
		Assert.isNull(matchingOne(build, x), 'an expression as a body');
		Assert.isNull(build.matching(x, [one], x), 'an expression as the wildcard body');
		Assert.isNull(build.matching(f, [one], null), 'a statement as the subject');
		Assert.isNull(build.matching(x, [{ patterns: [f], body: f }], null), 'a statement as a pattern');
		Assert.isNull(build.matching(x, [{ patterns: [], body: f }], null), 'an arm with no pattern');
		Assert.isNull(build.matching(x, [], f), 'no arm');
	}

	/**
	 * A body copied from before an `else` lacks the terminator its last statement needs in a case, whatever that statement ends
	 * in; one that ends a statement of its own accord gains none.
	 */
	@:pin('control')
	@:killer('M-SWITCH-BARE-BODY-VERBATIM')
	@:killer('M-SWITCH-TERMINATED-BODY-DOUBLED')
	@:killer('M-SWITCH-REGION-BODY-UNTERMINATED')
	@:killer('M-SWITCH-SPLICED-BODY-UNTERMINATED')
	public function testABodyOfASwitchArmIsTerminated(): Void {
		final build: Constructs = constructs();
		final bare: Array<String> = [
			'f()',
			'return 1',
			'return',
			"throw 'b'",
			'y = 4',
			'[1, 2]',
			'var q = 1',
			'final q = 1',
			'f(); g()',
			'if (c) f()',
			'if (c) f(); else g()',
			'for (i in s) f(i)',
			'while (c) f()',
			'try { f(); } catch (e: E) g()',
			'@:m if (c) { f(); } else g()',
			'function h() return 1',
			'#if js f() #else g() #end',
			'if (c) #if js f() #end',
			'if (c) f(); else #if js f() #end',
			'for (i in s) #if js f() #end',
			'while (c) #if js f() #end',
			'try { f(); } catch (e: E) #if js f() #end',
			'f(); static var q = 1',
			'f(); static final q = 1',
			'@:m static var q = 1',
			'#if js throw #end f()',
			'#if js @:privateAccess #end static var q = 1',
			'for (i in s) #if js if (c) #end f()',
			'#if js if (c) #end #if q f() #end',
			'for (i in s) #if js if (c) #end #if q f() #end',
			'#if a if (c) #else if (d) #end f(); else g()',
			'#if a if (c) #else if (d) #end f(); else #if q g() #end',
			'y = #if q 1 #else 2 #end',
			'y = #if q 1 #elseif r 3 #else 2 #end',
			'for (i in s) y = #if q 1 #else 2 #end',
			'if (c) f(); else y = #if q 1 #else 2 #end',
			'#if js @:m #end y = #if q 1 #else 2 #end'
		];
		for (body in bare) Assert.equals(armOf('$body;'), tight(matchingOne(build, run(build, body))?.text), body);
		final ended: Array<String> = [
			'f();',
			'{ f(); }',
			'{ a: 1 }',
			'x << if (c) f();',
			'y = #if q 1; #else 2; #end',
			'y = #if q 1; #elseif r 3; #else 2; #end',
			'if (c) y = #if q 1; #else 2; #end',
			'return #if q 1; #else 2; #end',
			'@:m if (c) f();',
			'return switch y { case _: 1; }',
			"f(';') /* ; */;"
		];
		for (body in ended) Assert.equals(armOf(body), tight(matchingOne(build, run(build, body))?.text), body);
	}

	/** A comment of a body stands in the switch, or the switch is not built. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-MATCHING-COMMENT-LOST')
	public function testASwitchKeepsTheCommentsOfItsBodies(): Void {
		final build: Constructs = constructs();
		Assert.equals(
			'switch (x) {\n\tcase 1: f(); // why\n\tcase _:\n}', matchingOne(build, run(build, 'f(); // why'))?.text, 'after a statement'
		);
		final x: Built = copied(build, 'x');
		final one: MatchArm = { patterns: [copied(build, '1')], body: statement(build, 'f();') };
		Assert.equals(
			'switch (x) {\n\tcase 1: f();\n\tcase _: g(); // else\n}', build.matching(x, [one], run(build, 'g(); // else'))?.text,
			'in the wildcard'
		);
		Assert.isNull(build.matching(x, [one], run(build, 'if (c) a // else')), 'nor in the wildcard');
		Assert.isNull(matchingOne(build, run(build, 'if (c) a // why')), 'the grammar holds no comment there');
		Assert.isNull(matchingOne(build, run(build, 'try a /* why */ catch (e:E) b;')), 'the writer spells a comment there twice');
	}

	/**
	 * A region whose every branch ends in its own terminator takes none after it, whatever statement a branch ends in, one of bare
	 * branches takes one after it, and a bare branch beside a closed one takes it in place; an assignment of such a mixed region
	 * refuses the switch.
	 */
	@:pin('control')
	@:killer('M-SWITCH-CLOSED-REGION-TERMINATED')
	@:killer('M-SWITCH-OPEN-REGION-UNTERMINATED')
	public function testARegionIsTerminatedOnlyWhenABranchIsOpen(): Void {
		final build: Constructs = constructs();
		final bare: Array<String> = [
			'f()',
			'return 1',
			'var q = 1',
			'final q = 1',
			'static var q = 1',
			'static final q = 1',
			'function h() return 1',
			'inline function h() return 1',
			'if (c) f()',
			'if (c) f(); else g()',
			'for (i in s) f()',
			'while (c) f()',
			'try { f(); } catch (e: E) g()',
			'#if r throw #end f()',
			'#if r if (c) #else if (d) #end f(); else g()',
			'@:m static var q = 1',
			'#if r f() #end',

			'z = #if r 1 #else 2 #end'
		];
		function built(body: String): String {
			return tight(matchingOne(build, run(build, body))?.text);
		}
		for (tail in bare) {
			final mixed: String = '#if q g(); #else $tail #end';
			Assert.equals(armOf('#if q g(); #else $tail; #end'), built(mixed), mixed);
			final open: String = '#if q g() #else $tail #end';
			Assert.equals(armOf('$open;'), built(open), open);
		}
		for (tail in bare.filter(tail -> !tail.endsWith('#end'))) {
			final ended: String = '#if q g(); #else $tail; #end';
			Assert.equals(armOf(ended), built(ended), ended);
			final value: String = 'y = #if q 1; #else 2; $tail; #end';
			Assert.equals(armOf(value), built(value), value);
		}
		for (body in ['#if q { f(); } #end', '#if q f(); #if r g(); #end #end']) Assert.equals(armOf(body), built(body), body);
		for (body in [
			'y = #if q 1; #else 2 #end',
			'y = #if q 1 #else 2; #end',
			'y = #if q 1; #elseif r 3 #else 2; #end'
		]) Assert.equals('', built(body), body);
	}

	/** The wildcard arm names the patterns given beside it ahead of its wildcard, whether or not it runs anything. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-MATCHING-BESIDE-DROPPED')
	public function testAWildcardArmNamesThePatternsBesideIt(): Void {
		final build: Constructs = constructs();
		final x: Built = copied(build, 'x');
		final f: Built = statement(build, 'f();');
		final one: MatchArm = { patterns: [copied(build, '1')], body: f };
		final absent: Built = sure(build.absent());
		Assert.equals('switch (x) {\n\tcase 1: f();\n\tcase null, _:\n}', build.matching(x, [one], null, [absent])?.text, 'an empty arm');
		Assert.equals(
			'switch (x) {\n\tcase 1: f();\n\tcase null, 2, _: g();\n}',
			build.matching(x, [one], statement(build, 'g();'), [absent, copied(build, '2')])?.text, 'two patterns'
		);
		Assert.equals('switch (x) {\n\tcase 1: f();\n\tcase _:\n}', build.matching(x, [one], null, [])?.text, 'none');
		Assert.isNull(build.matching(x, [one], null, [f]), 'a statement as a pattern');
	}

	/** Arms holding values make a switch expression, which needs a value for every subject, and mix with no statement. */
	@:pin('control')
	@:killer('M-CONSTRUCTS-MATCHING-VALUES-AS-STATEMENTS')
	@:killer('M-CONSTRUCTS-MATCHING-VALUE-WITHOUT-ELSE')
	@:killer('M-CONSTRUCTS-MATCHING-VALUE-TUPLE-PARENS')
	public function testASwitchOfValuesIsAnExpression(): Void {
		final build: Constructs = constructs();
		final x: Built = copied(build, 'x');
		final a: Built = copied(build, 'a');
		final b: Built = copied(build, 'b');
		final f: Built = statement(build, 'f();');
		final one: MatchArm = { patterns: [copied(build, '1')], body: a };
		final made: Null<Built> = build.matching(x, [one], b, [sure(build.absent())]);
		Assert.equals('switch (x) {\n\tcase 1: a;\n\tcase null, _: b;\n}', made?.text, 'one subject');
		Assert.equals(Expression, made?.kind);
		final tuple: Built = sure(build.arrayOf([x, copied(build, 'y')]));
		final pair: Built = sure(build.arrayOf([copied(build, '1'), copied(build, '2')]));
		Assert.equals(
			'switch [x, y] {\n\tcase [1, 2]: a;\n\tcase _: b;\n}', build.matching(tuple, [{ patterns: [pair], body: a }], b)?.text,
			'a tuple'
		);
		Assert.isNull(build.matching(x, [one], null), 'no value where no arm matches');
		Assert.isNull(build.matching(x, [one], f), 'a statement as the wildcard value');
		Assert.isNull(build.matching(x, [one, { patterns: [copied(build, '2')], body: f }], b), 'a statement among the values');
	}

	private static function constructs(): Constructs {
		return sure(new HaxeQueryPlugin().constructs());
	}

	/** The Haxe builder refusing every declaration. */
	private static function refusing(): Constructs {
		return new RefusingConstructs(constructs(), [], [], false, false, false, true);
	}

	private static function copied(build: Constructs, source: String): Built {
		return sure(build.copied(source, new Span(0, source.length), Expression));
	}

	private static function statement(build: Constructs, source: String): Built {
		return sure(build.copied(source, new Span(0, source.length), Statement));
	}

	private static function run(build: Constructs, source: String): Built {
		return sure(build.copied(source, new Span(0, source.length), Statements));
	}

	private static function member(build: Constructs, source: String): Built {
		return sure(build.copied(source, new Span(0, source.length), Member));
	}

	private static function members(build: Constructs, source: String): Built {
		return sure(build.copied(source, new Span(0, source.length), Members));
	}

	private static function spaced(text: Null<String>): String {
		return ~/\s+/g.replace(text ?? '', ' ');
	}

	private static function sure<T>(value: Null<T>): T {
		if (value == null) throw 'the construct was refused';
		return value;
	}

	private static function withModifier(source: String, memberKeyword: String, modifier: Modifier): String {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		final edit: Null<FixEdit> = sure(plugin.constructs())
			.withModifier(ElementSpan.declarationHeadAt(tree, source.indexOf(memberKeyword)), modifier);
		return edit == null ? source : apply(source, edit);
	}

	private static function apply(source: String, edit: FixEdit): String {
		return source.substring(0, edit.span.from) + edit.text + source.substring(edit.span.to);
	}

	private static function nodeOf(source: String, kind: String): QueryNode {
		final found: Null<QueryNode> = findKind(new HaxeQueryPlugin().parseFile(source), kind);
		if (found == null) throw 'no $kind in $source';
		return found;
	}

	private static function findKind(node: QueryNode, kind: String): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(child -> findKind(child, kind));
	}

	private static function alias(build: Constructs, fields: Array<Built>): Null<Built> {
		return build.declaredType({
			kind: AliasType,
			name: 'T',
			annotations: [],
			sealed: false,
			heritage: []
		}, fields);
	}

	/** The Haxe builder refusing every fragment it would respell. */
	private static function refusingFragments(): Constructs {
		return RefusingConstructs.withoutFragments(constructs());
	}

	/** The switch over `x` running `body` for `1` and nothing otherwise. */
	private static function matchingOne(build: Constructs, body: Built): Null<Built> {
		return build.matching(copied(build, 'x'), [{ patterns: [copied(build, '1')], body: body }], null);
	}

	/** The switch `matchingOne` builds around `body`, with no whitespace. */
	private static function armOf(body: String): String {
		return tight('switch (x) { case 1: $body case _: }');
	}

	private static function tight(text: Null<String>): String {
		return ~/\s+/g.replace(text ?? '', '');
	}

}
