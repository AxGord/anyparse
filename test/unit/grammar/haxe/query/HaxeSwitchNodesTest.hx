package unit.grammar.haxe.query;

import anyparse.query.Constructs;

/** `HaxeSwitchNodes`: a case body that ends in a conditional-compilation region compiles in every configuration of it. */
@:nullSafety(Strict) class HaxeSwitchNodesTest extends Test {

	/** A region with one branch closed and one bare has its bare branches closed in place, and no terminator after its `#end`. */
	@:pin('control')
	@:killer('M-SWITCH-MIXED-REGION-TERMINATED-AFTER')
	@:killer('M-SWITCH-NESTED-REGION-UNSEPARATED')
	public function testAMixedRegionIsClosedInItsBareBranches(): Void {
		final bodies: Array<{ final source: String; final closed: String; }> = [
			{ source: '#if q g(); #else h() #end', closed: '#if q g(); #else h(); #end' },
			{ source: '#if q g() #else h(); #end', closed: '#if q g(); #else h(); #end' },
			{ source: '#if q g(); #elseif r h() #else h(); #end', closed: '#if q g(); #elseif r h(); #else h(); #end' },
			{ source: '#if q #if r g(); #else h() #end #else h(); #end', closed: '#if q #if r g(); #else h(); #end #else h(); #end' },
			{ source: '#if q g(); #else #if r h() #end #end', closed: '#if q g(); #else #if r h() #end; #end' },
			{ source: '#if q g(); #else for (i in s) #if r h() #end #end', closed: '#if q g(); #else for (i in s) #if r h() #end; #end' },
			{ source: '#if q g(); #else z = #if r 1 #else 2 #end #end', closed: '#if q g(); #else z = #if r 1 #else 2 #end; #end' },
			{ source: '#if q g(); #elseif r #else h() #end', closed: '#if q g(); #elseif r #else h(); #end' },
			{ source: '#if q g(); #else { h(); } #end', closed: '#if q g(); #else { h(); } #end' },
			{ source: '#if q { g(); } #else h() #end', closed: '#if q { g(); } #else h(); #end' },
			{ source: 'for (i in s) #if q g(); #else h() #end', closed: 'for (i in s) #if q g(); #else h(); #end' },
			{ source: 'while (c) #if q g(); #else h() #end', closed: 'while (c) #if q g(); #else h(); #end' },
			{ source: 'if (c) #if q g(); #else h() #end', closed: 'if (c) #if q g(); #else h(); #end' },
			{ source: 'if (c) f(); else #if q g(); #else h() #end', closed: 'if (c) f(); else #if q g(); #else h(); #end' },
			{
				source: 'try { f(); } catch (e: E) #if q g(); #else h() #end',
				closed: 'try { f(); } catch (e: E) #if q g(); #else h(); #end'
			},
			{ source: '@:privateAccess #if q g(); #else h() #end', closed: '@:privateAccess #if q g(); #else h(); #end' }
		];
		for (body in bodies)
			Assert.equals(tight('switch (x) { case 1: ${body.closed} case _: }'), tight(switchOver(body.source)), body.source);
	}

	/** A region the grammar keeps as raw text has no branch to close: a mixed one refuses the switch. */
	@:pin('control')
	@:killer('M-SWITCH-MIXED-RAW-REGION-ACCEPTED')
	@:killer('M-SWITCH-RAW-REGION-TERMINATED-TWICE')
	@:killer('M-SWITCH-ABSENT-ELSE-ENDED')
	@:killer('M-SWITCH-NESTED-RAW-REGION-TAKEN-AS-CLOSED')
	public function testAMixedRawRegionRefusesTheSwitch(): Void {
		for (body in [
			'return #if q 1 #else 2; #end',
			'return #if q 1; #else 2 #end',
			'return #if q 1; #elseif r 3 #else 2; #end',
			'@:privateAccess #if q g() #else h(); #end',
			'#if r g(); #else return #if q 1 #else 2; #end #end',
			'#if r g(); #else y = #if q 1; #else 2 #end #end',
			'return #if q 1; #end',
			'return #if q #if r 1; #else 2 #end #else 3; #end',
			'#if q if (c) return #if r 1; #else 2; #end #else h() #end',
			'v = a #if q ; #else + 1; #end',
			'v = a #if q ; #else + 1 #end',
			'if (c) return #if q 1 #else 2; #end // why'
		]) Assert.isNull(switchOver(body), body);
	}

	/** A raw region of bare branches, of closed ones, or with code after it leaves the end of the body as clear as any other. */
	@:pin('control')
	@:killer('M-SWITCH-RAW-REGION-BEFORE-CODE-READ')
	@:killer('M-SWITCH-BODY-COMMENT-IN-HOST')
	@:killer('M-SWITCH-RAW-REGION-OPENER-LOST')
	@:killer('M-SWITCH-NESTED-RAW-REGION-READ-BY-LAST-TOKEN')
	public function testARawRegionOfOneFormKeepsTheSwitch(): Void {
		final bodies: Array<{ final source: String; final closed: String; }> = [
			{ source: 'v = a #if q + 2 #else + 1 #end', closed: 'v = a #if q + 2 #else + 1 #end;' },
			{ source: '#if q g(); #else h() #end // why', closed: '#if q g(); #else h(); #end // why' },
			{ source: 'return #if q 1; #else 2; #end', closed: 'return #if q 1; #else 2; #end' },
			{ source: '@:privateAccess #if q g(); #else h(); #end', closed: '@:privateAccess #if q g(); #else h(); #end' },
			{ source: 'return #if q #if r 1; #else 2; #end #else 3; #end', closed: 'return #if q #if r 1; #else 2; #end #else 3; #end' },
			{
				source: 'return #if q 1; #elseif r #if t 2; #else 4; #end #else 3; #end',
				closed: 'return #if q 1; #elseif r #if t 2; #else 4; #end #else 3; #end'
			},
			{
				source: '@:privateAccess #if q #if r g(); #else h(); #end #else h(); #end',
				closed: '@:privateAccess #if q #if r g(); #else h(); #end #else h(); #end'
			},
			{ source: 'return #if q #if r 1 #else 2 #end #else 3 #end', closed: 'return #if q #if r 1 #else 2 #end #else 3 #end;' },
			{ source: '#if q g(); if (c) #else h(); if (d) #end f()', closed: '#if q g(); if (c) #else h(); if (d) #end f();' },
			{
				source: '#if (r)return #if q 1; #else 2; #end #else g(); #end',
				closed: '#if (r) return #if q 1; #else 2; #end #else g(); #end'
			},
			{ source: 'if (c) return #if q 1; #else 2; #end f()', closed: 'if (c) return #if q 1; #else 2; #end f();' },
			{ source: '#if q if (c) g(); else #else f(); #end h()', closed: '#if q if (c) g(); else #else f(); #end h();' }
		];
		for (body in bodies)
			Assert.equals(tight('switch (x) { case 1: ${body.closed} case _: }'), tight(switchOver(body.source)), body.source);
	}

	/**
	 * A region, or a loop or `if` over one, with its terminator after the `#end` counts as closed beside a bare branch.
	 */
	@:pin('control')
	@:killer('M-SWITCH-LOOP-REGION-BODY-REOPENED')
	@:killer('M-SWITCH-SEPARATED-REGION-REOPENED')
	public function testARegionBodyClosedAfterItsEndIsClosed(): Void {
		for (body in [
			'#if r h() #end;',
			'z = #if r 1 #else 2 #end;',
			'for (i in s) #if r h() #end;',
			'while (c) #if r h() #end;',
			'if (c) #if r h() #end;',
			'if (c) f(); else #if r h() #end;',
			'try { f(); } catch (e: E) #if r h() #end;'
		]) {
			final region: String = '#if q $body #else g() #end';
			Assert.equals(tight('switch (x) { case 1: #if q $body #else g(); #end case _: }'), tight(switchOver(region)), body);
		}
	}

	/** The text of the switch whose only case runs `body`; null when it is refused. */
	private static function switchOver(body: String): Null<String> {
		final build: Constructs = sure(new HaxeQueryPlugin().constructs());
		return build.matching(copied(build, 'x', Expression), [{
			patterns: [copied(build, '1', Expression)],
			body: copied(build, body, Statements)
		}], null)?.text;
	}

	private static function copied(build: Constructs, source: String, kind: ConstructKind): Built {
		return sure(build.copied(source, new Span(0, source.length), kind));
	}

	/** `text` without its layout, which is the writer's own. */
	private static function tight(text: Null<String>): String {
		return ~/\s+/g.replace(text ?? '', '');
	}

	private static function sure<T>(value: Null<T>): T {
		if (value == null) throw 'the construct was refused';
		return value;
	}

}
