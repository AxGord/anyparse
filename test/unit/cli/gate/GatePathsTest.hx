package unit.cli.gate;

import anyparse.query.cli.gate.GateSearch.HookCommand;
import anyparse.util.Compare;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

@:nullSafety(Strict) class GatePathsTest extends Test {

	@:pin('control')
	@:killer('M-GATE-PATHS-CWD', 'M-GATE-PATHS-CD-CHAIN', 'M-GATE-PATHS-CD-FILTER', 'M-GATE-PATHS-CD-COMMAND', 'M-GATE-PATHS-CD-EMPTY',
		'M-GATE-PATHS-PWD', 'M-GATE-PATHS-RESOLVE-CANDIDATE', 'M-GATE-PATHS-RESOLVE-GLOB', 'M-GATE-PATHS-HOME', 'M-GATE-PATHS-CD-DIRECTORY')
	public function testObservedDirectories(): Void {
		final fixture: String = CliFixture.writeTree('gate_paths_cd', [
			{ name: 'project/work/nested/current.hx', source: '' },
			{ name: 'project/work/nested/.git/HEAD', source: '' },
			{ name: 'project/work/nested/-P/option.txt', source: '' },
			{ name: 'project/work/nested/$$UNKNOWN/variable.txt', source: '' },
			{ name: 'project/work/earlier.hx', source: '' },
			{ name: 'project/initial.hx', source: '' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final root: String = FileIdentity.realPath(fixture);
			final paths: GatePaths = new GatePaths('$root/project', []);
			Assert.equals('$root/project', paths.root());
			Assert.same(['$root/project'], paths.substituteAll(['$$PWD']));
			paths.observe(stage("cd 'work'"), command('cd', ['work']));
			paths.observe(stage('cd nested'), command('cd', ['nested']));
			paths.observe(stage('cd -P'), command('cd', ['-P']));
			paths.observe(stage('cd $$UNKNOWN'), command('cd', ['$$UNKNOWN']));
			paths.observe(stage('echo ..'), command('echo', ['..']));
			paths.observe(stage('cd'), command('cd', []));
			Assert.same(
				['$root/project/work/nested', '$root/project/work/nested', '$$PWDISH'],
				paths.substituteAll(['$$PWD', '$${PWD}', '$$PWDISH'])
			);
			Assert.equals('$root/project/work/nested/current.hx', paths.resolve('current.hx'));
			Assert.equals('$root/project/work/earlier.hx', paths.resolve('earlier.hx'));
			Assert.equals('$root/project/initial.hx', paths.resolve('initial.hx'));
			Assert.equals('$root/project/work/nested/*.hx', paths.resolve('*.hx'));
			Assert.equals('$root/project/work/nested/*.hx', paths.resolve('$root/project/work/../work/nested/*.hx'));
			Assert.equals('$root/project/missing/*.hx', paths.resolve('missing/*.hx'));
			final home: String = #if nodejs js.node.Os.homedir() #else Sys.getEnv('HOME') ?? '' #end;
			Assert.equals(FileIdentity.realPath(Path.join([home, 'gate-missing'])), paths.resolve('~/gate-missing'));
			paths.resolveRoots();
			Assert.equals('$root/project/work/nested', paths.root());

			for (target in ['missing', 'initial.hx']) {
				final afterFailure: GatePaths = new GatePaths('$root/project', []);
				afterFailure.observe(stage('cd $target'), command('cd', [target]));
				Assert.same(['$root/project'], afterFailure.substituteAll(['$$PWD']));
				afterFailure.observe(stage('cd work'), command('cd', ['work']));
				Assert.equals('$root/project/work/earlier.hx', afterFailure.resolve('earlier.hx'));
				Assert.same(['$root/project/work'], afterFailure.substituteAll(['$$PWD']));
			}
		});
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-LOOP', 'M-GATE-PATHS-CD-NULL', 'M-GATE-PATHS-ASSIGNMENT', 'M-GATE-PATHS-ASSIGNMENT-BREAK',
		'M-GATE-PATHS-ASSIGNMENT-EMPTY', 'M-GATE-PATHS-SUB-NAME', 'M-GATE-PATHS-SUB-DEPTH', 'M-GATE-PATHS-SUB-WIDTH')
	public function testVariablesAndLoopValues(): Void {
		final paths: GatePaths = new GatePaths('/project', []);
		paths.observe(stage('SRC=source OUT=output run IGNORED=wrong'), null);
		paths.observe(stage('SRC='), null);
		paths.observe(stage('A=$$B B=$$C C=$$D D=end'), null);
		paths.observe(stage('for ITEM in $$SRC $${OUT}; do :; done'), null);
		paths.observe(stage('echo ITEM in incorrect'), null);
		paths.observe(stage("'for' ITEM over incorrect"), null);
		Assert.same(
			['source', 'output', '$$IGNORED', '$$SRC_EXTRA', 'end'],
			paths.substituteAll(['$$SRC', '$${OUT}', '$$IGNORED', '$$SRC_EXTRA', '$$A'])
		);
		Assert.same(['pre-source.hx', 'pre-output.hx'], paths.substituteAll(['pre-$${ITEM}.hx']));
		paths.observe(stage('FIRST=$$SECOND SECOND=$$THIRD THIRD=$$FOURTH FOURTH=$$FIFTH FIFTH=value'), null);
		Assert.same(['$$FIFTH'], paths.substituteAll(['$$FIRST']));
		final home: String = #if nodejs js.node.Os.homedir() #else Sys.getEnv('HOME') ?? '' #end;
		Assert.same(['~/plain', Path.join([home, '$$UNKNOWN'])], paths.substituteAll(['~/plain', '~/$$UNKNOWN']));
		final loopValues: String = [ for (index in 0...2001) 'file-$index' ].join(' ');
		paths.observe(stage('for MANY in $loopValues; do :; done'), null);
		final values: Array<String> = paths.substituteAll(['$$MANY']);
		Assert.equals(2000, values.length);
		Assert.equals('file-0', values[0]);
		Assert.equals('file-1999', values[1999]);
		Assert.isTrue(GatePaths.assignment('_VAR2='));
		Assert.isFalse(GatePaths.assignment('2VAR=x'));
		Assert.isFalse(GatePaths.assignment('a-b=x'));
		Assert.isFalse(GatePaths.assignment('cat'));
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-ROOT-ASCENT', 'M-GATE-PATHS-ROOT-POINTER', 'M-GATE-PATHS-ROOT-MALFORMED', 'M-GATE-PATHS-ROOT-MEMBER',
		'M-GATE-PATHS-ROOT-BOUNDARY', 'M-GATE-PATHS-ROOT-EQUALITY', 'M-GATE-PATHS-SCRATCH-ROOT', 'M-GATE-PATHS-SCRATCH-EMPTY')
	public function testWorktreeAndScratchRoots(): Void {
		final fixture: String = CliFixture.writeTree('gate_paths_roots', [
			{ name: 'main/.git/worktrees/linked/HEAD', source: '' },
			{ name: 'linked/.git', source: 'gitdir: ../main/.git/worktrees/linked\n' },
			{ name: 'linked/src/Example.hx', source: '' },
			{ name: 'invalid/.git', source: 'this is not a gitdir pointer' },
			{ name: 'submodule/.git', source: 'gitdir: ../main/.git/modules/submodule' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final root: String = FileIdentity.realPath(fixture);
			Assert.same(['$root/main'], GatePaths.projectRoots('$root/main'));
			Assert.same(['$root/invalid'], GatePaths.projectRoots('$root/invalid'));
			Assert.same(['$root/submodule'], GatePaths.projectRoots('$root/submodule'));
			Assert.same(['$root/linked', '$root/main'], GatePaths.projectRoots('$root/linked/src'));
			Assert.same([], GatePaths.projectRoots(root));
			final paths: GatePaths = new GatePaths('$root/linked/src', [root, '/tmp', '/private/tmp', '']);
			Assert.isFalse(paths.inRoots('$root/linked'));
			paths.resolveRoots();
			Assert.equals('$root/linked', paths.root());
			Assert.isTrue(paths.inRoots('$root/linked'));
			Assert.isTrue(paths.inRoots('$root/main/README.md'));
			Assert.isFalse(paths.inRoots('$root/linked-sibling/Example.hx'));
			Assert.isFalse(paths.isScratch('$root/linked/src/Example.hx'));
			Assert.isTrue(paths.isScratch('$root/linked-sibling/Example.hx'));
			Assert.isTrue(paths.isScratch('/tmp/gate-paths-scratch'));
			Assert.isTrue(paths.isScratch('/private/tmp/gate-paths-scratch'));
			Assert.isTrue(paths.isScratch('$root/linked/tool-logs/output'));
			Assert.isTrue(paths.isScratch('$root/linked/node_modules/package'));
			Assert.isTrue(paths.isScratch('$root/linked/.git'));
			Assert.isFalse(paths.isScratch('$root/linked/tool-logs-extra/output'));
			Assert.isFalse(paths.isScratch('/gate-paths-outside/file'));
			// The suite may itself run under a scratch root or a `-logs` directory, so the working directory is only compared.
			final cwd: String = FileIdentity.realPath(Sys.getCwd());
			Assert.equals(new GatePaths(root, []).isScratch(cwd), new GatePaths(root, ['']).isScratch(cwd));
			Assert.isTrue(new GatePaths(root, ['/']).isScratch('/gate-paths-scratch/file'));
		});
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-SCRATCH-SPELLED', 'M-GATE-PATHS-SCRATCH-REAL', 'M-GATE-PATHS-WALK-FILE', 'M-GATE-PATHS-WALK-DIR',
		'M-GATE-PATHS-EXPAND-REAL', 'M-GATE-PATHS-RECURSIVE-LSTAT')
	public function testSymlinkIdentityAndWalk(): Void {
		#if nodejs
		final fixture: String = CliFixture.writeTree(
			'gate_paths_links', [{ name: 'outside/Target.hx', source: '' }, { name: 'tree/Keep.hx', source: '' }]
		);
		final root: String = FileIdentity.realPath(fixture);
		final alias: String = '$root/tree/alias';
		final link: String = '$root/tree/Link.hx';
		final broken: String = '$root/tree/Broken.hx';
		CliFixture.always(() -> {
			for (entry in FileSystem.readDirectory('$root/tree')) if (['alias', 'Link.hx', 'Broken.hx'].contains(entry))
				FileSystem.deleteFile('$root/tree/$entry');
			CliFixture.removeDir(fixture);
		}, () -> {
			js.node.Fs.symlinkSync('$root/outside', alias);
			js.node.Fs.symlinkSync('$root/outside/Target.hx', link);
			final paths: GatePaths = new GatePaths('$root/tree', [alias]);
			Assert.isTrue(paths.isScratch('$alias/Target.hx'));
			Assert.isTrue(new GatePaths('$root/tree', ['$alias/']).isScratch('$alias/Target.hx'));
			Assert.isTrue(paths.isScratch('$root/outside/Target.hx'));
			Assert.isFalse(paths.isScratch('$root/tree/Keep.hx'));
			Assert.isTrue(GatePaths.walkFile('$root/outside/Target.hx'));
			Assert.isFalse(GatePaths.walkFile(link));
			Assert.isFalse(GatePaths.walkFile(alias));
			Assert.isFalse(GatePaths.walkFile('$root/missing'));
			Assert.isTrue(GatePaths.walkDirectory('$root/outside'));
			Assert.isFalse(GatePaths.walkDirectory(alias));
			Assert.isFalse(GatePaths.walkDirectory('$root/missing'));
			Assert.equals('$root/outside/Target.hx', paths.resolve('Link.hx'));
			Assert.same(['$root/outside/Target.hx'], paths.expand('$root/tree/L*.hx'));
			Assert.same([], paths.expand('$root/tree/**/Target.hx'));
			js.node.Fs.symlinkSync('$root/missing.hx', broken);
			Assert.same([broken], paths.expand('$root/tree/Broken*.hx/'));
			Assert.equals('$root/outside/Target.hx', paths.resolve(link));
			Assert.equals('$alias/*.hx', paths.resolve('$alias/*.hx'));
			Assert.equals('$alias/*.hx', new GatePaths(alias, []).resolve('*.hx'));
			paths.observe(stage('cd alias'), command('cd', ['alias']));
			Assert.equals('$alias/*.hx', paths.resolve('*.hx'));
			Assert.equals('$root/outside/Target.hx', paths.resolve('Target.hx'));
			paths.observe(stage('cd "$root/tree"'), command('cd', ['$root/tree']));
			Assert.same(['$root/tree'], paths.substituteAll(['$$PWD']));
		});
		#else
		Assert.pass('symlink fixture requires Node');
		#end
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-GLOB-CLASS', 'M-GATE-PATHS-GLOB-BRACE', 'M-GATE-PATHS-MATCH-PLAIN', 'M-GATE-PATHS-MATCH-ALTERNATIVES',
		'M-GATE-PATHS-MATCH-BUDGET')
	public function testGlobAndBraceMatching(): Void {
		Assert.isTrue(GatePaths.isGlob('*.hx'));
		Assert.isTrue(GatePaths.isGlob('{A,B}.hx'));
		Assert.isFalse(GatePaths.isGlob('literal.hx'));
		Assert.isTrue(GatePaths.matches('A?.hx', 'Aa.hx'));
		Assert.isFalse(GatePaths.matches('A?.hx', 'Abb.hx'));
		Assert.isTrue(GatePaths.matches('pre{A,{B,C}}{1,2}.hx', 'preB1.hx'));
		Assert.isTrue(GatePaths.matches('pre{A,{B,C}}{1,2}.hx', 'preC2.hx'));
		Assert.isFalse(GatePaths.matches('pre{A,{B,C}}{1,2}.hx', 'preD2.hx'));
		final options: String = ['target'].concat([ for (index in 0...1999) 'skip$index' ]).join(',');
		Assert.isFalse(GatePaths.matches('{$options}', 'target'));
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-EXPAND-DOT', 'M-GATE-PATHS-EXPAND-LITERAL', 'M-GATE-PATHS-RECURSIVE-BASE', 'M-GATE-PATHS-RECURSIVE-GIT',
		'M-GATE-PATHS-RECURSIVE-DEPS')
	public function testWildcardAndRecursiveExpansion(): Void {
		final fixture: String = CliFixture.writeTree('gate_paths_expand', [
			{ name: 'One.hx', source: '' },
			{ name: '.Hidden.hx', source: '' },
			{ name: 'nested/deep/Two.hx', source: '' },
			{ name: 'nested/keep.txt', source: '' },
			{ name: '.git/Git.hx', source: '' },
			{ name: 'node_modules/Module.hx', source: '' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final root: String = FileIdentity.realPath(fixture);
			final paths: GatePaths = new GatePaths(root, []);
			Assert.same(['$root/absent.hx'], paths.expand('$root/absent.hx'));
			Assert.same(['$root/.Hidden.hx'], paths.expand('$root/.*.hx'));
			Assert.same(['$root/One.hx'], paths.expand('$root/{One,Missing}.hx'));
			Assert.same(['$root/One.hx'], paths.expand('$root/*.hx'));
			Assert.same(['$root/nested/keep.txt'], paths.expand('$root/n*/keep.txt'));
			Assert.same([], paths.expand('$root/n*/missing.txt'));
			final expanded: Array<String> = paths.expand('$root/**/*.hx');
			expanded.sort(Compare.compareString);
			Assert.same(['$root/One.hx', '$root/nested/deep/Two.hx'], expanded);
		});
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-DIR-HIDDEN', 'M-GATE-PATHS-DIR-EXCLUDE', 'M-GATE-PATHS-DIR-EXT', 'M-GATE-PATHS-DIR-ALLOW',
		'M-GATE-PATHS-IGNORE-GIT', 'M-GATE-PATHS-IGNORE-DEPS', 'M-GATE-PATHS-IGNORE-LOGS', 'M-GATE-PATHS-ENTRIES')
	public function testDirectoryFileSelection(): Void {
		final fixture: String = CliFixture.writeTree('gate_paths_dir', [
			{ name: '.git/Git.hx', source: '' },
			{ name: 'node_modules/Module.hx', source: '' },
			{ name: 'run-logs/Log.hx', source: '' },
			{ name: '.hidden/Hidden.hx', source: '' },
			{ name: 'vendor-library/Vendor.hx', source: '' },
			{ name: 'src/Keep.hx', source: '' },
			{ name: 'src/Other.json', source: '' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final filtered: GatePathSearch = { hidden: false, excludeDirs: ['vendor-*'] };
			final all: GatePathSearch = { hidden: true, excludeDirs: [] };
			Assert.isTrue(GatePaths.dirHolds(filtered, fixture, '.hx', name -> name == 'Keep.hx'));
			Assert.isFalse(GatePaths.dirHolds(filtered, fixture, '.hx', name -> name != 'Keep.hx'));
			Assert.isFalse(GatePaths.dirHolds(filtered, fixture, '.hx', name -> name == 'Other.json'));
			Assert.isTrue(GatePaths.dirHolds(filtered, fixture, '.json', _ -> true));
			Assert.isTrue(GatePaths.dirHolds(all, fixture, '.hx', name -> name == 'Hidden.hx'));
			Assert.isTrue(GatePaths.dirHolds(all, fixture, '.hx', name -> name == 'Vendor.hx'));
			Assert.isFalse(GatePaths.dirHolds(all, fixture, '.hx', name -> ['Git.hx', 'Module.hx', 'Log.hx'].contains(name)));
			Assert.isTrue(GatePaths.ignoredDir('.git'));
			Assert.isTrue(GatePaths.ignoredDir('node_modules'));
			Assert.isTrue(GatePaths.ignoredDir('run-logs'));
			Assert.isFalse(GatePaths.ignoredDir('.hidden'));
			Assert.isFalse(GatePaths.ignoredDir('run-logs-extra'));
			Assert.isTrue(GatePaths.entries(fixture).contains('src'));
			Assert.same([], GatePaths.entries('$fixture/missing'));
		});
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-EXPAND-WIDTH', 'M-GATE-PATHS-EXPAND-STEPS', 'M-GATE-PATHS-EXPAND-EXHAUSTED', 'M-GATE-PATHS-RECURSIVE-STEPS',
		'M-GATE-PATHS-DIR-BUDGET')
	public function testTraversalLimits(): Void {
		final fixture: String = CliFixture.writeTree('gate_paths_limits', []);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final root: String = FileIdentity.realPath(fixture);
			final paths: GatePaths = new GatePaths(root, []);
			final spec: GatePathSearch = { hidden: false, excludeDirs: [] };
			for (index in 0...20000) File.saveContent('$root/file-$index.hx', '');
			final atLimit: Array<String> = GatePaths.entries(root);
			final last: String = atLimit[atLimit.length - 1];
			Assert.equals(2000, paths.expand('$root/*.hx').length);
			Assert.same(['$root/$last'], paths.expand('$root/{$last,nonexistent}'));
			Assert.isTrue(GatePaths.dirHolds(spec, root, '.hx', name -> name == last));
			File.saveContent('$root/extra.hx', '');
			final overLimit: Array<String> = GatePaths.entries(root);
			final overflow: String = overLimit[overLimit.length - 1];
			Assert.same([], paths.expand('$root/{$overflow,nonexistent}'));
			Assert.isFalse(GatePaths.dirHolds(spec, root, '.hx', name -> name == overflow));
			Assert.same([], paths.expand('$root/**/file-0.hx'));
			FileSystem.deleteFile('$root/$overflow');
			FileSystem.deleteFile('$root/${overLimit[0]}');
			FileSystem.createDirectory('$root/branch');
			File.saveContent('$root/branch/Child.hx', '');
			Assert.same([], paths.expand('$root/{branch,missing}/Child.hx'));
			Assert.same([root], paths.expand('$root/**'));
		});
	}

	private function command(head: String, args: Array<String>): HookCommand {
		return {
			head: head,
			args: args,
			rtkRead: false,
			vcs: false,
			gitGrep: false
		};
	}

	private function stage(line: String): HookStage {
		return GateAstReader.parse(line)[0][0];
	}

}
