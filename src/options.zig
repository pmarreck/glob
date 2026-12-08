//! Glob owns only the option prefix, never arguments owned by a child.
const std = @import("std");

pub const OutputFormat = enum { newline, space, nul, double_quote };
pub const Options = struct {
	ignore_case: bool = false,
	include_dotfiles: bool = false,
	include_gitignored: bool = false,
	mute: bool = false,
	batch: bool = false,
	dry_run: bool = false,
	format: OutputFormat = .newline,
	saw_space: bool = false,
	saw_nul: bool = false,

	fn consume(self: *Options, arg: []const u8) bool {
		if (equal(arg, "-i") or equal(arg, "--ignore-case")) {
			self.ignore_case = true;
		} else if (equal(arg, "--hidden") or equal(arg, "--dotglob") or equal(arg, "--dotfiles")) {
			self.include_dotfiles = true;
		} else if (equal(arg, "--gitignore") or equal(arg, "--gitignored")) {
			self.include_gitignored = true;
		} else if (equal(arg, "--all")) {
			self.include_dotfiles = true;
			self.include_gitignored = true;
		} else if (equal(arg, "--mute")) {
			self.mute = true;
		} else if (equal(arg, "--batch")) {
			self.batch = true;
		} else if (equal(arg, "--dry-run") or equal(arg, "--debug")) {
			self.dry_run = true;
		} else if (equal(arg, "--double-quote")) {
			self.format = .double_quote;
		} else if (equal(arg, "-n")) {
			self.saw_space = true;
			if (self.format != .double_quote) self.format = .space;
		} else if (equal(arg, "-0")) {
			self.saw_nul = true;
			if (self.format != .double_quote) self.format = .nul;
		} else return false;
		return true;
	}
};

pub const Parsed = struct {
	options: Options = .{},
	operands: []const []const u8 = &.{},
	explicit_end: bool = false,
	action: enum { run, help, about, version } = .run,
};

pub fn parse(raw: []const []const u8) Parsed {
	var result: Parsed = .{};
	for (raw, 0..) |arg, index| {
		if (equal(arg, "--")) {
			result.explicit_end = true;
			result.operands = raw[index + 1 ..];
			return result;
		}
		if (equal(arg, "-h") or equal(arg, "--help")) result.action = .help else if (equal(arg, "--about")) result.action = .about else if (equal(arg, "--version")) result.action = .version;
		if (result.action != .run) return result;
		if (!result.options.consume(arg)) {
			result.operands = raw[index..];
			return result;
		}
	}
	return result;
}

fn equal(a: []const u8, b: []const u8) bool {
	return std.mem.eql(u8, a, b);
}
