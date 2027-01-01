class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xx $name ${foo(a, b)} ${foo(a, b)}\nxxxxx\n$c, xxxxxxxxxxxxxx ${foo(a, b)} $name $c\nxxx/$c xxxxx/$c $name, '
						+ '${foo(a, b)}/xxxxxxx xxxxxxxxx, xxxxxxxxx xxxxxxxxx\nxxxxx $name/${foo(a, b)} ${foo(a, b)} xx, xxxxx/$c '
						+ '${foo(a, b)}\nxxx xxxxxxxxx ${foo(a, b)} $name'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
