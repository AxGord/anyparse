class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'$name xxxxxxx $name xxxxxxxxxxxxxx xxxxxxx xx xxxxxxxxx, xx xxxxxxxxx $name xxx/xxxxxxx $name'
					+ ' xxx/xxxxxxxxx xxx xxxxxxxxx xxx\nxxx xxxxxxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx ${foo(a, b)}\nxxx, xxxxxxx\n'
					+ 'xx xxxxxxxxxxxxxx/xxxxxxx\n$c\nxxx $c xxxxx xxxxxxx xxx/'
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
