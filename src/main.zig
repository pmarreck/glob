const std = @import("std");
const builtin = @import("builtin");
const globlike = @import("globlike");
const brace = @import("brace.zig");
const cmd = @import("command.zig");
const ignore = @import("ignore.zig");
const traversal = @import("traversal.zig");
const build_identity = @import("build_identity");
const summary = @import("summary.zig");

const version = "0.3.0";

const OutputFormat = enum { newline, space, nul, double_quote };

const Options = struct {
	ignore_case: bool = false,
	include_dotfiles: bool = false,
	include_gitignored: bool = false,
	mute: bool = false,
	batch: bool = false,
	dry_run: bool = false,
	format: OutputFormat = .newline,
	saw_space: bool = false,
	saw_nul: bool = false,
};

const help =
	\\glob: A utility for controlled glob expansion
	\\
	\\USAGE:
	\\  glob [OPTIONS] PATTERN                   Expand patterns and print results
	\\  glob [OPTIONS] COMMAND [ARG...]          Run a command with expanded arguments
	\\  glob -h, --help                          Show this help
	\\  glob --version                           Show the compiled REV
	\\  glob --about                             Show version and compiled platform
	\\
	\\OPTIONS:
	\\  -i, --ignore-case                Case-insensitive pattern matching
	\\  --hidden, --dotglob, --dotfiles   Include hidden paths and directories
	\\  --gitignore, --gitignored        Include paths excluded by .gitignore
	\\  --all                            Include hidden and gitignored paths
	\\  --mute                           Silence exclusion summaries (not errors)
	\\  --batch                          Run a command in ARG_MAX-safe chunks
	\\  --dry-run, --debug               Show the expanded command without running it
	\\  --double-quote                   Double-quoted, newline-separated output
	\\  -n                               Shell-escaped, space-separated output
	\\  -0                               NUL-separated output
	\\
	\\Patterns that match nothing are omitted. Direct mode exits 1 when nothing
	\\matches. Output is sorted in locale-independent code-point order. Command mode
	\\preserves argument order and sorts only the members expanded from each pattern.
	\\Pattern matching is provided by globlike, including `%r{...}` inline regex
	\\excerpts.
;

