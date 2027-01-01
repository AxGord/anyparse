class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xx xxxxxxx xxxxxxx\nxxxxxxx xxxxx/xxxxxxxxxxxxxx\nxxxxxxx xxx xxxxxxx xxxxxxxxx, xx xxxxxxxxx $name/$c'
			+ ' xxxxx, xxxxxxx/xxx xxxxxxxxxxxxxx/${foo(a, b)} ${foo(a, b)} $name xxxxxxx ${foo(a, b)}, ${foo(a, b)}/xxxxx xxxxxxxxxxxxxx/'
			+ '${foo(a, b)} $name xxxxx xxxxxxxxxxxxxx\n$name'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
