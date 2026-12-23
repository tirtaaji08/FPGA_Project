// Bias, M0, shift per kanal output. Alamat = pass*LANES + lane.
// Tulis per word 32 bit sesuai p.bin: word genap = bias, word ganjil = {pad, shift, M0}
module param_bank #(parameter DEPTH = 320) (
    input  wire        clk,
    input  wire        we,
    input  wire [9:0]  wword,
    input  wire [31:0] wdata,
    input  wire [8:0]  raddr,
    output reg  [24:0] bias,
    output reg  [15:0] m0,
    output reg  [5:0]  shift
);
    (* ram_style = "distributed" *) reg [24:0] mb [0:DEPTH-1];
    (* ram_style = "distributed" *) reg [21:0] mq [0:DEPTH-1];
    always @(posedge clk) begin
        if (we && !wword[0]) mb[wword[9:1]] <= wdata[24:0];
        if (we &&  wword[0]) mq[wword[9:1]] <= {wdata[21:16], wdata[15:0]};
        bias        <= mb[raddr];
        {shift, m0} <= mq[raddr];
    end
endmodule