pub fn main(init: std.process.Init) !u8 {
	var iterator = try std.process.Args.Iterator.initAllocator(init.minimal.args, init.gpa);
	defer iterator.deinit();
	_ = iterator.next();

	var raw: std.ArrayListUnmanaged([]const u8) = .empty;
	while (iterator.next()) |arg| try raw.append(init.arena.allocator(), arg);
	if (raw.items.len == 0) {
		try stderr(init, "Error: No arguments provided\n");
		try stderr(init, help);
		return 2;
	}
	if (std.mem.eql(u8, raw.items[0], "-h") or std.mem.eql(u8, raw.items[0], "--help")) {
		try stdout(init, help);
		return 0;
	}
	if (std.mem.eql(u8, raw.items[0], "--about")) {
		try printAbout(init);
		return 0;
	}
	if (std.mem.eql(u8, raw.items[0], "--version")) {
		try stdout(init, build_identity.revision);
		try stdout(init, "\n");
		return 0;
	}

	var options: Options = .{};
	var parsed: std.ArrayListUnmanaged([]const u8) = .empty;
	for (raw.items) |arg| {
		if (std.mem.eql(u8, arg, "-i") or std.mem.eql(u8, arg, "--ignore-case")) {
			options.ignore_case = true;
		} else if (std.mem.eql(u8, arg, "--dotglob") or std.mem.eql(u8, arg, "--dotfiles") or std.mem.eql(u8, arg, "--hidden")) {
			options.include_dotfiles = true;
		} else if (std.mem.eql(u8, arg, "--gitignore") or std.mem.eql(u8, arg, "--gitignored")) {
			options.include_gitignored = true;
		} else if (std.mem.eql(u8, arg, "--all")) {
			options.include_dotfiles = true;
			options.include_gitignored = true;
		} else if (std.mem.eql(u8, arg, "--mute")) {
			options.mute = true;
		} else if (std.mem.eql(u8, arg, "--batch")) {
			options.batch = true;
		} else if (std.mem.eql(u8, arg, "--dry-run") or std.mem.eql(u8, arg, "--debug")) {
			options.dry_run = true;
		} else if (std.mem.eql(u8, arg, "--double-quote")) {
			options.format = .double_quote;
		} else if (std.mem.eql(u8, arg, "-n")) {
			options.saw_space = true;
			if (options.format != .double_quote) options.format = .space;
		} else if (std.mem.eql(u8, arg, "-0")) {
			options.saw_nul = true;
			if (options.format != .double_quote) options.format = .nul;
		} else {
			try parsed.append(init.arena.allocator(), arg);
		}
	}
	if (options.format == .double_quote) {
		if (options.saw_space) try stderr(init, "Warning: -n is ignored when --double-quote is used\n");
		if (options.saw_nul) try stderr(init, "Warning: -0 is ignored when --double-quote is used\n");
	}
	if (parsed.items.len == 0) {
		try stderr(init, "Error: No arguments provided after option parsing\n");
		try stderr(init, help);
		return 2;
	}

	var expanded_args: std.ArrayListUnmanaged([]const u8) = .empty;
	var first_was_brace_expanded = false;
	for (parsed.items, 0..) |arg, idx| {
		const expansion = try brace.expand(init.arena.allocator(), arg);
		if (idx == 0 and (expansion.items.len != 1 or !std.mem.eql(u8, expansion.items[0], arg))) {
			first_was_brace_expanded = true;
		}
		try expanded_args.appendSlice(init.arena.allocator(), expansion.items);
	}

	var command_name: ?[]const u8 = null;
	if (expanded_args.items.len > 0) {
		const first = expanded_args.items[0];
		switch (cmd.classifyFirst(init, first, isPattern(first), first_was_brace_expanded, parsed.items.len, options.dry_run or options.batch)) {
			.command => |name| {
				command_name = name;
				_ = expanded_args.orderedRemove(0);
			},
			.direct => {},
			.shell_builtin => |name| {
				try stderr(init, "Error: command not found: ");
				try stderr(init, name);
				try stderr(init, " (shell builtins cannot be run by glob; use an executable command instead)\n");
				return 127;
			},
			.not_found => |name| {
				try stderr(init, "Error: command not found: ");
				try stderr(init, name);
				try stderr(init, " (not an executable on PATH, existing path, or glob pattern)\n");
				return 127;
			},
		}
	}
	if (command_name != null and options.format == .double_quote) {
		try stderr(init, "Error: --double-quote cannot be used with command execution\n");
		return 2;
	}
	if (command_name == null and options.dry_run) {
		try stderr(init, "Error: --dry-run/--debug requires a command\n");
		return 2;
	}
	if (command_name == null and options.batch) {
		try stderr(init, "Error: --batch requires a command\n");
		return 2;
	}

	var found = false;
	var skipped: SkipSummary = .{};
	var ignore_filter: ignore.Filter = .{};
	defer ignore_filter.deinit();
	var patterns: std.ArrayListUnmanaged([]const u8) = .empty;
	var processed: std.ArrayListUnmanaged([]const u8) = .empty;
	for (expanded_args.items) |arg| {
		if (command_name != null and std.mem.startsWith(u8, arg, "-")) {
			try processed.append(init.arena.allocator(), arg);
			continue;
		}
		if (isPattern(arg)) {
			try patterns.append(init.arena.allocator(), arg);
			const expansion = expandPattern(init, arg, options, &ignore_filter, &skipped) catch |err| {
				if (err != error.InvalidPattern and err != error.TraversalFailed) try reportError(init, "cannot apply exclusion rules", err);
				return 2;
			};
			const matches = expansion.matches;
			std.mem.sort([]const u8, matches.items, {}, lessThanString);
			if (matches.items.len > 0) {
				found = true;
				try processed.appendSlice(init.arena.allocator(), matches.items);
			}
		} else {
			found = true;
			try processed.append(init.arena.allocator(), arg);
		}
	}

	if (!found) {
		if (patterns.items.len > 0) {
			try stderr(init, "Error: No matches found for pattern(s): ");
			for (patterns.items, 0..) |pattern, index| {
				if (index > 0) try stderr(init, " ");
				try stderr(init, pattern);
			}
			try stderr(init, "\n");
		} else {
			try stderr(init, "Error: No matches found\n");
		}
		if (!options.mute) try skipped.report(init);
		return 1;
	}

	if (command_name) |command| {
		if (options.dry_run) {
			try stderr(init, "\x1b[33m");
			try cmd.writeShellEscaped(init, std.Io.File.stderr(), command);
			for (processed.items) |arg| {
				try stderr(init, " ");
				try cmd.writeShellEscaped(init, std.Io.File.stderr(), arg);
			}
			try stderr(init, "\x1b[0m\n");
			if (!options.mute) try skipped.report(init);
			return 0;
		}
		if (options.batch) {
			const code = try runBatched(init, command, processed.items);
			if (!options.mute) try skipped.report(init);
			return code;
		}
		if (cmd.argBudget(init)) |budget| {
			const bytes = cmd.argumentBytes(command, processed.items);
			if (bytes > budget.safe) {
				var buffer: [256]u8 = undefined;
				const message = try std.fmt.bufPrint(&buffer, "Error: expanded arguments exceed safe ARG_MAX budget ({d} bytes > {d}; system ARG_MAX {d}). Re-run with --batch.\n", .{ bytes, budget.safe, budget.maximum });
				try stderr(init, message);
				if (!options.mute) try skipped.report(init);
				return 2;
			}
		}
		const code = try runCommand(init, command, processed.items);
		if (!options.mute) try skipped.report(init);
		return code;
	}

	std.mem.sort([]const u8, processed.items, {}, lessThanString);
	try writeResults(init, processed.items, options.format);
	if (!options.mute) try skipped.report(init);
	return 0;
}

