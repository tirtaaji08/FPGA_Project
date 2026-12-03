// Argmax streaming; seri -> indeks terkecil (sama dengan numpy)
module argmax (
    input  wire               clk,
    input  wire               valid,
    input  wire        [3:0]  idx,
    input  wire signed [24:0] val,
    output reg         [1:0]  pred,
    output reg         [99:0] logits    // 4 x 25 bit
);
    reg signed [24:0] best;
    always @(posedge clk) if (valid) begin
        logits[idx[1:0]*25 +: 25] <= val;
        if (idx == 0 || val > best) begin best <= val; pred <= idx[1:0]; end
    end
endmodule
