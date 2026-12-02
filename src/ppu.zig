const std = @import("std");
const cartridge_mod = @import("cartridge.zig");

const MEM_MAP_16MASK: u16 = 0x3FFF;

const VER_MASK: u16 = 0x07FF; // 2Kb
const HOR_MASK: u16 = 0x03FF; // 1Kb
const HOR_OFFSET: u16 = 0x0400;
const PALETTE_START_ADDR: u16 = 0x3F00;
const S_PALETTE_START_ADDR: u16 = 0x3F10;
const PALETTE_MASK: u16 = 0x001F; // 32bytes
const ATTRIBUTE_OFFSET: u16 = 0x03C0; // after nametable 0

const MAX_DOT: u16 = 341;
const MAX_SCANLINE: i16 = 262;

const NES_PALETTE = [64]u32{
    0xFF666666, 0xFF002A88, 0xFF1412A7, 0xFF3B00A4,
    0xFF5C007E, 0xFF6E0040, 0xFF6C0600, 0xFF561D00,
    0xFF333500, 0xFF0B4800, 0xFF005200, 0xFF004F08,
    0xFF00404D, 0xFF000000, 0xFF000000, 0xFF000000,

    0xFFADADAD, 0xFF155FD9, 0xFF4240FF, 0xFF7527FE,
    0xFFA01ACC, 0xFFB71E7B, 0xFFB53120, 0xFF994E00,
    0xFF6B6D00, 0xFF388700, 0xFF0C9300, 0xFF008F32,
    0xFF007C8D, 0xFF000000, 0xFF000000, 0xFF000000,

    0xFFFFFEFF, 0xFF64B0FF, 0xFF9290FF, 0xFFC676FF,
    0xFFF36AFF, 0xFFFE6ECC, 0xFFFE8170, 0xFFEA9E22,
    0xFFBCBE00, 0xFF88D800, 0xFF5CE430, 0xFF45E082,
    0xFF48CDDE, 0xFF4F4F4F, 0xFF000000, 0xFF000000,

    0xFFFFFEFF, 0xFFC0DFFF, 0xFFD3D2FF, 0xFFE8C8FF,
    0xFFFBC2FF, 0xFFFEC4EA, 0xFFFECCC5, 0xFFF7D8A5,
    0xFFE4E594, 0xFFCFEE96, 0xFFBDF4AB, 0xFFB3F3CC,
    0xFFB5EBF2, 0xFFB8B8B8, 0xFF000000, 0xFF000000,
};

