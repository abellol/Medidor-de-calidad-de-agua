// =============================================================================
// ads1115_ctrl.v  -  FSMD ESPECIFICA para el ADS1115 sobre i2c_master
// -----------------------------------------------------------------------------
// start=1 (1 ciclo) con op:
//   op=0  INICIAR CONVERSION : escribe el registro de configuracion (0x01)
//         START | W(addr) | 0x01 | CFG_H | CFG_L | STOP
//   op=1  LEER RESULTADO     : apunta al registro de conversion y lee 2 bytes
//         START | W(addr) | 0x00 | START | R(addr) | RD(ACK) | RD(NACK) | STOP
// done=1 un ciclo al terminar; 'data' (op=1) y 'err' (algun NACK) validos.
//
// CFG por defecto 0xC383: OS=1 (inicia single-shot), MUX=100 (AIN0-GND),
// PGA=001 (+-4.096 V, 125 uV/LSB), MODE=1 (single-shot), DR=100 (128 SPS),
// comparador deshabilitado.  Dirección 0x48 (pin ADDR a GND).
//
// Los comandos hacia el i2c_master salen en 0 cuando el driver esta inactivo,
// de modo que en el top se pueden combinar con OR con los de los otros drivers.
// =============================================================================
module ads1115_ctrl #(
    parameter [6:0]  ADDR = 7'h48,
    parameter [15:0] CFG  = 16'hC383
)(
    input  wire        clk,
    input  wire        rst,
    // ---- control ----
    input  wire        start,
    input  wire        op,
    output reg  [15:0] data,
    output wire        done,
    output reg         err,
    // ---- hacia i2c_master ----
    output wire        cmd_valid,
    input  wire        cmd_ready,
    output wire        cmd_start,
    output wire        cmd_wr,
    output wire        cmd_rd,
    output wire        cmd_stop,
    output wire        cmd_nack,
    output wire [7:0]  tx_data,
    input  wire [7:0]  rx_data,
    input  wire        i2c_done,
    input  wire        i2c_ack_err
);
    localparam [1:0] D_IDLE = 2'd0, D_ISSUE = 2'd1, D_WAIT = 2'd2, D_FIN = 2'd3;

    reg [1:0] st;
    reg [2:0] step;
    reg       op_r;

    // ---- "microprograma": comando segun (op, step) ----
    reg       c_start, c_wr, c_rd, c_stop, c_nack, last;
    reg [7:0] c_data;
    always @* begin
        c_start = 1'b0; c_wr = 1'b0; c_rd = 1'b0; c_stop = 1'b0; c_nack = 1'b0;
        c_data  = 8'h00; last = 1'b0;
        if (!op_r) begin                                   // iniciar conversion
            case (step)
                3'd0: begin c_start = 1'b1; c_wr = 1'b1; c_data = {ADDR, 1'b0}; end
                3'd1: begin c_wr = 1'b1; c_data = 8'h01; end           // reg config
                3'd2: begin c_wr = 1'b1; c_data = CFG[15:8]; end
                default: begin c_wr = 1'b1; c_data = CFG[7:0]; c_stop = 1'b1; last = 1'b1; end
            endcase
        end else begin                                     // leer conversion
            case (step)
                3'd0: begin c_start = 1'b1; c_wr = 1'b1; c_data = {ADDR, 1'b0}; end
                3'd1: begin c_wr = 1'b1; c_data = 8'h00; end           // reg conversion
                3'd2: begin c_start = 1'b1; c_wr = 1'b1; c_data = {ADDR, 1'b1}; end
                3'd3: begin c_rd = 1'b1; end                           // MSB + ACK
                default: begin c_rd = 1'b1; c_nack = 1'b1; c_stop = 1'b1; last = 1'b1; end
            endcase
        end
    end

    wire issue = (st == D_ISSUE);
    assign cmd_valid = issue;
    assign cmd_start = issue & c_start;
    assign cmd_wr    = issue & c_wr;
    assign cmd_rd    = issue & c_rd;
    assign cmd_stop  = issue & c_stop;
    assign cmd_nack  = issue & c_nack;
    assign tx_data   = issue ? c_data : 8'h00;
    assign done      = (st == D_FIN);

    always @(posedge clk) begin
        if (rst) begin
            st   <= D_IDLE;
            step <= 3'd0;
            op_r <= 1'b0;
            data <= 16'd0;
            err  <= 1'b0;
        end else begin
            case (st)
                D_IDLE: if (start) begin
                    op_r <= op;
                    step <= 3'd0;
                    err  <= 1'b0;
                    st   <= D_ISSUE;
                end
                D_ISSUE: if (cmd_ready) st <= D_WAIT;
                D_WAIT: if (i2c_done) begin
                    err <= err | i2c_ack_err;
                    if (op_r && step == 3'd3) data[15:8] <= rx_data;
                    if (op_r && step == 3'd4) data[7:0]  <= rx_data;
                    if (last) st <= D_FIN;
                    else begin step <= step + 3'd1; st <= D_ISSUE; end
                end
                D_FIN: st <= D_IDLE;
            endcase
        end
    end
endmodule
