-- ============================================================================
-- VHDL Concepts Demonstrated in this file:
--
--   EXTERNAL NAMES (VHDL-2008)  `<<signal top_inst.pc : word_t>>` reads a
--       signal inside another entity instance without adding a port for it.
--       The path is made of instance labels. External names are for
--       simulation only; synthesis tools do not support them.
--
--   SIMULATION-ONLY WRAPPER  top_trace instantiates the synthesizable rtl/top.vhd
--       as it is and only adds trace ports around it. The design under test is
--       therefore exactly the design that Vivado synthesizes, with no second
--       copy of the wiring that could differ from it.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.core_pkg.all;

-- ============================================================================
-- Entity: top_trace
-- Simulation-only wrapper around rtl/top.vhd. It brings internal signals of the
-- core out to ports, so that the testbench can print the pipeline trace.
-- ============================================================================

entity top_trace is
  generic (
    IMEM_WORDS     : natural := 2048;
    DMEM_WORDS     : natural := 2048;
    IMEM_INIT_FILE : string  := "";
    DMEM_INIT_FILE : string  := "";
    DMEM_BASE_ADDR : std_logic_vector(31 downto 0) := x"20000000";
    FORWARDING_ENABLE : boolean := true
  );
  port (
    clk            : in  std_logic;
    reset          : in  std_logic;
    WriteData      : out std_logic_vector(31 downto 0);
    DataAdr        : out std_logic_vector(31 downto 0);
    MemWrite       : out std_logic;
    MemRead        : out std_logic;
    MemWStrb       : out std_logic_vector(3 downto 0);
    PCDbg          : out std_logic_vector(31 downto 0);
    InstrDbg       : out std_logic_vector(31 downto 0);
    result_src_dbg : out ResultSrc_t;
    mem_write_dbg  : out std_logic;
    mem_read_dbg   : out std_logic;
    pc_src_dbg     : out std_logic;
    alu_src_dbg    : out std_logic;
    reg_write_dbg  : out std_logic;
    jump_dbg       : out std_logic;
    jalr_dbg       : out std_logic;
    imm_src_dbg    : out ImmSrc_t;
    alu_control_dbg: out ALUControl_t;
    mem_size_dbg   : out std_logic_vector(1 downto 0);
    mem_unsigned_dbg: out std_logic;
    branch_op_dbg  : out BranchOp_t;
    src_a_sel_dbg  : out SrcASel_t;
    branch_taken_dbg: out std_logic;
    -- Hazard/forwarding visibility (useful for teaching/debug).
    stall_f_dbg     : out std_logic;
    stall_d_dbg     : out std_logic;
    flush_d_dbg     : out std_logic;
    flush_e_dbg     : out std_logic;
    forward_a_dbg   : out std_logic_vector(1 downto 0);
    forward_b_dbg   : out std_logic_vector(1 downto 0);
    -- Per-stage instruction word tracking (trace annotation).
    instr_d_dbg     : out std_logic_vector(31 downto 0);
    instr_e_dbg     : out std_logic_vector(31 downto 0);
    instr_m_dbg     : out std_logic_vector(31 downto 0);
    instr_w_dbg     : out std_logic_vector(31 downto 0);
    -- PC of the instruction in Decode and in Execute.
    pc_d_dbg        : out std_logic_vector(31 downto 0);
    pc_e_dbg        : out std_logic_vector(31 downto 0);
    -- Register write in Writeback.
    rd_w_dbg        : out std_logic_vector(4 downto 0);
    result_w_dbg    : out std_logic_vector(31 downto 0);
    -- '1' while the instruction in Execute is a taken jump or branch to itself
    -- (the final loop that ends every test program).
    self_loop_dbg   : out std_logic
  );
end entity top_trace;

architecture structural of top_trace is
  signal flush_e : std_logic;
  signal bubble_d   : std_logic;
  signal imem_instr : word_t;
  signal instr_d : word_t;
  signal instr_e : word_t;
  signal instr_m : word_t;
  signal instr_w : word_t;

  signal pc_e            : word_t;
  signal branch_target_e : word_t;
  signal jalr_target_e   : word_t;
  signal pc_src          : std_logic;
  signal jalr            : std_logic;
