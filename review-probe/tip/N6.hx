class C {

	function f(name: String, a: Int, b: Int, c: Int): Void {
		g(
			name,
			'w100 w101 w102 w103 w104 w105 w106 w107 w108 w109 w110 w111 w112 w113 w114 w115 w116 w117 w118 w119 w120 w121 w122 w123 '
			+ 'w124 w125 w126 w127 w128 w129 w130 w131 w132 w133 w134 w135 w136 w137 w138 w139'
			+ bar('a', 'b')
			+ 'w200 w201 w202 w203 w204 w205 w206 w207 w208 w209 w210 w211 w212 w213 w214 w215 w216 w217 w218 w219 w220 w221 w222'
		); // why it is as long as it is here
	}

	function bar(x: String, y: Dynamic): String return x;

	function foo(x: Int, y: Int): Int return x + y;

}
