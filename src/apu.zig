pub const DUTY_TABLE = [4][8]u8{
    .{ 0, 1, 0, 0, 0, 0, 0, 0 }, // 12.5%
    .{ 0, 1, 1, 0, 0, 0, 0, 0 }, // 25%
    .{ 0, 1, 1, 1, 1, 0, 0, 0 }, // 50%
    .{ 1, 0, 0, 1, 1, 1, 1, 1 }, // 75%
};

pub const LENGTH_TALBE = [32]u8{
    0x0A, 0xFE, 0x14, 0x02, 0x28, 0x04, 0x50, 0x06,
    0xA0, 0x08, 0x3C, 0x0A, 0x0E, 0x0C, 0x1A, 0x0E,
    0x0C, 0x10, 0x18, 0x12, 0x30, 0x14, 0x60, 0x16,
    0xC0, 0x18, 0x48, 0x1A, 0x10, 0x1C, 0x20, 0x1E,
};

pub const APU = struct {
    pulse1: Pulse = .{ .channel = 1 },
    pulse2: Pulse = .{ .channel = 2 },
    cpu_phase: bool = false,

    // Frame counter，所有声道的节拍器
    frame_cycle: u32 = 0,
    frame_mode_5: bool = false,
    frame_irq_inhibit: bool = false,
    frame_irq_pending: bool = false,

    pub fn clockQuarter(self: *APU) void {
        self.pulse1.clockEnvelope();
        self.pulse2.clockEnvelope();
    }

    pub fn clockHalf(self: *APU) void {
        self.pulse1.clockLength();
        self.pulse2.clockLength();

        self.pulse1.clockSweep();
        self.pulse2.clockSweep();
    }

    pub fn clockFrameCounter(self: *APU) void {
        self.frame_cycle += 1;

        if (!self.frame_mode_5) {
            // 4-step
            switch (self.frame_cycle) {
                7457, 22371 => self.clockQuarter(),
                14913 => {
                    self.clockHalf();
                    self.clockQuarter();
                },
                29829 => {
                    self.clockHalf();
                    self.clockQuarter();

                    if (!self.frame_irq_inhibit) {
                        self.frame_irq_pending = true;
                    }

                    self.frame_cycle = 0;
                },
                else => {},
            }
        } else {
            // 5-step
            switch (self.frame_cycle) {
                7457, 22371 => self.clockQuarter(),
                14913, 37281 => {
                    self.clockHalf();
                    self.clockQuarter();
                },
                else => {},
            }
            if (self.frame_cycle >= 37281) {
                self.frame_cycle = 0;
            }
        }
    }

    pub fn write(self: *APU, addr: u16, value: u8) void {
        switch (addr) {
            0x4000...0x4003 => {
                const reg: u2 = @truncate(addr - 0x4000);
                self.pulse1.write(reg, value);
            },

            0x4004...0x4007 => {
                const reg: u2 = @truncate(addr - 0x4004);
                self.pulse2.write(reg, value);
            },

            0x4015 => {
                self.pulse1.enable = value & 0x01 != 0;
                self.pulse2.enable = value & 0x02 != 0;

                if (!self.pulse1.enable) {
                    self.pulse1.length_counter = 0;
                }

                if (!self.pulse2.enable) {
                    self.pulse2.length_counter = 0;
                }
            },

            0x4017 => {
                self.frame_mode_5 = (value & 0b1000_0000) != 0;
                self.frame_irq_inhibit = (value & 0b0100_0000) != 0;
                self.frame_cycle = 0;

                if (self.frame_irq_inhibit) {
                    self.frame_irq_pending = false;
                }

                // 如果是5 step，立即clock
                if (self.frame_mode_5) {
                    self.clockQuarter();
                    self.clockHalf();
                }
            },

            else => {},
        }
    }

    pub fn step(self: *APU) void {
        // 每2个CPU周期推进一次pulse timer
        self.cpu_phase = !self.cpu_phase;
        if (self.cpu_phase) {
            self.pulse1.clockTimer();
            self.pulse2.clockTimer();
        }

        // 每个CPU周期都推进
        self.clockFrameCounter();
    }
};

