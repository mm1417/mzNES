const std = @import("std");

pub const Mirroring = enum {
    horizontal,
    vertical,
    single_a,
    single_b,
};

pub const INESHeader = struct {
    prg_banks: u8,
    chr_banks: u8,
    mapper: u8,
    mirroring: Mirroring,
    has_battery: bool,
    has_trainer: bool,
};

// ======== Cartridge ========
pub const Cartridge = struct {
    prg_rom: []u8,
    chr_rom: []u8,
    mapper: u8,
    mirroring: Mirroring,

    // MMC1
    chr_is_ram: bool = false,
    prg_ram: [8192]u8 = @splat(0),

    mmc1_shift: u8 = 0x10,
    mmc1_control: u8 = 0x0C,
    mmc1_chr0: u8 = 0,
    mmc1_chr1: u8 = 0,
    mmc1_prg: u8 = 0, // $E000-$FFFF, 5 bit reg

    fn mmc1ReadPRG(self: *const Cartridge, addr: u16) u8 {
        const bank_count = self.prg_rom.len / 0x4000;
        const mode = (self.mmc1_control >> 2) & 0x03;
        const selected = @as(usize, self.mmc1_prg & 0x0F);

        const bank: usize = switch (mode) {
            0, 1 => blk: {
                const first = selected & ~@as(usize, 1);
                break :blk first +
                    @as(usize, if (addr >= 0xC000) 1 else 0);
            },

            2 => if (addr < 0xC000) 0 else selected,

            3 => if (addr < 0xC000)
                selected
            else
                bank_count - 1,

            else => unreachable,
        };

        const offset =
            (bank % bank_count) * 0x4000 +
            @as(usize, addr & 0x3FFF);

        return self.prg_rom[offset];
    }

    pub fn cpuRead(self: *const Cartridge, addr: u16) u8 {
        return switch (addr) {
            // PRG RAM
            0x6000...0x7FFF => blk: {
                if (self.mapper == 1 and (self.mmc1_prg & 0x10) == 0) {
                    break :blk self.prg_ram[addr - 0x6000];
                }
                break :blk 0;
            },

            // PRG ROM
            0x8000...0xFFFF => switch (self.mapper) {
                0 => blk: {
                    const offset = addr - 0x8000;

                    break :blk switch (self.prg_rom.len) {
                        0x4000 => self.prg_rom[offset % 0x4000],
                        0x8000 => self.prg_rom[offset],
                        else => unreachable,
                    };
                },

                1 => self.mmc1ReadPRG(addr),

                else => unreachable,
            },

            else => 0,
        };
    }

    pub fn cpuWrite(self: *Cartridge, addr: u16, value: u8) void {
        if (addr >= 0x6000 and addr <= 0x7FFF) {
            if (self.mapper == 1 and self.mmc1_prg & 0b1_0000 == 0) {
                self.prg_ram[addr - 0x6000] = value;
            }
            return;
        }

        if (addr < 0x8000) return;
        if (self.mapper != 1) return;

        // bit 7 resets serial reg
        if (value & 0x80 != 0) {
            self.mmc1_shift = 0x10; // 第一次写入放在bit 5，之后每次写入向低位移动
            self.mmc1_control |= 0x0C;
            return;
        }

        const complete = self.mmc1_shift & 1 != 0;
        self.mmc1_shift >>= 1;
        self.mmc1_shift |= (value & 1) << 4;

        if (!complete) return;

        const data = self.mmc1_shift & 0x1F;

        switch (addr) {
            0x8000...0x9FFF => {
                self.mmc1_control = data;
                self.mirroring = switch (data & 0x03) {
                    0 => .single_a,
                    1 => .single_b,
                    2 => .vertical,
                    3 => .horizontal,
                    else => unreachable,
                };
            },

            0xA000...0xBFFF => self.mmc1_chr0 = data,
            0xC000...0xDFFF => self.mmc1_chr1 = data,
            0xE000...0xFFFF => self.mmc1_prg = data,
            else => unreachable,
        }

        self.mmc1_shift = 0x10;
    }

    pub fn ppuRead(self: *const Cartridge, addr: u16) u8 {
        if (self.mapper == 0)
            return self.chr_rom[addr];

        if (self.mapper != 1) unreachable;

        const mode_4k = self.mmc1_control & 0x10 != 0;
        const bank_count = self.chr_rom.len / 0x1000;

        const bank: usize = if (mode_4k)
            @as(usize, if (addr < 0x1000)
                self.mmc1_chr0
            else
                self.mmc1_chr1)
        else
            @as(usize, self.mmc1_chr0 & 0x1E) +
                @as(usize, if (addr >= 0x1000) 1 else 0);

        const offset =
            (bank % bank_count) * 0x1000 +
            @as(usize, addr & 0x0FFF);

        return self.chr_rom[offset];
    }

    pub fn ppuWrite(self: *Cartridge, addr: u16, value: u8) void {
        if (addr > 0x1FFF) return;

        // CHR ROM 不允许写入
        if (!self.chr_is_ram) return;

        const offset: usize = switch (self.mapper) {
            // Mapper 0: NROM with CHR RAM
            0 => @as(usize, addr),

            // Mapper 1: MMC1
            1 => blk: {
                const mode_4k =
                    self.mmc1_control & 0x10 != 0;

                const bank_count =
                    self.chr_rom.len / 0x1000;

                const bank: usize = if (mode_4k)
                    @as(usize, if (addr < 0x1000)
                        self.mmc1_chr0
                    else
                        self.mmc1_chr1)
                else
                    @as(usize, self.mmc1_chr0 & 0x1E) +
                        @as(usize, if (addr >= 0x1000)
                            1
                        else
                            0);

                break :blk (bank % bank_count) * 0x1000 +
                    @as(usize, addr & 0x0FFF);
            },

            else => return,
        };

        self.chr_rom[offset] = value;
    }

    pub fn deinit(self: Cartridge, allocator: std.mem.Allocator) void {
        allocator.free(self.prg_rom);
        allocator.free(self.chr_rom);
    }
};

