// q = clip((( acc+bias) * M0 + (1 << (shift-1))) >>> shift, 0, 255)
// Latensi: sum 1 clock, q 4 clock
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
    reg        [5:0]  sh_1, sh_2;
    (* use_dsp = "yes" *) reg signed [41:0] prod;
    reg signed [43:0] shifted;

    wire signed [16:0] ms  = {1'b0, m0_1};
    wire signed [43:0] rnd = $signed(44'd1 << (sh_2 - 6'd1));
    wire signed [43:0] pe  = prod;
    wire signed [43:0] adj = pe + rnd;

    always @(posedge clk) begin
        sum  <= acc + bias;  m0_1 <= m0;  sh_1 <= shift;
        prod <= sum * ms;    sh_2 <= sh_1;
        shifted <= adj >>> sh_2;
        q <= shifted[43]        ? 8'd0   :
             (|shifted[42:8])   ? 8'd255 : shifted[7:0];
    end
endmodule
