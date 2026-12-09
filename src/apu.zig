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

pub const TRIANGLE_TABLE = [32]u8{
    15, 14, 13, 12, 11, 10, 9,  8,
    7,  6,  5,  4,  3,  2,  1,  0,
    0,  1,  2,  3,  4,  5,  6,  7,
    8,  9,  10, 11, 12, 13, 14, 15,
};

pub const NOISE_PERIOD_TABLE = [16]u16{
    4,   8,    16,   32,
    64,  96,   128,  160,
    202, 254,  380,  508,
    762, 1016, 2034, 4068,
};

pub const DMC_PERIOD_TABLE = [16]u16{
    428, 380, 340, 320,
    286, 254, 226, 214,
    190, 160, 142, 128,
    106, 84,  72,  54,
};

pub const APU = struct {
    pulse1: Pulse = .{ .channel = 1 },
    pulse2: Pulse = .{ .channel = 2 },
    triangle: Triangle = .{},
    noise: Noise = .{},
    dmc: DMC = .{},
    cpu_phase: bool = false,

    // Frame counter，所有声道的节拍器
    frame_cycle: u32 = 0,
    frame_mode_5: bool = false,
    frame_irq_inhibit: bool = false,
    frame_irq_pending: bool = false,

    pub fn clockQuarter(self: *APU) void {
        self.pulse1.clockEnvelope();
        self.pulse2.clockEnvelope();
        self.triangle.clockLinear();
        self.noise.clockEnvelope();
    }

    pub fn clockHalf(self: *APU) void {
        self.pulse1.clockLength();
        self.pulse2.clockLength();
        self.triangle.clockLength();
        self.noise.clockLength();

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
            // pulse1
            0x4000...0x4003 => {
                const reg: u2 = @truncate(addr - 0x4000);
                self.pulse1.write(reg, value);
            },

            // pulse2
            0x4004...0x4007 => {
                const reg: u2 = @truncate(addr - 0x4004);
                self.pulse2.write(reg, value);
            },

            // triangle
            0x4008, 0x400A, 0x400B => self.triangle.write(addr, value),

            // noise
            0x400C, 0x400E, 0x400F => self.noise.write(addr, value),

            // DMC
            0x4010...0x4013 => self.dmc.write(addr, value),

            0x4015 => {
                self.pulse1.enable = value & 0x01 != 0;
                self.pulse2.enable = value & 0x02 != 0;
                self.triangle.enable = value & 0x04 != 0;
                self.noise.enable = value & 0x08 != 0;
                self.dmc.setEnabled(value & 0x10 != 0);

                // 任何写入 $4015 都清除 DMC IRQ
                self.dmc.irq_pending = false;

                if (!self.pulse1.enable) {
                    self.pulse1.length_counter = 0;
                }

                if (!self.pulse2.enable) {
                    self.pulse2.length_counter = 0;
                }

                if (!self.triangle.enable) {
                    self.triangle.length_counter = 0;
                }

                if (!self.noise.enable) {
                    self.noise.length_counter = 0;
                }
                if (!self.noise.enable) {
                    self.noise.length_counter = 0;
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

    pub fn read(self: *APU, addr: u16) u8 {
        if (addr != 0x4015) return 0;
        var status: u8 = 0;

        if (self.pulse1.length_counter > 0)
            status |= 0x01;

        if (self.pulse2.length_counter > 0)
            status |= 0x02;

        if (self.triangle.length_counter > 0)
            status |= 0x04;

        if (self.noise.length_counter > 0)
            status |= 0x08;

        if (self.dmc.bytes_remaining > 0)
            status |= 0x10;

        if (self.dmc.irq_pending)
            status |= 0x80;

        if (self.frame_irq_pending)
            status |= 0x40;

        // 读取后清除 Frame IRQ
        self.frame_irq_pending = false;

        return status;
    }

    pub fn step(self: *APU) void {
        // 每个CPU周期都推进
        self.clockFrameCounter();
        self.triangle.clockTimer();
        self.dmc.step();

        // 每2个CPU周期推进一次pulse, noise timer
        self.cpu_phase = !self.cpu_phase;
        if (self.cpu_phase) {
            self.pulse1.clockTimer();
            self.pulse2.clockTimer();
            self.noise.clockTimer();
        }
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
    length_halt: bool = false,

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

pub const Triangle = struct {
    enable: bool = false,

    sequence_step: u5 = 0, // 代表当前播放第几个位置（0 - 7）
    timer_period: u16 = 0, // 决定每一步持续多久
    timer_counter: u16 = 0, // 倒数计时器

    length_counter: u8 = 8,

    linear_control: bool = false,
    linear_reload_value: u8 = 0,
    linear_counter: u8 = 0,
    linear_reload_flag: bool = false,

    pub fn clockLinear(self: *Triangle) void {
        if (self.linear_reload_flag) {
            self.linear_counter = self.linear_reload_value;
        } else if (self.linear_counter > 0) {
            self.linear_counter -= 1;
        }

        if (!self.linear_control) {
            self.linear_reload_flag = false;
        }
    }

    pub fn clockLength(self: *Triangle) void {
        if (!self.linear_control and self.length_counter > 0) {
            self.length_counter -= 1;
        }
    }

    // 每个 CPU cycles 调用一次
    pub fn clockTimer(self: *Triangle) void {
        if (self.timer_counter == 0) {
            self.timer_counter = self.timer_period;

            if (self.enable and self.length_counter > 0 and self.linear_counter > 0) {
                self.sequence_step +%= 1;
            }
        } else {
            self.timer_counter -= 1;
        }
    }

    pub fn output(self: *const Triangle) u8 {
        return TRIANGLE_TABLE[self.sequence_step];
    }

    pub fn write(self: *Triangle, addr: u16, value: u8) void {
        switch (addr) {
            //CRRR RRRR
            0x4008 => {
                self.linear_control = value & 0b1000_0000 != 0;
                self.linear_reload_value = value & 0b0111_1111;
            },

            // TTTT TTTT
            0x400A => {
                self.timer_period =
                    (self.timer_period & 0x0700) |
                    @as(u16, value);
            },

            // LLLL LTTT
            0x400B => {
                self.timer_period =
                    (self.timer_period & 0x00FF) |
                    (@as(u16, value & 0x07) << 8);

                self.linear_reload_flag = true;

                if (self.enable) {
                    self.length_counter = LENGTH_TALBE[value >> 3];
                }
            },

            else => {},
        }
    }
};

pub const Noise = struct {
    enable: bool = false,

    mode: bool = false, // mode 0 用 bit1, mode 1 用 bit6
    period_index: u4 = 0,

    shift_reg: u16 = 1, // shift 寄存器初始值不能为0

    timer_counter: u16 = 0,

    length_counter: u8 = 8,
    length_halt: bool = false,

    constant_volume: bool = false,
    volume: u8 = 8,

    // envelope
    envelope_start: bool = false,
    envelope_divider: u8 = 0,
    envelope_decay: u8 = 0,

    pub fn clockEnvelope(self: *Noise) void {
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

    pub fn clockLength(self: *Noise) void {
        if (!self.length_halt and self.length_counter > 0) {
            self.length_counter -= 1;
        }
    }

    // 每两个 CPU cycles 调用一次
    pub fn clockTimer(self: *Noise) void {
        if (self.timer_counter == 0) {
            self.timer_counter = NOISE_PERIOD_TABLE[self.period_index] / 2 - 1;

            const bit_0 = self.shift_reg & 1;
            const num: u4 = if (self.mode) 6 else 1;
            const bit_n = (self.shift_reg >> num) & 1;
            const feedback = bit_0 ^ bit_n;

            self.shift_reg = (self.shift_reg >> 1) | (feedback << 14);
        } else {
            self.timer_counter -= 1;
        }
    }

    pub fn output(self: *const Noise) u8 {
        if (!self.enable or self.length_counter == 0)
            return 0;

        // bit 0 为 1 时静音
        if (self.shift_reg & 1 != 0)
            return 0;

        return if (self.constant_volume)
            self.volume
        else
            self.envelope_decay;
    }

    pub fn write(self: *Noise, addr: u16, value: u8) void {
        switch (addr) {
            0x400C => {
                self.length_halt = value & 0b0010_0000 != 0;
                self.constant_volume = value & 0b0001_0000 != 0;
                self.volume = value & 0x0F;
            },

            0x400E => {
                self.mode = value & 0b1000_0000 != 0;
                self.period_index = @truncate(value);
            },

            0x400F => {
                if (self.enable) {
                    self.length_counter = LENGTH_TALBE[value >> 3];
                }

                self.envelope_start = true;
            },

            else => {},
        }
    }
};

pub const DMC = struct {
    // $4010-$4013 configuration
    irq_enabled: bool = false,
    loop: bool = false,
    rate_index: u4 = 0,

    sample_address: u16 = 0xC000,
    sample_length: u16 = 1,

    // Memory reader
    current_address: u16 = 0xC000,
    bytes_remaining: u16 = 0,
    sample_buffer: ?u8 = null,

    // Output unit
    shift_register: u8 = 0,
    bits_remaining: u8 = 8,
    silence: bool = true,
    output_level: u8 = 0,

    timer_counter: u16 = 0,
    irq_pending: bool = false,

    pub fn write(self: *DMC, addr: u16, value: u8) void {
        switch (addr) {
            0x4010 => {
                self.irq_enabled = value & 0x80 != 0;
                self.loop = value & 0x40 != 0;
                self.rate_index = @truncate(value);

                if (!self.irq_enabled)
                    self.irq_pending = false;
            },

            0x4011 => {
                self.output_level = value & 0x7F;
            },

            0x4012 => {
                self.sample_address =
                    0xC000 + @as(u16, value) * 64;
            },

            0x4013 => {
                self.sample_length =
                    @as(u16, value) * 16 + 1;
            },

            else => {},
        }
    }

    pub fn restart(self: *DMC) void {
        self.current_address = self.sample_address;
        self.bytes_remaining = self.sample_length;
    }

    pub fn setEnabled(self: *DMC, enabled: bool) void {
        if (enabled) {
            if (self.bytes_remaining == 0)
                self.restart();
        } else {
            self.bytes_remaining = 0;
        }
    }

    // 是否需要向 CPU Bus 请求一个 byte
    pub fn needsFetch(self: *const DMC) bool {
        return self.sample_buffer == null and
            self.bytes_remaining > 0;
    }

    // Bus 已经把一个 byte 读回来
    pub fn supplySample(self: *DMC, value: u8) void {
        if (!self.needsFetch()) return;

        self.sample_buffer = value;

        self.current_address =
            if (self.current_address == 0xFFFF)
                0x8000
            else
                self.current_address + 1;

        self.bytes_remaining -= 1;

        if (self.bytes_remaining == 0) {
            if (self.loop) {
                self.restart();
            } else if (self.irq_enabled) {
                self.irq_pending = true;
            }
        }
    }

    // 每次 DMC Timer 到期执行
    pub fn clockOutput(self: *DMC) void {
        if (!self.silence) {
            if (self.shift_register & 1 != 0) {
                if (self.output_level <= 125)
                    self.output_level += 2;
            } else {
                if (self.output_level >= 2)
                    self.output_level -= 2;
            }
        }

        self.shift_register >>= 1;
        self.bits_remaining -= 1;

        if (self.bits_remaining == 0) {
            self.bits_remaining = 8;

            if (self.sample_buffer) |sample| {
                self.shift_register = sample;
                self.sample_buffer = null;
                self.silence = false;
            } else {
                self.silence = true;
            }
        }
    }

    // 每个 CPU cycle 调用一次
    pub fn step(self: *DMC) void {
        if (self.timer_counter == 0) {
            self.timer_counter =
                DMC_PERIOD_TABLE[self.rate_index] - 1;

            self.clockOutput();
        } else {
            self.timer_counter -= 1;
        }
    }

    pub fn output(self: *const DMC) u8 {
        return self.output_level;
    }
};
