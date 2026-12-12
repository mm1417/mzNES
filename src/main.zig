const std = @import("std");
const bus_mod = @import("bus.zig");
const cpu_mod = @import("cpu.zig");
const ppu_mod = @import("ppu.zig");
const apu_mod = @import("apu.zig");
const sdl = @import("sdl.zig");
const cartridge = @import("cartridge.zig");
const btn_mod = @import("controller.zig");

const SCREEN_WIDTH: u16 = 256;
const SCREEN_HEIGHT: u16 = 240;

const CPU_HZ: u64 = 1_789_773;
const SAMPLE_RATE: u64 = 48_000;
var sample_accumulator: u64 = 0;
var audio_samples: [2048]f32 = undefined;
var sample_count: usize = 0;

var framebuffer: [SCREEN_WIDTH * SCREEN_HEIGHT]u32 = undefined;
var frame: u32 = 0;

fn dmaStallCycles(cpu_cycles: u64) u64 {
    // CPU 周期数为偶数，则返回513
    // CPU 周期数为奇数，则返回514
    return 513 + (cpu_cycles & 1);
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

fn mixedSample(apu: *const apu_mod.APU) f32 {
    const p1: f64 = @floatFromInt(apu.pulse1.output());
    const p2: f64 = @floatFromInt(apu.pulse2.output());
    const tri: f64 = @floatFromInt(apu.triangle.output());
    const noi: f64 = @floatFromInt(apu.noise.output());
    const dmc: f64 = @floatFromInt(apu.dmc.output());

    const pulse_sum = p1 + p2;

    const pulse_out: f64 =
        if (pulse_sum == 0)
            0
        else
            95.88 / (8128.0 / pulse_sum + 100.0);

    const tnd_input = tri / 8227.0 + noi / 12241.0 + dmc / 22638.0;

    const tnd_out: f64 =
        if (tnd_input == 0)
            0
        else
            159.79 / (1.0 / tnd_input + 100.0);

    const mixed = pulse_out + tnd_out;

    return @floatCast(mixed * 0.5);
}

// ======== MAIN ========
pub fn main(init: std.process.Init) !void {
    // 那命令行参数
    var args = try init.minimal.args.iterateAllocator(init.gpa);

    // 第一个参数是程序自身，掠过
    _ = args.next();

    // 第二个参数是ROM文件路径
    const rom_path = args.next() orelse {
        std.debug.print("Usage: zmNES.exe <rom_file.nes>\n", .{});
        return;
    };
    std.debug.print("Loading ROM: {s}\n", .{rom_path});

    // 加载制定ROM
    var cart = try cartridge.loadCartridge(init.io, init.gpa, rom_path);
    defer cart.deinit(init.gpa);

    var bus = bus_mod.Bus.init(&cart);
    var cpu = cpu_mod.CPU.init(&bus);

    cpu.reset();

    // ======== 初始化SDL ========
    if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO | sdl.SDL_INIT_GAMEPAD | sdl.SDL_INIT_AUDIO)) {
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

    // var fps_frames: u32 = 0;
    // var fps_start = sdl.SDL_GetPerformanceCounter();
    // const fps_frequency = sdl.SDL_GetPerformanceFrequency();

    const TARGET_FPS: u64 = 60;
    const NS_PER_SECOND: u64 = 1_000_000_000;
    const FRAME_TIME_NS: u64 = NS_PER_SECOND / TARGET_FPS;

    var next_frame_time = sdl.SDL_GetTicksNS() + FRAME_TIME_NS;

    // 创建AudioStream
    if (sdl.SDL_GetAudioDeviceName(sdl.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK)) |name| {
        std.debug.print("Audio device: {s}\n", .{
            std.mem.span(name),
        });
    }

    const spec = sdl.SDL_AudioSpec{
        .format = sdl.SDL_AUDIO_F32,
        .channels = 1,
        .freq = 48000,
    };

    const stream = sdl.SDL_OpenAudioDeviceStream(
        sdl.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,
        &spec,
        null,
        null,
    ) orelse {
        std.debug.print(
            "Audio open failed: {s}\n",
            .{std.mem.span(sdl.SDL_GetError())},
        );
        return error.AudioOpenFailed;
    };

    defer sdl.SDL_DestroyAudioStream(stream);

    if (!sdl.SDL_ResumeAudioStreamDevice(stream)) {
        std.debug.print(
            "Audio resume failed: {s}\n",
            .{std.mem.span(sdl.SDL_GetError())},
        );
        return error.AudioResumeFailed;
    }

    std.debug.print(
        "Audio paused: {any}\n",
        .{sdl.SDL_AudioStreamDevicePaused(stream)},
    );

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

        // OAM DMA stall
        if (bus.dma_pending == true) {
            bus.dma_pending = false;
            const stall = dmaStallCycles(cpu.cycles);
            cpu.cycles += stall;
        }
        // CPU instruction + DMA stall
        const used_cycles = cpu.cycles - before_cycles;
        var cycles_to_advance = used_cycles;
        while (cycles_to_advance > 0) {
            cycles_to_advance -= 1;

            // 1. APU 每个CPU cycle前进一步
            bus.apu.step();

            // 2. dmc
            if (bus.apu.dmc.needsFetch()) {
                const address = bus.apu.dmc.current_address;
                const sample = bus.read(address);

                bus.apu.dmc.supplySample(sample);

                // 当前阶段的 DMC DMA 近似停顿
                cpu.cycles += 4;
                cycles_to_advance += 4;
            }

            // 3. 生成48KHz pcm样本
            sample_accumulator += SAMPLE_RATE;

            if (sample_accumulator >= CPU_HZ) {
                sample_accumulator -= CPU_HZ;

                audio_samples[sample_count] = mixedSample(&bus.apu);
                sample_count += 1;
            }

            for (0..3) |_| {
                bus.ppu.step();

                if (bus.ppu.scanline_start) {
                    ppu_mod.renderScanline(&bus.ppu, &framebuffer, @intCast(bus.ppu.scanline));
                }
            }
        }

        if (bus.ppu.nmi_pending) {
            bus.ppu.nmi_pending = false;
            const nmi_before = cpu.cycles;
            cpu.handleNmi();
            const nmi_used = cpu.cycles - nmi_before;
            for (0..nmi_used) |_| {
                bus.apu.step();

                for (0..3) |_| {
                    bus.ppu.step();

                    if (bus.ppu.scanline_start) {
                        ppu_mod.renderScanline(&bus.ppu, &framebuffer, @intCast(bus.ppu.scanline));
                    }
                }
            }
        }

        // ----- FRAME COMPLETE -----
        if (bus.ppu.frame_complete) {
            bus.ppu.frame_complete = false;

            // APU
            if (sample_count > 0) {
                const bytes = std.mem.sliceAsBytes(
                    audio_samples[0..sample_count],
                );

                if (!sdl.SDL_PutAudioStreamData(
                    stream,
                    @ptrCast(bytes.ptr),
                    @intCast(bytes.len),
                )) {
                    return error.AudioQueueFailed;
                }

                sample_count = 0;
            }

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
            // fps_frames += 1;
            // if (fps_frames >= 120) {
            //     const now = sdl.SDL_GetPerformanceCounter();

            //     const elapsed =
            //         @as(f64, @floatFromInt(now - fps_start)) /
            //         @as(f64, @floatFromInt(fps_frequency));

            //     const fps =
            //         @as(f64, @floatFromInt(fps_frames)) / elapsed;

            //     std.debug.print("FPS: {d:.2}\n", .{fps});

            //     fps_frames = 0;
            //     fps_start = now;
            // }
        }
    }
    // -------- main loop here --------
}
