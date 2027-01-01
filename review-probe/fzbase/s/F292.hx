class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxx\nxxxxxxx\nxxxxxxxxxxxxxx xxx/xx xxxxx xx xxxxxxx xxxxxxx xxxxx xx\nxxxxxxxxx\n'
				+ 'xxx xxxxx xxxxxxxxxxxxxx/xx, xxxxxxxxx $name'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