fn stdout(init: std.process.Init, message: []const u8) !void {
	try std.Io.File.stdout().writeStreamingAll(init.io, message);
}

var stderr_line_start = true;
fn stderr(init: std.process.Init, message: []const u8) !void {
	var rest = message;
	while (rest.len > 0) {
		if (stderr_line_start and !std.mem.startsWith(u8, rest, "glob: ")) try std.Io.File.stderr().writeStreamingAll(init.io, "glob: ");
		const end = if (std.mem.indexOfScalar(u8, rest, '\n')) |at| at + 1 else rest.len;
		try std.Io.File.stderr().writeStreamingAll(init.io, rest[0..end]);
		stderr_line_start = rest[end - 1] == '\n';
		rest = rest[end..];
	}
}

fn printAbout(init: std.process.Init) !void {
	const os = switch (builtin.target.os.tag) {
		.linux => "linux",
		.macos => "macos",
		.windows => "mswin",
		else => "unknown",
	};
	const arch = switch (builtin.target.cpu.arch) {
		.x86_64 => "amd64",
		.aarch64 => "arm64",
		else => "unknown",
	};
	var buffer: [192]u8 = undefined;
	const message = if (builtin.target.os.tag == .linux)
		try std.fmt.bufPrint(&buffer, "glob {s} REV={s} — controlled pathname expansion; PF={s}-{s} VARIANT={s}\n", .{ version, build_identity.revision, os, arch, if (builtin.target.abi.isMusl()) "musl" else "gnu" })
	else
		try std.fmt.bufPrint(&buffer, "glob {s} REV={s} — controlled pathname expansion; PF={s}-{s}\n", .{ version, build_identity.revision, os, arch });
	try stdout(init, message);
}

fn isPattern(value: []const u8) bool {
	if (std.mem.startsWith(u8, value, "glob:") or std.mem.startsWith(u8, value, "regex:")) return true;
	if (std.mem.indexOf(u8, value, "%r") != null) return true;
	for (value, 0..) |byte, index| {
		if (byte == '*' or byte == '?' or byte == '[') return true;
		if ((byte == '+' or byte == '@' or byte == '!') and index + 1 < value.len and value[index + 1] == '(') return true;
	}
	return false;
}

const Expansion = struct {
	matches: std.ArrayListUnmanaged([]const u8) = .empty,
};

const SkipReason = enum { hidden, gitignore };
const SkipSummary = struct {
	entries: std.StringHashMapUnmanaged(SkipReason) = .empty,
	hidden: usize = 0,
	gitignored: usize = 0,
	hidden_dirs: usize = 0,
	gitignored_dirs: usize = 0,
	fn record(self: *SkipSummary, init: std.process.Init, absolute: []const u8, reason: SkipReason, pruned: bool) !void {
		if (self.entries.contains(absolute)) return;
		try self.entries.put(init.arena.allocator(), try init.arena.allocator().dupe(u8, absolute), reason);
		switch (reason) {
			.hidden => { self.hidden += 1; if (pruned) self.hidden_dirs += 1; },
			.gitignore => { self.gitignored += 1; if (pruned) self.gitignored_dirs += 1; },
		}
	}
	fn report(self: *const SkipSummary, init: std.process.Init) !void {
		if (self.hidden == 0 and self.gitignored == 0) return;
		const output = std.Io.File.stderr();
		const styled = (output.isTty(init.io) catch false) and
			init.environ_map.get("NO_COLOR") == null and
			!std.mem.eql(u8, init.environ_map.get("TERM") orelse "", "dumb");
		var buffer: [640]u8 = undefined;
		const message = try summary.format(&buffer, .{
			.hidden = self.hidden,
			.gitignored = self.gitignored,
			.hidden_dirs = self.hidden_dirs,
			.gitignored_dirs = self.gitignored_dirs,
		}, styled);
		try output.writeStreamingAll(init.io, message);
	}
};

