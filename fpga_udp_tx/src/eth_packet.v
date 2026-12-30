`timescale 1ns / 1ps

module eth_packet #(
    parameter [47:0]  SRC_MAC         = 48'h00_0A_35_01_02_03, // Random Xilinx OUI change later.
    parameter [31:0]  SRC_IP          = 32'hC0_A8_01_0A, // 192.168.1.10
    parameter [15:0]  SRC_PORT        = 16'd5000,
    parameter [15:0]  DST_PORT        = 16'd5000,
    parameter integer MAX_WORDS       = 320, // 367 max
    parameter integer LOG2_SLOTS      = 2,
    parameter integer SAFE_LIVE_RECFG = 1, // Set 0 (-80 FFs) if DST_IP/MAC are only written while idle.
    parameter integer ENABLE_UDP_CSUM = 0  // Set 0 to send 16'h0000 UDP checksum (RFC 768) and strip UDP csum logic, Helps if u want a small footprint.
)(
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:m_axis_txc:m_axis_txd, ASSOCIATED_RESET aresetn" *)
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

    input  wire [31:0] data_in,
    input  wire        data_valid,
    output wire        data_ready,
    input  wire        data_last,

    output wire [31:0] m_axis_txc_tdata,
    output wire [3:0]  m_axis_txc_tkeep,
    output wire        m_axis_txc_tvalid,
    output wire        m_axis_txc_tlast,
    input  wire        m_axis_txc_tready,

    output reg  [31:0] m_axis_txd_tdata,
    output wire [3:0]  m_axis_txd_tkeep,
    output reg         m_axis_txd_tvalid,
    output reg         m_axis_txd_tlast,
    input  wire        m_axis_txd_tready
);

    localparam integer SLOT_WORD_BITS   = (MAX_WORDS <= 16)  ? 4 :
                                          (MAX_WORDS <= 32)  ? 5 :
                                          (MAX_WORDS <= 64)  ? 6 :
                                          (MAX_WORDS <= 128) ? 7 :
                                          (MAX_WORDS <= 256) ? 8 : 9;
    localparam integer SLOT_WORD_STRIDE = (1 << SLOT_WORD_BITS);
    localparam integer RING_SLOT_COUNT  = (1 << LOG2_SLOTS);
    localparam integer PKT_BUF_DEPTH    = RING_SLOT_COUNT * SLOT_WORD_STRIDE;
    localparam [SLOT_WORD_BITS-1:0] LAST_MTU_WORD_IDX = MAX_WORDS - 1;

    localparam [2:0] REG_IDX_CTRL         = 3'd0,
                     REG_IDX_DST_IP       = 3'd1,
                     REG_IDX_DST_MAC_LO   = 3'd2,
                     REG_IDX_DST_MAC_HI   = 3'd3,
                     REG_IDX_STALL_CYCLES = 3'd4,
                     REG_IDX_TX_PKT_CNT   = 3'd5;

    localparam [15:0] ETHERTYPE_IPV4     = 16'h0800;
    localparam [15:0] IPV4_VER_IHL_DSCP  = 16'h4500;
    localparam [15:0] IPV4_FLAGS_FRAG_DF = 16'h4000;
    localparam [15:0] IPV4_TTL_PROTO_UDP = 16'h4011;
    localparam [15:0] UDP_PROTO_WORD     = 16'h0011;
    localparam [31:0] TXC_FLAG_NORMAL    = 32'hA000_0000;

    localparam [19:0] IPV4_CSUM_CONST_SUM   = {4'd0, IPV4_VER_IHL_DSCP}
                                            + {4'd0, IPV4_FLAGS_FRAG_DF}
                                            + {4'd0, IPV4_TTL_PROTO_UDP}
                                            + {4'd0, SRC_IP[31:16]}
                                            + {4'd0, SRC_IP[15:0]};
    localparam [16:0] IPV4_CSUM_CONST_FOLD1 = IPV4_CSUM_CONST_SUM[15:0]   + {12'd0, IPV4_CSUM_CONST_SUM[19:16]};
    localparam [15:0] IPV4_CSUM_CONST_BASE  = IPV4_CSUM_CONST_FOLD1[15:0] + {15'd0, IPV4_CSUM_CONST_FOLD1[16]};

    localparam [19:0] UDP_CSUM_CONST_SUM    = {4'd0, SRC_IP[31:16]}
                                            + {4'd0, SRC_IP[15:0]}
                                            + {4'd0, UDP_PROTO_WORD}
                                            + {4'd0, SRC_PORT}
                                            + {4'd0, DST_PORT};
    localparam [16:0] UDP_CSUM_CONST_FOLD1  = UDP_CSUM_CONST_SUM[15:0]    + {12'd0, UDP_CSUM_CONST_SUM[19:16]};
    localparam [15:0] UDP_CSUM_CONST_BASE   = UDP_CSUM_CONST_FOLD1[15:0]  + {15'd0, UDP_CSUM_CONST_FOLD1[16]};

    localparam [1:0] TX_STATE_IDLE    = 2'd0,
                     TX_STATE_TXC     = 2'd1,
                     TX_STATE_HEADER  = 2'd2,
                     TX_STATE_PAYLOAD = 2'd3;

    function [15:0] to_net_u16;
        input [15:0] host_val;
        begin
            to_net_u16 = {host_val[7:0], host_val[15:8]};
        end
    endfunction

    reg        reg_enable;
    reg [31:0] reg_dst_ip;
    reg [31:0] reg_dst_mac_lo;
    reg [15:0] reg_dst_mac_hi;
    reg [31:0] stall_cycles;
    reg [31:0] tx_pkt_cnt;

    wire [15:0] pkt_seq_num = tx_pkt_cnt[15:0];

    reg        axi_aw_captured;
    reg        axi_w_captured;
    reg [2:0]  axi_aw_reg_idx;
    reg [31:0] axi_w_data_captured;
    reg [3:0]  axi_w_strb_captured;

    reg  [LOG2_SLOTS:0]   rx_slot_ptr;
    reg  [LOG2_SLOTS:0]   tx_slot_ptr;
    wire [LOG2_SLOTS-1:0] rx_slot_idx = rx_slot_ptr[LOG2_SLOTS-1:0];
    wire [LOG2_SLOTS-1:0] tx_slot_idx = tx_slot_ptr[LOG2_SLOTS-1:0];

    wire ring_empty = (rx_slot_ptr == tx_slot_ptr);
    wire ring_full  = (rx_slot_ptr[LOG2_SLOTS] != tx_slot_ptr[LOG2_SLOTS]) &&
                      (rx_slot_idx == tx_slot_idx);

    reg [1:0] tx_state;

    reg [SLOT_WORD_BITS-1:0] slot_last_word_idx [0:RING_SLOT_COUNT-1];
    reg [SLOT_WORD_BITS-1:0] rx_word_idx;
    reg [SLOT_WORD_BITS-1:0] tx_word_idx;
    reg [3:0]                tx_beat_idx;
    reg                      is_last_payload_word;
    reg [15:0]               ipv4_csum_acc;

    wire dst_configured    = (reg_dst_ip != 32'd0) && ({reg_dst_mac_hi, reg_dst_mac_lo} != 48'd0);
    wire rx_active         = reg_enable && dst_configured;
    wire tx_busy           = !ring_empty || (tx_state != TX_STATE_IDLE) || m_axis_txd_tvalid;

    wire txd_can_advance   = !m_axis_txd_tvalid || m_axis_txd_tready;
    wire start_next_packet = (tx_state == TX_STATE_IDLE) && !ring_empty && txd_can_advance;

    // Optimizing it away wont solve much unless ur VERY short on space.
    wire [31:0] active_dst_ip;
    wire [47:0] active_dst_mac;
    generate
        if (SAFE_LIVE_RECFG != 0) begin : gen_dst_snapshot
            reg [31:0] latched_dst_ip;
            reg [47:0] latched_dst_mac;
            always @(posedge aclk) begin
                if (start_next_packet) begin
                    latched_dst_ip  <= reg_dst_ip;
                    latched_dst_mac <= {reg_dst_mac_hi, reg_dst_mac_lo};
                end
            end
            assign active_dst_ip  = latched_dst_ip;
            assign active_dst_mac = latched_dst_mac;
        end else begin : gen_dst_direct
            assign active_dst_ip  = reg_dst_ip;
            assign active_dst_mac = {reg_dst_mac_hi, reg_dst_mac_lo};
        end
    endgenerate

    assign s_axi_awready = ~axi_aw_captured & ~s_axi_bvalid;
    assign s_axi_wready  = ~axi_w_captured  & ~s_axi_bvalid;
    assign s_axi_bresp   = 2'b00;
    assign s_axi_arready = ~s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;

    always @(posedge aclk) begin
        if (!aresetn) begin
            reg_enable      <= 1'b0;
            reg_dst_ip      <= 32'd0;
            reg_dst_mac_lo  <= 32'd0;
            reg_dst_mac_hi  <= 16'd0;
            axi_aw_captured <= 1'b0;
            axi_w_captured  <= 1'b0;
            s_axi_bvalid    <= 1'b0;
            s_axi_rvalid    <= 1'b0;
        end else begin
            if (s_axi_awvalid && s_axi_awready)
                axi_aw_captured <= 1'b1;
            if (s_axi_wvalid && s_axi_wready)
                axi_w_captured <= 1'b1;

            if (axi_aw_captured && axi_w_captured && !s_axi_bvalid) begin
                case (axi_aw_reg_idx)
                    REG_IDX_CTRL: begin
                        if (axi_w_strb_captured[0])
                            reg_enable <= axi_w_data_captured[0] && dst_configured;
                    end
                    REG_IDX_DST_IP: begin
                        if (axi_w_strb_captured[0]) reg_dst_ip[7:0]   <= axi_w_data_captured[7:0];
                        if (axi_w_strb_captured[1]) reg_dst_ip[15:8]  <= axi_w_data_captured[15:8];
                        if (axi_w_strb_captured[2]) reg_dst_ip[23:16] <= axi_w_data_captured[23:16];
                        if (axi_w_strb_captured[3]) reg_dst_ip[31:24] <= axi_w_data_captured[31:24];
                    end
                    REG_IDX_DST_MAC_LO: begin
                        if (axi_w_strb_captured[0]) reg_dst_mac_lo[7:0]   <= axi_w_data_captured[7:0];
                        if (axi_w_strb_captured[1]) reg_dst_mac_lo[15:8]  <= axi_w_data_captured[15:8];
                        if (axi_w_strb_captured[2]) reg_dst_mac_lo[23:16] <= axi_w_data_captured[23:16];
                        if (axi_w_strb_captured[3]) reg_dst_mac_lo[31:24] <= axi_w_data_captured[31:24];
                    end
                    REG_IDX_DST_MAC_HI: begin
                        if (axi_w_strb_captured[0]) reg_dst_mac_hi[7:0]  <= axi_w_data_captured[7:0];
                        if (axi_w_strb_captured[1]) reg_dst_mac_hi[15:8] <= axi_w_data_captured[15:8];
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

    wire rx_reached_max_words = (rx_word_idx == LAST_MTU_WORD_IDX);
    wire commit_rx_packet     = data_last || rx_reached_max_words;

    (* ram_style = "block" *)
    reg [31:0] packet_bram [0:PKT_BUF_DEPTH-1];
    reg [31:0] bram_rd_word;

    assign data_ready = rx_active && !ring_full;

    wire rx_accept_word = data_valid && data_ready;
    wire bram_rd_en     = txd_can_advance && (
        ((tx_state == TX_STATE_HEADER)  && (tx_beat_idx == 4'd10)) ||
        ((tx_state == TX_STATE_PAYLOAD) && !is_last_payload_word)
    );

    wire [LOG2_SLOTS+SLOT_WORD_BITS-1:0] bram_wr_addr = {rx_slot_idx, rx_word_idx};
    wire [LOG2_SLOTS+SLOT_WORD_BITS-1:0] bram_rd_addr = {tx_slot_idx, tx_word_idx};

    always @(posedge aclk) begin
        if (rx_accept_word)
            packet_bram[bram_wr_addr] <= data_in;
        if (bram_rd_en)
            bram_rd_word <= packet_bram[bram_rd_addr];
    end

    always @(posedge aclk) begin
        if (!aresetn) begin
            rx_slot_ptr  <= {(LOG2_SLOTS+1){1'b0}};
            rx_word_idx  <= {SLOT_WORD_BITS{1'b0}};
            stall_cycles <= 32'd0;
        end else begin
            if (rx_active && data_valid && ring_full)
                stall_cycles <= stall_cycles + 32'd1;

            if (rx_accept_word) begin
                if (commit_rx_packet) begin
                    slot_last_word_idx[rx_slot_idx] <= rx_word_idx;
                    rx_slot_ptr                     <= rx_slot_ptr + 1'b1;
                    rx_word_idx                     <= {SLOT_WORD_BITS{1'b0}};
                end else begin
                    rx_word_idx <= rx_word_idx + {{(SLOT_WORD_BITS-1){1'b0}}, 1'b1};
                end
            end
        end
    end

    wire [SLOT_WORD_BITS-1:0] tx_last_word_idx     = slot_last_word_idx[tx_slot_idx];
    wire [8:0]                udp_len_quads        = tx_last_word_idx + 9'd3;
    wire [8:0]                ipv4_len_quads       = tx_last_word_idx + 9'd8;
    wire [15:0]               udp_len_bytes        = {5'd0, udp_len_quads,  2'b10};
    wire [15:0]               ipv4_total_len_bytes = {5'd0, ipv4_len_quads, 2'b10};

    wire [15:0] ipv4_csum_term =
        (tx_beat_idx[1:0] == 2'd0) ? ipv4_total_len_bytes :
        (tx_beat_idx[1:0] == 2'd1) ? pkt_seq_num :
        (tx_beat_idx[1:0] == 2'd2) ? active_dst_ip[31:16] :
                                     active_dst_ip[15:0];
    wire [16:0] ipv4_csum_sum17  = {1'b0, ipv4_csum_acc} + {1'b0, ipv4_csum_term};
    wire [15:0] ipv4_csum_folded = ipv4_csum_sum17[15:0] + {15'd0, ipv4_csum_sum17[16]};

    wire [15:0] udp_hdr_csum;
    generate
        if (ENABLE_UDP_CSUM != 0) begin : gen_udp_csum
            reg [15:0] slot_payload_csum [0:RING_SLOT_COUNT-1];
            reg [15:0] rx_payload_csum_acc;
            reg [15:0] udp_csum_acc;

            wire [17:0] rx_csum_sum18  = {2'd0, rx_payload_csum_acc}
                                       + {2'd0, to_net_u16(data_in[15:0])}
                                       + {2'd0, to_net_u16(data_in[31:16])};
            wire [16:0] rx_csum_fold1  = {1'b0, rx_csum_sum18[15:0]} + {15'd0, rx_csum_sum18[17:16]};
            wire [15:0] rx_csum_folded = rx_csum_fold1[15:0]         + {15'd0, rx_csum_fold1[16]};

            always @(posedge aclk) begin
                if (!aresetn) begin
                    rx_payload_csum_acc <= 16'd0;
                end else if (rx_accept_word) begin
                    if (commit_rx_packet) begin
                        slot_payload_csum[rx_slot_idx] <= rx_csum_folded;
                        rx_payload_csum_acc            <= 16'd0;
                    end else begin
                        rx_payload_csum_acc <= rx_csum_folded;
                    end
                end
            end

            wire [15:0] udp_len_times_2 = {udp_len_bytes[14:0], 1'b0};
            wire [15:0] udp_csum_term =
                (tx_beat_idx == 4'd0) ? udp_len_times_2 :
                (tx_beat_idx == 4'd1) ? pkt_seq_num :
                (tx_beat_idx == 4'd2) ? active_dst_ip[31:16] :
                (tx_beat_idx == 4'd3) ? active_dst_ip[15:0] :
                                        slot_payload_csum[tx_slot_idx];
            wire [16:0] udp_csum_sum17  = {1'b0, udp_csum_acc} + {1'b0, udp_csum_term};
            wire [15:0] udp_csum_folded = udp_csum_sum17[15:0] + {15'd0, udp_csum_sum17[16]};

            always @(posedge aclk) begin
                if (start_next_packet)
                    udp_csum_acc <= UDP_CSUM_CONST_BASE;
                else if ((tx_state == TX_STATE_TXC) && m_axis_txc_tready && (tx_beat_idx != 4'd5))
                    udp_csum_acc <= udp_csum_folded;
            end

            assign udp_hdr_csum = (&udp_csum_acc) ? 16'hFFFF : ~udp_csum_acc;
        end else begin : gen_no_udp_csum
            assign udp_hdr_csum = 16'h0000;
        end
    endgenerate

    reg [31:0] tx_header_word;
    always @(*) begin
        case (tx_beat_idx)
            4'd0:    tx_header_word = {to_net_u16(active_dst_mac[31:16]), to_net_u16(active_dst_mac[47:32])};
            4'd1:    tx_header_word = {to_net_u16(SRC_MAC[47:32]),        to_net_u16(active_dst_mac[15:0])};
            4'd2:    tx_header_word = {to_net_u16(SRC_MAC[15:0]),         to_net_u16(SRC_MAC[31:16])};
            4'd3:    tx_header_word = {to_net_u16(IPV4_VER_IHL_DSCP),     to_net_u16(ETHERTYPE_IPV4)};
            4'd4:    tx_header_word = {to_net_u16(pkt_seq_num),           to_net_u16(ipv4_total_len_bytes)};
            4'd5:    tx_header_word = {to_net_u16(IPV4_TTL_PROTO_UDP),    to_net_u16(IPV4_FLAGS_FRAG_DF)};
            4'd6:    tx_header_word = {to_net_u16(SRC_IP[31:16]),         to_net_u16(~ipv4_csum_acc)};
            4'd7:    tx_header_word = {to_net_u16(active_dst_ip[31:16]),  to_net_u16(SRC_IP[15:0])};
            4'd8:    tx_header_word = {to_net_u16(SRC_PORT),              to_net_u16(active_dst_ip[15:0])};
            4'd9:    tx_header_word = {to_net_u16(udp_len_bytes),         to_net_u16(DST_PORT)};
            default: tx_header_word = {to_net_u16(pkt_seq_num),           to_net_u16(udp_hdr_csum)};
        endcase
    end

    always @(posedge aclk) begin
        if (!aresetn) begin
            tx_state          <= TX_STATE_IDLE;
            tx_slot_ptr       <= {(LOG2_SLOTS+1){1'b0}};
            tx_pkt_cnt        <= 32'd0;
            m_axis_txd_tvalid <= 1'b0;
        end else begin
            case (tx_state)
                TX_STATE_IDLE: begin
                    if (m_axis_txd_tvalid && m_axis_txd_tready)
                        m_axis_txd_tvalid <= 1'b0;

                    if (start_next_packet)
                        tx_state <= TX_STATE_TXC;
                end

                TX_STATE_TXC: begin
                    if (m_axis_txc_tready && (tx_beat_idx == 4'd5))
                        tx_state <= TX_STATE_HEADER;
                end

                TX_STATE_HEADER: begin
                    if (txd_can_advance) begin
                        m_axis_txd_tvalid <= 1'b1;
                        if (tx_beat_idx == 4'd10)
                            tx_state <= TX_STATE_PAYLOAD;
                    end
                end

                TX_STATE_PAYLOAD: begin
                    if (txd_can_advance) begin
                        m_axis_txd_tvalid <= 1'b1;
                        if (is_last_payload_word) begin
                            tx_pkt_cnt  <= tx_pkt_cnt + 32'd1;
                            tx_slot_ptr <= tx_slot_ptr + 1'b1;
                            tx_state    <= TX_STATE_IDLE;
                        end
                    end
                end
            endcase
        end
    end

    always @(posedge aclk) begin
        if (s_axi_awvalid && s_axi_awready)
            axi_aw_reg_idx <= s_axi_awaddr[4:2];

        if (s_axi_wvalid && s_axi_wready) begin
            axi_w_data_captured <= s_axi_wdata;
            axi_w_strb_captured <= s_axi_wstrb;
        end

        if (s_axi_arvalid && s_axi_arready) begin
            case (s_axi_araddr[4:2])
                REG_IDX_CTRL:         s_axi_rdata <= {29'd0, tx_busy, dst_configured, rx_active};
                REG_IDX_DST_IP:       s_axi_rdata <= reg_dst_ip;
                REG_IDX_DST_MAC_LO:   s_axi_rdata <= reg_dst_mac_lo;
                REG_IDX_DST_MAC_HI:   s_axi_rdata <= {16'd0, reg_dst_mac_hi};
                REG_IDX_STALL_CYCLES: s_axi_rdata <= stall_cycles;
                REG_IDX_TX_PKT_CNT:   s_axi_rdata <= tx_pkt_cnt;
                default:              s_axi_rdata <= 32'd0;
            endcase
        end

        if (start_next_packet) begin
            tx_beat_idx   <= 4'd0;
            ipv4_csum_acc <= IPV4_CSUM_CONST_BASE;
        end else if (tx_state == TX_STATE_TXC) begin
            if (m_axis_txc_tready) begin
                if (!tx_beat_idx[2])
                    ipv4_csum_acc <= ipv4_csum_folded;

                if (tx_beat_idx == 4'd5) begin
                    tx_beat_idx <= 4'd0;
                    tx_word_idx <= {SLOT_WORD_BITS{1'b0}};
                end else begin
                    tx_beat_idx <= tx_beat_idx + 4'd1;
                end
            end
        end else if ((tx_state == TX_STATE_HEADER) && txd_can_advance) begin
            m_axis_txd_tdata <= tx_header_word;
            m_axis_txd_tlast <= 1'b0;

            if (tx_beat_idx == 4'd10) begin
                tx_word_idx          <= {{(SLOT_WORD_BITS-1){1'b0}}, 1'b1};
                is_last_payload_word <= (tx_last_word_idx == {SLOT_WORD_BITS{1'b0}});
            end else begin
                tx_beat_idx <= tx_beat_idx + 4'd1;
            end
        end else if ((tx_state == TX_STATE_PAYLOAD) && txd_can_advance) begin
            m_axis_txd_tdata <= bram_rd_word;
            m_axis_txd_tlast <= is_last_payload_word;

            if (!is_last_payload_word) begin
                is_last_payload_word <= (tx_word_idx == tx_last_word_idx);
                tx_word_idx          <= tx_word_idx + {{(SLOT_WORD_BITS-1){1'b0}}, 1'b1};
            end
        end
    end

    assign m_axis_txc_tkeep  = 4'hF;
    assign m_axis_txc_tvalid = (tx_state == TX_STATE_TXC);
    assign m_axis_txc_tlast  = (tx_state == TX_STATE_TXC) && (tx_beat_idx == 4'd5);
    assign m_axis_txc_tdata  = (tx_beat_idx == 4'd0) ? TXC_FLAG_NORMAL : 32'h0000_0000;

    assign m_axis_txd_tkeep  = 4'hF;

endmodule