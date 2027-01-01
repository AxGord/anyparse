class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxx xxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxx\nxxx xxxxxxx xxxxxxxxx xx xxxxxxxxxxxxxx/$name\nxxxxxxx\nxxxxx, xx '
						+ '${foo(a, b)} xxx\nxxxxx xxxxx, xxxxx xxxxx\nxxx, xx xxxxxxxxxxxxxx, xx\nxxx xxx $name xxxxxxx xx xxx\n'
						+ 'xx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx xxxxxxxxx $name'
					: 'other'; // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
