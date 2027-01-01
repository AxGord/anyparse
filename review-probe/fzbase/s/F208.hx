class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h('${foo(a, b)}\nxxxxxxxxxxxxxx\nxxx, xxxxx\n$name, xxxxxxxxx/${foo(a, b)} ${foo(a, b)}\nxxxxx xxxxxxxxx $name $name')
					.then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
