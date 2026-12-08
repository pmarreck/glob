const std = @import("std");
const components = @import("component_walk.zig");

pub const Plan = struct { root: []const u8, prefix: []const u8, max_depth: ?usize };

pub const Walker = union(enum) {
	full: std.Io.Dir.SelectiveWalker,
	bounded: components.Walker,

	pub fn init(allocator: std.mem.Allocator, io: std.Io, directory: std.Io.Dir, shape: Plan, source: []const u8, ignore_case: bool) !Walker {
		const pattern = if (std.mem.startsWith(u8, source, "glob:")) source[5..] else source;
		const rest = std.mem.trimStart(u8, pattern[shape.prefix.len..], "/");
		if (shape.max_depth != null) {
			if (try components.Walker.init(allocator, io, directory, rest, ignore_case)) |walker| return .{ .bounded = walker };
		}
		return .{ .full = try directory.walkSelectively(allocator) };
	}

	pub fn next(self: *Walker, io: std.Io) !?std.Io.Dir.Walker.Entry {
		return switch (self.*) { .full => |*walker| try walker.next(io), .bounded => |*walker| try walker.next(io) };
	}

	pub fn enter(self: *Walker, io: std.Io, entry: std.Io.Dir.Walker.Entry) !void {
		switch (self.*) { .full => |*walker| try walker.enter(io, entry), .bounded => |*walker| try walker.enter(io, entry) }
	}

	pub fn deinit(self: *Walker, io: std.Io) void {
		switch (self.*) {
			.full => |*walker| { while (walker.stack.items.len > 0) walker.leave(io); walker.deinit(); },
			.bounded => |*walker| walker.deinit(io),
		}
	}
};

pub fn dotPathAllowed(pattern: []const u8, path: []const u8) bool {
	return dotPathAllowedInner(pattern, path, false);
}

pub fn dotPathAllowedInner(pattern: []const u8, path: []const u8, needs_descendant: bool) bool {
	if (!hasHiddenComponent(path)) return true;
	if (std.mem.startsWith(u8, pattern, "regex:") or std.mem.indexOf(u8, pattern, "%r") != null) return false;
	const glob_pattern = if (std.mem.startsWith(u8, pattern, "glob:")) pattern[5..] else pattern;
	return dotComponentsAllowed(trimPathPrefix(glob_pattern), trimPathPrefix(path), needs_descendant);
}

fn dotComponentsAllowed(pattern: []const u8, path: []const u8, needs_descendant: bool) bool {
	if (path.len == 0) return !needs_descendant or pattern.len > 0;
	if (pattern.len == 0) return false;
	const pattern_end = std.mem.indexOfScalar(u8, pattern, '/') orelse pattern.len;
	const path_end = std.mem.indexOfScalar(u8, path, '/') orelse path.len;
	const pattern_component = pattern[0..pattern_end];
	const path_component = path[0..path_end];
	const pattern_rest = trimLeadingSlashes(pattern[pattern_end..]);
	const path_rest = trimLeadingSlashes(path[path_end..]);
	if (std.mem.eql(u8, pattern_component, "**")) {
		if (dotComponentsAllowed(pattern_rest, path, needs_descendant)) return true;
		if (path_component[0] == '.') return false;
		return dotComponentsAllowed(pattern, path_rest, needs_descendant);
	}
	if (path_component[0] == '.' and !std.mem.startsWith(u8, pattern_component, ".")) return false;
	return dotComponentsAllowed(pattern_rest, path_rest, needs_descendant);
}

fn trimPathPrefix(path: []const u8) []const u8 {
	const without_current = if (std.mem.startsWith(u8, path, "./")) path[2..] else path;
	return trimLeadingSlashes(without_current);
}

fn trimLeadingSlashes(path: []const u8) []const u8 {
	return std.mem.trimStart(u8, path, "/");
}

fn hasHiddenComponent(path: []const u8) bool {
	var parts = std.mem.splitScalar(u8, path, '/');
	while (parts.next()) |part| if (part.len > 1 and part[0] == '.' and !std.mem.eql(u8, part, "..")) return true;
	return false;
}

pub fn plan(source: []const u8, case_insensitive: bool) Plan {
	// This is a conservative filesystem work bound, never a second matcher.
	// Regex fragments, globstar and extglob repetition may consume an
	// unbounded number of separators; globlike still decides every match.
	if (std.mem.startsWith(u8, source, "regex:")) return .{ .root = ".", .prefix = "", .max_depth = null };
	const pattern = if (std.mem.startsWith(u8, source, "glob:")) source[5..] else source;
	const special = std.mem.indexOfAny(u8, pattern, "*?[%{\\+@!(") orelse pattern.len;
	const literal_end = if (case_insensitive) 0 else special;
	const slash = std.mem.lastIndexOfScalar(u8, pattern[0..literal_end], '/');
	const absolute = std.mem.startsWith(u8, pattern, "/");
	const prefix = if (slash) |at| pattern[0..if (at == 0) 1 else at] else if (absolute) "/" else if (std.mem.startsWith(u8, pattern, "./")) "." else "";
	const rest = if (prefix.len > 0) std.mem.trimStart(u8, pattern[prefix.len..], "/") else pattern;
	const recursive = std.mem.indexOf(u8, pattern, "**") != null or
		std.mem.indexOfScalar(u8, pattern, '%') != null or
		(std.mem.indexOfScalar(u8, rest, '(') != null and std.mem.indexOfScalar(u8, rest, '/') != null);
	return .{
		.root = if (prefix.len == 0) "." else prefix,
		.prefix = prefix,
		.max_depth = if (recursive) null else std.mem.countScalar(u8, rest, '/') + 1,
	};
}
