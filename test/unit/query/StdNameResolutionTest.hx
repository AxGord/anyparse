package unit.query;

import anyparse.check.SourceEntry;
import anyparse.check.scan.PurityScan;
import anyparse.check.scan.RunScan;
import anyparse.query.NominalTypes;
import anyparse.query.QueryNode;
import anyparse.query.StdResolver;
import anyparse.query.StdlibPurity;
import anyparse.query.StructuralTypes;
import anyparse.query.SymbolIndex;
import unit.CheckFixture;
import unit.cli.CliFixture;

using anyparse.util.Arrays;
using Lambda;

/**
 * What the index answers for a std name read in a file: the project's namesake only where the file sees it, the std's own
 * otherwise, and no answer where the file writing the name is not known.
 */
class StdNameResolutionTest extends Test {

	/** The file reading the names, in a package that sees no namesake by itself. */
	private static final USE: String = 'y/Use.hx';

	/** The values each case reads, in the file headed by a caller's imports. */
	private static final BODY: String = '\n\ntypedef Opt = { a: Int, ?s: String, ?list: Array<Int> };\n\nclass Item {}\n\n'
		+ 'abstract Scaled(Int) {\n\n\t@:op(A * B) static function by(a: Scaled, b: Float): String return "";\n\n}\n\nclass Use {\n\n'
		+ '\tstatic function take(o: Array<Float>) {}\n\n\tstatic function nested(o: Array<Array<Float>>) {}\n\n\tstatic function '
		+ 'listed(o: List<Float>) {}\n\n\tstatic function any(o: Dynamic) {}\n\n\tstatic function opt(o: Opt) {}\n\n\tfunction f(xs: '
		+ 'Array<Int>, i: Int, fl: Float, st: String, w: Scaled) {\n\t\txs[0];\n\t\ttake([1]);\n\t\tnested([[2]]);\n\t\tlisted([3]);\n'
		+ '\t\tany([[4]]);\n\t\ti + fl;\n\t\tw * fl;\n\t\topt({ a: 1, s: st });\n\t\topt({ a: 2, list: xs });\n\t\ttrace(Item);\n'
		+ '\t\tStd.string(fl);\n\t}\n\n}\n';

	public function testAnArrayAForeignPackageDeclaresIsNotTheOneRead(): Void {
		assertRead('Array', 'IndexAccess', 'xs[0]', 'Int');
		assertRead('Array', 'ArrayExpr', '[1]', 'Array<Float>');
		assertRead('Array', 'ArrayExpr', '[2]', 'Array<Float>');
		assertRead('Array', 'ObjectLit', '{ a: 2', '{a: Int, ?s: String, list: Array<Int>}');
	}

	public function testALiteralExpectedOfNoArrayIsUndecided(): Void {
		Assert.isNull(read('', 'Array', 'ArrayExpr', '[3]'), 'a list');
		Assert.equals('Array<Dynamic>', read('', 'Array', 'ArrayExpr', '[4]'), 'an element expected dynamic');
	}

	public function testACoreTypeAForeignPackageDeclaresIsNotTheOneRead(): Void {
		assertRead('Float', 'Add', 'i + fl', 'Float');
		Assert.equals('String', read('', 'Float', 'Mul', 'w * fl'), 'an operand of an overload');
		Assert.equals(
			'{a: Int, s: String, ?list: Array<Int>}', read('', 'String', 'ObjectLit', '{ a: 1'), 'a value held by an optional field'
		);
	}

	public function testATypeReadAsAValueIsOfTheStdClass(): Void {
		assertRead('Class', 'IdentExpr', 'Item)', 'Class<Item>');
	}

	@:pin('control')
	@:killer('M-STD-NAME-TABLED-STATIC-WRITER-UNKNOWN')
	public function testATabledStaticIsTheStds(): Void {
		assertRead('Std', 'Call', 'Std.string(fl)', 'String');
	}

	public function testANameIsTheStdsWhereTheFileBindsItThere(): Void {
		Assert.isFalse(mayMeanNonStd('List', 'import haxe.ds.List;'), 'a module of the std');
		Assert.isFalse(mayMeanNonStd('IMap', 'import haxe.Constraints.IMap;'), 'a type below a std module');
		Assert.isFalse(mayMeanNonStd('Int', ''), 'a core type');
		Assert.isTrue(mayMeanNonStd('List', 'import x.List;'), 'the project\'s own');
		Assert.isTrue(mayMeanNonStd('List', '', 'x.List'), 'the project\'s own, qualified');
		Assert.isFalse(mayMeanNonStd('List', 'import x.List;', 'haxe.ds.List'), 'the std\'s, qualified beside the project\'s');
		Assert.isFalse(mayMeanNonStd('IMap', '', 'haxe.Constraints.IMap'), 'a type below a std module, qualified');
		Assert.isTrue(mayMeanNonStd('List', '', 'z.List'), 'a path nothing declares');
	}

