class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xxx xxxxx/xxxxxxx, xxx xxx/xxxxx, xxxxxxx/xxx $name xx xx xx xxxxxxxxx ${foo(a, b)} xxxxxxxxx xxx xxxxx '
						+ '${foo(a, b)} xxxxxxxxx xx xxx ${foo(a, b)} $name xxxxxxx xx/xxxxxxx xx xxx\n${foo(a, b)}\nxxx xxxxx xxx $name'
						+ ' xx, xx xxxxxxxxxxxxxx\nxxxxxxx ${foo(a, b)} xxx\nxxxxxxxxx, xxxxxxxxxxxxxx xxxxx xxxxx xxxxxxx xxxxxxxxxxxxxx '
						+ 'xxx/$name/xxxxxxxxx/xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx xxxxx xxxxxxx xxx '
						+ bar('a', 'b')
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
