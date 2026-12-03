//pre processing for 1 message contianing 0 to 55 bytes
//
//for 55 bytes+ fix hash computation and round fsm
//	padding only at message end
//	retain total message length
//
//	hash cmputation: initialize IV once per message
//	preserve accumulated hash between blocks
//	use it for next block init
//
//	fsm: ??? repeat load -> round > update for additional block
//	messgae completion ONLY after updating last block 
//
//multi:
//message length 0-65535 bytes
//one reusable block buffer, holds output until accepted

module t03_pre_processing (
	input	logic	clk,
	input 	logic	n_rst,
	
	//command handshake: both signals high @ rising edge
	input	logic		START_MESSAGE,
	input	logic [15:0]	message_length,
	output	logic		MESSAGE_READY,

	//data handshake: 1 word accepted @ VALID & READY high
	input	logic [31:0]	data_in,
	input	logic		DATA_VALID,
	output	logic		DATA_READY,
	
	//output handshake; hold completed block
	output	logic [511:0]	padded_text,
	output	logic		BLOCK_VALID,
	output	logic		BLOCK_LAST,
	input	logic		BLOCK_READY
);

typedef enum logic [1:0] {
	IDLE,
	BUILD,
	HOLD_BLOCK
} state_t;

state_t state;

logic [511:0] block_buffer;
logic [15:0] length_reg, bytes_left;
logic [3:0] word_index;
logic padding_done, last_block_reg;
logic [31:0] next_word;
logic write_word;

assign MESSAGE_READY = n_rst && (state == IDLE);
assign DATA_READY = n_rst && (state == BUILD) && (bytes_left != 0);
assign BLOCK_VALID = n_rst && (state == HOLD_BLOCK);
assign BLOCK_LAST = last_block_reg;
assign padded_text = block_buffer;

assign write_word =n_rst && (state== BUILD) && ((bytes_left == 0) || DATA_VALID);



//input buffer and controller register

//overwrite every word before presenting a valid block
always_ff @(posedge clk) begin
	if (write_word)
		block_buffer[511 - 32*word_index -: 32] <= next_word;
end

always_ff @(posedge clk or negedge n_rst) begin
	if (!n_rst) begin
		state <= IDLE;
		length_reg <= '0;
		bytes_left <= '0;
		word_index <= '0;
		padding_done <= 1'b0;
		last_block_reg <= 1'b0;
	end
	else begin
		case (state)
			IDLE: begin
				if (START_MESSAGE) begin
					length_reg <= message_length;
					bytes_left <= message_length;
					word_index <= '0;
					padding_done <= 1'b0;
					last_block_reg <= 1'b0;
					state <= BUILD;
				end
			end

			BUILD: begin
				if (write_word) begin
					if (bytes_left >= 16'd4)
						bytes_left <= bytes_left - 16'd4;
					else if (!padding_done) begin
						bytes_left <= '0;
						padding_done <= 1'b1;

						//leave words 14 and 15 for the length
						last_block_reg <= (word_index < 4'd14);
					end

					if (word_index == 4'd15)
						state <= HOLD_BLOCK;
					else
						word_index <= word_index + 4'd1;
				end
			end

			HOLD_BLOCK: begin
				if (BLOCK_READY) begin
					if (last_block_reg)
						state <= IDLE;
					else begin
						word_index <= '0;
						state <= BUILD;

						//next block finishes the padding
						if (padding_done)
							last_block_reg <= 1'b1;
					end
				end
			end

			default: state <= IDLE;
		endcase
	end
end

//combinational padding unit
//	message bytes ||  8'h80	|| zero bytes || 64-bit orginal length (bit)

//choose one word of data or padding
always_comb begin
	next_word = 32'd0;

	if (bytes_left >= 16'd4)
		next_word = data_in;
	else begin
		case (bytes_left)
			16'd3: next_word = {data_in[31:8], 8'h80};
			16'd2: next_word = {data_in[31:16], 8'h80, 8'd0};
			16'd1: next_word = {data_in[31:24], 8'h80, 16'd0};

			default: begin
				if (!padding_done)
					next_word = 32'h80000000;
				else if (last_block_reg && (word_index == 4'd15))
					next_word = {13'd0, length_reg, 3'b000};
			end
		endcase
	end
end

endmodule
		