fn expandPattern(init: std.process.Init, source: []const u8, options: Options, filter: *ignore.Filter, skipped: *SkipSummary) !Expansion {
	const compiled = try globlike.compile(init.gpa, source, .{ .case_insensitive = options.ignore_case });
	var pattern = switch (compiled) {
		.diagnostic => |diagnostic| {
			try reportDiagnostic(init, "invalid pattern", diagnostic);
			return error.InvalidPattern;
		},
		.pattern => |value| value,
	};
	defer pattern.deinit();

	const plan = traversal.plan(source, options.ignore_case);
	var directory = (if (std.fs.path.isAbsolute(plan.root))
		std.Io.Dir.openDirAbsolute(init.io, plan.root, .{ .iterate = true })
	else
		std.Io.Dir.cwd().openDir(init.io, plan.root, .{ .iterate = true })) catch |err| {
		if (err == error.FileNotFound or err == error.NotDir) return .{};
		try reportError(init, "cannot open traversal root", err);
		return error.TraversalFailed;
	};
	defer directory.close(init.io);
	const cwd_absolute = try std.Io.Dir.cwd().realPathFileAlloc(init.io, ".", init.gpa);
	defer init.gpa.free(cwd_absolute);
	const root_absolute = try std.fs.path.resolve(init.gpa, &.{ cwd_absolute, plan.root });
	defer init.gpa.free(root_absolute);
	if (!options.include_gitignored) {
		if (try filter.excludedRoot(init, root_absolute)) |excluded| {
			try skipped.record(init, excluded, .gitignore, true);
			return .{};
		}
	}
	var walker = try directory.walkSelectively(init.gpa);
	defer walker.deinit();

	var expansion: Expansion = .{};
	var candidate_buffer: std.ArrayListUnmanaged(u8) = .empty;
	defer candidate_buffer.deinit(init.gpa);
	while (walker.next(init.io) catch |err| {
		try reportError(init, "cannot traverse directory", err);
		return error.TraversalFailed;
	}) |entry| {
		if (std.mem.indexOfScalar(u8, entry.path, '\n') != null) continue;
		candidate_buffer.clearRetainingCapacity();
		try candidate_buffer.appendSlice(init.gpa, plan.prefix);
		if (plan.prefix.len > 0 and plan.prefix[plan.prefix.len - 1] != '/') try candidate_buffer.append(init.gpa, '/');
		try candidate_buffer.appendSlice(init.gpa, entry.path);
		const candidate = candidate_buffer.items;
		var can_descend = entry.kind == .directory and (plan.max_depth == null or entry.depth() < plan.max_depth.?);
		const hidden = !options.include_dotfiles and !traversal.dotPathAllowed(source, candidate);
		const hidden_descent = can_descend and !options.include_dotfiles and !traversal.dotPathAllowedInner(source, candidate, true);
		const absolute = try std.fs.path.join(init.gpa, &.{ root_absolute, entry.path });
		defer init.gpa.free(absolute);
		const gitignored = !hidden and !options.include_gitignored and try filter.isIgnored(init, absolute, entry.kind == .directory);
		if ((hidden or gitignored) and can_descend) {
			try skipped.record(init, absolute, if (hidden) .hidden else .gitignore, true);
			continue;
		}
		const matched = switch (pattern.matches(candidate)) {
			.matched => |matched| matched,
			.diagnostic => |diagnostic| {
				try reportDiagnostic(init, "matching failed", diagnostic);
				return error.InvalidPattern;
			},
		};
		if (hidden_descent) {
			can_descend = false;
			if (!matched) try skipped.record(init, absolute, .hidden, true);
		}
		if (hidden or gitignored) {
			if (matched) try skipped.record(init, absolute, if (hidden) .hidden else .gitignore, false);
			continue;
		}
		if (matched) try expansion.matches.append(init.arena.allocator(), try init.arena.allocator().dupe(u8, candidate));
		if (can_descend) walker.enter(init.io, entry) catch |err| {
			try reportError(init, "cannot traverse directory", err);
			return error.TraversalFailed;
		};
	}
	return expansion;
}

