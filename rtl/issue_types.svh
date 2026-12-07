`ifndef ISSUE_TYPES_SVH
`define ISSUE_TYPES_SVH
package issue_types;

    typedef struct packed {
        logic [31:0] pc, immediate;
        logic [4:0] rs1, rs2, rd;   // Unused operands and destinations are encoded as x0.
        logic [3:0] alu_ctrl;
        logic [2:0] result_src, data_ctrl, branch_ctrl;
        logic [1:0] pc_ctrl;
        logic alu_src, store, branch, is_alu;
    } instruction_t;

    typedef struct packed {
        logic [31:0] value, address, store_data, target;
        logic redirect;
    } completion_t;

endpackage
`endif
