class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('xxxxxxxxx, xxxxxxx ${name}/${name} xxxxxxxxxxxxxx xxx\nxxx xxxxx, ').then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
