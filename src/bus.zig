const memory_mod = @import("memory.zig");
const cartridge_mod = @import("cartridge.zig");
const ppu_mod = @import("ppu.zig");
const apu_mod = @import("apu.zig");
const controller_mod = @import("controller.zig");

const ADDR_MASK: u16 = 0x07FF;
const PPU_REG_MASK: u16 = 0x2007; // 8bytes

pub const Bus = struct {
    ram: memory_mod.Memory,
    ppu: ppu_mod.PPU,
    apu: apu_mod.APU,
    controller: controller_mod.Controller,
    cartridge: *cartridge_mod.Cartridge,
    dma_pending: bool = false,

    pub fn init(ctrd: *cartridge_mod.Cartridge) Bus {
        return Bus{
            .ram = .init(),
            .ppu = .init(ctrd),
            .apu = .{},
            .controller = .{},
            .cartridge = ctrd,
        };
    }

    pub fn read(self: *Bus, addr: u16) u8 {
        switch (addr) {
            // RAM with mirrors
            0x0000...0x1FFF => return self.ram.read(addr & ADDR_MASK),

            // PPU registers with mirrors
            0x2000...0x3FFF => return self.ppu.cpuRead(addr & PPU_REG_MASK),

            // APU and IO
            0x4000...0x4014 => return 0,

            0x4015 => return self.apu.read(addr),

            // Controller1 outputt
            0x4016 => return self.controller.read(),

            // Controller2 outputt
            0x4017 => return 0,

            // disabled/test
            0x4018...0x401F => return 0,

            // mapper cartridge
            0x4020...0x5FFF => return 0,

            // cartridge
            0x6000...0xFFFF => return self.cartridge.cpuRead(addr),
        }
    }

    pub fn write(self: *Bus, addr: u16, value: u8) void {
        switch (addr) {
            // RAM with mirrors
            0x0000...0x1FFF => self.ram.write(addr & ADDR_MASK, value),

            // PPU registers with mirrors
            0x2000...0x3FFF => self.ppu.cpuWrite(addr & PPU_REG_MASK, value),

            // APU/IO
            0x4000...0x4013 => self.apu.write(addr, value),
            0x4015 => self.apu.write(addr, value),
            0x4017 => self.apu.write(addr, value),

            // OAM DMA, excluded it from APU/IO range
            0x4014 => self.oamDMA(value),

            // All controller input
            0x4016 => self.controller.write(value),

            // disabled/test
            0x4018...0x401F => {},

            // cartridge
            0x4020...0x5FFF => {},

            // MMC1
            0x6000...0xFFFF => self.cartridge.cpuWrite(addr, value),
        }
    }

    pub fn oamDMA(self: *Bus, value: u8) void {
        const base: u16 = @as(u16, value) << 8;
        // oam内存从oam当前地址开始往后填满256 bytes，而不是从0开始！！
        for (0..256) |i| {
            const addr = base + @as(u16, @intCast(i));
            const data = self.read(addr);
            self.ppu.oam[self.ppu.oam_addr] = data;
            self.ppu.oam_addr +%= 1;
        }

        self.dma_pending = true;
    }
};
