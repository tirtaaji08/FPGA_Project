// FSM + generator alamat. Urutan loop: layer > pass > oy > ox > sub(2x2) > ky > k
module sequencer #(parameter LANES = 30, parameter DRAIN = 48) (
    input  wire        clk, rst,
    input  wire        start,
    output wire        busy,
    output reg         done,
    output reg  [2:0]  layer,
    output wire        issue,      // alamat valid pada clock ini
    output wire        win_first,  // suku pertama window
    output wire        win_last,   // suku terakhir window
    output reg  [12:0] raddr,      // alamat feature map
    output reg  [12:0] waddr,      // alamat bobot (sama untuk semua lane)
    output wire [8:0]  tag_paddr,  // indeks parameter lane 0 pada pass ini
    output wire [5:0]  tag_nlane,  // jumlah lane yang dipakai pass ini
    output wire        tag_sub_first,
    output wire        tag_emit,
    output wire [12:0] tag_oaddr
);
    localparam S_IDLE = 2'd0, S_RUN = 2'd1, S_DRAIN = 2'd2;

    wire       pool;
    wire [3:0] passes, oh, ow;
    wire [6:0] cout;
    wire [8:0] rl, ic, ls, r;
    wire [2:0] kh;
    wire [9:0] xstep, ystep;
    layer_cfg #(.LANES(LANES)) u_cfg (.layer(layer), .pool(pool), .passes(passes), .cout(cout), .oh(oh), .ow(ow),
                     .rl(rl), .kh(kh), .ic(ic), .ls(ls), .xstep(xstep), .ystep(ystep), .r(r));

    reg [1:0]  state, sub;
    reg [3:0]  p, ox, oy;
    reg [2:0]  ky;
    reg [8:0]  k, pbase;
    reg [12:0] line_base, pos_base, row_base, w_start, out_pos;
    reg [6:0]  ch_base;
    reg [5:0]  dcnt;

    wire end_line = (k == rl - 1);
    wire end_win  = end_line && (ky == kh - 1);
    wire end_sub  = !pool || (sub == 2'd3);
    wire end_x    = (ox == ow - 1);
    wire end_y    = (oy == oh - 1);
    wire end_pass = (p == passes - 1);

    // offset window 2x2 untuk pooling: (0,0) (0,1) (1,0) (1,1)
    wire [1:0]  sub_n   = sub + 2'd1;
    wire [12:0] sub_off = (sub_n[0] ? ic : 9'd0) + (sub_n[1] ? ls : 9'd0);

    assign busy          = (state != S_IDLE);
    assign issue         = (state == S_RUN);
    assign win_first     = (k == 0) && (ky == 0);
    assign win_last      = end_win;
    assign tag_paddr     = pbase;
    assign tag_nlane     = end_pass ? (cout - ch_base) : LANES;
    assign tag_sub_first = !pool || (sub == 2'd0);
    assign tag_emit      = end_sub;
    assign tag_oaddr     = out_pos + ch_base;

    // mulai window baru pada alamat input a, bobot diulang dari w_start
    `define NEW_WINDOW(a) begin line_base <= (a); raddr <= (a); waddr <= w_start; end

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            state <= S_IDLE; layer <= 0;
        end else case (state)
        S_IDLE: if (start) begin
            state <= S_RUN; layer <= 0;
            {p, ox, oy, sub, ky, k} <= 0;
            {line_base, pos_base, row_base, raddr, waddr, w_start, out_pos} <= 0;
            ch_base <= 0; pbase <= 0;
        end
        S_RUN: begin
            if (!end_line) begin
                k <= k + 1; raddr <= raddr + 1; waddr <= waddr + 1;
            end else if (!end_win) begin
                k <= 0; ky <= ky + 1;
                line_base <= line_base + ls; raddr <= line_base + ls; waddr <= waddr + 1;
            end else begin
                k <= 0; ky <= 0;
                if (!end_sub) begin
                    sub <= sub_n; `NEW_WINDOW(pos_base + sub_off)
                end else begin
                    sub <= 0;
                    if (!end_x) begin
                        ox <= ox + 1; out_pos <= out_pos + cout;
                        pos_base <= pos_base + xstep; `NEW_WINDOW(pos_base + xstep)
                    end else if (!end_y) begin
                        ox <= 0; oy <= oy + 1; out_pos <= out_pos + cout;
                        row_base <= row_base + ystep; pos_base <= row_base + ystep;
                        `NEW_WINDOW(row_base + ystep)
                    end else begin
                        // pass selesai: bobot & parameter pass berikutnya berurutan di memori
                        ox <= 0; oy <= 0; out_pos <= 0;
                        row_base <= 0; pos_base <= 0; line_base <= 0; raddr <= 0;
                        w_start <= w_start + r; waddr <= w_start + r;
                        pbase <= pbase + LANES;
                        if (!end_pass) begin
                            p <= p + 1; ch_base <= ch_base + LANES;
                        end else begin
                            state <= S_DRAIN; dcnt <= DRAIN - 1;
                        end
                    end
                end
            end
        end
        S_DRAIN: begin           // tunggu pipeline kosong sebelum ganti layer
            if (dcnt != 0) dcnt <= dcnt - 1;
            else if (layer == 3'd4) begin state <= S_IDLE; done <= 1'b1; end
            else begin layer <= layer + 1; p <= 0; ch_base <= 0; state <= S_RUN; end
        end
        default: state <= S_IDLE;
        endcase
    end
    `undef NEW_WINDOW
endmodule
