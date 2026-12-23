// INT8 (signed) x UINT8 (aktivasi) + akumulasi 25 bit, 2 tingkat pipeline
module mac_lane (
    input  wire               clk,
    input  wire signed [7:0]  w,
    input  wire        [7:0]  a,
    input  wire               en_mul,   // w,a valid
    input  wire               en_acc,   // prod valid
    input  wire               first,    // prod adalah suku pertama window
    output reg  signed [24:0] acc
);
    (* use_dsp = "yes" *) reg signed [16:0] prod;
    wire signed [8:0]  as  = {1'b0, a};
    wire signed [24:0] ext = prod;
    always @(posedge clk) begin
        if (en_mul) prod <= w * as;
        if (en_acc) acc  <= first ? ext : acc + ext;
    end
endmodule
