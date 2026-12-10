// =============================================================================
// wq_fsm.v  -  FSM(D) GENERAL del medidor de calidad de agua (SIN RTC)
// -----------------------------------------------------------------------------
//  BOOT ─► MEAS ─► SETTLE ─► ADC ─► TURB ─► CALC ─► LCD ─► BT ─► PERIOD ─┐
//            ▲                                                           │
//            └───────── (PERIOD_MS agotado o 'M' por Bluetooth) ◄────────┘
//
//  BOOT    : espera BOOT_MS para que los modulos arranquen.
//  MEAS    : ordena al ADS1115 iniciar una conversion (single-shot).
//  SETTLE  : espera SETTLE_MS (la respuesta de la sonda/ADC se asienta).
//  ADC     : lee el resultado del ADS1115 (si no contesta, ads_bad=1).
//  TURB    : captura la salida digital del sensor de turbidez.
//  CALC    : convierte cuentas -> pH x 100.
//  LCD     : refresca la pantalla.     BT : envia la linea por Bluetooth.
//  PERIOD  : espera PERIOD_MS (o una peticion 'M' recibida por Bluetooth).
//
// Handshake con los drivers: un estado *_GO sube 'start' un ciclo y el estado
// *_WT espera 'done'.
// =============================================================================
module wq_fsm #(
    parameter CLK_HZ    = 50_000_000,
    parameter BOOT_MS   = 100,
    parameter SETTLE_MS = 500,
    parameter PERIOD_MS = 5000
)(
    input  wire        clk,
    input  wire        rst,
    // ---- ADS1115 ----
    output reg         ads_start,
    output reg         ads_op,
    input  wire        ads_done,
    input  wire [15:0] ads_data,
    input  wire        ads_err,
    // ---- sensor de turbidez (ya sincronizado y con polaridad corregida) ----
    input  wire        turb_in,
    // ---- calculo de pH ----
    output reg  [15:0] adc_raw,
    input  wire [10:0] ph_comb,
    // ---- LCD / Bluetooth ----
    output reg         lcd_start,
    input  wire        lcd_done,
    output reg         bt_send,
    input  wire        bt_done,
    input  wire        bt_req,
    // ---- datos de la medicion (ya capturados) ----
    output reg  [10:0] ph_x100,
    output reg         turb_lat,
    output reg         ads_bad          // 1 = el ADS1115 no contesto en esta medicion
);
    localparam integer MS_CLKS = CLK_HZ / 1000;

    localparam [3:0] S_BOOT    = 4'd0,
                     S_MEAS_GO = 4'd1,
                     S_MEAS_WT = 4'd2,
                     S_SETTLE  = 4'd3,
                     S_ADC_GO  = 4'd4,
                     S_ADC_WT  = 4'd5,
                     S_TURB    = 4'd6,
                     S_CALC    = 4'd7,
                     S_LCD_GO  = 4'd8,
                     S_LCD_WT  = 4'd9,
                     S_BT_GO   = 4'd10,
                     S_BT_WT   = 4'd11,
                     S_PERIOD  = 4'd12;

    reg [3:0]  st;
    reg [31:0] ms_cnt;
    reg [23:0] tmr;
    reg        err_acc;

    wire ms_tick  = (ms_cnt == MS_CLKS - 1);
    wire tmr_zero = (tmr == 24'd0);

    // ---- salidas tipo Moore ----
    always @* begin
        ads_start = (st == S_MEAS_GO) | (st == S_ADC_GO);
        ads_op    = (st == S_ADC_GO);                  // 0 = iniciar, 1 = leer
        lcd_start = (st == S_LCD_GO);
        bt_send   = (st == S_BT_GO);
    end

    always @(posedge clk) begin
        if (rst) begin
            st       <= S_BOOT;
            ms_cnt   <= 32'd0;
            tmr      <= BOOT_MS;
            err_acc  <= 1'b0;
            ads_bad  <= 1'b0;
            adc_raw  <= 16'd0;
            ph_x100  <= 11'd0;
            turb_lat <= 1'b0;
        end else begin
            // base de tiempo de 1 ms y temporizador descendente
            if (ms_tick) ms_cnt <= 32'd0; else ms_cnt <= ms_cnt + 32'd1;
            if (ms_tick && !tmr_zero) tmr <= tmr - 24'd1;

            case (st)
                S_BOOT: if (tmr_zero) begin err_acc <= 1'b0; st <= S_MEAS_GO; end

                S_MEAS_GO: st <= S_MEAS_WT;
                S_MEAS_WT: if (ads_done) begin
                    err_acc <= err_acc | ads_err;
                    tmr     <= SETTLE_MS;
                    st      <= S_SETTLE;
                end

                S_SETTLE: if (tmr_zero) st <= S_ADC_GO;

                S_ADC_GO: st <= S_ADC_WT;
                S_ADC_WT: if (ads_done) begin
                    adc_raw <= ads_data;
                    ads_bad <= err_acc | ads_err;
                    st      <= S_TURB;
                end

                S_TURB: begin turb_lat <= turb_in; st <= S_CALC; end
                S_CALC: begin ph_x100  <= ph_comb; st <= S_LCD_GO; end

                S_LCD_GO: st <= S_LCD_WT;
                S_LCD_WT: if (lcd_done) st <= S_BT_GO;

                S_BT_GO: st <= S_BT_WT;
                S_BT_WT: if (bt_done) begin
                    tmr <= PERIOD_MS;
                    st  <= S_PERIOD;
                end

                S_PERIOD: if (tmr_zero || bt_req) begin err_acc <= 1'b0; st <= S_MEAS_GO; end

                default: st <= S_BOOT;
            endcase
        end
    end
endmodule
