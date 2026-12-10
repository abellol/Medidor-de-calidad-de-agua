// =============================================================================
// lcd_ctrl.v  -  FSMD ESPECIFICA: LCD 16x2 (HD44780) con backpack I2C PCF8574
// -----------------------------------------------------------------------------
// Mapa del PCF8574 (backpack estandar):  P0=RS  P1=RW  P2=EN  P3=BL  P7..P4=D7..D4
// Direccion tipica 0x27 (PCF8574) o 0x3F (PCF8574A).
//
//  * Tras el reset espera 50 ms y ejecuta la secuencia de init en modo 4 bits.
//  * start=1 (1 ciclo, en cualquier momento) captura 'text' (32 caracteres ASCII,
//    caracter i = text[8*i +: 8]; 0..15 = linea 1, 16..31 = linea 2) y lo escribe.
//  * done=1 un ciclo cuando termino de refrescar las dos lineas.
//
// Cada byte del LCD = 1 transaccion I2C: START|W(addr)|hi+EN|hi|lo+EN|lo|STOP
// (el pulso EN dura mas de 90 us -> mucho mas que los 450 ns minimos).
// =============================================================================
module lcd_ctrl #(
    parameter        CLK_HZ = 50_000_000,
    parameter [6:0]  ADDR   = 7'h27
)(
    input  wire         clk,
    input  wire         rst,
    input  wire         start,
    input  wire [255:0] text,
    output wire         done,
    output wire         busy,
    // ---- hacia i2c_master ----
    output wire         cmd_valid,
    input  wire         cmd_ready,
    output wire         cmd_start,
    output wire         cmd_wr,
    output wire         cmd_rd,
    output wire         cmd_stop,
    output wire         cmd_nack,
    output wire [7:0]   tx_data,
    input  wire         i2c_done
);
    localparam integer US      = CLK_HZ / 1_000_000;
    localparam [22:0]  D_PWR   = 50_000 * US;       // 50 ms
    localparam [22:0]  D_5MS   =  5_000 * US;
    localparam [22:0]  D_3MS   =  3_000 * US;
    localparam [22:0]  D_200US =    200 * US;
    localparam [22:0]  D_50US  =     50 * US;

    localparam [2:0] L_PWR = 3'd0, L_ISSUE = 3'd1, L_WAIT = 3'd2, L_DLY = 3'd3,
                     L_NEXT = 3'd4, L_IDLE = 3'd5, L_FIN = 3'd6;

    reg [2:0]   st;
    reg         mode;            // 0 = secuencia de init, 1 = escritura de texto
    reg [3:0]   ip;              // indice de init
    reg [5:0]   sp;              // paso del script de texto (0..33)
    reg [2:0]   xi;              // 0 = direccion, 1..nb = bytes PCF8574
    reg [22:0]  dcnt;
    reg         pend;
    reg [255:0] txt_r;

    // ---- operacion actual: {nibble_solo, rs, valor, retardo posterior} ----
    reg        op_nib, op_rs;
    reg [7:0]  op_val;
    reg [22:0] op_dly;
    wire [5:0] cidx = (sp <= 6'd16) ? (sp - 6'd1) : (sp - 6'd2);
    always @* begin
        op_nib = 1'b0; op_rs = 1'b0; op_val = 8'h00; op_dly = D_50US;
        if (!mode) begin
            case (ip)
                4'd0: begin op_nib = 1'b1; op_val = 8'h03; op_dly = D_5MS;   end
                4'd1: begin op_nib = 1'b1; op_val = 8'h03; op_dly = D_200US; end
                4'd2: begin op_nib = 1'b1; op_val = 8'h03; op_dly = D_200US; end
                4'd3: begin op_nib = 1'b1; op_val = 8'h02; op_dly = D_200US; end  // -> 4 bits
                4'd4: op_val = 8'h28;      // 4 bits, 2 lineas, 5x8
                4'd5: op_val = 8'h08;      // display off
                4'd6: begin op_val = 8'h01; op_dly = D_3MS; end   // clear
                4'd7: op_val = 8'h06;      // incrementar cursor
                default: op_val = 8'h0C;   // display on, sin cursor
            endcase
        end else begin
            if (sp == 6'd0)       op_val = 8'h80;                 // linea 1, col 0
            else if (sp == 6'd17) op_val = 8'hC0;                 // linea 2, col 0
            else begin op_rs = 1'b1; op_val = txt_r[{cidx[4:0], 3'b000} +: 8]; end
        end
    end

    wire [3:0] hi = op_nib ? op_val[3:0] : op_val[7:4];
    wire [3:0] lo = op_val[3:0];
    wire [2:0] nb = op_nib ? 3'd2 : 3'd4;

    reg [7:0] pcf;
    always @* begin
        case (xi)
            3'd1:    pcf = {hi, 1'b1, 1'b1, 1'b0, op_rs};    // BL=1, EN=1
            3'd2:    pcf = {hi, 1'b1, 1'b0, 1'b0, op_rs};    // EN=0
            3'd3:    pcf = {lo, 1'b1, 1'b1, 1'b0, op_rs};
            default: pcf = {lo, 1'b1, 1'b0, 1'b0, op_rs};
        endcase
    end

    wire issue = (st == L_ISSUE);
    assign cmd_valid = issue;
    assign cmd_start = issue & (xi == 3'd0);
    assign cmd_wr    = issue;
    assign cmd_rd    = 1'b0;
    assign cmd_stop  = issue & (xi == nb);
    assign cmd_nack  = 1'b0;
    assign tx_data   = issue ? ((xi == 3'd0) ? {ADDR, 1'b0} : pcf) : 8'h00;
    assign done      = (st == L_FIN);
    assign busy      = (st != L_IDLE);

    always @(posedge clk) begin
        if (rst) begin
            st    <= L_PWR;
            mode  <= 1'b0;
            ip    <= 4'd0;
            sp    <= 6'd0;
            xi    <= 3'd0;
            dcnt  <= D_PWR;
            pend  <= 1'b0;
            txt_r <= 256'd0;
        end else begin
            case (st)
                L_PWR: begin
                    if (dcnt == 0) begin
                        ip <= 4'd0; xi <= 3'd0; st <= L_ISSUE;
                    end else dcnt <= dcnt - 23'd1;
                end
                L_ISSUE: if (cmd_ready) st <= L_WAIT;
                L_WAIT: if (i2c_done) begin
                    if (xi == nb) begin dcnt <= op_dly; st <= L_DLY; end
                    else begin xi <= xi + 3'd1; st <= L_ISSUE; end
                end
                L_DLY: begin
                    if (dcnt == 0) st <= L_NEXT;
                    else dcnt <= dcnt - 23'd1;
                end
                L_NEXT: begin
                    xi <= 3'd0;
                    if (!mode) begin
                        if (ip == 4'd8) begin mode <= 1'b1; st <= L_IDLE; end
                        else begin ip <= ip + 4'd1; st <= L_ISSUE; end
                    end else begin
                        if (sp == 6'd33) st <= L_FIN;
                        else begin sp <= sp + 6'd1; st <= L_ISSUE; end
                    end
                end
                L_IDLE: if (pend) begin
                    pend <= 1'b0;
                    sp   <= 6'd0;
                    xi   <= 3'd0;
                    st   <= L_ISSUE;
                end
                L_FIN: st <= L_IDLE;
                default: st <= L_IDLE;
            endcase

            if (start) begin          // se puede pedir en cualquier momento
                txt_r <= text;
                pend  <= 1'b1;
            end
        end
    end
endmodule
