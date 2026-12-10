// =============================================================================
// lcd_formatter.v  -  Arma los 32 caracteres del LCD 16x2 (combinacional, SIN RTC)
//   Linea 1:  "pH: 7.12 Turb:SI"   (SI = turbidez sobre el umbral, NO = ok)
//   Linea 2:  "Agua: POTABLE   "  si 6.5 <= pH <= 9.0 y sin turbidez
//             "Agua: NO POTABLE "  si incumple alguna  (16 caracteres: "Agua:NO POTABLE")
// Si el ADS1115 no contesto (ads_bad=1) no se muestran numeros falsos:
//   "pH:--.-- Turb:NO"  /  "Agua: SIN DATO  "
// char i = text[8*i +: 8]
// =============================================================================
module lcd_formatter (
    input  wire [15:0]  ph_bcd,      // {miles, centenas, decenas, unidades} de pH*100
    input  wire         turb,
    input  wire         potable,     // 1 = 6.5<=pH<=9.0 y sin turbidez
    input  wire         ads_bad,
    output reg  [255:0] text
);
    reg [127:0] msg2;
    integer     i;
    always @* begin
        text = {32{8'h20}};
        // ---- linea 1 ----
        text[8*0  +: 8] = "p";
        text[8*1  +: 8] = "H";
        text[8*2  +: 8] = ":";
        text[8*3  +: 8] = ads_bad ? "-" : (ph_bcd[15:12] == 4'd0) ? 8'h20 : (8'h30 | ph_bcd[15:12]);
        text[8*4  +: 8] = ads_bad ? "-" : (8'h30 | ph_bcd[11:8]);
        text[8*5  +: 8] = ".";
        text[8*6  +: 8] = ads_bad ? "-" : (8'h30 | ph_bcd[7:4]);
        text[8*7  +: 8] = ads_bad ? "-" : (8'h30 | ph_bcd[3:0]);
        text[8*8  +: 8] = " ";
        text[8*9  +: 8] = "T";
        text[8*10 +: 8] = "u";
        text[8*11 +: 8] = "r";
        text[8*12 +: 8] = "b";
        text[8*13 +: 8] = ":";
        text[8*14 +: 8] = turb ? "S" : "N";
        text[8*15 +: 8] = turb ? "I" : "O";
        // ---- linea 2 ----
        // el literal queda con su 1er caracter en el byte alto -> se invierte al cargarlo
        msg2 = ads_bad ? "Agua: SIN DATO  " : potable ? "Agua: POTABLE   " : "Agua:NO POTABLE ";
        for (i = 0; i < 16; i = i + 1)
            text[8*(16+i) +: 8] = msg2[8*(15-i) +: 8];
    end
endmodule
