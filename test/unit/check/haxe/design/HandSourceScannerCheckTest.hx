package unit.check.haxe.design;

import anyparse.check.Check.DefaultOff;
import anyparse.check.LintConfig;
import anyparse.check.Linter;
import anyparse.check.Severity;
import anyparse.check.haxe.design.HandSourceScanner;

/**
 * The `hand-source-scanner` check: a loop that reads characters and compares two of {quote, backslash, comment opener,
 * `#if`}, or a quote beside a state local, or a bracket pair beside a depth counter moved both ways, is reported `Info`;
 * a loop that reads no character, names one feature, or keeps its state inside the iteration is not.
 */
class HandSourceScannerCheckTest extends Test {

	public function testQuoteAndBackslashAreReported(): Void {
		final vs: Array<Violation> = violations(
			'var i = 0; while (i < s.length) { final c = s.charCodeAt(i); if (c == 34) return i; if (c == 92) i++; i++; }'
		);
		Assert.equals(1, vs.length);
		Assert.equals('hand-source-scanner', vs[0].rule);
		Assert.equals(Severity.Info, vs[0].severity);
		Assert.isTrue(vs[0].message.indexOf('f compares characters with a quote and a backslash') == 0, vs[0].message);
		Assert.isTrue(vs[0].message.indexOf('AST node') != -1, vs[0].message);
	}

	/** A character is named by its literal as well as its code, and an opener or directive spelled whole counts. */
	public function testLiteralFormsAreNamed(): Void {
		Assert.equals(1, violations('for (i in 0...s.length) { if (s.charAt(i) == \'"\') k++; if (s.charAt(i) == \'\\\\\') k++; }').length);
		Assert.equals(1, violations('for (i in 0...s.length) { if (s.charAt(i) == "#") k++; if (s.substr(i, 2) == "//") k++; }').length);
	}

	/** One feature alone is a character class, not a scanner. */
	@:pin('control')
	@:killer('M-HSS-ONE-FEATURE-ENOUGH')
	public function testOneFeatureAloneIsLeftAlone(): Void {
		Assert.equals(0, violations('for (i in 0...s.length) { if (s.charCodeAt(i) == 34) k++; }').length);
		Assert.equals(0, violations('for (i in 0...s.length) { if (s.charCodeAt(i) == 92) k++; }').length);
	}

	/** Comparing the features without reading a character of a text is not a scan of one. */
	@:pin('control')
	@:killer('M-HSS-READ-UNREQUIRED')
	public function testALoopThatReadsNoCharacterIsLeftAlone(): Void {
		Assert.equals(0, violations('for (i in 0...n) { if (i == 34 || i == 92) k++; }').length);
	}

