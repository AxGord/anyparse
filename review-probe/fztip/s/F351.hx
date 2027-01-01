class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h('xxxxxxxxxxxxxx/xx ${foo(a, b)}/xxxxx, xx xx, xxx xxxxxxxxxxxxxx ${foo(a, b)}\n${name} xxxxxxx ${foo(a, b)} xxxxxxx/')
					.then(() -> done(name), e -> fail(e, name)); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
