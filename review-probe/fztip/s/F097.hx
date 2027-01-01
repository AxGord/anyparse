class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xx xx xxxxxxxxxxxxxx\n$name $name $c xx, xxxxxxx, xxxxxxx/xx xxx/xx xxxxx xxx/xxxxxxxxx/xxxxx/$c'
					+ ' xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxx, xxx, xxx xx\n'
					+ 'xxx/xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx '; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