	@:pin('control')
	@:killer('M-HSS-STATE-FLAG-IGNORED')
	public function testAQuoteBesideAStateLocalIsReported(): Void {
		final vs: Array<Violation> =
			violations('var inQuote = false; for (i in 0...s.length) { if (s.charCodeAt(i) == 34) inQuote = !inQuote; }');
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('a quote and keeps its state in a variable') != -1, vs[0].message);
	}

	/** State born and dropped inside one iteration carries nothing from character to character. */
	@:pin('control')
	@:killer('M-HSS-STATE-DECLARED-IN-LOOP')
	public function testStateDeclaredInTheLoopIsLeftAlone(): Void {
		Assert.equals(0, violations('for (i in 0...s.length) { var q = false; if (s.charCodeAt(i) == 34) q = true; }').length);
	}

	@:pin('control')
	@:killer('M-HSS-DEPTH-IGNORED')
	public function testABracketPairBesideADepthCounterIsReported(): Void {
		final vs: Array<Violation> = violations(
			'var d = 0; for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 40) d++; else if (c == 41) d--; }'
		);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('a bracket pair and counts its depth in a variable') != -1, vs[0].message);
	}

	/** A counter that only grows is a position, and a pair without any counter is a test. */
	@:pin('control')
	@:killer('M-HSS-DEPTH-ONE-WAY')
	public function testACounterMovedOneWayIsLeftAlone(): Void {
		Assert.equals(
			0,
			violations('var d = 0; for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 40) d++; else if (c == 41) return; }')
				.length
		);
		Assert.equals(0, violations('for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 40 || c == 41) k = 0; }').length);
	}

	public function testAnInnerScannerIsReportedOnceAtTheOutermostLoop(): Void {
		Assert.equals(
			1,
			violations('for (j in 0...2) { for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 34) k++; if (c == 92) k++; } }')
				.length
		);
	}

	public function testNoFix(): Void {
		Assert.equals(
			0,
			CheckFixture.edits(
				new HandSourceScanner(), body('for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 34) k++; if (c == 92) k++; }')
			)
				.length
		);
	}

	public function testDefaultOff(): Void {
		Assert.notNull(Linter.byId('hand-source-scanner'));
		Assert.isTrue(Std.isOfType(new HandSourceScanner(), DefaultOff));
	}

	/** A file path holding an `allow` key is skipped; the key carries its reason as the value. */
	@:pin('control')
	@:killer('M-HSS-ALLOW-IGNORED')
	public function testAnAllowedPathIsSkipped(): Void {
		final config: LintConfig = LintConfig.parse('{"rules":{"hand-source-scanner":{"allow":{"query/Owner.hx":"it is the owner"}}}}');
		Assert.equals('config-excluded', new HandSourceScanner().skipReason('src/query/Owner.hx', config));
		Assert.isNull(new HandSourceScanner().skipReason('src/query/Other.hx', config));
		Assert.isNull(new HandSourceScanner().skipReason('src/query/Owner.hx', LintConfig.parse('{}')));
	}

	/** A character only emitted beside a compared one names nothing: the compare is what scans. */
	@:pin('control')
	@:killer('M-HSS-COMPARED-ONLY-STRING')
	public function testAnEmittedCharacterIsNotACompare(): Void {
		Assert.equals(0, violations('var o = ""; for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 92) o += \'"\'; }').length);
	}

	/** A number only assigned beside a compared character names nothing either. */
	@:pin('control')
	@:killer('M-HSS-COMPARED-ONLY-NUMBER')
	public function testANumberOnlyAssignedIsNotACompare(): Void {
		Assert.equals(0, violations('for (i in 0...s.length) { if (s.charCodeAt(i) == 92) k = 34; }').length);
	}

	@:pin('control')
	@:killer('M-HSS-CASE-PATTERN-IGNORED')
	public function testCaseValuesAreCompared(): Void {
		Assert.equals(1, violations('for (i in 0...s.length) { switch s.charCodeAt(i) { case 34: k++; case 92: k++; default: } }').length);
	}

	/** A `.code` read alone is a character read: no `charAt` / `charCodeAt` call stands beside it. */
	@:pin('control')
	@:killer('M-HSS-CODE-FIELD')
	public function testACodeReadAloneReadsACharacter(): Void {
		Assert.equals(1, violations('var c = n; for (i in 0...n) { if (c == \'"\'.code) k++; if (c == \'\\\\\'.code) k++; }').length);
	}

	/** The literal under a compared `.code` is itself compared. */
	@:pin('control')
	@:killer('M-HSS-CODE-PASSTHROUGH')
	public function testALiteralUnderACodeReadIsCompared(): Void {
		Assert.equals(
			1,
			violations('for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == \'"\'.code) k++; if (c == \'\\\\\'.code) k++; }')
				.length
		);
	}

	@:pin('control')
	@:killer('M-HSS-POSTDECR-KIND')
	public function testAPostfixDecrementIsSteppingDown(): Void {
		Assert.equals(1, violations(depth('d++', 'd--')).length);
	}

	@:pin('control')
	@:killer('M-HSS-PREDECR-KIND')
	public function testAPrefixDecrementIsSteppingDown(): Void {
		Assert.equals(1, violations(depth('d++', '--d')).length);
	}

	@:pin('control')
	@:killer('M-HSS-SUB-ASSIGN-KIND')
	public function testASubtractionAssignmentIsSteppingDown(): Void {
		Assert.equals(1, violations(depth('d++', 'd -= 1')).length);
	}

	@:pin('control')
	@:killer('M-HSS-ADD-ASSIGN-ONE')
	public function testAnAdditionAssignmentIsSteppingUp(): Void {
		Assert.equals(1, violations(depth('d += 1', 'd--')).length);
	}

	/** Stepping by more than one is not a depth counter. */
	public function testASteppingByTwoIsNoDepth(): Void {
		Assert.equals(0, violations(depth('d += 2', 'd -= 2')).length);
	}

	@:pin('control')
	@:killer('M-HSS-OPENERS-LITERAL')
	public function testASpelledOpenerIsNamed(): Void {
		Assert.equals(1, violations(beside('s.substr(i, 2) == "/*"')).length);
	}

	@:pin('control')
	@:killer('M-HSS-DIRECTIVES-LITERAL')
	public function testASpelledDirectiveIsNamed(): Void {
		Assert.equals(1, violations(beside('s.substr(i, 3) == "#if"')).length);
	}

	@:pin('control')
	@:killer('M-HSS-SLASH-STAR')
	public function testASlashBesideAStarIsAnOpener(): Void {
		Assert.equals(1, violations(beside('c == 47 && s.charCodeAt(i + 1) == 42')).length);
	}

	/** Two compared slashes spell `//`; one is a path separator and names nothing. */
	@:pin('control')
	@:killer('M-HSS-DOUBLE-SLASH')
	public function testTwoComparedSlashesAreAnOpener(): Void {
		Assert.equals(1, violations(beside('c == 47 && s.charCodeAt(i + 1) == 47')).length);
		Assert.equals(0, violations(beside('c == 47')).length);
	}

	public function testAHexCodeIsNamed(): Void {
		Assert.equals(
			1, violations('for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 0x22) k++; if (c == 0x5c) k++; }').length
		);
	}

	/** A finding names the node or the declaration that knows the construct, never a hand-written owner. */
	@:pin('control')
	@:killer('M-HSS-MESSAGE-NAMES-OWNER')
	public function testTheMessageNamesNoHandWrittenOwner(): Void {
		final vs: Array<Violation> = violations('source.indexOf("(");');
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('AST node or the grammar declaration') != -1, vs[0].message);
		Assert.equals(-1, vs[0].message.indexOf('LexicalRegions'), vs[0].message);
	}

	/** A search of source text for a piece of syntax is a scan: the text is the source name or a window cut from one. */
	@:pin('control')
	@:killer('M-HSS-SEARCH-IGNORED')
	public function testASyntaxSearchOfSourceTextIsReported(): Void {
		final vs: Array<Violation> = violations('final at = source.indexOf(\'(\');');
		Assert.equals(1, vs.length);
		Assert.equals('hand-source-scanner', vs[0].rule);
		Assert.equals(Severity.Info, vs[0].severity);
		Assert.isTrue(vs[0].message.indexOf('f searches source text for `(` by hand') == 0, vs[0].message);
		Assert.equals(1, violations('final at = src.lastIndexOf("=>");').length);
		Assert.equals(1, violations('final at = source.indexOf("//");').length);
	}

	@:pin('control')
	@:killer('M-HSS-WINDOW-IGNORED')
	public function testAWindowCutFromATextIsSourceText(): Void {
		Assert.equals(1, violations('final at = s.substring(a, b).indexOf(":");').length);
		Assert.equals(1, violations('final at = s.substr(a, b).lastIndexOf("=");').length);
	}

	/** A dot, a newline or a name is not a piece of syntax: the search reads a path or a line, not source. */
	@:pin('control')
	@:killer('M-HSS-NEEDLE-ANY')
	public function testASearchForAnythingButSyntaxIsLeftAlone(): Void {
		Assert.equals(0, violations('final at = source.indexOf(".");').length);
		Assert.equals(0, violations('final at = source.indexOf("\\n");').length);
		Assert.equals(0, violations('final at = source.indexOf("class");').length);
		Assert.equals(0, violations('final at = source.indexOf(needle);').length);
	}

	@:pin('control')
	@:killer('M-HSS-RECEIVER-ANY')
	public function testASearchOfATextThatIsNoSourceIsLeftAlone(): Void {
		Assert.equals(0, violations('final at = path.indexOf("(");').length);
		Assert.equals(0, violations('final at = s.indexOf("(");').length);
		Assert.equals(0, violations('final at = source.contains("(");').length);
	}

	/** A search inside a loop that is no scanner is still a search of source text: the walk descends into it. */
	@:pin('control')
	@:killer('M-HSS-UNFLAGGED-LOOP-NOT-DESCENDED')
	public function testASearchInsideAnUnflaggedLoopIsReported(): Void {
		final vs: Array<Violation> = violations('for (i in 0...n) { k += source.indexOf(\'(\'); }');
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('searches source text for `(`') != -1, vs[0].message);
	}

	/** A scanner loop carries one finding as the loop; the search it holds is not a second one. */
	@:pin('control')
	@:killer('M-HSS-SCANNER-LOOP-DESCENDS')
	public function testASearchInsideAScannerLoopIsReportedOnceAsTheLoop(): Void {
		final vs: Array<Violation> = violations(
			'for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 34) k++; if (c == 92) k += source.indexOf(\'(\'); }'
		);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('compares characters with a quote and a backslash') != -1, vs[0].message);
	}

	/** A name held in a variable searched in a text, the hit's neighbour read as a character, derived positions included. */
	@:pin('control')
	@:killer('M-HSS-NAME-SEARCH-REPORTED')
	public function testANameSearchWithANeighbourReadIsReported(): Void {
		final vs: Array<Violation> =
			violations('final at = s.indexOf(n); final before = at > 0 ? s.charCodeAt(at - 1) : 0; if (before == 95) k++;');
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('searches a text for a name held in a variable') != -1, vs[0].message);
	}

	@:pin('control')
	@:killer('M-HSS-NAME-SEARCH-SPREADS')
	public function testAPositionDerivedFromTheHitIsFollowed(): Void {
		Assert.equals(1, violations('final at = s.indexOf(n); final end = at + n.length; if (s.charCodeAt(end) == 95) k++;').length);
	}

	/** An occurrence test reads no neighbour. */
	@:pin('control')
	@:killer('M-HSS-NAME-SEARCH-NEEDS-HOLDER')
	public function testABareNameSearchIsLeftAlone(): Void {
		Assert.equals(0, violations('if (s.indexOf(n) >= 0) k++; if (s.charCodeAt(k) == 95) k++;').length);
	}

	/** A character read at a fixed index is not a test of the hit's neighbours. */
	@:pin('control')
	@:killer('M-HSS-NAME-READ-TIED-TO-HIT')
	public function testAReadNotIndexedOffTheHitIsLeftAlone(): Void {
		Assert.equals(0, violations('final at = s.indexOf(n); if (at >= 0 && s.charCodeAt(0) == 95) k++;').length);
	}

	@:pin('control')
	@:killer('M-HSS-NAME-NEEDLE-IS-VARIABLE')
	public function testALiteralNeedleBesideAReadIsLeftAlone(): Void {
		Assert.equals(0, violations('final at = s.indexOf("word"); if (s.charCodeAt(at) == 95) k++;').length);
	}

	/** A constant marker is not a name the function was asked about. */
	@:pin('control')
	@:killer('M-HSS-NAME-NEEDLE-MUST-BE-BOUND')
	public function testAConstantNeedleIsLeftAlone(): Void {
		Assert.equals(0, violations('final at = s.indexOf(MARK); if (s.charCodeAt(at - 1) == 95) k++;').length);
	}

	/** One character searched is a membership test. */
	@:pin('control')
	@:killer('M-HSS-NAME-NEEDLE-NOT-A-CHARACTER')
	public function testACharacterNeedleIsLeftAlone(): Void {
		Assert.equals(0, violations('final c = s.charAt(0); final at = s.indexOf(c); if (s.charCodeAt(at + 1) == 95) k++;').length);
	}

	@:pin('control')
	@:killer('M-HSS-NAME-RECEIVER-NOT-LITERAL')
	public function testASearchOverALiteralIsLeftAlone(): Void {
		Assert.equals(0, violations('final at = "abc".indexOf(n); if (s.charCodeAt(at) == 95) k++;').length);
	}

	/** `nameSearchAllow` silences the name search of the file only; the older shapes stay reported and `allow` stays separate. */
	@:pin('control')
	@:killer('M-HSS-NAME-ALLOW-KEY-READ')
	public function testNameSearchAllowSilencesTheNameSearch(): Void {
		final rule: HandSourceScanner = allowing('nameSearchAllow');
		Assert.equals(0, CheckFixture.violations(rule, body('final at = s.indexOf(n); if (s.charCodeAt(at - 1) == 95) k++;')).length);
	}

	@:pin('control')
	@:killer('M-HSS-NAME-ALLOW-KEY-SEPARATE')
	public function testNameSearchAllowKeepsOlderShapesReported(): Void {
		final rule: HandSourceScanner = allowing('nameSearchAllow');
		Assert.isNull(rule.skipReason('C.hx', LintConfig.parse('{"rules":{"hand-source-scanner":{"nameSearchAllow":{"C.hx":"census"}}}}')));
		final quoteLoop: String =
			'var i = 0; while (i < s.length) { final c = s.charCodeAt(i); if (c == 34) return i; if (c == 92) i++; i++; }';
		Assert.equals(1, CheckFixture.violations(rule, body(quoteLoop)).length);
	}

	/** Under `patternScope` a regex literal is reported, its message spelling the pattern. */
	@:pin('control')
	@:killer('M-HSS-REGEX-IGNORED')
	public function testARegexLiteralInThePatternScopeIsReported(): Void {
		final vs: Array<Violation> = CheckFixture.violations(allowing('patternScope'), body('if (~/^total: ([0-9]+)/.match(s)) k++;'));
		Assert.equals(1, vs.length);
		Assert.equals(Severity.Info, vs[0].severity);
		Assert.isTrue(vs[0].message.indexOf('f matches text against the regex `~/^total: ([0-9]+)/` by hand') == 0, vs[0].message);
	}

	@:pin('control')
	@:killer('M-HSS-REGEX-NEW-IGNORED')
	public function testARegexConstructionInThePatternScopeIsReported(): Void {
		final vs: Array<Violation> = CheckFixture.violations(
			allowing('patternScope'), body("final r = new EReg('^a(b)', 'g'); if (r.match(s)) k++;")
		);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf("f matches text against the regex `'^a(b)', 'g'` by hand") == 0, vs[0].message);
	}

	/** The message spells the pattern, so the lint gate counts a changed regex as a new finding, not the old one moved. */
	@:pin('control')
	@:killer('M-HSS-REGEX-UNSPELLED')
	public function testTwoPatternsAreTwoFindings(): Void {
		final a: Array<Violation> = CheckFixture.violations(allowing('patternScope'), body('if (~/^a/.match(s)) k++;'));
		final b: Array<Violation> = CheckFixture.violations(allowing('patternScope'), body('if (~/^b/.match(s)) k++;'));
		Assert.equals(1, a.length);
		Assert.equals(1, b.length);
		Assert.notEquals(a[0].message, b[0].message);
	}

	/** A `startsWith` test for a literal holding a colon or a blank reads the label of a line of some tool's output. */
	@:pin('control')
	@:killer('M-HSS-LABEL-IGNORED')
	public function testALabelledLinePrefixInThePatternScopeIsReported(): Void {
		final rule: HandSourceScanner = allowing('patternScope');
		final vs: Array<Violation> = CheckFixture.violations(rule, body("if (s.startsWith('resumed:')) k++;"));
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('f tests a line for the label `resumed:` by hand') == 0, vs[0].message);
		Assert.equals(1, CheckFixture.violations(rule, body("if (StringTools.startsWith(s, 'auto control ')) k++;")).length);
	}

	/** A path prefix or a flag prefix holds no colon and no blank: it is no label. */
	@:pin('control')
	@:killer('M-HSS-LABEL-ANY-PREFIX')
	public function testAPathOrFlagPrefixIsLeftAlone(): Void {
		final source: String = body("if (s.startsWith('src/') || s.startsWith('--')) k++;");
		Assert.equals(0, CheckFixture.violations(allowing('patternScope'), source).length);
	}

	/** Outside `patternScope` neither a regex nor a labelled prefix is reported. */
	@:pin('control')
	@:killer('M-HSS-PATTERN-SCOPE-FORCED')
	public function testOutsideThePatternScopeAPatternIsLeftAlone(): Void {
		final source: String = body("if (~/^total: ([0-9]+)/.match(s) || s.startsWith('resumed:')) k++;");
		Assert.equals(0, CheckFixture.violations(new HandSourceScanner(), source).length);
		Assert.equals(0, CheckFixture.violations(allowing('nameSearchAllow'), source).length);
	}

	/** The shapes review caught past the gate: a labelled output line, a regex over command arguments, regexes over transcript rows. */
	@:pin('control')
	@:killer('M-HSS-REGEX-IGNORED')
	public function testTheReviewedShapesAreReported(): Void {
		final rule: HandSourceScanner = allowing('patternScope');
		final resumed: String = "final resumed = s.split('\\n').filter(line -> line.startsWith('resumed:'));";
		final editor: String = 'final a = [s]; if (a.exists(arg -> ~/^(?:-[pn]*i|--in-place)/.match(arg))) k++;';
		final rows: String = 'final rowRe = ~/^([ \\t]+)([A-Za-z_][A-Za-z0-9_.]*):/; final classRe = ~/^[A-Za-z_][A-Za-z0-9_.]*/;';
		Assert.equals(1, CheckFixture.violations(rule, body(resumed)).length);
		Assert.equals(1, CheckFixture.violations(rule, body(editor)).length);
		Assert.equals(2, CheckFixture.violations(rule, body(rows)).length);
	}

	/** A construction of another type is no regex, and a static call on the regex type constructs none. */
	@:pin('control')
	@:killer('M-HSS-REGEX-NEW-ANY-TYPE')
	@:killer('M-HSS-REGEX-NEW-ANY-KIND')
	public function testAnotherConstructionOrAStaticRegexCallIsLeftAlone(): Void {
		final rule: HandSourceScanner = allowing('patternScope');
		Assert.equals(0, CheckFixture.violations(rule, body('final b = new StringBuf(); b.add(s);')).length);
		Assert.equals(0, CheckFixture.violations(rule, body('final e = EReg.escape(s);')).length);
	}

	/** Only a `startsWith` call tests a label: another call with a label argument, or a method reference beside one, is not. */
	@:pin('control')
	@:killer('M-HSS-LABEL-ANY-CALL')
	@:killer('M-HSS-LABEL-CALL-ONLY')
	public function testAnotherCallBesideALabelIsLeftAlone(): Void {
		final rule: HandSourceScanner = allowing('patternScope');
		Assert.equals(0, CheckFixture.violations(rule, body('if (s.endsWith(\'total: \')) k++;')).length);
		Assert.equals(0, CheckFixture.violations(rule, body('final pair = [s.startsWith, \'total: \'];')).length);
	}

	@:pin('control')
	@:killer('M-HSS-PATTERN-SCOPE-UNACCEPTED')
	public function testPatternScopeIsAnAcceptedOption(): Void {
		Assert.isTrue(new HandSourceScanner().acceptedOptions().contains('patternScope'));
	}

	/** The options argument is part of the pattern: a flags-only edit is a new message, an unchanged construction the same one. */
	@:pin('control')
	@:killer('M-HSS-REGEX-NEW-OPTIONS-UNSPELLED')
	public function testAConstructionsOptionsAreSpelled(): Void {
		final rule: HandSourceScanner = allowing('patternScope');
		final before: Array<Violation> = CheckFixture.violations(rule, body('final r = new EReg(\'^a\', \'g\');'));
		final same: Array<Violation> = CheckFixture.violations(rule, body('final r = new EReg(\'^a\', \'g\');'));
		final flags: Array<Violation> = CheckFixture.violations(rule, body('final r = new EReg(\'^a\', \'i\');'));
		Assert.equals(before[0].message, same[0].message);
		Assert.notEquals(before[0].message, flags[0].message);
	}

	/** A regex or a label added inside a reported scanner loop is a finding of its own; the loop stays one report. */
	@:pin('control')
	@:killer('M-HSS-PATTERNS-UNDER-LOOP-UNREAD')
	@:killer('M-HSS-PATTERNS-UNDER-LOOP-UNSCOPED')
	public function testAPatternInsideAReportedLoopIsItsOwnFinding(): Void {
		final rule: HandSourceScanner = allowing('patternScope');
		final head: String = 'var i = 0; while (i < s.length) { final c = s.charCodeAt(i); if (c == 34) return i; if (c == 92) i++; ';
		final before: Array<Violation> = CheckFixture.violations(rule, body('${head}i++; }'));
		final after: Array<Violation> = CheckFixture.violations(
			rule, body('${head}if (~/^total:/.match(s) || s.startsWith(\'resumed:\')) k++; i++; }')
		);
		final messages: String = after.map(v -> v.message).join('\n');
		Assert.equals(1, before.length);
		Assert.equals(3, after.length);
		Assert.equals(before[0].message, after[0].message);
		Assert.isTrue(messages.indexOf('the regex `~/^total:/`') != -1, messages);
		Assert.isTrue(messages.indexOf('the label `resumed:`') != -1, messages);
		Assert.equals(1, CheckFixture.violations(new HandSourceScanner(), body('${head}if (~/^total:/.match(s)) k++; i++; }')).length);
	}

	/** A pattern in a local function inside a reported loop is filed under that function, as everywhere else. */
	@:pin('control')
	@:killer('M-HSS-PATTERNS-UNDER-LOOP-FN-NAME')
	public function testAPatternInsideAReportedLoopNamesItsFunction(): Void {
		final loop: String = 'var i = 0; while (i < s.length) { final c = s.charCodeAt(i); if (c == 34) return i; if (c == 92) i++; '
			+ 'function g() return ~/^total:/.match(s); i++; }';
		final vs: Array<Violation> = CheckFixture.violations(allowing('patternScope'), body(loop));
		Assert.equals(2, vs.length);
		Assert.isTrue(vs[1].message.indexOf('g matches text against the regex `~/^total:/`') == 0, vs[1].message);
	}

	private function body(statements: String): String {
		return 'class C {\n\tfunction f(s:String, n:Int):Int {\n\t\tvar k = 0;\n\t\t$statements\n\t\treturn k;\n\t}\n}';
	}

	private function violations(statements: String): Array<Violation> {
		return CheckFixture.violations(new HandSourceScanner(), body(statements));
	}

	/** A loop comparing `(` and `)` that steps a counter `up` on one and `down` on the other. */
	private function depth(up: String, down: String): String {
		return 'var d = 0; for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 40) $up; else if (c == 41) $down; }';
	}

	/** A loop comparing a quote and, beside it, the `test`. */
	private function beside(test: String): String {
		return 'for (i in 0...s.length) { final c = s.charCodeAt(i); if (c == 34) k++; if ($test) k++; }';
	}

	private function allowing(key: String): HandSourceScanner {
		final rule: HandSourceScanner = new HandSourceScanner();
		final config: LintConfig = LintConfig.parse('{"rules":{"hand-source-scanner":{"$key":{"C.hx":"census"}}}}');
		rule.setConfigResolver(_ -> config);
		return rule;
	}

}