pub const PPU = struct {
    vram: [2048]u8 = undefined,
    palette_ram: [32]u8 = undefined,
    oam: [256]u8 = undefined,
    oam_addr: u8 = 0,
    cartridge: *const cartridge_mod.Cartridge,

    ctrl: u8 = 0,
    mask: u8 = 0,
    status: u8 = 0,

    // loopy registers
    v: u16 = 0, // current VRAM addr, 15bits
    t: u16 = 0, // temp VRAM addr, 15bits
    fine_x: u3 = 0, // fine X scroll, 3bits
    write_toggle: bool = false, // write toggle

    vram_step: u8 = 1,

    databuffer: u8 = 0,

    dot: u16 = 0, // 341 max (0..340)
    scanline: i16 = 0, // 262 max (0..261)
    nmi_pending: bool = false,
    frame_complete: bool = false,
    scanline_start: bool = false,
    bg_line_opaque: [256]bool = @splat(false), // 屏幕一行，存放非透明pixel
    bg_opaque: [256 * 240]bool = @splat(false), // 屏幕整屏，存放非透明pixel

    controller_sampling: bool = false,

    pub fn init(ctrd: *const cartridge_mod.Cartridge) PPU {
        var ppu = PPU{
            .cartridge = ctrd,
        };
        @memset(&ppu.vram, 0);
        @memset(&ppu.palette_ram, 0);
        @memset(&ppu.oam, 0);

        // ===== testing =====
        // ppu.writeRam(0x3F00, 0x0F);
        // ppu.writeRam(0x3F01, 0x16);
        // ppu.writeRam(0x3F02, 0x27);
        // ppu.writeRam(0x3F03, 0x30);
        // ppu.writeRam(0x3F05, 0x12);
        // ppu.writeRam(0x3F06, 0x22);
        // ppu.writeRam(0x3F07, 0x32);
        // ===== testing =====

        return ppu;
    }

    fn renderingEnabled(self: *const PPU) bool {
        return self.mask & 0x18 != 0;
    }

    fn copyHorizontal(self: *PPU) void {
        self.v = (self.v & 0x7BE0) | (self.t & 0x041F);
    }

    fn copyVertical(self: *PPU) void {
        self.v = (self.v & 0x041F) | (self.t & 0x7BE0);
    }

    fn sprite0Pixel(self: *const PPU, screen_x: usize, screen_y: usize) u8 {
        // sprite 0 占 OAM的前四字节
        const y = self.oam[0];
        const tile_index = self.oam[1];
        const attribute = self.oam[2];
        const x = self.oam[3];

        const sprite_x = @as(usize, x);
        const sprite_y = @as(usize, y) + 1;

        // 判断当前扫描位置是否在 Sprite 0 内
        if (screen_x < sprite_x or screen_x >= sprite_x + 8)
            return 0;

        if (screen_y < sprite_y or screen_y >= sprite_y + 8)
            return 0;

        var local_x = screen_x - sprite_x;
        var local_y = screen_y - sprite_y;

        // 处理attribute的flip
        const flip_h = attribute & 0b0100_0000 != 0;
        const flip_v = attribute & 0b1000_0000 != 0;

        if (flip_h) local_x = 7 - local_x;
        if (flip_v) local_y = 7 - local_y;

        // 处理tile_index
        const pattern_base: u16 = @as(u16, (self.ctrl >> 3) & 0x01) * 0x1000;
        const tile_addr: u16 = pattern_base + @as(u16, tile_index) * 16;

        const y_u16: u16 = @intCast(local_y);
        const lo = self.readRam(tile_addr + y_u16);
        const hi = self.readRam(tile_addr + y_u16 + 8);

        const bit: u3 = @intCast(7 - local_x);

        return ((hi >> bit) & 1) << 1 | (lo >> bit) & 1;
    }

    fn check0Hit(self: *PPU) void {
        // 检测sprite 0位，如果触发则返回
        if (self.status & 0b0100_0000 != 0) return;

        // 只在可见扫描线内检测
        if (self.scanline < 0 or self.scanline >= 240) return;

        // dot 1..256 对应 屏幕x 0..255
        // x = 255 不产生hit
        if (self.dot < 1 or self.dot >= 256) return;

        // musk 必须启用背景和sprite渲染
        if (!self.renderingEnabled()) return;

        const x: usize = @intCast(self.dot - 1);
        const y: usize = @intCast(self.scanline);

        // 左侧8像素开关检测
        if (x < 8 and (self.mask & 0b0000_0110) != 0b0000_0110) return;

        // 背景像素不为0
        if (!self.bg_line_opaque[x]) return;

        // sprite 0 不为0
        if (sprite0Pixel(self, x, y) == 0) return;

        // ----- sprite 0 HIT!!! -----
        self.status |= 0b0100_0000;
    }

    pub fn step(self: *PPU) void {
        // scanline 0-239    可见区域，PPU 在画像素
        // scanline 240      Post-render
        // scanline 241-260  VBlank
        // scanline 261      Pre-render 扫描线（为下一帧准备）
        self.scanline_start = false;
        self.dot += 1;
        check0Hit(self);

        // 当前可见扫描线开始
        if (self.dot == 1 and self.scanline < 240) {
            self.scanline_start = true;
        }

        // visible / pre-render timing
        if (self.renderingEnabled()) {

            // 当前行结束时推进 vertical scroll
            if (self.scanline < 240 and self.dot == 256) {
                incrementY(self);
            }

            // 为下一行恢复 horizontal scroll
            if ((self.scanline < 240 or self.scanline == 261) and
                self.dot == 257)
            {
                self.copyHorizontal();
            }

            // 为下一帧恢复 vertical scroll
            if (self.scanline == 261 and self.dot == 280) {
                self.copyVertical();
            }
        }

        // VBlank
        if (self.dot == 1 and self.scanline == 241) {
            self.status |= 0b1000_0000; // enable VBlank bit (7th bit)
            // 进入VBlank，NMI之前开始采样手柄输入
            self.controller_sampling = true;

            if (self.ctrl & 0b1000_0000 != 0) {
                self.nmi_pending = true;
                // std.debug.print("enter NMI\n", .{});
            }
            // std.debug.print("===== enter VBlank =====\n", .{});
        }

        // Pre-render
        if (self.dot == 1 and self.scanline == 261) {
            self.status &= 0b0001_1111; // clear VBlank (7th), 0 Hit(6th), Sprite Overflow(5th)
        }

        if (self.dot >= MAX_DOT) {
            self.dot = 0;
            self.scanline += 1;

            if (self.scanline >= MAX_SCANLINE) {
                self.scanline = 0;
                self.frame_complete = true;
            }
        }
    }

    pub fn readRam(self: *const PPU, addr: u16) u8 {
        const re_addr = resolve_addr(self, addr);
        switch (addr) {
            0x0000...0x1FFF => return self.cartridge.ppuRead(addr),
            0x2000...0x3EFF => return self.vram[re_addr],
            0x3F00...0x3FFF => return self.palette_ram[re_addr],
            else => return 0,
        }
    }

    pub fn writeRam(self: *PPU, addr: u16, value: u8) void {
        const re_addr = resolve_addr(self, addr);
        switch (addr) {
            0x2000...0x3EFF => self.vram[re_addr] = value,
            0x3F00...0x3FFF => self.palette_ram[re_addr] = value,
            else => {},
        }
    }

    // 给BUS的外部API
    pub fn cpuRead(self: *PPU, addr: u16) u8 {
        switch (addr) {
            // PPUSTATUS
            0x2002 => {
                const value = self.status;
                self.status &= 0b0111_1111; // clear VBlank bit (7th bit)
                self.write_toggle = false;
                return value;
            },
            // OAMADDR
            0x2003 => return self.oam_addr,
            // OAMDATA
            0x2004 => return self.oam[self.oam_addr],
            // PPUDATA
            0x2007 => {
                const addr_tmp = self.v & 0x3FFF;
                const value = self.readRam(addr_tmp);
                self.v +%= self.vram_step;
                self.v &= 0x7FFF;

                // 如果读取调色板则不经过buffer而直接取当前值
                if (addr_tmp >= PALETTE_START_ADDR) {
                    return value;
                }

                const buffered_value = self.databuffer;
                self.databuffer = value;
                return buffered_value;
            },
            else => return 0,
        }
    }

    // 给BUS的外部API
    pub fn cpuWrite(self: *PPU, addr: u16, value: u8) void {
        switch (addr) {
            // PPUCTRL
            0x2000 => {
                self.ctrl = value;
                // check VRAM increment
                if (self.ctrl & 0b0000_0100 != 0) {
                    self.vram_step = 32;
                } else {
                    self.vram_step = 1;
                }

                // set register t nametalbe, bit 10-11
                self.t = (self.t & 0b1111_0011_1111_1111) | (@as(u16, value & 0x03) << 10);
            },
            // PPUMASK
            0x2001 => self.mask = value,
            // OAMADDR
            0x2003 => self.oam_addr = value,
            // OAMDATA
            0x2004 => {
                self.oam[self.oam_addr] = value;
                self.oam_addr +%= 1;
            },
            // PPUSCROLL (Write x2)
            0x2005 => {
                if (self.write_toggle == false) {
                    // 第一次写入 coarse x (5位，且最高位是0)
                    self.t = (self.t & 0b0111_1111_1110_0000) | @as(u16, value >> 3);
                    // 第一次写入 fine x (单独寄存器，3位)
                    self.fine_x = @truncate(value & 0b111);
                    self.write_toggle = true;
                } else {
                    // 第二次写入 coarse y (5位，且最高位是0)
                    self.t =
                        (self.t & 0x0C1F) |
                        @as(u16, value & 0xF8) << 2 |
                        // fine y
                        @as(u16, value & 0x07) << 12;
                    self.write_toggle = false;
                }
            },
            // PPUADDR (Write x2)
            0x2006 => {
                if (self.write_toggle == false) {
                    // 先写入高8位 (PPU寻址最多14位，所以最高2位是0)
                    self.t = (self.t & 0x00FF) | (@as(u16, value & 0b0011_1111) << 8);
                    self.write_toggle = true;
                } else {
                    // 再写入低8位
                    self.t = (self.t & 0xFF00) | @as(u16, value);
                    self.v = self.t;
                    self.write_toggle = false;
                }
            },
            // PPUDATA
            0x2007 => {
                self.writeRam(self.v & 0x3FFF, value);
                self.v +%= self.vram_step;
                self.v &= 0x7FFF; // v是内部15位地址，真正需要外部寻址时PPU寻址14位 0x3FFF
            },
            else => {},
        }
    }
};

