class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx/xxxxxxxxx ${foo(a, b)} $c/xxxxx $name xx xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxx/$name xxxxxxx\nxxxxxxx $c\n$c'
			+ ' xxxxxxxxxxxxxx xxx, xx xx xx/xx\nxxx xxxxxxx xxx, xxxxxxxxxxxxxx\n',
			name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
