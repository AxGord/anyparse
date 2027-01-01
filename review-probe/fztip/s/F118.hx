class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxx xxx xxxxx $name xxxxxxxxxxxxxx xxxxxxxxxxxxxx $name xxxxxxxxx xxxxxxxxx\n$c/xxxxxxx xxxxx\n'
						+ 'xxxxxxxxx xx xxxxxxxxxxxxxx/xx\nxxxxxxxxx\nxx xxxxxxx, xxxxxxxxxxxxxx xx\nxxxxxxxxxxxxxx $c $c'
						+ '/xxxxxxxxxxxxxx xxxxx/xxxxxxxxx $name xx xx xx, xx/xx/xxxxx xxxxxxxxx/xxx xx\nxx\nxxxxxxx\n'
						+ 'xxxxxxxxx, xxxxxxxxx/xxxxxxxxxxxxxx ${foo(a, b)}/xxx xxxxxxx/$name xxxxxxxxx/xxxxxxxxxxxxxx xxx xxx\nxxx $name '
				]; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
