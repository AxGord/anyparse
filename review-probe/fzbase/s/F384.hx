class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('$c xx ${foo(a, b)}\nxx, xxxxxxxxx, ${name} ${name} xxxxx xxxxxxxxx ').then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
