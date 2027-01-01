class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxxxx ${name} $c xxxxxxxxx/xxxxxxxxx/${foo(a, b)} xxxxx, ${name}/$c xxx/${name} ${name}, ${name}\nxxxxxxxxxxxxxx '
				+ bar('a', 'b')
				+ 'xxx/xx xxx ${name}/xxxxxxxxx xxx xxxxx, ${name} xx xx $c xxxxx\nxxx xxxxx, xx\nxxxxx xxxxxxxxxxxxxx, '
			)
		else
			out.add('b'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
