// Bobot satu lane (INT8)
module weight_bank #(parameter DEPTH = 4970) (
    input  wire        clk,
    input  wire        we,
    input  wire [12:0] waddr,
    input  wire [7:0]  wdata,
    input  wire [12:0] raddr,
    output reg  [7:0]  rdata
);
    (* ram_style = "block" *) reg [7:0] mem [0:DEPTH-1];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
