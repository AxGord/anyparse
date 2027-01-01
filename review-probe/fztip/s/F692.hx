class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxx $name $name xxxxx xxxxxxxxxxxxxx\nxxxxx, xx\nxxx xxx\nxxxxxxxxx xxx\nxxx, xxxxxxxxx/xxxxxxxxx\nxx xxxxxxxxx\n'
		+ 'xxxxxxxxx/xx xxxxx xx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx $name xxxxxxx, xxxxx/xxxxxxxxxxxxxx\nxx, $c xxxxxxxxx/xx $name'
		+ ' xxxxxxxxx xx xx, xxxxxxxxx xxx, ${foo(a, b)}/$name xxxxxxx xxxxxxxxxxxxxx $name'
		+ ' xxxxxxxxxxxxxx xxxxx xxxxxxxxx xxxxxxxxxxxxxx xx xxxxxxx\nxx $c/xxxxxxxxxxxxxx\n$name'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