pub fn parseHeader(header: [16]u8) !INESHeader {
    if (!std.mem.eql(u8, header[0..4], &.{ 0x4E, 0x45, 0x53, 0x1A })) {
        return error.InvalidHeader;
    }

    const inh: INESHeader = .{
        .prg_banks = header[4],
        .chr_banks = header[5],
        .mapper = (header[7] & 0xF0) | (header[6] >> 4),

        .mirroring = if (header[6] & 0x01 != 0)
            .vertical
        else
            .horizontal,

        .has_battery = (header[6] & 0x02 != 0),
        .has_trainer = (header[6] & 0x04 != 0),
    };

    std.debug.print("PRG ROM: {d} banks \n", .{inh.prg_banks});
    std.debug.print("CHR ROM: {d} banks \n", .{inh.chr_banks});

    return inh;
}

pub fn loadCartridge(io: std.Io, allocator: std.mem.Allocator, path: []const u8) !Cartridge {
    // ======== 读取文件 ========
    var ctrd_file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer ctrd_file.close(io);

    var header: [16]u8 = undefined;
    const header_read = try ctrd_file.readStreaming(io, &.{&header});
    if (header_read != header.len) {
        return error.ReadHeaerError;
    }
    // -------- 读取文件 --------

    const inesheader = try parseHeader(header);
    if (inesheader.has_trainer) {
        return error.NotSupportTrainer;
    }

    // ======== 有切片结构体的初始化方法！非常重要！！ ========
    const prg_size = @as(usize, inesheader.prg_banks) * 16 * 1024; // u8升格为usize，否则会以u8进行计算
    const prg_rom = try allocator.alloc(u8, prg_size);
    errdefer allocator.free(prg_rom);

    const chr_is_ram = inesheader.chr_banks == 0;

    const chr_size: usize = if (chr_is_ram)
        0x2000
    else
        @as(usize, inesheader.chr_banks) * 0x2000;

    const chr_rom = try allocator.alloc(u8, chr_size);
    errdefer allocator.free(chr_rom);

    if (chr_is_ram) {
        @memset(chr_rom, 0);
    }

    const ctrd: Cartridge = .{
        .prg_rom = prg_rom,
        .chr_rom = chr_rom,
        .chr_is_ram = chr_is_ram,
        .mapper = inesheader.mapper,
        .mirroring = if (inesheader.mapper == 1)
            .single_a
        else
            inesheader.mirroring,
    };

    const prg_read = try ctrd_file.readStreaming(io, &.{ctrd.prg_rom});
    if (prg_read != ctrd.prg_rom.len) {
        return error.InvalidPRGROM;
    }

    const chr_read = try ctrd_file.readStreaming(io, &.{ctrd.chr_rom});
    if (chr_read != ctrd.chr_rom.len) {
        return error.InvalidCHRROM;
    }
    // -------- 有切片结构体的初始化方法！非常重要！！ --------

    std.debug.print("READ PRG ROM: {d} bytes \n", .{ctrd.prg_rom.len});
    std.debug.print("READ CHR ROM: {d} bytes \n", .{ctrd.chr_rom.len});
    return ctrd;
}
