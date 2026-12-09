const std = @import("std");
const bus_mod = @import("bus.zig");
const cpu_mod = @import("cpu.zig");
const ppu_mod = @import("ppu.zig");
const cartridge = @import("cartridge.zig");
const apu_mod = @import("apu.zig");

test "official instruction" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/nestest.nes");
    defer cart.deinit(allocator);

    var bus = bus_mod.Bus.init(&cart);
    var cpu = cpu_mod.CPU.init(&bus);
    cpu.reset();
    cpu.pc = 0xC000;
    cpu.cycles = 7;

    for (0..5003) |_| {
        try cpu.step();
    }

    // 检查 CPU 状态
    try std.testing.expectEqual(@as(u16, 0xC6BD), cpu.pc);
    try std.testing.expectEqual(@as(u8, 0xAA), cpu.a);
    try std.testing.expectEqual(@as(u8, 0x97), cpu.x);
    try std.testing.expectEqual(@as(u8, 0x4E), cpu.y);
    try std.testing.expectEqual(@as(u8, 0xEF), cpu.status);
    try std.testing.expectEqual(@as(u8, 0xF9), cpu.sp);
    try std.testing.expectEqual(@as(u64, 14579), cpu.cycles);
}

test "ppu read" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/SMB.nes");
    defer cart.deinit(allocator);

    var ppu = ppu_mod.PPU.init(&cart);
    for (0..8) |addr| {
        const a: u16 = @intCast(addr);
        const value = ppu.read(a);
        std.debug.print("0x{X:0>2}\n", .{value});
    }

    ppu.write(0x2000, 0xAA);
    var v1 = ppu.read(0x2000);
    var v2 = ppu.read(0x2800);
    std.debug.print("0x2000 is: {X:0>2}\n0x2800 is: {X:0>2}\n", .{ v1, v2 });

    ppu.write(0x2400, 0xBB);
    v1 = ppu.read(0x2400);
    v2 = ppu.read(0x2C00);
    std.debug.print("0x2400 is: {X:0>2}\n0x2C00 is: {X:0>2}\n", .{ v1, v2 });
}

test "ppu reg" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/SMB.nes");
    defer cart.deinit(allocator);
    var bus = bus_mod.Bus.init(&cart);

    // ===== 测试读写功能 =====
    bus.write(0x2006, 0x3F);
    bus.write(0x2006, 0x00);
    bus.write(0x2007, 0x0F);
    // 每次读写2007，地址会自动加一，需要重新定位内存地址
    bus.write(0x200E, 0x3F);
    bus.write(0x200E, 0x00);

    std.debug.print("It's palette ram\n", .{});
    std.debug.print("address is {X:0>2}\n======\n", .{bus.ppu.ppu_addr});
    try std.testing.expectEqual(@as(u8, 0x0F), bus.read(0x2007));

    // ===== 测试VRAM increment =====
    bus.write(0x2000, 0x00);
    try std.testing.expectEqual(@as(u8, 1), bus.ppu.ppu_addr_step);

    bus.write(0x2000, 0x04);
    try std.testing.expectEqual(@as(u8, 32), bus.ppu.ppu_addr_step);

    bus.write(0x2006, 0x20);
    bus.write(0x2006, 0x00);

    std.debug.print("address is {X:0>2}\n", .{bus.ppu.ppu_addr});
    bus.write(0x2007, 0x11);
    std.debug.print("address is {X:0>2}\n=====\n", .{bus.ppu.ppu_addr});
    bus.write(0x2007, 0x22);

    bus.write(0x2006, 0x20);
    bus.write(0x2006, 0x00);
    std.debug.print("address is {X:0>2}\n", .{bus.ppu.ppu_addr});
    try std.testing.expectEqual(@as(u8, 0x00), bus.read(0x2007));
    std.debug.print("address is {X:0>2}\n", .{bus.ppu.ppu_addr});
    try std.testing.expectEqual(@as(u8, 0x11), bus.read(0x2007));
    std.debug.print("address is {X:0>2}\n", .{bus.ppu.ppu_addr});
    try std.testing.expectEqual(@as(u8, 0x22), bus.read(0x2007));
    std.debug.print("address is {X:0>2}\n", .{bus.ppu.ppu_addr});
}

test "ppu attr" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/SMB.nes");
    defer cart.deinit(allocator);
    var bus = bus_mod.Bus.init(&cart);
    bus.write(0x2006, 0x23);
    bus.write(0x2006, 0xC0);
    bus.write(0x2007, 0x9C);

    const result1 = ppu_mod.getBackgroundPaletteID(&bus.ppu, 0, 0);
    const result2 = ppu_mod.getBackgroundPaletteID(&bus.ppu, 2, 0);
    const result3 = ppu_mod.getBackgroundPaletteID(&bus.ppu, 0, 2);
    const result4 = ppu_mod.getBackgroundPaletteID(&bus.ppu, 2, 2);

    std.debug.print("{any}\n{any}\n{any}\n{any}\n", .{ result1, result2, result3, result4 });
}

