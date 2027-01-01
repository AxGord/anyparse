class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'${foo(a, b)} xxxxxxx xxxxx xxxxx xxxxx, xx xxxxxxx, $name'
			+ ' xxxxx/xxxxxxx, xx xxxxxxxxxxxxxx xx, xxx xx xxx xxxxxxxxx/xx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxxxx xx xxxxxxxxxxxxxx $name'
			+ ' xxxxxxxxx, xx $c xxx/xxxxxxxxxxxxxx, xxxxxxx xx\nxxxxxxx, xxxxxxxxx xx/xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx/xxxxx/xxxxxxxxx '
			+ 'xxx\nxxx/xxxxxxxxxxxxxx xxxxxxxxx $name xxxxxxxxxxxxxx xxxxxxx xxxxxxx\n$name $name\nxxxxxxxxxxxxxx, '
			+ bar('a', 'b')
			+ 'xx, ${foo(a, b)} xxxxxxx xxxxx xxxxxxxxxxxxxx ${foo(a, b)}, xxxxxxxxx $name, xxx ${foo(a, b)} '
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
