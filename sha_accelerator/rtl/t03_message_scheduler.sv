module t03_message_scheduler (
    input logic clk,
    input logic n_rst,
    input logic LOAD_INIT,
    input logic ROUND_EN,
    input logic [5:0] round_index,
    input logic [511:0] padded_block,
    output logic [31:0] w
);
  
// Paddded Block -> Word Buffer       
logic [31:0] w_buffer [0:15];
logic [31:0] small_sigma0, small_sigma1;

logic [31:0] expanded_word;   

always_ff @(posedge clk or negedge n_rst) begin
    if (!n_rst) begin
        for (int i = 0; i<16; i++) begin
            w_buffer[i] <= '0;
        end
    end
    else if (LOAD_INIT) begin
    //load original padded block
        for (int i = 0; i < 16; i++) begin
            w_buffer[i] <= padded_block[511 - 32*i -: 32];
        end                   
    end
    else if (ROUND_EN && (round_index >= 6'd16)) begin
        for (int i = 0; i < 15; i++) begin
            w_buffer[i] <= w_buffer[i+1];
        end
	w_buffer[15] <= expanded_word;
    end
end

always_comb begin
    //ROTR7(x) XOR ROTR7(x) XOR SHR3(x)
    // x is word in buffer entry 1
    small_sigma0 = {w_buffer[1][6:0],  w_buffer[1][31:7]} ^ {w_buffer[1][17:0], w_buffer[1][31:18]} ^ (w_buffer[1] >> 3);
    
    // ROTR17(x) XOR ROTR19(x) XOR SHR10(x)
    // x is the word in buffer entry 14
    small_sigma1 = {w_buffer[14][16:0], w_buffer[14][31:17]} ^ {w_buffer[14][18:0], w_buffer[14][31:19]} ^ (w_buffer[14] >> 10);
    
    expanded_word = w_buffer[0] + small_sigma0 + w_buffer[9] + small_sigma1;

    if (round_index < 16) begin
        w = w_buffer[round_index];
    end
    else begin
        w = expanded_word;
    end
end




                                                      
endmodule