fn resolve_addr(ppu: *const PPU, addr: u16) u16 {
    switch (addr) {
        0x0000...0x1FFF => return addr,
        0x2000...0x2FFF => {
            switch (ppu.cartridge.mirroring) {
                // A1 B2
                // A3 B4
                .vertical => return addr & VER_MASK,
                // A1 A2
                // B3 B4
                .horizontal => {
                    // the first nametable end at 0x27FF
                    if (addr <= 0x27FF) {
                        return addr & HOR_MASK;
                    } else {
                        return (addr & HOR_MASK) + HOR_OFFSET;
                    }
                },
            }
        },
        0x3000...0x3EFF => {
            const mirror_addr = addr - 0x1000;
            switch (ppu.cartridge.mirroring) {
                .vertical => return mirror_addr & VER_MASK,
                .horizontal => {
                    if (mirror_addr <= 0x27FF) {
                        return mirror_addr & HOR_MASK;
                    } else {
                        return (mirror_addr & HOR_MASK) + HOR_OFFSET;
                    }
                },
            }
        },
        0x3F00...0x3FFF => {
            const final_addr = (addr - PALETTE_START_ADDR) & PALETTE_MASK;
            return switch (final_addr) {
                0x10, 0x14, 0x18, 0x1C => final_addr - 0x10,
                else => final_addr,
            };
        },
        else => return 0,
    }
}

