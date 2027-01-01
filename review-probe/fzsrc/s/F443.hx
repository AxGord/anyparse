class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('${foo(a, b)} xxxxxxx ${name}\n${name} xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx/${name} xxx xxxxxxxxx\n${name} ${foo(a, b)}, ${name} xx xxxxx, xx xxxxxxx/xxx, ${name} ${name} ${foo(a, b)}, ' + name).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
