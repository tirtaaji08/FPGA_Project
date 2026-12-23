// LANES lane: aktivasi di-broadcast, tiap lane punya bobot sendiri
module mac_array #(parameter LANES = 30, parameter WDEPTH = 4096) (
    input  wire                clk,
    input  wire [LANES-1:0]    w_we,
    input  wire [11:0]         w_waddr,
    input  wire [7:0]          w_wdata,
    input  wire [11:0]         w_raddr,
    input  wire [7:0]          act,
    input  wire                en_mul, en_acc, first,
    output wire [LANES*25-1:0] acc_bus
);
    genvar g;
    generate for (g = 0; g < LANES; g = g + 1) begin : lane
        wire [7:0] w;
        weight_bank #(.DEPTH(WDEPTH)) u_w (.clk(clk), .we(w_we[g]), .waddr(w_waddr),
                                           .wdata(w_wdata), .raddr(w_raddr), .rdata(w));
        mac_lane u_mac (.clk(clk), .w(w), .a(act), .en_mul(en_mul), .en_acc(en_acc),
                        .first(first), .acc(acc_bus[g*25 +: 25]));
    end endgenerate
endmodule
