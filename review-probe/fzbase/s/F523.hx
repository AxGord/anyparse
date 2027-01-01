class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, '$name\n$c $c xxxxxxx xx/$c ${foo(a, b)} xxxxx $name $c/xxxxx xxx $name $c, $name/xxxxxxxxxxxxxx xx xxxxxxx '
				+ '${foo(a, b)}\n$name $c, ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
