class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xx\nxxxxxxx, xxxxxxxxx xxxxxxx/xxx/xxxxxxxxxxxxxx xxxxx $name, $name $name\nxxxxxxx, xx/$name ${foo(a, b)}'
						+ ' xxxxxxx, $name, xxx xx '
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
