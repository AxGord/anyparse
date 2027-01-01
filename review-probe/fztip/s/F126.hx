class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxxxx ${foo(a, b)} xxxxxxxxx, $c xxxxx xx\nxxx xxxxxxxxxxxxxx\nxxxxxxx xxxxxxxxx/xxxxxxxxx xxxxxxxxx\nxxxxxxxxx xxx\n'
		+ 'xxxxxxx xxxxxxxxxxxxxx $name, xxxxxxxxx $c/xxx xxxxxxxxx xxxxxxxxxxxxxx/xxx/xxxxx xxx xxxxxxxxx $name'
		+ ' xx, xxxxx xx, xxxxxxx, xxxxxxxxx '); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
