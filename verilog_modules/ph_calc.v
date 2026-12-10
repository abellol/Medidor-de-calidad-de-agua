// =============================================================================
// ph_calc.v  -  Conversion cuentas ADS1115 -> pH x 100 (calibracion 2 puntos)
// -----------------------------------------------------------------------------
//   pH*100 = 700 + (RAW_PH7 - raw) * 300 / (RAW_PH4 - RAW_PH7)
// RAW_PH7 / RAW_PH4: lectura cruda (con signo) del ADS1115 sumergiendo la sonda
// en buffer pH 7 y pH 4. Sirve con cualquier polaridad del sensor. La division
// se reemplaza por una multiplicacion por constante (K) y un desplazamiento.
// Resultado saturado a 0..1400 (pH 0.00 .. 14.00).
// Los valores por defecto son SOLO de ejemplo (PH-4502C: ~2.5 V en pH7,
// ~0.18 V/pH, PGA +-4.096 V -> 125 uV/LSB). Hay que calibrar la sonda real.
// =============================================================================
module ph_calc #(
    parameter signed [15:0] RAW_PH7 = 16'sd20000,
    parameter signed [15:0] RAW_PH4 = 16'sd24320
)(
    input  wire signed [15:0] raw,
    output wire        [10:0] ph_x100
);
    localparam signed [31:0] DIFF = RAW_PH4 - RAW_PH7;
    localparam signed [31:0] K    = (300 * 65536) / DIFF;

    wire signed [16:0] d    = RAW_PH7 - raw;
    wire signed [39:0] prod = d * K;
    wire signed [39:0] rnd  = prod + 40'sd32768;            // redondeo
    wire signed [39:0] sh   = rnd >>> 16;
    wire signed [40:0] ph_s = 41'sd700 + sh;

    assign ph_x100 = (ph_s < 0)     ? 11'd0    :
                     (ph_s > 1400)  ? 11'd1400 : ph_s[10:0];
endmodule
