class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'$name xxx/$c xxxxxxx xxx, $name $name xxxxxxxxx xxx\nxxxxxxx xxxxxxxxx $c xxx/xxxxxxxxx ${foo(a, b)}, xxxxxxxxx\n$c'
			+ ' xxxxxxxxx '
			+ bar('a', 'b')
			+ 'xxx xxxxxxxxx xxx/$c xxx xxxxxxxxxxxxxx, xxxxx xx $name, $c xx xxx xx/xxxxxxx xxx\nxxx, '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
