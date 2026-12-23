// Wrapper AXI4-Lite untuk lenet_core. Ruang alamat 256 KB (18 bit).
//
// 0x00000 CTRL    W     bit0 start
// 0x00004 STATUS  R/W1C bit0 busy, bit1 done (sticky), bit2 error (OR bit 5:3),
//                       bit3 err_busy, bit4 err_range, bit5 err_strb
// 0x00008 PRED    R     kelas 0..3
// 0x00010..1C     R     LOGIT0..3 (sign-extend)
// 0x00020 CYCLES  R     jumlah clock busy pada inferensi terakhir
// 0x00024 ID      R     0x4C4E5436 (V2; V1 = 0x4C4E5435)
// 0x01000..019FF  W     PARAM  (offset sama dengan p.bin, wajib wstrb = 1111)
// 0x02000..02BFF  W     IMAGE  (HWC uint8)
// 0x20000..       W     WEIGHT (offset sama dengan w.bin: lane*4096 + t),
//                       LANES*4096 byte; LANES=30 -> sampai 0x3DFFF
//
// Tulisan yang ditolak tetap dibalas OKAY, dibuang, dan dicatat di STATUS.
// Wilayah tulis-saja dan alamat tak terpetakan terbaca 0.
module lenet_axi #(parameter LANES = 30) (
    input  wire        s_axi_aclk,
    input  wire        s_axi_aresetn,
    input  wire [17:0] s_axi_awaddr,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output reg         s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output reg         s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [17:0] s_axi_araddr,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output reg         s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready
);
    localparam [31:0] ID = 32'h4C4E5436;
    localparam [1:0]  W_IDLE = 2'd0, W_ACK = 2'd1, W_EXEC = 2'd2, W_RESP = 2'd3;
    localparam [2:0]  T_NONE = 3'd0, T_CTRL = 3'd1, T_STAT = 3'd2,
                      T_PARAM = 3'd3, T_IMAGE = 3'd4, T_WEIGHT = 3'd5;

    wire clk = s_axi_aclk;
    wire rst = !s_axi_aresetn;

    assign s_axi_bresp = 2'b00;
    assign s_axi_rresp = 2'b00;

    wire        core_busy, core_done;
    wire [1:0]  core_pred;
    wire [99:0] core_logits;

    // ---------------- dekode alamat tulis ----------------
    wire [17:0] wa = {s_axi_awaddr[17:2], 2'b00};
    reg  [2:0]  dec;
    always @* begin
        if      (wa == 18'h00000)                     dec = T_CTRL;
        else if (wa == 18'h00004)                     dec = T_STAT;
        else if (wa >= 18'h01000 && wa < 18'h01A00)   dec = T_PARAM;
        else if (wa >= 18'h02000 && wa < 18'h02C00)   dec = T_IMAGE;
        else if (wa[17] && wa[16:0] < LANES*4096)     dec = T_WEIGHT;
        else                                          dec = T_NONE;
    end
    wire is_load = (dec == T_PARAM) || (dec == T_IMAGE) || (dec == T_WEIGHT);
    wire is_ctrl_start = (dec == T_CTRL) && s_axi_wstrb[0] && s_axi_wdata[0];

    // urutan prioritas: rentang, busy, strobe
    wire bad_range = (dec == T_NONE);
    wire bad_busy  = core_busy && (is_load || is_ctrl_start);
    wire bad_strb  = (dec == T_PARAM) && !core_busy && (s_axi_wstrb != 4'hF);

    // ---------------- FSM kanal tulis ----------------
    reg [1:0]  wst;
    reg [2:0]  tgt;        // T_NONE bila ditolak
    reg [17:0] addr_q;
    reg [31:0] data_q;
    reg [3:0]  strb_q;
    reg [1:0]  bcnt;

    wire hs_w      = (wst == W_ACK);   // handshake AW dan W terjadi pada state ini
    wire exec      = (wst == W_EXEC);
    wire byte_tgt  = (tgt == T_IMAGE) || (tgt == T_WEIGHT);
    wire exec_last = !byte_tgt || (bcnt == 2'd3);

    always @(posedge clk) begin
        if (rst) begin
            wst <= W_IDLE; s_axi_awready <= 0; s_axi_wready <= 0; s_axi_bvalid <= 0;
        end else case (wst)
        W_IDLE: if (s_axi_awvalid && s_axi_wvalid) begin
            s_axi_awready <= 1; s_axi_wready <= 1; wst <= W_ACK;
        end
        W_ACK: begin
            s_axi_awready <= 0; s_axi_wready <= 0;
            addr_q <= wa; data_q <= s_axi_wdata; strb_q <= s_axi_wstrb; bcnt <= 0;
            tgt <= (bad_range || bad_busy || bad_strb) ? T_NONE : dec;
            wst <= W_EXEC;
        end
        W_EXEC: begin
            bcnt <= bcnt + 2'd1;
            if (exec_last) begin s_axi_bvalid <= 1; wst <= W_RESP; end
        end
        W_RESP: if (s_axi_bready) begin s_axi_bvalid <= 0; wst <= W_IDLE; end
        endcase
    end

    // ---------------- port load core ----------------
    wire        ld_we = exec && ((tgt == T_PARAM) || (byte_tgt && strb_q[bcnt]));
    wire [1:0]  ld_sel = (tgt == T_WEIGHT) ? 2'd0 : (tgt == T_PARAM) ? 2'd1 : 2'd2;
    wire [16:0] ld_addr = (tgt == T_WEIGHT) ? {addr_q[16:2], bcnt}
                        : (tgt == T_PARAM)  ? {7'd0, addr_q[11:2]}
                        :                     {5'd0, addr_q[11:2], bcnt};
    wire [31:0] ld_data = (tgt == T_PARAM) ? data_q : {24'd0, data_q[8*bcnt +: 8]};
    wire        start = exec && (tgt == T_CTRL) && strb_q[0] && data_q[0];

    // ---------------- status ----------------
    reg        done_s, err_busy, err_range, err_strb;
    reg [31:0] cycles;
    wire       any_err = err_busy || err_range || err_strb;
    wire [31:0] status = {26'd0, err_strb, err_range, err_busy, any_err, done_s, core_busy};
    wire       w1c = exec && (tgt == T_STAT) && strb_q[0];
    // tulisan ke register read-only juga masuk err_range karena didekode sebagai T_NONE

    always @(posedge clk) begin
        if (rst) begin
            done_s <= 0; err_busy <= 0; err_range <= 0; err_strb <= 0; cycles <= 0;
        end else begin
            if (core_done)                       done_s <= 1;
            else if (start || (w1c && data_q[1])) done_s <= 0;

            if (hs_w && !bad_range && bad_busy)       err_busy <= 1;
            else if (w1c && (data_q[2] || data_q[3])) err_busy <= 0;
            if (hs_w && bad_range)                    err_range <= 1;
            else if (w1c && (data_q[2] || data_q[4])) err_range <= 0;
            if (hs_w && !bad_range && bad_strb)       err_strb <= 1;
            else if (w1c && (data_q[2] || data_q[5])) err_strb <= 0;

            if (start)          cycles <= 0;
            else if (core_busy) cycles <= cycles + 1;
        end
    end

    // ---------------- kanal baca ----------------
    wire [17:0] ra = {s_axi_araddr[17:2], 2'b00};
    reg  [31:0] rmux;
    function [31:0] sext25(input [24:0] v); sext25 = {{7{v[24]}}, v}; endfunction
    always @* begin
        case (ra)
            18'h00004: rmux = status;
            18'h00008: rmux = {30'd0, core_pred};
            18'h00010: rmux = sext25(core_logits[0  +: 25]);
            18'h00014: rmux = sext25(core_logits[25 +: 25]);
            18'h00018: rmux = sext25(core_logits[50 +: 25]);
            18'h0001C: rmux = sext25(core_logits[75 +: 25]);
            18'h00020: rmux = cycles;
            18'h00024: rmux = ID;
            default:   rmux = 32'd0;
        endcase
    end
    always @(posedge clk) begin
        if (rst) begin
            s_axi_arready <= 0; s_axi_rvalid <= 0;
        end else if (s_axi_arready) begin
            s_axi_arready <= 0; s_axi_rvalid <= 1; s_axi_rdata <= rmux;
        end else if (s_axi_rvalid) begin
            if (s_axi_rready) s_axi_rvalid <= 0;
        end else if (s_axi_arvalid) begin
            s_axi_arready <= 1;
        end
    end

    lenet_core #(.LANES(LANES)) u_core (.clk(clk), .rst(rst), .ld_we(ld_we), .ld_sel(ld_sel), .ld_addr(ld_addr),
        .ld_data(ld_data), .start(start), .busy(core_busy), .done(core_done),
        .pred(core_pred), .logits(core_logits));
endmodule
