pub const Buttons = struct {
    pub const A: u8 = 1 << 0;
    pub const B: u8 = 1 << 1;
    pub const Select: u8 = 1 << 2;
    pub const Start: u8 = 1 << 3;
    pub const Up: u8 = 1 << 4;
    pub const Down: u8 = 1 << 5;
    pub const Left: u8 = 1 << 6;
    pub const Right: u8 = 1 << 7;
};

pub const Controller = struct {
    buttons: u8 = 0, // 当前按键状态
    shift: u8 = 0, // 寄存器
    strobe: bool = false,
    read_count: u8 = 0,

    pub fn setButtons(self: *Controller, buttons: u8) void {
        self.buttons = buttons;
    }

    pub fn write(self: *Controller, value: u8) void {
        const new_strobe = (value & 1) != 0;

        if (self.strobe and !new_strobe) {
            self.shift = self.buttons;
            self.read_count = 0;
        }

        self.strobe = new_strobe;
    }

    pub fn read(self: *Controller) u8 {
        if (self.strobe) {
            // strobe为1时，持续返回buttons的第0位
            return self.buttons & 1;
        }

        if (self.read_count == 8) {
            return 1;
        }
        const result = self.shift & 1;
        self.shift >>= 1;
        self.read_count += 1;

        return result;
    }
};
