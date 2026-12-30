`timescale 1ns / 1ps

module eth_rx_packet #(
    parameter [47:0]  LOCAL_MAC       = 48'h00_0A_35_01_02_03, // Must match TX DST_MAC
    parameter [31:0]  LOCAL_IP        = 32'hC0_A8_01_0A,       // 192.168.1.10 (Must match TX DST_IP)
    parameter [15:0]  LOCAL_PORT      = 16'd5000,             // Must match TX DST_PORT
    parameter [15:0]  SRC_PORT        = 16'd5000,             // Expected sender UDP port (used if CHECK_SRC_PORT=1)
    parameter integer CHECK_DST_MAC   = 1,                    // Set 0 if MAC already filters unicast
    parameter integer CHECK_DST_IP    = 1,                    // Set 0 to skip IPv4 destination IP check
    parameter integer CHECK_SRC_PORT  = 0,                    // Set 1 to enforce UDP source port == SRC_PORT
    parameter integer CHECK_IPV4_CSUM = 1,                    // Set 0 (-16 FFs) to skip IPv4 header checksum check
    parameter integer SAFE_LIVE_RECFG = 1                     // Set 0 (-32 FFs) if SRC_IP_FILTER is only written while idle
)(
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:s_axis_rxs:s_axis_rxd, ASSOCIATED_RESET aresetn" *)
    input  wire        aclk,

    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 aresetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        aresetn,

    input  wire [5:0]  s_axi_awaddr,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,

    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,

    output wire [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,

    input  wire [5:0]  s_axi_araddr,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,

    output reg  [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready,

    input  wire [31:0] s_axis_rxs_tdata,
    input  wire [3:0]  s_axis_rxs_tkeep,
    input  wire        s_axis_rxs_tvalid,
    input  wire        s_axis_rxs_tlast,
    output wire        s_axis_rxs_tready,

    input  wire [31:0] s_axis_rxd_tdata,
    input  wire [3:0]  s_axis_rxd_tkeep,
    input  wire        s_axis_rxd_tvalid,
    input  wire        s_axis_rxd_tlast,
    output wire        s_axis_rxd_tready,

    output reg  [31:0] data_out,
    output reg         data_valid,
    input  wire        data_ready,
    output reg         data_last
);

    localparam [2:0] REG_IDX_CTRL          = 3'd0,
                     REG_IDX_SRC_IP_FILTER = 3'd1,
                     REG_IDX_RX_PKT_CNT    = 3'd2,
                     REG_IDX_DROP_PKT_CNT  = 3'd3,
                     REG_IDX_STALL_CYCLES  = 3'd4,
                     REG_IDX_SEQ_ERR_CNT   = 3'd5,
                     REG_IDX_LAST_SEQ_NUM  = 3'd6;

    localparam [15:0] ETHERTYPE_IPV4       = 16'h0800;
    localparam [7:0]  IPV4_VER_IHL         = 8'h45;
    localparam [7:0]  IPV4_PROTO_UDP       = 8'h11;

    localparam [1:0] RX_STATE_HEADER       = 2'd0,
                     RX_STATE_PAYLOAD      = 2'd1,
                     RX_STATE_DRAIN_PAD    = 2'd2,
                     RX_STATE_DROP         = 2'd3;

    function [15:0] to_host_u16;
        input [15:0] net_val;
        begin
            to_host_u16 = {net_val[7:0], net_val[15:8]};
        end
    endfunction

    // AXI-Lite control & status registers
    reg        reg_enable;
    reg [31:0] reg_src_ip_filter;
    reg [31:0] rx_pkt_cnt;
    reg [31:0] drop_pkt_cnt;
    reg [31:0] stall_cycles;
    reg [31:0] seq_err_cnt;
    reg [15:0] last_seq_num;
    reg [15:0] expected_seq_num;
    reg        seq_initialized;

    reg        axi_aw_captured;
    reg        axi_w_captured;
    reg [2:0]  axi_aw_reg_idx;
    reg [31:0] axi_w_data_captured;
    reg [3:0]  axi_w_strb_captured;

    // RX datapath state
    reg [1:0]  rx_state;
    reg [3:0]  rx_beat_idx;
    reg [15:0] latched_ipv4_len;
    reg [13:0] payload_words_rem;

    wire [15:0] rx_lo16 = to_host_u16(s_axis_rxd_tdata[15:0]);
    wire [15:0] rx_hi16 = to_host_u16(s_axis_rxd_tdata[31:16]);

    wire out_can_advance   = !data_valid || data_ready;
    wire rx_busy           = (rx_state != RX_STATE_HEADER) || (rx_beat_idx != 4'd0) || data_valid;
    wire src_ip_filter_en  = (reg_src_ip_filter != 32'd0);

    // Always drain RX status stream (0 LUTs / 0 FFs) so Xilinx AXI Ethernet never stalls
    assign s_axis_rxs_tready = 1'b1;

    // Accept header, padding, and dropped frames at full line rate; backpressure only on payload
    assign s_axis_rxd_tready = (rx_state == RX_STATE_PAYLOAD) ? out_can_advance : 1'b1;

    wire rxd_accept        = s_axis_rxd_tvalid && s_axis_rxd_tready;
    wire start_of_frame    = (rx_state == RX_STATE_HEADER) && (rx_beat_idx == 4'd0) && rxd_accept;

    // Optional live-reconfiguration snapshot for source IP filter
    wire [31:0] active_src_ip_filter;
    generate
        if (SAFE_LIVE_RECFG != 0) begin : gen_filter_snapshot
            reg [31:0] latched_src_ip_filter;
            always @(posedge aclk) begin
                if (start_of_frame)
                    latched_src_ip_filter <= reg_src_ip_filter;
            end
            assign active_src_ip_filter = latched_src_ip_filter;
        end else begin : gen_filter_direct
            assign active_src_ip_filter = reg_src_ip_filter;
        end
    endgenerate
    wire active_src_ip_check = (active_src_ip_filter != 32'd0);

    // Optional on-the-fly IPv4 header checksum verification (beats 3..8, checked on beat 9)
    wire ipv4_csum_ok;
    generate
        if (CHECK_IPV4_CSUM != 0) begin : gen_ipv4_csum
            reg [15:0] ipv4_csum_acc;

            wire [15:0] csum_term_a = rx_lo16;
            wire [15:0] csum_term_b = (rx_beat_idx == 4'd8) ? 16'd0 : rx_hi16;
            wire [17:0] csum_sum18  = {2'd0, ipv4_csum_acc} + {2'd0, csum_term_a} + {2'd0, csum_term_b};
            wire [16:0] csum_fold1  = {1'b0, csum_sum18[15:0]} + {15'd0, csum_sum18[17:16]};
            wire [15:0] csum_folded = csum_fold1[15:0] + {15'd0, csum_fold1[16]};

            always @(posedge aclk) begin
                if (rxd_accept && (rx_state == RX_STATE_HEADER)) begin
                    if (rx_beat_idx == 4'd3)
                        ipv4_csum_acc <= rx_hi16;
                    else if ((rx_beat_idx >= 4'd4) && (rx_beat_idx <= 4'd8))
                        ipv4_csum_acc <= csum_folded;
                end
            end

            assign ipv4_csum_ok = (ipv4_csum_acc == 16'hFFFF);
        end else begin : gen_no_ipv4_csum
            assign ipv4_csum_ok = 1'b1;
        end
    endgenerate

    // Per-beat header validation (mirrors eth_packet TX beat layout 0..10)
    wire udp_len_valid = (rx_hi16[1:0] == 2'b10) &&
                         (rx_hi16[15:2] >= 14'd3) &&
                         (({1'b0, rx_hi16} + 17'd20) == {1'b0, latched_ipv4_len});

    reg beat_header_ok;
    always @(*) begin
        case (rx_beat_idx)
            4'd0:    beat_header_ok = reg_enable &&
                                      ((CHECK_DST_MAC == 0) || ({rx_lo16, rx_hi16} == LOCAL_MAC[47:16]));
            4'd1:    beat_header_ok = (CHECK_DST_MAC == 0) || (rx_lo16 == LOCAL_MAC[15:0]);
            4'd2:    beat_header_ok = 1'b1; // SRC_MAC[31:0]
            4'd3:    beat_header_ok = (rx_lo16 == ETHERTYPE_IPV4) && (rx_hi16[15:8] == IPV4_VER_IHL);
            4'd4:    beat_header_ok = 1'b1; // IPv4 Total Len (latched) & ID
            4'd5:    beat_header_ok = (rx_lo16[13:0] == 14'd0) && (rx_hi16[7:0] == IPV4_PROTO_UDP);
            4'd6:    beat_header_ok = !active_src_ip_check || (rx_hi16 == active_src_ip_filter[31:16]);
            4'd7:    beat_header_ok = (!active_src_ip_check || (rx_lo16 == active_src_ip_filter[15:0])) &&
                                      ((CHECK_DST_IP == 0)  || (rx_hi16 == LOCAL_IP[31:16]));
            4'd8:    beat_header_ok = ((CHECK_DST_IP == 0)   || (rx_lo16 == LOCAL_IP[15:0])) &&
                                      ((CHECK_SRC_PORT == 0) || (rx_hi16 == SRC_PORT));
            4'd9:    beat_header_ok = (rx_lo16 == LOCAL_PORT) && udp_len_valid && ipv4_csum_ok;
            4'd10:   beat_header_ok = 1'b1; // UDP checksum & 16-bit pkt_seq_num
            default: beat_header_ok = 1'b0;
        endcase
    end

    wire is_last_expected_word = (payload_words_rem == 14'd0);
    wire payload_ends_now      = is_last_expected_word || s_axis_rxd_tlast;

    // AXI-Lite slave interface
    assign s_axi_awready = ~axi_aw_captured & ~s_axi_bvalid;
    assign s_axi_wready  = ~axi_w_captured  & ~s_axi_bvalid;
    assign s_axi_bresp   = 2'b00;
    assign s_axi_arready = ~s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;

    always @(posedge aclk) begin
        if (!aresetn) begin
            reg_enable        <= 1'b0;
            reg_src_ip_filter <= 32'd0;
            axi_aw_captured   <= 1'b0;
            axi_w_captured    <= 1'b0;
            s_axi_bvalid      <= 1'b0;
            s_axi_rvalid      <= 1'b0;
        end else begin
            if (s_axi_awvalid && s_axi_awready)
                axi_aw_captured <= 1'b1;
            if (s_axi_wvalid && s_axi_wready)
                axi_w_captured <= 1'b1;

            if (axi_aw_captured && axi_w_captured && !s_axi_bvalid) begin
                case (axi_aw_reg_idx)
                    REG_IDX_CTRL: begin
                        if (axi_w_strb_captured[0])
                            reg_enable <= axi_w_data_captured[0];
                    end
                    REG_IDX_SRC_IP_FILTER: begin
                        if (axi_w_strb_captured[0]) reg_src_ip_filter[7:0]   <= axi_w_data_captured[7:0];
                        if (axi_w_strb_captured[1]) reg_src_ip_filter[15:8]  <= axi_w_data_captured[15:8];
                        if (axi_w_strb_captured[2]) reg_src_ip_filter[23:16] <= axi_w_data_captured[23:16];
                        if (axi_w_strb_captured[3]) reg_src_ip_filter[31:24] <= axi_w_data_captured[31:24];
                    end
                    default: ;
                endcase
                s_axi_bvalid    <= 1'b1;
                axi_aw_captured <= 1'b0;
                axi_w_captured  <= 1'b0;
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            if (s_axi_arvalid && s_axi_arready)
                s_axi_rvalid <= 1'b1;
            else if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;
        end
    end

    // Main RX FSM & counters (resettable control path)
    always @(posedge aclk) begin
        if (!aresetn) begin
            rx_state        <= RX_STATE_HEADER;
            rx_beat_idx     <= 4'd0;
            data_valid      <= 1'b0;
            rx_pkt_cnt      <= 32'd0;
            drop_pkt_cnt    <= 32'd0;
            stall_cycles    <= 32'd0;
            seq_err_cnt     <= 32'd0;
            seq_initialized <= 1'b0;
        end else begin
            // Clear sequence tracking when RX is disabled so restart doesn't log a false gap
            if (!reg_enable)
                seq_initialized <= 1'b0;

            // Count downstream backpressure cycles during active payload transfer
            if ((rx_state == RX_STATE_PAYLOAD) && s_axis_rxd_tvalid && !out_can_advance)
                stall_cycles <= stall_cycles + 32'd1;

            // Clear output valid once downstream consumes the beat (overridden below if new beat arrives)
            if (data_valid && data_ready)
                data_valid <= 1'b0;

            if (rxd_accept) begin
                case (rx_state)
                    RX_STATE_HEADER: begin
                        if (s_axis_rxd_tlast) begin
                            // Runt or zero-payload frame ended during header
                            drop_pkt_cnt <= drop_pkt_cnt + 32'd1;
                            rx_beat_idx  <= 4'd0;
                        end else if (!beat_header_ok) begin
                            rx_state    <= RX_STATE_DROP;
                            rx_beat_idx <= 4'd0;
                        end else if (rx_beat_idx == 4'd10) begin
                            // Valid header complete; beat 10 upper 16 bits carry pkt_seq_num
                            if (seq_initialized && (rx_hi16 != expected_seq_num))
                                seq_err_cnt <= seq_err_cnt + 32'd1;
                            seq_initialized <= 1'b1;
                            rx_state        <= RX_STATE_PAYLOAD;
                            rx_beat_idx     <= 4'd0;
                        end else begin
                            rx_beat_idx <= rx_beat_idx + 4'd1;
                        end
                    end

                    RX_STATE_PAYLOAD: begin
                        data_valid <= 1'b1;

                        if (payload_ends_now) begin
                            if (s_axis_rxd_tlast) begin
                                if (is_last_expected_word)
                                    rx_pkt_cnt   <= rx_pkt_cnt + 32'd1;
                                else
                                    drop_pkt_cnt <= drop_pkt_cnt + 32'd1; // Truncated frame
                                rx_state <= RX_STATE_HEADER;
                            end else begin
                                // Payload finished, discard trailing Ethernet min-frame padding
                                rx_state <= RX_STATE_DRAIN_PAD;
                            end
                        end
                    end

                    RX_STATE_DRAIN_PAD: begin
                        if (s_axis_rxd_tlast) begin
                            rx_pkt_cnt <= rx_pkt_cnt + 32'd1;
                            rx_state   <= RX_STATE_HEADER;
                        end
                    end

                    RX_STATE_DROP: begin
                        if (s_axis_rxd_tlast) begin
                            drop_pkt_cnt <= drop_pkt_cnt + 32'd1;
                            rx_state     <= RX_STATE_HEADER;
                        end
                    end
                endcase
            end
        end
    end

    // Non-resettable datapath & AXI-Lite read mux (saves reset routing & FFs)
    always @(posedge aclk) begin
        if (s_axi_awvalid && s_axi_awready)
            axi_aw_reg_idx <= s_axi_awaddr[4:2];

        if (s_axi_wvalid && s_axi_wready) begin
            axi_w_data_captured <= s_axi_wdata;
            axi_w_strb_captured <= s_axi_wstrb;
        end

        if (s_axi_arvalid && s_axi_arready) begin
            case (s_axi_araddr[4:2])
                REG_IDX_CTRL:          s_axi_rdata <= {29'd0, rx_busy, src_ip_filter_en, reg_enable};
                REG_IDX_SRC_IP_FILTER: s_axi_rdata <= reg_src_ip_filter;
                REG_IDX_RX_PKT_CNT:    s_axi_rdata <= rx_pkt_cnt;
                REG_IDX_DROP_PKT_CNT:  s_axi_rdata <= drop_pkt_cnt;
                REG_IDX_STALL_CYCLES:  s_axi_rdata <= stall_cycles;
                REG_IDX_SEQ_ERR_CNT:   s_axi_rdata <= seq_err_cnt;
                REG_IDX_LAST_SEQ_NUM:  s_axi_rdata <= {15'd0, seq_initialized, last_seq_num};
                default:               s_axi_rdata <= 32'd0;
            endcase
        end

        if (rxd_accept) begin
            if (rx_state == RX_STATE_HEADER) begin
                if (rx_beat_idx == 4'd4)
                    latched_ipv4_len <= rx_lo16;

                if (rx_beat_idx == 4'd9)
                    payload_words_rem <= rx_hi16[15:2] - 14'd3;

                if ((rx_beat_idx == 4'd10) && !s_axis_rxd_tlast) begin
                    last_seq_num     <= rx_hi16;
                    expected_seq_num <= rx_hi16 + 16'd1;
                end
            end else if (rx_state == RX_STATE_PAYLOAD) begin
                data_out  <= s_axis_rxd_tdata;
                data_last <= payload_ends_now;

                if (!payload_ends_now)
                    payload_words_rem <= payload_words_rem - 14'd1;
            end
        end
    end

endmodule