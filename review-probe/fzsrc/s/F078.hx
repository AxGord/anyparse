class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(name + 'xxxxxxxxxxxxxx\n${name} xxxxx xxx\nxx ${name}, ${name}, xx/xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx\n${name} xx $c, xxxxxxxxx ').then(() -> done(name), e -> fail(e, name)); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
