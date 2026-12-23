// Memotret LANES akumulator lalu mengeluarkannya satu per clock
module serializer #(parameter LANES = 30) (
    input  wire                clk, rst,
    input  wire                load,
    input  wire [LANES*25-1:0] acc_bus,
    input  wire [8:0]          in_paddr,
    input  wire [5:0]          in_nlane,
    input  wire                in_sub_first, in_emit,
    input  wire [12:0]         in_oaddr,
    output reg                 valid,
    output wire [24:0]         acc,
    output reg  [4:0]          lane,
    output reg  [8:0]          paddr,
    output reg  [12:0]         oaddr,
    output reg                 sub_first, emit
);
    reg [LANES*25-1:0] hold;
    reg [5:0]          nlane;
    assign acc = hold[24:0];
    always @(posedge clk) begin
        if (rst) valid <= 1'b0;
        else if (load) begin
            valid <= 1'b1; hold <= acc_bus; lane <= 0; nlane <= in_nlane;
            paddr <= in_paddr; oaddr <= in_oaddr; sub_first <= in_sub_first; emit <= in_emit;
        end else if (valid) begin
            hold  <= hold >> 25;
            lane  <= lane + 1; paddr <= paddr + 1; oaddr <= oaddr + 1;
            valid <= ({1'b0, lane} != nlane - 6'd1);
        end
    end
endmodule
