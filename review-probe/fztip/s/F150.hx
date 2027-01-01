class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '$name$c xxxxxxxxxxxxxx xx xxxxxxxxx/${foo(a, b)} xxxxxxx $name xxxxxxxxxxxxxx xxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx\n'
		+ '${foo(a, b)}\nxxxxxxxxx/xxxxxxx xx xxxxxxxxx xxx xxxxxxxxxxxxxx xx xxx\nxxxxx xxxxxxxxx xx, $name'
		+ ', xxxxxxx xxxxxxx xxxxx, xx\n$name xxxxxxx $c ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