fn decodeTile(tile: []const u8) [8 * 8]u3 {
    const low_plane = tile[0..8];
    const high_plane = tile[8..16];
    var arr: [8 * 8]u3 = undefined;

    for (0..8) |y| {
        for (0..8) |x| {
            const bit: u3 = @intCast(7 - x);
            const lo: u1 = @truncate((low_plane[y] >> bit) & 0x1);
            const hi: u1 = @truncate((high_plane[y] >> bit) & 0x1);
            const pixel = (@as(u3, hi) << 1) | @as(u3, lo);
            const index = y * 8 + x;

            arr[index] = pixel;
        }
    }
    return arr;
}

// pub fn renderBackground(ppu: *PPU, fb: *[256 * 240]u32) void {
//     for (0..30) |tile_y| {
//         for (0..32) |tile_x| {
//             // 1. Nametalbe中找到tile编号
//             const nt_addr: u16 = 0x2000 + @as(u16, @intCast(tile_y * 32 + tile_x));
//             const tile_index = ppu.readRam(nt_addr);

//             // 2. PPUCTRL bit4 决定Pattern Table
//             const pattern_base: u16 = @as(u16, (ppu.ctrl >> 4) & 0x1) * 0x1000;

//             // 3. 找到tile的16 bytes
//             const tile_addr: u16 = pattern_base + @as(u16, tile_index) * 16;

//             var tile_arr: [16]u8 = undefined;
//             for (0..16) |i| {
//                 // i是usize类型，@as不做类型检查！！！
//                 tile_arr[i] = ppu.readRam(tile_addr + @as(u16, @intCast(i)));
//             }
//             const decoded_tile = decodeTile(&tile_arr);
//             var colored_tile: [64]u32 = undefined;

