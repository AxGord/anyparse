class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxxxx, xxx xx xxxxxxxxx/xxxxxxxxx\nxxxxxxxxxxxxxx xx, xxx xxxxxxxxx/${foo(a, b)} xxx, $c, ${name}/${name} ${name}\nxxxxxxx xxxxxxx\n${name} ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
