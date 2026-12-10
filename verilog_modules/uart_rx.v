// =============================================================================
// uart_rx.v  -  Receptor UART GENERICO 8N1 (FSMD)
// 'valid' = 1 durante un ciclo cuando 'data' contiene un byte recibido bien
// (bit de parada = 1). Muestrea a mitad de cada bit.
// =============================================================================
module uart_rx #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD   = 9600
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       rxd,
    output reg  [7:0] data,
    output reg        valid
);
    localparam integer BIT_CLKS  = CLK_HZ / BAUD;
    localparam integer HALF_CLKS = BIT_CLKS / 2;

    localparam [1:0] S_IDLE = 2'd0, S_START = 2'd1, S_DATA = 2'd2, S_STOP = 2'd3;

    reg [1:0]  state;
    reg [15:0] cnt;
    reg [2:0]  bitn;
    reg [7:0]  sh;
    reg        r1, rs;                                // sincronizador

    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            cnt   <= 16'd0;
            bitn  <= 3'd0;
            sh    <= 8'd0;
            data  <= 8'd0;
            valid <= 1'b0;
            r1    <= 1'b1;
            rs    <= 1'b1;
        end else begin
            r1    <= rxd;
            rs    <= r1;
            valid <= 1'b0;
            case (state)
                S_IDLE: if (!rs) begin
                    cnt   <= 16'd0;
                    state <= S_START;
                end
                S_START: begin                         // verificar el start a mitad de bit
                    if (cnt == HALF_CLKS - 1) begin
                        cnt <= 16'd0;
                        if (!rs) begin bitn <= 3'd0; state <= S_DATA; end
                        else     state <= S_IDLE;
                    end else cnt <= cnt + 16'd1;
                end
                S_DATA: begin
                    if (cnt == BIT_CLKS - 1) begin
                        cnt <= 16'd0;
                        sh  <= {rs, sh[7:1]};
                        if (bitn == 3'd7) state <= S_STOP;
                        else              bitn  <= bitn + 3'd1;
                    end else cnt <= cnt + 16'd1;
                end
                S_STOP: begin
                    if (cnt == BIT_CLKS - 1) begin
                        cnt <= 16'd0;
                        if (rs) begin data <= sh; valid <= 1'b1; end
                        state <= S_IDLE;
                    end else cnt <= cnt + 16'd1;
                end
            endcase
        end
    end
endmodule
