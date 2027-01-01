class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '$c xxxxxxx/$name $name/xxxxxxxxx, xxxxx xxxxxxxxx xxxxxxx/xxxxxxxxx xxxxxxxxx xxx, $c xxx $name ${foo(a, b)}'
		+ '/xxxxxxxxx xxx\n$name, xxxxxxxxxxxxxx xxxxx xxxxxxxxx, $c ${foo(a, b)} $name'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
