class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '$name\n$name $name xxxxxxxxxxxxxx xxxxx/xxx\n$name xx xxxxx xx $c xxxxx\nxxxxxxx/xxxxx\nxxxxxxx, $name\nxxxxx, xxxxx '
		+ '$name/xxx\n$c\nxxxxxxx/xxxxxxxxx xxxxxxxxx xxx, $name xxx, xxxxxxxxxxxxxx\n$c, $name xxxxxxxxx $name, xxxxxxx $c\n$c xxxxx '
		+ '$c xxxxx/xxxxxxxxx, xxx xx\n$c, xx xxxxxxxxx, $name xxxxxxxxxxxxxx/xxxxxxx $c/xx\n$name $c\nxxxxx xxxxx $name/xxxxx $c'
		+ ' xxx/xxxxxxx, xxxxxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
