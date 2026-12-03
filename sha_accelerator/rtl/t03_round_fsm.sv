module t03_round_fsm (
	input logic clk,
	input logic n_rst,
	input logic START_HASH,
	input logic BLOCK_VALID,
	input logic BLOCK_LAST,
	input logic PASS_DONE,

	output logic INIT_HASH,
	output logic LOAD_BLOCK,
	output logic UPDATE_HASH,
	output logic ROUND_EN,
	output logic BLOCK_READY,
	output logic HASH_DONE
);

typedef enum logic [2:0] {
	IDLE,
	INIT,
	LOAD,
	ROUND,
	UPDATE,
	DONE
} state_round;

state_round state, state_reg;
logic last_block_reg;

//state_reg is the next state
//state is the current state
always_comb begin
	state_reg = state;

	case (state)
		IDLE: begin
			if (START_HASH)
				state_reg = INIT;
		end

		INIT: begin
			state_reg = LOAD;
		end

		LOAD: begin
			if (BLOCK_VALID)
				state_reg = ROUND;
		end

		ROUND: begin
			if (PASS_DONE)
				state_reg = UPDATE;
		end

		UPDATE: begin
			if (last_block_reg)
				state_reg = DONE;
			else
				state_reg = LOAD;
		end

		DONE: begin
			state_reg = IDLE;
		end

		default: state_reg = IDLE;
	endcase
end

//store the state and the accepted blocks last-block flag
always_ff @(posedge clk or negedge n_rst) begin
	if (!n_rst) begin
		state <= IDLE;
		last_block_reg <= 1'b0;
	end
	else begin
		state <= state_reg;

		if (LOAD_BLOCK)
			last_block_reg <= BLOCK_LAST;
	end
end

//control outputs
always_comb begin
	INIT_HASH = 1'b0;
	LOAD_BLOCK = 1'b0;
	UPDATE_HASH = 1'b0;
	ROUND_EN = 1'b0;
	BLOCK_READY = 1'b0;
	HASH_DONE = 1'b0;

	case (state)
		INIT: begin
			//initialize the accumulated hash once per message
			INIT_HASH = 1'b1;
		end

		LOAD: begin
			//accept a block when valid and ready are HIGH
			BLOCK_READY = 1'b1;
			LOAD_BLOCK = BLOCK_VALID;
		end

		ROUND: begin
			//hash computation tracks the 64 rounds
			ROUND_EN = 1'b1;
		end

		UPDATE: begin
			//add final working values into saved hash
			UPDATE_HASH = 1'b1;
		end

		DONE: begin
			//final block hash update has completed
			HASH_DONE = 1'b1;
		end

		default: begin
		end
	endcase
end

endmodule
