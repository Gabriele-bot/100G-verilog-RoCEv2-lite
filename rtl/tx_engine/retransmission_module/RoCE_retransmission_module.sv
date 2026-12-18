`resetall `timescale 1ns / 1ps `default_nettype none


module RoCE_retransmission_module #(
    parameter DATA_WIDTH = 64,
    parameter BUFFER_ADDR_WIDTH = 24,
    parameter BASE_LOC_QPN = 256,
    parameter MAX_QPS = 4,
    parameter MAX_QPS_WIDTH = (MAX_QPS > 1) ? $clog2(MAX_QPS) : 1,
    parameter EN_DCQCN_LOGIC = 1,
    parameter CLOCK_PERIOD = 6.4,
    parameter USE_XILINX_XPM_SDPRAM = 1,
    parameter WR_CMD_FIFO_DEPTH = 8,
    parameter RD_CMD_FIFO_DEPTH = 8,
    parameter WR_AXIS_DATAMOVER_FIFO_DEPTH = 4096,
    parameter RD_AXIS_DATAMOVER_FIFO_DEPTH = 4096,
    parameter OUTPUT_AXI_FIFO_DEPTH = 0,
    parameter CONST_PMTU_4096 = 0
) (
    input wire clk,
    input wire rst,

    input wire flow_ctrl_pause, // halt timeout counter when pause is active
    /*
     * RoCE RX ACKed PSNs
     */
    input  wire         s_roce_rx_aeth_valid,
    output wire         s_roce_rx_aeth_ready,
    input  wire [ 7 :0] s_roce_rx_aeth_syndrome,
    input  wire [ 23:0] s_roce_rx_aeth_psn,
    input  wire [ 23:0] s_roce_rx_aeth_dest_qp,

    /*
     * RoCE RX CNP
     */
    input  wire         s_roce_rx_cnp_valid,
    output wire         s_roce_rx_cnp_ready,
    input  wire [ 23:0] s_roce_rx_cnp_dest_qp,
    /*
     * RoCE TX frame input
     */
    // BTH
    input  wire         s_roce_bth_valid,
    output wire         s_roce_bth_ready,
    input  wire [  7:0] s_roce_bth_op_code,
    input  wire [ 15:0] s_roce_bth_p_key,
    input  wire [ 23:0] s_roce_bth_psn,
    input  wire [ 23:0] s_roce_bth_dest_qp,
    input  wire [ 23:0] s_roce_bth_src_qp,
    input  wire         s_roce_bth_ack_req,
    // RETH
    input  wire         s_roce_reth_valid,
    output wire         s_roce_reth_ready,
    input  wire [ 63:0] s_roce_reth_v_addr,
    input  wire [ 31:0] s_roce_reth_r_key,
    input  wire [ 31:0] s_roce_reth_length,
    // IMMD
    input  wire         s_roce_immdh_valid,
    output wire         s_roce_immdh_ready,
    input  wire [ 31:0] s_roce_immdh_data,
    // udp, ip, eth
    input  wire [ 47:0] s_eth_dest_mac,
    input  wire [ 47:0] s_eth_src_mac,
    input  wire [ 15:0] s_eth_type,
    input  wire [  3:0] s_ip_version,
    input  wire [  3:0] s_ip_ihl,
    input  wire [  5:0] s_ip_dscp,
    input  wire [  1:0] s_ip_ecn,
    input  wire [ 15:0] s_ip_identification,
    input  wire [  2:0] s_ip_flags,
    input  wire [ 12:0] s_ip_fragment_offset,
    input  wire [  7:0] s_ip_ttl,
    input  wire [  7:0] s_ip_protocol,
    input  wire [ 15:0] s_ip_header_checksum,
    input  wire [ 31:0] s_ip_source_ip,
    input  wire [ 31:0] s_ip_dest_ip,
    input  wire [ 15:0] s_udp_source_port,
    input  wire [ 15:0] s_udp_dest_port,
    input  wire [ 15:0] s_udp_length,
    input  wire [ 15:0] s_udp_checksum,
    // payload
    input  wire [DATA_WIDTH   - 1 :0] s_roce_payload_axis_tdata,
    input  wire [DATA_WIDTH/8 - 1 :0] s_roce_payload_axis_tkeep,
    input  wire                       s_roce_payload_axis_tvalid,
    output wire                       s_roce_payload_axis_tready,
    input  wire                       s_roce_payload_axis_tlast,
    input  wire                       s_roce_payload_axis_tuser,
    /*
     * RoCE TX frame output
     */
    // BTH
    output  wire         m_roce_bth_valid,
    input   wire         m_roce_bth_ready,
    output  wire [  7:0] m_roce_bth_op_code,
    output  wire [ 15:0] m_roce_bth_p_key,
    output  wire [ 23:0] m_roce_bth_psn,
    output  wire [ 23:0] m_roce_bth_dest_qp,
    output  wire [ 23:0] m_roce_bth_src_qp,
    output  wire         m_roce_bth_ack_req,
    // RETH
    output  wire         m_roce_reth_valid,
    input   wire         m_roce_reth_ready,
    output  wire [ 63:0] m_roce_reth_v_addr,
    output  wire [ 31:0] m_roce_reth_r_key,
    output  wire [ 31:0] m_roce_reth_length,
    // IMMD
    output  wire         m_roce_immdh_valid,
    input wire           m_roce_immdh_ready,
    output  wire [ 31:0] m_roce_immdh_data,
    // udp, ip, eth
    output  wire [ 47:0] m_eth_dest_mac,
    output  wire [ 47:0] m_eth_src_mac,
    output  wire [ 15:0] m_eth_type,
    output  wire [  3:0] m_ip_version,
    output  wire [  3:0] m_ip_ihl,
    output  wire [  5:0] m_ip_dscp,
    output  wire [  1:0] m_ip_ecn,
    output  wire [ 15:0] m_ip_identification,
    output  wire [  2:0] m_ip_flags,
    output  wire [ 12:0] m_ip_fragment_offset,
    output  wire [  7:0] m_ip_ttl,
    output  wire [  7:0] m_ip_protocol,
    output  wire [ 15:0] m_ip_header_checksum,
    output  wire [ 31:0] m_ip_source_ip,
    output  wire [ 31:0] m_ip_dest_ip,
    output  wire [ 15:0] m_udp_source_port,
    output  wire [ 15:0] m_udp_dest_port,
    output  wire [ 15:0] m_udp_length,
    output  wire [ 15:0] m_udp_checksum,
    // payload
    output  wire [DATA_WIDTH   - 1 :0] m_roce_payload_axis_tdata,
    output  wire [DATA_WIDTH/8 - 1 :0] m_roce_payload_axis_tkeep,
    output  wire                       m_roce_payload_axis_tvalid,
    input   wire                       m_roce_payload_axis_tready,
    output  wire                       m_roce_payload_axis_tlast,
    output  wire                       m_roce_payload_axis_tuser,
    /*
     * AXI master interface to RAM
     */
    output wire [0                :0]   m_axi_awid,
    output wire [BUFFER_ADDR_WIDTH-1:0] m_axi_awaddr,
    output wire [7:0]                   m_axi_awlen,
    output wire [2:0]                   m_axi_awsize,
    output wire [1:0]                   m_axi_awburst,
    output wire                         m_axi_awlock,
    output wire [3:0]                   m_axi_awcache,
    output wire [2:0]                   m_axi_awprot,
    output wire                         m_axi_awvalid,
    input  wire                         m_axi_awready,
    output wire [DATA_WIDTH-1:0]        m_axi_wdata,
    output wire [DATA_WIDTH/8 -1:0]     m_axi_wstrb,
    output wire                         m_axi_wlast,
    output wire                         m_axi_wvalid,
    input  wire                         m_axi_wready,
    input  wire [0:0]                   m_axi_bid,
    input  wire [1:0]                   m_axi_bresp,
    input  wire                         m_axi_bvalid,
    output wire                         m_axi_bready,
    output wire [0               :0]    m_axi_arid,
    output wire [BUFFER_ADDR_WIDTH-1:0] m_axi_araddr,
    output wire [7:0]                   m_axi_arlen,
    output wire [2:0]                   m_axi_arsize,
    output wire [1:0]                   m_axi_arburst,
    output wire                         m_axi_arlock,
    output wire [3:0]                   m_axi_arcache,
    output wire [2:0]                   m_axi_arprot,
    output wire                         m_axi_arvalid,
    input  wire                         m_axi_arready,
    input  wire [0             :0]      m_axi_rid,
    input  wire [DATA_WIDTH  -1:0]      m_axi_rdata,
    input  wire [1:0]                   m_axi_rresp,
    input  wire                         m_axi_rlast,
    input  wire                         m_axi_rvalid,
    output wire                         m_axi_rready,
    // CM signals
    input wire        cm_qp_valid,

    input wire [2 :0] cm_qp_req_type,
    input wire [31:0] cm_qp_dma_transfer_length,
    input wire [23:0] cm_qp_rem_qpn,
    input wire [23:0] cm_qp_loc_qpn,
    input wire [23:0] cm_qp_rem_psn,
    input wire [23:0] cm_qp_loc_psn,
    input wire [31:0] cm_qp_r_key,
    input wire [63:0] cm_qp_rem_addr,
    input wire [31:0] cm_qp_rem_ip_addr,
    input wire        qp_is_immediate,
    input wire        qp_tx_type,

    /*
    Close QP in case failed transfer (e.g. rnr retry count reached, retry count reached, irreversible error)
    */
    output  wire         m_qp_close_valid,
    input   wire         m_qp_close_ready,
    output  wire [23:0]  m_qp_close_loc_qpn,
    output  wire [23:0]  m_qp_close_rem_psn,

    output wire [MAX_QPS-1:0]  stall_qp,
    output wire [MAX_QPS-1:0]  throttle_qp,
    /*
    Configuration
    */
    input wire        cfg_valid,
    input wire [31:0] timeout_period,
    input wire [2 :0] retry_count,
    input wire [2 :0] rnr_retry_count,
    input wire [31:0] loc_ip_addr,
    input wire [2 :0] pmtu,

    // dcqcn
    input wire        dcqcn_en,
    input wire [9:0]  dcqcn_par_g,
    input wire [9:0]  dcqcn_alpha_min,
    input wire [31:0] dcqcn_alpha_upd_time,
    input wire [9:0]  dcqcn_rate_decr_min,
    input wire [10:0] dcqcn_rate_min,
    input wire [31:0] dcqcn_upd_time,
    input wire [31:0] dcqcn_rate_ai_time,
    input wire [31:0] dcqcn_rate_hai_time,
    input wire [9:0]  dcqcn_rate_incr_ai,
    input wire [9:0]  dcqcn_rate_incr_hai,

    /*
    QP Status
    */
    input  wire [23:0]  monitor_qpn,
    output wire [31:0]  n_retransmit_triggers,
    output wire [31:0]  n_rnr_retransmit_triggers,
    output wire [31:0]  n_total_psn_seq_errors,
    output wire [31:0]  n_total_timeout_errors,
    output wire [23:0]  psn_diff // WR - CPL psn difference   
);

    import RoCE_params::*; // Imports RoCE parameters

    localparam AXI_MAX_BURST_LEN_COMP = 4096/(DATA_WIDTH/8);
    localparam AXI_MAX_BURST_LEN = 256 <= AXI_MAX_BURST_LEN_COMP ? 256 : AXI_MAX_BURST_LEN_COMP;
    localparam BURST_SIZE = AXI_MAX_BURST_LEN * 8;

    localparam QP_MEMORY_SIZE = MAX_QPS == 1 ? 2**(BUFFER_ADDR_WIDTH) : 2**(BUFFER_ADDR_WIDTH)/(2**MAX_QPS_WIDTH);

    localparam HEADER_ADDR_WIDTH       = CONST_PMTU_4096 ? BUFFER_ADDR_WIDTH - 12 : BUFFER_ADDR_WIDTH - 8;
    localparam HEADER_RAM_READ_LATENCY = HEADER_ADDR_WIDTH > 11 ? 6 : 4;


    localparam RAM_OP_CODE_OFFSET   = 0;
    localparam RAM_PSN_OFFSET       = RAM_OP_CODE_OFFSET   + 8;
    localparam RAM_VADDR_OFFSET     = RAM_PSN_OFFSET       + 24;
    localparam RAM_RETH_LEN_OFFSET  = RAM_VADDR_OFFSET     + 64;
    localparam RAM_IMMD_DATA_OFFSET = RAM_RETH_LEN_OFFSET  + 32;
    localparam RAM_UDP_LEN_OFFSET   = RAM_IMMD_DATA_OFFSET + 32;
    localparam HDR_DATA_WIDTH       = RAM_UDP_LEN_OFFSET   + 16; // in bits

    // TODO segment HDR ram as well
    //localparam N_HDR_RAM = BUFFER_ADDR_WIDTH > 24 ? 8 : (BUFFER_ADDR_WIDTH > 22 ? 4 : (BUFFER_ADDR_WIDTH > 20 ? 2 : 1)); // needs to be a power of 2

    wire [BUFFER_ADDR_WIDTH-1:0] m_axis_dma_write_desc_addr;
    wire [12:0]                  m_axis_dma_write_desc_len;
    wire                         m_axis_dma_write_desc_valid;
    wire                         m_axis_dma_write_desc_ready;

    wire [BUFFER_ADDR_WIDTH-1:0] m_axis_dma_read_desc_addr;
    wire [12:0]                  m_axis_dma_read_desc_len;
    wire                         m_axis_dma_read_desc_valid;
    wire                         m_axis_dma_read_desc_ready;
    /*
     * DMA Write status
     */
    wire [12:0]                  s_axis_dma_write_desc_status_len;
    wire [3 :0]                  s_axis_dma_write_desc_status_error;
    wire                         s_axis_dma_write_desc_status_valid;
    // DMA write payload
    wire [DATA_WIDTH   - 1 :0] m_dma_write_axis_tdata;
    wire [DATA_WIDTH/8 - 1 :0] m_dma_write_axis_tkeep;
    wire                       m_dma_write_axis_tvalid;
    wire                       m_dma_write_axis_tready;
    wire                       m_dma_write_axis_tlast;
    wire                       m_dma_write_axis_tuser;
    // DMA Read payload
    wire [DATA_WIDTH   - 1 :0] s_dma_read_axis_tdata;
    wire [DATA_WIDTH/8 - 1 :0] s_dma_read_axis_tkeep;
    wire                       s_dma_read_axis_tvalid;
    wire                       s_dma_read_axis_tready;
    wire                       s_dma_read_axis_tlast;
    wire                       s_dma_read_axis_tuser;

    wire hdr_ram_we, hdr_ram_re;
    wire [HEADER_ADDR_WIDTH-1:0] hdr_ram_waddr, hdr_ram_raddr;
    wire [HDR_DATA_WIDTH-1:0] hdr_ram_din, hdr_ram_dout;
    wire hdr_ram_dout_valid;
    reg [HEADER_RAM_READ_LATENCY-1:0] hdr_ram_dout_valid_pipes;

    wire                       m_rd_table_we;
    wire [MAX_QPS_WIDTH-1:0]   m_rd_table_qpn;
    wire [24-1:0]              m_rd_table_psn;

    wire                       s_rd_table_re;
    wire [MAX_QPS_WIDTH-1:0]   s_rd_table_qpn;
    wire [24-1:0]              s_rd_table_psn;

    wire                       m_wr_table_we;
    wire [MAX_QPS_WIDTH-1:0]   m_wr_table_qpn;
    wire [24-1:0]              m_wr_table_psn;

    wire                       m_wr_monitor_table_we;
    wire [MAX_QPS_WIDTH-1:0]   m_wr_monitor_table_qpn;
    wire [24-1:0]              m_wr_monitor_table_psn;

    wire                       s_wr_table_re;
    wire [MAX_QPS_WIDTH-1:0]   s_wr_table_qpn;
    wire [24-1:0]              s_wr_table_psn;

    wire                       m_cpl_table_we;
    wire [MAX_QPS_WIDTH-1:0]   m_cpl_table_qpn;
    wire [24-1:0]              m_cpl_table_psn;

    wire                       s_cpl_table_re;
    wire [MAX_QPS_WIDTH-1:0]   s_cpl_table_qpn;
    wire [24-1:0]              s_cpl_table_psn;

    wire                       m_rd_table_we_rtr;
    wire [MAX_QPS_WIDTH-1:0]   m_rd_table_qpn_rtr;
    wire [24-1:0]              m_rd_table_psn_rtr;

    wire                       m_wr_table_we_rtr;
    wire [MAX_QPS_WIDTH-1:0]   m_wr_table_qpn_rtr;
    wire [24-1:0]              m_wr_table_psn_rtr;

    wire                       m_wr_monitor_table_we_rtr;
    wire [MAX_QPS_WIDTH-1:0]   m_wr_monitor_table_qpn_rtr;
    wire [24-1:0]              m_wr_monitor_table_psn_rtr;

    wire                       m_cpl_table_we_rtr;
    wire [MAX_QPS_WIDTH-1:0]   m_cpl_table_qpn_rtr;
    wire [24-1:0]              m_cpl_table_psn_rtr;

    // read port of duplicate tables
    wire [23:0]                  s_cpl_duplicate_table_psn;
    wire [23:0]                  s_wr_duplicate_table_psn;
    reg  [MAX_QPS_WIDTH-1:0]     round_robin_stall_check;
    reg  [MAX_QPS_WIDTH-1:0]     round_robin_stall_check_slr [1:0];
    reg  [24-1:0]                psn_diff_reg;
    reg  [2**MAX_QPS_WIDTH-1:0]  stall_qp_reg;
    reg  [2**MAX_QPS_WIDTH-1:0]  throttle_qp_reg;

    wire         rtr_wr_qp_close_valid   = (m_qp_close_valid && m_qp_close_ready) | (cm_qp_valid && cm_qp_req_type == REQ_CLOSE_QP);
    wire  [23:0] rtr_wr_qp_close_loc_qpn = (m_qp_close_valid && m_qp_close_ready) ? m_qp_close_loc_qpn : cm_qp_loc_qpn;

    reg                     m_rd_table_we_rst;
    reg [MAX_QPS_WIDTH-1:0] m_rd_table_qpn_rst;
    reg [24-1:0]            m_rd_table_psn_rst;

    reg                     m_wr_table_we_rst;
    reg [MAX_QPS_WIDTH-1:0] m_wr_table_qpn_rst;
    reg [24-1:0]            m_wr_table_psn_rst;

    reg                     m_cpl_table_we_rst;
    reg [MAX_QPS_WIDTH-1:0] m_cpl_table_qpn_rst;
    reg [24-1:0]            m_cpl_table_psn_rst;

    reg flow_ctrl_pause_reg;

    reg [3:0]    memory_steps;
    reg [12:0]   pmtu_val;
    reg [24-1:0] psn_stall_thr_stop; // threshold for qp stall
    reg [24-1:0] psn_stall_thr_release; // threshold for realease after stalling
    reg [24-1:0] psn_throttle_thr;

    reg [2**MAX_QPS_WIDTH -1:0] qp_is_open_reg;

    initial begin
        $info("==================================================");
        $info("  Retransmission module parameters: %m");
        $info("==================================================");
        $info("  DATA_WIDTH                      = %0d bits",  DATA_WIDTH);
        $info("  BUFFER_ADDR_WIDTH               = %0d bits",  BUFFER_ADDR_WIDTH);
        $info("  BASE_LOC_QPN                    = %0d",       BASE_LOC_QPN);
        $info("  MAX_QPS                         = %0d",       MAX_QPS);
        $info("  MAX_QPS_WIDTH                   = %0d bits",  MAX_QPS_WIDTH);
        $info("  QP_MEMORY_SIZE                  = %0d bytes", QP_MEMORY_SIZE);
        $info("  QP_MEMORY_SIZE_PMTU_4096        = %0d pkts",  QP_MEMORY_SIZE/4096);
        $info("  QP_MEMORY_SIZE_PMTU_256         = %0d pkts",  QP_MEMORY_SIZE/256);
        $info("  EN_DCQCN_LOGIC                  = %0d",       EN_DCQCN_LOGIC);
        $info("  CLOCK_PERIOD                    = %0f ns",    CLOCK_PERIOD);
        $info("  CLOCK_FREQ                      = %0f MHz",   1000.0/CLOCK_PERIOD);
        $info("  USE_XILINX_XPM_SDPRAM           = %0d",       USE_XILINX_XPM_SDPRAM);
        $info("  WR_CMD_FIFO_DEPTH               = %0d",       WR_CMD_FIFO_DEPTH);
        $info("  RD_CMD_FIFO_DEPTH               = %0d",       RD_CMD_FIFO_DEPTH);
        $info("  WR_AXIS_DATAMOVER_FIFO_DEPTH    = %0d bytes", WR_AXIS_DATAMOVER_FIFO_DEPTH);
        $info("  RD_AXIS_DATAMOVER_FIFO_DEPTH    = %0d bytes", RD_AXIS_DATAMOVER_FIFO_DEPTH);
        $info("  OUTPUT_AXI_FIFO_DEPTH           = %0d",       OUTPUT_AXI_FIFO_DEPTH);
        $info("  CONST_PMTU_4096                 = %0d",       CONST_PMTU_4096);
        $info("==================================================");
    end


    always @(posedge clk) begin
        memory_steps          <= 4'd8 + pmtu;
        pmtu_val              <= 13'd1 << ( pmtu + 13'd8);
        psn_stall_thr_stop    <= (QP_MEMORY_SIZE >> (4'd8 + pmtu)) - (MAX_QPS+2);
        psn_stall_thr_release <= (psn_stall_thr_stop >> 1) + (psn_stall_thr_stop >> 2); // 3/4 of the stop thr
        psn_throttle_thr      <= ((QP_MEMORY_SIZE >> (4'd8 + pmtu)) >> 1) + ((QP_MEMORY_SIZE >> (4'd8 + pmtu)) >> 2); // 3/4 of the buffer
    end

    //assign  s_roce_rx_bth_ready  = s_roce_rx_aeth_ready;

    // when qp_close reset all table to same psn (24'hff_ffff)
    always @(posedge clk) begin
        if (rst) begin
            m_rd_table_we_rst  <= 1'b0;
            m_rd_table_qpn_rst <= 'd0;
            m_rd_table_psn_rst <= 24'd0;

            m_wr_table_we_rst  <= 1'b0;
            m_wr_table_qpn_rst <= 'd0;
            m_wr_table_psn_rst <= 24'd0;

            m_cpl_table_we_rst  <= 1'b0;
            m_cpl_table_qpn_rst <= 'd0;
            m_cpl_table_psn_rst <= 24'd0;

            flow_ctrl_pause_reg <= 1'b0;

            qp_is_open_reg <= 'd0;
        end else begin
            if (MAX_QPS==1) begin
                if (cm_qp_valid && cm_qp_req_type == REQ_OPEN_QP && ~qp_is_open_reg[0]) begin
                    qp_is_open_reg[0] <= 1'b1;
                end
                if ((m_qp_close_valid && qp_is_open_reg[0]) || (cm_qp_valid && cm_qp_req_type == REQ_CLOSE_QP && qp_is_open_reg[0])) begin
                    qp_is_open_reg[0] <= 1'b0;
                end
            end else begin
                if (cm_qp_valid && cm_qp_req_type == REQ_OPEN_QP && ~qp_is_open_reg[cm_qp_loc_qpn[MAX_QPS_WIDTH-1:0]]) begin
                    qp_is_open_reg[cm_qp_loc_qpn[MAX_QPS_WIDTH-1:0]] <= 1'b1;
                end
                if ((m_qp_close_valid && qp_is_open_reg[m_qp_close_loc_qpn[MAX_QPS_WIDTH-1:0]]) || (cm_qp_valid && cm_qp_req_type == REQ_CLOSE_QP && qp_is_open_reg[cm_qp_loc_qpn[MAX_QPS_WIDTH-1:0]])) begin
                    qp_is_open_reg[cm_qp_loc_qpn[MAX_QPS_WIDTH-1:0]] <= 1'b0;
                end
            end


            if (rtr_wr_qp_close_valid) begin
                m_rd_table_we_rst  <= 1'b1;
                //m_rd_table_qpn_rst <= rtr_wr_qp_close_loc_qpn[MAX_QPS_WIDTH-1:0];
                m_rd_table_qpn_rst <= rtr_wr_qp_close_loc_qpn - BASE_LOC_QPN;
                m_rd_table_psn_rst <= 24'hFF_FFFF;

                m_wr_table_we_rst  <= 1'b1;
                //m_wr_table_qpn_rst <= rtr_wr_qp_close_loc_qpn[MAX_QPS_WIDTH-1:0];
                m_wr_table_qpn_rst <= rtr_wr_qp_close_loc_qpn - BASE_LOC_QPN;
                m_wr_table_psn_rst <= 24'hFF_FFFF;

                m_cpl_table_we_rst  <= 1'b1;
                //m_cpl_table_qpn_rst <= rtr_wr_qp_close_loc_qpn[MAX_QPS_WIDTH-1:0];
                m_cpl_table_qpn_rst <= rtr_wr_qp_close_loc_qpn - BASE_LOC_QPN;
                m_cpl_table_psn_rst <= 24'hFF_FFFF;
            end else if (cm_qp_valid && cm_qp_req_type == REQ_OPEN_QP) begin
                m_rd_table_we_rst  <= 1'b1;
                //m_rd_table_qpn_rst <= cm_qp_loc_qpn[MAX_QPS_WIDTH-1:0];
                m_rd_table_qpn_rst <= cm_qp_loc_qpn - BASE_LOC_QPN;
                m_rd_table_psn_rst <= cm_qp_rem_psn - 24'd1;

                m_wr_table_we_rst  <= 1'b1;
                //m_wr_table_qpn_rst <= cm_qp_loc_qpn[MAX_QPS_WIDTH-1:0];
                m_wr_table_qpn_rst <= cm_qp_loc_qpn - BASE_LOC_QPN;
                m_wr_table_psn_rst <= cm_qp_rem_psn - 24'd1;

                m_cpl_table_we_rst  <= 1'b1;
                //m_cpl_table_qpn_rst <= cm_qp_loc_qpn[MAX_QPS_WIDTH-1:0];
                m_cpl_table_qpn_rst <= cm_qp_loc_qpn - BASE_LOC_QPN;
                m_cpl_table_psn_rst <= cm_qp_rem_psn - 24'd1;
            end else begin
                m_rd_table_we_rst  <= 1'b0;
                m_rd_table_qpn_rst <= 'd0;
                m_rd_table_psn_rst <= 24'd0;

                m_wr_table_we_rst  <= 1'b0;
                m_wr_table_qpn_rst <= 'd0;
                m_wr_table_psn_rst <= 24'd0;

                m_cpl_table_we_rst  <= 1'b0;
                m_cpl_table_qpn_rst <= 'd0;
                m_cpl_table_psn_rst <= 24'd0;
            end

            flow_ctrl_pause_reg <= flow_ctrl_pause;
        end
    end

    assign m_rd_table_we  = m_rd_table_we_rst | m_rd_table_we_rtr;
    assign m_rd_table_qpn = m_rd_table_we_rst ? m_rd_table_qpn_rst : m_rd_table_qpn_rtr;
    assign m_rd_table_psn = m_rd_table_we_rst ? m_rd_table_psn_rst : m_rd_table_psn_rtr;

    assign m_wr_table_we  = m_wr_table_we_rst | m_wr_table_we_rtr;
    assign m_wr_table_qpn = m_wr_table_we_rst ? m_wr_table_qpn_rst : m_wr_table_qpn_rtr;
    assign m_wr_table_psn = m_wr_table_we_rst ? m_wr_table_psn_rst : m_wr_table_psn_rtr;

    assign m_wr_monitor_table_we  = m_wr_table_we_rst | m_wr_monitor_table_we_rtr;
    assign m_wr_monitor_table_qpn = m_wr_table_we_rst ? m_wr_table_qpn_rst : m_wr_monitor_table_qpn_rtr;
    assign m_wr_monitor_table_psn = m_wr_table_we_rst ? m_wr_table_psn_rst : m_wr_monitor_table_psn_rtr;

    RoCE_rtr_write_module #(
        .DATA_WIDTH(DATA_WIDTH),
        .BUFFER_ADDR_WIDTH(BUFFER_ADDR_WIDTH),
        .HEADER_ADDR_WIDTH(HEADER_ADDR_WIDTH),
        .BASE_LOC_QPN(BASE_LOC_QPN),
        .MAX_QPS(MAX_QPS),
        .WR_CMD_FIFO_DEPTH(WR_CMD_FIFO_DEPTH),
        .WR_AXIS_DATAMOVER_FIFO_DEPTH(WR_AXIS_DATAMOVER_FIFO_DEPTH)
    ) RoCE_rtr_write_module_instance (
        .clk(clk),
        .rst(rst),

        .s_roce_bth_valid            (s_roce_bth_valid),
        .s_roce_bth_ready            (s_roce_bth_ready),
        .s_roce_bth_op_code          (s_roce_bth_op_code),
        .s_roce_bth_p_key            (s_roce_bth_p_key),
        .s_roce_bth_psn              (s_roce_bth_psn),
        .s_roce_bth_dest_qp          (s_roce_bth_dest_qp),
        .s_roce_bth_src_qp           (s_roce_bth_src_qp),
        .s_roce_bth_ack_req          (s_roce_bth_ack_req),
        .s_roce_reth_valid           (s_roce_reth_valid),
        .s_roce_reth_ready           (s_roce_reth_ready),
        .s_roce_reth_v_addr          (s_roce_reth_v_addr),
        .s_roce_reth_r_key           (s_roce_reth_r_key),
        .s_roce_reth_length          (s_roce_reth_length),
        .s_roce_immdh_valid          (s_roce_immdh_valid),
        .s_roce_immdh_ready          (s_roce_immdh_ready),
        .s_roce_immdh_data           (s_roce_immdh_data),
        .s_eth_dest_mac              (s_eth_dest_mac),
        .s_eth_src_mac               (s_eth_src_mac),
        .s_eth_type                  (s_eth_type),
        .s_ip_version                (s_ip_version),
        .s_ip_ihl                    (s_ip_ihl),
        .s_ip_dscp                   (s_ip_dscp),
        .s_ip_ecn                    (s_ip_ecn),
        .s_ip_identification         (s_ip_identification),
        .s_ip_flags                  (s_ip_flags),
        .s_ip_fragment_offset        (s_ip_fragment_offset),
        .s_ip_ttl                    (s_ip_ttl),
        .s_ip_protocol               (s_ip_protocol),
        .s_ip_header_checksum        (s_ip_header_checksum),
        .s_ip_source_ip              (s_ip_source_ip),
        .s_ip_dest_ip                (s_ip_dest_ip),
        .s_udp_source_port           (s_udp_source_port),
        .s_udp_dest_port             (s_udp_dest_port),
        .s_udp_length                (s_udp_length),
        .s_udp_checksum              (s_udp_checksum),

        .s_roce_payload_axis_tdata   (s_roce_payload_axis_tdata),
        .s_roce_payload_axis_tkeep   (s_roce_payload_axis_tkeep),
        .s_roce_payload_axis_tvalid  (s_roce_payload_axis_tvalid),
        .s_roce_payload_axis_tready  (s_roce_payload_axis_tready),
        .s_roce_payload_axis_tlast   (s_roce_payload_axis_tlast),
        .s_roce_payload_axis_tuser   (s_roce_payload_axis_tuser),

        .m_axis_dma_write_desc_addr (m_axis_dma_write_desc_addr),
        .m_axis_dma_write_desc_len  (m_axis_dma_write_desc_len),
        .m_axis_dma_write_desc_valid(m_axis_dma_write_desc_valid),
        .m_axis_dma_write_desc_ready(m_axis_dma_write_desc_ready),

        .s_axis_dma_write_desc_status_len  (s_axis_dma_write_desc_status_len),
        .s_axis_dma_write_desc_status_error(s_axis_dma_write_desc_status_error),
        .s_axis_dma_write_desc_status_valid(s_axis_dma_write_desc_status_valid),

        .m_dma_write_axis_tdata (m_dma_write_axis_tdata),
        .m_dma_write_axis_tkeep (m_dma_write_axis_tkeep),
        .m_dma_write_axis_tvalid(m_dma_write_axis_tvalid),
        .m_dma_write_axis_tready(m_dma_write_axis_tready),
        .m_dma_write_axis_tlast (m_dma_write_axis_tlast),
        .m_dma_write_axis_tuser (m_dma_write_axis_tuser),

        .hdr_ram_we        (hdr_ram_we),
        .hdr_ram_addr      (hdr_ram_waddr),
        .hdr_ram_data      (hdr_ram_din),

        .m_wr_table_we  (m_wr_table_we_rtr),
        .m_wr_table_qpn (m_wr_table_qpn_rtr),
        .m_wr_table_psn (m_wr_table_psn_rtr),

        .m_wr_monitor_table_we (m_wr_monitor_table_we_rtr),
        .m_wr_monitor_table_qpn(m_wr_monitor_table_qpn_rtr),
        .m_wr_monitor_table_psn(m_wr_monitor_table_psn_rtr),

        .s_qp_close_valid  (rtr_wr_qp_close_valid),
        .s_qp_close_loc_qpn(rtr_wr_qp_close_loc_qpn),

        .s_qp_open_valid  (cm_qp_valid && cm_qp_req_type == REQ_OPEN_QP),
        .s_qp_open_loc_qpn(cm_qp_loc_qpn),

        .pmtu(pmtu)
    );

    RoCE_rtr_read_module #(
        .DATA_WIDTH(DATA_WIDTH),
        .BUFFER_ADDR_WIDTH(BUFFER_ADDR_WIDTH),
        .HEADER_ADDR_WIDTH (HEADER_ADDR_WIDTH),
        .BASE_LOC_QPN(BASE_LOC_QPN),
        .CLOCK_PERIOD(CLOCK_PERIOD),
        .MAX_QPS(MAX_QPS),
        .EN_DCQCN_LOGIC(EN_DCQCN_LOGIC),
        .RD_CMD_FIFO_DEPTH(RD_CMD_FIFO_DEPTH),
        .RD_AXIS_DATAMOVER_FIFO_DEPTH(RD_AXIS_DATAMOVER_FIFO_DEPTH)
    ) RoCE_rtr_read_module_instance (
        .clk(clk),
        .rst(rst),

        .s_roce_rx_aeth_valid   (s_roce_rx_aeth_valid),
        .s_roce_rx_aeth_ready   (s_roce_rx_aeth_ready),
        .s_roce_rx_aeth_syndrome(s_roce_rx_aeth_syndrome),
        .s_roce_rx_aeth_psn     (s_roce_rx_aeth_psn),
        .s_roce_rx_aeth_dest_qp (s_roce_rx_aeth_dest_qp),

        .s_roce_rx_cnp_valid  (s_roce_rx_cnp_valid),
        .s_roce_rx_cnp_ready  (s_roce_rx_cnp_ready),
        .s_roce_rx_cnp_dest_qp(s_roce_rx_cnp_dest_qp),

        .flow_ctrl_pause(flow_ctrl_pause_reg),

        .m_roce_bth_valid  (m_roce_bth_valid),
        .m_roce_bth_ready  (m_roce_bth_ready),
        .m_roce_bth_op_code(m_roce_bth_op_code),
        .m_roce_bth_p_key  (m_roce_bth_p_key),
        .m_roce_bth_psn    (m_roce_bth_psn),
        .m_roce_bth_dest_qp(m_roce_bth_dest_qp),
        .m_roce_bth_src_qp (m_roce_bth_src_qp),
        .m_roce_bth_ack_req(m_roce_bth_ack_req),
        .m_roce_reth_valid (m_roce_reth_valid),
        .m_roce_reth_ready (m_roce_reth_ready),
        .m_roce_reth_v_addr(m_roce_reth_v_addr),
        .m_roce_reth_r_key (m_roce_reth_r_key),
        .m_roce_reth_length(m_roce_reth_length),
        .m_roce_immdh_valid(m_roce_immdh_valid),
        .m_roce_immdh_ready(m_roce_immdh_ready),
        .m_roce_immdh_data (m_roce_immdh_data),

        .m_eth_dest_mac      (m_eth_dest_mac),
        .m_eth_src_mac       (m_eth_src_mac),
        .m_eth_type          (m_eth_type),
        .m_ip_version        (m_ip_version),
        .m_ip_ihl            (m_ip_ihl),
        .m_ip_dscp           (m_ip_dscp),
        .m_ip_ecn            (m_ip_ecn),
        .m_ip_identification (m_ip_identification),
        .m_ip_flags          (m_ip_flags),
        .m_ip_fragment_offset(m_ip_fragment_offset),
        .m_ip_ttl            (m_ip_ttl),
        .m_ip_protocol       (m_ip_protocol),
        .m_ip_header_checksum(m_ip_header_checksum),
        .m_ip_source_ip      (m_ip_source_ip),
        .m_ip_dest_ip        (m_ip_dest_ip),
        .m_udp_source_port   (m_udp_source_port),
        .m_udp_dest_port     (m_udp_dest_port),
        .m_udp_length        (m_udp_length),
        .m_udp_checksum      (m_udp_checksum),

        .m_roce_payload_axis_tdata (m_roce_payload_axis_tdata),
        .m_roce_payload_axis_tkeep (m_roce_payload_axis_tkeep),
        .m_roce_payload_axis_tvalid(m_roce_payload_axis_tvalid),
        .m_roce_payload_axis_tready(m_roce_payload_axis_tready),
        .m_roce_payload_axis_tlast (m_roce_payload_axis_tlast),
        .m_roce_payload_axis_tuser (m_roce_payload_axis_tuser),

        .m_axis_dma_read_desc_addr (m_axis_dma_read_desc_addr),
        .m_axis_dma_read_desc_len  (m_axis_dma_read_desc_len),
        .m_axis_dma_read_desc_valid(m_axis_dma_read_desc_valid),
        .m_axis_dma_read_desc_ready(m_axis_dma_read_desc_ready),

        .s_axis_dma_read_desc_status_len(),
        .s_axis_dma_read_desc_status_error(),
        .s_axis_dma_read_desc_status_valid(),

        .s_dma_read_axis_tdata (s_dma_read_axis_tdata),
        .s_dma_read_axis_tkeep (s_dma_read_axis_tkeep),
        .s_dma_read_axis_tvalid(s_dma_read_axis_tvalid),
        .s_dma_read_axis_tready(s_dma_read_axis_tready),
        .s_dma_read_axis_tlast (s_dma_read_axis_tlast),
        .s_dma_read_axis_tuser (s_dma_read_axis_tuser),

        .m_qp_close_valid  (m_qp_close_valid),
        .m_qp_close_ready  (m_qp_close_ready),
        .m_qp_close_loc_qpn(m_qp_close_loc_qpn),
        .m_qp_close_rem_psn(m_qp_close_rem_psn),

        .s_qp_open_valid      (cm_qp_valid && cm_qp_req_type == REQ_OPEN_QP),
        .s_qp_open_loc_qpn    (cm_qp_loc_qpn),
        .s_qp_open_rem_qpn    (cm_qp_rem_qpn),
        .s_qp_open_r_key      (cm_qp_r_key),
        .s_qp_open_rem_ip_addr(cm_qp_rem_ip_addr),

        .hdr_ram_re        (hdr_ram_re),
        .hdr_ram_addr      (hdr_ram_raddr),
        .hdr_ram_data      (hdr_ram_dout),
        .hdr_ram_data_valid(hdr_ram_dout_valid),

        .m_rd_table_we  (m_rd_table_we_rtr),
        .m_rd_table_qpn (m_rd_table_qpn_rtr),
        .m_rd_table_psn (m_rd_table_psn_rtr),

        .s_rd_table_re  (s_rd_table_re),
        .s_rd_table_qpn (s_rd_table_qpn),
        .s_rd_table_psn (s_rd_table_psn),

        .s_wr_table_re  (s_wr_table_re),
        .s_wr_table_qpn (s_wr_table_qpn),
        .s_wr_table_psn (s_wr_table_psn),

        .s_cpl_table_re (s_cpl_table_re),
        .s_cpl_table_qpn(s_cpl_table_qpn),
        .s_cpl_table_psn(s_cpl_table_psn),

        .loc_ip_addr(loc_ip_addr),
        .pmtu(pmtu),
        .timeout_period(timeout_period),
        .retry_count(retry_count),
        .rnr_retry_count(rnr_retry_count),

        // dcqcn
        .dcqcn_en            (dcqcn_en),
        .dcqcn_par_g         (dcqcn_par_g),
        .dcqcn_alpha_min     (dcqcn_alpha_min),
        .dcqcn_alpha_upd_time(dcqcn_alpha_upd_time),
        .dcqcn_rate_decr_min (dcqcn_rate_decr_min),
        .dcqcn_rate_min      (dcqcn_rate_min),
        .dcqcn_upd_time      (dcqcn_upd_time),
        .dcqcn_rate_ai_time  (dcqcn_rate_ai_time),
        .dcqcn_rate_hai_time (dcqcn_rate_hai_time),
        .dcqcn_rate_incr_ai  (dcqcn_rate_incr_ai),
        .dcqcn_rate_incr_hai (dcqcn_rate_incr_hai),

        .monitor_qpn              (monitor_qpn),
        .n_retransmit_triggers    (n_retransmit_triggers),
        .n_rnr_retransmit_triggers(n_rnr_retransmit_triggers),
        .n_total_psn_seq_errors   (n_total_psn_seq_errors),
        .n_total_timeout_errors   (n_total_timeout_errors)
    );



    generate
        if (USE_XILINX_XPM_SDPRAM) begin
            xpm_memory_sdpram #(
                .ADDR_WIDTH_A(HEADER_ADDR_WIDTH), // DECIMAL
                .ADDR_WIDTH_B(HEADER_ADDR_WIDTH), // DECIMAL
                .AUTO_SLEEP_TIME(0), // DECIMAL
                .BYTE_WRITE_WIDTH_A(HDR_DATA_WIDTH), // DECIMAL
                .CASCADE_HEIGHT(HEADER_RAM_READ_LATENCY), // DECIMAL
                .CLOCKING_MODE("common_clock"), // String
                .ECC_BIT_RANGE("7:0"), // String
                .ECC_MODE("no_ecc"), // String
                .ECC_TYPE("none"), // String
                .IGNORE_INIT_SYNTH(0), // DECIMAL
                .MEMORY_INIT_FILE("none"), // String
                .MEMORY_INIT_PARAM("0"), // String
                .MEMORY_OPTIMIZATION("true"), // String
                .MEMORY_PRIMITIVE(HEADER_ADDR_WIDTH > 11 ? "ultra" : "auto"), // String
                .MEMORY_SIZE(2**(HEADER_ADDR_WIDTH)*HDR_DATA_WIDTH), // DECIMAL
                .MESSAGE_CONTROL(0), // DECIMAL
                .READ_DATA_WIDTH_B(HDR_DATA_WIDTH), // DECIMAL
                .READ_LATENCY_B(HEADER_RAM_READ_LATENCY), // DECIMAL
                .READ_RESET_VALUE_B("0"), // String
                .RST_MODE_A("SYNC"), // String
                .RST_MODE_B("SYNC"), // String
                .SIM_ASSERT_CHK(0), // DECIMAL; 0=disable simulation messages, 1=enable simulation messages
                .USE_EMBEDDED_CONSTRAINT(0), // DECIMAL
                .USE_MEM_INIT(0), // DECIMAL
                .USE_MEM_INIT_MMI(0), // DECIMAL
                .WAKEUP_TIME("disable_sleep"), // String
                .WRITE_DATA_WIDTH_A(HDR_DATA_WIDTH), // DECIMAL
                .WRITE_MODE_B("read_first"), // String
                .WRITE_PROTECT(1) // DECIMAL
            )
            hdr_ram_instance (
                .dbiterrb(),
                .doutb(hdr_ram_dout),
                .sbiterrb(),
                .addra(hdr_ram_waddr),
                .addrb(hdr_ram_raddr),
                .clka(clk),
                .clkb(clk),
                .dina(hdr_ram_din),
                .ena(1),
                .enb(1),
                .injectdbiterra(0),
                .injectsbiterra(0),
                .regceb(1),
                .rstb(rst),
                .sleep(0),
                .wea(hdr_ram_we)

            );
        end else begin
            simple_dpram #(
                .ADDR_WIDTH(HEADER_ADDR_WIDTH),
                .DATA_WIDTH(HDR_DATA_WIDTH),
                .STRB_WIDTH(1),
                .NPIPES(HEADER_RAM_READ_LATENCY-2),
                .STYLE(HEADER_ADDR_WIDTH > 11 ? "ultra" : "auto")
            ) hdr_ram_instance (
                .clk(clk),
                .rst(rst),
                .waddr(hdr_ram_waddr),
                .raddr(hdr_ram_raddr),
                .din(hdr_ram_din),
                .dout(hdr_ram_dout),
                .strb(1),
                .ena(1'b1),
                .ren(hdr_ram_re),
                .wen(hdr_ram_we)
            );
        end
    endgenerate


    // End of xpm_memory_sdpram_inst instantiation
    always @(posedge clk) begin
        hdr_ram_dout_valid_pipes[HEADER_RAM_READ_LATENCY-1:0] <= {hdr_ram_dout_valid_pipes[HEADER_RAM_READ_LATENCY-2:0], hdr_ram_re};
    end
    assign hdr_ram_dout_valid = hdr_ram_dout_valid_pipes[HEADER_RAM_READ_LATENCY-1];

    simple_dpram #(
        .ADDR_WIDTH(MAX_QPS_WIDTH),
        .DATA_WIDTH(24),
        .STRB_WIDTH(1),
        .NPIPES(-1),
        .INIT_EN(1),
        .INIT_VALUE(24'hff_ffff),
        .STYLE("auto")
    ) wr_table_instance (
        .clk(clk),
        .rst(rst),
        .waddr(m_wr_table_qpn),
        .raddr(s_wr_table_qpn),
        .din(m_wr_table_psn),
        .dout(s_wr_table_psn),
        .strb(1),
        .ena(1'b1),
        .ren(s_wr_table_re),
        .wen(m_wr_table_we)
    );


    simple_dpram #(
        .ADDR_WIDTH(MAX_QPS_WIDTH),
        .DATA_WIDTH(24),
        .STRB_WIDTH(1),
        .NPIPES(-1),
        .INIT_EN(1),
        .INIT_VALUE(24'hff_ffff),
        .STYLE("auto")
    ) rd_table_instance (
        .clk(clk),
        .rst(rst),
        .waddr (m_rd_table_qpn),
        .raddr (s_rd_table_qpn),
        .din   (m_rd_table_psn),
        .dout  (s_rd_table_psn),
        .strb  (1),
        .ena   (1'b1),
        .ren   (s_rd_table_re),
        .wen   (m_rd_table_we)
    );
    generate
        if (MAX_QPS == 1) begin
            assign m_cpl_table_we  = (s_roce_rx_aeth_valid & s_roce_rx_aeth_ready && s_roce_rx_aeth_syndrome[6:5] == 2'b00 && qp_is_open_reg[0]) | m_cpl_table_we_rst;
            assign m_cpl_table_qpn = m_cpl_table_we_rst ? m_cpl_table_qpn_rst : s_roce_rx_aeth_dest_qp - BASE_LOC_QPN;
            assign m_cpl_table_psn = m_cpl_table_we_rst ? m_cpl_table_psn_rst : s_roce_rx_aeth_psn;
        end else begin
            assign m_cpl_table_we  = (s_roce_rx_aeth_valid & s_roce_rx_aeth_ready && s_roce_rx_aeth_syndrome[6:5] == 2'b00 && qp_is_open_reg[s_roce_rx_aeth_dest_qp[MAX_QPS_WIDTH-1:0]]) | m_cpl_table_we_rst;
            assign m_cpl_table_qpn = m_cpl_table_we_rst ? m_cpl_table_qpn_rst : s_roce_rx_aeth_dest_qp - BASE_LOC_QPN;
            assign m_cpl_table_psn = m_cpl_table_we_rst ? m_cpl_table_psn_rst : s_roce_rx_aeth_psn;
        end
    endgenerate



    simple_dpram #(
        .ADDR_WIDTH(MAX_QPS_WIDTH),
        .DATA_WIDTH(24),
        .STRB_WIDTH(1),
        .NPIPES(-1),
        .INIT_EN(1),
        .INIT_VALUE(24'hff_ffff),
        .STYLE("auto")
    ) cpl_table_instance (
        .clk(clk),
        .rst(rst),
        .waddr (m_cpl_table_qpn),
        .raddr (s_cpl_table_qpn),
        .din   (m_cpl_table_psn),
        .dout  (s_cpl_table_psn),
        .strb  (1),
        .ena   (1'b1),
        .ren   (s_cpl_table_re),
        .wen   (m_cpl_table_we)
    );

    // Compute if QP needs to be stalled, need WR and CPL dulicatets tables, WR ones is updated when a WR req is sent (not completed)
    // this should reduce latency of deciding id the buffer is full and if the related QP has to be stalled
    simple_dpram #(
        .ADDR_WIDTH(MAX_QPS_WIDTH),
        .DATA_WIDTH(24),
        .STRB_WIDTH(1),
        .NPIPES(-1),
        .INIT_EN(1),
        .INIT_VALUE(24'hff_ffff),
        .STYLE("auto")
    ) wr_table_duplicate_instance (
        .clk(clk),
        .rst(rst),
        .waddr(m_wr_monitor_table_qpn),
        .raddr(round_robin_stall_check),
        .din (m_wr_monitor_table_psn),
        .dout(s_wr_duplicate_table_psn),
        .strb(1),
        .ena(1'b1),
        .ren(1'b1),
        .wen(m_wr_monitor_table_we)
    );

    simple_dpram #(
        .ADDR_WIDTH(MAX_QPS_WIDTH),
        .DATA_WIDTH(24),
        .STRB_WIDTH(1),
        .NPIPES(-1),
        .INIT_EN(1),    
        .INIT_VALUE(24'hff_ffff),
        .STYLE("auto")
    ) cpl_table_duplicate_instance (
        .clk(clk),
        .rst(rst),
        .waddr (m_cpl_table_qpn),
        .raddr (round_robin_stall_check),
        .din   (m_cpl_table_psn),
        .dout  (s_cpl_duplicate_table_psn),
        .strb  (1),
        .ena   (1'b1),
        .ren   (1'b1),
        .wen   (m_cpl_table_we)
    );

    always @(posedge clk) begin
        if (rst) begin
            round_robin_stall_check     <= 'd0;
            round_robin_stall_check_slr <= {'d0, 'd0};
            psn_diff_reg                <= 'd0;
            stall_qp_reg                <= 'd0;
            throttle_qp_reg             <= 'd0;
        end else begin
            round_robin_stall_check <= round_robin_stall_check + 1;
            round_robin_stall_check_slr <= {round_robin_stall_check_slr[0], round_robin_stall_check};
            if (round_robin_stall_check_slr[0] == (monitor_qpn-BASE_LOC_QPN)) begin
                psn_diff_reg <= s_wr_duplicate_table_psn - s_cpl_duplicate_table_psn;
            end

            // check if qp needs to be stalled
            if ((s_wr_duplicate_table_psn - s_cpl_duplicate_table_psn) > psn_stall_thr_stop) begin
                // wr pointer and cpl pointer diff too big, stall that QP
                stall_qp_reg[round_robin_stall_check_slr[0]] <= 1'b1;
            end else if (stall_qp_reg[round_robin_stall_check_slr[0]]) begin
                if ((s_wr_duplicate_table_psn - s_cpl_duplicate_table_psn) <= psn_stall_thr_release) begin
                    // isteresis
                    stall_qp_reg[round_robin_stall_check_slr[0]] <= 1'b0;
                end else begin
                    stall_qp_reg[round_robin_stall_check_slr[0]] <= 1'b1;
                end
            end

            // check if qp needs to be throttled
            if ((s_wr_duplicate_table_psn - s_cpl_duplicate_table_psn) > psn_throttle_thr) begin
                // wr pointer and cpl pointer diff too big, throttle that QP
                throttle_qp_reg[round_robin_stall_check_slr[0]] <= 1'b1;
            end else begin
                throttle_qp_reg[round_robin_stall_check_slr[0]] <= 1'b0;
            end
        end
    end



    /*
    AXI fifo INTERFACE
    */
    wire [0                :0]                  m_axi_fifo_awid;
    wire [BUFFER_ADDR_WIDTH-1:0]                m_axi_fifo_awaddr;
    wire [7:0]                                  m_axi_fifo_awlen;
    wire [2:0]                                  m_axi_fifo_awsize;
    wire [1:0]                                  m_axi_fifo_awburst;
    wire                                        m_axi_fifo_awlock;
    wire [3:0]                                  m_axi_fifo_awcache;
    wire [2:0]                                  m_axi_fifo_awprot;
    wire                                        m_axi_fifo_awvalid;
    wire                                        m_axi_fifo_awready;
    wire [DATA_WIDTH   - 1 : 0]                 m_axi_fifo_wdata;
    wire [DATA_WIDTH/8 - 1 : 0]                 m_axi_fifo_wstrb;
    wire                                        m_axi_fifo_wlast;
    wire                                        m_axi_fifo_wvalid;
    wire                                        m_axi_fifo_wready;
    wire [0             :0]                     m_axi_fifo_bid;
    wire [1:0]                                  m_axi_fifo_bresp;
    wire                                        m_axi_fifo_bvalid;
    wire                                        m_axi_fifo_bready;
    wire [0               :0]                   m_axi_fifo_arid;
    wire [BUFFER_ADDR_WIDTH-1:0]                m_axi_fifo_araddr;
    wire [7:0]                                  m_axi_fifo_arlen;
    wire [2:0]                                  m_axi_fifo_arsize;
    wire [1:0]                                  m_axi_fifo_arburst;
    wire                                        m_axi_fifo_arlock;
    wire [3:0]                                  m_axi_fifo_arcache;
    wire [2:0]                                  m_axi_fifo_arprot;
    wire                                        m_axi_fifo_arvalid;
    wire                                        m_axi_fifo_arready;
    wire [0             :0]                     m_axi_fifo_rid;
    wire [DATA_WIDTH   - 1 : 0]                 m_axi_fifo_rdata;
    wire [1:0]                                  m_axi_fifo_rresp;
    wire                                        m_axi_fifo_rlast;
    wire                                        m_axi_fifo_rvalid;
    wire                                        m_axi_fifo_rready;


    axi_dma #(
        .AXI_DATA_WIDTH(DATA_WIDTH),
        .AXI_ADDR_WIDTH(BUFFER_ADDR_WIDTH),
        .AXI_STRB_WIDTH(DATA_WIDTH/8),
        .AXI_ID_WIDTH(1),
        .AXI_MAX_BURST_LEN(AXI_MAX_BURST_LEN),
        .AXIS_DATA_WIDTH(DATA_WIDTH),
        .AXIS_KEEP_ENABLE(1),
        .AXIS_KEEP_WIDTH(DATA_WIDTH/8),
        .AXIS_LAST_ENABLE(1),
        .AXIS_ID_ENABLE(0),
        .AXIS_DEST_ENABLE(0),
        .AXIS_USER_ENABLE(1),
        .AXIS_USER_WIDTH(1),
        .LEN_WIDTH(13),
        .TAG_WIDTH(1),
        .ENABLE_SG(0),
        .ENABLE_UNALIGNED(0)
    ) axi_dma_instance (
        .clk(clk),
        .rst(rst),
        .s_axis_read_desc_addr         (m_axis_dma_read_desc_addr),
        .s_axis_read_desc_len          (m_axis_dma_read_desc_len),
        .s_axis_read_desc_tag          (0),
        .s_axis_read_desc_id           (0),
        .s_axis_read_desc_dest         (0),
        .s_axis_read_desc_user         (0),
        .s_axis_read_desc_valid        (m_axis_dma_read_desc_valid),
        .s_axis_read_desc_ready        (m_axis_dma_read_desc_ready),

        .m_axis_read_desc_status_tag   (),
        .m_axis_read_desc_status_error (),
        .m_axis_read_desc_status_valid (),

        .m_axis_read_data_tdata        (s_dma_read_axis_tdata),
        .m_axis_read_data_tkeep        (s_dma_read_axis_tkeep),
        .m_axis_read_data_tvalid       (s_dma_read_axis_tvalid),
        .m_axis_read_data_tready       (s_dma_read_axis_tready),
        .m_axis_read_data_tlast        (s_dma_read_axis_tlast),
        .m_axis_read_data_tid          (),
        .m_axis_read_data_tdest        (),
        .m_axis_read_data_tuser        (s_dma_read_axis_tuser),

        .s_axis_write_desc_addr        (m_axis_dma_write_desc_addr),
        .s_axis_write_desc_len         (m_axis_dma_write_desc_len),
        .s_axis_write_desc_tag         (1'b0),
        .s_axis_write_desc_valid       (m_axis_dma_write_desc_valid),
        .s_axis_write_desc_ready       (m_axis_dma_write_desc_ready),

        .m_axis_write_desc_status_len  (s_axis_dma_write_desc_status_len),
        .m_axis_write_desc_status_tag  (),
        .m_axis_write_desc_status_id   (),
        .m_axis_write_desc_status_dest (),
        .m_axis_write_desc_status_user (),
        .m_axis_write_desc_status_error(s_axis_dma_write_desc_status_error),
        .m_axis_write_desc_status_valid(s_axis_dma_write_desc_status_valid),

        .s_axis_write_data_tdata       (m_dma_write_axis_tdata),
        .s_axis_write_data_tkeep       (m_dma_write_axis_tkeep),
        .s_axis_write_data_tvalid      (m_dma_write_axis_tvalid),
        .s_axis_write_data_tready      (m_dma_write_axis_tready),
        .s_axis_write_data_tlast       (m_dma_write_axis_tlast),
        .s_axis_write_data_tid         (0),
        .s_axis_write_data_tdest       (0),
        .s_axis_write_data_tuser       (m_dma_write_axis_tuser),

        .m_axi_awid                    (m_axi_fifo_awid),
        .m_axi_awaddr                  (m_axi_fifo_awaddr),
        .m_axi_awlen                   (m_axi_fifo_awlen),
        .m_axi_awsize                  (m_axi_fifo_awsize),
        .m_axi_awburst                 (m_axi_fifo_awburst),
        .m_axi_awlock                  (m_axi_fifo_awlock),
        .m_axi_awcache                 (m_axi_fifo_awcache),
        .m_axi_awprot                  (m_axi_fifo_awprot),
        .m_axi_awvalid                 (m_axi_fifo_awvalid),
        .m_axi_awready                 (m_axi_fifo_awready),
        .m_axi_wdata                   (m_axi_fifo_wdata),
        .m_axi_wstrb                   (m_axi_fifo_wstrb),
        .m_axi_wlast                   (m_axi_fifo_wlast),
        .m_axi_wvalid                  (m_axi_fifo_wvalid),
        .m_axi_wready                  (m_axi_fifo_wready),
        .m_axi_bid                     (m_axi_fifo_bid),
        .m_axi_bresp                   (m_axi_fifo_bresp),
        .m_axi_bvalid                  (m_axi_fifo_bvalid),
        .m_axi_bready                  (m_axi_fifo_bready),
        .m_axi_arid                    (m_axi_fifo_arid),
        .m_axi_araddr                  (m_axi_fifo_araddr),
        .m_axi_arlen                   (m_axi_fifo_arlen),
        .m_axi_arsize                  (m_axi_fifo_arsize),
        .m_axi_arburst                 (m_axi_fifo_arburst),
        .m_axi_arlock                  (m_axi_fifo_arlock),
        .m_axi_arcache                 (m_axi_fifo_arcache),
        .m_axi_arprot                  (m_axi_fifo_arprot),
        .m_axi_arvalid                 (m_axi_fifo_arvalid),
        .m_axi_arready                 (m_axi_fifo_arready),
        .m_axi_rid                     (m_axi_fifo_rid),
        .m_axi_rdata                   (m_axi_fifo_rdata),
        .m_axi_rresp                   (m_axi_fifo_rresp),
        .m_axi_rlast                   (m_axi_fifo_rlast),
        .m_axi_rvalid                  (m_axi_fifo_rvalid),
        .m_axi_rready                  (m_axi_fifo_rready),
        .read_enable                   (1'b1),
        .write_enable                  (1'b1),
        .write_abort                   (1'b0)
    );

    generate
        if (OUTPUT_AXI_FIFO_DEPTH > 0) begin
            axi_fifo #(
                .DATA_WIDTH(DATA_WIDTH),
                .ADDR_WIDTH(BUFFER_ADDR_WIDTH),
                .STRB_WIDTH(DATA_WIDTH/8),
                .ID_WIDTH(1),
                .WRITE_FIFO_DEPTH(OUTPUT_AXI_FIFO_DEPTH),
                .READ_FIFO_DEPTH(OUTPUT_AXI_FIFO_DEPTH)
            ) output_axi_fifo_instance (
                .clk(clk),
                .rst(rst),

                .s_axi_awid    (m_axi_fifo_awid),
                .s_axi_awaddr  (m_axi_fifo_awaddr),
                .s_axi_awlen   (m_axi_fifo_awlen),
                .s_axi_awsize  (m_axi_fifo_awsize),
                .s_axi_awburst (m_axi_fifo_awburst),
                .s_axi_awlock  (m_axi_fifo_awlock),
                .s_axi_awcache (m_axi_fifo_awcache),
                .s_axi_awprot  (m_axi_fifo_awprot),
                .s_axi_awvalid (m_axi_fifo_awvalid),
                .s_axi_awready (m_axi_fifo_awready),

                .s_axi_wdata   (m_axi_fifo_wdata),
                .s_axi_wstrb   (m_axi_fifo_wstrb),
                .s_axi_wlast   (m_axi_fifo_wlast),
                .s_axi_wvalid  (m_axi_fifo_wvalid),
                .s_axi_wready  (m_axi_fifo_wready),

                .s_axi_bid     (m_axi_fifo_bid),
                .s_axi_bresp   (m_axi_fifo_bresp),
                .s_axi_bvalid  (m_axi_fifo_bvalid),
                .s_axi_bready  (m_axi_fifo_bready),

                .s_axi_arid    (m_axi_fifo_arid),
                .s_axi_araddr  (m_axi_fifo_araddr),
                .s_axi_arlen   (m_axi_fifo_arlen),
                .s_axi_arsize  (m_axi_fifo_arsize),
                .s_axi_arburst (m_axi_fifo_arburst),
                .s_axi_arlock  (m_axi_fifo_arlock),
                .s_axi_arcache (m_axi_fifo_arcache),
                .s_axi_arprot  (m_axi_fifo_arprot),
                .s_axi_arvalid (m_axi_fifo_arvalid),
                .s_axi_arready (m_axi_fifo_arready),

                .s_axi_rid     (m_axi_fifo_rid),
                .s_axi_rdata   (m_axi_fifo_rdata),
                .s_axi_rresp   (m_axi_fifo_rresp),
                .s_axi_rlast   (m_axi_fifo_rlast),
                .s_axi_rvalid  (m_axi_fifo_rvalid),
                .s_axi_rready  (m_axi_fifo_rready),


                .m_axi_awid    (m_axi_awid),
                .m_axi_awaddr  (m_axi_awaddr),
                .m_axi_awlen   (m_axi_awlen),
                .m_axi_awsize  (m_axi_awsize),
                .m_axi_awburst (m_axi_awburst),
                .m_axi_awlock  (m_axi_awlock),
                .m_axi_awcache (m_axi_awcache),
                .m_axi_awprot  (m_axi_awprot),
                .m_axi_awvalid (m_axi_awvalid),
                .m_axi_awready (m_axi_awready),

                .m_axi_wdata   (m_axi_wdata),
                .m_axi_wstrb   (m_axi_wstrb),
                .m_axi_wlast   (m_axi_wlast),
                .m_axi_wvalid  (m_axi_wvalid),
                .m_axi_wready  (m_axi_wready),

                .m_axi_bid     (m_axi_bid),
                .m_axi_bresp   (m_axi_bresp),
                .m_axi_bvalid  (m_axi_bvalid),
                .m_axi_bready  (m_axi_bready),

                .m_axi_arid    (m_axi_arid),
                .m_axi_araddr  (m_axi_araddr),
                .m_axi_arlen   (m_axi_arlen),
                .m_axi_arsize  (m_axi_arsize),
                .m_axi_arburst (m_axi_arburst),
                .m_axi_arlock  (m_axi_arlock),
                .m_axi_arcache (m_axi_arcache),
                .m_axi_arprot  (m_axi_arprot),
                .m_axi_arvalid (m_axi_arvalid),
                .m_axi_arready (m_axi_arready),

                .m_axi_rid     (m_axi_rid),
                .m_axi_rdata   (m_axi_rdata),
                .m_axi_rresp   (m_axi_rresp),
                .m_axi_rlast   (m_axi_rlast),
                .m_axi_rvalid  (m_axi_rvalid),
                .m_axi_rready  (m_axi_rready)
            );

        end else begin
            // Write request channel
            assign m_axi_awid         = m_axi_fifo_awid;
            assign m_axi_awaddr       = m_axi_fifo_awaddr;
            assign m_axi_awlen        = m_axi_fifo_awlen;
            assign m_axi_awsize       = m_axi_fifo_awsize;
            assign m_axi_awburst      = m_axi_fifo_awburst;
            assign m_axi_awlock       = m_axi_fifo_awlock;
            assign m_axi_awcache      = m_axi_fifo_awcache;
            assign m_axi_awprot       = m_axi_fifo_awprot;
            assign m_axi_awvalid      = m_axi_fifo_awvalid;
            assign m_axi_fifo_awready = m_axi_awready ;
            // Write data channel
            assign m_axi_wdata       = m_axi_fifo_wdata;
            assign m_axi_wstrb       = m_axi_fifo_wstrb;
            assign m_axi_wlast       = m_axi_fifo_wlast;
            assign m_axi_wvalid      = m_axi_fifo_wvalid;
            assign m_axi_fifo_wready = m_axi_wready;
            // Write response channel
            assign m_axi_fifo_bid    = m_axi_bid;
            assign m_axi_fifo_bresp  = m_axi_bresp;
            assign m_axi_fifo_bvalid = m_axi_bvalid;
            assign m_axi_bready      = m_axi_fifo_bready;
            // Read request channel
            assign m_axi_arid         = m_axi_fifo_arid;
            assign m_axi_araddr       = m_axi_fifo_araddr;
            assign m_axi_arlen        = m_axi_fifo_arlen;
            assign m_axi_arsize       = m_axi_fifo_arsize;
            assign m_axi_arburst      = m_axi_fifo_arburst;
            assign m_axi_arlock       = m_axi_fifo_arlock;
            assign m_axi_arcache      = m_axi_fifo_arcache;
            assign m_axi_arprot       = m_axi_fifo_arprot;
            assign m_axi_arvalid      = m_axi_fifo_arvalid;
            assign m_axi_fifo_arready = m_axi_arready;
            // Read data channel
            assign m_axi_fifo_rid    = m_axi_rid;
            assign m_axi_fifo_rdata  = m_axi_rdata;
            assign m_axi_fifo_rresp  = m_axi_rresp;
            assign m_axi_fifo_rlast  = m_axi_rlast;
            assign m_axi_fifo_rvalid = m_axi_rvalid;
            assign m_axi_rready      = m_axi_fifo_rready;
        end
    endgenerate


    assign psn_diff    = psn_diff_reg;
    assign stall_qp    = stall_qp_reg[MAX_QPS-1:0];
    assign throttle_qp = throttle_qp_reg[MAX_QPS-1:0];

endmodule