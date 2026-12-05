pub const SDL_Window = opaque {};
pub const SDL_Renderer = opaque {};
pub const SDL_Texture = opaque {};
pub const SDL_Gamepad = opaque {};
pub const SDL_AudioStream = opaque {};

pub const SDL_INIT_GAMEPAD: u32 = 0x0000_2000;
pub const SDL_INIT_VIDEO: u32 = 0x0000_0020;
pub const SDL_INIT_AUDIO: u32 = 0x0000_0010;
pub const SDL_AUDIO_F32: c_int = 0x8120; // 小端F32格式
pub const SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK: u32 = 0xFFFFFFFF;

pub extern fn SDL_Init(flags: u32) bool;
pub extern fn SDL_Quit() void;

pub extern fn SDL_CreateWindow(
    title: [*:0]const u8,
    w: c_int,
    h: c_int,
    flags: u64,
) ?*SDL_Window;
pub extern fn SDL_DestroyWindow(window: *SDL_Window) void;

pub extern fn SDL_Delay(ms: u32) void;

pub const SDL_Event = extern union {
    type: u32,
    padding: [128]u8,
};
pub extern fn SDL_PollEvent(event: *SDL_Event) bool;

pub const SDL_EVENT_QUIT: u32 = 0x100;

pub extern fn SDL_CreateRenderer(
    window: *SDL_Window,
    name: ?[*:0]const u8,
) ?*SDL_Renderer;
pub extern fn SDL_DestroyRenderer(renderer: *SDL_Renderer) void;

pub extern fn SDL_SetRenderDrawColor(
    renderer: *SDL_Renderer,
    r: u8,
    g: u8,
    b: u8,
    a: u8,
) bool;
pub extern fn SDL_RenderClear(renderer: *SDL_Renderer) bool;
pub extern fn SDL_RenderPresent(renderer: *SDL_Renderer) bool;

pub const SDL_PIXELFORMAT_ARGB8888: u32 = 0x16362004;
pub const SDL_TEXTUREACCESS_STREAMING: c_int = 1;

pub extern fn SDL_CreateTexture(
    renderer: *SDL_Renderer,
    format: u32,
    access: c_int,
    w: c_int,
    h: c_int,
) ?*SDL_Texture;
pub extern fn SDL_DestroyTexture(texture: *SDL_Texture) void;

pub extern fn SDL_UpdateTexture(
    texture: *SDL_Texture,
    rect: ?*const anyopaque,
    pixels: ?*const anyopaque,
    pitch: c_int,
) bool;

pub extern fn SDL_RenderTexture(
    renderer: *SDL_Renderer,
    texture: *SDL_Texture,
    srcrect: ?*const anyopaque,
    dstrect: ?*const anyopaque,
) bool;

pub const SDL_ScaleMode = enum(c_int) {
    invalid = -1,
    nearest = 0,
    linear = 1,
    pixelart = 2,
};

pub extern fn SDL_SetTextureScaleMode(
    texture: *SDL_Texture,
    scale_mode: SDL_ScaleMode,
) bool;

// ----- Gamepad Configuration -----
pub extern fn SDL_GetKeyboardState(
    numkeys: ?*c_int,
) callconv(.c) [*]const bool;

pub extern fn SDL_GetGamepads(
    count: ?*c_int,
) ?[*]u32;

pub extern fn SDL_OpenGamepad(
    instance_id: u32,
) ?*SDL_Gamepad;

pub extern fn SDL_CloseGamepad(
    gamepad: *SDL_Gamepad,
) void;

pub extern fn SDL_GetGamepadButton(
    gamepad: *SDL_Gamepad,
    button: c_int,
) bool;

pub extern fn SDL_GetGamepadAxis(
    gamepad: *SDL_Gamepad,
    axis: c_int,
) i16;

pub extern fn SDL_GetGamepadName(
    gamepad: *SDL_Gamepad,
) ?[*:0]const u8;

// SDL有两种不同的内存管理路径，SDL_free只会free()一块指针，用错会崩溃！
pub extern fn SDL_free(
    ptr: ?*anyopaque,
) callconv(.c) void; // callconv(.c) 可以省略

// Gamepad button IDs (SDL3)
pub const PAD_A: c_int = 0; // SOUTH
pub const PAD_B: c_int = 1; // EAST
pub const PAD_BACK: c_int = 4;
pub const PAD_START: c_int = 6;
pub const PAD_UP: c_int = 11;
pub const PAD_DOWN: c_int = 12;
pub const PAD_LEFT: c_int = 13;
pub const PAD_RIGHT: c_int = 14;

// Left analog stick axes
pub const AXIS_LEFT_X: c_int = 0;
pub const AXIS_LEFT_Y: c_int = 1;

// Frame check
pub extern fn SDL_GetPerformanceCounter() callconv(.c) u64;
pub extern fn SDL_GetPerformanceFrequency() callconv(.c) u64;

// Frame limiter
pub extern fn SDL_GetTicksNS() u64;
pub extern fn SDL_DelayPrecise(ns: u64) void;

// ----- Audio system -----
pub const SDL_AudioSpec = extern struct {
    format: c_int,
    channels: c_int,
    freq: c_int,
};

pub extern fn SDL_OpenAudioDeviceStream(
    devid: u32,
    spec: *const SDL_AudioSpec,
    callback: ?*const anyopaque,
    userdata: ?*anyopaque,
) ?*SDL_AudioStream;

pub extern fn SDL_ResumeAudioStreamDevice(
    stream: *SDL_AudioStream,
) bool;

pub extern fn SDL_PutAudioStreamData(
    stream: *SDL_AudioStream,
    buf: *const anyopaque,
    len: c_int,
) bool;

pub extern fn SDL_DestroyAudioStream(
    stream: *SDL_AudioStream,
) void;

pub extern fn SDL_GetError() callconv(.c) [*:0]const u8;

pub extern fn SDL_GetAudioDeviceName(
    devid: u32,
) callconv(.c) ?[*:0]const u8;

pub extern fn SDL_AudioStreamDevicePaused(
    stream: *SDL_AudioStream,
) callconv(.c) bool;

pub extern fn SDL_GetAudioStreamQueued(
    stream: *SDL_AudioStream,
) callconv(.c) c_int;
