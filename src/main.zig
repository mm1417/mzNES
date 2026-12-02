const std = @import("std");
const bus_mod = @import("bus.zig");
const cpu_mod = @import("cpu.zig");
const ppu_mod = @import("ppu.zig");
const sdl = @import("sdl.zig");
const cartridge = @import("cartridge.zig");
const btn_mod = @import("controller.zig");

const SCREEN_WIDTH: u16 = 256;
const SCREEN_HEIGHT: u16 = 240;

var framebuffer: [SCREEN_WIDTH * SCREEN_HEIGHT]u32 = undefined;
var frame: u32 = 0;

fn drawTextPattern(buf: []u32, frame_count: u32) void {
    for (0..SCREEN_HEIGHT) |y| {
        for (0..SCREEN_WIDTH) |x| {
            const index = y * SCREEN_WIDTH + x;

            if (((x + frame_count) / 16 + y / 16) % 2 == 0) {
                buf[index] = 0xFFFF_0000;
            } else {
                buf[index] = 0xFF00_0000;
            }
        }
    }
}

fn showTileMap(tile: []const u8) [64 * 512]u32 {
    const tile_count = tile.len / 16;
    var flat_arr: [64 * 512]u3 = undefined;
    var color_arr: [64 * 512]u32 = undefined;

    const TILE_PER_ROW = 32; // 一行32个tile

    var i: usize = 0;
    while (i < tile_count) : (i += 1) {
        const tile_x = i % TILE_PER_ROW;
        const tile_y = i / TILE_PER_ROW;

        const lo_start = i * 16;
        const hi_start = lo_start + 8;
        const low_plane = tile[lo_start..hi_start];
        const high_plane = tile[hi_start .. hi_start + 8];

        for (0..8) |y| {
            for (0..8) |x| {
                const bit: u3 = @intCast(7 - x);
                const lo: u1 = @truncate((low_plane[y] >> bit) & 0x1);
                const hi: u1 = @truncate((high_plane[y] >> bit) & 0x1);

                const px = tile_x * 8 + x;
                const py = tile_y * 8 + y;
                flat_arr[py * 256 + px] = (@as(u3, hi) << 1) | @as(u3, lo);
            }
        }
    }

    for (0..flat_arr.len) |v| {
        switch (flat_arr[v]) {
            1 => color_arr[v] = 0xFF54_5454,
            0 => color_arr[v] = 0xFF00_0000,
            2 => color_arr[v] = 0xFF98_9898,
            3 => color_arr[v] = 0xFFEC_ECEC,
            else => {},
        }
    }
    return color_arr;
}

fn pollInput(gamepad: ?*sdl.SDL_Gamepad) u8 {
    var buttons: u8 = 0;

    const keys = sdl.SDL_GetKeyboardState(null);

    // Keyboard
    if (keys[29]) buttons |= btn_mod.Buttons.A; // Z
    if (keys[27]) buttons |= btn_mod.Buttons.B; // X
    if (keys[229]) buttons |= btn_mod.Buttons.Select; // RShift
    if (keys[40]) buttons |= btn_mod.Buttons.Start; // Enter

    if (keys[82]) buttons |= btn_mod.Buttons.Up;
    if (keys[81]) buttons |= btn_mod.Buttons.Down;
    if (keys[80]) buttons |= btn_mod.Buttons.Left;
    if (keys[79]) buttons |= btn_mod.Buttons.Right;

    // Gamepad
    if (gamepad) |pad| {
        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_A))
            buttons |= btn_mod.Buttons.A;

        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_B))
            buttons |= btn_mod.Buttons.B;

        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_BACK))
            buttons |= btn_mod.Buttons.Select;

        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_START))
            buttons |= btn_mod.Buttons.Start;

        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_UP))
            buttons |= btn_mod.Buttons.Up;

        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_DOWN))
            buttons |= btn_mod.Buttons.Down;

        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_LEFT))
            buttons |= btn_mod.Buttons.Left;

        if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_RIGHT))
            buttons |= btn_mod.Buttons.Right;

        // Left analog stick, with deadzone
        const deadzone: i16 = 12000;

        const lx = sdl.SDL_GetGamepadAxis(pad, sdl.AXIS_LEFT_X);
        const ly = sdl.SDL_GetGamepadAxis(pad, sdl.AXIS_LEFT_Y);

        if (lx < -deadzone) buttons |= btn_mod.Buttons.Left;
        if (lx > deadzone) buttons |= btn_mod.Buttons.Right;
        if (ly < -deadzone) buttons |= btn_mod.Buttons.Up;
        if (ly > deadzone) buttons |= btn_mod.Buttons.Down;
    }

    return buttons;
}

