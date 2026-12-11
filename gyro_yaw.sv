module gyro_yaw
    import imu_config_pkg::*;
#(
    parameter int CAL_LOG2 = CAL_SAMPLES_LOG2
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               sample_valid,
    input  logic signed [15:0] gz,
    output logic               cal_done,
    output logic signed [16:0] bias,
    output logic        [31:0] yaw,
    output logic               yaw_valid  
);

    logic signed [16:0] gz_s;
    assign gz_s = (GYRO_SIGN < 0) ? -17'(gz) : 17'(gz);

    logic signed [17+CAL_LOG2-1:0] sum;
    logic [CAL_LOG2:0] count;

    logic signed [17:0] rate;
    logic signed [49:0] product;
    logic               product_valid;

    always_ff @(posedge clk) begin
        yaw_valid     <= 1'b0;
        product_valid <= 1'b0;
        if (rst) begin
            cal_done <= 1'b0;
            sum      <= '0;
            count    <= '0;
            bias     <= '0;
            yaw      <= '0;
        end else begin
            if (sample_valid) begin
                if (!cal_done) begin
                    if (count == (1 << CAL_LOG2) - 1) begin
                        bias     <= 17'((sum + gz_s) >>> CAL_LOG2);
                        cal_done <= 1'b1;
                    end
                    sum   <= sum + gz_s;
                    count <= count + 1'b1;
                end else begin
                    rate          <= 18'(gz_s) - 18'(bias);
                    product_valid <= 1'b1;
                end
            end
            if (product_valid) begin
                yaw       <= yaw + 32'(product >>> 16); //1st stage
                yaw_valid <= 1'b1;                      //second stage
            end
        end
    end

    assign product = 50'(rate) * 50'($signed(YAW_K_Q16));

endmodule
