class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'$name$name\n${foo(a, b)} $c\n${foo(a, b)}, $name $name/xxxxx/$c ${foo(a, b)}, xx xx xxxxxxxxxxxxxx\n$name xx $name '
					+ '$name ${foo(a, b)}, xxxxxxx xxxxxxx xxxxxxx xx $name, xxxxxxx '
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