//             // 4. 找到属于第几快palette
//             const palette_id: u16 = @as(u16, getBackgroundPaletteID(ppu, 0, @intCast(tile_x), @intCast(tile_y)));
//             for (0..64) |i| {
//                 var palette_addr: u16 = undefined;
//                 if (decoded_tile[i] == 0) {
//                     palette_addr = 0;
//                 } else {
//                     palette_addr = palette_id * 4 + @as(u16, decoded_tile[i]);
//                 }

//                 const nes_color_index = ppu.palette_ram[palette_addr];
//                 colored_tile[i] = NES_PALETTE[nes_color_index];
//             }

//             // 5. 转换成屏幕数组
//             for (0..8) |pixel_y| {
//                 for (0..8) |pixel_x| {
//                     const screen_x = tile_x * 8 + pixel_x;
//                     const screen_y = tile_y * 8 + pixel_y;
//                     const framebuffer_index = screen_y * 256 + screen_x;
//                     const arr_index = pixel_y * 8 + pixel_x;
//                     fb[framebuffer_index] = colored_tile[arr_index];
//                 }
//             }
//         }
//     }
// }

// 得到这是第几组Palette
pub fn getBackgroundPaletteID(ppu: *const PPU, nt_base: u16, tile_x: u8, tile_y: u8) u8 {
    // 4x4 个tile公用一个 attribute table
    const attribute_x = tile_x / 4;
    const attribute_y = tile_y / 4;

    // 一屏有 8x8 个 attribute table, 64 bytes attr_addr after nametable
    const attribute_addr = nt_base + ATTRIBUTE_OFFSET + @as(u16, attribute_y * 8 + attribute_x);

    const attr = ppu.readRam(attribute_addr);
    const local_x = tile_x % 4;
    const local_y = tile_y % 4;

    // 左上 0
    // 右上 2
    // 左下 4
    // 右下 6
    // 横向贡献 左 0，右 2
    // 纵向贡献 上 0，下 4
    const shift = (local_x / 2) * 2 + (local_y / 2) * 4;

    return (attr >> @intCast(shift)) & 0b11;
}

pub fn renderSprite(ppu: *PPU, fb: *[256 * 240]u32) void {
    // maximum 64 sprites per screen
    var sprite_index: usize = 64;
    while (sprite_index > 0) : (sprite_index -= 1) {
        const base = sprite_index * 4;
        const y = ppu.oam[base - 4];

        // OAM里的精灵大于等于EF是隐藏的！！
        if (y >= 0xEF) continue;

        const tile_index = ppu.oam[base - 3];
        const attribute = ppu.oam[base - 2];

        // attribute 的第5位为1时，显示在背景后
        const behind_bg = (attribute & 0x20) != 0;

        const x = ppu.oam[base - 1];

        // 处理attribute
        const flip_v = attribute & 0b1000_0000 != 0;
        const flip_h = attribute & 0b0100_0000 != 0;
        const palette_id = attribute & 0b0000_0011;

        // 处理tile_index，找到tile的16bytes
        const pattern_base: u16 = @as(u16, (ppu.ctrl >> 3) & 0x01) * 0x1000;
        const tile_addr: u16 = pattern_base + @as(u16, tile_index) * 16;

        var tile_arr: [16]u8 = undefined;
        for (0..16) |i| {
            // i是usize类型，@as不做类型检查！！！
            tile_arr[i] = ppu.readRam(tile_addr + @as(u16, @intCast(i)));
        }
        const decoded_tile = decodeTile(&tile_arr);

        for (0..8) |pixel_y| {
            for (0..8) |pixel_x| {
                const src_x =
                    if (flip_h) 7 - pixel_x else pixel_x;

                const src_y =
                    if (flip_v) 7 - pixel_y else pixel_y;

                const pixel = decoded_tile[src_y * 8 + src_x];
                if (pixel == 0) continue;
                const palette_addr = S_PALETTE_START_ADDR + @as(u16, palette_id) * 4 + @as(u16, pixel);
                const color_index = ppu.readRam(palette_addr) & 0x3F;

                const screen_x = @as(usize, x) + pixel_x;
                const screen_y = @as(usize, y) + 1 + pixel_y;
                if (screen_x >= 256 or screen_y >= 240) continue;

                const framebuffer_index = screen_y * 256 + screen_x;
                if (behind_bg and ppu.bg_opaque[framebuffer_index]) continue;
                fb[framebuffer_index] = NES_PALETTE[color_index];
            }
        }
    }
}

