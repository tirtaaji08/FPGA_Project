// Max-pool 2x2 tanpa line buffer: 4 window dihitung berurutan, satu register max per lane
module pool_writer #(parameter LANES = 16) (
    input  wire        clk, rst,
    input  wire        valid,
    input  wire [7:0]  q,
    input  wire [3:0]  lane,
    input  wire [12:0] oaddr,
    input  wire        sub_first, emit,
    output reg         we,
    output reg  [12:0] waddr,
    output reg  [7:0]  wdata
);
    reg [7:0] mx [0:LANES-1];
    wire [7:0] m = (sub_first || q > mx[lane]) ? q : mx[lane];
    always @(posedge clk) begin
        if (valid) mx[lane] <= m;
        we    <= !rst && valid && emit;
        waddr <= oaddr;
        wdata <= m;
    end
endmodule
