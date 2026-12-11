// SLAM subsystem
module slam_system
    import slam_pkg::*;
#(
    parameter string SIN_FILE     = "sincos_q14.hex",
    parameter string PROGRAM_FILE = "slam_cpu.hex"
) (
    input  logic        clk,
    input  logic        rst,

    // From scan_builder
    output logic        ready,
    input  logic        scan_start,
    input  logic        scan_bank,
    input  logic [SCAN_CAP_LOG2:0] scan_count,
    input  logic [15:0] scan_yaw_end,
    output logic [SCAN_CAP_LOG2:0] scan_rd_addr,
    input  logic [31:0] scan_rd_data,

    // Pose, after each scan
    output logic               pose_valid,
    output logic        [15:0] pose_index,
    output logic signed [31:0] pose_x,
    output logic signed [31:0] pose_y,
    output logic        [15:0] pose_theta,
    output logic        [31:0] pose_score,
    output logic               pose_matched,

    // Map read port (valid while map_idle)
    output logic        map_idle,
    input  logic [2*GRID_BITS-1:0] map_rd_addr,
    output logic [7:0]  map_rd_data
);

    logic [15:0] io_addr;
    logic [31:0] io_wdata, io_rdata;
    logic        io_we;

    // The program keeps everything in registers
    top #(.DATA_MEM_ADDR_WIDTH(8), .DATA_INIT_FILE(""), .PROGRAM_FILE(PROGRAM_FILE)) cpu (
        .clk, .rst,
        .trigger (1'b0),
        .a0      (),
        .io_addr, .io_wdata, .io_we, .io_rdata
    );

    slam_accel #(.SIN_FILE(SIN_FILE)) accel (
        .clk, .rst,
        .ready, .scan_start, .scan_bank, .scan_count, .scan_yaw_end, .scan_rd_addr, .scan_rd_data,
        .io_addr, .io_wdata, .io_we, .io_rdata,
        .pose_valid, .pose_index, .pose_x, .pose_y, .pose_theta, .pose_score, .pose_matched,
        .map_idle, .map_rd_addr, .map_rd_data
    );

endmodule
