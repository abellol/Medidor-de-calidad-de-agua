// =============================================================================
// bin2bcd4.v  -  0..9999 (binario) -> 4 digitos BCD. Combinacional.
// =============================================================================
module bin2bcd4 (
    input  wire [13:0] bin,
    output wire [15:0] bcd      // {miles, centenas, decenas, unidades}
);
    assign bcd[15:12] = (bin / 1000) % 10;
    assign bcd[11:8]  = (bin / 100)  % 10;
    assign bcd[7:4]   = (bin / 10)   % 10;
    assign bcd[3:0]   =  bin         % 10;
endmodule
