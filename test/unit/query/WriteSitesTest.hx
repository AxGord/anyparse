package unit.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.QueryNode;
import anyparse.query.WriteSites;

using anyparse.util.Arrays;

/**
 * `WriteSites`: every write a tree performs, with the storage it writes as a path the binder names, the paths an
 * expression reads, and whether a write can reach a read. Offsets are masked (`@N`): the binding is the binder's.
 */
class WriteSitesTest extends Test {

	public function testEveryWriteSpellingIsASiteOfItsRoot(): Void {
		final paths: Array<String> = writtenPaths(
			'class C { var x:Int; function m(a:A, arr:Array<A>, k:Int) { var i = 0; i = 1; i += 1; i++; --i; (i) -= 1; '
			+ 'a.b = 1; arr[k] = null; this.x = 1; cast(a, A).y = 1; (a : A).w = 1; f().z = 1; } }'
		);
		Assert.same([
			'i@N',
			'i@N',
			'i@N',
			'i@N',
			'i@N',
			'a@N.b',
			'arr@N.[]',
			'x@*',
			'a@N.y',
			'a@N.w',
			'null'
		], paths);
	}

	public function testAWriteInAMacroReificationIsNoSite(): Void {
		Assert.same(['i@N'], writtenPaths('class C { function m() { var i = 0; final e = macro i = 5; i = 1; } }'));
	}

	public function testAWriteTakesEffectAtTheEndOfItsNode(): Void {
		final source: String = 'class C { function m() { var i = 0.5; i = Std.int(i) + 1; } }';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final sites: Array<WriteSite> = WriteSites.of(plugin.parseFile(source), plugin.refShape());
		Assert.equals(1, sites.length);
		Assert.equals(source.indexOf(' + 1') + ' + 1'.length, sites[0].effect);
	}

	public function testReadPathsTakeEachChainAtItsLongest(): Void {
		final source: String =
			'class C { var y:Int; function m(item:A, arr:Array<A>, k:Int) { g(Math.abs(item.x - this.y) + arr[k].z); } }';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		final shape: RefShape = plugin.refShape();
		final call: QueryNode = firstOfKind(tree, 'Add') ?? throw 'no Add node';
		final paths: Null<Array<String>> = WriteSites.readPaths(call, tree, shape);
		Assert.same(['Math@N.abs', 'item@N.x', 'y@*', 'arr@N.[].z', 'k@N'], paths?.map(masked));
	}

	public function testAWriteReachesAReadAboveBelowAndThroughTheSelfReference(): Void {
		Assert.isTrue(WriteSites.mayOverlap('a@1.b', 'a@1.b.c', false), 'above');
		Assert.isTrue(WriteSites.mayOverlap('a@1.b.c', 'a@1.b', false), 'below a value computed from it');
		Assert.isFalse(WriteSites.mayOverlap('a@1.b.c', 'a@1.b', true), 'below a reference');
		Assert.isFalse(WriteSites.mayOverlap('a@1.x', 'a@1.y', false), 'siblings');
		Assert.isTrue(WriteSites.mayOverlap('arr@1.[]', 'arr@1.length', false), 'an index write reaches any step');
		Assert.isTrue(WriteSites.mayOverlap('x@*', 'x@7.y', false), 'this.x reaches a bare x');
		Assert.isTrue(WriteSites.mayOverlap('x@7', 'x@*.y', false), 'a bare x reaches this.x');
		Assert.isFalse(WriteSites.mayOverlap('x@3', 'x@7', false), 'two bindings of one name');
		Assert.equals(7, WriteSites.rootBinding('x@7.y'));
		Assert.equals(-1, WriteSites.rootBinding('x@*.y'));
	}

	/** What a call hands to unseen code is a site per argument, at the path of its storage; one under a kept address says so. */
	@:pin('control')
	@:killer('M-WRITE-SITES-HANDED', 'M-WRITE-SITES-KEPT', 'M-UNSEEN-SPLICE-NOT-SEEN', 'M-UNSEEN-ADDRESS-NOT-SEEN')
	public function testAHandedArgumentIsASiteOfItsRoot(): Void {
		final source: String = "class C { var x:Int; function m(a:A, arr:Array<A>, k:Int) { js.Syntax.code('{0}{1}{2}', a.b, k + 1, (k)); "
			+ "untyped __cpp__('{0}', arr[k]); cpp.Pointer.addressOf(this.x); cpp.Pointer.addressOf(k); } }";
		Assert.same(['a@N.b', 'k@N', 'arr@N.[]', 'x@*', 'k@N'], writtenPaths(source));
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final kept: Array<Bool> = WriteSites.of(plugin.parseFile(source), plugin.refShape()).map(site -> site.kept);
		Assert.same([false, false, false, true, true], kept);
	}

	private static function writtenPaths(source: String): Array<String> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		return WriteSites.of(plugin.parseFile(source), plugin.refShape()).map(site -> site.path == null ? 'null' : masked(site.path));
	}

	private static function masked(path: String): String {
		return ~/@-?[0-9]+/g.replace(path, '@N');
	}

	private static function firstOfKind(node: QueryNode, kind: String): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(c -> firstOfKind(c, kind));
	}

}
