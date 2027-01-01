class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'$name $name ${foo(a, b)} xxxxx $c $c $name $name, xxxxxxx $c $c/$name'
						+ ' xxxxxxx xxxxx, xxxxxxxxx xxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxx xxx/${foo(a, b)}/xx, xxx/xxxxxxxxx xxxxxxxxxxxxxx '
						+ '${foo(a, b)}\nxxxxxxxxx xx $name/xx/$c xxxxxxxxxxxxxx xxxxx, xxxxxxxxxxxxxx/'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
