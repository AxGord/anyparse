class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxxxxxxxxx xxxxxxx xx xxxxxxxxx/$c\nxxxxxxx/$name xxx/xxxxxxxxx xxxxxxx\n$name'
				+ ' $c xxxxxxx/'
				+ bar('a', 'b')
				+ 'xxxxxxxxxxxxxx xxxxxxxxx xxxxx xxxxxxxxx xx, xx xxxxx $name xxxxxxx\n$c xx\n${foo(a, b)} '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