test "ppu step" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/SMB.nes");
    defer cart.deinit(allocator);
    var bus = bus_mod.Bus.init(&cart);
    var cpu = cpu_mod.CPU.init(&bus);
    cpu.handleNmi();
    std.debug.print("pc: {X:0>4}\n", .{cpu.pc});
    std.debug.print("sp: {X:0>4}\n", .{cpu.sp});
    std.debug.print("cycles: {d}\n\n", .{cpu.cycles});

    bus.write(0x2000, 0x80);
    for (0..241 * 341 + 1) |_| {
        bus.ppu.step();
    }
    std.debug.print("ppu status: {b:0>8}\n", .{bus.ppu.status});
    std.debug.print("ppu ctrl: {b:0>8}\n", .{bus.ppu.ctrl});
    std.debug.print("ppu nmi: {any}\n", .{bus.ppu.nmi_pending});
    std.debug.print("ppu dot: {d}\n", .{bus.ppu.dot});
    std.debug.print("ppu scanlines: {d}\n", .{bus.ppu.scanline});

    for (0..30 * 341) |_| {
        bus.ppu.step();
    }
    std.debug.print("\n\nppu status: {b:0>8}\n", .{bus.ppu.status});
    std.debug.print("ppu ctrl: {b:0>8}\n", .{bus.ppu.ctrl});
    std.debug.print("ppu nmi: {any}\n", .{bus.ppu.nmi_pending});
    std.debug.print("ppu dot: {d}\n", .{bus.ppu.dot});
    std.debug.print("ppu scanlines: {d}\n", .{bus.ppu.scanline});
}

test "ppu oam" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/SMB.nes");
    defer cart.deinit(allocator);
    var bus = bus_mod.Bus.init(&cart);

    bus.write(0x2003, 0xFE);

    bus.write(0x0200, 0x11);
    bus.write(0x0201, 0x22);
    bus.write(0x0202, 0x33);

    bus.write(0x4014, 0x02);

    std.debug.print("OAM[0xFE]: {X:0>2}\n", .{bus.ppu.oam[0xFE]});
    std.debug.print("OAM[0xFF]: {X:0>2}\n", .{bus.ppu.oam[0xFF]});
    std.debug.print("OAM[0x00]: {X:0>2}\n", .{bus.ppu.oam[0x00]});
    try std.testing.expectEqual(@as(u8, 0x11), bus.ppu.oam[0xFE]);
    try std.testing.expectEqual(@as(u8, 0x22), bus.ppu.oam[0xFF]);
    try std.testing.expectEqual(@as(u8, 0x33), bus.ppu.oam[0x00]);
}

test "ppu loopy" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/SMB.nes");
    defer cart.deinit(allocator);
    var bus = bus_mod.Bus.init(&cart);

    // Select nametable 3
    bus.write(0x2000, 0x03);

    // Horizontal scroll
    bus.write(0x2005, 0x2D);
    std.debug.print("fine_x: {X:0>2}\n", .{bus.ppu.fine_x});
    std.debug.print("t: {X:0>2}\n", .{bus.ppu.t});

    try std.testing.expectEqual(@as(u3, 5), bus.ppu.fine_x);
    try std.testing.expectEqual(@as(u16, 3), (bus.ppu.t >> 10) & 0x03);

    // Vertical scroll
    bus.write(0x2005, 0x6B);
    try std.testing.expectEqual(@as(u16, 5), bus.ppu.t & 0x1F);
    try std.testing.expectEqual(@as(u16, 13), (bus.ppu.t >> 5) & 0x1F);
    try std.testing.expectEqual(@as(u16, 3), (bus.ppu.t >> 12) & 0x07);

    bus.write(0x2006, 0x3F);
    bus.write(0x2006, 0x00);

    try std.testing.expectEqual(@as(u16, 0x3F00), bus.ppu.v);
}

test "apu pulse" {
    var pulse = apu_mod.Pulse{
        .duty = 2,
        .timer_period = 3,
    };

    for (0..9) |_| {
        pulse.clockTimer();
        const result = pulse.output();
        std.debug.print("{d}\n", .{result});
    }
}

test "apu_pulse1" {
    // create allocator
    const allocator = std.testing.allocator;
    // create IO
    var threaded: std.Io.Threaded = .init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var cart = try cartridge.loadCartridge(io, allocator, "roms/SMB.nes");
    defer cart.deinit(allocator);
    var bus = bus_mod.Bus.init(&cart);

    bus.write(0x4015, 0x01);
    bus.write(0x4000, 0xBF);
    bus.write(0x4002, 0xFD);
    bus.write(0x4003, 0x00);

    try std.testing.expectEqual(true, bus.apu.pulse1.enable);
    try std.testing.expectEqual(@as(u2, 2), bus.apu.pulse1.duty);
    try std.testing.expectEqual(@as(u8, 15), bus.apu.pulse1.volume);
    try std.testing.expectEqual(true, bus.apu.pulse1.constant_volume);
    try std.testing.expectEqual(@as(u16, 253), bus.apu.pulse1.timer_period);
}

