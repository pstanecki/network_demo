module t03_output_fifo (
    input logic clk, n_rst, clear,
    input logic load, pop,
    input logic [255:0] digest,
    output logic empty,
    output logic [7:0] rdata
);
    logic [255:0] data;
    logic [5:0] byte_index;

    assign empty = byte_index == 32;
    assign rdata = data[255 - 8*byte_index[4:0] -: 8];

    always_ff @(posedge clk or negedge n_rst) begin
        if (!n_rst)
            byte_index <= 32;
        else if (clear)
            byte_index <= 32;
        else if (load) begin
            data <= digest;
            byte_index <= 0;
        end else if (pop && !empty)
            byte_index <= byte_index + 1'b1;
    end
endmodule
