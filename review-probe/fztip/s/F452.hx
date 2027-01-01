class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxx xxx\nxxxxx, xxxxxxxxxxxxxx, xx xxxxxxxxx xxxxxxx xxxxx xxxxxxx xx, xx xxxxxxxxxxxxxx\nxxxxxxxxx\n'
						+ 'xx/xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xx, xxx/xxx xxxxxxxxxxxxxx xx xx/xxxxxxx/'
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
