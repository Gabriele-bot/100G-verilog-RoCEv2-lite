# Usage: do wave.do [N]   (N = 1,2,4,6,32; default 6)
set N 6
if {[info exists 1]} { set N $1 }
set E /tb_RoCE_qp_state_module/env_n$N
set D $E/dut

add wave -divider "clk/rst"
add wave $E/clk $E/rst
add wave -divider "test"
add wave -ascii $E/cur_tag
add wave -divider "CM request"
add wave $D/cm_qp_valid $D/cm_qp_ready -unsigned $D/cm_qp_req_type -unsigned $D/cm_qp_loc_qpn
add wave -divider "CM status"
add wave $D/cm_qp_status_valid $D/cm_qp_status -unsigned $D/cm_qp_status_state
add wave -divider "FSM"
add wave -unsigned $D/state_reg -unsigned $D/cm_qp_ptr_reg -unsigned $D/qpn_sweep_ctr_reg -unsigned $D/qpn_sweep_ctr_start_reg $D/no_qp_available_reg
add wave -divider "next QP offer"
add wave $D/m_cm_next_qp_available_valid $D/m_cm_next_qp_available_ready -unsigned $D/m_cm_next_qp_available_qpn
add wave -divider "TX close / update"
add wave $D/s_qp_close_valid $D/s_qp_close_ready -unsigned $D/s_qp_close_loc_qpn -hex $D/s_qp_close_rem_psn
add wave $D/s_qp_update_context_valid $D/s_qp_update_context_ready -unsigned $D/s_qp_update_loc_qpn -hex $D/s_qp_update_rem_psn
add wave -divider "RX AETH"
add wave $D/s_roce_rx_aeth_valid -unsigned $D/s_roce_rx_aeth_dest_qp -hex $D/s_roce_rx_aeth_psn $D/s_roce_rx_aeth_syndrome
add wave -divider "context read"
add wave $D/s_qp_context_req_valid -unsigned $D/s_qp_context_loc_qpn_req $D/m_qp_context_req_valid -unsigned $D/m_qp_context_req_state -unsigned $D/m_qp_context_req_loc_qpn -hex $D/m_qp_context_req_rem_psn
add wave -divider "spy"
add wave $D/m_qp_spy_context -unsigned $D/m_qp_spy_loc_qpn $D/s_qp_spy_context_valid -unsigned $D/s_qp_spy_state -hex $D/s_qp_spy_rem_acked_psn $D/s_qp_spy_syndrome
add wave -divider "QP table"
add wave -hex $D/qp_context
add wave -hex $D/qp_rem_acked_psn_mem
configure wave -namecolwidth 280