// ======== MAIN ========
pub fn main(init: std.process.Init) !void {
    var cart = try cartridge.loadCartridge(init.io, init.gpa, "roms/SMB.nes");
    defer cart.deinit(init.gpa);

    var bus = bus_mod.Bus.init(&cart);
    var cpu = cpu_mod.CPU.init(&bus);

    cpu.reset();

    // ===== test =====
    // ppu_mod.renderBackground(&ppu, &framebuffer);
    // const chr_exam: []const u8 = bus.cartridge.chr_rom;
    // _ = showTileMap(chr_exam);
    // ----- test -----

    // ======== 初始化SDL ========
    if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO | sdl.SDL_INIT_GAMEPAD)) {
        return error.SDLInitFailed;
    }
    defer sdl.SDL_Quit();

    const window = sdl.SDL_CreateWindow("zmNES", 768, 720, 0) orelse return error.SDLCreateWindowFailed;
    defer sdl.SDL_DestroyWindow(window);

    const renderer = sdl.SDL_CreateRenderer(window, null) orelse return error.SDLCreateRendererFailed;
    defer sdl.SDL_DestroyRenderer(renderer);

    const texture = sdl.SDL_CreateTexture(
        renderer,
        sdl.SDL_PIXELFORMAT_ARGB8888,
        sdl.SDL_TEXTUREACCESS_STREAMING,
        SCREEN_WIDTH,
        SCREEN_HEIGHT,
    ) orelse return error.SDLCreateTextureFailed;
    defer sdl.SDL_DestroyTexture(texture);

    if (!sdl.SDL_SetTextureScaleMode(texture, .nearest)) {
        return error.SDLSetTextureScaleModeFailed;
    }

    var running = true;
    var buttons: u8 = undefined;
    // !!IMPORTANT!! 数据类型必须是f32！
    const DST = struct {
        x: f32 = 0,
        y: f32 = 0,
        w: f32 = 256 * 3,
        h: f32 = 240 * 3,
        // x: f32 = 10,
        // y: f32 = 10,
        // w: f32 = 256 * 2.5,
        // h: f32 = 128 * 2.5,
    };

    var fps_frames: u32 = 0;
    var fps_start = sdl.SDL_GetPerformanceCounter();
    const fps_frequency = sdl.SDL_GetPerformanceFrequency();

    const TARGET_FPS: u64 = 60;
    const NS_PER_SECOND: u64 = 1_000_000_000;
    const FRAME_TIME_NS: u64 = NS_PER_SECOND / TARGET_FPS;

    var next_frame_time = sdl.SDL_GetTicksNS() + FRAME_TIME_NS;

    // -------- 枚举手柄 --------
    var gamepad: ?*sdl.SDL_Gamepad = null;
    var count: c_int = 0;
    const gamepads = sdl.SDL_GetGamepads(&count);

    if (gamepads) |ids| {
        defer sdl.SDL_free(@ptrCast(ids));

        if (count > 0) {
            gamepad = sdl.SDL_OpenGamepad(ids[0]);

            if (gamepad) |pad| {
                if (sdl.SDL_GetGamepadName(pad)) |name| {
                    std.debug.print("gamepad connected: {s}\n", .{std.mem.span(name)});
                }
            }
        }
    }

    defer {
        if (gamepad) |pad| { // 如果gamepad非空，则解包为pad，非循环语句!
            sdl.SDL_CloseGamepad(pad);
        }
    }

    // ======== main loop here ========
    while (running) {
        const dst = DST{};

        // ----- collect buttons -----
        if (bus.ppu.controller_sampling == true) {
            var event: sdl.SDL_Event = undefined;
            // SDL_PollEvent 函数如果每个CPU周期都执行的话，链接手柄后会严重影响FPS！！！
            while (sdl.SDL_PollEvent(&event)) {
                if (event.type == sdl.SDL_EVENT_QUIT) {
                    running = false;
                }
            }

            bus.ppu.controller_sampling = false;
            buttons = pollInput(gamepad);
            bus.controller.setButtons(buttons);
        }

        // ----- step -----
        const before_cycles = cpu.cycles;
        try cpu.step();

        const used_cycles = cpu.cycles - before_cycles;
        for (0..used_cycles * 3) |_| {
            bus.ppu.step();

            if (bus.ppu.scanline_start) {
                ppu_mod.renderScanline(&bus.ppu, &framebuffer, @intCast(bus.ppu.scanline));
            }
        }

        if (bus.ppu.nmi_pending) {
            bus.ppu.nmi_pending = false;
            const nmi_before = cpu.cycles;
            cpu.handleNmi();
            const nmi_used = cpu.cycles - nmi_before;
            for (0..nmi_used * 3) |_| {
                bus.ppu.step();

                if (bus.ppu.scanline_start) {
                    ppu_mod.renderScanline(&bus.ppu, &framebuffer, @intCast(bus.ppu.scanline));
                }
            }
        }

        // ----- FRAME COMPLETE -----
        if (bus.ppu.frame_complete) {
            bus.ppu.frame_complete = false;

            // ppu_mod.renderBackground(&bus.ppu, &framebuffer);
            ppu_mod.renderSprite(&bus.ppu, &framebuffer);

            _ = sdl.SDL_UpdateTexture(texture, null, &framebuffer, SCREEN_WIDTH * @sizeOf(u32));
            _ = sdl.SDL_RenderClear(renderer);
            _ = sdl.SDL_RenderTexture(renderer, texture, null, &dst);
            _ = sdl.SDL_RenderPresent(renderer);

            // ----- Frame limiter -----
            const fl_now = sdl.SDL_GetTicksNS();

            if (fl_now < next_frame_time) {
                sdl.SDL_DelayPrecise(next_frame_time - fl_now);
            }

            // 计算下一帧的目标时间
            next_frame_time += FRAME_TIME_NS;

            // 如果模拟或渲染太慢，不要无限追赶
            const after = sdl.SDL_GetTicksNS();

            if (after > next_frame_time) {
                next_frame_time = after + FRAME_TIME_NS;
            }

            // ----- Frame check -----
            fps_frames += 1;
            if (fps_frames >= 120) {
                const now = sdl.SDL_GetPerformanceCounter();

                const elapsed =
                    @as(f64, @floatFromInt(now - fps_start)) /
                    @as(f64, @floatFromInt(fps_frequency));

                const fps =
                    @as(f64, @floatFromInt(fps_frames)) / elapsed;

                std.debug.print("FPS: {d:.2}\n", .{fps});

                fps_frames = 0;
                fps_start = now;
            }
        }
    }
    // -------- main loop here --------
}
