class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxxxxxxxxx xxxxx/xxxxxxxxx/$c, xxxxxxx/xxxxxxx xxxxx\nxxxxxxxxxxxxxx\n$c $name xx\nxxx $name/$name, xxxxxxxxxxxxxx '
		+ '$name xxxxxxx ${foo(a, b)}/xxxxx xxxxxxx $c/$name xxxxx\nxx $c/$name xx xxxxxxxxx xxxxx ${foo(a, b)}\n'
		+ 'xxx, xxxxxxx xxxxxxxxxxxxxx, '); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
