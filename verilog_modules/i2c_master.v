// =============================================================================
// i2c_master.v  -  Maestro I2C GENERICO a nivel de byte (FSMD)
// -----------------------------------------------------------------------------
// Ejecuta un "comando" que combina, en este orden:
//      [START / START repetido]  [escribir byte | leer byte]  [STOP]
//
//   cmd_start : genera START (o START repetido si el bus esta ocupado)
//   cmd_wr    : envia tx_data y lee el ACK del esclavo  -> ack_err=1 si NACK
//   cmd_rd    : lee un byte (rx_data) y responde ACK (cmd_nack=0) o NACK (=1)
//   cmd_stop  : genera STOP al final
//
// Handshake: el usuario sube cmd_valid mientras cmd_ready=1; el comando se acepta
// en ese ciclo. Al terminar, 'done' vale 1 durante un ciclo (rx_data y ack_err
// ya son validos en ese momento).
//
// Pines open-drain: scl_o / sda_o = 0 -> la linea se baja; = 1 -> se libera.
// En el top:   assign sda = sda_o ? 1'bz : 1'b0;   (pull-ups externos)
// No soporta clock-stretching (ninguno de los 3 dispositivos lo usa).
//
// Cada bit se divide en 4 fases de 1/4 de periodo SCL (tick = CLK/(4*I2C_HZ)).
// =============================================================================
module i2c_master #(
    parameter CLK_HZ = 50_000_000,
    parameter I2C_HZ = 100_000
)(
    input  wire       clk,
    input  wire       rst,
    // ---- interfaz de comandos ----
    input  wire       cmd_valid,
    output wire       cmd_ready,
    input  wire       cmd_start,
    input  wire       cmd_wr,
    input  wire       cmd_rd,
    input  wire       cmd_stop,
    input  wire       cmd_nack,
    input  wire [7:0] tx_data,
    output reg  [7:0] rx_data,
    output wire       done,
    output reg        ack_err,
    // ---- bus ----
    output reg        scl_o,
    output reg        sda_o,
    input  wire       sda_i
);
    localparam integer Q = CLK_HZ / (4 * I2C_HZ);   // ciclos por fase

    localparam [2:0] S_IDLE  = 3'd0,
                     S_START = 3'd1,
                     S_BITS  = 3'd2,
                     S_ACK   = 3'd3,
                     S_STOP  = 3'd4,
                     S_DONE  = 3'd5;

    reg [2:0]  state;
    reg [1:0]  phase;
    reg [2:0]  bitcnt;
    reg [7:0]  sh;
    reg        c_start, c_wr, c_rd, c_stop, c_nack;
    reg [15:0] cnt;
    reg        sda_s1, sda_s;                       // sincronizador de SDA

    wire tick = (state != S_IDLE) && (cnt == Q - 1);

    assign cmd_ready = (state == S_IDLE);
    assign done      = (state == S_DONE);

    // -------------------------------------------------------------------------
    // Logica de salida: nivel deseado de SCL/SDA segun (estado, fase)
    // -------------------------------------------------------------------------
    reg scl_c, sda_c;
    always @* begin
        scl_c = scl_o;
        sda_c = sda_o;
        case (state)
            S_START: case (phase)           // SDA=1, SCL=1, SDA=0 (START), SCL=0
                2'd0: sda_c = 1'b1;
                2'd1: scl_c = 1'b1;
                2'd2: sda_c = 1'b0;
                2'd3: scl_c = 1'b0;
            endcase
            S_BITS: case (phase)
                2'd0: begin scl_c = 1'b0; sda_c = c_wr ? sh[7] : 1'b1; end
                2'd1: scl_c = 1'b1;
                2'd2: scl_c = 1'b1;
                2'd3: scl_c = 1'b0;
            endcase
            S_ACK: case (phase)             // wr: liberar SDA (lee ACK) / rd: manda ACK/NACK
                2'd0: begin scl_c = 1'b0; sda_c = c_wr ? 1'b1 : c_nack; end
                2'd1: scl_c = 1'b1;
                2'd2: scl_c = 1'b1;
                2'd3: scl_c = 1'b0;
            endcase
            S_STOP: case (phase)
                2'd0: begin scl_c = 1'b0; sda_c = 1'b0; end
                2'd1: scl_c = 1'b1;
                2'd2: sda_c = 1'b1;
                2'd3: ;
            endcase
            default: ;
        endcase
    end

    // -------------------------------------------------------------------------
    // Registros / datapath
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state   <= S_IDLE;
            phase   <= 2'd0;
            bitcnt  <= 3'd0;
            cnt     <= 16'd0;
            sh      <= 8'd0;
            rx_data <= 8'd0;
            ack_err <= 1'b0;
            scl_o   <= 1'b1;
            sda_o   <= 1'b1;
            sda_s1  <= 1'b1;
            sda_s   <= 1'b1;
            {c_start, c_wr, c_rd, c_stop, c_nack} <= 5'd0;
        end else begin
            sda_s1 <= sda_i;
            sda_s  <= sda_s1;

            if (state == S_IDLE)  cnt <= 16'd0;
            else if (cnt == Q - 1) cnt <= 16'd0;
            else                   cnt <= cnt + 16'd1;

            if (state != S_IDLE && state != S_DONE) begin
                scl_o <= scl_c;
                sda_o <= sda_c;
            end

            case (state)
                S_IDLE: if (cmd_valid) begin
                    c_start <= cmd_start;
                    c_wr    <= cmd_wr;
                    c_rd    <= cmd_rd;
                    c_stop  <= cmd_stop;
                    c_nack  <= cmd_nack;
                    sh      <= tx_data;
                    phase   <= 2'd0;
                    bitcnt  <= 3'd0;
                    ack_err <= 1'b0;
                    if (cmd_start)              state <= S_START;
                    else if (cmd_wr | cmd_rd)   state <= S_BITS;
                    else if (cmd_stop)          state <= S_STOP;
                    else                        state <= S_DONE;
                end

                S_START: if (tick) begin
                    phase <= phase + 2'd1;
                    if (phase == 2'd3)
                        state <= (c_wr | c_rd) ? S_BITS : (c_stop ? S_STOP : S_DONE);
                end

                S_BITS: if (tick) begin
                    phase <= phase + 2'd1;
                    if (phase == 2'd1 && c_rd)          // muestreo en mitad de SCL alto
                        sh <= {sh[6:0], sda_s};
                    if (phase == 2'd3) begin
                        if (c_wr) sh <= {sh[6:0], 1'b0};
                        bitcnt <= bitcnt + 3'd1;
                        if (bitcnt == 3'd7) state <= S_ACK;
                    end
                end

                S_ACK: if (tick) begin
                    phase <= phase + 2'd1;
                    if (phase == 2'd1 && c_wr) ack_err <= sda_s;   // 1 = NACK
                    if (phase == 2'd3) begin
                        if (c_rd) rx_data <= sh;
                        state <= c_stop ? S_STOP : S_DONE;
                    end
                end

                S_STOP: if (tick) begin
                    phase <= phase + 2'd1;
                    if (phase == 2'd3) state <= S_DONE;
                end

                S_DONE: state <= S_IDLE;

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
