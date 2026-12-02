pub const DUTY_TABLE = [4][8]u8{
    .{ 0, 1, 0, 0, 0, 0, 0, 0 }, // 12.5%
    .{ 0, 1, 1, 0, 0, 0, 0, 0 }, // 25%
    .{ 0, 1, 1, 1, 1, 0, 0, 0 }, // 50%
    .{ 1, 0, 0, 1, 1, 1, 1, 1 }, // 75%
};

pub const Pulse = struct {
    // timer每连个cpu cycles更新一次，每当timer倒数到0，
    // 就重新装载timer_period，并让sequence_step前进一步
    duty: u2 = 0, // 决定4种波形
    sequence_step: u3 = 0, // 代表当前播放第几个位置（0 - 7）
    timer_period: u16 = 0, // 决定每一步持续多久
    timer_counter: u16 = 0, // 倒数计时器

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
        // T < 8 Pulse会静音或产生超声波
        if (self.timer_period < 8) return 0;

        return DUTY_TABLE[self.duty][self.sequence_step];
    }
};
