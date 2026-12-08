//! Pure rendering for the single end-of-run exclusion note.
const std = @import("std");

pub const Counts = struct {
	hidden: usize,
	gitignored: usize,
	hidden_dirs: usize,
	gitignored_dirs: usize,
};

pub fn format(buffer: []u8, counts: Counts, styled: bool) ![]const u8 {
	if (counts.hidden == 0 and counts.gitignored == 0) return "";
	var writer: std.Io.Writer = .fixed(buffer);
	if (styled) try writer.writeAll("\x1b[2;3m");
	try writer.writeAll("glob: skipped ");
	if (counts.hidden > 0) try writer.print("{d} hidden entries ({d} directory subtrees not scanned)", .{ counts.hidden, counts.hidden_dirs });
	if (counts.gitignored > 0) {
		if (counts.hidden > 0) try writer.writeAll(" and ");
		try writer.print("{d} .gitignore entries ({d} directory subtrees not scanned)", .{ counts.gitignored, counts.gitignored_dirs });
	}
	if (counts.hidden > 0 and counts.gitignored > 0) {
		try writer.writeAll("; use --hidden for hidden paths, --gitignore or --gitignored for .gitignore exclusions, or --all for both");
	} else if (counts.hidden > 0) {
		try writer.writeAll("; use --hidden, --dotglob or --all to include them");
	} else {
		try writer.writeAll("; use --gitignore or --gitignored to include them");
	}
	try writer.writeAll("; --mute silences this summary.");
	if (styled) try writer.writeAll("\x1b[0m");
	try writer.writeByte('\n');
	return writer.buffered();
}