// render scrolling BACKGROUND
pub fn renderScanline(ppu: *PPU, fb: *[256 * 240]u32, scanline: usize) void {
    var coarse_x: u16 = ppu.v & 0b0001_1111;
    const coarse_y: u16 = (ppu.v >> 5) & 0b0001_1111;
    var nt_x: u16 = (ppu.v >> 10) & 0x01;
    const nt_y: u16 = (ppu.v >> 11) & 0x01;
    var fine_x: u16 = ppu.fine_x;
    const fine_y: u16 = (ppu.v >> 12) & 0b0111;

    @memset(&ppu.bg_line_opaque, false);

    for (0..256) |screen_x| {
        // 当前nametable
        const nt_index = (nt_y << 1) | nt_x; // 0 至 3
        const nt_base: u16 = 0x2000 + nt_index * 0x400; // 0x3FF = 1023，1个字节。nt有4k，物理上有2k
        const nt_addr = nt_base + coarse_y * 32 + coarse_x;
        // 当前tile编号
        const tile_index = ppu.readRam(nt_addr);
        // 当前pattern address (PPUCTRL bit4 决定 Pattern Table)
        const pattern_base: u16 = @as(u16, (ppu.ctrl >> 4) & 0x1) * 0x1000;
        const tile_addr = pattern_base + @as(u16, tile_index) * 16;
        // 只需要当前tile的这一行
        const lo_plane = ppu.readRam(tile_addr + fine_y);
        const hi_plane = ppu.readRam(tile_addr + fine_y + 8);
        // 当前pixel的值
        const bit: u3 = @intCast(7 - fine_x);
        const lo: u1 = @truncate((lo_plane >> bit) & 0x1);
        const hi: u1 = @truncate((hi_plane >> bit) & 0x1);
        const pixel = (@as(u3, hi) << 1) | @as(u3, lo);
        // 算出palette id
        const palette_id: u16 = @as(u16, getBackgroundPaletteID(ppu, nt_base, @truncate(coarse_x), @truncate(coarse_y)));
        var palette_addr: u16 = undefined;

        if (pixel == 0) {
            palette_addr = 0;
            ppu.bg_opaque[scanline * 256 + screen_x] = false;
        } else {
            palette_addr = palette_id * 4 + pixel;
            ppu.bg_line_opaque[screen_x] = true;
            ppu.bg_opaque[scanline * 256 + screen_x] = true;
        }
        const nes_color_index = ppu.palette_ram[palette_addr] & 0x3F;
        const colored_pixel = NES_PALETTE[nes_color_index];
        fb[scanline * 256 + screen_x] = colored_pixel;

        fine_x += 1;
        if (fine_x == 8) {
            fine_x = 0;
            if (coarse_x == 31) {
                coarse_x = 0;
                nt_x ^= 1;
            } else {
                coarse_x += 1;
            }
        }
    }
}

pub fn incrementY(ppu: *PPU) void {
    // fine Y 还没有到 7
    if ((ppu.v & 0x7000) != 0x7000) {
        ppu.v += 0x1000;
        return;
    }

    // fine Y: 7 -> 0
    ppu.v &= ~@as(u16, 0x7000);

    var coarse_y = (ppu.v >> 5) & 0x1F;
    if (coarse_y == 29) {
        coarse_y = 0;
        // 切换 vertical nametable
        ppu.v ^= 0x0800;
    } else if (coarse_y == 31) {
        coarse_y = 0;
    } else {
        coarse_y += 1;
    }

    // 清除旧 coarse Y
    ppu.v &= ~@as(u16, 0x03E0);

    // 写入新 coarse Y
    ppu.v |= coarse_y << 5;
}