fn writeResults(init: std.process.Init, items: []const []const u8, format: OutputFormat) !void {
	const out = std.Io.File.stdout();
	for (items) |item| switch (format) {
		.newline => {
			try out.writeStreamingAll(init.io, item);
			try out.writeStreamingAll(init.io, "\n");
		},
		.nul => {
			try out.writeStreamingAll(init.io, item);
			try out.writeStreamingAll(init.io, "\x00");
		},
		.space => {
			try cmd.writeShellEscaped(init, out, item);
			try out.writeStreamingAll(init.io, " ");
		},
		.double_quote => {
			try out.writeStreamingAll(init.io, "\"");
			for (item) |byte| {
				if (byte == '"') try out.writeStreamingAll(init.io, "\\\"") else try out.writeStreamingAll(init.io, &.{byte});
			}
			try out.writeStreamingAll(init.io, "\"\n");
		},
	};
	if (format == .space) try out.writeStreamingAll(init.io, "\n");
}

fn runCommand(init: std.process.Init, command: []const u8, args: []const []const u8) !u8 {
	var argv: std.ArrayListUnmanaged([]const u8) = .empty;
	try argv.append(init.arena.allocator(), command);
	try argv.appendSlice(init.arena.allocator(), args);
	var child = std.process.spawn(init.io, .{ .argv = argv.items }) catch |err| {
		try reportError(init, "cannot execute command", err);
		return 127;
	};
	return cmd.termExitCode(try child.wait(init.io));
}

fn runBatched(init: std.process.Init, command: []const u8, args: []const []const u8) !u8 {
	const budget = cmd.argBudget(init) orelse {
		try stderr(init, "Warning: ARG_MAX unavailable; batching one argument per command\n");
		var overall: u8 = 0;
		for (args, 0..) |arg, index| {
			const code = try runCommand(init, command, &.{arg});
			if (code != 0) overall = code;
			try reportBatch(init, index + 1, args.len);
		}
		return overall;
	};
	const base_size = command.len + 1;
	var chunk_budget = budget.safe / 2;
	if (chunk_budget <= base_size) chunk_budget = budget.safe;

	var chunks: std.ArrayListUnmanaged(struct { start: usize, end: usize }) = .empty;
	var start: usize = 0;
	var size = base_size;
	for (args, 0..) |arg, index| {
		const item_size = arg.len + 1;
		if (item_size + base_size > budget.safe) {
			try stderr(init, "Error: argument too long for system ARG_MAX; cannot batch safely: ");
			try stderr(init, arg);
			try stderr(init, "\n");
			return 2;
		}
		if (index > start and size + item_size > chunk_budget) {
			try chunks.append(init.arena.allocator(), .{ .start = start, .end = index });
			start = index;
			size = base_size;
		}
		size += item_size;
	}
	if (start < args.len) try chunks.append(init.arena.allocator(), .{ .start = start, .end = args.len });
	if (chunks.items.len > 1) {
		var buffer: [128]u8 = undefined;
		const prefix = if (cmd.argumentBytes(command, args) > budget.safe) "Results > ARG_MAX; batching results" else "Batching results";
		try stderr(init, try std.fmt.bufPrint(&buffer, "{s} into {d} batches:\n", .{ prefix, chunks.items.len }));
	}
	var overall: u8 = 0;
	for (chunks.items, 0..) |chunk, index| {
		const code = try runCommand(init, command, args[chunk.start..chunk.end]);
		if (code != 0) overall = code;
		try reportBatch(init, index + 1, chunks.items.len);
	}
	return overall;
}

fn reportBatch(init: std.process.Init, index: usize, count: usize) !void {
	var buffer: [128]u8 = undefined;
	if (index < count) {
		try stderr(init, try std.fmt.bufPrint(&buffer, "Batch {d}/{d} done (ETA ~{d}s)\n", .{ index, count, count - index }));
	} else {
		try stderr(init, try std.fmt.bufPrint(&buffer, "Batch {d}/{d} done\n", .{ index, count }));
	}
}

fn lessThanString(_: void, lhs: []const u8, rhs: []const u8) bool {
	return std.mem.lessThan(u8, lhs, rhs);
}

fn reportError(init: std.process.Init, context: []const u8, err: anyerror) !void {
	var buffer: [512]u8 = undefined;
	try stderr(init, try std.fmt.bufPrint(&buffer, "glob: {s}: {t}\n", .{ context, err }));
}

fn reportDiagnostic(init: std.process.Init, context: []const u8, diagnostic: globlike.Diagnostic) !void {
	var diagnostic_buffer: [512]u8 = undefined;
	const detail = diagnostic.message(&diagnostic_buffer);
	var message_buffer: [768]u8 = undefined;
	const message = if (diagnostic.offset) |offset|
		try std.fmt.bufPrint(&message_buffer, "glob: {s} at byte {d}: {s}\n", .{ context, offset, detail })
	else
		try std.fmt.bufPrint(&message_buffer, "glob: {s}: {s}\n", .{ context, detail });
	try stderr(init, message);
}
