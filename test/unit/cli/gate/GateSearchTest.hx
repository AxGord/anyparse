package unit.cli.gate;

import anyparse.query.cli.gate.GateSearch;

@:nullSafety(Strict) class GateSearchTest extends Test {

	@:pin('control')
	@:killer('M-GATE-SEARCH-LONG-EXPLICIT-PATTERN', 'M-GATE-SEARCH-SHORT-EXPLICIT-PATTERN', 'M-GATE-SEARCH-LONG-ACCUMULATE',
		'M-GATE-SEARCH-SHORT-ACCUMULATE', 'M-GATE-SEARCH-TERMINATOR', 'M-GATE-SEARCH-EXPLICIT-SHORT-FILE',
		'M-GATE-SEARCH-EXPLICIT-LONG-FILE', 'M-GATE-SEARCH-ATTACHED-SHORT', 'M-GATE-SEARCH-SHORT-RECURSIVE', 'M-GATE-SEARCH-SHORT-HIDDEN',
		'M-GATE-SEARCH-PATHSPEC-MAGIC', 'M-GATE-SEARCH-PATHSPEC-EXCLUDE', 'M-GATE-SEARCH-NEGATIVE-GLOB', 'M-GATE-SEARCH-LONG-RECURSIVE',
		'M-GATE-SEARCH-LONG-EXCLUDE-DIR', 'M-GATE-SEARCH-LONG-EXCLUDE', 'M-GATE-SEARCH-LONG-TYPE', 'M-GATE-SEARCH-LONG-TYPE-NOT',
		'M-GATE-SEARCH-LONG-HIDDEN', 'M-GATE-SEARCH-LONG-FILES')
	public function testParseOptions(): Void {
		final grep: GateSearchSpec = parse('grep', [
			'-rnefoo',
			'--include=*.hx',
			'--include',
			'*.json',
			'--exclude',
			'skip.*',
			'--exclude-dir=vendor',
			'-n',
			'--',
			'-dir',
			'--unknown',
			'-'
		]);
		Assert.same(['-dir', '--unknown', '-'], grep.operands);
		Assert.same(['*.hx', '*.json'], grep.includes);
		Assert.same(['skip.*'], grep.excludes);
		Assert.same(['vendor'], grep.excludeDirs);
		Assert.isTrue(grep.recursive);
		Assert.isTrue(grep.hidden);
		Assert.isFalse(parse('grep', ['-n', 'x', '.']).recursive);
		Assert.isTrue(parse('grep', ['-R', 'x', '.']).recursive);
		Assert.isTrue(parse('grep', ['--recursive', 'x', '.']).recursive);
		Assert.isTrue(parse('grep', ['--dereference-recursive', 'x', '.']).recursive);
		Assert.same(['-file'], parse('grep', ['--', 'x', '-file']).operands);
		Assert.same(['-'], parse('grep', ['x', '-']).operands);
		Assert.same(['x', '.'], parse('grep', ['-fpatterns', 'x', '.']).operands);
		Assert.same(['.'], parse('grep', ['-e', 'x', '.']).operands);
		Assert.same(['.'], parse('grep', ['--file', 'patterns', '.']).operands);
		Assert.same(['.'], parse('grep', ['--regexp=x', '--color', '.']).operands);
		Assert.same(['.'], parse('grep', ['--color', 'x', '.']).operands);
		Assert.same(['.'], parse('grep', ['--color=always', 'x', '.']).operands);
		Assert.same(['.'], parse('grep', ['--label', 'stdin', 'x', '.']).operands);
		Assert.same(['.'], parse('grep', ['-A2', 'x', '.']).operands);
		Assert.same(['.'], parse('grep', ['-B', '2', 'x', '.']).operands);
		Assert.same([], parse('grep', ['-e']).operands);
		Assert.same([], parse('grep', ['--regexp']).operands);

		final rg: GateSearchSpec = parse('rg', [
			'-ug*.hx',
			'-g',
			'!Drop.hx',
			'--glob=*.json',
			'--iglob',
			'*.md',
			'-thx',
			'-T',
			'markdown',
			'--type=json',
			'--type-not',
			'ts',
			'-e',
			'x',
			'.'
		]);
		Assert.same(['.'], rg.operands);
		Assert.same(['*.hx', '*.json', '*.md'], rg.includes);
		Assert.same(['Drop.hx'], rg.excludes);
		Assert.same(['hx', 'json'], rg.types);
		Assert.same(['markdown', 'ts'], rg.typesNot);
		Assert.isTrue(rg.recursive);
		Assert.isTrue(rg.hidden);
		Assert.isFalse(parse('rg', ['-in', 'x', '.']).hidden);
		Assert.isTrue(parse('rg', ['--hidden', 'x', '.']).hidden);
		Assert.same(['.'], parse('rg', ['-r', 'replacement', 'x', '.']).operands);
		final files: GateSearchSpec = parse('rg', ['--files', '--glob', '*.hx', '.']);
		Assert.isTrue(files.listOnly);
		Assert.same(['.'], files.operands);

		final ag: GateSearchSpec = parse('ag', ['-G', 'files', 'x', 'src']);
		final ack: GateSearchSpec = parse('ack', ['-Gfiles', 'x', 'src']);
		for (spec in [ag, ack]) {
			Assert.isTrue(spec.recursive);
			Assert.isFalse(spec.hidden);
			Assert.same(['src'], spec.operands);
		}
		Assert.same(['files', 'x', 'src'], parse('grep', ['-G', 'pattern', 'files', 'x', 'src']).operands);
		Assert.isFalse(parse('ag', ['-u', 'x', '.']).hidden);
		Assert.isFalse(parse('ack', ['-u', 'x', '.']).hidden);

		final git: GateSearchSpec = parse('grep', ['x', '--', 'src', ':!One.hx', ':^Two.hx', ':(exclude)Three.hx', ':(top)ignored'], true);
		Assert.isTrue(git.recursive);
		Assert.isTrue(git.hidden);
		Assert.same(['src'], git.operands);
		Assert.same(['One.hx', 'Two.hx', 'Three.hx'], git.excludes);
	}

	@:pin('control')
	@:killer('M-GATE-SEARCH-STDIN', 'M-GATE-SEARCH-LIST-ONLY-REACH', 'M-GATE-SEARCH-STDIN-OPERAND', 'M-GATE-SEARCH-WORKTREE-JSON',
		'M-GATE-SEARCH-SCRATCH', 'M-GATE-SEARCH-DIR-RECURSION', 'M-GATE-SEARCH-GLOB-IS-BROAD', 'M-GATE-SEARCH-BROAD-PERSISTS',
		'M-GATE-SEARCH-SOURCE-FIRST', 'M-GATE-SEARCH-GLOB-BASENAME', 'M-GATE-SEARCH-REACH-HIDDEN', 'M-GATE-SEARCH-REACH-EXCLUDE-DIRS')
	public function testReachAndFinding(): Void {
		final fixture: String = CliFixture.writeTree('gate_search_reach', [
			{ name: 'project/.git/HEAD', source: '' },
			{ name: 'project/src/Keep.hx', source: '' },
			{ name: 'project/src/Drop.hx', source: '' },
			{ name: 'project/src/-', source: '' },
			{ name: 'project/config.json', source: '' },
			{ name: 'project/excluded/vendor/Only.hx', source: '' },
			{ name: 'project/hidden/.nested/Only.hx', source: '' },
			{ name: 'outside/External.hx', source: '' },
			{ name: 'outside/external.json', source: '' },
			{ name: 'scratch/Temporary.hx', source: '' },
			{ name: 'scratch/task.output', source: '' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final root: String = FileIdentity.realPath(fixture);
			final cwd: String = '$root/project';
			final paths: GatePaths = new GatePaths(cwd, ['$root/scratch']);
			paths.resolveRoots();
			final one: GateSearchSpec = parse('grep', ['x', 'src/Keep.hx']);
			Assert.same({ files: ['$cwd/src/Keep.hx'], broad: false }, GateSearch.searchReach(one, '.hx', paths, false));
			Assert.same({ files: ['$cwd/src/Keep.hx'], broad: false }, GateSearch.searchReach(one, '.hx', paths, true));
			final glob: GateSearchSpec = parse('grep', ['x', 'src/K*.hx', 'src/Drop.hx']);
			Assert.same({
				files: ['$cwd/src/Keep.hx', '$cwd/src/Drop.hx'],
				broad: true
			}, GateSearch.searchReach(glob, '.hx', paths, false));
			final filtered: GateSearchSpec = parse('rg', ['-g', 'src/*.hx', '-g', '!Drop.hx', 'x', 'src/*.hx']);
			Assert.same({ files: ['$cwd/src/Keep.hx'], broad: true }, GateSearch.searchReach(filtered, '.hx', paths, false));
			final recursive: GateSearchSpec = parse('grep', ['-r', 'x', 'excluded']);
			final excluded: GateSearchSpec = parse('grep', ['-r', '--exclude-dir=vendor', 'x', 'excluded']);
			Assert.same({ files: [], broad: true }, GateSearch.searchReach(recursive, '.hx', paths, false));
			Assert.same({ files: [], broad: false }, GateSearch.searchReach(excluded, '.hx', paths, false));
			final hiddenDefault: GateSearchSpec = parse('rg', ['x', 'hidden']);
			final withHidden: GateSearchSpec = parse('rg', ['--hidden', 'x', 'hidden']);
			Assert.same({ files: [], broad: false }, GateSearch.searchReach(hiddenDefault, '.hx', paths, false));
			Assert.same({ files: [], broad: true }, GateSearch.searchReach(withHidden, '.hx', paths, false));
			final implicit: GateSearchSpec = parse('rg', ['x']);
			Assert.same({ files: [], broad: true }, GateSearch.searchReach(implicit, '.hx', paths, false));
			Assert.same(GateFinding.SourceSearch({ files: [], broad: true }), GateSearch.searchFinding(implicit, paths, false));
			Assert.isNull(GateSearch.searchFinding(implicit, paths, true));
			Assert.isNull(GateSearch.searchFinding(parse('grep', ['x']), paths, false));
			Assert.isNull(GateSearch.searchFinding(parse('grep', ['x', 'src']), paths, false));
			Assert.isNull(GateSearch.searchFinding(parse('rg', ['--files', '.']), paths, false));
			Assert.isNull(GateSearch.searchFinding(parse('grep', ['x', 'Missing.hx']), paths, false));
			final src: GatePaths = new GatePaths('$cwd/src', []);
			src.resolveRoots();
			Assert.same({ files: [], broad: false }, GateSearch.searchReach(parse('grep', ['x', '-']), '', src, false));

			final both: GateSearchSpec = parse('grep', ['x', 'config.json', 'src/Keep.hx']);
			Assert.same(
				GateFinding.SourceSearch({ files: ['$cwd/src/Keep.hx'], broad: false }), GateSearch.searchFinding(both, paths, false)
			);
			Assert.same(GateFinding.ProjectJson, GateSearch.searchFinding(parse('grep', ['x', 'config.json']), paths, false));
			Assert.same(GateFinding.ProjectJson, GateSearch.searchFinding(parse('rg', ['-tjson', 'x']), paths, false));
			Assert.isNull(GateSearch.searchFinding(parse('grep', ['x', '../outside/external.json']), paths, false));
			Assert.same(
				GateFinding.SourceSearch({ files: ['$root/outside/External.hx'], broad: false }),
				GateSearch.searchFinding(parse('grep', ['x', '../outside/External.hx']), paths, false)
			);
			Assert.isNull(GateSearch.searchFinding(parse('grep', ['x', '../scratch/Temporary.hx']), paths, false));
			final output: String = '$root/scratch/task.output';
			final taskOutput: GateSearchSpec = grepLine('grep -n x "$output"');
			final withoutScratch: GatePaths = new GatePaths(cwd, []);
			withoutScratch.resolveRoots();
			Assert.same([output], withoutScratch.substituteAll(taskOutput.operands).map(withoutScratch.resolve));
			Assert.same({ files: [output], broad: false }, GateSearch.searchReach(taskOutput, '.output', withoutScratch, false));
			Assert.same({ files: [], broad: false }, GateSearch.searchReach(taskOutput, '.output', paths, false));

			paths.observe(GateAstReader.parse('TARGET=src/Keep.hx')[0][0], null);
			final variable: GateSearchSpec = parse('grep', ['x', '$$TARGET']);
			Assert.same(['$cwd/src/Keep.hx'], GateSearch.searchReach(variable, '.hx', paths, false).files);
		});
	}

	@:pin('control')
	@:killer('M-GATE-SEARCH-INCLUDE')
	public function testQuotedIncludeCommands(): Void {
		final fixture: String = CliFixture.writeTree('gate_search_include', [
			{ name: '.git/HEAD', source: '' },
			{ name: '.claude/workflows/config.yaml', source: 'x' },
			{ name: '.claude/workflows/README.md', source: 'x' },
			{ name: '.claude/workflows/Blocked.hx', source: 'x' },
			{ name: '.claude/workflows/settings.json', source: 'x' },
			{ name: 'tool.sh', source: 'settings.json' },
			{ name: 'tool.ts', source: 'settings.json' },
			{ name: 'tool.hx', source: 'settings.json' },
			{ name: 'settings.json', source: '{}' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final paths: GatePaths = new GatePaths(fixture, []);
			paths.resolveRoots();
			final workflows: GateSearchSpec = grepLine("grep -rn --include='*.yaml' --include='*.md' -e 'x' .claude/workflows/");
			Assert.same(['*.yaml', '*.md'], workflows.includes);
			Assert.same(['.claude/workflows/'], workflows.operands);
			Assert.isNull(GateSearch.searchFinding(workflows, paths, false));
			final scripts: GateSearchSpec = grepLine("grep -rn --include='*.sh' --include='*.ts' -e 'settings.json' .");
			Assert.same(['*.sh', '*.ts'], scripts.includes);
			Assert.same(['.'], scripts.operands);
			Assert.isNull(GateSearch.searchFinding(scripts, paths, false));
		});
	}

	@:pin('control')
	@:killer('M-GATE-SEARCH-TYPE-ALLOW', 'M-GATE-SEARCH-TYPE-DENY', 'M-GATE-SEARCH-EXT-HAXE', 'M-GATE-SEARCH-EXT-JSON',
		'M-GATE-SEARCH-EXT-MARKDOWN', 'M-GATE-SEARCH-EXT-JAVASCRIPT', 'M-GATE-SEARCH-EXT-TYPESCRIPT', 'M-GATE-SEARCH-EXT-PYTHON',
		'M-GATE-SEARCH-EXT-YAML', 'M-GATE-SEARCH-EXT-TEXT', 'M-GATE-SEARCH-EXT-SHELL', 'M-GATE-SEARCH-EXT-UNKNOWN')
	public function testTypeExtensions(): Void {
		final cases: Map<String, Array<String>> = [
			'haxe' => ['.hx'],
			'hx' => ['.hx'],
			'json' => ['.json'],
			'md' => ['.md', '.markdown'],
			'markdown' => ['.md', '.markdown'],
			'js' => ['.js', '.mjs', '.cjs'],
			'ts' => ['.ts', '.tsx'],
			'py' => ['.py'],
			'yaml' => ['.yaml', '.yml'],
			'txt' => ['.txt'],
			'sh' => ['.sh']
		];
		final fixture: String = CliFixture.writeTree('gate_search_types', [
			for (exts in cases) for (ext in exts) { name: 'match$ext', source: '' }
		].concat([{ name: 'other.bin', source: '' }, { name: '.git/HEAD', source: '' }]));
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final root: String = FileIdentity.realPath(fixture);
			final paths: GatePaths = new GatePaths(root, []);
			paths.resolveRoots();
			for (type => extensions in cases) {
				final positive: GateSearchSpec = parse('rg', ['-t$type', 'x', 'match.*', 'other.bin']);
				final negative: GateSearchSpec = parse('rg', ['-T$type', 'x', 'match.*', 'other.bin']);
				for (ext in extensions) {
					Assert.same(['$root/match$ext'], GateSearch.searchReach(positive, ext, paths, false).files);
					Assert.same([], GateSearch.searchReach(negative, ext, paths, false).files);
				}
				Assert.same([], GateSearch.searchReach(positive, '.bin', paths, false).files);
				Assert.same(['$root/other.bin'], GateSearch.searchReach(negative, '.bin', paths, false).files);
			}
			for (flag in ['-t', '-T']) {
				final unknown: GateSearchSpec = parse('rg', [flag, 'unknown', 'x', 'other.bin']);
				Assert.same(['$root/other.bin'], GateSearch.searchReach(unknown, '.bin', paths, false).files);
			}
		});
	}

	private function grepLine(line: String): GateSearchSpec {
		final words: Array<String> = GateAstReader.parse(line)[0][0].words;
		return parse(words[0], words.slice(1));
	}

	private function parse(head: String, args: Array<String>, gitGrep: Bool = false): GateSearchSpec {
		final command: HookCommand = {
			head: head,
			args: args,
			rtkRead: false,
			vcs: false,
			gitGrep: gitGrep
		};
		return GateSearch.parseSearch(command, args);
	}

}
