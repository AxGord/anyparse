class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xx, xx xxxxxxx $name ${foo(a, b)} xxxxx/xxxxxxx $name xxx\n${foo(a, b)}\n$name $name, xx\n$c\nxxxxx $c'
			+ ' xx xxxxxxxxx/xxx xxxxxxx/xx xxxxxxx/$name/xxxxx\nxxxxxxxxx $name '
		).then(() -> done(name), e -> fail(e, name)); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
