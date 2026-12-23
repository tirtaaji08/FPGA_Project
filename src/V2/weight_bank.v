// Bobot satu lane (INT8), 4096 x 8 = satu RAMB36
module weight_bank #(parameter DEPTH = 4096) (
    input  wire        clk,
    input  wire        we,
    input  wire [11:0] waddr,
    input  wire [7:0]  wdata,
    input  wire [11:0] raddr,
    output reg  [7:0]  rdata
);
    (* ram_style = "block" *) reg [7:0] mem [0:DEPTH-1];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
