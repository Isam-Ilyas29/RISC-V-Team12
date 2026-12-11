// MPU6050 
package imu_config_pkg;

    localparam logic [6:0] I2C_ADDR = 7'h68;

    localparam logic [7:0] WHOAMI_REG   = 8'h75;
    localparam logic [7:0] WHOAMI_VALUE = 8'h68;

    localparam int         INIT_COUNT = 4;
    localparam logic [7:0] INIT_REG [INIT_COUNT] = '{8'h6B, 8'h1A, 8'h1B, 8'h1C};
    localparam logic [7:0] INIT_VAL [INIT_COUNT] = '{
        8'h00, 
        8'h03,  
        8'h00,  
        8'h00   
    };


    localparam logic [7:0] DATA_REG   = 8'h3B;
    localparam int         DATA_BYTES = 14;

    localparam int AX_OFFSET = 0;
    localparam int AY_OFFSET = 2;
    localparam int AZ_OFFSET = 4;
    localparam int GX_OFFSET = 8;
    localparam int GY_OFFSET = 10;
    localparam int GZ_OFFSET = 12;
    localparam int BIG_ENDIAN = 1;

    localparam int SAMPLE_HZ = 200;
    localparam int GYRO_SIGN = 1;

    localparam int YAW_K_Q16 = 29842555;
    localparam int CAL_SAMPLES_LOG2 = 8;
    localparam int I2C_HZ = 400_000;

endpackage