pub const Pulse = struct {
    // timer每2个cpu cycles更新一次，每当timer倒数到0，
    // 就重新装载timer_period，并让sequence_step前进一步
    duty: u2 = 0, // 决定4种波形
    sequence_step: u3 = 0, // 代表当前播放第几个位置（0 - 7）
    timer_period: u16 = 0, // 决定每一步持续多久
    timer_counter: u16 = 0, // 倒数计时器

    volume: u8 = 0,
    constant_volume: bool = false,
    length_halt: bool = false,
    enable: bool = false,

    // sweep
    channel: u8 = 1, // 1 or 2
    sweep_enable: bool = false,
    sweep_negate: bool = false,
    sweep_shift: u3 = 0,
    sweep_period: u8 = 0, // period 是 divider的重装值

    sweep_divider: u8 = 0,
    sweep_reload: bool = false,

    // 和envelope并列的单元
    length_counter: u8 = 0,

    // envelope
    envelope_start: bool = false,
    envelope_divider: u8 = 0,
    envelope_decay: u8 = 0,

    pub fn sweepTargetTimer(self: *const Pulse) i32 {
        const period: i32 = @intCast(self.timer_period);
        const change: i32 = period >> self.sweep_shift;

        if (self.sweep_negate) {
            const extra: i32 =
                if (self.channel == 1) 1 else 0;
            return period - change - extra;
        }

        return period + change;
    }

    fn sweepMuted(self: *const Pulse) bool {
        // T < 8 Pulse会静音或产生超声波
        if (self.timer_period < 8) return true;

        const result = self.sweepTargetTimer();
        return result < 0 or result > 0x07FF;
    }

    pub fn clockSweep(self: *Pulse) void {
        if (self.sweep_divider == 0) {
            if (self.sweep_enable and self.sweep_shift != 0 and !self.sweepMuted()) {
                const target = self.sweepTargetTimer();

                if (target >= 0 and target <= 0x07FF) {
                    self.timer_period = @intCast(target);
                }
            }
        }

        if (self.sweep_divider == 0 or self.sweep_reload) {
            self.sweep_divider = self.sweep_period;
            self.sweep_reload = false;
        } else {
            self.sweep_divider -= 1;
        }
    }

    pub fn clockEnvelope(self: *Pulse) void {
        if (self.envelope_start) {
            self.envelope_start = false;
            self.envelope_decay = 15;
            self.envelope_divider = self.volume; // volume 和 divider 公用4个bit
            return;
        }

        if (self.envelope_divider > 0) {
            self.envelope_divider -= 1;
            return;
        }

        self.envelope_divider = self.volume;

        if (self.envelope_decay > 0) {
            self.envelope_decay -= 1;
        } else if (self.length_halt) { // length_halt开启时，envelope为loop模式
            self.envelope_decay = 15;
        }
    }

    pub fn clockLength(self: *Pulse) void {
        if (!self.length_halt and self.length_counter > 0) {
            self.length_counter -= 1;
        }
    }

    // 每两个 CPU cycles 调用一次
    pub fn clockTimer(self: *Pulse) void {
        // timer_counter > 0 → 减 1
        // timer_counter == 0 → 重新装载 timer_period
        // sequence_step 前进一步（0..7循环）
        if (self.timer_counter == 0) {
            self.timer_counter = self.timer_period;
            self.sequence_step +%= 1;
        } else {
            self.timer_counter -= 1;
        }
    }

    // 返回当前的波形高低电平
    pub fn output(self: *const Pulse) u8 {
        if (self.enable != true) return 0;
        if (self.length_counter == 0) return 0;
        if (self.sweepMuted()) return 0;

        const level = DUTY_TABLE[self.duty][self.sequence_step];

        if (level == 0) return 0;

        return if (self.constant_volume)
            self.volume
        else
            self.envelope_decay;
    }

    pub fn write(self: *Pulse, reg: u2, value: u8) void {
        switch (reg) {
            // DDLV_CCCC
            0 => {
                self.duty = @truncate(value >> 6);
                self.length_halt = value & 0b0010_0000 != 0;
                self.constant_volume = value & 0b0001_0000 != 0;
                self.volume = value & 0x0F;
            },

            // Sweep unit, EPPP NSSS
            1 => {
                self.sweep_enable = value & 0b1000_0000 != 0;
                self.sweep_period = (value & 0b0111_0000) >> 4;
                self.sweep_negate = value & 0b0000_1000 != 0;
                self.sweep_shift = @intCast(value & 0b0000_0111);
                self.sweep_reload = true;
            },

            // TTTT TTTT
            2 => {
                self.timer_period =
                    (self.timer_period & 0x0700) |
                    @as(u16, value);
            },

            //LLLL LTTT
            3 => {
                self.timer_period =
                    (self.timer_period & 0x00FF) |
                    (@as(u16, value & 0x07) << 8);

                self.sequence_step = 0;
                self.envelope_start = true;

                if (self.enable) {
                    self.length_counter = LENGTH_TALBE[value >> 3];
                }
            },
        }
    }
};
