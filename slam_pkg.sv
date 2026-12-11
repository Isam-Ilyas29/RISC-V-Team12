
package slam_pkg;

    // Occupancy grid: GRID x GRID cells of 2^CELL_SHIFT mm, origin at the centre
    localparam int GRID_BITS  = 8;    // 256 x 256 cells
    localparam int CELL_SHIFT = 5;    // 32 mm cells -> 8.2 m x 8.2 m map
    localparam int GRID       = 1 << GRID_BITS;
    localparam int ORIGIN     = GRID / 2;

    // Cell values: 128 unknown, rising towards 255 (occupied), falling to 0 (free)
    localparam int CELL_UNKNOWN = 128;
    localparam int CELL_HIT     = 40;
    localparam int CELL_MISS    = 6;

    // Points used
    localparam int MIN_RANGE_MM = 50;
    localparam int MAX_RANGE_MM = 6000;
    localparam int SCAN_CAP_LOG2 = 10;   // Up to 1024 points stored per revolution

    // Scan matcher search window around the predicted pose
    localparam int ANGLE_STEPS = 3;      // Angles tried: -3..+3 steps
    localparam int ANGLE_STEP  = 182;    // ~1 degree
    localparam int XY_STEPS    = 3;      // Offsets tried: -3..+3 cells in x and in y
    localparam int MATCH_SUB_LOG2 = 2;   // Match with every 4th point
    // A match is accepted if its score averages at least this per point;
    // otherwise the gyro-only prediction is kept
    localparam int MIN_AVG_SCORE = 140;

endpackage
