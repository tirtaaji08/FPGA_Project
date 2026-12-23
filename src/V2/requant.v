// q = clip(((acc+bias) * M0 + (1 << (shift-1))) >>> shift, 0, 255)
// Pipeline 6 tahap (V1.1). Latensi dari acc/bias ke:
//   sum : 1 clock      q : 6 clock   (V1: q 4 clock)
//
//  S1 sum  = acc + bias                 (+ register m0, shift)
//  S2 prod = sum * M0      (DSP, MREG)  (+ rnd = 1 << (shift-1), register)
//  S3 adj  = prod + rnd
//  S4 x1   = adj >>> (8 * shift[5:3])   geser kasar
//  S5 x2   = x1  >>> shift[2:0]         geser halus
//  S6 q    = saturasi 0..255
// shift harus 1..40 (SHIFT_MAX dari script kuantisasi).
module requant (
    input  wire               clk,
    input  wire signed [24:0] acc,
    input  wire signed [24:0] bias,
    input  wire        [15:0] m0,
    input  wire        [5:0]  shift,
    output reg  signed [24:0] sum,     // dipakai sebagai logit pada layer terakhir
    output reg         [7:0]  q
);
    reg        [15:0] m0_1;
    reg        [5:0]  sh_1, sh_2, sh_3;
    reg        [2:0]  sh_4;
    (* use_dsp = "yes" *) reg signed [41:0] prod;
    reg signed [43:0] rnd_2;
    reg signed [43:0] adj;
    reg signed [43:0] x1, x2;

    wire signed [16:0] ms = {1'b0, m0_1};

    always @(posedge clk) begin
        // S1
        sum   <= acc + bias;
        m0_1  <= m0;
        sh_1  <= shift;
        // S2
        prod  <= sum * ms;
        rnd_2 <= 44'd1 << (sh_1 - 6'd1);
        sh_2  <= sh_1;
        // S3
        adj   <= prod + rnd_2;
        sh_3  <= sh_2;
        // S4
        x1    <= adj >>> {sh_3[5:3], 3'b000};
        sh_4  <= sh_3[2:0];
        // S5
        x2    <= x1 >>> sh_4;
        // S6
        q     <= x2[43]        ? 8'd0   :
                 (|x2[42:8])   ? 8'd255 : x2[7:0];
    end
endmodule
