const std = @import("std");
const builtin = @import("builtin");

pub const Mode = union(enum) {
	direct,
	command: []const u8,
	shell_builtin: []const u8,
	not_found: []const u8,
};

pub fn classifyFirst(
	init: std.process.Init,
	first: []const u8,
	first_is_pattern: bool,
	first_was_brace_expanded: bool,
	parsed_arg_count: usize,
	requires_command: bool,
) Mode {
	if (!hasDataExtension(first) and isExecutable(init, first)) return .{ .command = first };
	if (first_is_pattern or first_was_brace_expanded or pathExists(init, first)) return .direct;
	if (isShellBuiltin(first)) return .{ .shell_builtin = first };
	if (!hasDataExtension(first) and (parsed_arg_count >= 2 or requires_command or std.mem.indexOfScalar(u8, first, '/') != null)) {
		return .{ .not_found = first };
	}
	return .direct;
}

pub fn hasDataExtension(value: []const u8) bool {
	const extensions = [_][]const u8{ ".jpg", ".jpeg", ".png", ".gif", ".pdf", ".mp4", ".avi", ".mp3", ".wav", ".doc", ".docx", ".txt", ".log", ".csv" };
	for (extensions) |extension| if (std.mem.endsWith(u8, value, extension)) return true;
	return false;
}

pub fn isShellBuiltin(candidate: []const u8) bool {
	const builtins = [_][]const u8{
		".", ":", "alias", "bg", "bind", "break", "builtin", "caller", "cd", "command",
		"compgen", "complete", "compopt", "continue", "declare", "dirs", "disown", "enable",
		"eval", "exec", "exit", "export", "fc", "fg", "getopts", "hash", "help", "history",
		"jobs", "let", "local", "logout", "mapfile", "popd", "pushd", "read", "readarray",
		"readonly", "return", "set", "shift", "shopt", "source", "suspend", "times", "trap",
		"type", "typeset", "ulimit", "umask", "unalias", "unset", "wait",
	};
	for (builtins) |name| if (std.mem.eql(u8, candidate, name)) return true;
	return false;
}

pub fn isExecutable(init: std.process.Init, candidate: []const u8) bool {
	if (std.mem.indexOfScalar(u8, candidate, '/') != null) return executableFile(init, candidate);
	const path = init.environ_map.get("PATH") orelse return false;
	var parts = std.mem.splitScalar(u8, path, ':');
	while (parts.next()) |part| {
		const directory = if (part.len == 0) "." else part;
		const joined = std.fs.path.join(init.arena.allocator(), &.{ directory, candidate }) catch return false;
		if (executableFile(init, joined)) return true;
	}
	return false;
}

fn executableFile(init: std.process.Init, path: []const u8) bool {
	std.Io.Dir.cwd().access(init.io, path, .{ .execute = true }) catch return false;
	const stat = std.Io.Dir.cwd().statFile(init.io, path, .{}) catch return false;
	return stat.kind != .directory;
}

fn pathExists(init: std.process.Init, path: []const u8) bool {
	std.Io.Dir.cwd().access(init.io, path, .{}) catch return false;
	return true;
}

pub fn writeShellEscaped(init: std.process.Init, file: std.Io.File, value: []const u8) !void {
	if (value.len == 0) {
		try file.writeStreamingAll(init.io, "''");
		return;
	}
	for (value) |byte| {
		const safe = std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '-' or byte == '.' or byte == '/' or byte == ':' or byte == ',' or byte == '=' or byte == '+' or byte == '%';
		if (!safe) try file.writeStreamingAll(init.io, "\\");
		try file.writeStreamingAll(init.io, &.{byte});
	}
}

pub fn termExitCode(term: std.process.Child.Term) u8 {
	return switch (term) {
		.exited => |code| code,
		.signal => |signal| @intCast(@min(255, 128 + @intFromEnum(signal))),
		.stopped => |signal| @intCast(@min(255, 128 + @intFromEnum(signal))),
		.unknown => 1,
	};
}

pub const Budget = struct { maximum: usize, safe: usize };

pub fn argBudget(init: std.process.Init) ?Budget {
	var maximum: usize = 0;
	if (init.environ_map.get("GLOB_ARG_MAX")) |value| {
		maximum = std.fmt.parseInt(usize, value, 10) catch return null;
	} else maximum = switch (builtin.target.os.tag) {
		.linux => 2 * 1024 * 1024,
		.macos => 256 * 1024,
		else => return null,
	};
	var buffer = maximum / 10;
	if (buffer < 4096) buffer = 4096;
	return .{ .maximum = maximum, .safe = if (maximum > buffer) maximum - buffer else maximum };
}

pub fn argumentBytes(command: []const u8, args: []const []const u8) usize {
	var total = command.len + 1;
	for (args) |arg| total += arg.len + 1;
	return total;
}