	/** An ambient import file that cannot be read may bring any namesake. */
	public function testAnUnreadAmbientImportMayBringANamesake(): Void {
		#if (sys || nodejs)
		final root: String = CliFixture.writeTree('apq_std_ambient', [
			{ name: USE, source: 'package y;\n\nclass Use {}\n' },
			{ name: 'x/List.hx', source: 'package x;\n\nclass List {}\n' },
			{ name: 'y/import.hx', source: 'import {;\n' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(root), () -> {
			final index: SymbolIndex = CheckFixture.index([
				{ file: '$root/$USE', source: 'package y;\n\nclass Use {}\n' },
				{ file: '$root/x/List.hx', source: 'package x;\n\nclass List {}\n' }
			]);
			Assert.isTrue(index.refs.mayMeanNonStd('List', index.fileInfo('$root/$USE')));
		});
		#else
		Assert.pass('no file system');
		#end
	}

	public function testAStructuralNameIsOfTheDeclarationItsHeadResolvesTo(): Void {
		final index: SymbolIndex = CheckFixture.index([
			{ file: QueryTestHelpers.stdPath('StdTypes.hx'), source: 'typedef Iterable<T> = {\n\tfunction iterator(): Iterator<T>;\n}\n' },
			{ file: QueryTestHelpers.stdPath('Array.hx'), source: 'extern class Array<T> {\n\tfunction iterator(): Iterator<T>;\n}\n' },
			{ file: 'x/Iterable.hx', source: 'package x;\n\nclass Iterable<T> {}\n' },
			{ file: 'x/Array.hx', source: 'package x;\n\nclass Array<T> {\n\tfunction iterator(): Iterator<T>;\n}\n' }
		]);
		final structural: StructuralTypes = index.typing.structural;
		final elements: Map<String, Int> = ['Array' => 0, 'Bag' => 0];
		Assert.isTrue(structural.isBuiltinIterable('Iterable<Int>', declared(index, 'Iterable', true)), 'the std\'s own');
		Assert.isFalse(structural.isBuiltinIterable('Iterable<Int>', declared(index, 'Iterable', false)), 'the project\'s own');
		Assert.isFalse(structural.isBuiltinIterable('Iterable<Int>', null), 'one resolving to nothing');
		Assert.isFalse(
			CheckFixture.index([]).typing.structural.isBuiltinIterable('Array<Int>', null), 'another type, no namesake in sight'
		);
		final array: Null<ResolvedType> = declared(index, 'Array', true);
		final own: Null<ResolvedType> = declared(index, 'Array', false);
		Assert.isFalse(structural.isBuiltinIterable('Array<Int>', array), 'another type');
		Assert.equals(0, structural.iterableElementIndex('Array<Int>', array, elements), 'the std\'s own');
		Assert.isNull(structural.iterableElementIndex('Array<Int>', own, elements), 'the project\'s own');
		Assert.isNull(structural.iterableElementIndex('Array<Int>', null, elements), 'one resolving to nothing');
		Assert.isNull(structural.iterableElementIndex('Array', array, elements), 'an argument not written');
		Assert.isNull(structural.iterableElementIndex('Other<Int>', array, elements), 'one the table does not name');
		Assert.equals(0, structural.iterableElementIndex('Bag<Int>', own, elements), 'an alias is judged by what it names');
	}

	public function testALambdasElementIsReadPastAForeignNamesake(): Void {
		final src: String = 'package y;\n\nusing Lambda;\n\nclass Item {\n\n\tpublic var n: Int = 0;\n\n}\n\nclass Use {\n\n'
			+ '\tfunction f(xs: Array<Item>) {\n\t\txs.exists(e -> e.n > 0);\n\t}\n\n}\n';
		// the iterator type is not indexed: only the table names the element
		final std: Array<SourceEntry> = [
			{
				file: QueryTestHelpers.stdPath('StdTypes.hx'),
				source: 'typedef Iterator<T> = {\n\tfunction hasNext(): Bool;\n\tfunction next(): T;\n}\n\n'
					+ 'typedef Iterable<T> = {\n\tfunction iterator(): Iterator<T>;\n}\n'
			},
			{ file: QueryTestHelpers.stdPath('Array.hx'), source: 'extern class Array<T> {\n\tfunction iterator(): Iterator<Any>;\n}\n' },
			{
				file: QueryTestHelpers.stdPath('Lambda.hx'),
				source: 'class Lambda {\n\tpublic static function exists<A>(it: Iterable<A>, f: (item: A) -> Bool): Bool return false;\n}\n'
			}
		];
		final own: Array<SourceEntry> = [
			{ file: 'x/Iterable.hx', source: 'package x;\n\nclass Iterable<T> {}\n' },
			{ file: 'x/Array.hx', source: 'package x;\n\nclass Array<T> {}\n' }
		];
		Assert.equals('Item', ValueDoorsTest.typedIn(src, USE, std, 'IdentExpr', 'e.n').source);
		Assert.equals('Item', ValueDoorsTest.typedIn(src, USE, std.concat(own), 'IdentExpr', 'e.n').source);
	}

	/** A method of a project type is no string's, whatever its name. */
	public function testAProjectObjectsMethodAnswersNoString(): Void {
		final answers: String -> Bool = type -> {
			final text: String = 'class Own {\n\n\tpublic function toUpperCase(): Own return this;\n\n}\n\nclass Use {\n\n\tfunction f(p: '
				+ '$type) p.toUpperCase();\n\n}\n';
			final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
			final root: QueryNode = plugin.parseFile(text);
			final call: Null<QueryNode> = callIn(root);
			return call != null && StdlibPurity.answersString(
				call, root, plugin.refShape(), RunScan.bindingTypesOf(plugin, text), CheckFixture.index([{ file: USE, source: text }]), USE
			);
		};
		Assert.isTrue(answers('String'));
		Assert.isFalse(answers('Own'));
	}

	public function testAnUnindexedRunProvesNoContainer(): Void {
		final text: String = 'class Use {\n\n\tfunction f(xs: Array<Int>) {\n\t\tg(xs);\n\t}\n\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final root: QueryNode = plugin.parseFile(text);
		final call: Null<QueryNode> = callIn(root);
		if (call == null) {
			Assert.fail('no call');
			return;
		}
		final proved: Null<SymbolIndex> -> Bool = index -> NominalTypes.valueIterationProvable({
			iterable: call.children[1],
			root: root,
			shape: plugin.refShape(),
			declaredTypes: plugin.declaredTypes(text),
			declaredTypeSources: plugin.declaredTypeSources(text),
			importMap: [],
			index: index,
			file: USE
		});
		Assert.isTrue(proved(CheckFixture.index([{ file: USE, source: text }])));
		Assert.isFalse(proved(null));
	}

	/** Only a call known to answer a string has a string's plain fields: what any other call answers may read through a getter. */
	public function testAFieldReadOffACallIsPlainOnlyOnAString(): Void {
		final plain: String -> Bool = call -> {
			final text: String = 'class Use {\n\n\tfunction f(s: String) {\n\t\ttrace($call.length);\n\t}\n\n}\n';
			final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
			final root: QueryNode = plugin.parseFile(text);
			final index: SymbolIndex = CheckFixture.index([
				{ file: USE, source: text },
				{ file: QueryTestHelpers.stdPath('String.hx'), source: 'extern class String {\n\tvar length(default, null): Int;\n}\n' }
			]);
			final access: Null<QueryNode> = callIn(root)?.children[1];
			final context: Null<PurityCtx> = PurityScan.contextOf(plugin, text, root, index, USE);
			return access != null && context != null && PurityScan.readsPlainField(access, context);
		};
		Assert.isTrue(plain('StringTools.trim(s)'));
		Assert.isFalse(plain('make()'));
	}

	public function testAQualifiedNameIsReadAsWritten(): Void {
		final typed: (String, String, String, String) -> Null<String> = (name, type, kind, at) ->
			ValueDoorsTest.typedIn(
				'package y;\n\nclass Use {\n\n\tfunction f(xs: $type, fl: Float) {\n\t\t$at;\n\t}\n\n}\n', USE,
				[{ file: 'x/$name.hx', source: 'package x;\n\nclass $name {}\n' }], kind, at
			)
				.source;
		Assert.isNull(typed('Array', 'x.Array<Int>', 'IndexAccess', 'xs[0]'), 'a container of the project\'s');
		Assert.equals('Int', typed('Array', 'Array<Int>', 'IndexAccess', 'xs[0]'), 'the std\'s container');
		Assert.isNull(typed('Std', 'Int', 'Call', 'x.Std.string(fl)'), 'a static of the project\'s');
		Assert.equals('String', typed('Std', 'Int', 'Call', 'Std.string(fl)'), 'the std\'s static');
	}

	/** The value at `at` is of the type `expected` beside a foreign `x.<name>`, of none decided where the file imports it. */
	private function assertRead(name: String, kind: String, at: String, expected: String): Void {
		Assert.equals(expected, read('', name, kind, at), 'a foreign $name: $at');
		Assert.isNull(read('\n\nimport x.$name;', name, kind, at), 'an imported $name: $at');
	}

	private static function read(head: String, name: String, kind: String, at: String): Null<String> {
		return ValueDoorsTest.typedIn(
			'package y;$head$BODY', USE, [{ file: 'x/$name.hx', source: 'package x;\n\nclass $name {}\n' }], kind, at
		)
			.source;
	}

	private static function mayMeanNonStd(name: String, head: String, ?path: String): Bool {
		final index: SymbolIndex = CheckFixture.index([
			{ file: USE, source: 'package y;\n\n$head\n\nclass Use {}\n' },
			{ file: 'x/$name.hx', source: 'package x;\n\nclass $name {}\n' }
		]);
		return index.refs.mayMeanNonStd(path ?? name, index.fileInfo(USE));
	}

	/** The declaration of `name` in the std (`std`) or in the project's `x`. */
	private static function declared(index: SymbolIndex, name: String, std: Bool): Null<ResolvedType> {
		return index.refs.mayDenote(name, null).find(d -> StdResolver.isStdFile(d.file.file) == std);
	}

	private static function callIn(node: QueryNode): Null<QueryNode> {
		return node.kind == 'Call' ? node : node.children.findMap(callIn);
	}

}
