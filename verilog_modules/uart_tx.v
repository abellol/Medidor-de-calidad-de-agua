// =============================================================================
// uart_tx.v  -  Transmisor UART GENERICO 8N1 (FSMD)
// start=1 durante un ciclo con busy=0 -> transmite 'data'.
// busy=1 desde el mismo ciclo del start hasta terminar el bit de parada.
// =============================================================================
module uart_tx #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD   = 9600
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire [7:0] data,
    output wire       busy,
    output reg        txd
);
    localparam integer BIT_CLKS = CLK_HZ / BAUD;

    localparam [1:0] S_IDLE = 2'd0, S_START = 2'd1, S_DATA = 2'd2, S_STOP = 2'd3;

    reg [1:0]  state;
    reg [15:0] cnt;
    reg [2:0]  bitn;
    reg [7:0]  sh;

    assign busy = (state != S_IDLE) | start;

    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            txd   <= 1'b1;
            cnt   <= 16'd0;
            bitn  <= 3'd0;
            sh    <= 8'd0;
        end else begin
            case (state)
                S_IDLE: begin
                    txd <= 1'b1;
                    if (start) begin
                        sh    <= data;
                        cnt   <= 16'd0;
                        txd   <= 1'b0;                 // bit de inicio
                        state <= S_START;
                    end
                end
                S_START: begin
                    if (cnt == BIT_CLKS - 1) begin
                        cnt   <= 16'd0;
                        txd   <= sh[0];                // LSB primero
                        sh    <= {1'b0, sh[7:1]};
                        bitn  <= 3'd0;
                        state <= S_DATA;
                    end else cnt <= cnt + 16'd1;
                end
                S_DATA: begin
                    if (cnt == BIT_CLKS - 1) begin
                        cnt <= 16'd0;
                        if (bitn == 3'd7) begin
                            txd   <= 1'b1;             // bit de parada
                            state <= S_STOP;
                        end else begin
                            txd  <= sh[0];
                            sh   <= {1'b0, sh[7:1]};
                            bitn <= bitn + 3'd1;
                        end
                    end else cnt <= cnt + 16'd1;
                end
                S_STOP: begin
                    if (cnt == BIT_CLKS - 1) begin
                        cnt   <= 16'd0;
                        state <= S_IDLE;
                    end else cnt <= cnt + 16'd1;
                end
            endcase
        end
    end
endmodule
