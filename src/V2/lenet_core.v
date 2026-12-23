// Core inferensi netral platform (tanpa AXI).
// Port load (hanya saat busy=0):
//   ld_sel 0: bobot,     ld_addr = offset byte w.bin (lane*4096 + t), data[7:0]
//   ld_sel 1: parameter, ld_addr = indeks word 32 bit p.bin,        data[31:0]
//   ld_sel 2: citra,     ld_addr = (y*32 + x)*3 + c,                data[7:0]
// LANES yang didukung: 20..32 (bobot per lane <= 4096 byte, parameter <= 320 entri).
module lenet_core #(parameter LANES = 30) (
    input  wire        clk, rst,
    input  wire        ld_we,
    input  wire [1:0]  ld_sel,
    input  wire [16:0] ld_addr,
    input  wire [31:0] ld_data,
    input  wire        start,
    output wire        busy,
    output wire        done,
    output wire [1:0]  pred,
    output wire [99:0] logits
);
    wire        load_ok = ld_we && !busy;

    // ---------------- sequencer ----------------
    wire [2:0]  layer;
    wire        issue, win_first, win_last, tag_sub_first, tag_emit;
    wire [12:0] raddr, waddr_w, tag_oaddr;
    wire [8:0]  tag_paddr;
    wire [5:0]  tag_nlane;
    sequencer #(.LANES(LANES)) u_seq (.clk(clk), .rst(rst), .start(start), .busy(busy), .done(done), .layer(layer),
        .issue(issue), .win_first(win_first), .win_last(win_last), .raddr(raddr), .waddr(waddr_w),
        .tag_paddr(tag_paddr), .tag_nlane(tag_nlane), .tag_sub_first(tag_sub_first),
        .tag_emit(tag_emit), .tag_oaddr(tag_oaddr));

    wire src_b   = layer[0];                 // L0:A->B, L1:B->A, L2:A->B, L3:B->A, L4:A->logit
    wire is_last = (layer == 3'd4);

    // ---------------- pipeline kontrol MAC ----------------
    // t0 alamat, t1 data RAM, t2 produk, t3 akumulator
    localparam TW = 9 + 6 + 1 + 1 + 13;
    reg          v1, v2, f1, f2, l1, l2, l3;
    reg [TW-1:0] t1, t2, t3;
    always @(posedge clk) begin
        v1 <= issue && !rst;   v2 <= v1 && !rst;
        f1 <= win_first;       f2 <= f1;
        l1 <= issue && win_last && !rst;  l2 <= l1 && !rst;  l3 <= l2 && !rst;
        t1 <= {tag_paddr, tag_nlane, tag_sub_first, tag_emit, tag_oaddr};
        t2 <= t1;              t3 <= t2;
    end

    // ---------------- feature map ping-pong ----------------
    wire        pw_we;
    wire [12:0] pw_addr;
    wire [7:0]  pw_data, rd_a, rd_b;
    wire        a_ld = load_ok && ld_sel == 2'd2;
    wire        a_we = a_ld || (pw_we && src_b);
    wire        b_we = pw_we && !src_b;
    fmap_buf #(.AW(12)) u_buf_a (.clk(clk), .we(a_we),
        .waddr(a_ld ? ld_addr[11:0] : pw_addr[11:0]), .wdata(a_ld ? ld_data[7:0] : pw_data),
        .raddr(raddr[11:0]), .rdata(rd_a));
    fmap_buf #(.AW(13)) u_buf_b (.clk(clk), .we(b_we), .waddr(pw_addr), .wdata(pw_data),
        .raddr(raddr), .rdata(rd_b));

    // ---------------- MAC array ----------------
    wire [LANES-1:0]    w_we = (load_ok && ld_sel == 2'd0) ? ({{LANES-1{1'b0}}, 1'b1} << ld_addr[16:12])
                                                           : {LANES{1'b0}};
    wire [LANES*25-1:0] acc_bus;
    mac_array #(.LANES(LANES)) u_mac (.clk(clk), .w_we(w_we), .w_waddr(ld_addr[11:0]),
        .w_wdata(ld_data[7:0]), .w_raddr(waddr_w[11:0]), .act(src_b ? rd_b : rd_a),
        .en_mul(v1), .en_acc(v2), .first(f2), .acc_bus(acc_bus));

    // ---------------- serializer -> parameter -> requant ----------------
    wire        s_valid, s_sub_first, s_emit;
    wire [24:0] s_acc;
    wire [4:0]  s_lane;
    wire [8:0]  s_paddr;
    wire [12:0] s_oaddr;
    serializer #(.LANES(LANES)) u_ser (.clk(clk), .rst(rst), .load(l3), .acc_bus(acc_bus),
        .in_paddr(t3[TW-1 -: 9]), .in_nlane(t3[20:15]), .in_sub_first(t3[14]), .in_emit(t3[13]),
        .in_oaddr(t3[12:0]), .valid(s_valid), .acc(s_acc), .lane(s_lane), .paddr(s_paddr),
        .oaddr(s_oaddr), .sub_first(s_sub_first), .emit(s_emit));

    wire [24:0] p_bias;
    wire [15:0] p_m0;
    wire [5:0]  p_shift;
    param_bank u_par (.clk(clk), .we(load_ok && ld_sel == 2'd1), .wword(ld_addr[9:0]),
        .wdata(ld_data), .raddr(s_paddr), .bias(p_bias), .m0(p_m0), .shift(p_shift));

    // tag mengikuti latensi: 1 (param) + 6 (requant) = 7; sum valid di m2, q valid di m7
    localparam MW = 1 + 1 + 1 + 5 + 13;
    reg [24:0]   acc_d;
    reg [MW-1:0] m1, m2, m3, m4, m5, m6, m7;
    always @(posedge clk) begin
        acc_d <= s_acc;
        m1 <= {s_valid && !rst, s_sub_first, s_emit, s_lane, s_oaddr};
        m2 <= rst ? {MW{1'b0}} : m1;  m3 <= rst ? {MW{1'b0}} : m2;
        m4 <= rst ? {MW{1'b0}} : m3;  m5 <= rst ? {MW{1'b0}} : m4;
        m6 <= rst ? {MW{1'b0}} : m5;  m7 <= rst ? {MW{1'b0}} : m6;
    end

    wire [24:0] rq_sum;
    wire [7:0]  rq_q;
    requant u_rq (.clk(clk), .acc(acc_d), .bias(p_bias), .m0(p_m0), .shift(p_shift),
                  .sum(rq_sum), .q(rq_q));

    pool_writer #(.LANES(LANES)) u_pool (.clk(clk), .rst(rst), .valid(m7[MW-1] && !is_last),
        .q(rq_q), .lane(m7[17:13]), .oaddr(m7[12:0]), .sub_first(m7[MW-2]), .emit(m7[MW-3]),
        .we(pw_we), .waddr(pw_addr), .wdata(pw_data));

    argmax u_arg (.clk(clk), .valid(m2[MW-1] && is_last), .idx(m2[17:13]), .val(rq_sum),
                  .pred(pred), .logits(logits));
endmodule
