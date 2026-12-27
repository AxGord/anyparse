package unit.dev;

import dev.ReleaseNotes;
import sys.io.File;
import unit.cli.CliFixture;

/** What a run of `dev release-notes` answered. */
private typedef NotesRun = { final status: Int; final out: String; final err: String; }

/** `dev release-notes`: the section one version has in a changelog, as the body of its release and as the note of haxelib. */
@:nullSafety(Strict) final class ReleaseNotesTest extends Test {

	/** Two releases, the newer first, as `CHANGELOG.md` keeps them. */
	private static final CHANGELOG: String = '# Changelog\n\nWhat each release brings.\n\n## 1.2.0 (2026-02-03)\n\nFaster.\n\n### Fixed\n\n'
		+ '- a crash\n- a typo\n\n## 1.1.0 (2026-01-02)\n\nFirst.\n\nMore of it.\n';

	/** The page `dev release-notes` links in the note, up to the version. */
	private static final PAGE: String = 'https://github.com/AxGord/anyparse/releases/tag/v';

	@:pin('control')
	@:killer('M-RELEASE-NOTES-RUNS-ON')
	public function testASectionEndsAtTheNextVersion(): Void {
		Assert.equals('Faster.\n\n### Fixed\n\n- a crash\n- a typo', body(CHANGELOG, '1.2.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-FIRST-BLOCK-ALONE')
	public function testTheLastSectionRunsToTheEndOfTheFile(): Void {
		Assert.equals('First.\n\nMore of it.', body(CHANGELOG, '1.1.0'));
		Assert.equals('First.\n\nLast.', body('## 1.1.0 (2026-01-02)\nFirst.\n\nLast.', '1.1.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-FENCE-ENDS')
	public function testAHeadingLineInAFencedBlockIsText(): Void {
		final fence: String = '```md\n## 1.0.0 (2026-01-01)\n\nQuoted.\n```';
		final source: String = '## 1.2.0 (2026-02-03)\n\nThe file looks so:\n\n$fence\n\nAnd on.\n\n## 1.1.0 (2026-01-02)\n\nFirst.\n';
		Assert.equals('The file looks so:\n\n$fence\n\nAnd on.', body(source, '1.2.0'));
		Assert.isNull(ReleaseNotes.read(source, '1.0.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-ANY-VERSION')
	public function testOnlyTheWholeVersionNamesASection(): Void {
		for (version in ['1.3.0', '1.2', '2.0', '1.2.0 (2026-02-03)', '11.2.0', '1.2.00', ''])
			Assert.isNull(ReleaseNotes.read(CHANGELOG, version), version);
		Assert.isNull(ReleaseNotes.read('## 11.2.0 (2026-01-02)\n\nText.\n\n## 1.2.01 (2026-01-01)\n\nText.\n', '1.2.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-EMPTY-PASSES')
	public function testASectionWithoutAParagraphIsEmpty(): Void {
		for (section in ['', '\n  \n', '\n### Fixed\n', '\n```\ncode\n```\n']) {
			final source: String = '## 1.2.0 (2026-02-03)\n$section\n## 1.1.0 (2026-01-02)\n\nFirst.\n';
			Assert.isNull(ReleaseNotes.read(source, '1.2.0'), section);
		}
		Assert.isNull(ReleaseNotes.read('## 1.2.0 (2026-02-03)', '1.2.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-LAST-PARAGRAPH')
	public function testTheNoteIsTheFirstParagraphAndTheLink(): Void {
		Assert.equals('First. ${PAGE}1.1.0', note(CHANGELOG, '1.1.0'));
	}

	/** The grammar reads a list as a paragraph; the note keeps the lines of both as they are written. */
	@:pin('guard')
	public function testTheNoteKeepsTheLinesOfItsParagraph(): Void {
		Assert.equals('- a\n- b ${PAGE}1.2.0', note('## 1.2.0 (2026-02-03)\n\n### New\n\n- a\n- b\n\nText.\n', '1.2.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-OTHER-HEADING-THROWS')
	public function testAHeadingThatNamesNoVersionIsPassedOver(): Void {
		final source: String = '## Unreleased\n\nSoon.\n\n## 1.2.0\n\nNo date.\n\n$CHANGELOG';
		Assert.equals('Faster.\n\n### Fixed\n\n- a crash\n- a typo', body(source, '1.2.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-EXIT-ZERO')
	public function testAMissingSectionExitsNonZeroWithOneLineNamingTheVersion(): Void {
		final run: NotesRun = ran(['1.3.0']);
		Assert.equals(1, run.status);
		Assert.equals('', run.out);
		Assert.equals('release-notes: CHANGELOG.md has no section "## 1.3.0 (<date>)" with a paragraph of text\n', run.err);
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-NOTE-IGNORED')
	public function testTheCommandPrintsTheBodyOrTheNote(): Void {
		final whole: NotesRun = ran(['1.1.0']);
		Assert.equals(0, whole.status);
		Assert.equals('First.\n\nMore of it.\n', whole.out);
		final short: NotesRun = ran(['1.1.0', '--note']);
		Assert.equals(0, short.status);
		Assert.equals('First. ${PAGE}1.1.0\n', short.out);
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-FIRST-BLOCK-ALONE')
	public function testASectionMayOpenWithAHeadingAndEndWithAFencedBlock(): Void {
		final text: String = '### New\n\nA command:\n\n```sh\napq get\n```';
		Assert.equals(text, body('## 1.2.0 (2026-02-03)\n\n$text\n\n## 1.1.0 (2026-01-02)\n\nFirst.\n', '1.2.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-RUNS-ON')
	public function testTheFirstOfTwoSectionsOfOneVersionIsTheOneRead(): Void {
		Assert.equals('New.', body('## 1.2.0 (2026-02-03)\n\nNew.\n\n## 1.2.0 (2026-02-01)\n\nOld.\n', '1.2.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-PLACED-LAST')
	public function testANewSectionIsPlacedAboveTheNewestRelease(): Void {
		final section: String = '## 1.3.0 (2026-03-04)\n\nMore.\n';
		final older: String = '## 1.2.0 (2026-02-03)\n\nFaster.\n';
		Assert.equals('# Changelog\n\n$section\n$older', ReleaseNotes.placed('# Changelog\n\n$older', '1.3.0', section));
		Assert.equals('# Changelog\n\n$section', ReleaseNotes.placed('# Changelog\n', '1.3.0', section));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-PLACED-TWICE')
	public function testAnotherTextOfAVersionReplacesItsSection(): Void {
		final head: String = '# Changelog\n\n';
		final newest: String = '## 1.2.0 (2026-02-03)\n\nFaster.\n\n### Fixed\n\n- a crash\n\n';
		final older: String = '## 1.1.0 (2026-01-02)\n\nFirst.\n\n';
		final oldest: String = '## 1.0.0 (2026-01-01)\n\nOldest.\n';
		final changed: String = '## 1.2.0 (2026-02-04)\n\nSlower.\n\n';
		Assert.equals('$head$changed$older$oldest', ReleaseNotes.placed('$head$newest$older$oldest', '1.2.0', changed));
		final last: String = '## 1.0.0 (2026-01-01)\n\nOnly.\n';
		Assert.equals('$head$newest$older$last', ReleaseNotes.placed('$head$newest$older$oldest', '1.0.0', last));
	}

	@:pin('control')
	@:killer('M-RELEASE-NOTES-TWO-SECTIONS')
	public function testOnlyOneSectionOfAReleaseHasAHeading(): Void {
		Assert.equals('1.2.0', ReleaseNotes.headingOf('\n## 1.2.0 (2026-02-03)\n\nText.\n\n### New\n')?.version);
		for (text in [
			'Text.\n\n## 1.2.0 (2026-02-03)\n',
			'## Soon\n\nText.\n',
			'## 1.2.0 (2026-02-03)\n\nA.\n\n## 1.1.0 (2026-01-02)\n',
			''
		]) Assert.isNull(ReleaseNotes.headingOf(text), text);
	}

	private static function body(source: String, version: String): Null<String> {
		return ReleaseNotes.read(source, version)?.body;
	}

	private static function note(source: String, version: String): Null<String> {
		return ReleaseNotes.read(source, version)?.note;
	}

	/** `dev release-notes` with `args` in a tree whose changelog is `CHANGELOG`. */
	private static function ran(args: Array<String>): NotesRun {
		var status: Int = -1;
		var out: String = '';
		final err: String = CliFixture.captureStderr(() -> out = CliFixture.captureStdout(() -> TempDir.with(dir -> {
			File.saveContent(dir.file('CHANGELOG.md'), CHANGELOG);
			status = ReleaseNotes.main(args.concat(['--repo', dir.path]));
		})));
		return { status: status, out: out, err: err };
	}

}
