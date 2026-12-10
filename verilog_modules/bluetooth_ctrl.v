// =============================================================================
// bluetooth_ctrl.v  -  FSMD ESPECIFICA para el modulo Bluetooth (HC-05/HC-06)
// sobre uart_tx / uart_rx genericos (8N1, 9600 por defecto).   (SIN RTC)
// -----------------------------------------------------------------------------
// send=1 (1 ciclo): captura los datos y transmite UNA linea ASCII de 33 bytes:
//
//     pH=07.12,TURB=1,ADS=OK ,LCD=OK \r\n
//
//   pH=--.--  y  ADS=ERR   si el ADS1115 no contesto (no se envia un pH falso)
//   LCD=ERR                si el LCD no contesto
//
// Recepcion: si llega el caracter 'M' o 'm' se emite 'meas_req' (1 ciclo) para
// pedir una medicion inmediata desde el telefono/PC.
// =============================================================================
module bluetooth_ctrl #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD   = 9600
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        send,
    input  wire [15:0] ph_bcd,
    input  wire        turb,
    input  wire        ads_bad,
    input  wire        lcd_bad,
    output wire        done,
    output wire        meas_req,
    // ---- pines ----
    output wire        bt_txd,        // FPGA -> RXD del modulo
    input  wire        bt_rxd         // TXD del modulo -> FPGA
);
    localparam integer NCHAR = 33;

    // ---------------- UART generico ----------------
    reg        tx_start;
    reg  [7:0] tx_byte;
    wire       tx_busy;
    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_tx (
        .clk(clk), .rst(rst), .start(tx_start), .data(tx_byte),
        .busy(tx_busy), .txd(bt_txd));

    wire [7:0] rx_byte;
    wire       rx_valid;
    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_rx (
        .clk(clk), .rst(rst), .rxd(bt_rxd), .data(rx_byte), .valid(rx_valid));

    reg meas_req_r;
    assign meas_req = meas_req_r;
    always @(posedge clk) begin
        if (rst) meas_req_r <= 1'b0;
        else     meas_req_r <= rx_valid && (rx_byte == "M" || rx_byte == "m");
    end

    // ---------------- datos capturados ----------------
    reg [15:0] ph_r;
    reg        turb_r, ads_r, lcd_r;

    // ---------------- mensaje ASCII ----------------
    reg [8*NCHAR-1:0] msg;
    always @* begin
        msg = {8*NCHAR{1'b0}};
        msg[8*0  +: 8] = "p";
        msg[8*1  +: 8] = "H";
        msg[8*2  +: 8] = "=";
        msg[8*3  +: 8] = ads_r ? "-" : (8'h30 | ph_r[15:12]);
        msg[8*4  +: 8] = ads_r ? "-" : (8'h30 | ph_r[11:8]);
        msg[8*5  +: 8] = ".";
        msg[8*6  +: 8] = ads_r ? "-" : (8'h30 | ph_r[7:4]);
        msg[8*7  +: 8] = ads_r ? "-" : (8'h30 | ph_r[3:0]);
        msg[8*8  +: 8] = ",";
        msg[8*9  +: 8] = "T";
        msg[8*10 +: 8] = "U";
        msg[8*11 +: 8] = "R";
        msg[8*12 +: 8] = "B";
        msg[8*13 +: 8] = "=";
        msg[8*14 +: 8] = turb_r ? "1" : "0";
        msg[8*15 +: 8] = ",";
        msg[8*16 +: 8] = "A";
        msg[8*17 +: 8] = "D";
        msg[8*18 +: 8] = "S";
        msg[8*19 +: 8] = "=";
        msg[8*20 +: 8] = ads_r ? "E" : "O";
        msg[8*21 +: 8] = ads_r ? "R" : "K";
        msg[8*22 +: 8] = ads_r ? "R" : " ";
        msg[8*23 +: 8] = ",";
        msg[8*24 +: 8] = "L";
        msg[8*25 +: 8] = "C";
        msg[8*26 +: 8] = "D";
        msg[8*27 +: 8] = "=";
        msg[8*28 +: 8] = lcd_r ? "E" : "O";
        msg[8*29 +: 8] = lcd_r ? "R" : "K";
        msg[8*30 +: 8] = lcd_r ? "R" : " ";
        msg[8*31 +: 8] = 8'h0D;
        msg[8*32 +: 8] = 8'h0A;
    end

    // ---------------- FSMD de envio ----------------
    localparam [1:0] B_IDLE = 2'd0, B_SEND = 2'd1, B_WAIT = 2'd2, B_FIN = 2'd3;
    reg [1:0] st;
    reg [5:0] idx;

    assign done = (st == B_FIN);

    always @* begin
        tx_start = (st == B_SEND);
        tx_byte  = msg[{idx, 3'b000} +: 8];
    end

    always @(posedge clk) begin
        if (rst) begin
            st     <= B_IDLE;
            idx    <= 6'd0;
            ph_r   <= 16'd0;
            turb_r <= 1'b0;
            ads_r  <= 1'b0;
            lcd_r  <= 1'b0;
        end else begin
            case (st)
                B_IDLE: if (send) begin
                    ph_r   <= ph_bcd;
                    turb_r <= turb;
                    ads_r  <= ads_bad;
                    lcd_r  <= lcd_bad;
                    idx    <= 6'd0;
                    st     <= B_SEND;
                end
                B_SEND: st <= B_WAIT;                    // el UART acepta el byte
                B_WAIT: if (!tx_busy) begin
                    if (idx == NCHAR - 1) st <= B_FIN;
                    else begin idx <= idx + 6'd1; st <= B_SEND; end
                end
                B_FIN: st <= B_IDLE;
            endcase
        end
    end
endmodule
