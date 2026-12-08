//! Bounded path walking: enumerate wildcard components, probe literal ones.
//! Matching stays in globlike; unsupported path shapes use the existing walker.
const std = @import("std");
const globlike = @import("globlike");
const Allocator = std.mem.Allocator;
const Dir = std.Io.Dir;

pub const Walker = struct {
	allocator: Allocator,
	components: std.ArrayListUnmanaged(Component) = .empty,
	stack: std.ArrayListUnmanaged(Frame) = .empty,
	names: std.ArrayListUnmanaged(u8) = .empty,

	const Component = struct { text: []const u8, matcher: ?globlike.Pattern };
	const Frame = struct {
		dir: Dir,
		iterator: Dir.Iterator,
		component: usize,
		dirname_len: usize,
		used_literal: bool = false,
	};

	pub fn init(allocator: Allocator, io: std.Io, root: Dir, rest: []const u8, ignore_case: bool) !?Walker {
		if (!supported(rest)) return null;
		var self: Walker = .{ .allocator = allocator };
		errdefer self.deinit(io);
		var parts = std.mem.splitScalar(u8, rest, '/');
		while (parts.next()) |part| {
			var matcher: ?globlike.Pattern = null;
			if (ignore_case or std.mem.indexOfAny(u8, part, "*?[") != null) {
				const source = try std.mem.concat(allocator, u8, &.{ "glob:", part });
				defer allocator.free(source);
				const compiled = try globlike.compile(allocator, source, .{ .case_insensitive = ignore_case });
				switch (compiled) {
					.pattern => |value| matcher = value,
					.diagnostic => { self.deinit(io); return null; },
				}
			}
			errdefer if (matcher) |*value| value.deinit();
			try self.components.append(allocator, .{ .text = part, .matcher = matcher });
		}
		try self.stack.append(allocator, .{ .dir = root, .iterator = root.iterate(), .component = 0, .dirname_len = 0 });
		return self;
	}

	pub fn next(self: *Walker, io: std.Io) !?Dir.Walker.Entry {
		while (self.stack.items.len > 0) {
			const frame = &self.stack.items[self.stack.items.len - 1];
			const component = &self.components.items[frame.component];
			const entry: Dir.Entry = if (component.matcher != null)
				(try frame.iterator.next(io)) orelse { self.leave(io); continue; }
			else literal: {
				if (frame.used_literal) { self.leave(io); continue; }
				frame.used_literal = true;
				const stat = frame.dir.statFile(io, component.text, .{ .follow_symlinks = false }) catch |err| {
					if (err == error.FileNotFound or err == error.NotDir) continue;
					return err;
				};
				break :literal .{ .name = component.text, .kind = stat.kind, .inode = stat.inode };
			};
			self.names.shrinkRetainingCapacity(frame.dirname_len);
			if (frame.dirname_len > 0) try self.names.append(self.allocator, '/');
			const basename_start = self.names.items.len;
			try self.names.appendSlice(self.allocator, entry.name);
			try self.names.append(self.allocator, 0);
			const end = self.names.items.len - 1;
			return .{ .dir = frame.dir, .path = self.names.items[0..end :0], .basename = self.names.items[basename_start..end :0], .kind = entry.kind };
		}
		return null;
	}

	pub fn enter(self: *Walker, io: std.Io, entry: Dir.Walker.Entry) !void {
		const frame = &self.stack.items[self.stack.items.len - 1];
		if (self.components.items[frame.component].matcher) |*matcher| {
			switch (matcher.matches(entry.basename)) {
				.matched => |matched| if (!matched) return,
				.diagnostic => return error.InvalidPattern,
			}
		}
		const next_component = frame.component + 1;
		if (next_component == self.components.items.len) return;
		var child = try entry.dir.openDir(io, entry.basename, .{ .iterate = self.components.items[next_component].matcher != null });
		errdefer child.close(io);
		try self.stack.append(self.allocator, .{ .dir = child, .iterator = child.iterateAssumeFirstIteration(), .component = next_component, .dirname_len = self.names.items.len - 1 });
	}

	fn leave(self: *Walker, io: std.Io) void {
		var frame = self.stack.pop().?;
		if (self.stack.items.len > 0) frame.dir.close(io);
	}

	pub fn deinit(self: *Walker, io: std.Io) void {
		while (self.stack.items.len > 0) self.leave(io);
		for (self.components.items) |*component| if (component.matcher) |*matcher| matcher.deinit();
		self.components.deinit(self.allocator);
		self.stack.deinit(self.allocator);
		self.names.deinit(self.allocator);
	}
};

fn supported(rest: []const u8) bool {
	// Conservative eligibility, not syntax interpretation. Ambiguous separators,
	// escapes, regex and groups remain the full matcher's responsibility.
	if (rest.len == 0 or std.mem.indexOfAny(u8, rest, "%\\(") != null or std.mem.indexOf(u8, rest, "**") != null) return false;
	var in_class = false;
	for (rest, 0..) |byte, index| {
		if (byte == '[') {
			if (in_class or (index + 1 < rest.len and rest[index + 1] == ']')) return false;
			if (index + 2 < rest.len and (rest[index + 1] == '!' or rest[index + 1] == '^') and rest[index + 2] == ']') return false;
			in_class = true;
		} else if (byte == ']') {
			in_class = false;
		} else if (byte == '/' and in_class) return false;
	}
	var parts = std.mem.splitScalar(u8, rest, '/');
	while (parts.next()) |part| if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return false;
	return true;
}
