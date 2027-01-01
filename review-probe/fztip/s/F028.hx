class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'$name/xxxxxxx/xxxxx/xxxxx ${foo(a, b)}, xxxxxxxxxxxxxx/xxxxx/xx/$name/$c xxx $c xxx/xxxxxxxxxxxxxx $c'
				+ ' xxxxxxxxx/xx xxxxxxxxx '
				+ bar('a', 'b')
				+ 'xxxxxxxxx\nxxxxxxx xxxxxxxxx, xxxxxxx xxxxxxxxxxxxxx xx\nxxxxxxxxxxxxxx xxxxxxxxx/$name '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
