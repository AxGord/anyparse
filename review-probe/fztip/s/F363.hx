class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx/xxxxxxxxx $name, xxxxxxxxxxxxxx, xxxxxxxxxxxxxx ${foo(a, b)}/xxxxx $name, $name $name $name xxxxxxxxx xxxxx $c'
				+ '/xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxx\nxxxxxxx xxxxx xxxxxxx, ${foo(a, b)}, $name/$name $name $name xxxxxxx '
				+ '${foo(a, b)}\nxxxxx, xx xxxxx xxxxx xx\nxxxxxxxxxxxxxx/$name\n$c\nxx xxxxxxxxxxxxxx $c $name $name xx, $c'
				+ ', xxxxxxxxx xxxxxxxxx/$name $name, xxxxxxxxxxxxxx '
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
