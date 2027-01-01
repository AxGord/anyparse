class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('xxxxx\nxxxxxxx xx\nxx xxxxx/${name}\nxxxxxxx xxxxxxx ${name} xxxxxxx xxxxxxx ${name} xx, ${name}, xxx/xxxxxxx xxxxxxx, ${foo(a, b)}, ')
			.then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