test "pulse_envelope_decay" {
    var pulse = apu_mod.Pulse{
        .enable = true,
        .volume = 0,
        .constant_volume = false,
        .envelope_start = true,
    };

    pulse.clockEnvelope();
    try std.testing.expectEqual(@as(u8, 15), pulse.envelope_decay);

    pulse.clockEnvelope();
    try std.testing.expectEqual(@as(u8, 14), pulse.envelope_decay);
}

test "pulse_length_counter" {
    var pulse = apu_mod.Pulse{
        .enable = true,
        .length_counter = 3,
        .length_halt = false,
    };

    pulse.clockLength();
    pulse.clockLength();
    pulse.clockLength();
    try std.testing.expectEqual(@as(u8, 0), pulse.length_counter);
}

test "APU_frame_counter" {
    var apu = apu_mod.APU{};

    apu.pulse1.enable = true;
    apu.pulse1.volume = 0;
    apu.pulse1.envelope_start = true;
    apu.pulse1.length_counter = 10;

    for (0..7457) |_| {
        apu.step();
    }
    try std.testing.expectEqual(@as(u8, 15), apu.pulse1.envelope_decay);
    try std.testing.expectEqual(@as(u8, 10), apu.pulse1.length_counter);

    for (0..7456) |_| {
        apu.step();
    }
    try std.testing.expectEqual(@as(u8, 9), apu.pulse1.length_counter);
}

test "Pulse_sweep_negate_difference" {
    var p1 = apu_mod.Pulse{
        .channel = 1,
        .timer_period = 400,
        .sweep_negate = true,
        .sweep_shift = 2,
    };

    var p2 = apu_mod.Pulse{
        .channel = 2,
        .timer_period = 400,
        .sweep_negate = true,
        .sweep_shift = 2,
    };

    try std.testing.expectEqual(
        @as(i32, 299),
        p1.sweepTargetTimer(),
    );

    try std.testing.expectEqual(
        @as(i32, 300),
        p2.sweepTargetTimer(),
    );
}

test "Pulse_sweep_changes_timer" {
    var pulse = apu_mod.Pulse{
        .channel = 2,
        .timer_period = 400,
        .sweep_enable = true,
        .sweep_negate = true,
        .sweep_shift = 2,
    };

    pulse.clockSweep();

    try std.testing.expectEqual(
        @as(u16, 300),
        pulse.timer_period,
    );
}

test "Two_independent_pulse_channels" {
    var apu = apu_mod.APU{};

    apu.write(0x4015, 0x03);

    apu.write(0x4002, 0xFD);
    apu.write(0x4003, 0x00);

    apu.write(0x4006, 0x52);
    apu.write(0x4007, 0x01);

    try std.testing.expectEqual(
        @as(u16, 253),
        apu.pulse1.timer_period,
    );

    try std.testing.expectEqual(
        @as(u16, 338),
        apu.pulse2.timer_period,
    );
}

test "Triangle_and_Noise" {
    // Triangle sequence wrap
    var tri = apu_mod.Triangle{
        .enable = true,
        .sequence_step = 31,
        .length_counter = 10,
        .linear_counter = 10,
    };

    tri.clockTimer();

    try std.testing.expectEqual(
        @as(u5, 0),
        tri.sequence_step,
    );

    // Linear counter reload
    tri.write(0x4008, 0x85);
    tri.linear_reload_flag = true;
    tri.clockLinear();

    try std.testing.expectEqual(
        @as(u8, 5),
        tri.linear_counter,
    );

    // Noise LFSR
    var noise = apu_mod.Noise{};
    noise.clockTimer();

    try std.testing.expectEqual(
        @as(u16, 0x4000),
        noise.shift_reg,
    );
}

test "dmc" {
    var dmc = apu_mod.DMC{};

    dmc.write(0x4012, 0x20);
    dmc.write(0x4013, 0x02);
    dmc.setEnabled(true);
    try std.testing.expectEqual(@as(u16, 0xC800), dmc.current_address);
    try std.testing.expectEqual(@as(u16, 33), dmc.bytes_remaining);

    dmc.supplySample(0x05);
    try std.testing.expectEqual(@as(?u8, 0x05), dmc.sample_buffer);
    try std.testing.expectEqual(@as(u16, 0xC801), dmc.current_address);
    try std.testing.expectEqual(@as(u16, 32), dmc.bytes_remaining);

    var test_dmc = apu_mod.DMC{
        .shift_register = 0x05,
        .bits_remaining = 8,
        .silence = false,
        .output_level = 64,
    };

    test_dmc.clockOutput();
    try std.testing.expectEqual(@as(u8, 66), test_dmc.output_level);

    test_dmc.clockOutput();
    try std.testing.expectEqual(@as(u8, 64), test_dmc.output_level);
}