begin

  -- The design under test: the synthesizable top, unchanged. It must come
  -- before the external names below, because VHDL elaborates the statements in
  -- order and an external name must point to something that already exists.
  top_inst : entity work.top
    generic map (
      IMEM_WORDS        => IMEM_WORDS,
      DMEM_WORDS        => DMEM_WORDS,
      IMEM_INIT_FILE    => IMEM_INIT_FILE,
      DMEM_INIT_FILE    => DMEM_INIT_FILE,
      DMEM_BASE_ADDR    => DMEM_BASE_ADDR,
      FORWARDING_ENABLE => FORWARDING_ENABLE
    )
    port map (
      clk       => clk,
      reset     => reset,
      WriteData => WriteData,
      DataAdr   => DataAdr,
      MemWrite  => MemWrite,
      MemRead   => MemRead,
      MemWStrb  => MemWStrb
    );

  -- ==========================================================================
  -- Trace ports, read from inside the design with external names.
  -- ==========================================================================
  PCDbg            <= <<signal top_inst.pc : word_t>>;
  InstrDbg         <= <<signal top_inst.instr : word_t>>;

  result_src_dbg   <= <<signal top_inst.rvpipe_inst.ctrl_result_src_wb : ResultSrc_t>>;
  mem_write_dbg    <= <<signal top_inst.rvpipe_inst.ctrl_mem_write_mem : std_logic>>;
  mem_read_dbg     <= <<signal top_inst.rvpipe_inst.ctrl_mem_read_mem : std_logic>>;
  pc_src           <= <<signal top_inst.rvpipe_inst.ctrl_pcsrc_ex : std_logic>>;
  alu_src_dbg      <= <<signal top_inst.rvpipe_inst.ctrl_alu_src_b_ex : std_logic>>;
  reg_write_dbg    <= <<signal top_inst.rvpipe_inst.ctrl_reg_write_wb : std_logic>>;
  jump_dbg         <= <<signal top_inst.rvpipe_inst.ctrl_inst.maindec_jump_id : std_logic>>;
  jalr             <= <<signal top_inst.rvpipe_inst.ctrl_jalr_ex : std_logic>>;
  imm_src_dbg      <= <<signal top_inst.rvpipe_inst.ctrl_imm_src_id : ImmSrc_t>>;
  alu_control_dbg  <= <<signal top_inst.rvpipe_inst.ctrl_alu_control_ex : ALUControl_t>>;
  mem_size_dbg     <= <<signal top_inst.rvpipe_inst.ctrl_mem_size_mem : std_logic_vector(1 downto 0)>>;
  mem_unsigned_dbg <= <<signal top_inst.rvpipe_inst.ctrl_inst.maindec_mem_unsigned_mem : std_logic>>;
  branch_op_dbg    <= <<signal top_inst.rvpipe_inst.ctrl_inst.maindec_branch_op_id : BranchOp_t>>;
  src_a_sel_dbg    <= <<signal top_inst.rvpipe_inst.ctrl_src_a_sel_ex : SrcASel_t>>;
  branch_taken_dbg <= <<signal top_inst.rvpipe_inst.branch_taken_ex : std_logic>>;

  stall_f_dbg      <= <<signal top_inst.rvpipe_inst.haz_stall_if : std_logic>>;
  stall_d_dbg      <= <<signal top_inst.rvpipe_inst.haz_stall_id : std_logic>>;
  flush_d_dbg      <= <<signal top_inst.rvpipe_inst.haz_flush_id : std_logic>>;
  flush_e          <= <<signal top_inst.rvpipe_inst.haz_flush_ex : std_logic>>;
  forward_a_dbg    <= <<signal top_inst.rvpipe_inst.haz_forward_a_ex : std_logic_vector(1 downto 0)>>;
  forward_b_dbg    <= <<signal top_inst.rvpipe_inst.haz_forward_b_ex : std_logic_vector(1 downto 0)>>;

  bubble_d         <= <<signal top_inst.rvpipe_inst.datapath_inst.decode_inst.flush_d_hold : std_logic>>;
  imem_instr       <= <<signal top_inst.rvpipe_inst.datapath_inst.decode_inst.imem_instr_id : word_t>>;

  pc_d_dbg         <= <<signal top_inst.rvpipe_inst.datapath_inst.pc_d_i : word_t>>;
  rd_w_dbg         <= <<signal top_inst.rvpipe_inst.rd_w : std_logic_vector(4 downto 0)>>;
  result_w_dbg     <= <<signal top_inst.rvpipe_inst.datapath_inst.wb_result_w_i : word_t>>;

  flush_e_dbg <= flush_e;
  pc_src_dbg  <= pc_src;
  -- jump_dbg, jalr_dbg and branch_op_dbg are the Decode values, because the trace
  -- prints them on the DECODE line.
  jalr_dbg    <= <<signal top_inst.rvpipe_inst.ctrl_inst.maindec_jalr_id : std_logic>>;

  -- ==========================================================================
  -- Final-loop detection: a taken jump or branch whose target is its own
  -- address. Nothing can change any more once the core is there, because the
  -- loop has no other instruction.
  -- ==========================================================================
  pc_e            <= <<signal top_inst.rvpipe_inst.datapath_inst.execute_inst.pc_e : word_t>>;
  branch_target_e <= <<signal top_inst.rvpipe_inst.datapath_inst.branch_target_e_i : word_t>>;
  jalr_target_e   <= <<signal top_inst.rvpipe_inst.datapath_inst.jalr_target_e_i : word_t>>;

  self_loop_dbg <= '1' when pc_src = '1' and
                            ((jalr = '0' and branch_target_e = pc_e) or
                             (jalr = '1' and jalr_target_e = pc_e))
                   else '0';

  -- ==========================================================================
  -- Trace-only instruction tracking. The core does not carry the instruction
  -- word past Decode, so these registers do it here, with the same flush as the
  -- real D->E pipeline registers. A bubble is marked as zero. In Decode the core
  -- uses a NOP (addi x0, x0, 0) as the bubble; marking it here keeps it apart from
  -- a NOP of the program in all later stages.
  -- ==========================================================================
  instr_d <= (others => '0') when bubble_d = '1' else imem_instr;

  de_instr_trace_reg : entity work.pipe_reg
    generic map (WIDTH => 32)
    port map (clk => clk, rst => reset, flush => flush_e, stall => '0',
              d => instr_d, q => instr_e);

  em_instr_trace_reg : entity work.pipe_reg
    generic map (WIDTH => 32)
    port map (clk => clk, rst => reset, flush => '0', stall => '0',
              d => instr_e, q => instr_m);

  mw_instr_trace_reg : entity work.pipe_reg
    generic map (WIDTH => 32)
    port map (clk => clk, rst => reset, flush => '0', stall => '0',
              d => instr_m, q => instr_w);

  pc_e_dbg    <= pc_e;
  instr_d_dbg <= instr_d;
  instr_e_dbg <= instr_e;
  instr_m_dbg <= instr_m;
  instr_w_dbg <= instr_w;

end architecture structural;
