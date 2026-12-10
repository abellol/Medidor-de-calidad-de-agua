// =============================================================================
// water_quality_top.v  -  Medidor de calidad de agua (Waveshare EP4CE6, clk 50 MHz)
//                         VERSION SIN RTC
// -----------------------------------------------------------------------------
//  pH (ADS1115) + turbidez (digital) + LCD 16x2 I2C + Bluetooth UART
//  El ADS1115 y el LCD comparten UN solo i2c_master. La FSM general garantiza que
//  solo un driver esta activo a la vez, por eso sus comandos se combinan con OR
//  (cada driver los pone en 0 cuando esta inactivo).
//  Sin asignacion de pines (se hace en Pin Planner). SDA/SCL requieren pull-up.
// =============================================================================
module water_quality_top #(
    parameter CLK_HZ           = 50_000_000,
    parameter I2C_HZ           = 100_000,
    parameter BAUD             = 9600,
    parameter BOOT_MS          = 100,
    parameter SETTLE_MS        = 500,
    parameter PERIOD_MS        = 5000,
    parameter TURB_ACTIVE_HIGH = 0,                      // 1 = el sensor da 1 cuando esta turbia
                                                         // 0 = el sensor da 0 cuando esta turbia
    parameter signed [15:0] RAW_PH7 = 16'sd20000,        // <<< PONER AQUI TUS VALORES CALIBRADOS
    parameter signed [15:0] RAW_PH4 = 16'sd24320,        // <<<
    parameter [6:0]  ADS_ADDR  = 7'h48,
    parameter [6:0]  LCD_ADDR  = 7'h27
)(
    input  wire clk,          // 50 MHz
    input  wire rst_n,        // pulsador de reset (activo en bajo)
    inout  wire scl,
    inout  wire sda,
    input  wire turb_in,      // salida digital del sensor (polaridad segun TURB_ACTIVE_HIGH)
    output wire bt_txd,       // -> RXD del HC-05/06
    input  wire bt_rxd,       // <- TXD del HC-05/06
    output wire led_err       // 1 = el ADS1115 o el LCD no contestaron en la ultima medicion
);
    // ---------------- reset: power-on + pulsador sincronizado ----------------
    reg [3:0] por = 4'd0;
    reg       rn1 = 1'b0, rn2 = 1'b0;
    always @(posedge clk) begin
        rn1 <= rst_n;
        rn2 <= rn1;
        if (!por[3]) por <= por + 4'd1;
    end
    wire rst = ~por[3] | ~rn2;

    // ---------------- sincronizador turbidez ----------------
    reg t1 = 1'b0, t2 = 1'b0;
    always @(posedge clk) begin t1 <= turb_in; t2 <= t1; end
    wire turb_s = TURB_ACTIVE_HIGH ? t2 : ~t2;           // 1 = turbia, ya con la polaridad corregida

    // ---------------- bus I2C (open-drain) ----------------
    wire scl_o, sda_o;
    assign scl = scl_o ? 1'bz : 1'b0;
    assign sda = sda_o ? 1'bz : 1'b0;

    wire a_valid, a_start, a_wr, a_rd, a_stop, a_nack; wire [7:0] a_data;
    wire l_valid, l_start, l_wr, l_rd, l_stop, l_nack; wire [7:0] l_data;

    wire        cmd_valid = a_valid | l_valid;
    wire        cmd_start = a_start | l_start;
    wire        cmd_wr    = a_wr    | l_wr;
    wire        cmd_rd    = a_rd    | l_rd;
    wire        cmd_stop  = a_stop  | l_stop;
    wire        cmd_nack  = a_nack  | l_nack;
    wire [7:0]  tx_data   = a_data  | l_data;
    wire        cmd_ready, i2c_done, i2c_ack_err;
    wire [7:0]  rx_data;

    i2c_master #(.CLK_HZ(CLK_HZ), .I2C_HZ(I2C_HZ)) u_i2c (
        .clk(clk), .rst(rst),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
        .cmd_start(cmd_start), .cmd_wr(cmd_wr), .cmd_rd(cmd_rd),
        .cmd_stop(cmd_stop), .cmd_nack(cmd_nack), .tx_data(tx_data),
        .rx_data(rx_data), .done(i2c_done), .ack_err(i2c_ack_err),
        .scl_o(scl_o), .sda_o(sda_o), .sda_i(sda));

    // ---------------- drivers I2C especificos ----------------
    wire        ads_start, ads_op, ads_done, ads_err;
    wire [15:0] ads_data;
    ads1115_ctrl #(.ADDR(ADS_ADDR)) u_ads (
        .clk(clk), .rst(rst), .start(ads_start), .op(ads_op),
        .data(ads_data), .done(ads_done), .err(ads_err),
        .cmd_valid(a_valid), .cmd_ready(cmd_ready), .cmd_start(a_start),
        .cmd_wr(a_wr), .cmd_rd(a_rd), .cmd_stop(a_stop), .cmd_nack(a_nack),
        .tx_data(a_data), .rx_data(rx_data), .i2c_done(i2c_done),
        .i2c_ack_err(i2c_ack_err));

    wire         lcd_start, lcd_done, lcd_busy;
    wire [255:0] lcd_text;
    lcd_ctrl #(.CLK_HZ(CLK_HZ), .ADDR(LCD_ADDR)) u_lcd (
        .clk(clk), .rst(rst), .start(lcd_start), .text(lcd_text),
        .done(lcd_done), .busy(lcd_busy),
        .cmd_valid(l_valid), .cmd_ready(cmd_ready), .cmd_start(l_start),
        .cmd_wr(l_wr), .cmd_rd(l_rd), .cmd_stop(l_stop), .cmd_nack(l_nack),
        .tx_data(l_data), .i2c_done(i2c_done));

    // NACK del LCD: se registra solo mientras el LCD esta operando; se borra al iniciar un refresco
    reg lcd_bad;
    always @(posedge clk) begin
        if (rst)                                       lcd_bad <= 1'b0;
        else if (lcd_start)                            lcd_bad <= 1'b0;
        else if (lcd_busy && i2c_done && i2c_ack_err)  lcd_bad <= 1'b1;
    end

    // ---------------- FSM general + procesamiento ----------------
    wire [15:0] adc_raw;
    wire [10:0] ph_comb, ph_x100;
    wire        turb_lat, ads_bad, bt_send, bt_done, bt_req;

    wq_fsm #(.CLK_HZ(CLK_HZ), .BOOT_MS(BOOT_MS), .SETTLE_MS(SETTLE_MS),
             .PERIOD_MS(PERIOD_MS)) u_fsm (
        .clk(clk), .rst(rst),
        .ads_start(ads_start), .ads_op(ads_op), .ads_done(ads_done),
        .ads_data(ads_data), .ads_err(ads_err),
        .turb_in(turb_s), .adc_raw(adc_raw), .ph_comb(ph_comb),
        .lcd_start(lcd_start), .lcd_done(lcd_done),
        .bt_send(bt_send), .bt_done(bt_done), .bt_req(bt_req),
        .ph_x100(ph_x100), .turb_lat(turb_lat), .ads_bad(ads_bad));

    ph_calc #(.RAW_PH7(RAW_PH7), .RAW_PH4(RAW_PH4)) u_ph (
        .raw(adc_raw), .ph_x100(ph_comb));

    wire [15:0] ph_bcd;
    bin2bcd4 u_bcd1 (.bin({3'b000, ph_x100}), .bcd(ph_bcd));

    // potable: 6.50 <= pH <= 9.00 y sin turbidez
    wire potable = !ads_bad && !turb_lat && (ph_x100 >= 11'd650) && (ph_x100 <= 11'd900);

    lcd_formatter u_fmt (.ph_bcd(ph_bcd), .turb(turb_lat), .potable(potable),
                         .ads_bad(ads_bad), .text(lcd_text));

    assign led_err = ads_bad | lcd_bad;

    // ---------------- Bluetooth ----------------
    bluetooth_ctrl #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_bt (
        .clk(clk), .rst(rst), .send(bt_send), .ph_bcd(ph_bcd),
        .turb(turb_lat), .ads_bad(ads_bad), .lcd_bad(lcd_bad),
        .done(bt_done), .meas_req(bt_req),
        .bt_txd(bt_txd), .bt_rxd(bt_rxd));
endmodule
