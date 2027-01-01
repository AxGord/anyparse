class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '$name/xxxxxxxxx, ${foo(a, b)} xxxxxxx/xxx/$name xxxxxxxxx/$name\nxxxxxxx xxxxxxx, xxxxxxx xxxxxxx ${foo(a, b)} $name'
		+ ' xx/xxxxxxxxx xxx/xxxxxxxxxxxxxx $name xxxxxxxxxxxxxx\nxxxxxxx $name/xx, xxxxxxx xxxxxxxxxxxxxx\n'
		+ 'xxxxxxxxx xxxxxxxxxxxxxx xxx xxx\n$name $name xxxxx, ${foo(a, b)} xxx $name $c'
		+ '/xxxxx xxx/xxxxxxx, xxxxxxx xxxxxxxxx, xxxxx, xxx $name/xxxxx\nxxxxxxxxx\nxxxxxxx xxxxxxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
