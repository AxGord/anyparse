class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'$name, xxxxx xxx xxxxxxxxxxxxxx xxx ${foo(a, b)}, xxxxx\nxxxxxxxxx xx\n$name xx xxxxxxxxx xxxxxxx\n'
						+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx/xxxxxxxxxxxxxx $c/xxxxxxxxx $name\nxxxxx\n$name/xxxxx xxx xxxxxxxxxxxxxx\n$name'
						+ ' xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx, '
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
