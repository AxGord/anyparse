package dev;

import anyparse.grammar.markdown.MarkdownSpanParser;
import anyparse.runtime.ParseError;
import anyparse.runtime.Span;
import dev.changelog.ReleaseHeading;
import dev.changelog.ReleaseHeadingParser;
import devkit.Args;
import haxe.io.Path;
import sys.io.File;

using StringTools;

/** What a release says of itself, and the day its heading names: the body of its GitHub page, and the note haxelib shows as plain text. */
typedef ReleaseTexts = { final date: String; final body: String; final note: String; }

/**
 * `dev release-notes <version>` prints the section of `CHANGELOG.md` a version has, as the body of its GitHub release, and
 * with `--note` the section's first paragraph and the link to that release. The one answer to "what does the changelog say
 * of one version".
 */
@:nullSafety(Strict) final class ReleaseNotes {

	public static inline final USAGE: String = 'usage: dev release-notes <version> [--note] [--repo <tree>]';
	public static final CHANGELOG: String = 'CHANGELOG.md';

	/** The level of the headings that open a section; a deeper heading belongs to the section it stands in. */
	private static inline final SECTION_LEVEL: Int = 2;

	/** The page of a release, up to its version. */
	private static final PAGE: String = 'https://github.com/AxGord/anyparse/releases/tag/v';

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final short: Bool = args.flag('--note');
		final repo: String = Repo.resolve(args.option('--repo'));
		final version: String = args.positionals(['<version>'])[0];
		final texts: Null<ReleaseTexts> = read(File.getContent(Path.join([repo, CHANGELOG])), version);
		if (texts == null) {
			Sys.stderr().writeString('release-notes: $CHANGELOG has no section "## $version (<date>)" with a paragraph of text\n');
			return 1;
		}
		Sys.println(short ? texts.note : texts.body);
		return 0;
	}

	/**
	 * The texts of `version` in the changelog `source`; null when no section is headed by it, or when its section holds no
	 * paragraph, which leaves the note nothing to say.
	 */
	public static function read(source: String, version: String): Null<ReleaseTexts> {
		final section: Array<Span> = [];
		var lead: Null<Span> = null;
		var release: Null<ReleaseHeading> = null;
		for (block in MarkdownSpanParser.parse(source).blocks) switch block {
			case Heading(heading, _) if (heading.marker.level <= SECTION_LEVEL):
				if (release != null) break;
				final named: Null<ReleaseHeading> = releaseOf(heading.text);
				if (named?.version == version) release = named;
			case _ if (release == null):
			case Blank(_, _):
			case Paragraph(_, span):
				lead ??= span;
				section.push(span);
			case Heading(_, span), Fence(_, span), LongFence(_, span), Break(_, span):
				section.push(span);
		}
		if (lead == null || release == null) return null;
		final body: String = source.substring(section[0].from, section[section.length - 1].to).rtrim();
		return { date: release.date, body: body, note: '${source.substring(lead.from, lead.to).rtrim()} $PAGE$version' };
	}

	/**
	 * The heading of `section`, the text of one version as it stands in the changelog; null when it does not open with the
	 * heading of a release or holds a second heading of that level, which would end the section early.
	 */
	public static function headingOf(section: String): Null<ReleaseHeading> {
		final headings: Array<String> = [];
		for (block in MarkdownSpanParser.parse(section.trim()).blocks) switch block {
			case Heading(heading, _) if (heading.marker.level <= SECTION_LEVEL):
				headings.push(heading.text);
			case _ if (headings.length == 0):
				return null;
			case _:
		}
		return headings.length == 1 ? releaseOf(headings[0]) : null;
	}

	/** The changelog `source` with `section` as the text of `version`: in place of the one it has, else above the newest release. */
	public static function placed(source: String, version: String, section: String): String {
		var newest: Null<Int> = null;
		var from: Null<Int> = null;
		var to: Null<Int> = null;
		for (block in MarkdownSpanParser.parse(source).blocks) switch block {
			case Heading(heading, span) if (heading.marker.level <= SECTION_LEVEL):
				if (from != null) {
					to = span.from;
					break;
				}
				final named: Null<String> = releaseOf(heading.text)?.version;
				if (named == version) from = span.from;
				if (named != null) newest ??= span.from;
			case _:
		}
		final head: String = source.substring(0, from ?? newest ?? source.length).rtrim();
		final tail: String = source.substring(from == null ? newest ?? source.length : to ?? source.length);
		return [head, section.trim(), tail.rtrim()].filter(part -> part != '').join('\n\n') + '\n';
	}

	/** The release the `text` of a heading names; null when it is no heading of a release. */
	private static function releaseOf(text: String): Null<ReleaseHeading> {
		return try ReleaseHeadingParser.parse(text) catch (_: ParseError) null;
	}

}
